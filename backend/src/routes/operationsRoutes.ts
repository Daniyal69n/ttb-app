import { Router } from "express";
import multer from "multer";
import { v2 as cloudinary } from "cloudinary";
import { z } from "zod";
import { env } from "../config/env.js";
import { requireAuth, requireRoles } from "../middleware/auth.js";
import {
  AttendanceDay, AttendanceSession, AuditLog, DeviceBindingRequest, Expense,
  InventoryItem, LeaveApplication, Notification, RegisteredDevice, StockTransaction,
  TentativeSheet, TentativeSheetVersion, User,
} from "../models/core.js";
import { fail, ok } from "../utils/http.js";

export const operationsRoutes = Router();
cloudinary.config(env.cloudinary);
const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 10 * 1024 * 1024 } });

operationsRoutes.get("/devices/pending", requireAuth, requireRoles("CEO Super Admin", "GM Admin"), async (req, res) => {
  const requests = await DeviceBindingRequest.find({ status: "Pending" }).populate("user", "fullName employeeId role").populate("device").sort({ createdAt: -1 });
  return ok(res, requests);
});

operationsRoutes.post("/devices/:requestId/decision", requireAuth, requireRoles("CEO Super Admin", "GM Admin"), async (req, res) => {
  const parsed = z.object({ decision: z.enum(["Approved", "Rejected"]), reason: z.string().optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Decision is invalid", "VALIDATION_ERROR");
  const request = await DeviceBindingRequest.findOne({ _id: req.params.requestId, status: "Pending" }).populate("user");
  if (!request) return fail(res, 409, "Device request already finalized", "CONFLICT");
  const user = await User.findById(request.user);
  if (!user) return fail(res, 404, "User not found", "NOT_FOUND");
  if (user._id.equals(req.auth!.userId)) return fail(res, 403, "You cannot decide your own device request", "FORBIDDEN");
  if (user.role === "GM Admin" && req.auth!.role !== "CEO Super Admin") return fail(res, 403, "GM Admin devices require CEO approval", "FORBIDDEN");
  const finalized = await DeviceBindingRequest.findOneAndUpdate(
    { _id: request._id, status: "Pending" },
    { $set: { status: parsed.data.decision, approver: req.auth!.userId, reason: parsed.data.reason, decidedAt: new Date() } },
    { new: true },
  );
  if (!finalized) return fail(res, 409, "Device request already finalized", "CONFLICT");
  if (parsed.data.decision === "Approved") {
    await RegisteredDevice.updateMany({ user: user._id, status: "Active" }, { status: "Revoked", revokedAt: new Date() });
    await RegisteredDevice.findByIdAndUpdate(request.device, { status: "Active", approvedBy: req.auth!.userId });
  } else {
    await RegisteredDevice.findByIdAndUpdate(request.device, { status: "Rejected" });
  }
  await AuditLog.create({
    user: req.auth!.userId, role: req.auth!.role, action: `DEVICE_${parsed.data.decision.toUpperCase()}`,
    targetRecord: request._id.toString(), previousValue: { status: "Pending" }, newValue: { status: finalized.status },
    reason: parsed.data.reason, device: req.auth!.deviceId,
  });
  await Notification.create({ recipient: user._id, type: `DEVICE_${parsed.data.decision.toUpperCase()}`, title: `Device ${parsed.data.decision.toLowerCase()}`, message: parsed.data.reason || `Your device request was ${parsed.data.decision.toLowerCase()}.` });
  return ok(res, { id: finalized._id, status: finalized.status });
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
  const date = new Date().toISOString().slice(0, 10);
  const existingOpen = await AttendanceSession.findOne({ user: req.auth!.userId, checkOutAt: { $exists: false } }).sort({ checkInAt: -1 });
  if (existingOpen) return fail(res, 409, "An attendance session is already open", "CONFLICT");
  const sessionType = req.auth!.role === "Employee" ? parsed.data.sessionType || "Normal" : "Normal";
  const session = await AttendanceSession.create({
    user: req.auth!.userId, device: req.auth!.deviceId, sessionType,
    checkInAt: new Date(),
    checkInLocation: { latitude: parsed.data.latitude, longitude: parsed.data.longitude, accuracy: parsed.data.accuracy, address: parsed.data.address },
  });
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
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Valid GPS coordinates are required", "VALIDATION_ERROR");
  const session = await AttendanceSession.findOne({ user: req.auth!.userId, checkOutAt: { $exists: false } }).sort({ checkInAt: -1 });
  if (!session) return fail(res, 409, "No open attendance session", "CONFLICT");
  const checkOutAt = new Date();
  const workingMinutes = Math.max(0, Math.floor((checkOutAt.getTime() - session.checkInAt.getTime()) / 60000));
  session.checkOutAt = checkOutAt;
  session.checkOutLocation = { latitude: parsed.data.latitude, longitude: parsed.data.longitude, accuracy: parsed.data.accuracy, address: parsed.data.address };
  session.workingMinutes = workingMinutes;
  await session.save();
  const date = session.checkInAt.toISOString().slice(0, 10);
  const day = await AttendanceDay.findOne({ user: req.auth!.userId, date });
  if (day) {
    const all = await AttendanceSession.find({ _id: { $in: day.sessions } });
    day.totalWsMinutes = all.filter((item) => item.sessionType === "WS").reduce((sum, item) => sum + item.workingMinutes, 0);
    day.totalSbMinutes = all.filter((item) => item.sessionType === "SB").reduce((sum, item) => sum + item.workingMinutes, 0);
    day.totalWorkingMinutes = all.reduce((sum, item) => sum + item.workingMinutes, 0);
    await day.save();
  }
  return ok(res, session);
});

operationsRoutes.get("/attendance", requireAuth, async (req, res) => {
  const canViewAll = ["GM Admin", "Tentative Sheet Admin", "CEO Super Admin"].includes(req.auth!.role);
  const filter: Record<string, unknown> = canViewAll ? {} : { user: req.auth!.userId };
  const page = Math.max(1, Number(req.query.page || 1));
  const limit = Math.min(100, Math.max(1, Number(req.query.limit || 20)));
  if (req.query.userId && ["GM Admin", "CEO Super Admin"].includes(req.auth!.role)) filter.user = req.query.userId;
  const [items, total] = await Promise.all([
    AttendanceDay.find(filter).sort({ date: -1 }).skip((page - 1) * limit).limit(limit).populate("user", "fullName employeeId role"),
    AttendanceDay.countDocuments(filter),
  ]);
  return ok(res, { items, pagination: { page, limit, total } });
});

operationsRoutes.post("/leave", requireAuth, async (req, res) => {
  const base = z.object({
    category: z.enum(["CL", "SL", "EOL", "STL"]),
    fromDate: z.string(),
    toDate: z.string().optional(),
    reason: z.string().trim().min(1),
    fromTime: z.string().optional(),
    toTime: z.string().optional(),
  }).safeParse(req.body);
  if (!base.success) return fail(res, 400, base.error.issues[0].message, "VALIDATION_ERROR");
  const data = base.data;
  let durationMinutes: number | undefined;
  if (data.category === "STL") {
    if (!data.fromTime || !data.toTime) return fail(res, 400, "STL requires start and end time", "VALIDATION_ERROR");
    const toMinutes = (time: string) => { const [h, m] = time.split(":").map(Number); return h * 60 + m; };
    const start = toMinutes(data.fromTime); const end = toMinutes(data.toTime);
    if (start < 540 || end > 1080 || end <= start) return fail(res, 400, "STL must be between 9 AM and 6 PM with an end later than start", "VALIDATION_ERROR");
    durationMinutes = end - start;
  } else if (!data.toDate) {
    data.toDate = data.fromDate;
  }
  const leave = await LeaveApplication.create({ ...data, user: req.auth!.userId, status: "Pending" });
  await Notification.create({ recipient: req.auth!.userId, type: "LEAVE_SUBMITTED", title: "Leave submitted", message: `${data.category} leave is awaiting approval.` });
  return ok(res, leave, 201);
});

operationsRoutes.get("/leave", requireAuth, async (req, res) => {
  const canViewAll = ["GM Admin", "CEO Super Admin"].includes(req.auth!.role);
  const filter: Record<string, unknown> = canViewAll ? {} : { user: req.auth!.userId };
  if (req.query.status) filter.status = req.query.status;
  return ok(res, await LeaveApplication.find(filter).sort({ createdAt: -1 }).limit(100).populate("user", "fullName employeeId role"));
});

operationsRoutes.post("/leave/:id/decision", requireAuth, requireRoles("GM Admin", "CEO Super Admin"), async (req, res) => {
  const parsed = z.object({ decision: z.enum(["Approved", "Rejected"]), reason: z.string().optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid leave decision", "VALIDATION_ERROR");
  const leave = await LeaveApplication.findOne({ _id: req.params.id, status: "Pending" }).populate("user");
  if (!leave) return fail(res, 409, "Leave request already finalized", "CONFLICT");
  const user = await User.findById(leave.user);
  if (!user) return fail(res, 404, "User not found", "NOT_FOUND");
  if (user.role === "GM Admin" && req.auth!.role !== "CEO Super Admin") return fail(res, 403, "GM Admin leave requires CEO approval", "FORBIDDEN");
  leave.status = parsed.data.decision;
  leave.approver = req.auth!.userId;
  leave.reasonForDecision = parsed.data.reason;
  leave.decidedAt = new Date();
  await leave.save();
  await AuditLog.create({ user: req.auth!.userId, role: req.auth!.role, action: `LEAVE_${parsed.data.decision.toUpperCase()}`, targetRecord: leave._id.toString(), previousValue: { status: "Pending" }, newValue: { status: leave.status }, reason: parsed.data.reason, device: req.auth!.deviceId });
  await Notification.create({ recipient: user._id, type: `LEAVE_${parsed.data.decision.toUpperCase()}`, title: `Leave ${parsed.data.decision.toLowerCase()}`, message: parsed.data.reason || `Your leave was ${parsed.data.decision.toLowerCase()}.` });
  return ok(res, leave);
});

operationsRoutes.post("/sheets", requireAuth, requireRoles("Tentative Sheet Admin", "CEO Super Admin"), async (req, res) => {
  const parsed = z.object({ dateFor: z.string(), cbre: z.string().optional(), content: z.record(z.string(), z.unknown()).optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Sheet data is invalid", "VALIDATION_ERROR");
  const sheet = await TentativeSheet.create({ ...parsed.data, preparedBy: req.auth!.userId, content: parsed.data.content || {} });
  await TentativeSheetVersion.create({ sheet: sheet._id, version: 1, content: sheet.content, savedBy: req.auth!.userId });
  return ok(res, sheet, 201);
});

operationsRoutes.put("/sheets/:id", requireAuth, requireRoles("Tentative Sheet Admin", "CEO Super Admin"), async (req, res) => {
  const parsed = z.object({ dateFor: z.string().optional(), cbre: z.string().optional(), content: z.record(z.string(), z.unknown()) }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Sheet data is invalid", "VALIDATION_ERROR");
  const sheet = await TentativeSheet.findById(req.params.id);
  if (!sheet) return fail(res, 404, "Sheet not found", "NOT_FOUND");
  sheet.set(parsed.data);
  await sheet.save();
  const count = await TentativeSheetVersion.countDocuments({ sheet: sheet._id });
  await TentativeSheetVersion.create({ sheet: sheet._id, version: count + 1, content: sheet.content, savedBy: req.auth!.userId });
  return ok(res, sheet);
});

operationsRoutes.post("/sheets/:id/publish", requireAuth, requireRoles("Tentative Sheet Admin", "CEO Super Admin"), async (req, res) => {
  const sheet = await TentativeSheet.findById(req.params.id);
  if (!sheet) return fail(res, 404, "Sheet not found", "NOT_FOUND");
  sheet.status = "Published"; sheet.publishedAt = new Date(); await sheet.save();
  await Notification.create({ recipient: req.auth!.userId, type: "SHEET_PUBLISHED", title: "Tentative Sheet published", message: "A published sheet is now available." });
  return ok(res, sheet);
});

operationsRoutes.get("/sheets", requireAuth, async (req, res) => {
  const canManage = ["Tentative Sheet Admin", "CEO Super Admin", "GM Admin"].includes(req.auth!.role);
  const filter = canManage ? {} : { status: "Published" };
  return ok(res, await TentativeSheet.find(filter).sort({ dateFor: -1 }).populate("preparedBy", "fullName"));
});

operationsRoutes.get("/inventory", requireAuth, requireRoles("CEO Super Admin", "GM Admin", "Store Keeper"), async (_req, res) => {
  return ok(res, await InventoryItem.find().sort({ name: 1 }));
});

operationsRoutes.post("/inventory", requireAuth, requireRoles("CEO Super Admin", "GM Admin", "Store Keeper"), async (req, res) => {
  const parsed = z.object({ name: z.string().trim().min(1), description: z.string().optional(), openingStock: z.number().int().nonnegative().optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid inventory item", "VALIDATION_ERROR");
  const item = await InventoryItem.create({ name: parsed.data.name, description: parsed.data.description, usableStock: parsed.data.openingStock || 0 });
  if ((parsed.data.openingStock || 0) > 0) await StockTransaction.create({ item: item._id, quantity: parsed.data.openingStock, type: "Stock In", recordedBy: req.auth!.userId, recordedByRole: req.auth!.role });
  return ok(res, item, 201);
});

operationsRoutes.post("/inventory/:id/transaction", requireAuth, requireRoles("CEO Super Admin", "GM Admin", "Store Keeper"), async (req, res) => {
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

operationsRoutes.post("/expenses", requireAuth, upload.single("receipt"), async (req, res) => {
  const parsed = z.object({ amount: z.coerce.number().positive(), category: z.string().min(1), description: z.string().optional(), expenseDate: z.string() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid expense data", "VALIDATION_ERROR");
  if (!req.file) return fail(res, 400, "Receipt is required", "VALIDATION_ERROR");
  if (!["image/jpeg", "image/png", "image/webp"].includes(req.file.mimetype)) return fail(res, 400, "Only JPEG, PNG or WebP receipts are allowed", "INVALID_FILE");
  if (!env.cloudinary.cloudName || !env.cloudinary.apiKey || !env.cloudinary.apiSecret) return fail(res, 503, "Cloudinary is not configured", "SERVICE_UNAVAILABLE");
  const uploaded = await new Promise<any>((resolve, reject) => {
    const stream = cloudinary.uploader.upload_stream({ folder: "ttb-expenses", resource_type: "image" }, (error, result) => error ? reject(error) : resolve(result));
    stream.end(req.file!.buffer);
  });
  const expense = await Expense.create({
    employee: req.auth!.userId, amount: parsed.data.amount, category: parsed.data.category,
    description: parsed.data.description, expenseDate: parsed.data.expenseDate, approvalStatus: "Pending",
    receipt: { publicId: uploaded.public_id, secureUrl: uploaded.secure_url, resourceType: uploaded.resource_type, format: uploaded.format, bytes: uploaded.bytes, uploadedBy: req.auth!.userId, uploadedAt: new Date() },
  });
  return ok(res, expense, 201);
});

operationsRoutes.get("/expenses", requireAuth, async (req, res) => {
  const canViewAll = ["GM Admin", "CEO Super Admin"].includes(req.auth!.role);
  const filter = canViewAll ? {} : { employee: req.auth!.userId };
  return ok(res, await Expense.find(filter).sort({ createdAt: -1 }).limit(100).populate("employee", "fullName employeeId"));
});

operationsRoutes.get("/notifications", requireAuth, async (req, res) => {
  return ok(res, await Notification.find({ recipient: req.auth!.userId }).sort({ createdAt: -1 }).limit(100));
});

operationsRoutes.post("/notifications/:id/read", requireAuth, async (req, res) => {
  const notification = await Notification.findOneAndUpdate({ _id: req.params.id, recipient: req.auth!.userId }, { readAt: new Date() }, { new: true });
  if (!notification) return fail(res, 404, "Notification not found", "NOT_FOUND");
  return ok(res, notification);
});

operationsRoutes.get("/audit", requireAuth, requireRoles("CEO Super Admin", "GM Admin"), async (req, res) => {
  const page = Math.max(1, Number(req.query.page || 1));
  const limit = Math.min(100, Math.max(1, Number(req.query.limit || 20)));
  const [items, total] = await Promise.all([
    AuditLog.find().sort({ createdAt: -1 }).skip((page - 1) * limit).limit(limit),
    AuditLog.countDocuments(),
  ]);
  return ok(res, { items, pagination: { page, limit, total } });
});
