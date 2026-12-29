import { randomUUID } from "node:crypto";
import { Router, type Request, type RequestHandler } from "express";
import mongoose from "mongoose";
import multer from "multer";
import { v2 as cloudinary } from "cloudinary";
import { z } from "zod";
import { cloudinarySdkConfig, env } from "../config/env.js";
import { hasAnyDuty, requireAuth } from "../middleware/auth.js";
import { AuditLog, DailyWorkReport, Expense, Notification, User } from "../models/core.js";
import { pakistanDateKey } from "../utils/date.js";
import { fail, ok } from "../utils/http.js";

export const dailyReportRoutes = Router();
cloudinary.config(cloudinarySdkConfig);

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 10 * 1024 * 1024, files: 5 },
});
const parseAttachments: RequestHandler = (req, res, next) => {
  upload.array("attachments", 5)(req, res, (error) => {
    if (error instanceof multer.MulterError) {
      const status = error.code === "LIMIT_FILE_SIZE" ? 413 : 400;
      return fail(res, status, "Attachment upload limit exceeded", "INVALID_FILE");
    }
    if (error) return next(error);
    next();
  });
};
const submitterRoles = ["Employee", "GM Admin", "Tentative Sheet Admin", "Store Keeper"] as const;
const attachmentTypes = new Set(["image/jpeg", "image/png", "image/webp", "application/pdf"]);

const reportFields = {
  reportDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  siteName: z.string().trim().min(1).max(120),
  siteLocation: z.string().trim().min(1).max(300),
  assignedWork: z.string().trim().min(1).max(3000),
  completedWork: z.string().trim().min(1).max(5000),
  pendingWork: z.string().trim().max(3000).default(""),
  delayReason: z.string().trim().max(2000).default(""),
  workingHours: z.number().min(0).max(24),
  materials: z.array(z.object({
    name: z.string().trim().min(1).max(120),
    quantity: z.string().trim().min(1).max(80),
  })).max(50).default([]),
  issues: z.string().trim().max(3000).default(""),
  expenseIds: z.array(z.string().min(1)).max(30).default([]),
  additionalRemarks: z.string().trim().max(3000).default(""),
};
const fullReportSchema = z.object(reportFields).strict();
const editReportSchema = z.object({
  ...Object.fromEntries(
    Object.entries(reportFields).map(([key, schema]) => [key, schema.optional()]),
  ),
}).strict();

