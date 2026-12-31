import { Router } from "express";
import bcrypt from "bcryptjs";
import jwt from "jsonwebtoken";
import mongoose from "mongoose";
import { randomBytes, randomUUID } from "node:crypto";
import rateLimit from "express-rate-limit";
import { z } from "zod";
import {
  generateAuthenticationOptions,
  generateRegistrationOptions,
  verifyAuthenticationResponse,
  verifyRegistrationResponse,
  type AuthenticationResponseJSON,
  type RegistrationResponseJSON,
} from "@simplewebauthn/server";
import { v2 as cloudinary } from "cloudinary";
import { cloudinarySdkConfig, env } from "../config/env.js";
import { dutyNames, requireAuth, requireRoles, allowRoleOrDuty } from "../middleware/auth.js";
import { AccountApproval, AuditLog, DeviceChallenge, Notification, RegisteredDevice, DeviceBindingRequest, Roles, User } from "../models/core.js";
import { accessToken, hashPassword, isCurrentAuthVersion, refreshToken, verifyPassword } from "../services/authService.js";
import { nextEmployeeCode } from "../services/employeeIds.js";
import { parseDevicePublicKey, verifyDeviceProof } from "../services/deviceProof.js";
import { canAddCEODevice, deviceRequestType, isAcceptableWebPasskey } from "../services/devicePolicy.js";
import { fail, ok } from "../utils/http.js";

export const authRoutes = Router();
cloudinary.config(cloudinarySdkConfig);
const loginLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 10, standardHeaders: true, legacyHeaders: false });
const passwordChangeLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 8, standardHeaders: true, legacyHeaders: false });
const deviceChallengeLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 20, standardHeaders: true, legacyHeaders: false });
const registrationLimiter = rateLimit({ windowMs: 60 * 60 * 1000, limit: 5, standardHeaders: true, legacyHeaders: false });
const bootstrapLimiter = rateLimit({ windowMs: 60 * 60 * 1000, limit: 3, standardHeaders: true, legacyHeaders: false });
const webAuthnLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 10, standardHeaders: true, legacyHeaders: false });

const photoSchema = z.object({
  fileName: z.string().trim().min(1).max(180),
  contentType: z.enum(["image/jpeg", "image/png"]),
  dataBase64: z.string().min(16).max(12_000_000),
});

const registrationSchema = z.object({
  fullName: z.string().trim().min(2).max(100),
  email: z.string().email().toLowerCase(),
  phone: z.string().regex(/^(\+92|0)?3\d{9}$/),
  cnic: z.string().regex(/^\d{5}-?\d{7}-?\d$/),
  password: z.string().min(8).max(128),
  confirmPassword: z.string(),
  photo: photoSchema,
}).strict().refine((value) => value.password === value.confirmPassword, { message: "Passwords do not match", path: ["confirmPassword"] });

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isRegistrationResponse(value: unknown): value is RegistrationResponseJSON {
  if (!isRecord(value) || !isRecord(value.response)) return false;
  return (
    typeof value.id === "string" &&
    typeof value.rawId === "string" &&
    value.type === "public-key" &&
    isRecord(value.clientExtensionResults) &&
    typeof value.response.clientDataJSON === "string" &&
    typeof value.response.attestationObject === "string"
  );
}

function isAuthenticationResponse(value: unknown): value is AuthenticationResponseJSON {
  if (!isRecord(value) || !isRecord(value.response)) return false;
  return (
    typeof value.id === "string" &&
    typeof value.rawId === "string" &&
    value.type === "public-key" &&
    isRecord(value.clientExtensionResults) &&
    typeof value.response.clientDataJSON === "string" &&
    typeof value.response.authenticatorData === "string" &&
    typeof value.response.signature === "string"
  );
}

function requireWebAuthnConfig(res: Parameters<typeof fail>[0]): boolean {
  if (env.webauthnRpId && env.webauthnOrigins.length > 0) return true;
  fail(res, 503, "Browser passkey sign-in is not configured for this website.", "WEBAUTHN_NOT_CONFIGURED");
  return false;
}

class WebAuthnFlowError extends Error {
  constructor(
    message: string,
    readonly statusCode: number,
    readonly code: string,
  ) {
    super(message);
  }
}

async function storeProfilePhoto(photo: z.infer<typeof photoSchema>) {
  if (!env.cloudinary.cloudName || !env.cloudinary.apiKey || !env.cloudinary.apiSecret) return null;
  const uploaded = await new Promise<any>((resolve, reject) => {
    const stream = cloudinary.uploader.upload_stream(
      { folder: "ttb-profiles", resource_type: "image" },
      (error, result) => error ? reject(error) : resolve(result),
    );
    stream.end(Buffer.from(photo.dataBase64, "base64"));
  });
  return {
    publicId: uploaded.public_id as string,
    secureUrl: uploaded.secure_url as string,
    uploadedAt: new Date(),
  };
}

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
  if (await User.exists({ role: "CEO Super Admin" })) return fail(res, 409, "Director account already exists", "CONFLICT");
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
  const { confirmPassword, password, photo, ...fields } = parsed.data;
  const existingUser = await User.findOne({
    $or: [{ email: fields.email }, { phone: fields.phone }, { cnic: fields.cnic }],
  })
    .select("email phone cnic status")
    .lean();
  if (existingUser) {
    if (existingUser.status === "Pending") {
      const approval = await AccountApproval.findOne({ user: existingUser._id, status: "Pending" }).select("_id");
      return ok(res, { approvalRequestId: approval?._id, status: "Pending" }, 200);
    }
    if (existingUser.email === fields.email) {
      return fail(res, 409, "An account with this email address already exists", "EMAIL_CONFLICT");
    }
    if (existingUser.phone === fields.phone) {
      return fail(res, 409, "An account with this phone number already exists", "PHONE_CONFLICT");
    }
    return fail(res, 409, "An account with this CNIC already exists", "CNIC_CONFLICT");
  }
  const photoRecord = await storeProfilePhoto(photo);
  if (!photoRecord) return fail(res, 503, "Profile photo storage is not configured", "SERVICE_UNAVAILABLE");
  const passwordHash = await hashPassword(password);
  let user;
  try {
    user = await User.create({
      ...fields,
      employeeId: await nextEmployeeCode(),
      passwordHash,
      role: "Employee",
      status: "Pending",
      profile: { photo: photoRecord },
    });
  } catch (error) {
    if (typeof error === "object" && error !== null && "code" in error && error.code === 11000) {
      const pending = await User.findOne({ email: fields.email, status: "Pending" }).select("_id");
      if (pending) {
        const approval = await AccountApproval.findOne({ user: pending._id, status: "Pending" }).select("_id");
        return ok(res, { approvalRequestId: approval?._id, status: "Pending" }, 200);
      }
    }
    throw error;
  }
  const approval = await AccountApproval.create({ user: user._id, requestedRole: user.role, status: "Pending" });
  const approvers = await User.find({
    status: "Approved",
    $or: [{ role: "CEO Super Admin" }, { grantedAuthorities: "accountApproval" }],
  }).select("_id");
  await Notification.create([
    {
      recipient: user._id,
      type: "REGISTRATION_PENDING",
      title: "Registration submitted",
      message: "Your account is awaiting approval.",
    },
    ...approvers.map((approver) => ({
      recipient: approver._id,
      type: "REGISTRATION_PENDING",
      title: "New account needs approval",
      message: `${user.fullName} registered and is waiting for approval.`,
    })),
  ]);
  return ok(res, { approvalRequestId: approval._id, status: "Pending" }, 201);
});

