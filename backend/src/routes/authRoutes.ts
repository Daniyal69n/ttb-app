import { Router } from "express";
import bcrypt from "bcryptjs";
import jwt from "jsonwebtoken";
import mongoose from "mongoose";
import { randomBytes, randomUUID } from "node:crypto";
import rateLimit from "express-rate-limit";
import { z } from "zod";
import { env } from "../config/env.js";
import { requireAuth, requireRoles } from "../middleware/auth.js";
import { AccountApproval, AuditLog, DeviceChallenge, Notification, RegisteredDevice, DeviceBindingRequest, Roles, User } from "../models/core.js";
import { accessToken, hashPassword, isCurrentAuthVersion, refreshToken, verifyPassword } from "../services/authService.js";
import { parseAndroidDevicePublicKey, verifyAndroidDeviceProof } from "../services/deviceProof.js";
import { fail, ok } from "../utils/http.js";

export const authRoutes = Router();
const loginLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 10, standardHeaders: true, legacyHeaders: false });
const deviceChallengeLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 20, standardHeaders: true, legacyHeaders: false });
const registrationLimiter = rateLimit({ windowMs: 60 * 60 * 1000, limit: 5, standardHeaders: true, legacyHeaders: false });
const bootstrapLimiter = rateLimit({ windowMs: 60 * 60 * 1000, limit: 3, standardHeaders: true, legacyHeaders: false });

const registrationSchema = z.object({
  fullName: z.string().trim().min(2).max(100),
  email: z.string().email().toLowerCase(),
  phone: z.string().regex(/^(\+92|0)?3\d{9}$/),
  cnic: z.string().regex(/^\d{5}-?\d{7}-?\d$/),
  password: z.string().min(8).max(128),
  confirmPassword: z.string(),
}).strict().refine((value) => value.password === value.confirmPassword, { message: "Passwords do not match", path: ["confirmPassword"] });

