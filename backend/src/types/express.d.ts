import type { Types } from "mongoose";

declare global {
  namespace Express {
    interface Request {
      auth?: {
        userId: Types.ObjectId;
        role: string;
        deviceId?: Types.ObjectId;
        authorities: string[];
      };
    }
  }
}
