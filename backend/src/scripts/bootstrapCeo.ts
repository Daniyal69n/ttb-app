import "dotenv/config";

const required = [
  "CEO_BOOTSTRAP_KEY",
  "BOOTSTRAP_CEO_NAME",
  "BOOTSTRAP_CEO_EMAIL",
  "BOOTSTRAP_CEO_PHONE",
  "BOOTSTRAP_CEO_CNIC",
  "BOOTSTRAP_CEO_PASSWORD",
] as const;

const missing = required.filter((key) => !process.env[key]);
if (missing.length) {
  console.error(`Missing bootstrap environment values: ${missing.join(", ")}`);
  process.exit(1);
}

const port = process.env.PORT || "5000";
const response = await fetch(`http://127.0.0.1:${port}/api/auth/bootstrap/ceo`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify({
    setupKey: process.env.CEO_BOOTSTRAP_KEY,
    fullName: process.env.BOOTSTRAP_CEO_NAME,
    email: process.env.BOOTSTRAP_CEO_EMAIL,
    phone: process.env.BOOTSTRAP_CEO_PHONE,
    cnic: process.env.BOOTSTRAP_CEO_CNIC,
    password: process.env.BOOTSTRAP_CEO_PASSWORD,
  }),
});

const result = await response.json() as { success?: boolean; error?: { message?: string } };
if (!response.ok || !result.success) {
  console.error(result.error?.message || `CEO setup failed with HTTP ${response.status}`);
  process.exit(1);
}

console.log("Initial CEO account created.");
