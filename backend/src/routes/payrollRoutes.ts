import { Router } from "express";
import mongoose from "mongoose";
import multer from "multer";
import { v2 as cloudinary } from "cloudinary";
import { z } from "zod";
import { cloudinarySdkConfig, env } from "../config/env.js";
import { requireAuth, requireRoles } from "../middleware/auth.js";
import {
  AttendanceDay,
  AttendanceSession,
  AuditLog,
  LeaveApplication,
  LeavePolicy,
  User,
} from "../models/core.js";
import { Payroll, SalaryAdvance, SalaryAdvanceRepayment, SalaryRecord } from "../models/payroll.js";
import {
  calculatePayrollAmounts,
  collectPayrollAbsences,
  eligiblePayrollLeaveApplications,
  payrollCalendarSummary,
  roundCurrency,
  type PayrollAttendanceDay,
  type PayrollLeaveApplication,
  type PayrollLeaveDay,
} from "../services/payrollCalculations.js";
import { payrollNetPayable } from "../services/salaryAdvanceCalculations.js";
import { applySalaryAdvanceRecoveries } from "../services/salaryAdvancePayroll.js";
import { fail, ok } from "../utils/http.js";

export const payrollRoutes = Router();
payrollRoutes.use(requireAuth, requireRoles("CEO Super Admin"));
cloudinary.config(cloudinarySdkConfig);

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 8 * 1024 * 1024 },
});
const employeeFilter = { status: "Approved", role: { $ne: "CEO Super Admin" } };
const dateKeyPattern = /^\d{4}-\d{2}-\d{2}$/;

