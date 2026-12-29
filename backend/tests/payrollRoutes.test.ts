import { afterEach, describe, expect, it, vi } from "vitest";
import request from "supertest";
import jwt from "jsonwebtoken";
import { createApp } from "../src/app.js";
import { env } from "../src/config/env.js";
import { RegisteredDevice, User } from "../src/models/core.js";

afterEach(() => vi.restoreAllMocks());

describe("CEO payroll route access", () => {
  it("requires authentication for payroll and holiday endpoints", async () => {
    const app = createApp();
    const responses = await Promise.all([
      request(app).get("/api/payroll/employees"),
      request(app).post("/api/payroll/calculate").send({}),
      request(app).post("/api/payroll/attendance/half-day").send({}),
      request(app).get("/api/payroll/annual?year=2026"),
      request(app).get("/api/payroll/holidays"),
      request(app).post("/api/payroll/holidays").send({}),
      request(app).get("/api/payroll/advances"),
      request(app).post("/api/payroll/advances").send({}),
    ]);

    expect(responses.map((response) => response.status)).toEqual([
      401, 401, 401, 401, 401, 401, 401, 401,
    ]);
  });

  it.each(["Employee", "GM Admin", "Store Keeper", "Tentative Sheet Admin"])(
    "denies %s access to CEO payroll data",
    async (role) => {
      const userId = "507f1f77bcf86cd799439011";
      const deviceId = "507f1f77bcf86cd799439012";
      vi.spyOn(User, "findById").mockReturnValue({
        lean: async () => ({
          _id: userId,
          status: "Approved",
          role,
          authVersion: 1,
        }),
      } as never);
      vi.spyOn(RegisteredDevice, "findOne").mockReturnValue({
        lean: async () => ({ _id: deviceId }),
      } as never);
      const token = jwt.sign(
        { sub: userId, role, deviceId, ver: 1 },
        env.accessSecret,
      );

      const response = await request(createApp())
        .get("/api/payroll/employees")
        .set("Authorization", `Bearer ${token}`);
      const advances = await request(createApp())
        .get("/api/payroll/advances")
        .set("Authorization", `Bearer ${token}`);

      expect(response.status).toBe(403);
      expect(response.body.error.code).toBe("FORBIDDEN");
      expect(advances.status).toBe(403);
      expect(advances.body.error.code).toBe("FORBIDDEN");
    },
  );
});
