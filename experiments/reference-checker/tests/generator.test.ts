import { describe, expect, it } from "vitest";
import fc from "fast-check";
import { checkTypes } from "../src/types.ts";
import { programArbitrary } from "../src/generator.ts";

describe("generator", () => {
    it("produces only well-typed programs when sampling random programs", () => {
        fc.assert(
            fc.property(programArbitrary, ({ program, source }) => {
                const result = checkTypes(program);
                if (!result.ok) {
                    throw new Error(`ill-typed program at line ${result.line}: ${result.message}\n${source}`);
                }
            }),
            { numRuns: 2000 },
        );

        expect(true).toBe(true);
    });
});
