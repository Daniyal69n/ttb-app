import { createApp } from "./app.js";
import { connectDatabase } from "./config/database.js";
import { env } from "./config/env.js";
import { closeForgottenCheckouts } from "./services/automaticCheckout.js";
import { generateAutomaticLwp } from "./services/automaticLwp.js";
import { assignMissingEmployeeIds } from "./services/employeeIds.js";
import { revokeAutomaticGmExpenseControl } from "./services/expenseDutySeed.js";
import { pakistanDateKey, pakistanMinutesOfDay } from "./utils/date.js";

async function start() {
  await connectDatabase();
  const assignedIds = await assignMissingEmployeeIds();
  if (assignedIds > 0) console.log(`Assigned TTB employee IDs to ${assignedIds} accounts.`);
  const revokedExpenseDuty = await revokeAutomaticGmExpenseControl();
  if (revokedExpenseDuty > 0) console.log(`Removed automatic expense approval from ${revokedExpenseDuty} GM accounts.`);
  const app = createApp();

  let lastLwpDate = "";
  const runAttendanceSchedule = async () => {
    const now = new Date();
    const closed = await closeForgottenCheckouts(now);
    if (closed > 0) console.log(`Automatically checked out ${closed} open sessions at 6:01 PM.`);
    const date = pakistanDateKey(now);
    if (pakistanMinutesOfDay(now) < 18 * 60 + 1 || lastLwpDate === date) return;
    await generateAutomaticLwp(date);
    lastLwpDate = date;
  };
  setInterval(() => {
    runAttendanceSchedule().catch((error) => console.error("Attendance scheduled task failed", error));
  }, 60 * 1000);
  runAttendanceSchedule().catch((error) => console.error("Attendance scheduled task failed", error));

  app.listen(env.port, "0.0.0.0", () => {
    console.log(`TTB OpsDesk API listening on port ${env.port}`);
  });
}

start().catch((error) => {
  console.error("Failed to start API. Check server configuration and MongoDB connectivity.");
  if (env.nodeEnv !== "production") {
    const detail = error instanceof Error ? error.message : String(error);
    console.error(
      detail.replace(/mongodb(?:\+srv)?:\/\/[^\s"'`]+/gi, "[REDACTED_MONGODB_URI]"),
    );
  }
  process.exit(1);
});
