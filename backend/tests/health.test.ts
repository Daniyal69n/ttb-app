import { generateKeyPairSync } from "node:crypto";
import { describe, expect, it, vi } from "vitest";
import request from "supertest";
import { createApp } from "../src/app.js";
import { DeviceChallenge } from "../src/models/core.js";
import { isCurrentAuthVersion } from "../src/services/authService.js";

describe("TTB OpsDesk API", () => {
  it("returns a healthy status", async () => {
    const response = await request(createApp()).get("/health");
    expect(response.status).toBe(200);
    expect(response.body.success).toBe(true);
    expect(response.body.data.status).toBe("ok");
  });

  describe("authentication version checks", () => {
    it("accepts current and legacy version-zero tokens but rejects revoked tokens", () => {
      expect(isCurrentAuthVersion(4, 4)).toBe(true);
      expect(isCurrentAuthVersion(undefined, undefined)).toBe(true);
      expect(isCurrentAuthVersion(3, 4)).toBe(false);
      expect(isCurrentAuthVersion(undefined, 1)).toBe(false);
    });
  });

  it("returns a consistent not-found response", async () => {
    const response = await request(createApp()).get("/api/not-a-route");
    expect(response.status).toBe(404);
    expect(response.body.success).toBe(false);
  });

  it("mounts the device challenge route under auth", async () => {
    const response = await request(createApp())
      .post("/api/auth/device/challenge")
      .send({});

    expect(response.status).toBe(400);
    expect(response.body.error.code).toBe("VALIDATION_ERROR");
  });

  it("creates an iOS P-256 challenge using the shared public-key contract", async () => {
    const { publicKey } = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
    const encodedKey = publicKey.export({ format: "der", type: "spki" }).toString("base64");
    const createChallenge = vi.spyOn(DeviceChallenge, "create").mockImplementation(
      async (data) => new DeviceChallenge(data),
    );

    const response = await request(createApp())
      .post("/api/auth/device/challenge")
      .send({ publicKey: encodedKey, platform: "ios" });

    expect(response.status).toBe(200);
    expect(response.body.data.challengeId).toMatch(
      /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i,
    );
    expect(response.body.data.challenge).toMatch(/^[a-f0-9]{64}$/);
    expect(createChallenge).toHaveBeenCalledWith(
      expect.objectContaining({ publicKey: encodedKey, platform: "ios" }),
    );
    createChallenge.mockRestore();
  });

  it("rejects unsupported device platforms", async () => {
    const response = await request(createApp())
      .post("/api/auth/device/challenge")
      .send({ publicKey: "a".repeat(90), platform: "web" });

    expect(response.status).toBe(400);
    expect(response.body.error.code).toBe("VALIDATION_ERROR");
  });

  it("mounts API routes used by the active Flutter workflows", async () => {
    const app = createApp();
    const responses = await Promise.all([
      request(app).get("/api/attendance/today"),
      request(app).get("/api/leave/overview?year=2026"),
      request(app).patch("/api/auth/profile").send({}),
      request(app).get("/api/daily-reports"),
      request(app).get("/api/dashboard/employee?year=2026"),
      request(app).get("/api/expenses"),
      request(app).get("/api/notifications"),
    ]);

    for (const response of responses) {
      expect(response.status).toBe(401);
      expect(response.body.error.code).toBe("UNAUTHORIZED");
    }
  });

  it("does not allow public administrator provisioning", async () => {
    const response = await request(createApp())
      .post("/api/auth/users/admins")
      .send({
        fullName: "Unauthenticated",
        email: "attacker@example.test",
        phone: "03001234567",
        cnic: "1234512345671",
        password: "a-very-long-password",
        role: "CEO Super Admin",
      });
    expect(response.status).toBe(401);
    expect(response.body.error.code).toBe("UNAUTHORIZED");
  });

  it("does not allow public account listing or editing", async () => {
    const app = createApp();
    const listResponse = await request(app).get("/api/auth/users");
    const editResponse = await request(app)
      .patch("/api/auth/users/507f1f77bcf86cd799439011")
      .send({ fullName: "Changed Name", reason: "Test change" });

    expect(listResponse.status).toBe(401);
    expect(listResponse.body.error.code).toBe("UNAUTHORIZED");
    expect(editResponse.status).toBe(401);
    expect(editResponse.body.error.code).toBe("UNAUTHORIZED");
  });

  it("requires authentication for daily work reports", async () => {
    const app = createApp();
    const listResponse = await request(app).get("/api/daily-reports");
    const createResponse = await request(app)
      .post("/api/daily-reports")
      .send({ reportDate: "2026-03-01" });

    expect(listResponse.status).toBe(401);
    expect(listResponse.body.error.code).toBe("UNAUTHORIZED");
    expect(createResponse.status).toBe(401);
    expect(createResponse.body.error.code).toBe("UNAUTHORIZED");
  });

  it("rejects privileged role fields on public employee registration", async () => {
    const response = await request(createApp())
      .post("/api/auth/register")
      .send({
        fullName: "Role Escalation Test",
        email: "role-escalation@example.test",
        phone: "03001234567",
        cnic: "1234512345671",
        password: "a-very-long-password",
        confirmPassword: "a-very-long-password",
        role: "CEO Super Admin",
      });
    expect(response.status).toBe(400);
    expect(response.body.error.code).toBe("VALIDATION_ERROR");
  });
});
