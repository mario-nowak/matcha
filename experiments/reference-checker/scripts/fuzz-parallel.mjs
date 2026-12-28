// Runs the differential fuzz test in several processes at once, each with its own seed.
// Usage: node scripts/fuzz-parallel.mjs [--runs N] [--workers N]
import { spawn } from "node:child_process";
import { randomInt } from "node:crypto";
import { availableParallelism } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

const projectFolder = join(dirname(fileURLToPath(import.meta.url)), "..");
const vitestEntry = join(projectFolder, "node_modules", "vitest", "vitest.mjs");

const usage = `Usage: npm run fuzz:parallel -- [--runs N] [--workers N]

  -n, --runs N      Total number of generated programs. Default: FUZZ_RUNS, else 1000000.
  -j, --workers N   Number of processes. Default: the number of CPU cores (${availableParallelism()}).

FUZZ_SLICES and FUZZ_ARENAS go to every process unchanged.`;

const readPositiveInteger = (value, name) => {
    const number = Number(value);
    if (!Number.isInteger(number) || number < 1) {
        console.error(`${name} must be a positive integer, not "${value}".\n\n${usage}`);
        process.exit(2);
    }

    return number;
};

const formatCount = (count) => count.toLocaleString("en-US");

const formatDuration = (milliseconds) => {
    const seconds = Math.round(milliseconds / 1000);
    const minutes = Math.floor(seconds / 60);

    return minutes === 0 ? `${seconds}s` : `${minutes}m ${String(seconds % 60).padStart(2, "0")}s`;
};

const parseOptions = () => {
    let parsed;
    try {
        parsed = parseArgs({
            options: {
                runs: { type: "string", short: "n" },
                workers: { type: "string", short: "j" },
                help: { type: "boolean", short: "h" },
            },
        });
    } catch (error) {
        console.error(`${error.message}\n\n${usage}`);
        process.exit(2);
    }
    if (parsed.values.help) {
        console.log(usage);
        process.exit(0);
    }
    const total = readPositiveInteger(parsed.values.runs ?? process.env.FUZZ_RUNS ?? 1_000_000, "--runs");
    const workerCount = Math.min(total, readPositiveInteger(parsed.values.workers ?? availableParallelism(), "--workers"));

    return { total, workerCount };
};

// The first `total % workerCount` workers run one program more, so the counts add up to `total`.
const splitRuns = (total, workerCount) => {
    const base = Math.floor(total / workerCount);

    return Array.from({ length: workerCount }, (_, index) => base + (index < total % workerCount ? 1 : 0));
};

// The settings that change which programs the generator makes. A reproduction needs the same values.
const describeGeneratorSettings = () =>
    ["FUZZ_SLICES", "FUZZ_ARENAS"]
        .filter((name) => process.env[name] !== undefined)
        .map((name) => `${name}=${process.env[name]}`);

const buildReproduceCommand = (worker) => [`FUZZ_SEED=${worker.seed}`, `FUZZ_RUNS=${worker.runs}`, ...describeGeneratorSettings(), "npm run fuzz"].join(" ");

// Takes the fast-check report out of the vitest output: the seed line, the shrink count and the error of the shrunk
// counterexample, which holds the program source and the choices. The counterexample as JSON is left out, because it is long.
const extractFailure = (output) => {
    const lines = output.split("\n");
    const summary = lines.filter((line) => /^(Error: )?Property failed after|^\{ seed: |^Shrunk /.test(line)).map((line) => line.replace(/^Error: /, ""));
    const causeIndex = lines.findIndex((line) => line.startsWith("Caused by: "));
    if (summary.length === 0 || causeIndex === -1) {
        return null;
    }
    const cause = [];
    for (const line of lines.slice(causeIndex)) {
        if (/^\s*❯ /.test(line)) {
            break;
        }
        cause.push(line);
    }
    cause[0] = (cause[0] ?? "").replace(/^Caused by: (Error: )?/, "");

    return [...summary, "", ...cause].join("\n").trimEnd();
};

const runWorkers = ({ total, workerCount }) => {
    const settings = describeGeneratorSettings();
    const runCounts = splitRuns(total, workerCount);
    console.log(`Running ${formatCount(total)} programs in ${workerCount} processes (${formatCount(runCounts[0])} each)${settings.length > 0 ? ` with ${settings.join(" ")}` : ""}.`);

    const startTime = Date.now();
    const workers = runCounts.map((runs, index) => ({ index, runs, seed: randomInt(0, 2 ** 31), child: null, output: "", done: false }));
    let finishedCount = 0;
    let stopping = false;

    // Each worker is the leader of its own process group, so that one signal also stops the vitest pool processes it starts.
    const stopWorker = (worker) => {
        if (worker.done || worker.child === null) {
            return;
        }
        try {
            process.kill(-worker.child.pid, "SIGTERM");
        } catch {
            // The process group has ended already.
        }
    };

    const stopAll = (exitCode) => {
        stopping = true;
        for (const worker of workers) {
            stopWorker(worker);
        }
        process.exit(exitCode);
    };

    process.on("SIGINT", () => {
        console.log("\nInterrupted. Stopping all workers.");
        stopAll(130);
    });
    process.on("SIGTERM", () => stopAll(143));

    for (const worker of workers) {
        const child = spawn(process.execPath, [vitestEntry, "run", "tests/differential.test.ts", "--testTimeout=0"], {
            cwd: projectFolder,
            env: { ...process.env, FUZZ_RUNS: String(worker.runs), FUZZ_SEED: String(worker.seed), FORCE_COLOR: "0", NO_COLOR: "1" },
            detached: true,
            stdio: ["ignore", "pipe", "pipe"],
        });
        worker.child = child;
        child.stdout.setEncoding("utf8").on("data", (chunk) => (worker.output += chunk));
        child.stderr.setEncoding("utf8").on("data", (chunk) => (worker.output += chunk));
        child.on("error", (error) => {
            worker.output += `\n${error.stack ?? error.message}`;
        });
        child.on("close", (code, signal) => {
            worker.done = true;
            if (stopping) {
                return;
            }
            finishedCount += 1;
            const elapsed = formatDuration(Date.now() - startTime);
            const label = `[${finishedCount}/${workerCount}] worker ${worker.index + 1}, seed ${worker.seed}`;
            if (code === 0) {
                console.log(`${label}: ${formatCount(worker.runs)} programs passed after ${elapsed}.`);
                if (finishedCount === workerCount) {
                    console.log(`All ${formatCount(total)} programs passed in ${elapsed}.`);
                    process.exit(0);
                }

                return;
            }
            console.log(`${label}: failed after ${elapsed} (${signal === null ? `exit code ${code}` : `signal ${signal}`}). Stopping the other workers.\n`);
            const failure = extractFailure(worker.output);
            console.log(failure ?? `No fast-check report found. The worker output ends with:\n\n${worker.output.split("\n").slice(-60).join("\n")}`);
            console.log(`\nReproduce:\n\n${buildReproduceCommand(worker)}`);
            stopAll(1);
        });
    }
};

runWorkers(parseOptions());
