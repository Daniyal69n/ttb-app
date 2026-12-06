import bcrypt from "bcryptjs";
import jwt from "jsonwebtoken";
import { Types } from "mongoose";
import { env } from "../config/env.js";
import { User } from "../models/core.js";

export function isCurrentAuthVersion(tokenVersion: number | undefined, userVersion: number | undefined) {
  return (tokenVersion ?? 0) === (userVersion ?? 0);
}

export function accessToken(userId: Types.ObjectId, role: string, deviceId: Types.ObjectId, authVersion: number) {
  return jwt.sign({ sub: userId.toString(), role, deviceId: deviceId.toString(), ver: authVersion }, env.accessSecret, { expiresIn: "15m" });
}

export function refreshToken(userId: Types.ObjectId, role: string, deviceId: Types.ObjectId, authVersion: number) {
  return jwt.sign({ sub: userId.toString(), role, deviceId: deviceId.toString(), ver: authVersion }, env.refreshSecret, { expiresIn: "30d" });
}

export async function hashPassword(password: string) {
  return bcrypt.hash(password, 12);
}

export async function verifyPassword(password: string, hash: string) {
  return bcrypt.compare(password, hash);
}
