import { setServers } from "node:dns";
import mongoose from "mongoose";
import { env } from "./env.js";

export async function connectDatabase(): Promise<void> {
  mongoose.set("strictQuery", true);
  if (env.mongoDnsServers.length > 0) setServers(env.mongoDnsServers);
  await mongoose.connect(env.mongoUri);
}
