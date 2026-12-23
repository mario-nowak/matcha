import { describe, expect, it } from "vitest";
import fc from "fast-check";
import { checkProgram } from "../src/checker.ts";
import { interpret } from "../src/interpreter.ts";
import { programArbitrary } from "../src/generator.ts";

declare const process: { env: Record<string, string | undefined> };

const runCount = Number(process.env.FUZZ_RUNS ?? 2000);
// `FUZZ_SEED` repeats one run of `npm run fuzz:parallel`. Without it, fast-check picks a random seed.
const seed = process.env.FUZZ_SEED === undefined ? undefined : Number(process.env.FUZZ_SEED);

describe("checker against interpreter", () => {
    it("finds no run-time violation when running any program the checker accepts", () => {
        fc.assert(
            fc.property(programArbitrary, ({ program, source, choices }) => {
                const verdict = checkProgram(program);
                if (!verdict.accepted) {
                    return;
                }
                const violations = interpret(program, choices).violations;
                if (violations.length > 0) {
                    throw new Error(`hole: the checker accepts a program that breaks at run time\n${source}\nchoices: ${JSON.stringify(choices)}\n${violations.map((violation) => violation.message).join("\n")}`);
                }
            }),
            { numRuns: runCount, seed },
        );

        expect(true).toBe(true);
    }, runCount * 60); // About 60 ms per program is far above the real cost, also on a loaded machine.
});