authRoutes.post("/webauthn/register/options", webAuthnLimiter, async (req, res) => {
  if (!requireWebAuthnConfig(res)) return;
  const parsed = z.object({
    identifier: z.string().min(3),
    password: z.string().min(1),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid passkey enrollment request", "VALIDATION_ERROR");
  const identifier = parsed.data.identifier.trim().toLowerCase();
  const user = await User.findOne({
    $or: [
      { email: identifier },
      { phone: parsed.data.identifier.trim() },
      { employeeId: parsed.data.identifier.trim() },
    ],
  }).select("+passwordHash");
  if (!user || !(await verifyPassword(parsed.data.password, user.passwordHash))) {
    return fail(res, 401, "Invalid credentials", "INVALID_CREDENTIALS");
  }
  if (user.status !== "Approved") return fail(res, 403, "Account approval is pending or inactive", "ACCOUNT_INACTIVE");
  if (
    user.role === "CEO Super Admin" &&
    !canAddCEODevice(await RegisteredDevice.countDocuments({ user: user._id, status: "Active" }))
  ) {
    return fail(
      res,
      409,
      "Five Director devices are already active. Remove an existing device before adding another.",
      "DEVICE_LIMIT_REACHED",
    );
  }

  const registeredCredentials = await RegisteredDevice.find({
    user: user._id,
    webauthnCredentialId: { $exists: true },
  }).select("webauthnCredentialId webauthnTransports").lean();
  const options = await generateRegistrationOptions({
    rpName: "TTB OpsDesk",
    rpID: env.webauthnRpId,
    userName: user.email,
    userDisplayName: user.fullName,
    userID: new Uint8Array(Buffer.from(user._id.toString(), "utf8")),
    attestationType: "none",
    authenticatorSelection: {
      authenticatorAttachment: "platform",
      residentKey: "required",
      userVerification: "required",
    },
    supportedAlgorithmIDs: [-7],
    excludeCredentials: registeredCredentials.flatMap((device) =>
      device.webauthnCredentialId
        ? [{
            id: device.webauthnCredentialId,
            transports: device.webauthnTransports,
          }]
        : []
    ),
  });
  const challengeId = randomUUID();
  await DeviceChallenge.create({
    _id: challengeId,
    platform: "web",
    purpose: "webauthn-registration",
    user: user._id,
    challenge: options.challenge,
    expiresAt: new Date(Date.now() + 2 * 60 * 1000),
  });
  return ok(res, { challengeId, options });
});

authRoutes.post("/webauthn/register/verify", webAuthnLimiter, async (req, res) => {
  if (!requireWebAuthnConfig(res)) return;
  const parsed = z.object({
    identifier: z.string().min(3),
    password: z.string().min(1),
    challengeId: z.string().uuid(),
    deviceModel: z.string().min(1).max(200),
    credential: z.unknown(),
  }).strict().safeParse(req.body);
  if (!parsed.success || !isRegistrationResponse(parsed.data.credential)) {
    return fail(res, 400, "Invalid passkey registration response", "VALIDATION_ERROR");
  }
  const registrationResponse = parsed.data.credential;
  const identifier = parsed.data.identifier.trim().toLowerCase();
  const user = await User.findOne({
    $or: [
      { email: identifier },
      { phone: parsed.data.identifier.trim() },
      { employeeId: parsed.data.identifier.trim() },
    ],
  }).select("+passwordHash");
  if (!user || !(await verifyPassword(parsed.data.password, user.passwordHash))) {
    return fail(res, 401, "Invalid credentials", "INVALID_CREDENTIALS");
  }
  if (user.status !== "Approved") return fail(res, 403, "Account approval is pending or inactive", "ACCOUNT_INACTIVE");
  const challenge = await DeviceChallenge.findOneAndDelete({
    _id: parsed.data.challengeId,
    platform: "web",
    purpose: "webauthn-registration",
    user: user._id,
    expiresAt: { $gt: new Date() },
  });
  if (!challenge) return fail(res, 401, "Passkey registration challenge expired or was already used", "CHALLENGE_INVALID");
  const verification = await verifyRegistrationResponse({
    response: registrationResponse,
    expectedChallenge: challenge.challenge,
    expectedOrigin: env.webauthnOrigins,
    expectedRPID: env.webauthnRpId,
    requireUserVerification: true,
    supportedAlgorithmIDs: [-7],
  });
  if (!verification.verified) {
    return fail(res, 401, "Passkey registration could not be verified", "WEBAUTHN_PROOF_INVALID");
  }
  if (
    registrationResponse.authenticatorAttachment &&
    registrationResponse.authenticatorAttachment !== "platform"
  ) {
    return fail(res, 403, "Use a passkey stored on this device", "PASSKEY_NOT_DEVICE_BOUND");
  }
  const { credential, credentialDeviceType, credentialBackedUp, userVerified } =
    verification.registrationInfo;
  if (!isAcceptableWebPasskey(userVerified)) {
    return fail(
      res,
      403,
      "Confirm the passkey with fingerprint, face, or screen lock.",
      "PASSKEY_NOT_DEVICE_BOUND",
    );
  }

  const session = await mongoose.startSession();
  let createdDevice: InstanceType<typeof RegisteredDevice> | undefined;
  let pendingRequestId: mongoose.Types.ObjectId | undefined;
  let automaticallyApproved = false;
  try {
    await session.withTransaction(async () => {
      const currentUser = await User.findById(user._id).session(session);
      if (!currentUser || currentUser.status !== "Approved") {
        throw new WebAuthnFlowError("Account is no longer active", 403, "ACCOUNT_INACTIVE");
      }
      await User.updateOne(
        { _id: currentUser._id },
        { $inc: { devicePolicyVersion: 1 } },
        { session },
      );
      const registeredKeys = await RegisteredDevice.find({ user: currentUser._id })
        .select("publicKey webauthnCredentialId")
        .session(session)
        .lean();
      const activeCount = await RegisteredDevice.countDocuments({
        user: currentUser._id,
        status: "Active",
      }).session(session);
      if (currentUser.role === "CEO Super Admin" && !canAddCEODevice(activeCount)) {
        throw new WebAuthnFlowError(
          "Five Director devices are already active. Remove an existing device before adding another.",
          409,
          "DEVICE_LIMIT_REACHED",
        );
      }
      if (registeredKeys.some((item) => item.webauthnCredentialId === credential.id)) {
        throw new WebAuthnFlowError("This passkey is already registered", 409, "CONFLICT");
      }
      const hasEverRegisteredSecureKey = registeredKeys.some((item) =>
        Boolean(item.webauthnCredentialId) || parseDevicePublicKey(item.publicKey) !== null
      );
      automaticallyApproved =
        currentUser.role === "CEO Super Admin" && !hasEverRegisteredSecureKey;
      const previousActiveDevice = currentUser.role === "CEO Super Admin" || automaticallyApproved
        ? null
        : await RegisteredDevice.findOne({ user: currentUser._id, status: "Active" })
            .sort({ createdAt: -1 })
            .session(session);
      if (automaticallyApproved) {
        await RegisteredDevice.updateMany(
          { user: currentUser._id, status: "Active" },
          { $set: { status: "Revoked", revokedAt: new Date() } },
          { session },
        );
      }
      const [device] = await RegisteredDevice.create([{
        user: currentUser._id,
        publicKey: `webauthn:${credential.id}`,
        webauthnCredentialId: credential.id,
        webauthnPublicKey: Buffer.from(credential.publicKey),
        webauthnCounter: credential.counter,
        webauthnTransports: registrationResponse.response.transports ?? [],
        webauthnDeviceType: credentialDeviceType,
        webauthnBackedUp: credentialBackedUp,
        deviceModel: parsed.data.deviceModel,
        platform: "web",
        status: automaticallyApproved ? "Active" : "Pending",
        ...(automaticallyApproved ? { approvedBy: currentUser._id } : {}),
        ...(previousActiveDevice ? { replacementOf: previousActiveDevice._id } : {}),
      }], { session });
      createdDevice = device;
      if (automaticallyApproved) {
        await AuditLog.create([{
          user: currentUser._id,
          role: currentUser.role,
          action: "CEO_INITIAL_DEVICE_ENROLLED",
          targetRecord: device._id.toString(),
          newValue: {
            status: "Active",
            platform: device.platform,
            deviceModel: device.deviceModel,
            keyType: "WebAuthn-P256",
          },
        }], { session });
        return;
      }
      const [bindingRequest] = await DeviceBindingRequest.create([{
        user: currentUser._id,
        device: device._id,
        type: deviceRequestType({
          targetRole: currentUser.role,
          activeDeviceCount: activeCount,
          hasPreviousDevice: previousActiveDevice !== null,
        }),
        status: "Pending",
      }], { session });
      pendingRequestId = bindingRequest._id;
      await AuditLog.create([{
        user: currentUser._id,
        role: currentUser.role,
        action: "DEVICE_BINDING_REQUESTED",
        targetRecord: device._id.toString(),
        newValue: {
          status: "Pending",
          platform: device.platform,
          deviceModel: device.deviceModel,
          requestType: bindingRequest.type,
          keyType: "WebAuthn-P256",
        },
      }], { session });
      await Notification.create([{
        recipient: currentUser._id,
        type: "DEVICE_BINDING_REQUESTED",
        title: "Device approval requested",
        message: "Your browser device is awaiting approval from an active administrator device.",
      }], { session });
    });
  } catch (error) {
    if (error instanceof WebAuthnFlowError) {
      return fail(res, error.statusCode, error.message, error.code);
    }
    throw error;
  } finally {
    await session.endSession();
  }
  if (!createdDevice) {
    return fail(res, 500, "The browser device could not be saved", "DEVICE_REGISTRATION_FAILED");
  }
  if (!automaticallyApproved) {
    return ok(res, {
      deviceEnrollmentRequired: true,
      requestId: pendingRequestId,
      status: "Pending",
    }, 202);
  }
  const access = accessToken(user._id, user.role, createdDevice._id, user.authVersion ?? 0);
  const refresh = refreshToken(user._id, user.role, createdDevice._id, user.authVersion ?? 0);
  createdDevice.refreshTokenHash = await bcrypt.hash(refresh, 12);
  await createdDevice.save();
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
      grantedAuthorities: user.grantedAuthorities || [],
      profile: user.profile,
    },
  });
});

