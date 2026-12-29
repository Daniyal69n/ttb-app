import ExcelJS from "exceljs";
import { Router } from "express";
import mongoose from "mongoose";
import multer from "multer";
import { v2 as cloudinary } from "cloudinary";
import { z } from "zod";
import { cloudinarySdkConfig, env } from "../config/env.js";
import { attendanceDuties, hasAnyDuty, requireAuth, requireRoles, allowRoleOrDuty } from "../middleware/auth.js";
import {
  AttendanceDay, AttendanceSession, AuditLog, DailyWorkReport, DeviceBindingRequest, Expense,
  InventoryItem, ItemIssue, ItemReturn, LeaveApplication, LeavePolicy, Notification,
  RegisteredDevice, StockTransaction, TentativeSheet, TentativeSheetVersion, User,
} from "../models/core.js";
import { attendanceRestoreQuery } from "../services/attendance.js";
import { canAddCEODevice, canDecideDeviceRequest } from "../services/devicePolicy.js";
import { calendarDaysBetween, leaveDaysForApplications, leaveDaysForYear, pairedHalfLeaveDays } from "../services/leaveDuration.js";
import { attendanceRoster, buildAttendanceWorkbook } from "../services/attendanceSheet.js";
import { attendanceNeedsExecutiveApproval, automaticCheckoutAt, pakistanDateKey } from "../utils/date.js";
import { fail, ok } from "../utils/http.js";

async function approversForDuties(duties: string[], excludeId?: mongoose.Types.ObjectId) {
  return User.find({
    status: "Approved",
    ...(excludeId ? { _id: { $ne: excludeId } } : {}),
    $or: [{ role: "CEO Super Admin" }, { grantedAuthorities: { $in: duties } }],
  }).select("_id");
}

export const operationsRoutes = Router();
cloudinary.config(cloudinarySdkConfig);
const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 10 * 1024 * 1024 } });
class DevicePolicyError extends Error {
  constructor(
    message: string,
    readonly statusCode: number,
    readonly code: string,
  ) {
    super(message);
  }
}

const entitlementsForUser = (policy: any | null, userId: unknown) => {
  const override = (policy?.employeeEntitlements || []).find(
    (item: { user?: unknown }) => String(item.user) === String(userId),
  );
  if (override) {
    return {
      CL: Number(override.CL),
      SL: Number(override.SL),
      EOL: Number(override.EOL),
    };
  }
  return {
    CL: Number(policy?.annualEntitlements?.CL || 0),
    SL: Number(policy?.annualEntitlements?.SL || 0),
    EOL: Number(policy?.annualEntitlements?.EOL || 0),
  };
};

const leavePolicyForClient = (policy: any | null, includeDraft = false) => ({
  active: policy?.active === true,
  annualEntitlements: policy && (policy.active || includeDraft)
    ? policy.annualEntitlements
    : {},
  allowPastDates: false,
  weekendsCountAsLeave: true,
  holidaysCountAsLeave: true,
  allowPendingCancellation: true,
  nonWorkingWeekdays: [7],
  holidays: policy && (policy.active || includeDraft) ? policy.holidays || [] : [],
  gazettedHolidays: policy && (policy.active || includeDraft) ? policy.gazettedHolidays || [] : [],
  companyHolidays: policy && (policy.active || includeDraft) ? policy.companyHolidays || policy.holidays || [] : [],
  employeeEntitlements: includeDraft
    ? (policy?.employeeEntitlements || []).map((item: any) => ({
        userId: item.user?.toString?.() || String(item.user || ""),
        CL: Number(item.CL),
        SL: Number(item.SL),
        EOL: Number(item.EOL),
      }))
    : [],
});

operationsRoutes.get("/devices/pending", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "deviceBinding"), async (req, res) => {
  const requests = await DeviceBindingRequest.find({ status: "Pending" })
    .populate("user", "fullName employeeId role")
    .populate({
      path: "device",
      populate: { path: "replacementOf", select: "deviceModel platform status createdAt" },
    })
    .sort({ createdAt: -1 });
  const eligibleRequests = requests.filter((request) => {
    const user = request.user as unknown as { _id: mongoose.Types.ObjectId; role: string };
    if (req.auth!.role !== "CEO Super Admin") {
      return user.role !== "CEO Super Admin" && user.role !== "GM Admin" && !user._id.equals(req.auth!.userId);
    }
    return true;
  });
  return ok(res, eligibleRequests);
});

operationsRoutes.get("/devices/active", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  const devices = await RegisteredDevice.find({ user: req.auth!.userId, status: "Active" })
    .select("deviceModel platform createdAt")
    .sort({ createdAt: 1 })
    .lean();
  return ok(res, devices.map((device) => ({
    ...device,
    isCurrent: String(device._id) === String(req.auth!.deviceId),
  })));
});

operationsRoutes.post("/devices/:deviceId/revoke", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.deviceId)) {
    return fail(res, 400, "Device ID is invalid", "VALIDATION_ERROR");
  }
  if (String(req.params.deviceId) === String(req.auth!.deviceId)) {
    return fail(res, 409, "You cannot remove the device currently in use", "CURRENT_DEVICE_REQUIRED");
  }

  const session = await mongoose.startSession();
  try {
    await session.withTransaction(async () => {
      await User.updateOne(
        { _id: req.auth!.userId },
        { $inc: { devicePolicyVersion: 1 } },
        { session },
      );
      const device = await RegisteredDevice.findOneAndUpdate(
        { _id: req.params.deviceId, user: req.auth!.userId, status: "Active" },
        { $set: { status: "Revoked", revokedAt: new Date() }, $unset: { refreshTokenHash: 1 } },
        { new: true, session },
      );
      if (!device) {
        throw new DevicePolicyError("Active device not found", 404, "NOT_FOUND");
      }
      await AuditLog.create([{
        user: req.auth!.userId,
        role: req.auth!.role,
        action: "CEO_DEVICE_REVOKED",
        targetRecord: device._id.toString(),
        previousValue: { status: "Active" },
        newValue: { status: "Revoked", platform: device.platform, deviceModel: device.deviceModel },
        device: req.auth!.deviceId,
      }], { session });
      await Notification.create([{
        recipient: req.auth!.userId,
        type: "DEVICE_REVOKED",
        title: "Device removed",
        message: `The ${device.deviceModel} device was removed from your Director account.`,
      }], { session });
    });
  } catch (error) {
    if (error instanceof DevicePolicyError) {
      return fail(res, error.statusCode, error.message, error.code);
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return ok(res, { revoked: true, deviceId: req.params.deviceId });
});

