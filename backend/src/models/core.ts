import mongoose, { Schema } from "mongoose";

export const Roles = ["Employee", "GM Admin", "Tentative Sheet Admin", "Store Keeper", "CEO Super Admin"] as const;
export type Role = typeof Roles[number];

const ref = (model: string) => ({ type: Schema.Types.ObjectId, ref: model, required: true });

const userSchema = new Schema({
  employeeId: { type: String, unique: true, sparse: true, index: true },
  fullName: { type: String, required: true, trim: true },
  email: { type: String, required: true, unique: true, lowercase: true, trim: true, index: true },
  phone: { type: String, required: true, unique: true, trim: true },
  cnic: { type: String, required: true, unique: true, trim: true },
  profile: {
    department: String,
    jobTitle: String,
    supervisorName: String,
    dateOfBirth: String,
    address: String,
    emergencyContactName: String,
    emergencyContactPhone: String,
    photo: { publicId: String, secureUrl: String, uploadedAt: Date },
  },
  passwordHash: { type: String, required: true, select: false },
  role: { type: String, enum: Roles, required: true, index: true },
  status: { type: String, enum: ["Pending", "Approved", "Rejected", "Inactive"], default: "Pending", index: true },
  authVersion: { type: Number, default: 0 },
  devicePolicyVersion: { type: Number, default: 0 },
  refreshTokenHash: { type: String, select: false },
  lastLoginAt: Date,
  fcmTokens: { type: [String], default: [] },
  advanceBalance: { type: Number, default: 0, min: 0 },
  grantedAuthorities: {
    type: [String],
    enum: [
      "store",
      "officeInventory",
      "tentativeSheet",
      "leaveApproval",
      "employeeLeave",
      "staffLeave",
      "hsse",
      "expenseControl",
      "dailyReports",
      "accountApproval",
      "deviceBinding",
      "securityLogs",
      "lateCheckIn",
      "attendanceSheet",
      "downloadRecords",
      "employeeAttendance",
      "staffAttendance",
      "attendanceCalendar",
      "gpsRecords",
      "missingCheckOut",
      "lwpRecords",
      "attendanceReports",
    ],
    default: [],
  },
}, { timestamps: true });
export const User = mongoose.models.User || mongoose.model("User", userSchema);

const approvalSchema = new Schema({
  user: ref("User"),
  status: { type: String, enum: ["Pending", "Approved", "Rejected"], default: "Pending", index: true },
  requestedRole: { type: String, enum: Roles, required: true },
  approver: { type: Schema.Types.ObjectId, ref: "User" },
  reason: String,
  decidedAt: Date,
}, { timestamps: true });
approvalSchema.index({ user: 1, status: 1 });
export const AccountApproval = mongoose.models.AccountApproval || mongoose.model("AccountApproval", approvalSchema);

const registeredDeviceSchema = new Schema({
  user: ref("User"),
  publicKey: { type: String, required: true },
  deviceModel: { type: String, required: true },
  platform: { type: String, enum: ["android", "ios", "web"], required: true },
  status: { type: String, enum: ["Pending", "Active", "Revoked", "Rejected"], default: "Pending", index: true },
  refreshTokenHash: { type: String, select: false },
  webauthnCredentialId: String,
  webauthnPublicKey: Buffer,
  webauthnCounter: Number,
  webauthnTransports: [String],
  webauthnDeviceType: { type: String, enum: ["singleDevice", "multiDevice"] },
  webauthnBackedUp: Boolean,
  approvedBy: { type: Schema.Types.ObjectId, ref: "User" },
  revokedAt: Date,
  replacementOf: { type: Schema.Types.ObjectId, ref: "RegisteredDevice" },
}, { timestamps: true });
registeredDeviceSchema.index({ user: 1, status: 1 });
registeredDeviceSchema.index({ user: 1, publicKey: 1 }, { unique: true });
export const RegisteredDevice = mongoose.models.RegisteredDevice || mongoose.model("RegisteredDevice", registeredDeviceSchema);

export const DeviceChallenge = mongoose.models.DeviceChallenge || mongoose.model("DeviceChallenge", new Schema({
  _id: { type: String, required: true },
  publicKey: String,
  platform: { type: String, enum: ["android", "ios", "web"], default: "android" },
  purpose: { type: String, enum: ["device-proof", "webauthn-registration", "webauthn-authentication"], default: "device-proof" },
  user: { type: Schema.Types.ObjectId, ref: "User" },
  challenge: { type: String, required: true },
  expiresAt: { type: Date, required: true, expires: 0 },
}, { versionKey: false }));

