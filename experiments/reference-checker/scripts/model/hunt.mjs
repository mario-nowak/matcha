// Grows random programs along the border of what the model checker accepts, and runs them. Stops at the first hole.
// Usage: node scripts/model/hunt.mjs [seed] [seconds] [folder with the sources of another checker]
import fc from "fast-check";
import { createCoreProgramArbitrary } from "../../src/model/generator.ts";
import { interpret } from "../../src/interpreter.ts";
import { parseProgram } from "../../src/parser.ts";

const [seedText = "1", secondsText = "60", sources = new URL("../../src", import.meta.url).pathname] = process.argv.slice(2);
const { checkProgram } = await import(`${sources}/model/checker.ts`);
const isKept = (source) => checkProgram(parseProgram(source)).accepted;
const until = Date.now() + Number(secondsText) * 1000;
let seed = Number(seedText) * 1000;
let count = 0;
while (Date.now() < until) {
    for (const { source, choices } of fc.sample(createCoreProgramArbitrary(isKept), { numRuns: 50, seed: seed++ })) {
        const program = parseProgram(source);
        count += 1;
        for (let run = 0; run < 16; run += 1) {
            const runChoices = Array.from({ length: 20 }, (_, index) => (run === 0 ? (choices[index] ?? false) : Math.random() < 0.5));
            const [violation] = interpret(program, runChoices).violations;
            if (violation) {
                console.log(`hole after ${count} programs\n${source}\n=> ${violation.message}`);
                process.exit(1);
            }
        }
    }
}
console.log(`no hole in ${count} programs`);