function validDate(value: string): boolean {
  const parsed = new Date(`${value}T00:00:00.000Z`);
  return !Number.isNaN(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

function reviewerRole(authorRole: string): "GM Admin" | "CEO Super Admin" {
  return authorRole === "GM Admin" ? "CEO Super Admin" : "GM Admin";
}

function snapshot(value: Record<string, unknown>) {
  return Object.fromEntries(
    Object.entries(value).filter(([key]) => key !== "expenseIds"),
  );
}

async function withHistoryNames(reports: any[]) {
  const ids = [...new Set(reports.flatMap((report) =>
    (report.history ?? [])
      .map((entry: { actor?: unknown }) => entry.actor)
      .filter(Boolean)
      .map((actor: unknown) => String(actor)),
  ))];
  const users = ids.length
    ? await User.find({ _id: { $in: ids } }).select("fullName employeeId").lean()
    : [];
  const names = new Map(users.map((user) => [
    String(user._id),
    user.fullName || user.employeeId || "Team member",
  ]));
  return reports.map((report) => {
    const json = typeof report.toObject === "function" ? report.toObject() : report;
    return {
      ...json,
      history: (json.history ?? []).map((entry: { actor?: unknown; actorName?: string }) => ({
        ...entry,
        actorName: entry.actorName || names.get(String(entry.actor)) || "Team member",
      })),
    };
  });
}

function addHistory(
  report: any,
  req: Request,
  action: string,
  details: Record<string, unknown> = {},
) {
  report.history.push({
    action,
    actor: req.auth!.userId,
    actorRole: req.auth!.role,
    at: new Date(),
    ...details,
  });
}

async function validateExpenseLinks(
  expenseIds: string[],
  userId: mongoose.Types.ObjectId,
  reportDate: string,
) {
  if (expenseIds.some((id) => !mongoose.isValidObjectId(id))) return false;
  const uniqueIds = [...new Set(expenseIds)];
  if (uniqueIds.length !== expenseIds.length) return false;
  if (uniqueIds.length === 0) return true;
  const expenses = await Expense.find({
    _id: { $in: uniqueIds },
    employee: userId,
    expenseDate: reportDate,
  }).select("_id");
  return expenses.length === uniqueIds.length;
}

async function notifyReviewers(role: string, reportId: string, reportDate: string) {
  const reviewers = await User.find({
    status: "Approved",
    $or: role === "CEO Super Admin"
      ? [{ role: "CEO Super Admin" }]
      : [{ role: "CEO Super Admin" }, { grantedAuthorities: "dailyReports" }],
  }).select("_id").lean();
  if (!reviewers.length) return;
  await Notification.insertMany(reviewers.map(({ _id }) => ({
    recipient: _id,
    type: "DAILY_REPORT_SUBMITTED",
    title: "Daily work report submitted",
    message: `A daily work report for ${reportDate} is awaiting your review.`,
    link: `/daily-reports/${reportId}`,
  })));
}

function fileHasValidSignature(file: Express.Multer.File): boolean {
  const bytes = file.buffer;
  if (file.mimetype === "image/jpeg") {
    return bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  }
  if (file.mimetype === "image/png") {
    return bytes.length >= 8 &&
      bytes.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]));
  }
  if (file.mimetype === "image/webp") {
    return bytes.length >= 12 &&
      bytes.toString("ascii", 0, 4) === "RIFF" &&
      bytes.toString("ascii", 8, 12) === "WEBP";
  }
  return file.mimetype === "application/pdf" &&
    bytes.length >= 5 &&
    bytes.toString("ascii", 0, 5) === "%PDF-";
}

async function uploadAttachment(file: Express.Multer.File, userId: mongoose.Types.ObjectId) {
  const resourceType = file.mimetype === "application/pdf" ? "raw" : "image";
  const uploaded = await new Promise<any>((resolve, reject) => {
    const stream = cloudinary.uploader.upload_stream({
      folder: "ttb-daily-reports",
      resource_type: resourceType,
    }, (error, result) => error ? reject(error) : resolve(result));
    stream.end(file.buffer);
  });
  return {
    publicId: uploaded.public_id as string,
    secureUrl: uploaded.secure_url as string,
    resourceType: uploaded.resource_type as string,
    format: uploaded.format as string | undefined,
    bytes: uploaded.bytes as number | undefined,
    originalName: file.originalname.slice(0, 200),
    uploadedAt: new Date(),
    uploadedBy: userId,
  };
}

dailyReportRoutes.get("/", requireAuth, async (req, res) => {
  const status = req.query.status;
  if (
    status !== undefined &&
    !["Pending", "Approved", "Rejected", "Withdrawn"].includes(String(status))
  ) {
    return fail(res, 400, "Report status is invalid", "VALIDATION_ERROR");
  }
  const canReviewReports = req.auth!.role === "CEO Super Admin" || hasAnyDuty(req, ["dailyReports"]);
  const filter: Record<string, unknown> = req.auth!.role === "CEO Super Admin"
    ? {}
    : canReviewReports
    ? {
        $or: [
          { user: req.auth!.userId },
          { reviewerRole: "GM Admin" },
          { reviewerRole: req.auth!.role },
        ],
      }
    : { user: req.auth!.userId };
  if (status) filter.status = status;
  const reports = await DailyWorkReport.find(filter)
    .sort({ reportDate: -1, submittedAt: -1 })
    .limit(200)
    .populate("user", "fullName employeeId role")
    .populate("reviewedBy", "fullName role")
    .populate("expenses", "amount category expenseDate approvalStatus");
  return ok(res, await withHistoryNames(reports));
});