export const DeviceBindingRequest = mongoose.models.DeviceBindingRequest || mongoose.model("DeviceBindingRequest", new Schema({
  user: ref("User"),
  device: ref("RegisteredDevice"),
  type: { type: String, enum: ["Initial", "Additional", "Replacement"], default: "Initial" },
  status: { type: String, enum: ["Pending", "Approved", "Rejected"], default: "Pending", index: true },
  reason: String,
  approver: { type: Schema.Types.ObjectId, ref: "User" },
  decidedAt: Date,
}, { timestamps: true }));

const attendanceSessionSchema = new Schema({
  user: ref("User"),
  device: { type: Schema.Types.ObjectId, ref: "RegisteredDevice" },
  sessionType: { type: String, enum: ["WS", "SB", "Normal"] },
  checkInAt: { type: Date, required: true },
  checkOutAt: Date,
  checkInLocation: { latitude: Number, longitude: Number, address: String, accuracy: Number },
  checkOutLocation: { latitude: Number, longitude: Number, address: String, accuracy: Number },
  lastKnownLocation: { latitude: Number, longitude: Number, address: String, accuracy: Number, capturedAt: Date },
  workingMinutes: { type: Number, default: 0 },
  lateApprovalStatus: { type: String, enum: ["Pending", "Approved", "Rejected"] },
  lateApprovalReason: String,
  lateApprovedBy: { type: Schema.Types.ObjectId, ref: "User" },
  lateApprovedAt: Date,
}, { timestamps: true });
export const AttendanceSession = mongoose.models.AttendanceSession || mongoose.model("AttendanceSession", attendanceSessionSchema);

export const AttendanceDay = mongoose.models.AttendanceDay || mongoose.model("AttendanceDay", new Schema({
  user: ref("User"),
  date: { type: String, required: true, index: true },
  status: { type: String, enum: ["Present", "LWP", "H", "Missing Check-out"], default: "Present" },
  autoGenerated: { type: Boolean, default: false },
  autoGeneratedAt: Date,
  halfDayAuthorizedBy: { type: Schema.Types.ObjectId, ref: "User" },
  halfDayAuthorizedAt: Date,
  halfDayAuthorizationReason: { type: String, trim: true, maxlength: 500 },
  sessions: [{ type: Schema.Types.ObjectId, ref: "AttendanceSession" }],
  totalWsMinutes: { type: Number, default: 0 },
  totalSbMinutes: { type: Number, default: 0 },
  totalWorkingMinutes: { type: Number, default: 0 },
  correctionHistory: [{ previous: Schema.Types.Mixed, next: Schema.Types.Mixed, reason: String, by: { type: Schema.Types.ObjectId, ref: "User" }, at: Date }],
}, { timestamps: true }));

attendanceSessionSchema.index({ user: 1, checkInAt: -1 });
mongoose.model("AttendanceDay").schema.index({ date: 1, user: 1 }, { unique: true });

const leavePolicySchema = new Schema({
  key: { type: String, required: true, unique: true, default: "company" },
  active: { type: Boolean, required: true, default: false },
  annualEntitlements: {
    CL: { type: Number, required: true, min: 0 },
    SL: { type: Number, required: true, min: 0 },
    EOL: { type: Number, required: true, min: 0 },
  },
  holidays: { type: [String], default: [] },
  gazettedHolidays: { type: [String], default: [] },
  companyHolidays: { type: [String], default: [] },
  employeeEntitlements: [{
    user: { type: Schema.Types.ObjectId, ref: "User", required: true },
    CL: { type: Number, required: true, min: 0 },
    SL: { type: Number, required: true, min: 0 },
    EOL: { type: Number, required: true, min: 0 },
  }],
  updatedBy: { type: Schema.Types.ObjectId, ref: "User", required: true },
}, { timestamps: true });
export const LeavePolicy = mongoose.models.LeavePolicy || mongoose.model("LeavePolicy", leavePolicySchema);

