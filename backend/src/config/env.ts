import "dotenv/config";

const nodeEnv = process.env.NODE_ENV || "development";
const accessSecret = process.env.JWT_ACCESS_SECRET || "development-access-secret-change-me";
const refreshSecret = process.env.JWT_REFRESH_SECRET || "development-refresh-secret-change-me";
const frontendOrigin = process.env.FRONTEND_ORIGIN || "*";

if (nodeEnv === "production") {
  if (accessSecret.length < 32 || accessSecret.startsWith("development-")) {
    throw new Error("JWT_ACCESS_SECRET must be a strong, unique secret of at least 32 characters in production.");
  }
  if (refreshSecret.length < 32 || refreshSecret.startsWith("development-")) {
    throw new Error("JWT_REFRESH_SECRET must be a strong, unique secret of at least 32 characters in production.");
  }
  if (frontendOrigin === "*") {
    throw new Error("FRONTEND_ORIGIN must be explicitly configured in production.");
  }
}

export const env = {
  port: Number(process.env.PORT || 5000),
  nodeEnv,
  mongoUri: process.env.MONGO_DB_URI || process.env.MONGODB_URI || "mongodb://127.0.0.1:27017/ttb_opsdesk",
  mongoDnsServers: (process.env.MONGODB_DNS_SERVERS || "").split(",").map((server) => server.trim()).filter(Boolean),
  accessSecret,
  refreshSecret,
  frontendOrigin,
  webauthnRpId: process.env.WEBAUTHN_RP_ID?.trim() || "",
  webauthnOrigins: (process.env.WEBAUTHN_ORIGINS || "").split(",").map((origin) => origin.trim()).filter(Boolean),
  firebaseServiceAccountJson: process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim() || "",
  cloudinary: {
    cloudName: process.env.CLOUDINARY_CLOUD_NAME?.trim(),
    apiKey: process.env.CLOUDINARY_API_KEY?.trim(),
    apiSecret: process.env.CLOUDINARY_API_SECRET?.trim(),
  },
};

// The Cloudinary SDK reads snake_case keys. camelCase values are ignored and
// uploads fail with "Must supply api_key".
export const cloudinarySdkConfig = {
  cloud_name: env.cloudinary.cloudName,
  api_key: env.cloudinary.apiKey,
  api_secret: env.cloudinary.apiSecret,
};
