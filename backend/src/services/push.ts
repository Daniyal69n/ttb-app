import { cert, getApps, initializeApp } from "firebase-admin/app";
import { getMessaging } from "firebase-admin/messaging";
import { env } from "../config/env.js";
import { User } from "../models/core.js";

let ready = false;

function messaging() {
  if (ready) return getMessaging();
  if (!env.firebaseServiceAccountJson) return null;
  if (getApps().length === 0) {
    const account = JSON.parse(env.firebaseServiceAccountJson) as {
      project_id?: string;
      client_email?: string;
      private_key?: string;
    };
    if (!account.project_id || !account.client_email || !account.private_key) return null;
    initializeApp({
      credential: cert({
        projectId: account.project_id,
        clientEmail: account.client_email,
        privateKey: account.private_key.replace(/\\n/g, "\n"),
      }),
    });
  }
  ready = true;
  return getMessaging();
}

export async function deliverPush(notification: {
  _id?: unknown;
  recipient?: unknown;
  type?: string;
  title?: string;
  message?: string;
}) {
  try {
    const client = messaging();
    const recipient = notification.recipient;
    if (!client || !recipient) return;
    const user = await User.findById(recipient).select("fcmTokens");
    const tokens = (user?.fcmTokens ?? []).filter((token: string) => token.length > 0);
    if (tokens.length === 0) return;
    const result = await client.sendEachForMulticast({
      tokens,
      notification: {
        title: notification.title || "TTB OpsDesk",
        body: notification.message || "",
      },
      data: {
        notificationId: String(notification._id ?? ""),
        type: notification.type || "GENERAL",
      },
      android: { priority: "high" },
    });
    const stale = result.responses.flatMap((item, index) => {
      const code = item.error?.code ?? "";
      return code.includes("registration-token-not-registered") || code.includes("invalid-registration-token")
        ? [tokens[index]]
        : [];
    });
    if (stale.length > 0) {
      await User.updateOne({ _id: recipient }, { $pull: { fcmTokens: { $in: stale } } });
    }
  } catch {
    // A push failure must not undo the in-app notification record.
  }
}
