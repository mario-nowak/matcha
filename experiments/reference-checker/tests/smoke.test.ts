import { describe, expect, it } from "vitest";
import fc from "fast-check";

describe("test setup", () => {
    it("runs a fast-check property when the suite starts", () => {
        fc.assert(fc.property(fc.integer(), (value) => value + 0 === value));

        expect(true).toBe(true);
    });
});