export const LeaveApplication = mongoose.models.LeaveApplication || mongoose.model("LeaveApplication", new Schema({
  user: ref("User"),
  category: { type: String, enum: ["CL", "SL", "EOL", "STL"], required: true },
  fromDate: { type: String, required: true },
  toDate: String,
  dayBreakdown: [{ date: { type: String, required: true }, part: { type: String, enum: ["fullDay", "firstHalf", "secondHalf", null] } }],
  fromTime: String,
  toTime: String,
  durationMinutes: Number,
  reason: { type: String, required: true },
  status: { type: String, enum: ["Pending", "Approved", "Rejected", "Cancelled"], default: "Pending", index: true },
  approver: { type: Schema.Types.ObjectId, ref: "User" },
  decidedAt: Date,
  reasonForDecision: String,
  submissionLocation: { latitude: Number, longitude: Number, address: String, accuracy: Number },
  executiveApprovalRequired: { type: Boolean, default: false },
  calendarLocked: { type: Boolean, default: false },
  doctorNote: { publicId: String, secureUrl: String, originalName: String },
  changeRequest: {
    status: { type: String, enum: ["Pending", "Approved", "Rejected"] },
    reason: String,
    requestedAt: Date,
    decidedAt: Date,
  },
}, { timestamps: true }));

export const TentativeSheet = mongoose.models.TentativeSheet || mongoose.model("TentativeSheet", new Schema({
  dateFor: { type: String, required: true },
  cbre: String,
  preparedBy: { type: Schema.Types.ObjectId, ref: "User", required: true },
  content: { type: Schema.Types.Mixed, required: true, default: {} },
  status: { type: String, enum: ["Draft", "Published", "Archived"], default: "Draft", index: true },
  publishedAt: Date,
  pdf: { publicId: String, secureUrl: String, resourceType: String, format: String, bytes: Number, uploadedAt: Date },
}, { timestamps: true }));

export const TentativeSheetVersion = mongoose.models.TentativeSheetVersion || mongoose.model("TentativeSheetVersion", new Schema({
  sheet: ref("TentativeSheet"),
  version: { type: Number, required: true },
  content: { type: Schema.Types.Mixed, required: true },
  savedBy: ref("User"),
}, { timestamps: true }));

export const InventoryItem = mongoose.models.InventoryItem || mongoose.model("InventoryItem", new Schema({
  name: { type: String, required: true, unique: true, index: true },
  description: String,
  usableStock: { type: Number, required: true, default: 0, min: 0 },
  damagedStock: { type: Number, required: true, default: 0, min: 0 },
  lostStock: { type: Number, required: true, default: 0, min: 0 },
}, { timestamps: true }));

export const StockTransaction = mongoose.models.StockTransaction || mongoose.model("StockTransaction", new Schema({
  item: ref("InventoryItem"),
  quantity: { type: Number, required: true, min: 1 },
  type: { type: String, enum: ["Stock In", "Stock Out", "Issue", "Return", "Damage", "Lost", "In Use", "Used"], required: true, index: true },
  employee: { type: Schema.Types.ObjectId, ref: "User" },
  recordedBy: ref("User"),
  recordedByRole: { type: String, required: true },
  notes: String,
  issue: { type: Schema.Types.ObjectId, ref: "StockTransaction" },
}, { timestamps: true }));
mongoose.model("StockTransaction").schema.index({ createdAt: -1 });

export const ItemIssue = mongoose.models.ItemIssue || mongoose.model("ItemIssue", new Schema({
  item: ref("InventoryItem"),
  employee: ref("User"),
  quantity: { type: Number, required: true, min: 1 },
  returnedQuantity: { type: Number, default: 0, min: 0 },
  status: { type: String, enum: ["Issued", "Partially Returned", "Returned"], default: "Issued" },
  issuedBy: ref("User"),
  expectedReturnDate: Date,
  purpose: String,
  disposition: { type: String, enum: ["Returnable", "Permanent", "Consumable"], default: "Returnable" },
}, { timestamps: true }));

export const ItemReturn = mongoose.models.ItemReturn || mongoose.model("ItemReturn", new Schema({
  issue: ref("ItemIssue"),
  quantity: { type: Number, required: true, min: 1 },
  condition: { type: String, enum: ["Good", "Returned", "Damaged", "Lost", "InUse", "Used"], default: "Returned" },
  receivedBy: ref("User"),
  notes: String,
}, { timestamps: true }));

