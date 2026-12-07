import { describe, expect, it } from "vitest";
import { pakistanDateKey } from "../src/utils/date.js";

describe("Pakistan-local date keys", () => {
  it("advances the UTC date after Pakistan local midnight", () => {
    expect(pakistanDateKey(new Date("2026-03-01T20:00:00.000Z"))).toBe(
      "2026-03-02",
    );
  });
});