authRoutes.post("/webauthn/login/options", webAuthnLimiter, async (req, res) => {
  if (!requireWebAuthnConfig(res)) return;
  const parsed = z.object({
    identifier: z.string().min(3),
    password: z.string().min(1),
    credentialId: z.string().min(1).max(1024),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid passkey sign-in request", "VALIDATION_ERROR");
  const identifier = parsed.data.identifier.trim().toLowerCase();
  const user = await User.findOne({
    $or: [
      { email: identifier },
      { phone: parsed.data.identifier.trim() },
      { employeeId: parsed.data.identifier.trim() },
    ],
  }).select("+passwordHash");
  if (!user || !(await verifyPassword(parsed.data.password, user.passwordHash))) {
    return fail(res, 401, "Invalid credentials", "INVALID_CREDENTIALS");
  }
  if (user.status !== "Approved") return fail(res, 403, "Account approval is pending or inactive", "ACCOUNT_INACTIVE");
  const device = await RegisteredDevice.findOne({
    user: user._id,
    platform: "web",
    webauthnCredentialId: parsed.data.credentialId,
  });
  if (!device) return fail(res, 403, "This browser passkey is not registered. Register this browser again.", "WEBAUTHN_CREDENTIAL_NOT_FOUND");
  if (device.status === "Pending") {
    return ok(res, { deviceEnrollmentRequired: true, status: "Pending" }, 202);
  }
  if (device.status !== "Active") {
    return fail(res, 403, "This browser device is not approved", "DEVICE_NOT_APPROVED");
  }
  const options = await generateAuthenticationOptions({
    rpID: env.webauthnRpId,
    allowCredentials: [{
      id: parsed.data.credentialId,
      transports: device.webauthnTransports,
    }],
    userVerification: "required",
  });
  const challengeId = randomUUID();
  await DeviceChallenge.create({
    _id: challengeId,
    publicKey: device.publicKey,
    platform: "web",
    purpose: "webauthn-authentication",
    user: user._id,
    challenge: options.challenge,
    expiresAt: new Date(Date.now() + 2 * 60 * 1000),
  });
  return ok(res, { challengeId, options });
});

authRoutes.post("/webauthn/login/verify", webAuthnLimiter, async (req, res) => {
  if (!requireWebAuthnConfig(res)) return;
  const parsed = z.object({
    identifier: z.string().min(3),
    password: z.string().min(1),
    challengeId: z.string().uuid(),
    credential: z.unknown(),
  }).strict().safeParse(req.body);
  if (!parsed.success || !isAuthenticationResponse(parsed.data.credential)) {
    return fail(res, 400, "Invalid passkey sign-in response", "VALIDATION_ERROR");
  }
  const identifier = parsed.data.identifier.trim().toLowerCase();
  const user = await User.findOne({
    $or: [
      { email: identifier },
      { phone: parsed.data.identifier.trim() },
      { employeeId: parsed.data.identifier.trim() },
    ],
  }).select("+passwordHash");
  if (!user || !(await verifyPassword(parsed.data.password, user.passwordHash))) {
    return fail(res, 401, "Invalid credentials", "INVALID_CREDENTIALS");
  }
  if (user.status !== "Approved") return fail(res, 403, "Account approval is pending or inactive", "ACCOUNT_INACTIVE");
  const challenge = await DeviceChallenge.findOneAndDelete({
    _id: parsed.data.challengeId,
    platform: "web",
    purpose: "webauthn-authentication",
    user: user._id,
    expiresAt: { $gt: new Date() },
  });
  if (!challenge) return fail(res, 401, "Passkey challenge expired or was already used", "CHALLENGE_INVALID");
  const device = await RegisteredDevice.findOne({
    user: user._id,
    platform: "web",
    webauthnCredentialId: parsed.data.credential.id,
    status: { $in: ["Active", "Pending"] },
  });
  if (!device || !device.webauthnCredentialId || !device.webauthnPublicKey) {
    return fail(res, 401, "Passkey device is not eligible", "WEBAUTHN_PROOF_INVALID");
  }
  const verification = await verifyAuthenticationResponse({
    response: parsed.data.credential,
    expectedChallenge: challenge.challenge,
    expectedOrigin: env.webauthnOrigins,
    expectedRPID: env.webauthnRpId,
    requireUserVerification: true,
    credential: {
      id: device.webauthnCredentialId,
      publicKey: new Uint8Array(device.webauthnPublicKey),
      counter: device.webauthnCounter ?? 0,
      transports: device.webauthnTransports,
    },
  });
  if (
    !verification.verified ||
    !isAcceptableWebPasskey(verification.authenticationInfo.userVerified)
  ) {
    return fail(res, 401, "Secure browser device verification failed", "WEBAUTHN_PROOF_INVALID");
  }
  device.webauthnCounter = verification.authenticationInfo.newCounter;
  if (device.status === "Pending") {
    await device.save();
    return ok(res, { deviceEnrollmentRequired: true, status: "Pending" }, 202);
  }
  const authVersion = user.authVersion ?? 0;
  const access = accessToken(user._id, user.role, device._id, authVersion);
  const refresh = refreshToken(user._id, user.role, device._id, authVersion);
  device.refreshTokenHash = await bcrypt.hash(refresh, 12);
  await device.save();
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
      grantedAuthorities: user.grantedAuthorities || [],
      profile: user.profile,
    },
  });
});