export const Expense = mongoose.models.Expense || mongoose.model("Expense", new Schema({
  employee: ref("User"),
  amount: { type: Number, required: true, min: 0 },
  expenseType: { type: String, enum: ["OPEX", "OEX", "CAPEX", "OTHER", "ADVANCE"], default: "OPEX" },
  advanceApplied: { type: Number, default: 0, min: 0 },
  advanceBalanceBefore: { type: Number, default: 0, min: 0 },
  advanceBalanceAfter: { type: Number, default: 0, min: 0 },
  category: { type: String, required: true },
  otherDetail: { type: String, trim: true, maxlength: 200 },
  description: String,
  expenseDate: { type: String, required: true },
  approvalStatus: { type: String, enum: ["Pending", "Approved", "Rejected", "Paid"], default: "Pending", index: true },
  decidedAt: Date,
  paidAt: Date,
  paidBy: { type: Schema.Types.ObjectId, ref: "User" },
  receipt: {
    publicId: String, secureUrl: String, resourceType: String, format: String,
    bytes: Number, uploadedBy: { type: Schema.Types.ObjectId, ref: "User" }, uploadedAt: Date,
  },
  approver: { type: Schema.Types.ObjectId, ref: "User" },
  decisionReason: String,
}, { timestamps: true }));

export const DailyWorkReport = mongoose.models.DailyWorkReport || mongoose.model("DailyWorkReport", new Schema({
  user: ref("User"),
  submittedByRole: { type: String, required: true },
  reviewerRole: { type: String, enum: ["GM Admin", "CEO Super Admin"], required: true, index: true },
  reportDate: { type: String, required: true, index: true },
  siteName: { type: String, required: true, trim: true, maxlength: 120 },
  siteLocation: { type: String, required: true, trim: true, maxlength: 300 },
  assignedWork: { type: String, required: true, maxlength: 3000 },
  completedWork: { type: String, required: true, maxlength: 5000 },
  pendingWork: { type: String, default: "", maxlength: 3000 },
  delayReason: { type: String, default: "", maxlength: 2000 },
  workingHours: { type: Number, required: true, min: 0, max: 24 },
  materials: [{
    name: { type: String, required: true, trim: true, maxlength: 120 },
    quantity: { type: String, required: true, trim: true, maxlength: 80 },
  }],
  issues: { type: String, default: "", maxlength: 3000 },
  expenses: [{ type: Schema.Types.ObjectId, ref: "Expense" }],
  attachments: [{
    publicId: { type: String, required: true },
    secureUrl: { type: String, required: true },
    resourceType: { type: String, required: true },
    format: String,
    bytes: Number,
    originalName: { type: String, required: true },
    uploadedAt: { type: Date, required: true },
    uploadedBy: ref("User"),
  }],
  additionalRemarks: { type: String, default: "", maxlength: 3000 },
  status: { type: String, enum: ["Pending", "Approved", "Rejected", "Withdrawn"], default: "Pending", index: true },
  submittedAt: { type: Date, required: true },
  reviewedBy: { type: Schema.Types.ObjectId, ref: "User" },
  reviewedAt: Date,
  reviewRemarks: String,
  history: [{ type: Schema.Types.Mixed }],
  correctionRequests: [{
    requestId: { type: String, required: true },
    requestedBy: ref("User"),
    requestedAt: { type: Date, required: true },
    reason: { type: String, required: true },
    requestedChanges: { type: String, required: true },
    status: { type: String, enum: ["Pending", "Approved", "Rejected", "Applied"], default: "Pending" },
    reviewedBy: { type: Schema.Types.ObjectId, ref: "User" },
    reviewedAt: Date,
    reviewerRemarks: String,
    appliedAt: Date,
  }],
}, { timestamps: true }));
mongoose.model("DailyWorkReport").schema.index({ user: 1, reportDate: -1 });
mongoose.model("DailyWorkReport").schema.index({ reviewerRole: 1, status: 1, reportDate: -1 });

const notificationSchema = new Schema({
  recipient: ref("User"),
  type: { type: String, required: true },
  title: { type: String, required: true },
  message: { type: String, required: true },
  readAt: Date,
  link: String,
}, { timestamps: true });
notificationSchema.post("save", function (document) {
  void import("../services/push.js").then(({ deliverPush }) => deliverPush(document));
});
export const Notification = mongoose.models.Notification || mongoose.model("Notification", notificationSchema);

export const AuditLog = mongoose.models.AuditLog || mongoose.model("AuditLog", new Schema({
  user: ref("User"),
  role: { type: String, required: true },
  action: { type: String, required: true, index: true },
  targetRecord: String,
  previousValue: Schema.Types.Mixed,
  newValue: Schema.Types.Mixed,
  reason: String,
  device: { type: Schema.Types.ObjectId, ref: "RegisteredDevice" },
  approval: Schema.Types.Mixed,
}, { timestamps: true }));
