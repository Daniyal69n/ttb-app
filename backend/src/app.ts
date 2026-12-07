import express from "express";
import helmet from "helmet";
import cors from "cors";
import rateLimit from "express-rate-limit";
import morgan from "morgan";
import swaggerUi from "swagger-ui-express";
import { env } from "./config/env.js";
import { authRoutes } from "./routes/authRoutes.js";
import { operationsRoutes } from "./routes/operationsRoutes.js";
import { dailyReportRoutes } from "./routes/dailyReportRoutes.js";
import { payrollRoutes } from "./routes/payrollRoutes.js";
import { fail, ok } from "./utils/http.js";

export function createApp() {
  const app = express();
  app.disable("x-powered-by");
  app.use(helmet());
  app.use(cors({ origin: env.frontendOrigin === "*" ? true : env.frontendOrigin.split(","), credentials: true }));
  app.use(express.json({ limit: "1mb" }));
  app.use(express.urlencoded({ extended: false, limit: "1mb" }));
  app.use(morgan(env.nodeEnv === "production" ? "combined" : "dev"));
  app.use("/api", rateLimit({ windowMs: 15 * 60 * 1000, limit: 300, standardHeaders: "draft-7", legacyHeaders: false }));

  app.get("/health", (_req, res) => ok(res, { status: "ok", service: "TTB OpsDesk API", timestamp: new Date().toISOString() }));
  app.use("/docs", swaggerUi.serve, swaggerUi.setup({
    openapi: "3.0.0",
    info: { title: "TTB OpsDesk API", version: "1.0.0" },
    servers: [{ url: "/api" }],
    paths: {
      "/auth/login": { post: { summary: "Login and return access/refresh tokens", responses: { 200: { description: "Authenticated" } } } },
      "/auth/register": { post: { summary: "Submit account registration", responses: { 201: { description: "Pending approval" } } } },
      "/auth/bootstrap/ceo": { post: { summary: "Create the first CEO account using the one-time setup key", responses: { 201: { description: "CEO created" } } } },
      "/auth/users/admins": { post: { summary: "CEO-only creation of an operations administrator", security: [{ bearerAuth: [] }], responses: { 201: { description: "Admin created" } } } },
      "/attendance/check-in": { post: { summary: "Check in with GPS", security: [{ bearerAuth: [] }] } },
      "/attendance/check-out": { post: { summary: "Check out with GPS", security: [{ bearerAuth: [] }] } },
      "/dashboard/employee": { get: { summary: "Get the authenticated employee's dashboard data", security: [{ bearerAuth: [] }] } },
      "/leave": { get: { summary: "List leave applications" }, post: { summary: "Create leave application" } },
      "/inventory": { get: { summary: "List inventory" }, post: { summary: "Create inventory item" } },
      "/daily-reports": {
        get: { summary: "List reports visible to the authenticated user", security: [{ bearerAuth: [] }] },
        post: { summary: "Submit a daily work report", security: [{ bearerAuth: [] }] },
      },
      "/daily-reports/{id}": {
        patch: { summary: "Edit an eligible report or apply an approved correction", security: [{ bearerAuth: [] }] },
      },
      "/daily-reports/{id}/decision": {
        post: { summary: "Approve/reject a report or record a CEO override", security: [{ bearerAuth: [] }] },
      },
      "/daily-reports/{id}/attachments": {
        post: { summary: "Upload report images or PDF attachments", security: [{ bearerAuth: [] }] },
      },
      "/daily-reports/{id}/correction-requests": {
        post: { summary: "Request changes to an approved report", security: [{ bearerAuth: [] }] },
      },
      "/payroll/employees": {
        get: { summary: "List employee salaries for CEO payroll management", security: [{ bearerAuth: [] }] },
      },
      "/payroll/employees/{employeeId}/salary-history": {
        get: { summary: "List an employee's salary history", security: [{ bearerAuth: [] }] },
      },
      "/payroll/salaries": {
        post: { summary: "Create a dated salary history record", security: [{ bearerAuth: [] }] },
      },
      "/payroll": {
        get: { summary: "Get payroll records for a month", security: [{ bearerAuth: [] }] },
      },
      "/payroll/calculate": {
        post: { summary: "Calculate and persist monthly payroll", security: [{ bearerAuth: [] }] },
      },
      "/payroll/attendance/half-day": {
        post: { summary: "Authorize a verified employee half-day for payroll", security: [{ bearerAuth: [] }] },
      },
      "/payroll/{payrollId}/approve": {
        post: { summary: "Approve a pending payroll record", security: [{ bearerAuth: [] }] },
      },
      "/payroll/{payrollId}/adjustments": {
        post: { summary: "Record an audited adjustment on approved payroll", security: [{ bearerAuth: [] }] },
      },
      "/payroll/{payrollId}/slip": {
        post: { summary: "Upload an approved salary slip to Cloudinary", security: [{ bearerAuth: [] }] },
      },
      "/payroll/annual": {
        get: { summary: "Get the annual attendance and payroll report", security: [{ bearerAuth: [] }] },
      },
      "/payroll/holidays": {
        get: { summary: "Get the categorized company holiday calendar", security: [{ bearerAuth: [] }] },
        post: { summary: "Update company and gazetted holiday dates", security: [{ bearerAuth: [] }] },
      },
    },
    components: { securitySchemes: { bearerAuth: { type: "http", scheme: "bearer", bearerFormat: "JWT" } } },
  }));

  app.use("/api/auth", authRoutes);
  app.use("/api/daily-reports", dailyReportRoutes);
  app.use("/api/payroll", payrollRoutes);
  app.use("/api", operationsRoutes);
  app.use((_req, res) => fail(res, 404, "Route not found", "NOT_FOUND"));
  app.use((error: unknown, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
    if (typeof error === "object" && error !== null && "code" in error && error.code === 11000) {
      return fail(res, 409, "An account or record with those details already exists", "CONFLICT");
    }
    const message = error instanceof Error ? error.message : "Unexpected server error";
    if (env.nodeEnv !== "production") console.error(error);
    return fail(res, 500, env.nodeEnv === "production" ? "Unexpected server error" : message, "INTERNAL_ERROR");
  });
  return app;
}