operationsRoutes.post("/devices/:requestId/decision", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "deviceBinding"), async (req, res) => {
  const parsed = z.object({ decision: z.enum(["Approved", "Rejected"]), reason: z.string().optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Decision is invalid", "VALIDATION_ERROR");
  if (!mongoose.isValidObjectId(req.params.requestId)) {
    return fail(res, 400, "Device request ID is invalid", "VALIDATION_ERROR");
  }
  const session = await mongoose.startSession();
  let result: { id: mongoose.Types.ObjectId; status: string } | undefined;
  try {
    await session.withTransaction(async () => {
      const request = await DeviceBindingRequest.findOne({
        _id: req.params.requestId,
        status: "Pending",
      }).session(session);
      if (!request) {
        throw new DevicePolicyError("Device request already finalized", 409, "CONFLICT");
      }
      const user = await User.findById(request.user).session(session);
      if (!user) throw new DevicePolicyError("User not found", 404, "NOT_FOUND");
      const device = await RegisteredDevice.findById(request.device).session(session);
      if (!device || device.status !== "Pending") {
        throw new DevicePolicyError("Pending device not found", 404, "NOT_FOUND");
      }
      if (!canDecideDeviceRequest({
        actorUserId: String(req.auth!.userId),
        actorRole: req.auth!.role,
        actorDeviceId: String(req.auth!.deviceId),
        actorAuthorities: req.auth!.authorities,
        targetUserId: String(user._id),
        targetRole: user.role,
        targetDeviceId: String(device._id),
      })) {
        throw new DevicePolicyError(
          "Only an active Director device may decide its own different pending device request.",
          403,
          "FORBIDDEN",
        );
      }

      if (parsed.data.decision === "Approved") {
        await User.updateOne(
          { _id: user._id },
          { $inc: { devicePolicyVersion: 1 } },
          { session },
        );
        if (user.role === "CEO Super Admin") {
          const activeCount = await RegisteredDevice.countDocuments({
            user: user._id,
            status: "Active",
          }).session(session);
          if (!canAddCEODevice(activeCount)) {
            throw new DevicePolicyError(
              "Five Director devices are already active. Remove an existing device before approving another.",
              409,
              "DEVICE_LIMIT_REACHED",
            );
          }
        } else {
          await RegisteredDevice.updateMany(
            { user: user._id, status: "Active" },
            { $set: { status: "Revoked", revokedAt: new Date() }, $unset: { refreshTokenHash: 1 } },
            { session },
          );
        }
      }

      const finalized = await DeviceBindingRequest.findOneAndUpdate(
        { _id: request._id, status: "Pending" },
        {
          $set: {
            status: parsed.data.decision,
            approver: req.auth!.userId,
            reason: parsed.data.reason,
            decidedAt: new Date(),
          },
        },
        { new: true, session },
      );
      if (!finalized) {
        throw new DevicePolicyError("Device request already finalized", 409, "CONFLICT");
      }

      if (parsed.data.decision === "Approved") {
        await RegisteredDevice.findByIdAndUpdate(
          device._id,
          { $set: { status: "Active", approvedBy: req.auth!.userId } },
          { session },
        );
      } else {
        await RegisteredDevice.findByIdAndUpdate(
          device._id,
          { $set: { status: "Rejected" } },
          { session },
        );
      }
      await AuditLog.create([{
        user: req.auth!.userId,
        role: req.auth!.role,
        action: `DEVICE_${parsed.data.decision.toUpperCase()}`,
        targetRecord: request._id.toString(),
        previousValue: { status: "Pending" },
        newValue: {
          status: finalized.status,
          platform: device.platform,
          deviceModel: device.deviceModel,
        },
        reason: parsed.data.reason,
        device: req.auth!.deviceId,
      }], { session });
      await Notification.create([{
        recipient: user._id,
        type: `DEVICE_${parsed.data.decision.toUpperCase()}`,
        title: `Device ${parsed.data.decision.toLowerCase()}`,
        message: parsed.data.reason || `Your device request was ${parsed.data.decision.toLowerCase()}.`,
      }], { session });
      result = { id: finalized._id, status: finalized.status };
    });
  } catch (error) {
    if (error instanceof DevicePolicyError) {
      return fail(res, error.statusCode, error.message, error.code);
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return ok(res, result);
});

operationsRoutes.post("/attendance/check-in", requireAuth, async (req, res) => {
  const parsed = z.object({
    latitude: z.number().min(-90).max(90),
    longitude: z.number().min(-180).max(180),
    accuracy: z.number().nonnegative().optional(),
    address: z.string().optional(),
    sessionType: z.enum(["WS", "SB", "Normal"]).optional(),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Valid GPS coordinates are required", "VALIDATION_ERROR");
  const date = pakistanDateKey(new Date());
  const existingOpen = await AttendanceSession.findOne({ user: req.auth!.userId, checkOutAt: { $exists: false } }).sort({ checkInAt: -1 });
  if (existingOpen) return fail(res, 409, "An attendance session is already open", "CONFLICT");
  const sessionType = req.auth!.role === "Employee" ? parsed.data.sessionType || "Normal" : "Normal";
  const checkInAt = new Date();
  const needsLateApproval = attendanceNeedsExecutiveApproval(checkInAt, sessionType);
  const session = await AttendanceSession.create({
    user: req.auth!.userId, device: req.auth!.deviceId, sessionType,
    checkInAt,
    checkInLocation: { latitude: parsed.data.latitude, longitude: parsed.data.longitude, accuracy: parsed.data.accuracy, address: parsed.data.address },
    lateApprovalStatus: needsLateApproval ? "Pending" : undefined,
  });
  if (needsLateApproval) {
    const [employee, approvers] = await Promise.all([
      User.findById(req.auth!.userId).select("fullName employeeId"),
      approversForDuties(["lateCheckIn"]),
    ]);
    const name = employee?.fullName || "An employee";
    const code = employee?.employeeId ? ` (${employee.employeeId})` : "";
    await Notification.create([
      { recipient: req.auth!.userId, type: "LATE_CHECK_IN", title: "Late check-in submitted", message: sessionType === "SB" ? "Standby check-in outside 9:00 AM–6:00 PM needs approval." : "Check-in after 11:00 AM needs approval." },
      ...approvers.map((approver) => ({
        recipient: approver._id,
        type: "LATE_CHECK_IN",
        title: "Late check-in needs approval",
        message: sessionType === "SB"
          ? `${name}${code} checked in on standby outside 9:00 AM–6:00 PM.`
          : `${name}${code} checked in after 11:00 AM. Approve it from Late Check-in Approvals.`,
      })),
    ]);
  }
  await AttendanceDay.findOneAndUpdate(
    { user: req.auth!.userId, date },
    { $setOnInsert: { user: req.auth!.userId, date, status: "Present" }, $addToSet: { sessions: session._id } },
    { upsert: true, new: true },
  );
  return ok(res, session, 201);
});

operationsRoutes.post("/attendance/check-out", requireAuth, async (req, res) => {
  const parsed = z.object({
    latitude: z.number().min(-90).max(90),
    longitude: z.number().min(-180).max(180),
    accuracy: z.number().nonnegative().optional(),
    address: z.string().optional(),
    automatic: z.boolean().optional(),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Valid GPS coordinates are required", "VALIDATION_ERROR");
  const session = await AttendanceSession.findOne({ user: req.auth!.userId, checkOutAt: { $exists: false } }).sort({ checkInAt: -1 });
  if (!session) return fail(res, 409, "No open attendance session", "CONFLICT");
  const now = new Date();
  const scheduled = automaticCheckoutAt(session.checkInAt, now);
  if (parsed.data.automatic && !scheduled) {
    return fail(res, 409, "Automatic checkout is not due yet", "CONFLICT");
  }
  const checkOutAt = parsed.data.automatic ? scheduled! : now;
  const workingMinutes = Math.max(0, Math.floor((checkOutAt.getTime() - session.checkInAt.getTime()) / 60000));
  const place = parsed.data.address?.trim();
  session.checkOutAt = checkOutAt;
  session.checkOutLocation = {
    latitude: parsed.data.latitude,
    longitude: parsed.data.longitude,
    accuracy: parsed.data.accuracy,
    address: place || parsed.data.address,
  };
  session.workingMinutes = workingMinutes;
  await session.save();
  const date = pakistanDateKey(session.checkInAt);
  const day = await AttendanceDay.findOne({ user: req.auth!.userId, date });
  if (day) {
    const all = await AttendanceSession.find({ _id: { $in: day.sessions } });
    day.totalWsMinutes = all.filter((item) => item.sessionType === "WS").reduce((sum, item) => sum + item.workingMinutes, 0);
    day.totalSbMinutes = all.filter((item) => item.sessionType === "SB").reduce((sum, item) => sum + item.workingMinutes, 0);
    day.totalWorkingMinutes = all.reduce((sum, item) => sum + item.workingMinutes, 0);
    await day.save();
  }
  if (parsed.data.automatic) {
    await Notification.create({
      recipient: req.auth!.userId,
      type: "ATTENDANCE",
      title: "Automatic check-out",
      message: "You were checked out at 6:01 PM and your location was saved on the attendance record.",
    });
  }
  return ok(res, session);
});

operationsRoutes.post("/attendance/presence", requireAuth, async (req, res) => {
  const parsed = z.object({
    latitude: z.number().min(-90).max(90),
    longitude: z.number().min(-180).max(180),
    accuracy: z.number().nonnegative().optional(),
    address: z.string().trim().max(300).optional(),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Valid GPS coordinates are required", "VALIDATION_ERROR");
  const session = await AttendanceSession.findOne({ user: req.auth!.userId, checkOutAt: { $exists: false } }).sort({ checkInAt: -1 });
  if (!session) return ok(res, { open: false });
  session.lastKnownLocation = {
    latitude: parsed.data.latitude,
    longitude: parsed.data.longitude,
    accuracy: parsed.data.accuracy,
    address: parsed.data.address,
    capturedAt: new Date(),
  };
  await session.save();
  return ok(res, { open: true });
});

operationsRoutes.get(
  "/attendance/late-approvals",
  requireAuth,
  allowRoleOrDuty(["CEO Super Admin"], "lateCheckIn"),
  async (req, res) => {
    const requested = req.query.status;
    const status = requested === "Approved" || requested === "Rejected" || requested === "Pending"
      ? requested
      : "Pending";
    const sessions = await AttendanceSession.find({ lateApprovalStatus: status })
      .sort({ checkInAt: -1 })
      .limit(100)
      .populate("user", "fullName employeeId role")
      .lean();
    return ok(res, sessions);
  },
);

operationsRoutes.post(
  "/attendance/sessions/:id/late-decision",
  requireAuth,
  allowRoleOrDuty(["CEO Super Admin"], "lateCheckIn"),
  async (req, res) => {
    const parsed = z.object({
      decision: z.enum(["Approved", "Rejected"]),
      reason: z.string().trim().max(500).optional(),
    }).safeParse(req.body);
    if (!parsed.success) return fail(res, 400, "A valid decision is required", "VALIDATION_ERROR");
    if (!mongoose.isValidObjectId(req.params.id)) {
      return fail(res, 400, "Attendance session is invalid", "VALIDATION_ERROR");
    }
    const session = await AttendanceSession.findOne({
      _id: req.params.id,
      lateApprovalStatus: "Pending",
    });
    if (!session) return fail(res, 404, "No pending late check-in was found", "NOT_FOUND");
    session.lateApprovalStatus = parsed.data.decision;
    session.lateApprovalReason = parsed.data.reason;
    session.lateApprovedBy = req.auth!.userId;
    session.lateApprovedAt = new Date();
    await session.save();
    await Notification.create({
      recipient: session.user,
      type: "LATE_CHECK_IN",
      title: `Late check-in ${parsed.data.decision.toLowerCase()}`,
      message: parsed.data.reason || `Your late check-in was ${parsed.data.decision.toLowerCase()}.`,
    });
    return ok(res, session);
  },
);

operationsRoutes.get("/attendance/today", requireAuth, async (req, res) => {
  const date = pakistanDateKey(new Date());
  const start = new Date(`${date}T00:00:00+05:00`);
  const end = new Date(start.getTime() + 24 * 60 * 60 * 1000);
  const sessions = await AttendanceSession.find(
    attendanceRestoreQuery(req.auth!.userId.toString(), start, end),
  ).sort({ checkInAt: 1 }).lean();
  return ok(res, sessions);
});

operationsRoutes.get("/dashboard/employee", requireAuth, async (req, res) => {
  const parsed = z.object({
    year: z.coerce.number().int().min(2000).max(2100),
  }).safeParse(req.query);
  if (!parsed.success) return fail(res, 400, "A valid dashboard year is required", "VALIDATION_ERROR");
  const start = `${parsed.data.year}-01-01`;
  const end = `${parsed.data.year}-12-31`;
  const dateRange = { $gte: start, $lte: end };
  const [attendanceDays, approvedLeaves, expenses, reports, policy, account] = await Promise.all([
    AttendanceDay.find({ user: req.auth!.userId, date: dateRange })
      .sort({ date: 1 })
      .populate("sessions")
      .lean(),
    LeaveApplication.find({
      user: req.auth!.userId,
      status: "Approved",
      fromDate: { $lte: end },
      $or: [{ toDate: { $gte: start } }, { toDate: { $exists: false } }],
    }).select("category fromDate toDate dayBreakdown fromTime toTime durationMinutes").lean(),
    Expense.find({ employee: req.auth!.userId, expenseDate: dateRange })
      .select("category amount expenseDate approvalStatus createdAt advanceApplied advanceBalanceBefore advanceBalanceAfter")
      .sort({ createdAt: -1 })
      .lean(),
    DailyWorkReport.find({ user: req.auth!.userId, reportDate: dateRange })
      .select("reportDate siteName status submittedAt")
      .sort({ submittedAt: -1 })
      .lean(),
    LeavePolicy.findOne({ key: "company" }).select("holidays").lean(),
    User.findById(req.auth!.userId).select("advanceBalance").lean(),
  ]);
  return ok(res, {
    year: parsed.data.year,
    today: pakistanDateKey(new Date()),
    attendanceDays,
    approvedLeaves,
    expenses,
    reports,
    holidays: policy?.holidays ?? [],
    advanceBalance: Number(account?.advanceBalance || 0),
  });
});

operationsRoutes.get("/attendance", requireAuth, async (req, res) => {
  const canViewAll = ["Tentative Sheet Admin", "CEO Super Admin"].includes(req.auth!.role)
    || hasAnyDuty(req, attendanceDuties);
  const filter: Record<string, unknown> = canViewAll ? {} : { user: req.auth!.userId };
  const dateQuery = z.object({
    from: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
    to: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  }).safeParse(req.query);
  if (!dateQuery.success || Boolean(dateQuery.data.from) !== Boolean(dateQuery.data.to)) {
    return fail(res, 400, "A valid attendance date range is required", "VALIDATION_ERROR");
  }
  if (dateQuery.data.from && dateQuery.data.to) {
    if (dateQuery.data.from > dateQuery.data.to) {
      return fail(res, 400, "Attendance date range is invalid", "VALIDATION_ERROR");
    }
    filter.date = { $gte: dateQuery.data.from, $lte: dateQuery.data.to };
  }
  const page = Math.max(1, Number(req.query.page || 1));
  const limit = Math.min(100, Math.max(1, Number(req.query.limit || 20)));
  if (req.query.userId && (req.auth!.role === "CEO Super Admin" || hasAnyDuty(req, attendanceDuties))) filter.user = req.query.userId;
  const [items, total] = await Promise.all([
    AttendanceDay.find(filter).sort({ date: -1 }).skip((page - 1) * limit).limit(limit)
      .populate("user", "fullName employeeId role")
      .populate("sessions")
      .populate("correctionHistory.by", "fullName"),
    AttendanceDay.countDocuments(filter),
  ]);
  return ok(res, { items, pagination: { page, limit, total } });
});

operationsRoutes.post(
  "/attendance/:sessionId/correction",
  requireAuth,
  allowRoleOrDuty(["CEO Super Admin"], "missingCheckOut"),
  async (req, res) => {
    const parsed = z.object({
      checkOutAt: z.string().datetime(),
      reason: z.string().trim().min(1).max(500),
    }).safeParse(req.body);
    if (!parsed.success || !mongoose.isValidObjectId(req.params.sessionId)) {
      return fail(res, 400, "A valid check-out time and reason are required", "VALIDATION_ERROR");
    }
    const session = await AttendanceSession.findById(req.params.sessionId).populate("user", "fullName role");
    if (!session) return fail(res, 404, "Attendance session not found", "NOT_FOUND");
    const target = session.user as unknown as { _id: mongoose.Types.ObjectId; role: string };
    if (target._id.equals(req.auth!.userId)) {
      return fail(res, 403, "You cannot correct your own attendance", "FORBIDDEN");
    }
    if (req.auth!.role !== "CEO Super Admin" && ["GM Admin", "CEO Super Admin"].includes(target.role)) {
      return fail(res, 403, "GM Admin cannot correct this account's attendance", "FORBIDDEN");
    }
    const correctedCheckOut = new Date(parsed.data.checkOutAt);
    if (correctedCheckOut < session.checkInAt || correctedCheckOut > new Date()) {
      return fail(res, 400, "Check-out must be between check-in and the current time", "VALIDATION_ERROR");
    }
    const day = await AttendanceDay.findOne({ user: target._id, sessions: session._id });
    if (!day) return fail(res, 404, "Attendance day not found", "NOT_FOUND");
    const previous = {
      sessionId: session._id.toString(),
      checkOutAt: session.checkOutAt?.toISOString() ?? null,
    };
    const next = {
      sessionId: session._id.toString(),
      checkOutAt: correctedCheckOut.toISOString(),
    };
    session.checkOutAt = correctedCheckOut;
    session.workingMinutes = Math.floor(
      (correctedCheckOut.getTime() - session.checkInAt.getTime()) / 60000,
    );
    await session.save();
    day.correctionHistory.push({
      previous,
      next,
      reason: parsed.data.reason,
      by: req.auth!.userId,
      at: new Date(),
    } as never);
    const sessions = await AttendanceSession.find({ _id: { $in: day.sessions } });
    day.totalWsMinutes = sessions.filter((item) => item.sessionType === "WS").reduce((sum, item) => sum + item.workingMinutes, 0);
    day.totalSbMinutes = sessions.filter((item) => item.sessionType === "SB").reduce((sum, item) => sum + item.workingMinutes, 0);
    day.totalWorkingMinutes = sessions.reduce((sum, item) => sum + item.workingMinutes, 0);
    await day.save();
    await AuditLog.create({
      user: req.auth!.userId,
      role: req.auth!.role,
      action: "ATTENDANCE_CHECKOUT_CORRECTED",
      targetRecord: session._id.toString(),
      previousValue: previous,
      newValue: next,
      reason: parsed.data.reason,
      device: req.auth!.deviceId,
    });
    return ok(res, { sessionId: session._id, checkOutAt: correctedCheckOut });
  },
);

operationsRoutes.get("/leave/overview", requireAuth, async (req, res) => {
  const parsedYear = z.coerce.number().int().min(2000).max(2100).safeParse(req.query.year);
  if (!parsedYear.success) return fail(res, 400, "A valid leave year is required", "VALIDATION_ERROR");
  const year = parsedYear.data;
  const from = `${year}-01-01`;
  const to = `${year}-12-31`;
  const canManage = req.auth!.role === "CEO Super Admin"
    || hasAnyDuty(req, ["leaveApproval", "employeeLeave", "staffLeave"]);
  const isCeo = req.auth!.role === "CEO Super Admin";
  const range = {
    $or: [
      { fromDate: { $lte: to }, toDate: { $gte: from } },
      { fromDate: { $gte: from, $lte: to }, toDate: { $in: [null, ""] } },
      { "dayBreakdown.date": { $gte: from, $lte: to } },
      { createdAt: { $gte: new Date(`${from}T00:00:00.000Z`), $lte: new Date(`${to}T23:59:59.999Z`) } },
    ],
  };
  const [policyRecord, ownApplications, teamApplications] = await Promise.all([
    LeavePolicy.findOne({ key: "company" }).lean(),
    LeaveApplication.find({ user: req.auth!.userId, ...range })
      .sort({ fromDate: -1 })
      .populate("user", "fullName employeeId role profile")
      .populate("approver", "fullName")
      .lean(),
    canManage
      ? LeaveApplication.find({ ...range })
          .sort({ createdAt: -1 })
          .populate("user", "fullName employeeId role profile")
          .populate("approver", "fullName")
          .lean()
      : Promise.resolve([]),
  ]);
  const activePolicy = policyRecord?.active === true;
  const visiblePolicy = leavePolicyForClient(policyRecord, isCeo);
  const employeeEntitlements = entitlementsForUser(policyRecord, req.auth!.userId);
  if (activePolicy || isCeo) {
    visiblePolicy.annualEntitlements = isCeo
      ? visiblePolicy.annualEntitlements
      : employeeEntitlements;
  }
  const categories = ["CL", "SL", "EOL"] as const;
  const balances = activePolicy
    ? await Promise.all(categories.map(async (category) => {
        const entitlementDays = Number(employeeEntitlements[category]);
        const approved = await LeaveApplication.find({
          user: req.auth!.userId,
          category,
          status: "Approved",
          ...range,
        }).lean();
        const usedDays = approved.reduce((sum, application) =>
          sum + leaveDaysForYear(application, year), 0);
        return {
          category,
          entitlementDays,
          usedDays,
          availableDays: Math.max(0, entitlementDays - usedDays),
        };
      }))
    : [];
  const teamLeaves = teamApplications.filter((application) => {
    const user = application.user as unknown as { role?: string } | null;
    if (isCeo) return true;
    const role = user?.role || "";
    return role !== "CEO Super Admin" && role !== "GM Admin";
  });
  const approvalRequests = teamLeaves.filter((application) => application.status === "Pending");
  const withRequestedDays = (application: any) => {
    const user = application.user && typeof application.user === "object"
      ? application.user
      : null;
    const approver = application.approver && typeof application.approver === "object"
      ? application.approver
      : null;
    return {
      ...application,
      _id: application._id?.toString?.() ?? "",
      user: {
        _id: user?._id?.toString?.() || "unknown",
        fullName: user?.fullName || "Unknown employee",
        employeeId: user?.employeeId || "",
        role: user?.role || "",
        profile: user?.profile || {},
      },
      approver: approver
        ? {
            _id: approver._id?.toString?.() || "",
            fullName: approver.fullName || "Approver",
          }
        : null,
      dayBreakdown: Array.isArray(application.dayBreakdown) ? application.dayBreakdown : [],
      requestedDays: leaveDaysForYear(application, year),
    };
  };
  const employees = isCeo
    ? await User.find({ status: "Approved" })
        .select("fullName employeeId role")
        .sort({ fullName: 1 })
        .lean()
    : [];
  return ok(res, {
    policy: visiblePolicy,
    balances,
    applications: ownApplications.map(withRequestedDays),
    teamLeaves: teamLeaves.map(withRequestedDays),
    approvalRequests: approvalRequests.map(withRequestedDays),
    canViewTeamLeaves: canManage,
    canApproveLeaves: canManage,
    employees: employees.map((person) => ({
      id: person._id.toString(),
      fullName: person.fullName,
      employeeId: person.employeeId || "",
      role: person.role,
    })),
  });
});

operationsRoutes.patch("/leave/policy", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  const parsed = z.object({
    active: z.boolean(),
    annualEntitlements: z.object({
      CL: z.number().finite().nonnegative(),
      SL: z.number().finite().nonnegative(),
      EOL: z.number().finite().nonnegative(),
    }).strict(),
    holidays: z.array(z.string().regex(/^\d{4}-\d{2}-\d{2}$/)).max(500).default([]),
    gazettedHolidays: z.array(z.string().regex(/^\d{4}-\d{2}-\d{2}$/)).max(500).optional(),
    companyHolidays: z.array(z.string().regex(/^\d{4}-\d{2}-\d{2}$/)).max(500).optional(),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Enter a non-negative annual entitlement for CL, SL, and EOL", "VALIDATION_ERROR");
  const companyHolidays = parsed.data.companyHolidays ?? parsed.data.holidays;
  const gazettedHolidays = parsed.data.gazettedHolidays ?? [];
  const allHolidays = [...new Set([...companyHolidays, ...gazettedHolidays, ...parsed.data.holidays])];
  if (
    new Set(companyHolidays).size !== companyHolidays.length ||
    new Set(gazettedHolidays).size !== gazettedHolidays.length ||
    companyHolidays.some((date) => gazettedHolidays.includes(date)) ||
    allHolidays.some((date) => {
    const parsedDate = new Date(`${date}T00:00:00Z`);
    return Number.isNaN(parsedDate.getTime()) || parsedDate.toISOString().slice(0, 10) !== date;
    })
  ) return fail(res, 400, "Holiday dates must be unique valid YYYY-MM-DD dates and cannot have two categories", "VALIDATION_ERROR");
  const previous = await LeavePolicy.findOne({ key: "company" }).lean();
  const policy = await LeavePolicy.findOneAndUpdate(
    { key: "company" },
    {
      $set: {
        active: parsed.data.active,
        annualEntitlements: parsed.data.annualEntitlements,
        holidays: allHolidays,
        gazettedHolidays,
        companyHolidays,
        updatedBy: req.auth!.userId,
      },
    },
    { new: true, upsert: true, runValidators: true, setDefaultsOnInsert: true },
  );
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "LEAVE_POLICY_UPDATED",
    targetRecord: policy._id.toString(),
    previousValue: previous ? { active: previous.active, annualEntitlements: previous.annualEntitlements, holidays: previous.holidays, gazettedHolidays: previous.gazettedHolidays, companyHolidays: previous.companyHolidays } : null,
    newValue: { active: policy.active, annualEntitlements: policy.annualEntitlements, holidays: policy.holidays, gazettedHolidays: policy.gazettedHolidays, companyHolidays: policy.companyHolidays },
    device: req.auth!.deviceId,
  });
  return ok(res, leavePolicyForClient(policy, true));
});

operationsRoutes.patch("/leave/policy/employee", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  const parsed = z.object({
    userId: z.string().min(1),
    useCompanyDefault: z.boolean().optional(),
    annualEntitlements: z.object({
      CL: z.number().finite().nonnegative(),
      SL: z.number().finite().nonnegative(),
      EOL: z.number().finite().nonnegative(),
    }).strict().optional(),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Select an employee and enter CL, SL, and EOL days", "VALIDATION_ERROR");
  if (!mongoose.isValidObjectId(parsed.data.userId)) return fail(res, 400, "Invalid employee ID", "VALIDATION_ERROR");
  const employee = await User.findById(parsed.data.userId).select("fullName employeeId role status");
  if (!employee || employee.status !== "Approved") return fail(res, 404, "Employee account was not found", "NOT_FOUND");
  const policy = await LeavePolicy.findOne({ key: "company" });
  if (!policy) return fail(res, 409, "Save the company leave policy first", "LEAVE_POLICY_NOT_CONFIGURED");
  const previous = (policy.employeeEntitlements || []).map((item: any) => ({
    user: item.user?.toString?.() || String(item.user),
    CL: item.CL,
    SL: item.SL,
    EOL: item.EOL,
  }));
  policy.employeeEntitlements = (policy.employeeEntitlements || []).filter(
    (item: any) => String(item.user) !== parsed.data.userId,
  );
  if (parsed.data.useCompanyDefault !== true) {
    if (!parsed.data.annualEntitlements) {
      return fail(res, 400, "Enter CL, SL, and EOL days for this employee", "VALIDATION_ERROR");
    }
    policy.employeeEntitlements.push({
      user: employee._id,
      CL: parsed.data.annualEntitlements.CL,
      SL: parsed.data.annualEntitlements.SL,
      EOL: parsed.data.annualEntitlements.EOL,
    });
  }
  policy.updatedBy = req.auth!.userId;
  await policy.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "LEAVE_EMPLOYEE_POLICY_UPDATED",
    targetRecord: employee._id.toString(),
    previousValue: previous,
    newValue: (policy.employeeEntitlements || []).map((item: any) => ({
      user: item.user?.toString?.() || String(item.user),
      CL: item.CL,
      SL: item.SL,
      EOL: item.EOL,
    })),
    device: req.auth!.deviceId,
  });
  return ok(res, leavePolicyForClient(policy, true));
});

function leaveCoveredDates(application: {
  fromDate?: string;
  toDate?: string;
  dayBreakdown?: { date?: string }[];
}) {
  const dates = new Set<string>();
  for (const day of application.dayBreakdown || []) {
    if (day?.date) dates.add(day.date);
  }
  const start = application.fromDate;
  const end = application.toDate || application.fromDate;
  if (!start || !end || start > end) return dates;
  for (
    let cursor = new Date(`${start}T00:00:00Z`);
    cursor <= new Date(`${end}T00:00:00Z`);
    cursor.setUTCDate(cursor.getUTCDate() + 1)
  ) {
    dates.add(cursor.toISOString().slice(0, 10));
  }
  return dates;
}

const leaveApplicantRoles = [
  "Employee",
  "Manager",
  "Tentative Sheet Admin",
  "Store Keeper",
  "GM Admin",
] as const;

async function writeLeaveApplication(req: any, res: any, existingId?: string) {
  const dateKey = z.string().regex(/^\d{4}-\d{2}-\d{2}$/);
  const parsed = z.object({
    category: z.enum(["CL", "SL", "EOL", "STL"]),
    fromDate: dateKey,
    toDate: dateKey,
    dayBreakdown: z.array(z.object({
      date: dateKey,
      part: z.enum(["fullDay", "firstHalf", "secondHalf"]).nullable(),
    })).min(1).max(3660),
    reason: z.string().trim().min(1).max(2000),
    fromTime: z.string().regex(/^\d{2}:\d{2}$/).optional(),
    toTime: z.string().regex(/^\d{2}:\d{2}$/).optional(),
    executiveExtension: z.boolean().optional(),
    doctorAttachment: z.object({
      fileName: z.string().trim().min(1).max(180),
      contentType: z.enum(["image/jpeg", "image/png", "image/webp", "application/pdf"]),
      dataBase64: z.string().min(16).max(12_000_000),
    }).optional(),
    latitude: z.number().min(-90).max(90).optional(),
    longitude: z.number().min(-180).max(180).optional(),
    accuracy: z.number().nonnegative().optional(),
    address: z.string().trim().max(300).optional(),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, parsed.error.issues[0].message, "VALIDATION_ERROR");
  const data = parsed.data;
  const dateIsValid = (value: string) => {
    const date = new Date(`${value}T00:00:00Z`);
    return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
  };
  if (!dateIsValid(data.fromDate) || !dateIsValid(data.toDate) || data.fromDate > data.toDate) {
    return fail(res, 400, "Leave dates are invalid", "VALIDATION_ERROR");
  }
  if (data.fromDate < pakistanDateKey(new Date())) {
    return fail(res, 400, "Leave starts from today. Earlier dates cannot be selected.", "VALIDATION_ERROR");
  }
  const dayKeys = data.dayBreakdown.map((day) => day.date);
  if (new Set(dayKeys).size !== dayKeys.length || dayKeys.some((date) =>
    !dateIsValid(date) || date < data.fromDate || date > data.toDate
  )) return fail(res, 400, "Leave day breakdown is invalid", "VALIDATION_ERROR");
  const expectedDayKeys: string[] = [];
  for (
    let cursor = new Date(`${data.fromDate}T00:00:00Z`);
    cursor <= new Date(`${data.toDate}T00:00:00Z`);
    cursor.setUTCDate(cursor.getUTCDate() + 1)
  ) {
    expectedDayKeys.push(cursor.toISOString().slice(0, 10));
  }
  if (
    dayKeys.length !== expectedDayKeys.length ||
    expectedDayKeys.some((date) => !dayKeys.includes(date))
  ) return fail(res, 400, "Leave day breakdown must include every date in the requested range", "VALIDATION_ERROR");
  const leaveSpan = calendarDaysBetween(data.fromDate, data.toDate);
  if (data.category === "CL" && leaveSpan > 4 && !data.executiveExtension) {
    return fail(res, 400, "Casual leave cannot exceed 4 calendar days, including Sundays and gazetted holidays. A longer extension needs GM, Admin, or Director approval.", "LEAVE_EXTENSION_APPROVAL_REQUIRED");
  }
  if (data.category === "SL" && leaveSpan > 4) {
    return fail(res, 400, "Sick leave cannot be more than 4 calendar days.", "LEAVE_DURATION_EXCEEDED");
  }
  if (!["CL", "SL", "STL"].includes(data.category) && leaveSpan > 5) {
    return fail(res, 400, "Continuous leave cannot exceed 5 calendar days", "LEAVE_DURATION_EXCEEDED");
  }
  if (leaveSpan > 31) return fail(res, 400, "Leave cannot exceed 31 calendar days", "LEAVE_DURATION_EXCEEDED");

  const policyRecord = await LeavePolicy.findOne({ key: "company" }).lean();
  const holidays: string[] = policyRecord?.holidays || [];
  if (expectedDayKeys.some((date) => holidays.includes(date))) {
    return fail(res, 400, "Leave cannot be applied on a company or gazetted holiday.", "LEAVE_HOLIDAY_LOCKED");
  }
  if (data.category === "STL") {
    if (data.fromDate !== data.toDate || !data.fromTime || !data.toTime ||
        data.dayBreakdown.some((day) => day.part !== null)) {
      return fail(res, 400, "STL requires one date and start and end times", "VALIDATION_ERROR");
    }
    const toMinutes = (time: string) => { const [h, m] = time.split(":").map(Number); return h * 60 + m; };
    const start = toMinutes(data.fromTime);
    const end = toMinutes(data.toTime);
    const weekday = new Date(`${data.fromDate}T00:00:00Z`).getUTCDay();
    if (weekday === 0 || holidays.includes(data.fromDate) || start < 540 || end > 1080 || end <= start) {
      return fail(res, 400, "STL must be on a scheduled working day between 9 AM and 6 PM", "VALIDATION_ERROR");
    }
  } else {
    if (data.fromTime || data.toTime) {
      return fail(res, 400, "Full-day leave cannot include short-time hours", "VALIDATION_ERROR");
    }
    if (data.dayBreakdown.some((day) => day.part === null)) {
      return fail(res, 400, "Every calendar date must include a leave part", "VALIDATION_ERROR");
    }
    if (!policyRecord?.active) return fail(res, 409, "Leave policy not configured. Contact the Director.", "LEAVE_POLICY_NOT_CONFIGURED");
    const requestedByYear = new Map<number, number>();
    for (const day of data.dayBreakdown) {
      if (!day.part) continue;
      const year = Number(day.date.slice(0, 4));
      requestedByYear.set(year, (requestedByYear.get(year) || 0) + (day.part === "fullDay" ? 1 : 0.5));
    }
    for (const [year, requestedDays] of requestedByYear.entries()) {
      const range = { fromDate: { $lte: `${year}-12-31` }, toDate: { $gte: `${year}-01-01` } };
      const reserved = await LeaveApplication.find({
        user: req.auth!.userId,
        category: data.category,
        status: { $in: ["Pending", "Approved"] },
        ...(existingId ? { _id: { $ne: existingId } } : {}),
        ...range,
      }).lean();
      const usedDays = leaveDaysForApplications(reserved, year);
      const entitlement = Number(entitlementsForUser(policyRecord, req.auth!.userId)[data.category as "CL" | "SL" | "EOL"]);
      if (requestedDays > Math.max(0, entitlement - usedDays)) {
        return fail(res, 409, `Requested days exceed the available ${data.category} balance for ${year}`, "LEAVE_BALANCE_EXCEEDED");
      }
    }
  }

  const pendingLeave = await LeaveApplication.exists({
    user: req.auth!.userId,
    status: "Pending",
    ...(existingId ? { _id: { $ne: existingId } } : {}),
  });
  if (pendingLeave) {
    return fail(res, 409, "You already have a leave waiting for approval. You can apply again after it is approved or rejected.", "LEAVE_ALREADY_PENDING");
  }
  const requestedDates = data.category === "STL"
    ? [data.fromDate]
    : data.dayBreakdown.map((day) => day.date);
  const approvedLeaves = await LeaveApplication.find({
    user: req.auth!.userId,
    status: "Approved",
  }).select("fromDate toDate dayBreakdown").lean();
  const approvedDates = new Set<string>();
  for (const application of approvedLeaves) {
    for (const date of leaveCoveredDates(application)) approvedDates.add(date);
  }
  if (requestedDates.some((date) => approvedDates.has(date))) {
    return fail(res, 409, "These dates already have an approved leave. You cannot apply for another leave, including a half day or a different leave type, on the same day.", "LEAVE_DATE_CONFLICT");
  }
  const requestedDays = pairedHalfLeaveDays(data.dayBreakdown.map((day) => day.part));
  let doctorNote: { publicId: string; secureUrl: string; originalName: string } | undefined;
  if (data.doctorAttachment) {
    if (!env.cloudinary.cloudName || !env.cloudinary.apiKey || !env.cloudinary.apiSecret) {
      return fail(res, 503, "Doctor attachment storage is not configured", "SERVICE_UNAVAILABLE");
    }
    const uploaded = await new Promise<any>((resolve, reject) => {
      const stream = cloudinary.uploader.upload_stream(
        { folder: "ttb-leave", resource_type: "auto" },
        (error, result) => error ? reject(error) : resolve(result),
      );
      stream.end(Buffer.from(data.doctorAttachment!.dataBase64, "base64"));
    });
    doctorNote = { publicId: uploaded.public_id, secureUrl: uploaded.secure_url, originalName: data.doctorAttachment.fileName };
  }
  const {
    doctorAttachment: _doctorAttachment,
    executiveExtension: _executiveExtension,
    latitude,
    longitude,
    accuracy,
    address,
    ...leaveFields
  } = data;
  const leavePayload = {
    ...leaveFields,
    ...(latitude != null && longitude != null
      ? { submissionLocation: { latitude, longitude, accuracy, address } }
      : {}),
    executiveApprovalRequired: data.category === "CL" && leaveSpan > 4 || data.category === "SL" && leaveSpan > 4,
    ...(doctorNote ? { doctorNote } : {}),
    durationMinutes: data.category === "STL"
      ? (Number(data.toTime!.slice(0, 2)) * 60 + Number(data.toTime!.slice(3))) -
        (Number(data.fromTime!.slice(0, 2)) * 60 + Number(data.fromTime!.slice(3)))
      : undefined,
    status: "Pending",
  };
  const leave = existingId
    ? await LeaveApplication.findOneAndUpdate(
        { _id: existingId, user: req.auth!.userId, status: "Pending" },
        { $set: leavePayload },
        { new: true, runValidators: true },
      )
    : await LeaveApplication.create({
        user: req.auth!.userId,
        ...leavePayload,
        doctorNote,
      });
  if (!leave) return fail(res, 409, "Only your pending leave application can be edited", "CONFLICT");
  const applicant = await User.findById(req.auth!.userId).select("fullName employeeId role");
  const approvers = applicant?.role === "GM Admin"
    ? await User.find({ role: "CEO Super Admin", status: "Approved", _id: { $ne: req.auth!.userId } }).select("_id")
    : await approversForDuties(["leaveApproval", "employeeLeave", "staffLeave"], req.auth!.userId);
  await Notification.create([
    {
      recipient: req.auth!.userId,
      type: existingId ? "LEAVE_UPDATED" : "LEAVE_SUBMITTED",
      title: existingId ? "Leave dates updated" : "Leave submitted",
      message: existingId
        ? `${data.category} leave dates were updated and are awaiting approval.`
        : `${data.category} leave is awaiting approval.`,
    },
    ...approvers.map((approver) => ({
      recipient: approver._id,
      type: "LEAVE_APPROVAL_NEEDED",
      title: existingId ? "Leave dates changed" : "Leave approval needed",
      message: existingId
        ? `${applicant?.fullName || applicant?.employeeId || "An employee"} changed ${data.category} leave dates.`
        : `${applicant?.fullName || applicant?.employeeId || "An employee"} submitted ${data.category} leave for approval.`,
    })),
  ]);
  return ok(res, { ...leave.toObject(), requestedDays }, existingId ? 200 : 201);
}

operationsRoutes.post("/leave", requireAuth, requireRoles(...leaveApplicantRoles), (req, res) =>
  writeLeaveApplication(req, res),
);

operationsRoutes.patch("/leave/:id", requireAuth, requireRoles(...leaveApplicantRoles), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid leave application ID", "VALIDATION_ERROR");
  const existing = await LeaveApplication.findOne({
    _id: req.params.id,
    user: req.auth!.userId,
    status: "Pending",
  }).select("_id");
  if (!existing) return fail(res, 409, "Only your pending leave application can be edited", "CONFLICT");
  return writeLeaveApplication(req, res, String(req.params.id));
});

operationsRoutes.get("/leave", requireAuth, async (req, res) => {
  const canViewAll = req.auth!.role === "CEO Super Admin"
    || hasAnyDuty(req, ["leaveApproval", "employeeLeave", "staffLeave"]);
  const filter: Record<string, unknown> = canViewAll ? {} : { user: req.auth!.userId };
  if (req.query.status) filter.status = req.query.status;
  return ok(res, await LeaveApplication.find(filter).sort({ createdAt: -1 }).limit(100).populate("user", "fullName employeeId role"));
});

operationsRoutes.post("/leave/:id/cancel", requireAuth, async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid leave application ID", "VALIDATION_ERROR");
  const application = await LeaveApplication.findOneAndUpdate(
    { _id: req.params.id, user: req.auth!.userId, status: "Pending" },
    { $set: { status: "Cancelled" } },
    { new: true },
  );
  if (!application) return fail(res, 409, "Only your pending leave application can be cancelled", "CONFLICT");
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "LEAVE_CANCELLED",
    targetRecord: application._id.toString(),
    previousValue: { status: "Pending" },
    newValue: { status: "Cancelled" },
    device: req.auth!.deviceId,
  });
  return ok(res, application);
});

operationsRoutes.post("/leave/:id/change-request", requireAuth, async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid leave application ID", "VALIDATION_ERROR");
  const parsed = z.object({ reason: z.string().trim().min(3).max(500) }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "A reason is required to change an approved leave plan", "VALIDATION_ERROR");
  const application = await LeaveApplication.findOneAndUpdate(
    { _id: req.params.id, user: req.auth!.userId, status: "Approved", calendarLocked: true, "changeRequest.status": { $ne: "Pending" } },
    { $set: { changeRequest: { status: "Pending", reason: parsed.data.reason, requestedAt: new Date() } } },
    { new: true },
  );
  if (!application) return fail(res, 409, "Approved leave is locked. Ask GM, Admin, or Director to approve a change.", "LEAVE_CALENDAR_LOCKED");
  const approvers = await approversForDuties(["leaveApproval", "employeeLeave", "staffLeave"]);
  if (approvers.length) {
    await Notification.create(approvers.map((approver) => ({
      recipient: approver._id,
      type: "LEAVE_CHANGE_REQUEST",
      title: "Leave change needs approval",
      message: "An employee asked to change a locked leave plan.",
    })));
  }
  return ok(res, application);
});

operationsRoutes.post("/leave/:id/decision", requireAuth, allowRoleOrDuty(["CEO Super Admin"], ["leaveApproval", "employeeLeave", "staffLeave"]), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid leave application ID", "VALIDATION_ERROR");
  const parsed = z.object({
    decision: z.enum(["Approved", "Rejected"]),
    reason: z.string().trim().max(500).nullish(),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid leave decision", "VALIDATION_ERROR");
  if (parsed.data.decision === "Rejected" && !parsed.data.reason) return fail(res, 400, "A rejection reason is required", "VALIDATION_ERROR");
  const leave = await LeaveApplication.findById(req.params.id).populate("user", "fullName role");
  if (!leave || leave.status !== "Pending") return fail(res, 409, "Leave request already finalized", "CONFLICT");
  const user = leave.user as unknown as { _id: mongoose.Types.ObjectId; role: string };
  if (user._id.equals(req.auth!.userId)) return fail(res, 403, "You cannot decide your own leave request", "FORBIDDEN");
  if (user.role === "GM Admin" && req.auth!.role !== "CEO Super Admin") return fail(res, 403, "GM Admin leave requires Director approval", "FORBIDDEN");
  if (req.auth!.role !== "CEO Super Admin" && !req.auth!.authorities.includes("leaveApproval")) {
    const staffLeave = ["Tentative Sheet Admin", "Store Keeper"].includes(user.role);
    if (staffLeave && !req.auth!.authorities.includes("staffLeave")) {
      return fail(res, 403, "Staff leave approval duty is required", "FORBIDDEN");
    }
    if (!staffLeave && !req.auth!.authorities.includes("employeeLeave")) {
      return fail(res, 403, "Employee leave approval duty is required", "FORBIDDEN");
    }
  }
  if (parsed.data.decision === "Approved" && leave.category !== "STL") {
    const policy = await LeavePolicy.findOne({ key: "company" }).lean();
    if (!policy?.active) {
      return fail(res, 409, "Leave policy not configured. Contact the Director.", "LEAVE_POLICY_NOT_CONFIGURED");
    }
    const firstYear = Number(leave.fromDate.slice(0, 4));
    const lastYear = Number((leave.toDate || leave.fromDate).slice(0, 4));
    for (let year = firstYear; year <= lastYear; year++) {
      const requestedDays = leaveDaysForYear(leave, year);
      if (requestedDays === 0) continue;
      const range = {
        fromDate: { $lte: `${year}-12-31` },
        toDate: { $gte: `${year}-01-01` },
      };
      const approved = await LeaveApplication.find({
        user: user._id,
        category: leave.category,
        status: "Approved",
        ...range,
      }).lean();
      const usedDays = leaveDaysForApplications(approved, year);
      const entitlement = Number(entitlementsForUser(policy, user._id)[leave.category as "CL" | "SL" | "EOL"]);
      if (requestedDays > Math.max(0, entitlement - usedDays)) {
        return fail(res, 409, `Requested days exceed the available ${leave.category} balance for ${year}`, "LEAVE_BALANCE_EXCEEDED");
      }
    }
  }
  const previousStatus = leave.status;
  const finalized = await LeaveApplication.findOneAndUpdate(
    { _id: leave._id, status: "Pending" },
    {
      $set: {
        status: parsed.data.decision,
        approver: req.auth!.userId,
        reasonForDecision: parsed.data.reason,
        decidedAt: new Date(),
        calendarLocked: parsed.data.decision === "Approved",
      },
    },
    { new: true },
  );
  if (!finalized) return fail(res, 409, "Leave request already finalized", "CONFLICT");
  await AuditLog.create({ user: req.auth!.userId, role: req.auth!.role, action: `LEAVE_${parsed.data.decision.toUpperCase()}`, targetRecord: leave._id.toString(), previousValue: { status: previousStatus }, newValue: { status: finalized.status }, reason: parsed.data.reason, device: req.auth!.deviceId });
  await Notification.create({ recipient: user._id, type: `LEAVE_${parsed.data.decision.toUpperCase()}`, title: `Leave ${parsed.data.decision.toLowerCase()}`, message: parsed.data.reason || `Your leave was ${parsed.data.decision.toLowerCase()}.` });
  const response = await LeaveApplication.findById(finalized._id)
    .populate("user", "fullName employeeId role")
    .populate("approver", "fullName")
    .lean();
  return ok(res, {
    ...response,
    requestedDays: leaveDaysForYear(response, new Date().getFullYear()),
  });
});

operationsRoutes.post("/sheets", requireAuth, allowRoleOrDuty(["Tentative Sheet Admin", "CEO Super Admin"], "tentativeSheet"), async (req, res) => {
  const parsed = z.object({
    dateFor: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    cbre: z.string().trim().min(1).max(100),
    content: z.record(z.string(), z.unknown()),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Sheet data is invalid", "VALIDATION_ERROR");
  const date = new Date(`${parsed.data.dateFor}T00:00:00Z`);
  if (Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== parsed.data.dateFor) {
    return fail(res, 400, "Sheet date is invalid", "VALIDATION_ERROR");
  }
  const sheet = await TentativeSheet.create({ ...parsed.data, preparedBy: req.auth!.userId, content: parsed.data.content || {} });
  await TentativeSheetVersion.create({ sheet: sheet._id, version: 1, content: sheet.content, savedBy: req.auth!.userId });
  return ok(res, sheet, 201);
});

operationsRoutes.put("/sheets/:id", requireAuth, allowRoleOrDuty(["Tentative Sheet Admin", "CEO Super Admin"], "tentativeSheet"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid sheet ID", "VALIDATION_ERROR");
  const parsed = z.object({
    dateFor: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
    cbre: z.string().trim().min(1).max(100).optional(),
    content: z.record(z.string(), z.unknown()),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Sheet data is invalid", "VALIDATION_ERROR");
  const sheet = await TentativeSheet.findById(req.params.id);
  if (!sheet) return fail(res, 404, "Sheet not found", "NOT_FOUND");
  if (sheet.status !== "Draft") return fail(res, 409, "Published sheets cannot be edited", "CONFLICT");
  if (parsed.data.dateFor) {
    const date = new Date(`${parsed.data.dateFor}T00:00:00Z`);
    if (Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== parsed.data.dateFor) {
      return fail(res, 400, "Sheet date is invalid", "VALIDATION_ERROR");
    }
  }
  sheet.set(parsed.data);
  await sheet.save();
  const count = await TentativeSheetVersion.countDocuments({ sheet: sheet._id });
  await TentativeSheetVersion.create({ sheet: sheet._id, version: count + 1, content: sheet.content, savedBy: req.auth!.userId });
  return ok(res, sheet);
});

operationsRoutes.post("/sheets/:id/publish", requireAuth, allowRoleOrDuty(["Tentative Sheet Admin", "CEO Super Admin"], "tentativeSheet"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid sheet ID", "VALIDATION_ERROR");
  const sheet = await TentativeSheet.findById(req.params.id);
  if (!sheet) return fail(res, 404, "Sheet not found", "NOT_FOUND");
  if (sheet.status !== "Draft" || !sheet.pdf?.secureUrl) {
    return fail(res, 409, "Save a PDF draft before publishing", "SHEET_NOT_READY");
  }
  sheet.status = "Published";
  sheet.publishedAt = new Date();
  await sheet.save();
  const employees = await User.find({ status: "Approved" }).select("_id").lean();
  if (employees.length) {
    await Notification.insertMany(employees.map((employee) => ({
      recipient: employee._id,
      type: "SHEET_PUBLISHED",
      title: "Tentative Sheet published",
      message: `A new movement sheet for ${sheet.dateFor} is available.`,
    })));
  }
  return ok(res, sheet);
});

operationsRoutes.post("/sheets/:id/pdf", requireAuth, allowRoleOrDuty(["Tentative Sheet Admin", "CEO Super Admin"], "tentativeSheet"), upload.single("pdf"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid sheet ID", "VALIDATION_ERROR");
  if (!req.file || req.file.mimetype !== "application/pdf") {
    return fail(res, 400, "A generated PDF is required", "INVALID_FILE");
  }
  if (!env.cloudinary.cloudName || !env.cloudinary.apiKey || !env.cloudinary.apiSecret) {
    return fail(res, 503, "Cloudinary is not configured", "SERVICE_UNAVAILABLE");
  }
  const sheet = await TentativeSheet.findById(req.params.id);
  if (!sheet || sheet.status !== "Draft") return fail(res, 409, "Draft sheet not found", "CONFLICT");
  const uploaded = await new Promise<any>((resolve, reject) => {
    const stream = cloudinary.uploader.upload_stream({
      folder: "ttb-sheets",
      public_id: sheet._id.toString(),
      resource_type: "raw",
      overwrite: true,
    }, (error, result) => error ? reject(error) : resolve(result));
    stream.end(req.file!.buffer);
  });
  sheet.pdf = {
    publicId: uploaded.public_id,
    secureUrl: uploaded.secure_url,
    resourceType: uploaded.resource_type,
    format: uploaded.format,
    bytes: uploaded.bytes,
    uploadedAt: new Date(),
  };
  await sheet.save();
  return ok(res, sheet);
});

operationsRoutes.get("/sheets/:id/versions", requireAuth, allowRoleOrDuty(["Tentative Sheet Admin", "CEO Super Admin"], "tentativeSheet"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid sheet ID", "VALIDATION_ERROR");
  const versions = await TentativeSheetVersion.find({ sheet: req.params.id })
    .sort({ version: -1 })
    .populate("savedBy", "fullName")
    .lean();
  return ok(res, versions);
});

operationsRoutes.post("/sheets/:id/archive", requireAuth, allowRoleOrDuty(["Tentative Sheet Admin", "CEO Super Admin"], "tentativeSheet"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid sheet ID", "VALIDATION_ERROR");
  const sheet = await TentativeSheet.findOneAndUpdate(
    { _id: req.params.id, status: { $ne: "Archived" } },
    { $set: { status: "Archived" } },
    { new: true },
  );
  if (!sheet) return fail(res, 404, "Sheet not found", "NOT_FOUND");
  return ok(res, sheet);
});

operationsRoutes.get("/sheets", requireAuth, async (req, res) => {
  const canManage = ["Tentative Sheet Admin", "CEO Super Admin"].includes(req.auth!.role)
    || req.auth!.authorities.includes("tentativeSheet");
  const filter = canManage ? { status: { $ne: "Archived" } } : { status: "Published" };
  const sheets = await TentativeSheet.find(filter)
    .sort({ dateFor: -1 })
    .populate("preparedBy", "fullName")
    .lean();
  const revisions = await TentativeSheetVersion.aggregate([
    { $match: { sheet: { $in: sheets.map((sheet) => sheet._id) } } },
    { $group: { _id: "$sheet", revision: { $max: "$version" } } },
  ]);
  const revisionBySheet = new Map(
    revisions.map((entry) => [entry._id.toString(), entry.revision]),
  );
  return ok(res, sheets.map((sheet) => ({
    ...sheet,
    revision: revisionBySheet.get(sheet._id.toString()) || 1,
  })));
});

async function inUseStockByItem() {
  const openIssues = await ItemIssue.find({
    status: { $in: ["Issued", "Partially Returned"] },
    $or: [
      { disposition: "Returnable" },
      { disposition: "Consumable" },
      { disposition: { $exists: false } },
      { disposition: null },
    ],
  }).select("item quantity returnedQuantity").lean();
  const totals = new Map<string, number>();
  for (const issue of openIssues) {
    const itemId = issue.item?.toString();
    if (!itemId) continue;
    const left = Math.max(0, (issue.quantity || 0) - (issue.returnedQuantity || 0));
    totals.set(itemId, (totals.get(itemId) || 0) + left);
  }
  return totals;
}

function returnTitle(condition: string) {
  if (condition === "Damaged") return "Damaged";
  if (condition === "Lost") return "Lost";
  if (condition === "InUse") return "In use";
  if (condition === "Used") return "Used";
  return "Returned";
}

operationsRoutes.get("/inventory", requireAuth, allowRoleOrDuty(["CEO Super Admin", "Store Keeper"], ["store", "officeInventory"]), async (_req, res) => {
  const [items, inUse] = await Promise.all([
    InventoryItem.find().sort({ name: 1 }).lean(),
    inUseStockByItem(),
  ]);
  return ok(res, items.map((item) => ({
    _id: item._id.toString(),
    name: item.name || "Unnamed item",
    description: item.description || "",
    usableStock: item.usableStock ?? 0,
    damagedStock: item.damagedStock ?? 0,
    lostStock: item.lostStock ?? 0,
    inUseStock: inUse.get(item._id.toString()) || 0,
    updatedAt: item.updatedAt,
  })));
});

operationsRoutes.post("/inventory", requireAuth, allowRoleOrDuty(["CEO Super Admin", "Store Keeper"], ["store", "officeInventory"]), async (req, res) => {
  const parsed = z.object({ name: z.string().trim().min(1), description: z.string().optional(), openingStock: z.number().int().nonnegative().optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid inventory item", "VALIDATION_ERROR");
  const item = await InventoryItem.create({ name: parsed.data.name, description: parsed.data.description, usableStock: parsed.data.openingStock || 0 });
  if ((parsed.data.openingStock || 0) > 0) await StockTransaction.create({ item: item._id, quantity: parsed.data.openingStock, type: "Stock In", recordedBy: req.auth!.userId, recordedByRole: req.auth!.role });
  return ok(res, item, 201);
});

operationsRoutes.patch("/inventory/:id", requireAuth, allowRoleOrDuty(["CEO Super Admin", "Store Keeper"], ["store", "officeInventory"]), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid inventory item ID", "VALIDATION_ERROR");
  const parsed = z.object({
    name: z.string().trim().min(1).max(120),
    description: z.string().trim().max(500),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid inventory item", "VALIDATION_ERROR");
  const item = await InventoryItem.findById(req.params.id);
  if (!item) return fail(res, 404, "Inventory item not found", "NOT_FOUND");
  const previousValue = { name: item.name, description: item.description || "" };
  item.name = parsed.data.name;
  item.description = parsed.data.description;
  try {
    await item.save();
  } catch (error) {
    if (typeof error === "object" && error !== null && "code" in error && error.code === 11000) {
      return fail(res, 409, "An item with this name already exists", "CONFLICT");
    }
    throw error;
  }
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "INVENTORY_ITEM_UPDATED",
    targetRecord: item._id.toString(),
    previousValue,
    newValue: { name: item.name, description: item.description || "" },
    device: req.auth!.deviceId,
  });
  return ok(res, {
    _id: item._id.toString(),
    name: item.name,
    description: item.description || "",
    usableStock: item.usableStock ?? 0,
    damagedStock: item.damagedStock ?? 0,
    lostStock: item.lostStock ?? 0,
  });
});

operationsRoutes.post("/inventory/:id/transaction", requireAuth, allowRoleOrDuty(["CEO Super Admin", "Store Keeper"], ["store", "officeInventory"]), async (req, res) => {
  const parsed = z.object({ type: z.enum(["Stock In", "Stock Out", "Issue", "Damage", "Lost"]), quantity: z.number().int().positive(), employeeId: z.string().optional(), notes: z.string().optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid stock transaction", "VALIDATION_ERROR");
  const item = await InventoryItem.findById(req.params.id);
  if (!item) return fail(res, 404, "Inventory item not found", "NOT_FOUND");
  if (["Stock Out", "Issue", "Damage", "Lost"].includes(parsed.data.type) && item.usableStock < parsed.data.quantity) return fail(res, 409, "Insufficient usable stock", "NEGATIVE_STOCK");
  if (parsed.data.type === "Stock In") item.usableStock += parsed.data.quantity;
  else if (parsed.data.type === "Issue" || parsed.data.type === "Stock Out") item.usableStock -= parsed.data.quantity;
  else if (parsed.data.type === "Damage") { item.usableStock -= parsed.data.quantity; item.damagedStock += parsed.data.quantity; }
  else if (parsed.data.type === "Lost") { item.usableStock -= parsed.data.quantity; item.lostStock += parsed.data.quantity; }
  await item.save();
  const employee = parsed.data.employeeId ? await User.findById(parsed.data.employeeId) : null;
  const transaction = await StockTransaction.create({ item: item._id, quantity: parsed.data.quantity, type: parsed.data.type, employee: employee?._id, recordedBy: req.auth!.userId, recordedByRole: req.auth!.role, notes: parsed.data.notes });
  await AuditLog.create({ user: req.auth!.userId, role: req.auth!.role, action: "STOCK_TRANSACTION", targetRecord: item._id.toString(), previousValue: null, newValue: { type: parsed.data.type, quantity: parsed.data.quantity, usableStock: item.usableStock }, reason: parsed.data.notes, device: req.auth!.deviceId });
  return ok(res, transaction, 201);
});

function storeRoleLabel(role: string | undefined) {
  if (role === "GM Admin") return "GM";
  if (role === "CEO Super Admin") return "Director";
  return role || "Employee";
}

async function issueRecords(filter: Record<string, unknown>) {
  const issues = await ItemIssue.find(filter)
    .populate("item", "name description usableStock damagedStock lostStock")
    .populate("employee", "fullName employeeId role")
    .populate("issuedBy", "fullName")
    .sort({ createdAt: -1 })
    .limit(500)
    .lean();
  const returns = await ItemReturn.find({ issue: { $in: issues.map((issue) => issue._id) } })
    .select("issue quantity condition notes createdAt")
    .sort({ createdAt: 1 })
    .lean();
  const returnsByIssue = new Map<string, typeof returns>();
  for (const itemReturn of returns) {
    const issueId = itemReturn.issue?.toString();
    if (!issueId) continue;
    const rows = returnsByIssue.get(issueId) || [];
    rows.push(itemReturn);
    returnsByIssue.set(issueId, rows);
  }
  return issues.map((issue) => {
    const item = issue.item && typeof issue.item === "object" ? issue.item : null;
    const employee = issue.employee && typeof issue.employee === "object" ? issue.employee : null;
    const history = returnsByIssue.get(issue._id.toString()) || [];
    const counts = { returned: 0, damaged: 0, lost: 0, used: 0 };
    for (const row of history) {
      if (row.condition === "Damaged") counts.damaged += row.quantity || 0;
      else if (row.condition === "Lost") counts.lost += row.quantity || 0;
      else if (row.condition === "Used") counts.used += row.quantity || 0;
      else if (row.condition !== "InUse") counts.returned += row.quantity || 0;
    }
    const quantity = issue.quantity ?? 0;
    const returnedQuantity = issue.returnedQuantity ?? 0;
    const disposition = issue.disposition || "Returnable";
    return {
      _id: issue._id.toString(),
      quantity,
      returnedQuantity,
      returnedCount: counts.returned,
      damagedCount: counts.damaged,
      lostCount: counts.lost,
      usedCount: counts.used,
      inUseCount: disposition === "Permanent" ? 0 : Math.max(0, quantity - returnedQuantity),
      status: issue.status || "Issued",
      disposition,
      purpose: issue.purpose || "",
      issuedAt: issue.createdAt,
      item: {
        _id: item?._id?.toString?.() || "unknown",
        name: item?.name || "Unknown item",
      },
      employee: {
        _id: employee?._id?.toString?.() || "unknown",
        fullName: employee?.fullName || "Unknown person",
        employeeId: employee?.employeeId || "",
        role: storeRoleLabel(employee && "role" in employee ? String(employee.role || "") : ""),
      },
      history: history.map((row) => ({
        quantity: row.quantity || 0,
        title: returnTitle(row.condition || "Returned"),
        notes: row.notes || "",
        at: row.createdAt,
      })),
      updatedAt: issue.updatedAt,
    };
  });
}

operationsRoutes.get("/inventory/employees", requireAuth, allowRoleOrDuty(["CEO Super Admin", "Store Keeper"], ["store", "officeInventory"]), async (_req, res) => {
  const people = await User.find({ status: "Approved" })
    .select("fullName employeeId role")
    .sort({ fullName: 1 })
    .limit(500)
    .lean();
  return ok(res, people.map((person) => ({
    _id: person._id.toString(),
    fullName: person.fullName || "Unknown person",
    employeeId: person.employeeId || "",
    role: storeRoleLabel(person.role),
  })));
});

operationsRoutes.get("/inventory/issues", requireAuth, allowRoleOrDuty(["CEO Super Admin", "Store Keeper"], ["store", "officeInventory"]), async (req, res) => {
  const filter = req.query.open === "true"
    ? {
        disposition: { $in: ["Returnable", "Consumable"] },
        $expr: { $gt: ["$quantity", { $ifNull: ["$returnedQuantity", 0] }] },
      }
    : {};
  return ok(res, await issueRecords(filter));
});

operationsRoutes.get("/inventory/my-issues", requireAuth, async (req, res) => {
  return ok(res, await issueRecords({ employee: req.auth!.userId }));
});

operationsRoutes.post("/inventory/:id/issues", requireAuth, allowRoleOrDuty(["CEO Super Admin", "Store Keeper"], ["store", "officeInventory"]), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid inventory item ID", "VALIDATION_ERROR");
  const parsed = z.object({
    employeeId: z.string().min(1),
    quantity: z.number().int().positive(),
    expectedReturnDate: z.string().datetime().optional(),
    purpose: z.string().trim().min(1).max(500),
    disposition: z.enum(["Returnable", "Permanent", "Consumable"]),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid item issue", "VALIDATION_ERROR");
  if (!mongoose.isValidObjectId(parsed.data.employeeId)) return fail(res, 400, "Invalid employee ID", "VALIDATION_ERROR");
  const [itemExists, employee] = await Promise.all([
    InventoryItem.exists({ _id: req.params.id }),
    User.findOne({ _id: parsed.data.employeeId, status: "Approved" }).select("_id"),
  ]);
  if (!itemExists) return fail(res, 404, "Inventory item not found", "NOT_FOUND");
  if (!employee) return fail(res, 404, "Approved person not found", "NOT_FOUND");

  const session = await mongoose.startSession();
  let issueId: mongoose.Types.ObjectId | undefined;
  let insufficientStock = false;
  try {
    await session.withTransaction(async () => {
      const item = await InventoryItem.findOneAndUpdate(
        { _id: req.params.id, usableStock: { $gte: parsed.data.quantity } },
        { $inc: { usableStock: -parsed.data.quantity } },
        { new: true, session },
      );
      if (!item) {
        insufficientStock = true;
        return;
      }
      const [issue] = await ItemIssue.create([{
        item: item._id,
        employee: employee._id,
        quantity: parsed.data.quantity,
        issuedBy: req.auth!.userId,
        expectedReturnDate: parsed.data.expectedReturnDate ? new Date(parsed.data.expectedReturnDate) : undefined,
        purpose: parsed.data.purpose,
        disposition: parsed.data.disposition,
        status: "Issued",
      }], { session });
      issueId = issue._id;
      await StockTransaction.create([{
        item: item._id,
        quantity: parsed.data.quantity,
        type: "Issue",
        employee: employee._id,
        recordedBy: req.auth!.userId,
        recordedByRole: req.auth!.role,
        notes: parsed.data.purpose,
      }], { session });
      await AuditLog.create([{
        user: req.auth!.userId,
        role: req.auth!.role,
        action: "INVENTORY_ITEM_ISSUED",
        targetRecord: issue._id.toString(),
        newValue: { item: item._id.toString(), employee: employee._id.toString(), quantity: parsed.data.quantity },
        reason: parsed.data.purpose,
        device: req.auth!.deviceId,
      }], { session });
    });
  } finally {
    await session.endSession();
  }
  if (insufficientStock) return fail(res, 409, "Insufficient usable stock", "NEGATIVE_STOCK");
  const issue = await ItemIssue.findById(issueId)
    .populate("item", "name description usableStock damagedStock lostStock")
    .populate("employee", "fullName employeeId")
    .populate("issuedBy", "fullName");
  return ok(res, issue, 201);
});

operationsRoutes.post("/inventory/issues/:issueId/returns", requireAuth, allowRoleOrDuty(["CEO Super Admin", "Store Keeper"], ["store", "officeInventory"]), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.issueId)) return fail(res, 400, "Invalid issue ID", "VALIDATION_ERROR");
  const issued = await ItemIssue.findById(req.params.issueId).select("disposition");
  if (issued?.disposition === "Permanent") {
    return fail(res, 409, "Permanent items cannot be returned", "CONFLICT");
  }
  const parsed = z.object({
    quantity: z.number().int().positive(),
    condition: z.enum(["Good", "Returned", "Damaged", "Lost", "InUse", "Used"]),
    notes: z.string().trim().max(500).optional(),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid item return", "VALIDATION_ERROR");
  const condition = parsed.data.condition === "Good" ? "Returned" : parsed.data.condition;
  if (condition === "Used" && issued?.disposition !== "Consumable") {
    return fail(res, 409, "Used can be recorded only for consumable items", "CONFLICT");
  }

  const session = await mongoose.startSession();
  let returnId: mongoose.Types.ObjectId | undefined;
  let returnError: "not_found" | "exceeds_outstanding" | undefined;
  try {
    await session.withTransaction(async () => {
      const issue = await ItemIssue.findById(req.params.issueId).session(session);
      if (!issue) {
        returnError = "not_found";
        return;
      }
      if (parsed.data.quantity > issue.quantity - issue.returnedQuantity) {
        returnError = "exceeds_outstanding";
        return;
      }
      const item = await InventoryItem.findById(issue.item).session(session);
      if (!item) {
        returnError = "not_found";
        return;
      }

      const staysInUse = condition === "InUse";
      if (!staysInUse) {
        issue.returnedQuantity += parsed.data.quantity;
        issue.status = issue.returnedQuantity === issue.quantity ? "Returned" : "Partially Returned";
        await issue.save({ session });
        if (condition === "Returned") item.usableStock += parsed.data.quantity;
        if (condition === "Damaged") item.damagedStock += parsed.data.quantity;
        if (condition === "Lost") item.lostStock += parsed.data.quantity;
        await item.save({ session });
      }
      const title = returnTitle(condition);
      const note = [title, parsed.data.notes].filter(Boolean).join(". ");
      const [itemReturn] = await ItemReturn.create([{
        issue: issue._id,
        quantity: parsed.data.quantity,
        condition,
        receivedBy: req.auth!.userId,
        notes: parsed.data.notes,
      }], { session });
      returnId = itemReturn._id;
      await StockTransaction.create([{
        item: item._id,
        quantity: parsed.data.quantity,
        type: staysInUse ? "In Use" : condition === "Damaged" ? "Damage" : condition === "Lost" ? "Lost" : condition === "Used" ? "Used" : "Return",
        employee: issue.employee,
        recordedBy: req.auth!.userId,
        recordedByRole: req.auth!.role,
        notes: note,
      }], { session });
      await AuditLog.create([{
        user: req.auth!.userId,
        role: req.auth!.role,
        action: staysInUse ? "INVENTORY_ITEM_IN_USE" : "INVENTORY_ITEM_RETURNED",
        targetRecord: issue._id.toString(),
        newValue: { quantity: parsed.data.quantity, condition: title, status: issue.status },
        reason: parsed.data.notes,
        device: req.auth!.deviceId,
      }], { session });
    });
  } finally {
    await session.endSession();
  }
  if (returnError === "not_found") return fail(res, 404, "Item issue not found", "NOT_FOUND");
  if (returnError === "exceeds_outstanding") return fail(res, 409, "Return quantity exceeds the outstanding issue quantity", "CONFLICT");
  const itemReturn = await ItemReturn.findById(returnId)
    .populate({ path: "issue", populate: [{ path: "item", select: "name" }, { path: "employee", select: "fullName employeeId" }] })
    .populate("receivedBy", "fullName");
  return ok(res, itemReturn, 201);
});

operationsRoutes.get("/expenses/advances", requireAuth, requireRoles("CEO Super Admin"), async (_req, res) => {
  const people = await User.find({ status: "Approved" })
    .select("fullName employeeId role advanceBalance")
    .sort({ fullName: 1 })
    .lean();
  return ok(res, people.map((person) => ({
    id: person._id,
    fullName: person.fullName,
    employeeId: person.employeeId || "",
    role: person.role,
    advanceBalance: Number(person.advanceBalance || 0),
  })));
});

operationsRoutes.patch("/expenses/advances/:userId", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.userId)) return fail(res, 400, "Invalid user ID", "VALIDATION_ERROR");
  const parsed = z.object({
    advanceBalance: z.coerce.number().min(0).max(1000000000),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Enter a valid advance balance.", "VALIDATION_ERROR");
  const user = await User.findOneAndUpdate(
    { _id: req.params.userId, status: "Approved" },
    { $set: { advanceBalance: parsed.data.advanceBalance } },
    { new: true },
  ).select("fullName employeeId role advanceBalance");
  if (!user) return fail(res, 404, "Approved user not found", "NOT_FOUND");
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "EXPENSE_ADVANCE_UPDATED",
    targetRecord: user._id.toString(),
    newValue: { advanceBalance: user.advanceBalance },
    device: req.auth!.deviceId,
  });
  return ok(res, {
    id: user._id,
    fullName: user.fullName,
    employeeId: user.employeeId || "",
    role: user.role,
    advanceBalance: Number(user.advanceBalance || 0),
  });
});

operationsRoutes.get("/expenses/my-advance", requireAuth, async (req, res) => {
  const user = await User.findById(req.auth!.userId).select("advanceBalance").lean();
  return ok(res, { advanceBalance: Number(user?.advanceBalance || 0) });
});

operationsRoutes.post("/expenses", requireAuth, upload.single("receipt"), async (req, res) => {
  const parsed = z.object({
    amount: z.coerce.number().positive().max(1000000000),
    expenseType: z.enum(["OPEX", "OEX", "CAPEX", "OTHER"]),
    category: z.string().trim().min(1).max(80),
    otherDetail: z.string().trim().max(200).optional(),
    description: z.string().trim().max(2000).optional(),
    expenseDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    advanceAmount: z.coerce.number().min(0).max(1000000000).optional(),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid expense data. Choose OPEX, CAPEX, or OTHER, then enter any company advance as an amount.", "VALIDATION_ERROR");
  const parsedDate = new Date(`${parsed.data.expenseDate}T00:00:00Z`);
  if (Number.isNaN(parsedDate.getTime()) || parsedDate.toISOString().slice(0, 10) !== parsed.data.expenseDate) {
    return fail(res, 400, "Expense date is invalid", "VALIDATION_ERROR");
  }
  if (parsed.data.category === "Other" && !parsed.data.otherDetail) {
    return fail(res, 400, "Enter what the other expense is", "VALIDATION_ERROR");
  }
  if (!req.file) return fail(res, 400, "Receipt is required", "VALIDATION_ERROR");
  if (!["image/jpeg", "image/png", "image/webp"].includes(req.file.mimetype)) return fail(res, 400, "Only JPEG, PNG or WebP receipts are allowed", "INVALID_FILE");
  if (!env.cloudinary.cloudName || !env.cloudinary.apiKey || !env.cloudinary.apiSecret) return fail(res, 503, "Cloudinary is not configured", "SERVICE_UNAVAILABLE");
  let uploaded: any;
  try {
    uploaded = await new Promise<any>((resolve, reject) => {
      const stream = cloudinary.uploader.upload_stream({ folder: "ttb-expenses", resource_type: "image" }, (error, result) => error ? reject(error) : resolve(result));
      stream.end(req.file!.buffer);
    });
  } catch {
    return fail(res, 503, "Receipt upload is unavailable.", "SERVICE_UNAVAILABLE");
  }
  const employeeAccount = await User.findById(req.auth!.userId).select("fullName employeeId advanceBalance");
  const advanceBalanceBefore = Number(employeeAccount?.advanceBalance || 0);
  const advanceApplied = Math.min(advanceBalanceBefore, parsed.data.amount);
  const advanceBalanceAfter = Math.max(0, advanceBalanceBefore - advanceApplied);
  const expense = await Expense.create({
    employee: req.auth!.userId, amount: parsed.data.amount, expenseType: parsed.data.expenseType,
    category: parsed.data.category,
    otherDetail: parsed.data.category === "Other" ? parsed.data.otherDetail : undefined,
    description: parsed.data.description, expenseDate: parsed.data.expenseDate, approvalStatus: "Pending",
    advanceApplied,
    advanceBalanceBefore,
    advanceBalanceAfter,
    receipt: { publicId: uploaded.public_id, secureUrl: uploaded.secure_url, resourceType: uploaded.resource_type, format: uploaded.format, bytes: uploaded.bytes, uploadedBy: req.auth!.userId, uploadedAt: new Date() },
  });
  if (employeeAccount && advanceApplied > 0) {
    const deducted = await User.findOneAndUpdate(
      { _id: employeeAccount._id, advanceBalance: { $gte: advanceApplied } },
      { $inc: { advanceBalance: -advanceApplied } },
      { new: true },
    );
    if (!deducted) {
      await Expense.deleteOne({ _id: expense._id });
      return fail(res, 409, "The advance balance changed. Submit the expense again.", "CONFLICT");
    }
  }
  const payable = parsed.data.amount - advanceApplied;
  const advanceNote = advanceApplied > 0
    ? ` Expense PKR ${parsed.data.amount}. Company advance PKR ${advanceApplied}. Payable PKR ${payable}.`
    : "";
  const approvers = await User.find({
    status: "Approved",
    _id: { $ne: req.auth!.userId },
    $or: [
      { role: "CEO Super Admin" },
      { grantedAuthorities: "expenseControl" },
    ],
  }).select("_id");
  const employee = employeeAccount;
  await Notification.create([
    {
      recipient: req.auth!.userId,
      type: "EXPENSE_SUBMITTED",
      title: "Expense submitted",
      message: `${parsed.data.expenseType} expense for ${parsed.data.category} is awaiting approval.${advanceNote}`,
    },
    ...approvers.map((approver) => ({
      recipient: approver._id,
      type: "EXPENSE_SUBMITTED",
      title: advanceApplied > 0 ? "Expense with company advance" : "Expense needs approval",
      message: `${employee?.fullName || "An employee"}${employee?.employeeId ? ` (${employee.employeeId})` : ""} submitted PKR ${parsed.data.amount}.${advanceNote}`,
    })),
  ]);
  return ok(res, expense, 201);
});

operationsRoutes.get("/expenses", requireAuth, async (req, res) => {
  const canViewAll = req.auth!.role === "CEO Super Admin"
    || req.auth!.authorities.includes("expenseControl");
  const filter = canViewAll ? {} : { employee: req.auth!.userId };
  return ok(res, await Expense.find(filter).sort({ createdAt: -1 }).limit(100)
    .populate("employee", "fullName employeeId role advanceBalance")
    .populate("approver", "fullName role")
    .populate("paidBy", "fullName role"));
});

operationsRoutes.post("/expenses/:id/decision", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "expenseControl"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid expense ID", "VALIDATION_ERROR");
  const parsed = z.object({
    decision: z.enum(["Approved", "Rejected"]),
    reason: z.string().trim().max(500).optional(),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid expense decision", "VALIDATION_ERROR");
  if (parsed.data.decision === "Rejected" && !parsed.data.reason) {
    return fail(res, 400, "A rejection reason is required", "VALIDATION_ERROR");
  }
  const existing = await Expense.findById(req.params.id);
  if (!existing || existing.approvalStatus !== "Pending") {
    return fail(res, 409, "Expense claim already finalized", "CONFLICT");
  }
  if (existing.employee.equals(req.auth!.userId)) {
    return fail(res, 403, "You cannot decide your own expense claim", "FORBIDDEN");
  }
  const updated = await Expense.findOneAndUpdate(
    { _id: existing._id, approvalStatus: "Pending" },
    {
      $set: {
        approvalStatus: parsed.data.decision,
        approver: req.auth!.userId,
        decidedAt: new Date(),
        decisionReason: parsed.data.reason,
      },
    },
    { new: true },
  ).populate("employee", "fullName employeeId");
  if (!updated) return fail(res, 409, "Expense claim already finalized", "CONFLICT");
  if (parsed.data.decision === "Rejected" && (existing.advanceApplied || 0) > 0) {
    await User.findByIdAndUpdate(existing.employee, { $inc: { advanceBalance: existing.advanceApplied } });
  }
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: `EXPENSE_${parsed.data.decision.toUpperCase()}`,
    targetRecord: updated._id.toString(),
    previousValue: { status: "Pending" },
    newValue: { status: parsed.data.decision },
    reason: parsed.data.reason,
    device: req.auth!.deviceId,
  });
  await Notification.create({
    recipient: existing.employee,
    type: `EXPENSE_${parsed.data.decision.toUpperCase()}`,
    title: `Expense ${parsed.data.decision.toLowerCase()}`,
    message: parsed.data.reason || `Your expense claim was ${parsed.data.decision.toLowerCase()}.`,
  });
  return ok(res, updated);
});

operationsRoutes.post("/expenses/:id/payment", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "expenseControl"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid expense ID", "VALIDATION_ERROR");
  const existing = await Expense.findById(req.params.id);
  if (!existing || existing.approvalStatus !== "Approved") {
    return fail(res, 409, "Only an approved expense can be marked paid", "CONFLICT");
  }
  const updated = await Expense.findOneAndUpdate(
    { _id: existing._id, approvalStatus: "Approved" },
    {
      $set: {
        approvalStatus: "Paid",
        paidAt: new Date(),
        paidBy: req.auth!.userId,
      },
    },
    { new: true },
  ).populate("employee", "fullName employeeId");
  if (!updated) return fail(res, 409, "Only an approved expense can be marked paid", "CONFLICT");
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "EXPENSE_PAID",
    targetRecord: updated._id.toString(),
    previousValue: { status: "Approved" },
    newValue: { status: "Paid", paidAt: updated.paidAt },
    device: req.auth!.deviceId,
  });
  await Notification.create({
    recipient: existing.employee,
    type: "EXPENSE_PAID",
    title: "Expense paid",
    message: `Your ${existing.expenseType} expense of PKR ${existing.amount} was marked paid.`,
  });
  return ok(res, updated);
});

operationsRoutes.post("/notifications/device", requireAuth, async (req, res) => {
  const parsed = z.object({ token: z.string().trim().min(20).max(4096) }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "A valid notification token is required", "VALIDATION_ERROR");
  await User.updateOne(
    { _id: req.auth!.userId },
    { $addToSet: { fcmTokens: parsed.data.token } },
  );
  return ok(res, { registered: true });
});

operationsRoutes.get("/notifications", requireAuth, async (req, res) => {
  return ok(res, await Notification.find({ recipient: req.auth!.userId }).sort({ createdAt: -1 }).limit(100));
});

operationsRoutes.post("/notifications/:id/read", requireAuth, async (req, res) => {
  const notification = await Notification.findOneAndUpdate({ _id: req.params.id, recipient: req.auth!.userId }, { readAt: new Date() }, { new: true });
  if (!notification) return fail(res, 404, "Notification not found", "NOT_FOUND");
  return ok(res, notification);
});

operationsRoutes.get("/audit", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "securityLogs"), async (req, res) => {
  const page = Math.max(1, Number(req.query.page || 1));
  const limit = Math.min(100, Math.max(1, Number(req.query.limit || 20)));
  const [items, total] = await Promise.all([
    AuditLog.find().sort({ createdAt: -1 }).skip((page - 1) * limit).limit(limit),
    AuditLog.countDocuments(),
  ]);
  return ok(res, { items, pagination: { page, limit, total } });
});

function addSheet(workbook: ExcelJS.Workbook, name: string, rows: unknown[][]) {
  const sheet = workbook.addWorksheet(name);
  for (const row of rows) sheet.addRow(row.map((value) => value == null ? "" : String(value)));
}

operationsRoutes.get("/exports/attendance-people", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "attendanceSheet"), async (_req, res) => {
  const people = await attendanceRoster();
  return ok(res, people.map((person) => ({
    id: person._id,
    fullName: person.fullName,
    employeeId: person.employeeId || "",
    role: person.role === "CEO Super Admin" ? "Director" : person.role,
  })));
});

operationsRoutes.get("/exports/attendance-sheet", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "attendanceSheet"), async (req, res) => {
  const year = Number(req.query.year);
  const month = Number(req.query.month);
  const scope = req.query.scope === "admins" || req.query.scope === "selected" ? req.query.scope : "all";
  const ids = typeof req.query.ids === "string"
    ? req.query.ids.split(",").map((id) => id.trim()).filter((id) => mongoose.isValidObjectId(id))
    : [];
  if (!Number.isInteger(year) || year < 2020 || year > 2100 || !Number.isInteger(month) || month < 1 || month > 12) {
    return fail(res, 400, "Choose a valid month and year", "VALIDATION_ERROR");
  }
  if (scope === "selected" && !ids.length) {
    return fail(res, 400, "Select at least one person", "VALIDATION_ERROR");
  }
  const dateKey = /^\d{4}-\d{2}-\d{2}$/;
  const from = typeof req.query.from === "string" && dateKey.test(req.query.from) ? req.query.from : undefined;
  const to = typeof req.query.to === "string" && dateKey.test(req.query.to) ? req.query.to : undefined;
  const monthStart = `${year}-${String(month).padStart(2, "0")}-01`;
  const monthEnd = `${year}-${String(month).padStart(2, "0")}-${String(new Date(Date.UTC(year, month, 0)).getUTCDate()).padStart(2, "0")}`;
  if ((from && !to) || (!from && to) || (from && to && (from > to || from < monthStart || to > monthEnd))) {
    return fail(res, 400, "Choose dates inside the selected month", "VALIDATION_ERROR");
  }
  const workbook = await buildAttendanceWorkbook({ year, month, scope, ids, from, to });
  const file = Buffer.from(await workbook.xlsx.writeBuffer());
  const filename = `monthly-attendance-${year}-${String(month).padStart(2, "0")}.xlsx`;
  res.setHeader("Content-Type", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
  res.setHeader("Content-Disposition", `attachment; filename=${filename}`);
  return res.send(file);
});

function karachiDateTime(value: unknown) {
  if (!value) return "";
  const date = value instanceof Date ? value : new Date(String(value));
  if (Number.isNaN(date.getTime())) return "";
  return new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Karachi",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: true,
  }).format(date);
}

function locationText(location: { address?: string; latitude?: number; longitude?: number } | null | undefined) {
  if (!location) return "";
  if (location.address) return location.address;
  if (location.latitude != null && location.longitude != null) {
    return `${location.latitude}, ${location.longitude}`;
  }
  return "";
}

function populatedName(value: unknown) {
  if (!value || typeof value !== "object") return "";
  const record = value as { fullName?: string; employeeId?: string };
  return record.fullName || "";
}

operationsRoutes.get("/exports/records", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "downloadRecords"), async (req, res) => {
  const allowed = new Set(["all", "accounts", "attendance", "leave", "expenses", "dailyReports", "inventory"]);
  const kind = typeof req.query.kind === "string" && allowed.has(req.query.kind)
    ? req.query.kind
    : "all";
  const dateKey = /^\d{4}-\d{2}-\d{2}$/;
  const from = typeof req.query.from === "string" && dateKey.test(req.query.from) ? req.query.from : "";
  const to = typeof req.query.to === "string" && dateKey.test(req.query.to) ? req.query.to : "";
  if (!from || !to || from > to) {
    return fail(res, 400, "Choose a start date and an end date", "VALIDATION_ERROR");
  }
  const dated = { $gte: from, $lte: to };
  const want = (name: string) => kind === "all" || kind === name;
  const [users, attendance, leaves, expenses, reports, inventory] = await Promise.all([
    want("accounts")
      ? User.find({ role: { $ne: "CEO Super Admin" } }).select("employeeId fullName email phone cnic role status profile advanceBalance").sort({ employeeId: 1 }).lean()
      : Promise.resolve([]),
    want("attendance")
      ? AttendanceDay.find({ date: dated })
          .select("date status totalWorkingMinutes sessions user")
          .sort({ date: -1 })
          .limit(10000)
          .populate("user", "fullName employeeId")
          .populate("sessions")
          .lean()
      : Promise.resolve([]),
    want("leave")
      ? LeaveApplication.find({
          fromDate: { $lte: to },
          $or: [
            { toDate: { $gte: from } },
            { toDate: { $in: [null, ""] } },
            { toDate: { $exists: false } },
          ],
        })
          .select("category fromDate toDate status createdAt submissionLocation approver decidedAt reasonForDecision reason")
          .sort({ createdAt: -1 })
          .limit(10000)
          .populate("user", "fullName employeeId")
          .populate("approver", "fullName")
          .lean()
      : Promise.resolve([]),
    want("expenses")
      ? Expense.find({ expenseDate: dated })
          .select("expenseType category amount expenseDate approvalStatus advanceApplied advanceBalanceBefore advanceBalanceAfter description createdAt decidedAt paidAt")
          .sort({ createdAt: -1 })
          .limit(10000)
          .populate("employee", "fullName employeeId")
          .lean()
      : Promise.resolve([]),
    want("dailyReports")
      ? DailyWorkReport.find({ reportDate: dated })
          .sort({ reportDate: -1, submittedAt: -1 })
          .limit(10000)
          .populate("user", "fullName employeeId")
          .populate("reviewedBy", "fullName")
          .lean()
      : Promise.resolve([]),
    want("inventory")
      ? InventoryItem.find().select("name description usableStock damagedStock lostStock").sort({ name: 1 }).lean()
      : Promise.resolve([]),
  ]);
  const inventoryIssues = want("inventory")
    ? await ItemIssue.find({
        createdAt: {
          $gte: new Date(`${from}T00:00:00+05:00`),
          $lte: new Date(`${to}T23:59:59.999+05:00`),
        },
      })
        .sort({ createdAt: -1 })
        .limit(10000)
        .populate("item", "name")
        .populate("employee", "fullName employeeId")
        .lean()
    : [];
  const latestTransactions = want("inventory")
    ? await StockTransaction.find({ item: { $in: inventory.map((item) => item._id) } })
        .sort({ createdAt: -1 })
        .populate("recordedBy", "fullName")
        .lean()
    : [];
  const latestByItem = new Map<string, (typeof latestTransactions)[number]>();
  for (const transaction of latestTransactions) {
    const itemId = transaction.item?.toString();
    if (itemId && !latestByItem.has(itemId)) latestByItem.set(itemId, transaction);
  }
  const issueReturns = want("inventory") && inventoryIssues.length
    ? await ItemReturn.find({ issue: { $in: inventoryIssues.map((issue) => issue._id) } }).sort({ createdAt: -1 }).lean()
    : [];
  const returnsByIssue = new Map<string, string[]>();
  for (const itemReturn of issueReturns) {
    const issueId = itemReturn.issue?.toString();
    if (!issueId) continue;
    const labels = returnsByIssue.get(issueId) || [];
    labels.push(itemReturn.condition || "Returned");
    returnsByIssue.set(issueId, labels);
  }
  const advanceAudits = want("expenses")
    ? await AuditLog.find({ action: "EXPENSE_ADVANCE_UPDATED" }).sort({ createdAt: -1 }).lean()
    : [];
  const workbook = new ExcelJS.Workbook();
  if (want("accounts")) {
    addSheet(workbook, "Accounts", [[
      "Employee ID", "Name", "Email", "Phone", "Role", "Status", "CNIC #",
      "Department", "Job title", "Supervisor", "Date of birth", "Address",
      "Emergency contact", "Emergency phone", "Advance in hand", "Profile photo",
    ], ...users.map((user) => [
      user.employeeId || "",
      user.fullName,
      user.email,
      user.phone,
      user.role === "CEO Super Admin" ? "Director" : user.role,
      user.status,
      user.cnic || "",
      user.profile?.department || "",
      user.profile?.jobTitle || "",
      user.profile?.supervisorName || "",
      user.profile?.dateOfBirth || "",
      user.profile?.address || "",
      user.profile?.emergencyContactName || "",
      user.profile?.emergencyContactPhone || "",
      user.advanceBalance || 0,
      user.profile?.photo?.secureUrl || "",
    ])]);
  }
  if (want("attendance")) {
    addSheet(workbook, "Attendance", [[
      "Employee ID", "Name", "Date", "Status", "Minutes",
      "Check In Time", "Check in location", "CheckOut Time", "Checkout location",
    ], ...attendance.map((day) => {
      const sessions = Array.isArray(day.sessions) ? day.sessions as Array<{
        checkInAt?: Date;
        checkOutAt?: Date;
        checkInLocation?: { address?: string; latitude?: number; longitude?: number };
        checkOutLocation?: { address?: string; latitude?: number; longitude?: number };
      }> : [];
      return [
        day.user?.employeeId || "",
        day.user?.fullName || "",
        day.date,
        day.status,
        day.totalWorkingMinutes || 0,
        sessions.map((session) => karachiDateTime(session.checkInAt)).filter(Boolean).join("; "),
        sessions.map((session) => locationText(session.checkInLocation)).filter(Boolean).join("; "),
        sessions.map((session) => karachiDateTime(session.checkOutAt)).filter(Boolean).join("; "),
        sessions.map((session) => locationText(session.checkOutLocation)).filter(Boolean).join("; "),
      ];
    })]);
  }
  if (want("leave")) {
    addSheet(workbook, "Leave", [[
      "Employee ID", "Name", "Type", "From", "To", "Status",
      "Leave Request submission date & Time", "Leave Submission Location",
      "Approved by", "Approval Time & Date", "Reason of Rejection /Approval if any",
    ], ...leaves.map((leave) => [
      leave.user?.employeeId || "",
      leave.user?.fullName || "",
      leave.category,
      leave.fromDate,
      leave.toDate || "",
      leave.status,
      karachiDateTime(leave.createdAt),
      locationText(leave.submissionLocation),
      populatedName(leave.approver),
      karachiDateTime(leave.decidedAt),
      leave.reasonForDecision || "",
    ])]);
  }
  if (want("expenses")) {
    addSheet(workbook, "Expenses", [[
      "Employee ID", "Name", "Type", "Category", "Other items", "Amount", "Advance deducted", "Payable",
      "Balance before", "Balance after", "Date", "Status",
      "Expenses Share Date & Time", "Detail of Purchase", "Advance payment Date & Time",
      "Approval Date & Time", "Paid Date & Time", "Rejection Date & Time",
    ], ...expenses.map((expense) => {
      const employeeId = expense.employee?._id?.toString?.() || "";
      const submittedAt = expense.createdAt ? new Date(expense.createdAt) : null;
      const advanceAudit = advanceAudits.find((audit) =>
        audit.targetRecord === employeeId &&
        (!submittedAt || new Date(audit.createdAt) <= submittedAt)
      );
      return [
        expense.employee?.employeeId || "",
        expense.employee?.fullName || "",
        expense.expenseType,
        expense.category,
        expense.otherDetail || "",
        expense.amount,
        expense.advanceApplied || 0,
        Math.max(0, (expense.amount || 0) - (expense.advanceApplied || 0)),
        expense.advanceBalanceBefore || 0,
        expense.advanceBalanceAfter || 0,
        expense.expenseDate,
        expense.approvalStatus,
        karachiDateTime(expense.createdAt),
        expense.description || "",
        karachiDateTime(advanceAudit?.createdAt),
        expense.approvalStatus === "Approved" || expense.approvalStatus === "Paid" ? karachiDateTime(expense.decidedAt) : "",
        karachiDateTime(expense.paidAt),
        expense.approvalStatus === "Rejected" ? karachiDateTime(expense.decidedAt) : "",
      ];
    })]);
  }
  if (want("dailyReports")) {
    addSheet(workbook, "Daily Work Report", [[
      "Employee ID", "Name", "Report date", "Site", "Location", "Assigned work", "Completed work",
      "Pending work", "Delay reason", "Working hours", "Materials", "Issues", "Remarks",
      "Status", "Submitted at", "Reviewed by", "Reviewed at", "Review remarks",
    ], ...reports.map((report) => [
      report.user?.employeeId || "",
      report.user?.fullName || "",
      report.reportDate,
      report.siteName,
      report.siteLocation,
      report.assignedWork,
      report.completedWork,
      report.pendingWork || "",
      report.delayReason || "",
      report.workingHours,
      Array.isArray(report.materials)
        ? report.materials.map((item: { name?: string; quantity?: string }) => `${item.name || ""} ${item.quantity || ""}`.trim()).join("; ")
        : "",
      report.issues || "",
      report.additionalRemarks || "",
      report.status,
      karachiDateTime(report.submittedAt),
      populatedName(report.reviewedBy),
      karachiDateTime(report.reviewedAt),
      report.reviewRemarks || "",
    ])]);
  }
  if (want("inventory")) {
    const inUse = await inUseStockByItem();
    addSheet(workbook, "Inventory", [[
      "Item", "Usable", "In use", "Damaged", "Lost", "comments",
      "Employee Name of Entry Done", "Entry Date & Time",
    ], ...inventory.map((item) => {
      const latest = latestByItem.get(item._id.toString());
      return [
        item.name,
        item.usableStock,
        inUse.get(item._id.toString()) || 0,
        item.damagedStock,
        item.lostStock,
        latest?.notes || item.description || "",
        populatedName(latest?.recordedBy),
        karachiDateTime(latest?.createdAt),
      ];
    })]);
    addSheet(workbook, "Issued items", [
      ["Date", "Item", "Employee", "Employee ID", "Category", "Quantity", "Returned", "Status", "Purpose", "Return Condition"],
      ...inventoryIssues.map((issue) => {
        const item = issue.item as { name?: string } | null;
        const employee = issue.employee as { fullName?: string; employeeId?: string } | null;
        const category = issue.disposition || "Returnable";
        const issuedAt = issue.createdAt ? new Date(issue.createdAt) : null;
        const date = issuedAt
          ? new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Karachi", year: "numeric", month: "2-digit", day: "2-digit" }).format(issuedAt)
          : "";
        return [
          date,
          item?.name || "Unknown item",
          employee?.fullName || "Unknown person",
          employee?.employeeId || "",
          category,
          issue.quantity,
          issue.returnedQuantity || 0,
          category === "Returnable" ? issue.status || "Issued" : "Issued",
          issue.purpose || "",
          (returnsByIssue.get(issue._id.toString()) || []).join("; "),
        ];
      }),
    ]);
  }
  const file = Buffer.from(await workbook.xlsx.writeBuffer());
  res.setHeader("Content-Type", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
  res.setHeader("Content-Disposition", `attachment; filename=ttb-${kind}-records.xlsx`);
  return res.send(file);
});
