import { describe, expect, it } from "vitest";
import {
  canAddCEODevice,
  canDecideDeviceRequest,
  deviceRequestType,
  isAcceptableWebPasskey,
} from "../src/services/devicePolicy.js";

describe("CEO device policy", () => {
  it("allows a different active CEO device to decide its own pending device", () => {
    expect(canDecideDeviceRequest({
      actorUserId: "ceo-1",
      actorRole: "CEO Super Admin",
      actorDeviceId: "approved-device",
      targetUserId: "ceo-1",
      targetRole: "CEO Super Admin",
      targetDeviceId: "pending-device",
    })).toBe(true);
  });

  it("rejects CEO self-approval from the pending device or a non-CEO account", () => {
    const request = {
      actorUserId: "ceo-1",
      actorRole: "CEO Super Admin",
      actorDeviceId: "pending-device",
      targetUserId: "ceo-1",
      targetRole: "CEO Super Admin",
      targetDeviceId: "pending-device",
    };
    expect(canDecideDeviceRequest(request)).toBe(false);
    expect(canDecideDeviceRequest({
      ...request,
      actorRole: "GM Admin",
      actorDeviceId: "gm-device",
    })).toBe(false);
  });

  it("lets the Director keep signing in after several devices are already active", () => {
    expect(canAddCEODevice(4)).toBe(true);
    expect(canAddCEODevice(5)).toBe(true);
    expect(canAddCEODevice(12)).toBe(true);
  });

  it("accepts a verified browser passkey even when the phone backs it up", () => {
    expect(isAcceptableWebPasskey(true)).toBe(true);
    expect(isAcceptableWebPasskey(false)).toBe(false);
    expect(isAcceptableWebPasskey(undefined)).toBe(false);
  });

  it("marks CEO enrollments as additional while other roles retain replacement rules", () => {
    expect(deviceRequestType({
      targetRole: "CEO Super Admin",
      activeDeviceCount: 2,
      hasPreviousDevice: false,
    })).toBe("Additional");
    expect(deviceRequestType({
      targetRole: "Employee",
      activeDeviceCount: 1,
      hasPreviousDevice: true,
    })).toBe("Replacement");
  });
});