dailyReportRoutes.post("/", requireAuth, async (req, res) => {
  if (!(submitterRoles as readonly string[]).includes(req.auth!.role)) {
    return fail(res, 403, "This account cannot submit daily work reports", "FORBIDDEN");
  }
  const parsed = fullReportSchema.safeParse(req.body);
  if (!parsed.success || !validDate(parsed.data.reportDate)) {
    return fail(res, 400, "Daily report details or date are invalid", "VALIDATION_ERROR");
  }
  if (parsed.data.reportDate > pakistanDateKey(new Date())) {
    return fail(res, 400, "A report cannot be submitted for a future date", "VALIDATION_ERROR");
  }
  if (parsed.data.pendingWork && !parsed.data.delayReason) {
    return fail(res, 400, "Explain the delay for pending work", "VALIDATION_ERROR");
  }
  if (!await validateExpenseLinks(parsed.data.expenseIds, req.auth!.userId, parsed.data.reportDate)) {
    return fail(res, 400, "Linked expenses must belong to you and match the report date", "VALIDATION_ERROR");
  }
  const now = new Date();
  const report = await DailyWorkReport.create({
    ...parsed.data,
    user: req.auth!.userId,
    submittedByRole: req.auth!.role,
    reviewerRole: reviewerRole(req.auth!.role),
    expenses: parsed.data.expenseIds,
    status: "Pending",
    submittedAt: now,
    history: [{
      action: "SUBMITTED",
      actor: req.auth!.userId,
      actorRole: req.auth!.role,
      at: now,
      snapshot: snapshot(parsed.data),
    }],
  });
  await Promise.all([
    notifyReviewers(report.reviewerRole, report._id.toString(), report.reportDate),
    AuditLog.create({
      user: req.auth!.userId,
      role: req.auth!.role,
      action: "DAILY_REPORT_SUBMITTED",
      targetRecord: report._id.toString(),
      newValue: { status: report.status, reportDate: report.reportDate },
      device: req.auth!.deviceId,
    }),
  ]);
  return ok(res, await report.populate([
    { path: "user", select: "fullName employeeId role" },
    { path: "expenses", select: "amount category expenseDate approvalStatus" },
  ]), 201);
});

dailyReportRoutes.patch("/:id", requireAuth, async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) {
    return fail(res, 400, "Report ID is invalid", "VALIDATION_ERROR");
  }
  const parsed = editReportSchema.safeParse(req.body);
  if (!parsed.success || Object.keys(parsed.data).length === 0) {
    return fail(res, 400, "Report changes are invalid", "VALIDATION_ERROR");
  }
  const report = await DailyWorkReport.findById(req.params.id);
  if (!report) return fail(res, 404, "Daily report not found", "NOT_FOUND");
  if (!report.user.equals(req.auth!.userId)) {
    return fail(res, 403, "You can only edit your own report", "FORBIDDEN");
  }
  const approvedCorrection = report.correctionRequests.find(
    (item: (typeof report.correctionRequests)[number]) => item.status === "Approved",
  );
  if (
    !["Pending", "Rejected"].includes(report.status) &&
    !(report.status === "Approved" && approvedCorrection)
  ) {
    return fail(res, 409, "An approved correction request is required to edit this report", "CONFLICT");
  }
  const changes = parsed.data as Record<string, unknown>;
  const nextDate = typeof changes.reportDate === "string" ? changes.reportDate : report.reportDate;
  if (
    (typeof changes.reportDate === "string" && !validDate(changes.reportDate)) ||
    nextDate > pakistanDateKey(new Date())
  ) {
    return fail(res, 400, "Report date is invalid", "VALIDATION_ERROR");
  }
  if (typeof changes.expenseIds !== "undefined") {
    const expenseIds = changes.expenseIds as string[];
    if (!await validateExpenseLinks(expenseIds, req.auth!.userId, nextDate)) {
      return fail(res, 400, "Linked expenses must belong to you and match the report date", "VALIDATION_ERROR");
    }
    changes.expenses = expenseIds;
    delete changes.expenseIds;
  } else if (
    typeof changes.reportDate === "string" &&
    !await validateExpenseLinks(
      report.expenses.map((id: mongoose.Types.ObjectId) => id.toString()),
      req.auth!.userId,
      nextDate,
    )
  ) {
    return fail(res, 400, "Update or remove linked expenses before changing the report date", "VALIDATION_ERROR");
  }
  const pendingWork = typeof changes.pendingWork === "string" ? changes.pendingWork : report.pendingWork;
  const delayReason = typeof changes.delayReason === "string" ? changes.delayReason : report.delayReason;
  if (pendingWork && !delayReason) {
    return fail(res, 400, "Explain the delay for pending work", "VALIDATION_ERROR");
  }
  const previous = snapshot(report.toObject());
  report.set(changes);
  if (approvedCorrection) {
    approvedCorrection.status = "Applied";
    approvedCorrection.appliedAt = new Date();
  }
  addHistory(report, req, approvedCorrection ? "APPROVED_CORRECTION_APPLIED" : "EDITED", {
    previous,
    snapshot: snapshot(changes),
    status: report.status,
  });
  await report.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "DAILY_REPORT_EDITED",
    targetRecord: report._id.toString(),
    previousValue: previous,
    newValue: snapshot(changes),
    device: req.auth!.deviceId,
  });
  return ok(res, await report.populate("user", "fullName employeeId role"));
});

