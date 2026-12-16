import { AttendanceDay, AttendanceSession, Notification } from "../models/core.js";
import { automaticCheckoutAt, pakistanDateKey } from "../utils/date.js";

function automaticCheckoutLocation(session: {
  lastKnownLocation?: {
    latitude?: number;
    longitude?: number;
    accuracy?: number;
    address?: string;
    capturedAt?: Date;
  };
}) {
  const last = session.lastKnownLocation;
  const hasPoint = typeof last?.latitude === "number" && typeof last?.longitude === "number";
  if (!last || !hasPoint) return { address: "Automatic checkout at 6:01 PM" };
  const capturedAt = last.capturedAt ? new Date(last.capturedAt).getTime() : 0;
  const fresh = capturedAt > 0 && Date.now() - capturedAt <= 20 * 60 * 1000;
  const place = last.address?.trim() ?? "";
  const note = fresh
    ? "Automatic checkout at 6:01 PM"
    : "Last known location · Automatic checkout at 6:01 PM";
  return {
    latitude: last.latitude,
    longitude: last.longitude,
    accuracy: last.accuracy,
    address: place ? `${place} · ${note}` : note,
  };
}

export async function closeForgottenCheckouts(now = new Date()) {
  const openSessions = await AttendanceSession.find({ checkOutAt: { $exists: false } });
  let closed = 0;
  for (const session of openSessions) {
    const checkOutAt = automaticCheckoutAt(session.checkInAt, now);
    if (!checkOutAt) continue;
    const workingMinutes = Math.max(0, Math.floor((checkOutAt.getTime() - session.checkInAt.getTime()) / 60000));
    const location = automaticCheckoutLocation(session);
    session.checkOutAt = checkOutAt;
    session.workingMinutes = workingMinutes;
    session.checkOutLocation = location;
    await session.save();
    const date = pakistanDateKey(session.checkInAt);
    const day = await AttendanceDay.findOneAndUpdate(
      { user: session.user, date },
      { $setOnInsert: { user: session.user, date, status: "Present" }, $addToSet: { sessions: session._id } },
      { upsert: true, new: true },
    );
    const all = await AttendanceSession.find({ _id: { $in: day.sessions } });
    day.totalWsMinutes = all.filter((item) => item.sessionType === "WS").reduce((sum, item) => sum + item.workingMinutes, 0);
    day.totalSbMinutes = all.filter((item) => item.sessionType === "SB").reduce((sum, item) => sum + item.workingMinutes, 0);
    day.totalWorkingMinutes = all.reduce((sum, item) => sum + item.workingMinutes, 0);
    if (day.status === "Missing Check-out") day.status = "Present";
    await day.save();
    await Notification.create({
      recipient: session.user,
      type: "ATTENDANCE",
      title: "Automatic check-out",
      message: location.latitude == null
        ? "You were still checked in at 6:00 PM, so the system checked you out at 6:01 PM."
        : "You were still checked in at 6:00 PM, so the system checked you out at 6:01 PM and saved your location.",
    });
    closed += 1;
  }
  return closed;
}