function isValidDateKey(value: string) {
  if (!dateKeyPattern.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

function stringArray(value: unknown) {
  return Array.isArray(value)
    ? value.filter((item): item is string => typeof item === "string")
    : [];
}

function periodFor(year: number, month: number) {
  return `${year}-${String(month).padStart(2, "0")}`;
}

function periodRange(period: string) {
  const [year, month] = period.split("-").map(Number);
  const start = `${period}-01`;
  const end = new Date(Date.UTC(year, month, 0)).toISOString().slice(0, 10);
  return { start, end };
}

function datesInRange(from: string, to: string, start: string, end: string) {
  const first = from > start ? from : start;
  const last = to < end ? to : end;
  if (first > last) return [];
  const result: string[] = [];
  const cursor = new Date(`${first}T00:00:00Z`);
  const finalDate = new Date(`${last}T00:00:00Z`);
  while (cursor <= finalDate) {
    result.push(cursor.toISOString().slice(0, 10));
    cursor.setUTCDate(cursor.getUTCDate() + 1);
  }
  return result;
}

function expandLeaveDays(
  application: {
    category: "CL" | "SL" | "EOL";
    fromDate: string;
    toDate?: string;
    dayBreakdown?: { date: string; part: string | null }[];
  },
  start: string,
  end: string,
): PayrollLeaveDay[] {
  const breakdown = application.dayBreakdown ?? [];
  if (breakdown.length > 0) {
    return breakdown
      .filter((day) => day.date >= start && day.date <= end)
      .map((day) => ({
        date: day.date,
        category: application.category,
        part:
          day.part === "firstHalf" || day.part === "secondHalf"
            ? day.part
            : "fullDay",
      }));
  }
  return datesInRange(
    application.fromDate,
    application.toDate ?? application.fromDate,
    start,
    end,
  ).map((date) => ({ date, category: application.category, part: "fullDay" }));
}

function payrollDto(record: Record<string, any>) {
  const employee = record.employee;
  return {
    id: record._id.toString(),
    userId:
      employee?._id?.toString() ??
      (typeof record.employee === "string" ? record.employee : record.employee?.toString()),
    employeeId:
      employee?.employeeId ??
      employee?._id?.toString() ??
      record.employee?.toString(),
    employeeName: employee?.fullName ?? "Unknown employee",
    department: employee?.profile?.department || "",
    jobTitle: employee?.profile?.jobTitle || "",
    monthlySalary: record.monthlySalary,
    perDaySalary: record.perDaySalary,
    lwpDays: record.lwpDays,
    halfDays: record.halfDays,
    lwpEquivalentDays: record.lwpEquivalentDays,
    deduction: record.deduction,
    adjustmentTotal: record.adjustmentTotal ?? 0,
    salaryAdvanceRecovery: record.salaryAdvanceRecovery ?? 0,
    netPayable: record.netPayable,
    status: record.status,
    approvedAt: record.approvedAt?.toISOString?.() ?? null,
    salarySlipUrl: record.salarySlip?.secureUrl ?? null,
  };
}

function salaryDto(record: Record<string, any>) {
  return {
    id: record._id.toString(),
    monthlySalary: record.monthlySalary,
    effectiveDate: record.effectiveDate,
    reason: record.reason,
    changedBy: record.changedBy?.fullName ?? null,
    createdAt: record.createdAt?.toISOString?.() ?? null,
  };
}

async function monthlySummary(period: string) {
  const { start } = periodRange(period);
  const employees = await User.find(employeeFilter).select("_id").lean();
  const employeeIds = employees.map((employee) => employee._id);
  const [records, salaryRecords] = await Promise.all([
    Payroll.find({ period })
      .populate("employee", "fullName employeeId profile.department profile.jobTitle")
      .sort({ createdAt: 1 })
      .lean(),
    SalaryRecord.find({
      employee: { $in: employeeIds },
      effectiveDate: { $lte: start },
    }).select("employee monthlySalary effectiveDate")
      .sort({ employee: 1, effectiveDate: -1 })
      .lean(),
  ]);
  const activeSalaries = new Map<string, number>();
  for (const record of salaryRecords) {
    const employeeId = record.employee.toString();
    if (!activeSalaries.has(employeeId)) {
      activeSalaries.set(employeeId, record.monthlySalary);
    }
  }
  return {
    totalEmployees: employees.length,
    employeesWithSalary: activeSalaries.size,
    monthlySalary: roundCurrency(
      [...activeSalaries.values()].reduce((sum, salary) => sum + salary, 0),
    ),
    lwpDays: records.reduce((sum, item) => sum + item.lwpDays, 0),
    halfDays: records.reduce((sum, item) => sum + item.halfDays, 0),
    lwpDeduction: roundCurrency(records.reduce((sum, item) => sum + item.deduction, 0)),
    salaryAdvanceRecovery: roundCurrency(
      records.reduce((sum, item) => sum + (item.salaryAdvanceRecovery ?? 0), 0),
    ),
    totalPayable: roundCurrency(records.reduce((sum, item) => sum + item.netPayable, 0)),
    pendingApprovals: records.filter((item) => item.status === "Pending").length,
    items: records.map((record) => payrollDto(record as Record<string, any>)),
  };
}

async function calculateEmployeePayroll(
  employee: { _id: mongoose.Types.ObjectId },
  period: string,
  createdBy: mongoose.Types.ObjectId,
) {
  const { start, end } = periodRange(period);
  const salaryRecord = await SalaryRecord.findOne({
    employee: employee._id,
    effectiveDate: { $lte: start },
  }).sort({ effectiveDate: -1 }).lean();
  if (!salaryRecord) return;

  const [leaveApplications, attendanceDays] = await Promise.all([
    LeaveApplication.find({
      user: employee._id,
      status: "Approved",
      category: { $in: ["CL", "SL", "EOL"] },
      fromDate: { $lte: end },
      $or: [{ toDate: { $gte: start } }, { toDate: { $exists: false } }],
    }).select("category fromDate toDate dayBreakdown").lean(),
    AttendanceDay.find({
      user: employee._id,
      date: { $gte: start, $lte: end },
      $or: [
        { status: "LWP" },
        { status: "H", halfDayAuthorizedAt: { $exists: true } },
      ],
    }).select("date status halfDayAuthorizedAt").lean(),
  ]);
  const eligibleLeaves = eligiblePayrollLeaveApplications(
    leaveApplications as PayrollLeaveApplication[],
  );
  const leaveDays = eligibleLeaves.flatMap((application) =>
    expandLeaveDays(application, start, end),
  );
  const attendancePayrollDays = attendanceDays.map((day) => ({
    date: day.date,
    status: day.status,
    halfDayAuthorizedAt: day.halfDayAuthorizedAt,
  })) as PayrollAttendanceDay[];
  const absences = collectPayrollAbsences(leaveDays, attendancePayrollDays);
  const monthlySalary = Math.round(salaryRecord.monthlySalary * 100) / 100;
  const amounts = calculatePayrollAmounts(
    monthlySalary,
    absences.lwpDays,
    absences.halfDays,
  );
  const existing = await Payroll.findOne({ employee: employee._id, period });
  if (existing?.status === "Approved") return;
  const employeeCode =
    (await User.findById(employee._id).select("employeeId").lean())?.employeeId || "";
  if (existing) {
    const adjustmentTotal = existing.adjustmentTotal ?? 0;
    const salaryAdvanceRecovery = await applySalaryAdvanceRecoveries({
      employeeId: employee._id,
      employeeCode,
      period,
      payrollId: existing._id,
      actorId: createdBy,
    });
    const netPayable = payrollNetPayable(
      monthlySalary,
      amounts.deduction,
      adjustmentTotal,
      salaryAdvanceRecovery,
    );
    existing.set({
      salaryRecord: salaryRecord._id,
      monthlySalary,
      ...amounts,
      salaryAdvanceRecovery,
      netPayable,
      lwpDays: absences.lwpDays,
      halfDays: absences.halfDays,
      lwpDates: absences.lwpDates,
      halfDayDates: absences.halfDayDates,
    });
    await existing.save();
    await AuditLog.create({
      user: createdBy,
      role: "CEO Super Admin",
      action: "PAYROLL_RECALCULATED",
      targetRecord: existing._id.toString(),
      newValue: {
        employee: employee._id.toString(),
        period,
        monthlySalary,
        lwpDays: absences.lwpDays,
        halfDays: absences.halfDays,
        deduction: amounts.deduction,
        salaryAdvanceRecovery,
        netPayable,
      },
    });
    return;
  }
  let payroll;
  try {
    payroll = await Payroll.create({
      employee: employee._id,
      period,
      salaryRecord: salaryRecord._id,
      monthlySalary,
      ...amounts,
      salaryAdvanceRecovery: 0,
      netPayable: amounts.netPayable,
      lwpDays: absences.lwpDays,
      halfDays: absences.halfDays,
      lwpDates: absences.lwpDates,
      halfDayDates: absences.halfDayDates,
      status: "Pending",
      createdBy,
    });
    const salaryAdvanceRecovery = await applySalaryAdvanceRecoveries({
      employeeId: employee._id,
      employeeCode,
      period,
      payrollId: payroll._id,
      actorId: createdBy,
    });
    payroll.salaryAdvanceRecovery = salaryAdvanceRecovery;
    payroll.netPayable = payrollNetPayable(
      monthlySalary,
      amounts.deduction,
      0,
      salaryAdvanceRecovery,
    );
    await payroll.save();
  } catch (error) {
    if (
      typeof error !== "object" ||
      error === null ||
      !("code" in error) ||
      error.code !== 11000
    ) {
      throw error;
    }
    return;
  }

  await AuditLog.create({
    user: createdBy,
    role: "CEO Super Admin",
    action: "PAYROLL_CALCULATED",
    targetRecord: payroll._id.toString(),
    newValue: {
      employee: employee._id.toString(),
      period,
      monthlySalary,
      lwpDays: absences.lwpDays,
      halfDays: absences.halfDays,
      deduction: amounts.deduction,
      salaryAdvanceRecovery: payroll.salaryAdvanceRecovery ?? 0,
      netPayable: payroll.netPayable,
    },
  });
}

payrollRoutes.get("/employees", async (_req, res) => {
  const employees = await User.find(employeeFilter)
    .select("employeeId fullName role")
    .sort({ fullName: 1 })
    .lean();
  const ids = employees.map((employee) => employee._id);
  const records = await SalaryRecord.find({
    employee: { $in: ids },
    effectiveDate: { $lte: new Date().toISOString().slice(0, 10) },
  }).sort({ effectiveDate: -1 }).lean();
  const latest = new Map<string, typeof records[number]>();
  for (const record of records) {
    const employeeId = record.employee.toString();
    if (!latest.has(employeeId)) latest.set(employeeId, record);
  }
  return ok(res, {
    items: employees.map((employee) => {
      const salary = latest.get(employee._id.toString());
      return {
        id: employee._id.toString(),
        employeeId: employee.employeeId,
        name: employee.fullName,
        role: employee.role,
        monthlySalary: salary?.monthlySalary ?? null,
        salaryEffectiveDate: salary?.effectiveDate ?? null,
      };
    }),
  });
});

payrollRoutes.get("/employees/:employeeId/salary-history", async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.employeeId)) {
    return fail(res, 400, "Invalid employee ID", "VALIDATION_ERROR");
  }
  const employee = await User.findOne({
    _id: req.params.employeeId,
    ...employeeFilter,
  }).select("_id");
  if (!employee) return fail(res, 404, "Employee not found", "NOT_FOUND");
  const records = await SalaryRecord.find({ employee: employee._id })
    .populate("changedBy", "fullName")
    .sort({ effectiveDate: -1 })
    .lean();
  return ok(res, { items: records.map((record) => salaryDto(record as Record<string, any>)) });
});

