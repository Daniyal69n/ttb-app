import type { NextFunction, Request, Response } from "express";
import jwt from "jsonwebtoken";
import { env } from "../config/env.js";
import { RegisteredDevice, User } from "../models/core.js";
import { isCurrentAuthVersion } from "../services/authService.js";
import { fail } from "../utils/http.js";

interface AccessPayload {
  sub: string;
  role: string;
  deviceId: string;
  ver?: number;
}

export async function requireAuth(req: Request, res: Response, next: NextFunction) {
  const header = req.headers.authorization;
  if (!header?.startsWith("Bearer ")) return fail(res, 401, "Missing access token", "UNAUTHORIZED");
  try {
    const payload = jwt.verify(header.slice(7), env.accessSecret) as AccessPayload;
    const user = await User.findById(payload.sub).lean();
    if (!user || user.status !== "Approved") return fail(res, 403, "Account is not approved", "ACCOUNT_INACTIVE");
    if (!isCurrentAuthVersion(payload.ver, user.authVersion) || payload.role !== user.role) {
      return fail(res, 401, "Account credentials changed. Sign in again.", "SESSION_REVOKED");
    }
    const device = await RegisteredDevice.findOne({ _id: payload.deviceId, user: payload.sub, status: "Active" }).lean();
    if (!device) return fail(res, 403, "Active approved device required", "DEVICE_INACTIVE");
    req.auth = {
      userId: user._id,
      role: user.role,
      deviceId: device._id,
      authorities: Array.isArray(user.grantedAuthorities) ? user.grantedAuthorities : [],
    };
    next();
  } catch {
    return fail(res, 401, "Invalid or expired access token", "UNAUTHORIZED");
  }
}

export function requireRoles(...roles: string[]) {
  return (req: Request, res: Response, next: NextFunction) => {
    if (!req.auth || !roles.includes(req.auth.role)) return fail(res, 403, "Insufficient permissions", "FORBIDDEN");
    next();
  };
}

export const dutyNames = [
  "store",
  "officeInventory",
  "tentativeSheet",
  "leaveApproval",
  "employeeLeave",
  "staffLeave",
  "hsse",
  "expenseControl",
  "dailyReports",
  "accountApproval",
  "deviceBinding",
  "securityLogs",
  "lateCheckIn",
  "attendanceSheet",
  "downloadRecords",
  "employeeAttendance",
  "staffAttendance",
  "attendanceCalendar",
  "gpsRecords",
  "missingCheckOut",
  "lwpRecords",
  "attendanceReports",
] as const;

export type DutyName = (typeof dutyNames)[number];

export const attendanceDuties = [
  "employeeAttendance",
  "staffAttendance",
  "attendanceCalendar",
  "gpsRecords",
  "missingCheckOut",
  "lwpRecords",
  "attendanceReports",
] as const;

export function hasAnyDuty(req: Request, duties: readonly string[]) {
  return duties.some((duty) => req.auth?.authorities.includes(duty));
}

export function allowRoleOrDuty(roles: string[], duty: DutyName | readonly DutyName[]) {
  const duties = Array.isArray(duty) ? duty : [duty];
  return (req: Request, res: Response, next: NextFunction) => {
    if (!req.auth) return fail(res, 403, "Insufficient permissions", "FORBIDDEN");
    if (roles.includes(req.auth.role) || hasAnyDuty(req, duties)) return next();
    return fail(res, 403, "Insufficient permissions", "FORBIDDEN");
  };
}
