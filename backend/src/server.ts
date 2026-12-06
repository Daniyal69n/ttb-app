import { createApp } from "./app.js";
import { connectDatabase } from "./config/database.js";
import { env } from "./config/env.js";
import { AttendanceDay, AttendanceSession, LeaveApplication } from "./models/core.js";

async function start() {
  await connectDatabase();
  const app = createApp();

  setInterval(async () => {
    try {
      const now = new Date();
      const pakistanHour = Number(new Intl.DateTimeFormat("en-GB", { timeZone: "Asia/Karachi", hour: "2-digit", hourCycle: "h23" }).format(now));
      if (pakistanHour !== 18) return;
      const date = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Karachi", year: "numeric", month: "2-digit", day: "2-digit" }).format(now);
      const openSessions = await AttendanceSession.find({ checkOutAt: { $exists: false } }).populate("user");
      for (const session of openSessions) {
        await AttendanceDay.findOneAndUpdate(
          { user: session.user, date },
          { $set: { status: "Missing Check-out" }, $addToSet: { sessions: session._id } },
          { upsert: true },
        );
      }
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