payrollRoutes.post("/salaries", async (req, res) => {
  const parsed = z.object({
    employeeId: z.string().regex(/^[a-f\d]{24}$/i),
    monthlySalary: z.number().finite().positive().max(1_000_000_000),
    effectiveDate: z.string().regex(dateKeyPattern),
    reason: z.string().trim().min(1).max(500),
  }).strict().safeParse(req.body);
  if (!parsed.success || !isValidDateKey(parsed.data.effectiveDate)) {
    return fail(res, 400, "Valid employee, salary, effective date, and reason are required", "VALIDATION_ERROR");
  }
  const employee = await User.findOne({
    _id: parsed.data.employeeId,
    ...employeeFilter,
  }).select("_id");
  if (!employee) return fail(res, 404, "Employee not found", "NOT_FOUND");
  const record = await SalaryRecord.create({
    employee: employee._id,
    monthlySalary: Math.round(parsed.data.monthlySalary * 100) / 100,
    effectiveDate: parsed.data.effectiveDate,
    reason: parsed.data.reason,
    changedBy: req.auth!.userId,
  });
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "EMPLOYEE_SALARY_UPDATED",
    targetRecord: employee._id.toString(),
    newValue: {
      salaryRecordId: record._id.toString(),
      monthlySalary: record.monthlySalary,
      effectiveDate: record.effectiveDate,
      reason: record.reason,
    },
    reason: record.reason,
    device: req.auth!.deviceId,
  });
  return ok(res, salaryDto(record as unknown as Record<string, any>), 201);
});

payrollRoutes.get("/", async (req, res) => {
  const parsed = z.object({
    month: z.coerce.number().int().min(1).max(12),
    year: z.coerce.number().int().min(2000).max(2100),
  }).safeParse(req.query);
  if (!parsed.success) return fail(res, 400, "A valid payroll month and year are required", "VALIDATION_ERROR");
  return ok(res, await monthlySummary(periodFor(parsed.data.year, parsed.data.month)));
});

payrollRoutes.post("/calculate", async (req, res) => {
  const parsed = z.object({
    month: z.number().int().min(1).max(12),
    year: z.number().int().min(2000).max(2100),
    employeeId: z.string().regex(/^[a-f\d]{24}$/i).optional(),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "A valid payroll month and year are required", "VALIDATION_ERROR");
  const employees = await User.find({
    ...employeeFilter,
    ...(parsed.data.employeeId ? { _id: parsed.data.employeeId } : {}),
  }).select("_id").lean();
  if (parsed.data.employeeId && employees.length === 0) {
    return fail(res, 404, "Employee not found", "NOT_FOUND");
  }
  const period = periodFor(parsed.data.year, parsed.data.month);
  for (const employee of employees) {
    await calculateEmployeePayroll(employee, period, req.auth!.userId);
  }
  return ok(res, await monthlySummary(period), 201);
});

payrollRoutes.post("/attendance/half-day", async (req, res) => {
  const parsed = z.object({
    employeeId: z.string().regex(/^[a-f\d]{24}$/i),
    date: z.string().regex(dateKeyPattern),
    reason: z.string().trim().min(1).max(500),
  }).strict().safeParse(req.body);
  if (!parsed.success || !isValidDateKey(parsed.data.date)) {
    return fail(res, 400, "A valid employee, date, and authorization reason are required", "VALIDATION_ERROR");
  }
  const employee = await User.findOne({
    _id: parsed.data.employeeId,
    ...employeeFilter,
  }).select("_id");
  if (!employee) return fail(res, 404, "Employee not found", "NOT_FOUND");
  const day = await AttendanceDay.findOne({
    user: employee._id,
    date: parsed.data.date,
  });
  if (!day) return fail(res, 404, "Attendance record not found", "NOT_FOUND");
  if (day.halfDayAuthorizedAt) {
    return fail(res, 409, "This half-day has already been authorized", "CONFLICT");
  }
  if (day.status === "LWP" || day.status === "Missing Check-out") {
    return fail(res, 409, "Resolve the attendance record before authorizing a half-day", "CONFLICT");
  }
  if (day.sessions.length === 0) {
    return fail(res, 409, "A verified attendance session is required", "CONFLICT");
  }
  const sessions = await AttendanceSession.find({
    _id: { $in: day.sessions },
  }).select("_id checkOutAt").lean();
  if (
    sessions.length !== day.sessions.length ||
    sessions.some((session) => !session.checkOutAt)
  ) {
    return fail(res, 409, "All attendance sessions must be checked out first", "CONFLICT");
  }
  const previous = { status: day.status };
  day.status = "H";
  day.halfDayAuthorizedBy = req.auth!.userId;
  day.halfDayAuthorizedAt = new Date();
  day.halfDayAuthorizationReason = parsed.data.reason;
  await day.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "ATTENDANCE_HALF_DAY_AUTHORIZED",
    targetRecord: day._id.toString(),
    previousValue: previous,
    newValue: {
      status: day.status,
      employee: employee._id.toString(),
      date: day.date,
    },
    reason: parsed.data.reason,
    device: req.auth!.deviceId,
  });
  return ok(res, {
    employeeId: employee._id.toString(),
    date: day.date,
    status: day.status,
    halfDayAuthorizedAt: day.halfDayAuthorizedAt,
  });
});