authRoutes.post("/dev-login", loginLimiter, async (req, res) => {
  if (env.nodeEnv !== "development") return fail(res, 404, "Route not found", "NOT_FOUND");
  const parsed = z.object({
    identifier: z.string().min(3),
    password: z.string().min(1),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid login request", "VALIDATION_ERROR");
  const identifier = parsed.data.identifier.trim().toLowerCase();
  const user = await User.findOne({
    $or: [
      { email: identifier },
      { phone: parsed.data.identifier.trim() },
      { employeeId: parsed.data.identifier.trim() },
    ],
  }).select("+passwordHash");
  if (!user || !(await verifyPassword(parsed.data.password, user.passwordHash))) {
    return fail(res, 401, "Invalid credentials", "INVALID_CREDENTIALS");
  }
  if (user.status !== "Approved") return fail(res, 403, "Account approval is pending or inactive", "ACCOUNT_INACTIVE");
  const activeDevice = await RegisteredDevice.findOne({ user: user._id, status: "Active" }).sort({ createdAt: -1 });
  if (!activeDevice) return fail(res, 403, "This account has no approved device yet", "DEVICE_INACTIVE");
  const authVersion = user.authVersion ?? 0;
  const access = jwt.sign(
    { sub: user._id.toString(), role: user.role, deviceId: activeDevice._id.toString(), ver: authVersion },
    env.accessSecret,
    { expiresIn: "12h" },
  );
  const refresh = jwt.sign(
    { sub: user._id.toString(), role: user.role, deviceId: activeDevice._id.toString(), ver: authVersion },
    env.refreshSecret,
    { expiresIn: "12h" },
  );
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
      grantedAuthorities: user.grantedAuthorities || [],
      profile: user.profile,
    },
  });
});

