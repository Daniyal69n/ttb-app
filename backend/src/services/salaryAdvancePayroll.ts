import mongoose from "mongoose";
import { AuditLog } from "../models/core.js";
import { SalaryAdvance, SalaryAdvanceRepayment } from "../models/payroll.js";
import { roundCurrency } from "./payrollCalculations.js";
import { planSalaryAdvanceRecoveries } from "./salaryAdvanceCalculations.js";

export async function applySalaryAdvanceRecoveries(options: {
  employeeId: mongoose.Types.ObjectId;
  employeeCode: string;
  period: string;
  payrollId: mongoose.Types.ObjectId;
  actorId: mongoose.Types.ObjectId;
}) {
  const [advances, existingRepayments] = await Promise.all([
    SalaryAdvance.find({ employee: options.employeeId }).sort({
      advanceDate: 1,
      createdAt: 1,
    }),
    SalaryAdvanceRepayment.find({
      employee: options.employeeId,
      payrollMonth: options.period,
      kind: "Payroll",
    }).lean(),
  ]);

  const plan = planSalaryAdvanceRecoveries(
    advances.map((advance) => ({
      id: advance._id.toString(),
      status: advance.status,
      remainingBalance: Number(advance.remainingBalance || 0),
      monthlyDeduction: Number(advance.monthlyDeduction || 0),
      firstDeductionMonth: advance.firstDeductionMonth,
    })),
    options.period,
    existingRepayments.map((item) => ({
      advanceId: item.advance.toString(),
      deductedAmount: Number(item.deductedAmount || 0),
    })),
  );

  for (const recovery of plan.recoveries) {
    if (recovery.reusedExisting) continue;
    const advance = advances.find((item) => item._id.toString() === recovery.advanceId);
    if (!advance || advance.status !== "Active") continue;
    try {
      await SalaryAdvanceRepayment.create({
        employee: options.employeeId,
        employeeCode: options.employeeCode,
        advance: advance._id,
        payroll: options.payrollId,
        payrollMonth: options.period,
        deductedAmount: recovery.deductedAmount,
        previousBalance: recovery.previousBalance,
        remainingBalance: recovery.remainingBalance,
        payrollReference: options.payrollId.toString(),
        kind: "Payroll",
        transactionDate: new Date(),
        createdBy: options.actorId,
      });
    } catch (error) {
      if (
        typeof error === "object" &&
        error !== null &&
        "code" in error &&
        error.code === 11000
      ) {
        continue;
      }
      throw error;
    }
    const previous = {
      remainingBalance: advance.remainingBalance,
      recoveredAmount: advance.recoveredAmount,
      status: advance.status,
    };
    advance.remainingBalance = recovery.remainingBalance;
    advance.recoveredAmount = roundCurrency(
      Number(advance.recoveredAmount || 0) + recovery.deductedAmount,
    );
    if (recovery.completesAdvance) {
      advance.status = "Completed";
      advance.completedAt = new Date();
      advance.remainingBalance = 0;
    }
    advance.auditHistory.push({
      action: "PAYROLL_RECOVERY",
      reason: `Payroll recovery for ${options.period}`,
      by: options.actorId,
      at: new Date(),
      previousValue: previous,
      newValue: {
        remainingBalance: advance.remainingBalance,
        recoveredAmount: advance.recoveredAmount,
        status: advance.status,
        deductedAmount: recovery.deductedAmount,
        payrollReference: options.payrollId.toString(),
      },
    });
    await advance.save();
    await AuditLog.create({
      user: options.actorId,
      role: "CEO Super Admin",
      action: "SALARY_ADVANCE_RECOVERED",
      targetRecord: advance._id.toString(),
      previousValue: previous,
      newValue: {
        deductedAmount: recovery.deductedAmount,
        remainingBalance: advance.remainingBalance,
        payrollMonth: options.period,
        payrollReference: options.payrollId.toString(),
      },
    });
  }

  const repayments = await SalaryAdvanceRepayment.find({
    employee: options.employeeId,
    payrollMonth: options.period,
    kind: "Payroll",
  }).lean();
  return roundCurrency(
    repayments.reduce((sum, item) => sum + Number(item.deductedAmount || 0), 0),
  );
}
