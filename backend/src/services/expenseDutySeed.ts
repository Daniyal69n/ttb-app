import mongoose from "mongoose";
import { User } from "../models/core.js";

const seedSchema = new mongoose.Schema(
  { key: { type: String, required: true, unique: true } },
  { timestamps: true },
);
const AppSeed = mongoose.models.AppSeed || mongoose.model("AppSeed", seedSchema);

export async function grantExpenseControlToExistingGmAdmins() {
  const key = "gm-expense-control-v1";
  const existing = await AppSeed.findOne({ key }).lean();
  if (existing) return 0;
  await AppSeed.create({ key });
  return 0;
}

export async function revokeAutomaticGmExpenseControl() {
  const key = "gm-expense-control-revoked-v2";
  const existing = await AppSeed.findOne({ key }).lean();
  if (existing) return 0;
  const result = await User.updateMany(
    { role: "GM Admin", grantedAuthorities: "expenseControl" },
    { $pull: { grantedAuthorities: "expenseControl" } },
  );
  await AppSeed.create({ key });
  return result.modifiedCount ?? 0;
}