function advanceDto(record: Record<string, any>) {
  const employee = record.employee && typeof record.employee === "object" ? record.employee : null;
  return {
    id: record._id.toString(),
    employeeId: employee?._id?.toString?.() || record.employee?.toString?.() || "",
    employeeCode: record.employeeCode || employee?.employeeId || "",
    employeeName: record.employeeName || employee?.fullName || "Unknown employee",
    monthlySalary: record.monthlySalary,
    totalAmount: record.totalAmount,
    monthlyDeduction: record.monthlyDeduction,
    remainingBalance: record.remainingBalance,
    recoveredAmount: record.recoveredAmount ?? 0,
    advanceDate: record.advanceDate,
    firstDeductionMonth: record.firstDeductionMonth,
    reason: record.reason,
    status: record.status,
    cancelledAt: record.cancelledAt?.toISOString?.() ?? null,
    cancelReason: record.cancelReason ?? null,
    completedAt: record.completedAt?.toISOString?.() ?? null,
    createdAt: record.createdAt?.toISOString?.() ?? null,
    auditHistory: (record.auditHistory || []).map((entry: Record<string, any>) => ({
      action: entry.action,
      reason: entry.reason,
      at: entry.at?.toISOString?.() ?? null,
      previousValue: entry.previousValue ?? null,
      newValue: entry.newValue ?? null,
    })),
  };
}

function repaymentDto(record: Record<string, any>) {
  return {
    id: record._id.toString(),
    employeeId: record.employee?.toString?.() || "",
    employeeCode: record.employeeCode || "",
    advanceId: record.advance?.toString?.() || "",
    payrollMonth: record.payrollMonth,
    deductedAmount: record.deductedAmount,
    previousBalance: record.previousBalance,
    remainingBalance: record.remainingBalance,
    payrollReference: record.payrollReference,
    kind: record.kind,
    reason: record.reason || "",
    transactionDate: record.transactionDate?.toISOString?.() ?? record.createdAt?.toISOString?.() ?? null,
  };
}

async function currentMonthlySalary(employeeId: mongoose.Types.ObjectId) {
  const salary = await SalaryRecord.findOne({
    employee: employeeId,
    effectiveDate: { $lte: new Date().toISOString().slice(0, 10) },
  }).sort({ effectiveDate: -1 }).lean();
  return salary?.monthlySalary ?? null;
}

payrollRoutes.get("/advances", async (_req, res) => {
  const advances = await SalaryAdvance.find()
    .populate("employee", "fullName employeeId")
    .sort({ createdAt: -1 })
    .lean();
  const repayments = await SalaryAdvanceRepayment.find()
    .sort({ transactionDate: -1 })
    .limit(200)
    .lean();
  const totalAdvanceGiven = roundCurrency(advances.reduce((sum, item) => sum + item.totalAmount, 0));
  const totalAdvanceRecovered = roundCurrency(advances.reduce((sum, item) => sum + (item.recoveredAmount || 0), 0));
  const totalOutstanding = roundCurrency(
    advances
      .filter((item) => item.status === "Active")
      .reduce((sum, item) => sum + item.remainingBalance, 0),
  );
  return ok(res, {
    totalAdvanceGiven,
    totalAdvanceRecovered,
    totalOutstanding,
    activeAdvances: advances.filter((item) => item.status === "Active").length,
    completedAdvances: advances.filter((item) => item.status === "Completed").length,
    cancelledAdvances: advances.filter((item) => item.status === "Cancelled").length,
    items: advances.map((item) => advanceDto(item as Record<string, any>)),
    repayments: repayments.map((item) => repaymentDto(item as Record<string, any>)),
  });
});

payrollRoutes.get("/advances/:advanceId", async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.advanceId)) {
    return fail(res, 400, "Invalid advance ID", "VALIDATION_ERROR");
  }
  const advance = await SalaryAdvance.findById(req.params.advanceId)
    .populate("employee", "fullName employeeId")
    .lean();
  if (!advance) return fail(res, 404, "Salary advance not found", "NOT_FOUND");
  const repayments = await SalaryAdvanceRepayment.find({ advance: advance._id })
    .sort({ transactionDate: -1 })
    .lean();
  return ok(res, {
    advance: advanceDto(advance as Record<string, any>),
    repayments: repayments.map((item) => repaymentDto(item as Record<string, any>)),
  });
});