dailyReportRoutes.post("/:id/resubmit", requireAuth, async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) {
    return fail(res, 400, "Report ID is invalid", "VALIDATION_ERROR");
  }
  const report = await DailyWorkReport.findOne({
    _id: req.params.id,
    user: req.auth!.userId,
    status: "Rejected",
  });
  if (!report) return fail(res, 409, "Only a rejected report can be resubmitted", "CONFLICT");
  report
    .set({
      status: "Pending",
      reviewerRole: reviewerRole(req.auth!.role),
      submittedAt: new Date(),
      reviewedBy: undefined,
      reviewedAt: undefined,
      reviewRemarks: undefined,
    });
  addHistory(report, req, "RESUBMITTED", {
    snapshot: snapshot(report.toObject()),
  });
  await report.save();
  await Promise.all([
    notifyReviewers(report.reviewerRole, report._id.toString(), report.reportDate),
    AuditLog.create({
      user: req.auth!.userId,
      role: req.auth!.role,
      action: "DAILY_REPORT_RESUBMITTED",
      targetRecord: report._id.toString(),
      previousValue: { status: "Rejected" },
      newValue: { status: "Pending" },
      device: req.auth!.deviceId,
    }),
  ]);
  return ok(res, report);
});

dailyReportRoutes.post("/:id/withdraw", requireAuth, async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) {
    return fail(res, 400, "Report ID is invalid", "VALIDATION_ERROR");
  }
  const report = await DailyWorkReport.findOne({
    _id: req.params.id,
    user: req.auth!.userId,
    status: "Pending",
  });
  if (!report) return fail(res, 409, "Only a pending report can be withdrawn", "CONFLICT");
  report.status = "Withdrawn";
  addHistory(report, req, "WITHDRAWN");
  await report.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "DAILY_REPORT_WITHDRAWN",
    targetRecord: report._id.toString(),
    previousValue: { status: "Pending" },
    newValue: { status: "Withdrawn" },
    device: req.auth!.deviceId,
  });
  return ok(res, report);
});

