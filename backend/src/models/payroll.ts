import mongoose, { Schema } from "mongoose";

const ref = (model: string) => ({
  type: Schema.Types.ObjectId,
  ref: model,
  required: true,
});

const salaryRecordSchema = new Schema({
  employee: ref("User"),
  monthlySalary: { type: Number, required: true, min: 0.01 },
  effectiveDate: {
    type: String,
    required: true,
    match: /^\d{4}-\d{2}-\d{2}$/,
  },
  reason: { type: String, required: true, trim: true, maxlength: 500 },
  changedBy: ref("User"),
}, { timestamps: true });
salaryRecordSchema.index({ employee: 1, effectiveDate: -1 });
salaryRecordSchema.index({ employee: 1, effectiveDate: 1 }, { unique: true });
export const SalaryRecord =
  mongoose.models.SalaryRecord ||
  mongoose.model("SalaryRecord", salaryRecordSchema);

const payrollSchema = new Schema({
  employee: ref("User"),
  period: {
    type: String,
    required: true,
    match: /^\d{4}-(0[1-9]|1[0-2])$/,
  },
  salaryRecord: ref("SalaryRecord"),
  monthlySalary: { type: Number, required: true, min: 0.01 },
  perDaySalary: { type: Number, required: true, min: 0 },
  lwpDays: { type: Number, required: true, min: 0 },
  halfDays: { type: Number, required: true, min: 0 },
  lwpEquivalentDays: { type: Number, required: true, min: 0 },
  deduction: { type: Number, required: true, min: 0 },
  salaryAdvanceRecovery: { type: Number, default: 0, min: 0 },
  netPayable: { type: Number, required: true },
  adjustmentTotal: { type: Number, default: 0 },
  lwpDates: { type: [String], default: [] },
  halfDayDates: { type: [String], default: [] },
  status: {
    type: String,
    enum: ["Pending", "Approved"],
    default: "Pending",
    index: true,
  },
  createdBy: ref("User"),
  approvedBy: { type: Schema.Types.ObjectId, ref: "User" },
  approvedAt: Date,
  adjustments: [{
    amount: { type: Number, required: true },
    reason: { type: String, required: true, trim: true, maxlength: 500 },
    by: ref("User"),
    at: { type: Date, required: true },
  }],
  salarySlip: {
    publicId: String,
    secureUrl: String,
    resourceType: String,
    format: String,
    bytes: Number,
    uploadedAt: Date,
    uploadedBy: { type: Schema.Types.ObjectId, ref: "User" },
  },
}, { timestamps: true });
payrollSchema.index({ employee: 1, period: 1 }, { unique: true });
payrollSchema.index({ period: 1, status: 1 });
export const Payroll =
  mongoose.models.Payroll || mongoose.model("Payroll", payrollSchema);

const salaryAdvanceSchema = new Schema({
  employee: ref("User"),
  employeeCode: { type: String, default: "" },
  employeeName: { type: String, required: true },
  monthlySalary: { type: Number, required: true, min: 0.01 },
  totalAmount: { type: Number, required: true, min: 0.01 },
  monthlyDeduction: { type: Number, required: true, min: 0.01 },
  remainingBalance: { type: Number, required: true, min: 0 },
  recoveredAmount: { type: Number, required: true, min: 0, default: 0 },
  advanceDate: { type: String, required: true, match: /^\d{4}-\d{2}-\d{2}$/ },
  firstDeductionMonth: { type: String, required: true, match: /^\d{4}-(0[1-9]|1[0-2])$/ },
  reason: { type: String, required: true, trim: true, maxlength: 500 },
  status: {
    type: String,
    enum: ["Active", "Completed", "Cancelled"],
    default: "Active",
    index: true,
  },
  createdBy: ref("User"),
  cancelledAt: Date,
  cancelReason: String,
  completedAt: Date,
  auditHistory: [{
    action: { type: String, required: true },
    reason: { type: String, required: true, trim: true, maxlength: 500 },
    by: ref("User"),
    at: { type: Date, required: true },
    previousValue: Schema.Types.Mixed,
    newValue: Schema.Types.Mixed,
  }],
}, { timestamps: true });
salaryAdvanceSchema.index({ employee: 1, status: 1 });
salaryAdvanceSchema.index({ status: 1, firstDeductionMonth: 1 });
export const SalaryAdvance =
  mongoose.models.SalaryAdvance || mongoose.model("SalaryAdvance", salaryAdvanceSchema);

const salaryAdvanceRepaymentSchema = new Schema({
  employee: ref("User"),
  employeeCode: { type: String, default: "" },
  advance: ref("SalaryAdvance"),
  payroll: { type: Schema.Types.ObjectId, ref: "Payroll" },
  payrollMonth: { type: String, required: true, match: /^\d{4}-(0[1-9]|1[0-2])$/ },
  deductedAmount: { type: Number, required: true, min: 0.01 },
  previousBalance: { type: Number, required: true, min: 0 },
  remainingBalance: { type: Number, required: true, min: 0 },
  payrollReference: { type: String, required: true },
  kind: { type: String, enum: ["Payroll", "EarlyRepayment"], default: "Payroll" },
  reason: { type: String, trim: true, maxlength: 500 },
  transactionDate: { type: Date, required: true, default: Date.now },
  createdBy: ref("User"),
}, { timestamps: true });
salaryAdvanceRepaymentSchema.index({ employee: 1, payrollMonth: 1 });
salaryAdvanceRepaymentSchema.index({ advance: 1, transactionDate: -1 });
salaryAdvanceRepaymentSchema.index(
  { advance: 1, payrollMonth: 1 },
  { unique: true, partialFilterExpression: { kind: "Payroll" } },
);
export const SalaryAdvanceRepayment =
  mongoose.models.SalaryAdvanceRepayment ||
  mongoose.model("SalaryAdvanceRepayment", salaryAdvanceRepaymentSchema);