authRoutes.post("/bootstrap/ceo", bootstrapLimiter, async (req, res) => {
  const parsed = z.object({
    setupKey: z.string(),
    fullName: z.string().min(2),
    email: z.string().email(),
    phone: z.string(),
    cnic: z.string(),
    password: z.string().min(12),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, parsed.error.issues[0].message, "VALIDATION_ERROR");
  if (!process.env.CEO_BOOTSTRAP_KEY || parsed.data.setupKey !== process.env.CEO_BOOTSTRAP_KEY) return fail(res, 403, "Invalid setup key", "FORBIDDEN");
  if (await User.exists({ role: "CEO Super Admin" })) return fail(res, 409, "CEO account already exists", "CONFLICT");
  const passwordHash = await hashPassword(parsed.data.password);
  const { setupKey, ...fields } = parsed.data;
  const user = await User.create({
    ...fields,
    passwordHash,
    role: "CEO Super Admin",
    status: "Approved",
  });
  return ok(res, { id: user._id, email: user.email, role: user.role }, 201);
});

authRoutes.post("/register", registrationLimiter, async (req, res) => {
  const parsed = registrationSchema.safeParse(req.body);
  if (!parsed.success) return fail(res, 400, parsed.error.issues[0].message, "VALIDATION_ERROR");
  const { confirmPassword, password, ...fields } = parsed.data;
  if (await User.exists({ $or: [{ email: fields.email }, { phone: fields.phone }, { cnic: fields.cnic }] })) return fail(res, 409, "Email, phone or CNIC already exists", "CONFLICT");
  const passwordHash = await hashPassword(password);
  const user = await User.create({ ...fields, passwordHash, role: "Employee", status: "Pending" });
  const approval = await AccountApproval.create({ user: user._id, requestedRole: user.role, status: "Pending" });
  await Notification.create({
    recipient: user._id,
    type: "REGISTRATION_PENDING",
    title: "Registration submitted",
    message: "Your account is awaiting approval.",
  });
  return ok(res, { approvalRequestId: approval._id, status: "Pending" }, 201);
});

authRoutes.post("/login", loginLimiter, async (req, res) => {
  const parsed = z.object({
    identifier: z.string().min(3),
    password: z.string().min(1),
    publicKey: z.string().min(80).max(1024),
    challengeId: z.string().uuid(),
    signature: z.string().min(80).max(256),
    deviceModel: z.string().min(1).max(200),
    platform: z.literal("android"),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid login request", "VALIDATION_ERROR");
  const identifier = parsed.data.identifier.trim().toLowerCase();
  const user = await User.findOne({ $or: [{ email: identifier }, { phone: parsed.data.identifier.trim() }, { employeeId: parsed.data.identifier.trim() }] }).select("+passwordHash +refreshTokenHash");
  if (!user || !(await verifyPassword(parsed.data.password, user.passwordHash))) return fail(res, 401, "Invalid credentials", "INVALID_CREDENTIALS");
  if (user.status !== "Approved") return fail(res, 403, "Account approval is pending or inactive", "ACCOUNT_INACTIVE");

  const challenge = await DeviceChallenge.findOneAndDelete({
    _id: parsed.data.challengeId,
    publicKey: parsed.data.publicKey,
    expiresAt: { $gt: new Date() },
  });
  if (
    !challenge ||
    !verifyAndroidDeviceProof(
      parsed.data.publicKey,
      challenge.challenge,
      parsed.data.signature,
    )
  ) {
    return fail(res, 401, "Secure device verification failed", "DEVICE_PROOF_INVALID");
  }

  let activeDevice = await RegisteredDevice.findOne({
    user: user._id,
    status: "Active",
    publicKey: parsed.data.publicKey,
  });
  if (!activeDevice) {
    const alreadyRequested = await RegisteredDevice.findOne({ user: user._id, publicKey: parsed.data.publicKey });
    const registeredKeys = user.role === "CEO Super Admin"
      ? await RegisteredDevice.find({ user: user._id }, "publicKey").lean()
      : [];
    const hasEverRegisteredSecureKey = registeredKeys.some((device) =>
      parseAndroidDevicePublicKey(device.publicKey) !== null
    );
    if (user.role === "CEO Super Admin" && !hasEverRegisteredSecureKey) {
      await RegisteredDevice.updateMany(
        { user: user._id, status: "Active" },
        { $set: { status: "Revoked", revokedAt: new Date() } },
      );
      activeDevice = await RegisteredDevice.create({
        user: user._id,
        publicKey: parsed.data.publicKey,
        deviceModel: parsed.data.deviceModel,
        platform: parsed.data.platform || "android",
        status: "Active",
        approvedBy: user._id,
      });
      await User.collection.updateOne({ _id: user._id }, { $unset: { bootstrapDeviceTokenHash: "" } });
      await AuditLog.create({
        user: user._id,
        role: user.role,
        action: registeredKeys.length === 0 ? "CEO_INITIAL_DEVICE_ENROLLED" : "CEO_LEGACY_DEVICE_KEY_MIGRATED",
        targetRecord: activeDevice._id.toString(),
        previousValue: { legacyDevicesRevoked: registeredKeys.length },
        newValue: { status: "Active", platform: "android", keyType: "P-256" },
      });
    } else {
      if (alreadyRequested?.status === "Rejected" || alreadyRequested?.status === "Revoked") {
        return fail(res, 403, "This device is not approved. Request approval from an administrator.", "DEVICE_NOT_APPROVED");
      }
      if (!alreadyRequested) {
        const device = await RegisteredDevice.create({
          user: user._id,
          publicKey: parsed.data.publicKey,
          deviceModel: parsed.data.deviceModel,
          platform: "android",
          status: "Pending",
        });
        await DeviceBindingRequest.create({ user: user._id, device: device._id, type: "Initial", status: "Pending" });
        return ok(res, { deviceEnrollmentRequired: true, requestId: device._id, status: "Pending" }, 202);
      }
      return ok(res, { deviceEnrollmentRequired: true, requestId: alreadyRequested._id, status: alreadyRequested.status }, 202);
    }
  }
  const authVersion = user.authVersion ?? 0;
  const access = accessToken(user._id, user.role, activeDevice._id, authVersion);
  const refresh = refreshToken(user._id, user.role, activeDevice._id, authVersion);
  user.refreshTokenHash = await bcrypt.hash(refresh, 12);
  user.lastLoginAt = new Date();
  await user.save();
  return ok(res, {
    accessToken: access,
    refreshToken: refresh,
    user: {
      id: user._id,
      employeeId: user.employeeId,
      name: user.fullName,
      email: user.email,
      phone: user.phone,
      role: user.role,
      status: user.status,
      profile: user.profile,
    },
  });
});

authRoutes.post("/device/challenge", deviceChallengeLimiter, async (req, res) => {
  const parsed = z.object({
    publicKey: z.string().min(80).max(1024),
  }).safeParse(req.body);
  if (!parsed.success || !parseAndroidDevicePublicKey(parsed.data.publicKey)) {
    return fail(res, 400, "A valid Android Keystore public key is required", "VALIDATION_ERROR");
  }
  const challengeId = randomUUID();
  const challenge = randomBytes(32).toString("hex");
  await DeviceChallenge.create({
    _id: challengeId,
    publicKey: parsed.data.publicKey,
    challenge,
    expiresAt: new Date(Date.now() + 2 * 60 * 1000),
  });
  return ok(res, { challengeId, challenge });
});

authRoutes.post("/users/admins", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  const parsed = z.object({
    fullName: z.string().trim().min(2).max(100),
    email: z.string().email().toLowerCase(),
    phone: z.string().regex(/^(\+92|0)?3\d{9}$/),
    cnic: z.string().regex(/^\d{5}-?\d{7}-?\d$/),
    password: z.string().min(12).max(128),
    role: z.enum(["GM Admin", "Tentative Sheet Admin", "Store Keeper"]),
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, parsed.error.issues[0].message, "VALIDATION_ERROR");
  if (await User.exists({ $or: [{ email: parsed.data.email }, { phone: parsed.data.phone }, { cnic: parsed.data.cnic }] })) {
    return fail(res, 409, "Email, phone or CNIC already exists", "CONFLICT");
  }
  const { password, ...fields } = parsed.data;
  const user = await User.create({ ...fields, passwordHash: await hashPassword(password), status: "Approved" });
  await AccountApproval.create({
    user: user._id,
    requestedRole: user.role,
    status: "Approved",
    approver: req.auth!.userId,
    reason: "Provisioned by CEO",
    decidedAt: new Date(),
  });
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "ADMIN_ACCOUNT_CREATED",
    targetRecord: user._id.toString(),
    newValue: { email: user.email, role: user.role, status: user.status },
    device: req.auth!.deviceId,
  });
  await Notification.create({
    recipient: user._id,
    type: "ADMIN_ACCOUNT_CREATED",
    title: "Operations account created",
    message: "Your account has been created. Sign in to submit your device for approval.",
  });
  return ok(res, { id: user._id, fullName: user.fullName, email: user.email, role: user.role, status: user.status }, 201);
});

authRoutes.get("/users", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  const requestedPage = Number.parseInt(String(req.query.page || "1"), 10);
  const requestedLimit = Number.parseInt(String(req.query.limit || "25"), 10);
  const page = Number.isFinite(requestedPage) ? Math.max(1, requestedPage) : 1;
  const limit = Number.isFinite(requestedLimit) ? Math.min(100, Math.max(1, requestedLimit)) : 25;
  const search = typeof req.query.search === "string" ? req.query.search.trim().slice(0, 100) : "";
  const filter: Record<string, unknown> = {};
  if (search) {
    const escaped = search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const expression = new RegExp(escaped, "i");
    filter.$or = [
      { fullName: expression },
      { email: expression },
      { phone: expression },
      { cnic: expression },
      { employeeId: expression },
    ];
  }
  if (typeof req.query.role === "string" && Roles.includes(req.query.role as typeof Roles[number])) {
    filter.role = req.query.role;
  }
  if (["Pending", "Approved", "Rejected", "Inactive"].includes(String(req.query.status))) {
    filter.status = req.query.status;
  }
  const [items, total] = await Promise.all([
    User.find(filter)
      .select("employeeId fullName email phone cnic role status lastLoginAt createdAt")
      .sort({ createdAt: -1 })
      .skip((page - 1) * limit)
      .limit(limit)
      .lean(),
    User.countDocuments(filter),
  ]);
  return ok(res, { items, pagination: { page, limit, total } });
});

