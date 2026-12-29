import { describe, expect, it } from "vitest";
import {
  payrollNetPayable,
  planSalaryAdvanceRecoveries,
  plannedSalaryAdvanceDeduction,
} from "../src/services/salaryAdvanceCalculations.js";

describe("salary advance calculations", () => {
  it("deducts the scheduled monthly amount from an active advance", () => {
    expect(plannedSalaryAdvanceDeduction(20000, 5000)).toBe(5000);
    const plan = planSalaryAdvanceRecoveries(
      [{
        id: "adv-1",
        status: "Active",
        remainingBalance: 20000,
        monthlyDeduction: 5000,
        firstDeductionMonth: "2026-12",
      }],
      "2026-12",
    );
    expect(plan.totalRecovery).toBe(5000);
    expect(plan.recoveries[0]).toMatchObject({
      deductedAmount: 5000,
      remainingBalance: 15000,
      completesAdvance: false,
    });
    expect(payrollNetPayable(30000, 0, 0, 5000)).toBe(25000);
  });

  it("never deducts more than the outstanding balance on the final installment", () => {
    expect(plannedSalaryAdvanceDeduction(2000, 5000)).toBe(2000);
    const plan = planSalaryAdvanceRecoveries(
      [{
        id: "adv-1",
        status: "Active",
        remainingBalance: 2000,
        monthlyDeduction: 5000,
        firstDeductionMonth: "2026-12",
      }],
      "2026-12",
    );
    expect(plan.totalRecovery).toBe(2000);
    expect(plan.recoveries[0]?.remainingBalance).toBe(0);
    expect(plan.recoveries[0]?.completesAdvance).toBe(true);
  });

  it("recovers multiple advances for the same employee independently", () => {
    const plan = planSalaryAdvanceRecoveries(
      [
        {
          id: "adv-1",
          status: "Active",
          remainingBalance: 20000,
          monthlyDeduction: 5000,
          firstDeductionMonth: "2026-11",
        },
        {
          id: "adv-2",
          status: "Active",
          remainingBalance: 8000,
          monthlyDeduction: 2000,
          firstDeductionMonth: "2026-12",
        },
      ],
      "2026-12",
    );
    expect(plan.recoveries).toHaveLength(2);
    expect(plan.totalRecovery).toBe(7000);
  });

  it("reuses existing payroll repayments so a retry does not deduct twice", () => {
    const plan = planSalaryAdvanceRecoveries(
      [{
        id: "adv-1",
        status: "Active",
        remainingBalance: 15000,
        monthlyDeduction: 5000,
        firstDeductionMonth: "2026-12",
      }],
      "2026-12",
      [{ advanceId: "adv-1", deductedAmount: 5000 }],
    );
    expect(plan.recoveries).toHaveLength(1);
    expect(plan.recoveries[0]?.reusedExisting).toBe(true);
    expect(plan.totalRecovery).toBe(5000);
    expect(plan.recoveries[0]?.remainingBalance).toBe(15000);
  });

  it("skips completed, cancelled, and future advances", () => {
    const plan = planSalaryAdvanceRecoveries(
      [
        {
          id: "done",
          status: "Completed",
          remainingBalance: 0,
          monthlyDeduction: 5000,
          firstDeductionMonth: "2026-01",
        },
        {
          id: "cancelled",
          status: "Cancelled",
          remainingBalance: 4000,
          monthlyDeduction: 1000,
          firstDeductionMonth: "2026-01",
        },
        {
          id: "future",
          status: "Active",
          remainingBalance: 9000,
          monthlyDeduction: 3000,
          firstDeductionMonth: "2027-01",
        },
      ],
      "2026-12",
    );
    expect(plan.recoveries).toEqual([]);
    expect(plan.totalRecovery).toBe(0);
  });

  it("keeps LWP and other deductions in the net payable formula", () => {
    expect(payrollNetPayable(30000, 2000, -500, 5000)).toBe(22500);
  });
});