authRoutes.post("/web-login", loginLimiter, async (req, res) => {
  const parsed = z.object({
    identifier: z.string().min(3),
    password: z.string().min(1),
    deviceId: z.string().uuid(),
    deviceModel: z.string().min(1).max(200),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Invalid login request", "VALIDATION_ERROR");
  const identifier = parsed.data.identifier.trim().toLowerCase();
  const user = await User.findOne({
    $or: [
      { email: identifier },
      { phone: parsed.data.identifier.trim() },
      { employeeId: parsed.data.identifier.trim() },
    ],
  }).select("+passwordHash +refreshTokenHash");
  if (!user || !(await verifyPassword(parsed.data.password, user.passwordHash))) {
    return fail(res, 401, "Invalid credentials", "INVALID_CREDENTIALS");
  }
  if (user.status !== "Approved") return fail(res, 403, "Account approval is pending or inactive", "ACCOUNT_INACTIVE");

  const publicKey = `web:${parsed.data.deviceId}`;
  let device = await RegisteredDevice.findOne({
    user: user._id,
    publicKey,
    platform: "web",
  });
  if (device?.status === "Rejected" || device?.status === "Revoked") {
    return fail(res, 403, "This browser is not approved. Request approval from an administrator.", "DEVICE_NOT_APPROVED");
  }
  if (device?.status === "Pending") {
    return ok(res, { deviceEnrollmentRequired: true, requestId: device._id, status: "Pending" }, 202);
  }
  if (!device) {
    const registeredKeys = user.role === "CEO Super Admin"
      ? await RegisteredDevice.find({ user: user._id }, "publicKey webauthnCredentialId").lean()
      : [];
    const hasEverRegisteredSecureKey = registeredKeys.some((item) =>
      Boolean(item.webauthnCredentialId) || parseDevicePublicKey(item.publicKey) !== null || String(item.publicKey).startsWith("web:")
    );
    const activeDeviceCount = user.role === "CEO Super Admin"
      ? await RegisteredDevice.countDocuments({ user: user._id, status: "Active" })
      : 0;
    if (user.role === "CEO Super Admin" && !canAddCEODevice(activeDeviceCount)) {
      return fail(
        res,
        409,
        "Five Director devices are already active. Remove an existing device before adding another.",
        "DEVICE_LIMIT_REACHED",
      );
    }
    const automaticallyApproved = user.role === "CEO Super Admin" && !hasEverRegisteredSecureKey;
    if (automaticallyApproved) {
      await RegisteredDevice.updateMany(
        { user: user._id, status: "Active" },
        { $set: { status: "Revoked", revokedAt: new Date() } },
      );
      device = await RegisteredDevice.create({
        user: user._id,
        publicKey,
        deviceModel: parsed.data.deviceModel,
        platform: "web",
        status: "Active",
        approvedBy: user._id,
      });
    } else {
      const previousActiveDevice = user.role === "CEO Super Admin"
        ? null
        : await RegisteredDevice.findOne({ user: user._id, status: "Active" }).sort({ createdAt: -1 });
      device = await RegisteredDevice.create({
        user: user._id,
        publicKey,
        deviceModel: parsed.data.deviceModel,
        platform: "web",
        status: "Pending",
        ...(previousActiveDevice ? { replacementOf: previousActiveDevice._id } : {}),
      });
      const request = await DeviceBindingRequest.create({
        user: user._id,
        device: device._id,
        type: deviceRequestType({
          targetRole: user.role,
          activeDeviceCount,
          hasPreviousDevice: previousActiveDevice !== null,
        }),
        status: "Pending",
      });
      await AuditLog.create({
        user: user._id,
        role: user.role,
        action: "DEVICE_BINDING_REQUESTED",
        targetRecord: device._id.toString(),
        newValue: {
          status: "Pending",
          platform: device.platform,
          deviceModel: device.deviceModel,
          requestType: request.type,
        },
      });
      await Notification.create({
        recipient: user._id,
        type: "DEVICE_BINDING_REQUESTED",
        title: "Device approval requested",
        message: "Your browser is awaiting approval from an administrator.",
      });
      return ok(res, { deviceEnrollmentRequired: true, requestId: device._id, status: "Pending" }, 202);
    }
  }

  const authVersion = user.authVersion ?? 0;
  const access = accessToken(user._id, user.role, device._id, authVersion);
  const refresh = refreshToken(user._id, user.role, device._id, authVersion);
  device.refreshTokenHash = await bcrypt.hash(refresh, 12);
  await device.save();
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
      grantedAuthorities: user.grantedAuthorities || [],
      profile: user.profile,
    },
  });
});