payrollRoutes.post("/advances", async (req, res) => {
  const parsed = z.object({
    employeeId: z.string().regex(/^[a-f\d]{24}$/i),
    totalAmount: z.number().finite().positive().max(1_000_000_000),
    monthlyDeduction: z.number().finite().positive().max(1_000_000_000),
    advanceDate: z.string().regex(dateKeyPattern),
    firstDeductionMonth: z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/),
    reason: z.string().trim().min(1).max(500),
  }).strict().safeParse(req.body);
  if (!parsed.success || !isValidDateKey(parsed.data.advanceDate)) {
    return fail(res, 400, "Employee, advance amount, monthly deduction, dates, and reason are required", "VALIDATION_ERROR");
  }
  if (parsed.data.monthlyDeduction > parsed.data.totalAmount) {
    return fail(res, 400, "Monthly deduction cannot exceed the total advance amount", "VALIDATION_ERROR");
  }
  const employee = await User.findOne({ _id: parsed.data.employeeId, ...employeeFilter })
    .select("fullName employeeId");
  if (!employee) return fail(res, 404, "Employee not found", "NOT_FOUND");
  const monthlySalary = await currentMonthlySalary(employee._id);
  if (monthlySalary == null) {
    return fail(res, 409, "Set the employee monthly salary before creating a salary advance", "SALARY_NOT_CONFIGURED");
  }
  const totalAmount = roundCurrency(parsed.data.totalAmount);
  const monthlyDeduction = roundCurrency(parsed.data.monthlyDeduction);
  const advance = await SalaryAdvance.create({
    employee: employee._id,
    employeeCode: employee.employeeId || "",
    employeeName: employee.fullName,
    monthlySalary,
    totalAmount,
    monthlyDeduction,
    remainingBalance: totalAmount,
    recoveredAmount: 0,
    advanceDate: parsed.data.advanceDate,
    firstDeductionMonth: parsed.data.firstDeductionMonth,
    reason: parsed.data.reason,
    status: "Active",
    createdBy: req.auth!.userId,
    auditHistory: [{
      action: "CREATED",
      reason: parsed.data.reason,
      by: req.auth!.userId,
      at: new Date(),
      newValue: { totalAmount, monthlyDeduction, remainingBalance: totalAmount, status: "Active" },
    }],
  });
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "SALARY_ADVANCE_CREATED",
    targetRecord: advance._id.toString(),
    newValue: {
      employee: employee._id.toString(),
      totalAmount,
      monthlyDeduction,
      firstDeductionMonth: advance.firstDeductionMonth,
    },
    reason: parsed.data.reason,
    device: req.auth!.deviceId,
  });
  return ok(res, advanceDto(advance.toObject() as Record<string, any>), 201);
});

payrollRoutes.patch("/advances/:advanceId", async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.advanceId)) {
    return fail(res, 400, "Invalid advance ID", "VALIDATION_ERROR");
  }
  const parsed = z.object({
    monthlyDeduction: z.number().finite().positive().max(1_000_000_000).optional(),
    remainingBalance: z.number().finite().min(0).max(1_000_000_000).optional(),
    reason: z.string().trim().min(1).max(500),
  }).strict().safeParse(req.body);
  if (!parsed.success || (parsed.data.monthlyDeduction == null && parsed.data.remainingBalance == null)) {
    return fail(res, 400, "A reason and at least one advance change are required", "VALIDATION_ERROR");
  }
  const advance = await SalaryAdvance.findById(req.params.advanceId);
  if (!advance) return fail(res, 404, "Salary advance not found", "NOT_FOUND");
  if (advance.status !== "Active") {
    return fail(res, 409, "Only an active salary advance can be adjusted", "CONFLICT");
  }
  const previous = {
    monthlyDeduction: advance.monthlyDeduction,
    remainingBalance: advance.remainingBalance,
    recoveredAmount: advance.recoveredAmount,
    status: advance.status,
  };
  if (parsed.data.monthlyDeduction != null) {
    advance.monthlyDeduction = roundCurrency(parsed.data.monthlyDeduction);
  }
  if (parsed.data.remainingBalance != null) {
    const remainingBalance = roundCurrency(parsed.data.remainingBalance);
    if (remainingBalance > advance.totalAmount) {
      return fail(res, 400, "Remaining balance cannot exceed the original advance amount", "VALIDATION_ERROR");
    }
    advance.remainingBalance = remainingBalance;
    advance.recoveredAmount = roundCurrency(advance.totalAmount - remainingBalance);
  }
  if (advance.monthlyDeduction > advance.totalAmount) {
    return fail(res, 400, "Monthly deduction cannot exceed the total advance amount", "VALIDATION_ERROR");
  }
  if (advance.remainingBalance <= 0) {
    advance.remainingBalance = 0;
    advance.status = "Completed";
    advance.completedAt = new Date();
  }
  advance.auditHistory.push({
    action: "ADJUSTED",
    reason: parsed.data.reason,
    by: req.auth!.userId,
    at: new Date(),
    previousValue: previous,
    newValue: {
      monthlyDeduction: advance.monthlyDeduction,
      remainingBalance: advance.remainingBalance,
      recoveredAmount: advance.recoveredAmount,
      status: advance.status,
    },
  });
  await advance.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "SALARY_ADVANCE_ADJUSTED",
    targetRecord: advance._id.toString(),
    previousValue: previous,
    newValue: {
      monthlyDeduction: advance.monthlyDeduction,
      remainingBalance: advance.remainingBalance,
      status: advance.status,
    },
    reason: parsed.data.reason,
    device: req.auth!.deviceId,
  });
  return ok(res, advanceDto(advance.toObject() as Record<string, any>));
});

payrollRoutes.post("/advances/:advanceId/cancel", async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.advanceId)) {
    return fail(res, 400, "Invalid advance ID", "VALIDATION_ERROR");
  }
  const parsed = z.object({ reason: z.string().trim().min(1).max(500) }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "A cancellation reason is required", "VALIDATION_ERROR");
  const advance = await SalaryAdvance.findById(req.params.advanceId);
  if (!advance) return fail(res, 404, "Salary advance not found", "NOT_FOUND");
  if (advance.status !== "Active") {
    return fail(res, 409, "Only an active salary advance can be cancelled", "CONFLICT");
  }
  const previous = { status: advance.status, remainingBalance: advance.remainingBalance };
  advance.status = "Cancelled";
  advance.cancelledAt = new Date();
  advance.cancelReason = parsed.data.reason;
  advance.auditHistory.push({
    action: "CANCELLED",
    reason: parsed.data.reason,
    by: req.auth!.userId,
    at: new Date(),
    previousValue: previous,
    newValue: { status: "Cancelled", remainingBalance: advance.remainingBalance },
  });
  await advance.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "SALARY_ADVANCE_CANCELLED",
    targetRecord: advance._id.toString(),
    previousValue: previous,
    newValue: { status: "Cancelled" },
    reason: parsed.data.reason,
    device: req.auth!.deviceId,
  });
  return ok(res, advanceDto(advance.toObject() as Record<string, any>));
});