dailyReportRoutes.post(
  "/:id/attachments",
  requireAuth,
  parseAttachments,
  async (req, res) => {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return fail(res, 400, "Report ID is invalid", "VALIDATION_ERROR");
    }
    const report = await DailyWorkReport.findById(req.params.id);
    if (!report) return fail(res, 404, "Daily report not found", "NOT_FOUND");
    if (!report.user.equals(req.auth!.userId)) {
      return fail(res, 403, "You can only attach files to your own report", "FORBIDDEN");
    }
    if (!["Pending", "Rejected"].includes(report.status)) {
      return fail(res, 409, "Attachments cannot be changed after review", "CONFLICT");
    }
    const files = (req.files as Express.Multer.File[] | undefined) ?? [];
    if (!files.length || report.attachments.length + files.length > 10) {
      return fail(res, 400, "Attach between one and ten files per report", "VALIDATION_ERROR");
    }
    if (files.some((file) => !attachmentTypes.has(file.mimetype) || !fileHasValidSignature(file))) {
      return fail(res, 400, "Only valid JPEG, PNG, WebP or PDF files are allowed", "INVALID_FILE");
    }
    if (!env.cloudinary.cloudName || !env.cloudinary.apiKey || !env.cloudinary.apiSecret) {
      return fail(res, 503, "Cloudinary is not configured", "SERVICE_UNAVAILABLE");
    }
    const uploaded = [];
    for (const file of files) {
      uploaded.push(await uploadAttachment(file, req.auth!.userId));
    }
    report.attachments.push(...uploaded as never[]);
    addHistory(report, req, "ATTACHMENTS_ADDED", {
      files: uploaded.map((file) => file.originalName),
      status: report.status,
    });
    await report.save();
    return ok(res, report);
  },
);

dailyReportRoutes.delete("/:id/attachments/:attachmentId", requireAuth, async (req, res) => {
  if (
    !mongoose.isValidObjectId(req.params.id) ||
    !mongoose.isValidObjectId(req.params.attachmentId)
  ) {
    return fail(res, 400, "Report or attachment ID is invalid", "VALIDATION_ERROR");
  }
  const report = await DailyWorkReport.findById(req.params.id);
  if (!report) return fail(res, 404, "Daily report not found", "NOT_FOUND");
  if (!report.user.equals(req.auth!.userId)) {
    return fail(res, 403, "You can only remove files from your own report", "FORBIDDEN");
  }
  if (!["Pending", "Rejected"].includes(report.status)) {
    return fail(res, 409, "Attachments cannot be changed after review", "CONFLICT");
  }
  const attachment = report.attachments.id(req.params.attachmentId);
  if (!attachment) return fail(res, 404, "Attachment not found", "NOT_FOUND");
  await cloudinary.uploader.destroy(attachment.publicId, {
    resource_type: attachment.resourceType,
  });
  const fileName = attachment.originalName;
  attachment.deleteOne();
  addHistory(report, req, "ATTACHMENT_REMOVED", { fileName });
  await report.save();
  return ok(res, report);
});

