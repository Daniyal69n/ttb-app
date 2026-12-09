import { createApp } from "./app.js";
import { connectDatabase } from "./config/database.js";
import { env } from "./config/env.js";
import { AttendanceDay, AttendanceSession, LeaveApplication } from "./models/core.js";
import { generateAutomaticLwp } from "./services/automaticLwp.js";
import { assignMissingEmployeeIds } from "./services/employeeIds.js";

async function start() {
  await connectDatabase();
  const assignedIds = await assignMissingEmployeeIds();
  if (assignedIds > 0) console.log(`Assigned TTB employee IDs to ${assignedIds} accounts.`);
  const app = createApp();

  let lastProcessedDate = "";
  setInterval(async () => {
    try {
      const now = new Date();
      const pakistanHour = Number(new Intl.DateTimeFormat("en-GB", { timeZone: "Asia/Karachi", hour: "2-digit", hourCycle: "h23" }).format(now));
      const date = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Karachi", year: "numeric", month: "2-digit", day: "2-digit" }).format(now);
      if (pakistanHour < 18 || lastProcessedDate === date) return;
      const dayStart = new Date(`${date}T00:00:00+05:00`);
      const nextDay = new Date(dayStart.getTime() + 24 * 60 * 60 * 1000);
      const openSessions = await AttendanceSession.find({
        checkOutAt: { $exists: false },
        checkInAt: { $gte: dayStart, $lt: nextDay },
      }).select("user _id");
      for (const session of openSessions) {
        await AttendanceDay.findOneAndUpdate(
          { user: session.user, date },
          { $set: { status: "Missing Check-out" }, $addToSet: { sessions: session._id } },
          { upsert: true },
        );
      }
      await generateAutomaticLwp(date);
      lastProcessedDate = date;
    } catch (error) {
      console.error("Attendance scheduled task failed", error);
    }
  }, 60 * 1000);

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