authRoutes.patch("/users/:id", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) {
    return fail(res, 400, "Invalid account ID", "VALIDATION_ERROR");
  }
  const parsed = z.object({
    fullName: z.string().trim().min(2).max(100).optional(),
    email: z.string().email().toLowerCase().optional(),
    phone: z.string().regex(/^(\+92|0)?3\d{9}$/).optional(),
    cnic: z.string().regex(/^\d{5}-?\d{7}-?\d$/).optional(),
    role: z.enum(["Employee", "GM Admin", "Tentative Sheet Admin", "Store Keeper"]).optional(),
    status: z.enum(["Approved", "Rejected", "Inactive"]).optional(),
    password: z.string().min(12).max(128).optional(),
    reason: z.string().trim().min(3).max(500),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, parsed.error.issues[0].message, "VALIDATION_ERROR");
  const target = await User.findById(req.params.id).lean();
  if (!target) return fail(res, 404, "Account not found", "NOT_FOUND");
  const { reason, password, ...changes } = parsed.data;
  if (!Object.keys(changes).length && !password) return fail(res, 400, "Provide at least one account change", "VALIDATION_ERROR");
  if (target.role === "CEO Super Admin" && (changes.role || changes.status)) {
    return fail(res, 403, "The primary CEO role and status cannot be changed here", "FORBIDDEN");
  }
  if (target._id.equals(req.auth!.userId) && (changes.role || changes.status)) {
    return fail(res, 403, "You cannot change your own role or status", "FORBIDDEN");
  }

  const oldValues = {
    fullName: target.fullName,
    email: target.email,
    phone: target.phone,
    cnic: target.cnic,
    role: target.role,
    status: target.status,
  };
  const updates: Record<string, unknown> = { ...changes };
  if (password) updates.passwordHash = await hashPassword(password);
  const versionMatch: Record<string, unknown> = target.authVersion === undefined
    ? { $or: [{ authVersion: { $exists: false } }, { authVersion: 0 }] }
    : { authVersion: target.authVersion };
  const updated = await User.findOneAndUpdate(
    { _id: target._id, ...versionMatch },
    { $set: updates, $inc: { authVersion: 1 }, $unset: { refreshTokenHash: 1 } },
    { new: true, runValidators: true },
  ).select("employeeId fullName email phone cnic role status authVersion");
  if (!updated) return fail(res, 409, "Account changed during this update; reload and try again", "CONFLICT");

  if (
    target.status === "Pending" &&
    (changes.status === "Approved" || changes.status === "Rejected")
  ) {
    await AccountApproval.findOneAndUpdate(
      { user: target._id, status: "Pending" },
      { $set: { status: changes.status, approver: req.auth!.userId, reason, decidedAt: new Date() } },
    );
  }
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "CEO_ACCOUNT_UPDATED",
    targetRecord: target._id.toString(),
    previousValue: oldValues,
    newValue: {
      fullName: updated.fullName,
      email: updated.email,
      phone: updated.phone,
      cnic: updated.cnic,
      role: updated.role,
      status: updated.status,
      passwordChanged: Boolean(password),
    },
    reason,
    device: req.auth!.deviceId,
  });
  await Notification.create({
    recipient: updated._id,
    type: "ACCOUNT_UPDATED",
    title: "Account details updated",
    message: "Your account was updated by the CEO. Your sessions have ended; sign in again.",
  });
  return ok(res, {
    id: updated._id,
    employeeId: updated.employeeId,
    fullName: updated.fullName,
    email: updated.email,
    phone: updated.phone,
    cnic: updated.cnic,
    role: updated.role,
    status: updated.status,
    sessionsRevoked: true,
  });
});