authRoutes.post("/login", loginLimiter, async (req, res) => {
  const parsed = z.object({
    identifier: z.string().min(3),
    password: z.string().min(1),
    publicKey: z.string().min(80).max(1024),
    challengeId: z.string().uuid(),
    signature: z.string().min(80).max(256),
    deviceModel: z.string().min(1).max(200),
    platform: z.enum(["android", "ios"]),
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
    (challenge.platform !== undefined && challenge.platform !== parsed.data.platform) ||
    !verifyDeviceProof(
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
  if (activeDevice && activeDevice.platform !== parsed.data.platform) {
    return fail(res, 403, "The registered device platform does not match.", "DEVICE_PLATFORM_MISMATCH");
  }
  if (!activeDevice) {
    const alreadyRequested = await RegisteredDevice.findOne({ user: user._id, publicKey: parsed.data.publicKey });
    const registeredKeys = user.role === "CEO Super Admin"
      ? await RegisteredDevice.find({ user: user._id }, "publicKey webauthnCredentialId").lean()
      : [];
    const hasEverRegisteredSecureKey = registeredKeys.some((device) =>
      Boolean(device.webauthnCredentialId) || parseDevicePublicKey(device.publicKey) !== null
    );
    const activeDeviceCount = user.role === "CEO Super Admin"
      ? await RegisteredDevice.countDocuments({ user: user._id, status: "Active" })
      : 0;
    if (user.role === "CEO Super Admin" && !canAddCEODevice(activeDeviceCount)) {
      return fail(
        res,
        409,
        "Five Director devices are already active. Remove an existing device before adding another.",
        "DEVICE_LIMIT_REACHED",
      );
    }
    if (user.role === "CEO Super Admin" && !hasEverRegisteredSecureKey) {
      await RegisteredDevice.updateMany(
        { user: user._id, status: "Active" },
        { $set: { status: "Revoked", revokedAt: new Date() } },
      );
      activeDevice = await RegisteredDevice.create({
        user: user._id,
        publicKey: parsed.data.publicKey,
        deviceModel: parsed.data.deviceModel,
        platform: parsed.data.platform,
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
        newValue: {
          status: "Active",
          platform: activeDevice.platform,
          deviceModel: activeDevice.deviceModel,
          keyType: "P-256",
        },
      });
    } else {
      if (alreadyRequested && alreadyRequested.platform !== parsed.data.platform) {
        return fail(res, 403, "The registered device platform does not match.", "DEVICE_PLATFORM_MISMATCH");
      }
      if (alreadyRequested?.status === "Rejected" || alreadyRequested?.status === "Revoked") {
        return fail(res, 403, "This device is not approved. Request approval from an administrator.", "DEVICE_NOT_APPROVED");
      }
      if (!alreadyRequested) {
        const previousActiveDevice = user.role === "CEO Super Admin"
          ? null
          : await RegisteredDevice.findOne({
              user: user._id,
              status: "Active",
            }).sort({ createdAt: -1 });
        const device = await RegisteredDevice.create({
          user: user._id,
          publicKey: parsed.data.publicKey,
          deviceModel: parsed.data.deviceModel,
          platform: parsed.data.platform,
          status: "Pending",
          ...(previousActiveDevice ? { replacementOf: previousActiveDevice._id } : {}),
        });
        const request = await DeviceBindingRequest.create({
          user: user._id,
          device: device._id,
            type: deviceRequestType({
              targetRole: user.role,
              activeDeviceCount,
              hasPreviousDevice: previousActiveDevice !== null,
            }),
          status: "Pending",
        });
        await AuditLog.create({
          user: user._id,
          role: user.role,
          action: "DEVICE_BINDING_REQUESTED",
          targetRecord: device._id.toString(),
          newValue: {
            status: "Pending",
            platform: device.platform,
            deviceModel: device.deviceModel,
            requestType: request.type,
          },
        });
        return ok(res, { deviceEnrollmentRequired: true, requestId: device._id, status: "Pending" }, 202);
      }
      return ok(res, { deviceEnrollmentRequired: true, requestId: alreadyRequested._id, status: alreadyRequested.status }, 202);
    }
  }
  const authVersion = user.authVersion ?? 0;
  const access = accessToken(user._id, user.role, activeDevice._id, authVersion);
  const refresh = refreshToken(user._id, user.role, activeDevice._id, authVersion);
  activeDevice.refreshTokenHash = await bcrypt.hash(refresh, 12);
  await activeDevice.save();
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
      grantedAuthorities: user.grantedAuthorities || [],
      profile: user.profile,
    },
  });
});