dailyReportRoutes.post("/:id/decision", requireAuth, async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) {
    return fail(res, 400, "Report ID is invalid", "VALIDATION_ERROR");
  }
  const parsed = z.object({
    decision: z.enum(["Approved", "Rejected"]),
    remarks: z.string().trim().max(2000).optional(),
    override: z.boolean().optional(),
    reason: z.string().trim().max(500).optional(),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Review decision is invalid", "VALIDATION_ERROR");
  if (parsed.data.decision === "Rejected" && !parsed.data.remarks) {
    return fail(res, 400, "A rejection reason is required", "VALIDATION_ERROR");
  }
  const override = req.auth!.role === "CEO Super Admin" && parsed.data.override === true;
  if (override && !parsed.data.reason) {
    return fail(res, 400, "A reason is required for a Director override", "VALIDATION_ERROR");
  }
  if (req.auth!.role !== "CEO Super Admin" && !hasAnyDuty(req, ["dailyReports"])) {
    return fail(res, 403, "Daily report review duty is required", "FORBIDDEN");
  }
  const report = await DailyWorkReport.findById(req.params.id);
  if (!report) return fail(res, 404, "Daily report not found", "NOT_FOUND");
  if (report.user.equals(req.auth!.userId)) {
    return fail(res, 403, "You cannot review your own report", "FORBIDDEN");
  }
  const assignedReviewer = report.reviewerRole === req.auth!.role
    || (hasAnyDuty(req, ["dailyReports"]) && report.reviewerRole === "GM Admin");
  if (!assignedReviewer && !override) {
    return fail(res, 403, "This report is assigned to another reviewer", "FORBIDDEN");
  }
  if (report.status !== "Pending" && !override) {
    return fail(res, 409, "Only pending reports can be reviewed", "CONFLICT");
  }
  if (override && !["Pending", "Approved", "Rejected"].includes(report.status)) {
    return fail(res, 409, "This report cannot be overridden in its current state", "CONFLICT");
  }
  const previousStatus = report.status;
  const updated = await DailyWorkReport.findOneAndUpdate(
    {
      _id: report._id,
      status: previousStatus,
      ...(override ? {} : { reviewerRole: report.reviewerRole }),
    },
    {
      $set: {
        status: parsed.data.decision,
        reviewedBy: req.auth!.userId,
        reviewedAt: new Date(),
        reviewRemarks: parsed.data.remarks,
      },
      $push: {
        history: {
          action: override ? "CEO_OVERRIDE" : parsed.data.decision.toUpperCase(),
          actor: req.auth!.userId,
          actorRole: req.auth!.role,
          at: new Date(),
          previousStatus,
          status: parsed.data.decision,
          remarks: parsed.data.remarks,
          reason: parsed.data.reason,
        },
      },
    },
    { new: true },
  );
  if (!updated) return fail(res, 409, "Report status changed; refresh and review again", "CONFLICT");
  await Promise.all([
    AuditLog.create({
      user: req.auth!.userId,
      role: req.auth!.role,
      action: override ? "DAILY_REPORT_CEO_OVERRIDE" : `DAILY_REPORT_${parsed.data.decision.toUpperCase()}`,
      targetRecord: updated._id.toString(),
      previousValue: { status: previousStatus },
      newValue: { status: parsed.data.decision, remarks: parsed.data.remarks },
      reason: parsed.data.reason,
      device: req.auth!.deviceId,
    }),
    Notification.create({
      recipient: report.user,
      type: `DAILY_REPORT_${parsed.data.decision.toUpperCase()}`,
      title: `Daily report ${parsed.data.decision.toLowerCase()}`,
      message: parsed.data.decision === "Rejected"
        ? `Your daily report was rejected: ${parsed.data.remarks}`
        : "Your daily report was approved.",
      link: `/daily-reports/${updated._id}`,
    }),
  ]);
  return ok(res, updated);
});
dailyReportRoutes.post("/:id/correction-requests", requireAuth, async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) {
    return fail(res, 400, "Report ID is invalid", "VALIDATION_ERROR");
  }
  const parsed = z.object({
    reason: z.string().trim().min(1).max(500),
    requestedChanges: z.string().trim().min(1).max(3000),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Correction request is invalid", "VALIDATION_ERROR");
  const report = await DailyWorkReport.findOne({
    _id: req.params.id,
    user: req.auth!.userId,
    status: "Approved",
  });
  if (!report) return fail(res, 409, "Only your approved report can be corrected", "CONFLICT");
  if (report.correctionRequests.some(
    (item: (typeof report.correctionRequests)[number]) =>
      ["Pending", "Approved"].includes(item.status),
  )) {
    return fail(res, 409, "Resolve the existing correction request before requesting another", "CONFLICT");
  }
  const requestId = randomUUID();
  const requestedAt = new Date();
  report.correctionRequests.push({
    requestId,
    requestedBy: req.auth!.userId,
    requestedAt,
    reason: parsed.data.reason,
    requestedChanges: parsed.data.requestedChanges,
    status: "Pending",
  } as never);
  addHistory(report, req, "CORRECTION_REQUESTED", {
    requestId,
    reason: parsed.data.reason,
    requestedChanges: parsed.data.requestedChanges,
  });
  await report.save();
  await Promise.all([
    notifyReviewers(report.reviewerRole, report._id.toString(), report.reportDate),
    AuditLog.create({
      user: req.auth!.userId,
      role: req.auth!.role,
      action: "DAILY_REPORT_CORRECTION_REQUESTED",
      targetRecord: report._id.toString(),
      newValue: { requestId, ...parsed.data },
      device: req.auth!.deviceId,
    }),
  ]);
  return ok(res, report, 201);
});

