import { User } from "../models/core.js";

export function formatEmployeeCode(sequence: number) {
  return `TTB-${String(sequence).padStart(3, "0")}`;
}

export async function nextEmployeeCode() {
  const existing = await User.find({ employeeId: /^TTB-\d+$/ }).select("employeeId").lean();
  let highest = 0;
  for (const user of existing) {
    const sequence = Number(String(user.employeeId).slice(4));
    if (Number.isInteger(sequence) && sequence > highest) highest = sequence;
  }
  return formatEmployeeCode(highest + 1);
}

export async function assignMissingEmployeeIds() {
  const assigned = await User.find({ employeeId: /^TTB-\d+$/ }).select("employeeId").lean();
  let highest = 0;
  for (const user of assigned) {
    const sequence = Number(String(user.employeeId).slice(4));
    if (Number.isInteger(sequence) && sequence > highest) highest = sequence;
  }
  const missing = await User.find({
    role: { $ne: "CEO Super Admin" },
    $or: [
      { employeeId: { $exists: false } },
      { employeeId: null },
      { employeeId: "" },
      { employeeId: { $not: /^TTB-\d+$/ } },
    ],
  }).sort({ createdAt: 1 }).select("_id");
  for (const user of missing) {
    highest += 1;
    await User.updateOne({ _id: user._id }, { $set: { employeeId: formatEmployeeCode(highest) } });
  }
  return missing.length;
}