payrollRoutes.post("/advances/:advanceId/repay", async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.advanceId)) {
    return fail(res, 400, "Invalid advance ID", "VALIDATION_ERROR");
  }
  const parsed = z.object({
    amount: z.number().finite().positive().max(1_000_000_000),
    reason: z.string().trim().min(1).max(500),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "A repayment amount and reason are required", "VALIDATION_ERROR");
  const advance = await SalaryAdvance.findById(req.params.advanceId);
  if (!advance) return fail(res, 404, "Salary advance not found", "NOT_FOUND");
  if (advance.status !== "Active") {
    return fail(res, 409, "Only an active salary advance can receive an early repayment", "CONFLICT");
  }
  const amount = roundCurrency(parsed.data.amount);
  if (amount > advance.remainingBalance) {
    return fail(res, 400, "Early repayment cannot exceed the outstanding advance balance", "VALIDATION_ERROR");
  }
  const previousBalance = advance.remainingBalance;
  const remainingBalance = roundCurrency(previousBalance - amount);
  const payrollMonth = new Date().toISOString().slice(0, 7);
  await SalaryAdvanceRepayment.create({
    employee: advance.employee,
    employeeCode: advance.employeeCode,
    advance: advance._id,
    payrollMonth,
    deductedAmount: amount,
    previousBalance,
    remainingBalance,
    payrollReference: `EARLY-${advance._id.toString()}`,
    kind: "EarlyRepayment",
    reason: parsed.data.reason,
    transactionDate: new Date(),
    createdBy: req.auth!.userId,
  });
  const previous = {
    remainingBalance: advance.remainingBalance,
    recoveredAmount: advance.recoveredAmount,
    status: advance.status,
  };
  advance.remainingBalance = remainingBalance;
  advance.recoveredAmount = roundCurrency(Number(advance.recoveredAmount || 0) + amount);
  if (remainingBalance <= 0) {
    advance.remainingBalance = 0;
    advance.status = "Completed";
    advance.completedAt = new Date();
  }
  advance.auditHistory.push({
    action: "EARLY_REPAYMENT",
    reason: parsed.data.reason,
    by: req.auth!.userId,
    at: new Date(),
    previousValue: previous,
    newValue: {
      deductedAmount: amount,
      remainingBalance: advance.remainingBalance,
      status: advance.status,
    },
  });
  await advance.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "SALARY_ADVANCE_EARLY_REPAYMENT",
    targetRecord: advance._id.toString(),
    previousValue: previous,
    newValue: { deductedAmount: amount, remainingBalance: advance.remainingBalance, status: advance.status },
    reason: parsed.data.reason,
    device: req.auth!.deviceId,
  });
  return ok(res, advanceDto(advance.toObject() as Record<string, any>));
});

payrollRoutes.post("/:payrollId/approve", async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.payrollId)) {
    return fail(res, 400, "Invalid payroll ID", "VALIDATION_ERROR");
  }
  const payroll = await Payroll.findOneAndUpdate(
    { _id: req.params.payrollId, status: "Pending" },
    { $set: { status: "Approved", approvedBy: req.auth!.userId, approvedAt: new Date() } },
    { new: true },
  );
  if (!payroll) {
    const existing = await Payroll.findById(req.params.payrollId).select("status");
    if (!existing) return fail(res, 404, "Payroll record not found", "NOT_FOUND");
    return fail(res, 409, "Payroll has already been approved or finalized", "CONFLICT");
  }
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "PAYROLL_APPROVED",
    targetRecord: payroll._id.toString(),
    previousValue: { status: "Pending" },
    newValue: { status: "Approved", netPayable: payroll.netPayable },
    device: req.auth!.deviceId,
  });
  return ok(res, payroll);
});

payrollRoutes.post("/:payrollId/adjustments", async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.payrollId)) {
    return fail(res, 400, "Invalid payroll ID", "VALIDATION_ERROR");
  }
  const parsed = z.object({
    amount: z.number().finite().min(-1_000_000_000).max(1_000_000_000).refine((value) => value !== 0),
    reason: z.string().trim().min(1).max(500),
  }).strict().safeParse(req.body);
  if (!parsed.success) return fail(res, 400, "A non-zero adjustment and reason are required", "VALIDATION_ERROR");
  const amount = Math.round(parsed.data.amount * 100) / 100;
  const payroll = await Payroll.findOneAndUpdate(
    { _id: req.params.payrollId, status: "Approved" },
    {
      $inc: { adjustmentTotal: amount, netPayable: amount },
      $push: {
        adjustments: {
          amount,
          reason: parsed.data.reason,
          by: req.auth!.userId,
          at: new Date(),
        },
      },
    },
    { new: true },
  );
  if (!payroll) return fail(res, 409, "Only approved payroll can receive an audited adjustment", "CONFLICT");
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "PAYROLL_ADJUSTED",
    targetRecord: payroll._id.toString(),
    previousValue: { adjustmentTotal: payroll.adjustmentTotal - amount, netPayable: payroll.netPayable - amount },
    newValue: { adjustmentTotal: payroll.adjustmentTotal, netPayable: payroll.netPayable },
    reason: parsed.data.reason,
    device: req.auth!.deviceId,
  });
  return ok(res, payroll);
});

