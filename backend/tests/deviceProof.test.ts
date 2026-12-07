import { generateKeyPairSync, sign } from "node:crypto";
import { describe, expect, it } from "vitest";
import { parseDevicePublicKey, verifyDeviceProof } from "../src/services/deviceProof.js";

describe("P-256 device proof", () => {
  it("verifies DER signatures and SPKI keys in the shared Android/iOS format", () => {
    const { publicKey, privateKey } = generateKeyPairSync("ec", {
      namedCurve: "prime256v1",
    });
    const encodedKey = publicKey
      .export({ format: "der", type: "spki" })
      .toString("base64");
    const challenge = "single-use-server-challenge";
    const signature = sign("sha256", Buffer.from(challenge), privateKey).toString("base64");

    expect(parseDevicePublicKey(encodedKey)).not.toBeNull();
    expect(verifyDeviceProof(encodedKey, challenge, signature)).toBe(true);
    expect(verifyDeviceProof(encodedKey, `${challenge}-changed`, signature)).toBe(false);
    expect(verifyDeviceProof(encodedKey, challenge, `${signature}invalid`)).toBe(false);
  });

  it("rejects malformed or non-EC public keys", () => {
    const { publicKey } = generateKeyPairSync("rsa", {
      modulusLength: 2048,
    });
    const encodedKey = publicKey
      .export({ format: "der", type: "spki" })
      .toString("base64");

    expect(parseDevicePublicKey("not-a-key")).toBeNull();
    expect(parseDevicePublicKey(encodedKey)).toBeNull();
  });
});