authRoutes.post("/device/challenge", deviceChallengeLimiter, async (req, res) => {
  const parsed = z.object({
    publicKey: z.string().min(80).max(1024),
    platform: z.enum(["android", "ios"]).optional().default("android"),
  }).safeParse(req.body);
  if (!parsed.success || !parseDevicePublicKey(parsed.data.publicKey)) {
    return fail(res, 400, "A valid P-256 device public key is required", "VALIDATION_ERROR");
  }
  const challengeId = randomUUID();
  const challenge = randomBytes(32).toString("hex");
  await DeviceChallenge.create({
    _id: challengeId,
    publicKey: parsed.data.publicKey,
    platform: parsed.data.platform,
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
    photo: photoSchema,
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, parsed.error.issues[0]?.message || "A profile photo is required", "VALIDATION_ERROR");
  if (await User.exists({ $or: [{ email: parsed.data.email }, { phone: parsed.data.phone }, { cnic: parsed.data.cnic }] })) {
    return fail(res, 409, "Email, phone or CNIC already exists", "CONFLICT");
  }
  const photoRecord = await storeProfilePhoto(parsed.data.photo);
  if (!photoRecord) return fail(res, 503, "Profile photo storage is not configured", "SERVICE_UNAVAILABLE");
  const { password, photo: _photo, ...fields } = parsed.data;
  const user = await User.create({
    ...fields,
    employeeId: await nextEmployeeCode(),
    passwordHash: await hashPassword(password),
    status: "Approved",
    grantedAuthorities: [],
    profile: { photo: photoRecord },
  });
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

authRoutes.get("/duty-grants", requireAuth, requireRoles("CEO Super Admin"), async (_req, res) => {
  const people = await User.find({ status: "Approved" })
    .select("fullName employeeId role grantedAuthorities")
    .sort({ fullName: 1 })
    .lean();
  return ok(res, people.map((person) => ({
    id: person._id,
    fullName: person.fullName,
    employeeId: person.employeeId || "",
    role: person.role,
    authorities: person.grantedAuthorities || [],
  })));
});

authRoutes.patch("/users/:id/authorities", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) return fail(res, 400, "Invalid account ID", "VALIDATION_ERROR");
  const parsed = z.object({
    authorities: z.array(z.enum(dutyNames)).max(dutyNames.length),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Choose a valid extra duty", "VALIDATION_ERROR");
  const authorities = [...new Set(parsed.data.authorities)];
  const target = await User.findById(req.params.id).select("fullName grantedAuthorities status");
  if (!target || target.status !== "Approved") return fail(res, 404, "Approved account not found", "NOT_FOUND");
  const previous = [...(target.grantedAuthorities || [])];
  target.grantedAuthorities = authorities;
  await target.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "DUTY_AUTHORITY_UPDATED",
    targetRecord: target._id.toString(),
    previousValue: { authorities: previous },
    newValue: { authorities },
    reason: "CEO updated extra duties",
    device: req.auth!.deviceId,
  });
  const dutyLabels: Record<string, string> = {
    store: "Store Management",
    officeInventory: "Office Inventory",
    tentativeSheet: "Tentative sheet",
    leaveApproval: "Leave approval",
    employeeLeave: "Employee Leave Approvals",
    staffLeave: "Staff Leave Approvals",
    hsse: "HSSE",
    expenseControl: "Expense Claims",
    dailyReports: "Daily Work Reports",
    accountApproval: "Account Approval Requests",
    deviceBinding: "Device Approval Requests",
    securityLogs: "Security Logs",
    lateCheckIn: "Late Check-in Approvals",
    attendanceSheet: "Monthly Attendance Sheet",
    downloadRecords: "Download Records",
    employeeAttendance: "Employee Attendance",
    staffAttendance: "Staff Attendance",
    attendanceCalendar: "Attendance Calendar",
    gpsRecords: "GPS Location Records",
    missingCheckOut: "Missing Check-out Review",
    lwpRecords: "LWP Records",
    attendanceReports: "Attendance Reports",
  };
  await Notification.create({
    recipient: target._id,
    type: "DUTY_AUTHORITY_UPDATED",
    title: "Extra duties updated",
    message: authorities.length
      ? `The Director gave you extra duties: ${authorities.map((duty) => dutyLabels[duty] || duty).join(", ")}.`
      : "The Director removed your extra duties.",
  });
  return ok(res, { id: target._id, authorities });
});

authRoutes.delete("/users/:id", requireAuth, requireRoles("CEO Super Admin"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.id)) {
    return fail(res, 400, "Invalid account ID", "VALIDATION_ERROR");
  }
  const target = await User.findById(req.params.id).select("fullName email role employeeId phone");
  if (!target) return fail(res, 404, "Account not found", "NOT_FOUND");
  if (target._id.equals(req.auth!.userId)) {
    return fail(res, 403, "You cannot delete your own account", "FORBIDDEN");
  }
  await Promise.all([
    RegisteredDevice.deleteMany({ user: target._id }),
    AccountApproval.deleteMany({ user: target._id }),
    DeviceBindingRequest.deleteMany({ user: target._id }),
    Notification.deleteMany({ recipient: target._id }),
    DeviceChallenge.deleteMany({ user: target._id }),
  ]);
  await User.deleteOne({ _id: target._id });
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "CEO_ACCOUNT_DELETED",
    targetRecord: target._id.toString(),
    previousValue: {
      fullName: target.fullName,
      email: target.email,
      phone: target.phone,
      employeeId: target.employeeId,
      role: target.role,
    },
    newValue: { deleted: true },
    reason: "Account permanently deleted by the CEO",
    device: req.auth!.deviceId,
  });
  return ok(res, { deleted: true, id: target._id });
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
    return fail(res, 403, "The primary Director role and status cannot be changed here", "FORBIDDEN");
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
  const accountUpdate: Record<string, unknown> = {
    $set: updates,
    $inc: { authVersion: 1 },
    $unset: { refreshTokenHash: 1 },
  };
  const updated = await User.findOneAndUpdate(
    { _id: target._id, ...versionMatch },
    accountUpdate,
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
    message: "Your account was updated by the Director. Your sessions have ended; sign in again.",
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
      !isCurrentAuthVersion(payload.ver, user.authVersion)
    ) return fail(res, 401, "Refresh token revoked", "SESSION_REVOKED");
    const device = await RegisteredDevice.findOne({ _id: payload.deviceId, user: payload.sub, status: "Active" })
      .select("+refreshTokenHash");
    if (!device) return fail(res, 403, "Active device required", "DEVICE_INACTIVE");
    const legacyRefreshToken = !device.refreshTokenHash && user.refreshTokenHash
      ? await bcrypt.compare(parsed.data.refreshToken, user.refreshTokenHash)
      : false;
    if (
      device.refreshTokenHash
        ? !(await bcrypt.compare(parsed.data.refreshToken, device.refreshTokenHash))
        : !legacyRefreshToken
    ) return fail(res, 401, "Refresh token revoked", "SESSION_REVOKED");
    const authVersion = user.authVersion ?? 0;
    const access = accessToken(user._id, user.role, device._id, authVersion);
    const refresh = refreshToken(user._id, user.role, device._id, authVersion);
    device.refreshTokenHash = await bcrypt.hash(refresh, 12);
    await device.save();
    if (legacyRefreshToken) {
      user.refreshTokenHash = undefined;
      await user.save();
    }
    return ok(res, { accessToken: access, refreshToken: refresh });
  } catch {
    return fail(res, 401, "Invalid refresh token", "UNAUTHORIZED");
  }
});

authRoutes.post("/logout", requireAuth, async (req, res) => {
  await RegisteredDevice.findOneAndUpdate(
    { _id: req.auth!.deviceId, user: req.auth!.userId, status: "Active" },
    { $unset: { refreshTokenHash: 1 } },
  );
  return ok(res, { loggedOut: true });
});

authRoutes.get("/me", requireAuth, async (req, res) => {
  const user = await User.findById(req.auth!.userId)
    .select("employeeId fullName email phone role profile status grantedAuthorities")
    .lean();
  return ok(res, user);
});