authRoutes.post("/refresh", async (req, res) => {
  const parsed = z.object({ refreshToken: z.string() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Refresh token required", "VALIDATION_ERROR");
  try {
    const payload = jwt.verify(parsed.data.refreshToken, env.refreshSecret) as { sub: string; role: string; deviceId: string; ver?: number };
    const user = await User.findById(payload.sub).select("+refreshTokenHash");
    if (
      !user ||
      user.status !== "Approved" ||
      payload.role !== user.role ||
      !isCurrentAuthVersion(payload.ver, user.authVersion) ||
      !user.refreshTokenHash ||
      !(await bcrypt.compare(parsed.data.refreshToken, user.refreshTokenHash))
    ) return fail(res, 401, "Refresh token revoked", "SESSION_REVOKED");
    const device = await RegisteredDevice.findOne({ _id: payload.deviceId, user: payload.sub, status: "Active" });
    if (!device) return fail(res, 403, "Active device required", "DEVICE_INACTIVE");
    const authVersion = user.authVersion ?? 0;
    const access = accessToken(user._id, user.role, device._id, authVersion);
    const refresh = refreshToken(user._id, user.role, device._id, authVersion);
    user.refreshTokenHash = await bcrypt.hash(refresh, 12);
    await user.save();
    return ok(res, { accessToken: access, refreshToken: refresh });
  } catch {
    return fail(res, 401, "Invalid refresh token", "UNAUTHORIZED");
  }
});

authRoutes.post("/logout", requireAuth, async (req, res) => {
  await User.findByIdAndUpdate(req.auth!.userId, { $unset: { refreshTokenHash: 1 } });
  return ok(res, { loggedOut: true });
});

authRoutes.get("/me", requireAuth, async (req, res) => {
  const user = await User.findById(req.auth!.userId).lean();
  return ok(res, user);
});

authRoutes.get("/approvals/accounts", requireAuth, requireRoles("CEO Super Admin", "GM Admin"), async (req, res) => {
  const query: Record<string, unknown> = { status: "Pending" };
  const { role } = req.query;
  if (role) query.requestedRole = role;
  const items = await AccountApproval.find(query).populate("user", "fullName email phone cnic role employeeId").sort({ createdAt: -1 }).limit(100);
  return ok(res, items);
});

authRoutes.post("/approvals/accounts/:id", requireAuth, requireRoles("CEO Super Admin", "GM Admin"), async (req, res) => {
  const parsed = z.object({ decision: z.enum(["Approved", "Rejected"]), reason: z.string().optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Decision or reason is invalid", "VALIDATION_ERROR");
  const approval = await AccountApproval.findOne({ _id: req.params.id, status: "Pending" });
  if (!approval) return fail(res, 409, "Approval has already been finalized", "CONFLICT");
  const user = await User.findById(approval.user);
  if (!user) return fail(res, 404, "User not found", "NOT_FOUND");
  if (user._id.equals(req.auth!.userId)) return fail(res, 403, "You cannot decide your own account request", "FORBIDDEN");
  if (user.role === "GM Admin" && req.auth!.role !== "CEO Super Admin") return fail(res, 403, "Only CEO can approve GM Admin accounts", "FORBIDDEN");
  if (parsed.data.decision === "Approved" && user.role === "CEO Super Admin") return fail(res, 403, "CEO account setup is not a public approval process", "FORBIDDEN");
  const decidedAt = new Date();
  const finalized = await AccountApproval.findOneAndUpdate(
    { _id: approval._id, status: "Pending" },
    { $set: { status: parsed.data.decision, approver: req.auth!.userId, reason: parsed.data.reason, decidedAt } },
    { new: true },
  );
  if (!finalized) return fail(res, 409, "Approval has already been finalized", "CONFLICT");
  const updatedUser = await User.findOneAndUpdate(
    { _id: user._id, status: "Pending" },
    { $set: { status: parsed.data.decision } },
    { new: true },
  );
  if (!updatedUser) return fail(res, 409, "Account status has already changed", "CONFLICT");
  await AuditLog.create({ user: req.auth!.userId, role: req.auth!.role, action: `ACCOUNT_${parsed.data.decision.toUpperCase()}`, targetRecord: user._id.toString(), previousValue: { status: "Pending" }, newValue: { status: updatedUser.status }, reason: parsed.data.reason, device: req.auth!.deviceId });
  await Notification.create({
    recipient: user._id,
    type: `ACCOUNT_${parsed.data.decision.toUpperCase()}`,
    title: `Account ${parsed.data.decision.toLowerCase()}`,
    message: parsed.data.reason || `Your account was ${parsed.data.decision.toLowerCase()}.`,
  });
  return ok(res, { id: finalized._id, status: finalized.status });
});
