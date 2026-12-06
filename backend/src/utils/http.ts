import type { Response } from "express";

export function ok<T>(res: Response, data: T, status = 200) {
  return res.status(status).json({ success: true, data });
}

export function fail(res: Response, status: number, message: string, code = "REQUEST_FAILED") {
  return res.status(status).json({ success: false, error: { code, message } });
}