payrollRoutes.post("/:payrollId/slip", upload.single("file"), async (req, res) => {
  if (!mongoose.isValidObjectId(req.params.payrollId)) {
    return fail(res, 400, "Invalid payroll ID", "VALIDATION_ERROR");
  }
  if (!req.file || req.file.mimetype !== "application/pdf") {
    return fail(res, 400, "A PDF salary slip is required", "INVALID_FILE");
  }
  if (!env.cloudinary.cloudName || !env.cloudinary.apiKey || !env.cloudinary.apiSecret) {
    return fail(res, 503, "Cloudinary is not configured", "SERVICE_UNAVAILABLE");
  }
  const payroll = await Payroll.findOne({
    _id: req.params.payrollId,
    status: "Approved",
  });
  if (!payroll) return fail(res, 409, "Only approved payroll has a salary slip", "CONFLICT");
  const uploaded = await new Promise<any>((resolve, reject) => {
    const stream = cloudinary.uploader.upload_stream({
      folder: "ttb-payroll",
      public_id: payroll._id.toString(),
      resource_type: "raw",
      overwrite: true,
    }, (error, result) => error ? reject(error) : resolve(result));
    stream.end(req.file!.buffer);
  });
  payroll.salarySlip = {
    publicId: uploaded.public_id,
    secureUrl: uploaded.secure_url,
    resourceType: uploaded.resource_type,
    format: uploaded.format,
    bytes: uploaded.bytes,
    uploadedAt: new Date(),
    uploadedBy: req.auth!.userId,
  };
  await payroll.save();
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "PAYROLL_SLIP_UPLOADED",
    targetRecord: payroll._id.toString(),
    newValue: { secureUrl: uploaded.secure_url },
    device: req.auth!.deviceId,
  });
  return ok(res, { salarySlipUrl: uploaded.secure_url });
});

payrollRoutes.get("/holidays", async (_req, res) => {
  const policy = await LeavePolicy.findOne({ key: "company" })
    .select("holidays gazettedHolidays companyHolidays")
    .lean();
  const gazettedHolidays = stringArray(policy?.gazettedHolidays);
  const companyHolidays = policy?.companyHolidays != null
    ? stringArray(policy.companyHolidays)
    : stringArray(policy?.holidays).filter((date) => !gazettedHolidays.includes(date));
  return ok(res, { companyHolidays, gazettedHolidays });
});

payrollRoutes.post("/holidays", async (req, res) => {
  const parsed = z.object({
    companyHolidays: z.array(z.string().regex(dateKeyPattern)).max(500),
    gazettedHolidays: z.array(z.string().regex(dateKeyPattern)).max(500),
  }).strict().safeParse(req.body);
  if (
    !parsed.success ||
    [...parsed.data.companyHolidays, ...parsed.data.gazettedHolidays]
      .some((date) => !isValidDateKey(date)) ||
    new Set(parsed.data.companyHolidays).size !== parsed.data.companyHolidays.length ||
    new Set(parsed.data.gazettedHolidays).size !== parsed.data.gazettedHolidays.length ||
    parsed.data.companyHolidays.some((date) =>
      parsed.data.gazettedHolidays.includes(date),
    )
  ) {
    return fail(res, 400, "Holiday dates must be valid, unique, and in one category only", "VALIDATION_ERROR");
  }
  const previous = await LeavePolicy.findOne({ key: "company" })
    .select("holidays gazettedHolidays companyHolidays")
    .lean();
  const holidays = [
    ...new Set([
      ...parsed.data.companyHolidays,
      ...parsed.data.gazettedHolidays,
    ]),
  ];
  const policy = await LeavePolicy.findOneAndUpdate(
    { key: "company" },
    {
      $set: {
        holidays,
        companyHolidays: parsed.data.companyHolidays,
        gazettedHolidays: parsed.data.gazettedHolidays,
        updatedBy: req.auth!.userId,
      },
      $setOnInsert: {
        active: false,
        annualEntitlements: { CL: 0, SL: 0, EOL: 0 },
      },
    },
    { new: true, upsert: true, runValidators: true, setDefaultsOnInsert: true },
  );
  const previousValue = previous
    ? {
        companyHolidays: previous.companyHolidays ?? previous.holidays,
        gazettedHolidays: previous.gazettedHolidays ?? [],
      }
    : null;
  const newValue = {
    companyHolidays: policy.companyHolidays,
    gazettedHolidays: policy.gazettedHolidays,
  };
  await AuditLog.create({
    user: req.auth!.userId,
    role: req.auth!.role,
    action: "PAYROLL_HOLIDAY_CALENDAR_UPDATED",
    targetRecord: policy._id.toString(),
    previousValue,
    newValue,
    device: req.auth!.deviceId,
  });
  return ok(res, newValue);
});