authRoutes.patch("/profile", requireAuth, async (req, res) => {
  const phoneSchema = z.string().regex(/^(\+92|0)?3\d{9}$/);
  const parsed = z.object({
    fullName: z.string().trim().min(2).max(100),
    email: z.string().email().toLowerCase(),
    employeeId: z.string().trim().max(40).regex(/^[A-Za-z0-9-]*$/),
    phone: phoneSchema,
    profile: z.object({
      department: z.string().trim().max(80),
      jobTitle: z.string().trim().max(80),
      supervisorName: z.string().trim().max(100),
      dateOfBirth: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).nullable(),
      address: z.string().trim().max(500),
      emergencyContactName: z.string().trim().max(100),
      emergencyContactPhone: z.union([phoneSchema, z.literal("")]),
    }).strict(),
    photo: photoSchema.optional(),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Profile details are invalid", "VALIDATION_ERROR");
  if (parsed.data.profile.dateOfBirth) {
    const date = new Date(`${parsed.data.profile.dateOfBirth}T00:00:00Z`);
    if (Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== parsed.data.profile.dateOfBirth) {
      return fail(res, 400, "Date of birth is invalid", "VALIDATION_ERROR");
    }
  }
  const existingPhone = await User.exists({
    phone: parsed.data.phone,
    _id: { $ne: req.auth!.userId },
  });
  if (existingPhone) return fail(res, 409, "Contact number is already in use", "CONFLICT");
  const existingEmail = await User.exists({
    email: parsed.data.email,
    _id: { $ne: req.auth!.userId },
  });
  if (existingEmail) return fail(res, 409, "Email address is already in use", "CONFLICT");
  if (parsed.data.employeeId) {
    const existingEmployeeId = await User.exists({
      employeeId: parsed.data.employeeId,
      _id: { $ne: req.auth!.userId },
    });
    if (existingEmployeeId) return fail(res, 409, "Employee ID is already in use", "CONFLICT");
  }
  let photoRecord: Awaited<ReturnType<typeof storeProfilePhoto>> | undefined;
  if (parsed.data.photo) {
    photoRecord = await storeProfilePhoto(parsed.data.photo);
    if (!photoRecord) return fail(res, 503, "Profile photo storage is not configured", "SERVICE_UNAVAILABLE");
  } else {
    const current = await User.findById(req.auth!.userId).select("profile.photo.secureUrl");
    if (!current?.profile?.photo?.secureUrl) {
      return fail(res, 400, "A profile photo is required", "VALIDATION_ERROR");
    }
  }
  try {
    const updated = await User.findByIdAndUpdate(
      req.auth!.userId,
      {
        $set: {
          fullName: parsed.data.fullName,
          email: parsed.data.email,
          phone: parsed.data.phone,
          ...(parsed.data.employeeId
            ? { employeeId: parsed.data.employeeId }
            : {}),
          "profile.department": parsed.data.profile.department,
          "profile.jobTitle": parsed.data.profile.jobTitle,
          "profile.supervisorName": parsed.data.profile.supervisorName,
          "profile.dateOfBirth": parsed.data.profile.dateOfBirth,
          "profile.address": parsed.data.profile.address,
          "profile.emergencyContactName": parsed.data.profile.emergencyContactName,
          "profile.emergencyContactPhone": parsed.data.profile.emergencyContactPhone,
          ...(photoRecord ? { "profile.photo": photoRecord } : {}),
        },
        ...(parsed.data.employeeId ? {} : { $unset: { employeeId: 1 } }),
      },
      { new: true, runValidators: true },
    ).select("employeeId fullName email phone role profile");
    if (!updated) return fail(res, 404, "Account not found", "NOT_FOUND");
    return ok(res, updated);
  } catch (error) {
    if (error instanceof Error && "code" in error && error.code === 11000) {
      return fail(res, 409, "That email, employee ID, or contact number is already in use", "CONFLICT");
    }
    throw error;
  }
});

authRoutes.patch("/password", requireAuth, passwordChangeLimiter, async (req, res) => {
  const parsed = z.object({
    currentPassword: z.string().min(1).max(128),
    newPassword: z.string().min(12).max(128),
    confirmPassword: z.string().min(12).max(128),
  }).strict().refine((value) => value.newPassword === value.confirmPassword, {
    message: "Passwords do not match",
    path: ["confirmPassword"],
  }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, parsed.error.issues[0]?.message || "Password details are invalid", "VALIDATION_ERROR");
  if (parsed.data.currentPassword === parsed.data.newPassword) {
    return fail(res, 400, "Choose a new password that is different from the current password", "VALIDATION_ERROR");
  }

  const deviceId = req.auth!.deviceId;
  if (!deviceId) return fail(res, 403, "Active approved device required", "DEVICE_INACTIVE");

  const user = await User.findById(req.auth!.userId).select("+passwordHash");
  if (!user || !(await verifyPassword(parsed.data.currentPassword, user.passwordHash))) {
    return fail(res, 401, "Current password is incorrect", "INVALID_CREDENTIALS");
  }

  const nextVersion = (user.authVersion ?? 0) + 1;
  user.passwordHash = await hashPassword(parsed.data.newPassword);
  user.authVersion = nextVersion;
  const access = accessToken(req.auth!.userId, user.role, deviceId, nextVersion);
  const refresh = refreshToken(req.auth!.userId, user.role, deviceId, nextVersion);
  await user.save();
  await RegisteredDevice.updateMany(
    { user: user._id, _id: { $ne: deviceId } },
    { $unset: { refreshTokenHash: 1 } },
  );
  await RegisteredDevice.updateOne(
    { _id: deviceId, user: user._id, status: "Active" },
    { $set: { refreshTokenHash: await bcrypt.hash(refresh, 12) } },
  );
  await AuditLog.create({
    user: user._id,
    role: user.role,
    action: "PASSWORD_CHANGED",
    targetRecord: user._id.toString(),
    previousValue: { passwordChanged: false },
    newValue: { passwordChanged: true },
    reason: "Account password changed by the signed-in user",
    device: deviceId,
  });
  return ok(res, { accessToken: access, refreshToken: refresh, passwordChanged: true });
});

authRoutes.get("/approvals/accounts", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "accountApproval"), async (req, res) => {
  const query: Record<string, unknown> = { status: "Pending" };
  const { role } = req.query;
  if (role) query.requestedRole = role;
  const items = await AccountApproval.find(query).populate("user", "fullName email phone cnic role employeeId").sort({ createdAt: -1 }).limit(100);
  return ok(res, items);
});

authRoutes.post("/approvals/accounts/:id", requireAuth, allowRoleOrDuty(["CEO Super Admin"], "accountApproval"), async (req, res) => {
  const parsed = z.object({ decision: z.enum(["Approved", "Rejected"]), reason: z.string().optional() }).safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "Decision or reason is invalid", "VALIDATION_ERROR");
  const approval = await AccountApproval.findOne({ _id: req.params.id, status: "Pending" });
  if (!approval) return fail(res, 409, "Approval has already been finalized", "CONFLICT");
  const user = await User.findById(approval.user);
  if (!user) return fail(res, 404, "User not found", "NOT_FOUND");
  if (user._id.equals(req.auth!.userId)) return fail(res, 403, "You cannot decide your own account request", "FORBIDDEN");
  if (user.role === "GM Admin" && req.auth!.role !== "CEO Super Admin") return fail(res, 403, "Only the Director can approve GM Admin accounts", "FORBIDDEN");
  if (parsed.data.decision === "Approved" && user.role === "CEO Super Admin") return fail(res, 403, "Director account setup is not a public approval process", "FORBIDDEN");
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