dailyReportRoutes.post("/:id/correction-requests/:requestId/decision", requireAuth, async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) {
    return fail(res, 400, "Report ID is invalid", "VALIDATION_ERROR");
  }
  const parsed = z.object({
    decision: z.enum(["Approved", "Rejected"]),
    remarks: z.string().trim().max(2000).optional(),
    override: z.boolean().optional(),
    reason: z.string().trim().max(500).optional(),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Correction decision is invalid", "VALIDATION_ERROR");
  if (parsed.data.decision === "Rejected" && !parsed.data.remarks) {
    return fail(res, 400, "A rejection reason is required", "VALIDATION_ERROR");
  }
  const override = req.auth!.role === "CEO Super Admin" && parsed.data.override === true;
  if (req.auth!.role !== "CEO Super Admin" && !hasAnyDuty(req, ["dailyReports"])) {
    return fail(res, 403, "Daily report review duty is required", "FORBIDDEN");
  }
  if (override && !parsed.data.reason) {
    return fail(res, 400, "A reason is required for a Director override", "VALIDATION_ERROR");
  }
  const report = await DailyWorkReport.findById(req.params.id);
  if (!report) return fail(res, 404, "Daily report not found", "NOT_FOUND");
  if (report.user.equals(req.auth!.userId)) {
    return fail(res, 403, "You cannot review your own correction request", "FORBIDDEN");
  }
  const correctionAssigned = report.reviewerRole === req.auth!.role
    || (hasAnyDuty(req, ["dailyReports"]) && report.reviewerRole === "GM Admin");
  if (!correctionAssigned && !override) {
    return fail(res, 403, "This request is assigned to another reviewer", "FORBIDDEN");
  }
  const correction = report.correctionRequests.find(
    (item: (typeof report.correctionRequests)[number]) =>
      item.requestId === req.params.requestId && item.status === "Pending",
  );
  if (!correction) return fail(res, 409, "Correction request is already finalized", "CONFLICT");
  const updated = await DailyWorkReport.findOneAndUpdate(
    {
      _id: report._id,
      correctionRequests: {
        $elemMatch: { requestId: req.params.requestId, status: "Pending" },
      },
    },
    {
      $set: {
        "correctionRequests.$.status": parsed.data.decision,
        "correctionRequests.$.reviewedBy": req.auth!.userId,
        "correctionRequests.$.reviewedAt": new Date(),
        "correctionRequests.$.reviewerRemarks": parsed.data.remarks,
      },
      $push: {
        history: {
          action: override ? "CORRECTION_OVERRIDE" : "CORRECTION_DECIDED",
          actor: req.auth!.userId,
          actorRole: req.auth!.role,
          at: new Date(),
          requestId: correction.requestId,
          previousStatus: "Pending",
          status: parsed.data.decision,
          remarks: parsed.data.remarks,
          reason: parsed.data.reason,
        },
      },
    },
    { new: true },
  );
  if (!updated) return fail(res, 409, "Correction request status changed; refresh and review again", "CONFLICT");
  await Promise.all([
    AuditLog.create({
      user: req.auth!.userId,
      role: req.auth!.role,
      action: override ? "DAILY_REPORT_CORRECTION_OVERRIDE" : `DAILY_REPORT_CORRECTION_${parsed.data.decision.toUpperCase()}`,
      targetRecord: report._id.toString(),
      newValue: { requestId: correction.requestId, status: parsed.data.decision },
      reason: parsed.data.reason ?? parsed.data.remarks,
      device: req.auth!.deviceId,
    }),
    Notification.create({
      recipient: report.user,
      type: `DAILY_REPORT_CORRECTION_${parsed.data.decision.toUpperCase()}`,
      title: `Correction request ${parsed.data.decision.toLowerCase()}`,
      message: parsed.data.remarks ?? `Your correction request was ${parsed.data.decision.toLowerCase()}.`,
      link: `/daily-reports/${report._id}`,
    }),
  ]);
  return ok(res, updated);
});