payrollRoutes.get("/annual", async (req, res) => {
  const parsed = z.coerce.number().int().min(2000).max(2100).safeParse(req.query.year);
  if (!parsed.success) return fail(res, 400, "A valid report year is required", "VALIDATION_ERROR");
  const year = parsed.data;
  const start = `${year}-01-01`;
  const end = `${year}-12-31`;
  const periodStart = `${year}-01`;
  const periodEnd = `${year}-12`;
  const [employees, policy] = await Promise.all([
    User.find(employeeFilter).select("_id fullName employeeId role").sort({ fullName: 1 }).lean(),
    LeavePolicy.findOne({ key: "company" }).select("holidays gazettedHolidays companyHolidays").lean(),
  ]);
  const employeeIds = employees.map((employee) => employee._id);
  const [attendance, leaves, payroll] = await Promise.all([
    AttendanceDay.find({
      user: { $in: employeeIds },
      date: { $gte: start, $lte: end },
    }).select("user date status halfDayAuthorizedAt").lean(),
    LeaveApplication.find({
      user: { $in: employeeIds },
      status: "Approved",
      category: { $in: ["CL", "SL", "EOL"] },
      fromDate: { $lte: end },
      $or: [{ toDate: { $gte: start } }, { toDate: { $exists: false } }],
    }).select("user category fromDate toDate dayBreakdown").lean(),
    Payroll.find({
      employee: { $in: employeeIds },
      period: { $gte: periodStart, $lte: periodEnd },
      status: "Approved",
    }).select("employee period deduction netPayable").lean(),
  ]);
  const gazettedDates = [...new Set(
    stringArray(policy?.gazettedHolidays).filter((date) => date.startsWith(`${year}-`)),
  )];
  const storedCompanyDates = stringArray(policy?.companyHolidays);
  const legacyCompanyDates = policy?.companyHolidays != null
    ? storedCompanyDates
    : stringArray(policy?.holidays).filter((date) => !gazettedDates.includes(date));
  const companyDates = [...new Set(
    legacyCompanyDates.filter((date) => date.startsWith(`${year}-`) && !gazettedDates.includes(date)),
  )];
  const calendar = payrollCalendarSummary(year, [...gazettedDates, ...companyDates]);
  const attendanceByUser = new Map<string, PayrollAttendanceDay[]>();
  for (const day of attendance) {
    if (day.status === "H" && !day.halfDayAuthorizedAt) continue;
    const userId = day.user.toString();
    const values = attendanceByUser.get(userId) ?? [];
    values.push({
      date: day.date,
      status: day.status as PayrollAttendanceDay["status"],
      halfDayAuthorizedAt: day.halfDayAuthorizedAt,
    });
    attendanceByUser.set(userId, values);
  }
  const leavesByUser = new Map<string, PayrollLeaveDay[]>();
  const paidLeaveByUser = new Map<string, Map<"CL" | "SL", Map<string, number>>>();
  const annualEligibleLeaves = eligiblePayrollLeaveApplications(
    leaves as PayrollLeaveApplication[],
  );
  for (const application of annualEligibleLeaves) {
    const userId = application.user!.toString();
    const days = expandLeaveDays(
      application,
      start,
      end,
    );
    const values = leavesByUser.get(userId) ?? [];
    values.push(...days);
    leavesByUser.set(userId, values);
    if (application.category === "CL" || application.category === "SL") {
      const categories = paidLeaveByUser.get(userId) ??
        new Map<"CL" | "SL", Map<string, number>>();
      const dates = categories.get(application.category) ?? new Map<string, number>();
      for (const day of days) {
        const leaveAmount = day.part === "firstHalf" || day.part === "secondHalf"
          ? 0.5
          : 1;
        dates.set(day.date, Math.max(dates.get(day.date) ?? 0, leaveAmount));
      }
      categories.set(application.category, dates);
      paidLeaveByUser.set(userId, categories);
    }
  }
  const payrollByUser = new Map<string, { deductions: number; payable: number }>();
  for (const record of payroll) {
    const userId = record.employee.toString();
    const totals = payrollByUser.get(userId) ?? { deductions: 0, payable: 0 };
    totals.deductions += record.deduction;
    totals.payable += record.netPayable;
    payrollByUser.set(userId, totals);
  }

  let totalPresentDays = 0;
  let totalAttendanceCredits = 0;
  let totalLwpDays = 0;
  let totalCasualLeaveDays = 0;
  let totalSickLeaveDays = 0;
  let totalHalfDays = 0;
  let totalHalfDayEquivalents = 0;
  let totalDeductions = 0;
  let totalPayroll = 0;
  const employeeRows = employees.map((employee) => {
    const userId = employee._id.toString();
    const employeeAttendance = attendanceByUser.get(userId) ?? [];
    const absences = collectPayrollAbsences(
      leavesByUser.get(userId) ?? [],
      employeeAttendance,
    );
    const presentDays = employeeAttendance.filter((day) => day.status === "Present").length;
    const leaveCategories = paidLeaveByUser.get(userId);
    const casualLeaveDays = [...(leaveCategories?.get("CL")?.values() ?? [])]
      .reduce((sum, days) => sum + days, 0);
    const sickLeaveDays = [...(leaveCategories?.get("SL")?.values() ?? [])]
      .reduce((sum, days) => sum + days, 0);
    const payrollTotals = payrollByUser.get(userId) ?? { deductions: 0, payable: 0 };
    const halfDayLwpEquivalents = Math.floor(absences.halfDays / 2);
    const attendancePercentage = calendar.scheduledWorkingDays === 0
      ? 0
      : Math.round(
        ((presentDays + absences.halfDays / 2) / calendar.scheduledWorkingDays) *
          10000,
      ) / 100;
    totalPresentDays += presentDays;
    totalAttendanceCredits += presentDays + absences.halfDays / 2;
    totalLwpDays += absences.lwpDays;
    totalCasualLeaveDays += casualLeaveDays;
    totalSickLeaveDays += sickLeaveDays;
    totalHalfDays += absences.halfDays;
    totalHalfDayEquivalents += halfDayLwpEquivalents;
    totalDeductions += payrollTotals.deductions;
    totalPayroll += payrollTotals.payable;
    return {
      userId,
      employeeId: employee.employeeId ?? userId,
      employeeName: employee.fullName,
      role: employee.role,
      totalCalendarDays: calendar.totalCalendarDays,
      scheduledWorkingDays: calendar.scheduledWorkingDays,
      presentDays,
      lwpDays: absences.lwpDays,
      casualLeaveDays,
      sickLeaveDays,
      halfDays: absences.halfDays,
      halfDayLwpEquivalents,
      sundays: calendar.sundays,
      gazettedHolidays: gazettedDates.length,
      companyHolidays: companyDates.length,
      attendancePercentage,
      totalDeductions: roundCurrency(payrollTotals.deductions),
      annualPayroll: roundCurrency(payrollTotals.payable),
    };
  });
  return ok(res, {
    year,
    totalCalendarDays: calendar.totalCalendarDays,
    scheduledWorkingDays: calendar.scheduledWorkingDays,
    presentDays: totalPresentDays,
    lwpDays: totalLwpDays,
    casualLeaveDays: totalCasualLeaveDays,
    sickLeaveDays: totalSickLeaveDays,
    halfDays: totalHalfDays,
    halfDayLwpEquivalents: totalHalfDayEquivalents,
    sundays: calendar.sundays,
    gazettedHolidays: gazettedDates.length,
    companyHolidays: companyDates.length,
    attendancePercentage: employees.length === 0 || calendar.scheduledWorkingDays === 0
      ? 0
      : Math.round(
        (totalAttendanceCredits /
          (calendar.scheduledWorkingDays * employees.length)) *
          10000,
      ) / 100,
    totalDeductions: roundCurrency(totalDeductions),
    totalPayroll: roundCurrency(totalPayroll),
    employeeRows,
  });
});
