export const CEO_DEVICE_LIMIT = 5;

/** Phone browsers often create a verified passkey that is synced or backed up. */
export function isAcceptableWebPasskey(userVerified: boolean | undefined) {
  return userVerified === true;
}

export function canAddCEODevice(activeDeviceCount: number): boolean {
  return Number.isInteger(activeDeviceCount) &&
    activeDeviceCount >= 0 &&
    activeDeviceCount < CEO_DEVICE_LIMIT;
}

export function canDecideDeviceRequest(input: {
  actorUserId: string;
  actorRole: string;
  actorDeviceId: string;
  actorAuthorities?: string[];
  targetUserId: string;
  targetRole: string;
  targetDeviceId: string;
}): boolean {
  const isSameUser = input.actorUserId === input.targetUserId;
  const canBindDevices = Boolean(input.actorAuthorities?.includes("deviceBinding"));
  if (input.targetRole === "CEO Super Admin") {
    return (
      input.actorRole === "CEO Super Admin" &&
      isSameUser &&
      input.actorDeviceId !== input.targetDeviceId
    );
  }
  if (isSameUser) return false;
  if (input.targetRole === "GM Admin") {
    return input.actorRole === "CEO Super Admin";
  }
  return input.actorRole === "CEO Super Admin" || canBindDevices;
}

export function deviceRequestType(input: {
  targetRole: string;
  activeDeviceCount: number;
  hasPreviousDevice: boolean;
}): "Initial" | "Additional" | "Replacement" {
  if (input.targetRole === "CEO Super Admin") {
    return input.activeDeviceCount > 0 ? "Additional" : "Initial";
  }
  return input.hasPreviousDevice ? "Replacement" : "Initial";
}
