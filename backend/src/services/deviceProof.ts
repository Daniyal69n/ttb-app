import { createPublicKey, verify as verifySignature, type KeyObject } from "node:crypto";

export function parseDevicePublicKey(value: string): KeyObject | null {
  try {
    const key = createPublicKey({
      key: Buffer.from(value, "base64"),
      format: "der",
      type: "spki",
    });
    if (
      key.asymmetricKeyType !== "ec" ||
      key.asymmetricKeyDetails?.namedCurve !== "prime256v1"
    ) {
      return null;
    }
    return key;
  } catch {
    return null;
  }
}

export function verifyDeviceProof(
  publicKey: string,
  challenge: string,
  signature: string,
): boolean {
  const key = parseDevicePublicKey(publicKey);
  if (!key || !/^[A-Za-z0-9+/]+={0,2}$/.test(signature)) return false;
  try {
    return verifySignature(
      "sha256",
      Buffer.from(challenge, "utf8"),
      key,
      Buffer.from(signature, "base64"),
    );
  } catch {
    return false;
  }
}

export const parseAndroidDevicePublicKey = parseDevicePublicKey;
export const verifyAndroidDeviceProof = verifyDeviceProof;
