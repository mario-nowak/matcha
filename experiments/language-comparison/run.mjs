// Runs every version of every example, and writes the verdicts to results.json.
// Usage: node run.mjs [path to the mojo program]. Needs Node 24 and rustc. Without mojo, its old verdicts stay.
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { checkProgram } from "../reference-checker/src/checker.ts";
import { parseProgram } from "../reference-checker/src/parser.ts";

const here = import.meta.dirname;
const mojo = process.argv[2];
const work = mkdtempSync(join(tmpdir(), "comparison-"));
const library = join(work, "libbumpalo.rlib");
execFileSync("rustc", ["--edition", "2021", "--crate-type", "rlib", "--crate-name", "bumpalo", "-A", "warnings", "-o", library, join(here, "support/bumpalo.rs")]);

const run = (command, commandArguments) => {
    const { status, stdout, stderr } = spawnSync(command, commandArguments, { encoding: "utf8" });

    return { ok: status === 0, output: stdout.trim(), errors: stderr };
};
const checkMatcha = (path) => {
    const verdict = checkProgram(parseProgram(readFileSync(path, "utf8")));

    return verdict.accepted ? { accepted: true } : { accepted: false, message: `${verdict.law}: ${verdict.message}` };
};
const checkRust = (path) => {
    const program = join(work, "program");
    const compiled = run("rustc", ["--edition", "2021", "-A", "warnings", "--extern", `bumpalo=${library}`, "-o", program, path]);
    if (!compiled.ok) {
        const [, message = ""] = compiled.errors.match(/^(error.*)$/m) ?? [];

        return { accepted: false, message, line: Number(compiled.errors.match(/--> .*?:(\d+):/)?.[1]), errorCount: (compiled.errors.match(/^error\[/gm) ?? []).length };
    }

    return { accepted: true, output: run(program, []).output };
};
const checkMojo = (path) => {
    const { ok, output, errors } = run(mojo, ["run", "-I", join(here, "support"), path]);
    const [, line, message] = `${errors}\n${output}`.match(/mojo:(\d+):\d+: error: (.*)$/m) ?? [];

    return ok ? { accepted: true, output } : { accepted: false, message: `error: ${message}`, line: Number(line) };
};

const resultsPath = join(here, "results.json");
const results = existsSync(resultsPath) ? JSON.parse(readFileSync(resultsPath, "utf8")) : {};
for (const group of ["snippets", "programs"]) {
    for (const name of readdirSync(join(here, group)).sort()) {
        const folder = join(here, group, name);
        const entry = { ...results[name] };
        for (const file of readdirSync(folder)) {
            const [check, isPossible] = file.startsWith("check") ? [checkMatcha, true] : file.endsWith(".rs") ? [checkRust, true] : file.endsWith(".mojo") ? [checkMojo, Boolean(mojo)] : [null, false];
            if (isPossible) {
                entry[file] = check(join(folder, file));
            }
        }
        results[name] = entry;
        console.log(name.padEnd(36), Object.entries(entry).map(([file, { accepted }]) => `${file}: ${accepted ? "ok" : "error"}`).join("  "));
    }
}
writeFileSync(resultsPath, `${JSON.stringify(results, null, 2)}\n`);
