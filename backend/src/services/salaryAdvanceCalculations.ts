import { roundCurrency } from "./payrollCalculations.js";

export type SalaryAdvancePlanInput = {
  id: string;
  status: "Active" | "Completed" | "Cancelled";
  remainingBalance: number;
  monthlyDeduction: number;
  firstDeductionMonth: string;
};

export type ExistingAdvanceRepayment = {
  advanceId: string;
  deductedAmount: number;
};

export type PlannedAdvanceRecovery = {
  advanceId: string;
  deductedAmount: number;
  previousBalance: number;
  remainingBalance: number;
  reusedExisting: boolean;
  completesAdvance: boolean;
};

export function plannedSalaryAdvanceDeduction(
  remainingBalance: number,
  monthlyDeduction: number,
) {
  if (
    !Number.isFinite(remainingBalance) ||
    !Number.isFinite(monthlyDeduction) ||
    remainingBalance <= 0 ||
    monthlyDeduction <= 0
  ) {
    return 0;
  }
  return roundCurrency(Math.min(remainingBalance, monthlyDeduction));
}

export function planSalaryAdvanceRecoveries(
  advances: SalaryAdvancePlanInput[],
  period: string,
  existingRepayments: ExistingAdvanceRepayment[] = [],
) {
  const existingByAdvance = new Map(
    existingRepayments.map((item) => [item.advanceId, item.deductedAmount]),
  );
  const recoveries: PlannedAdvanceRecovery[] = [];

  for (const advance of advances) {
    const existingAmount = existingByAdvance.get(advance.id);
    if (existingAmount != null) {
      recoveries.push({
        advanceId: advance.id,
        deductedAmount: roundCurrency(existingAmount),
        previousBalance: roundCurrency(advance.remainingBalance + existingAmount),
        remainingBalance: roundCurrency(advance.remainingBalance),
        reusedExisting: true,
        completesAdvance: advance.remainingBalance <= 0,
      });
      continue;
    }
    if (advance.status !== "Active") continue;
    if (advance.firstDeductionMonth > period) continue;
    const deductedAmount = plannedSalaryAdvanceDeduction(
      advance.remainingBalance,
      advance.monthlyDeduction,
    );
    if (deductedAmount <= 0) continue;
    const remainingBalance = roundCurrency(advance.remainingBalance - deductedAmount);
    recoveries.push({
      advanceId: advance.id,
      deductedAmount,
      previousBalance: roundCurrency(advance.remainingBalance),
      remainingBalance,
      reusedExisting: false,
      completesAdvance: remainingBalance <= 0,
    });
  }

  return {
    recoveries,
    totalRecovery: roundCurrency(
      recoveries.reduce((sum, item) => sum + item.deductedAmount, 0),
    ),
  };
}

export function payrollNetPayable(
  monthlySalary: number,
  lwpDeduction: number,
  adjustmentTotal: number,
  salaryAdvanceRecovery: number,
) {
  return roundCurrency(
    monthlySalary - lwpDeduction + adjustmentTotal - salaryAdvanceRecovery,
  );
}
