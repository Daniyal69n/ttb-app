export const attendanceRestoreQuery = (
  userId: string,
  start: Date,
  end: Date,
) => ({
  user: userId,
  $or: [
    { checkInAt: { $gte: start, $lt: end } },
    { checkOutAt: { $exists: false } },
  ],
});
