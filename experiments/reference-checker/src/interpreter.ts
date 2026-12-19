import type { Access, Expression, Place, Program, Statement } from "./ast.ts";

export type Violation = { kind: "use-after-free" | "shared-write" | "unique-alias"; line: number; message: string };

export type RunResult = { violations: Violation[]; finalValues: Map<string, number> };

type Cell = { name: string; value: Value; freedStep: number | null; freedLine: number | null };

type Tag = { id: number; kind: "shared" | "unique"; cell: Cell; parent: Tag | null; createdStep: number; line: number };

type Value = { kind: "int"; value: number } | { kind: "reference"; cell: Cell; tag: Tag };

type MemoryAccess = { step: number; cell: Cell; mode: Access; via: Tag | null; line: number };

type ResolvedPlace = { cell: Cell; via: Tag | null };

type StepViolation = Violation & { step: number };

class UseAfterFree extends Error {}

const maxLoopIterations = 6;

// Each `if` and each loop iteration takes the next choice. Missing choices are false.
export function interpret(program: Program, choices: boolean[] = []): RunResult {
    let stepCounter = 0;
    let choiceIndex = 0;
    let nextTagId = 0;
    const cellsByName = new Map<string, Cell>();
    const accesses: MemoryAccess[] = [];
    const tags: Tag[] = [];
    const lastUseStepByTag = new Map<Tag, number>();
    const violations: StepViolation[] = [];

    const takeStep = (): number => ++stepCounter;

    const takeChoice = (): boolean => choices[choiceIndex++] ?? false;

    const recordUse = (tag: Tag, step: number): void => {
        lastUseStepByTag.set(tag, step);
    };

    const recordAccess = (place: ResolvedPlace, mode: Access, line: number): void => {
        const step = takeStep();
        accesses.push({ step, cell: place.cell, mode, via: place.via, line });
        // Accessing memory through a tag is a use of that tag. Without this, the final write of `r.* = 1`
        // happens one step after `r` is followed and would fall outside the interval of a shared `r`.
        if (place.via) {
            recordUse(place.via, step);
        }
    };

    const findCell = (name: string): Cell => {
        const cell = cellsByName.get(name);
        if (!cell) {
            throw new Error(`unknown name '${name}'`);
        }

        return cell;
    };

    const followReference = (value: Value, line: number): ResolvedPlace => {
        if (value.kind !== "reference") {
            throw new Error(`line ${line}: cannot follow an int`);
        }
        const step = takeStep();
        if (value.cell.freedStep !== null) {
            violations.push({
                kind: "use-after-free",
                line,
                step,
                message: `line ${line}: follows a reference to '${value.cell.name}', which was freed at the end of the block on line ${value.cell.freedLine}`,
            });
            throw new UseAfterFree();
        }
        recordUse(value.tag, step);

        return { cell: value.cell, via: value.tag };
    };

    const resolvePlace = (place: Place, mode: Access, line: number): ResolvedPlace => {
        if (place.kind === "name") {
            return { cell: findCell(place.name), via: null };
        }
        const inner = resolvePlace(place.of, mode, line);
        recordAccess(inner, mode, line);

        return followReference(inner.cell.value, line);
    };

    const createReference = (access: Access, place: Place, line: number): Value => {
        const resolved = resolvePlace(place, access, line);
        recordAccess(resolved, access, line);
        const tag: Tag = {
            id: nextTagId++,
            kind: access === "read" ? "shared" : "unique",
            cell: resolved.cell,
            parent: resolved.via,
            createdStep: takeStep(),
            line,
        };
        tags.push(tag);

        return { kind: "reference", cell: resolved.cell, tag };
    };

    const evaluate = (expression: Expression, line: number): Value => {
        switch (expression.kind) {
            case "literal":
                return { kind: "int", value: expression.value };
            case "add": {
                const left = evaluate(expression.left, line);
                const right = evaluate(expression.right, line);
                if (left.kind !== "int" || right.kind !== "int") {
                    throw new Error(`line ${line}: '+' needs two ints`);
                }

                return { kind: "int", value: left.value + right.value };
            }
            case "place": {
                const resolved = resolvePlace(expression.place, "read", line);
                recordAccess(resolved, "read", line);

                return resolved.cell.value;
            }
            case "borrow":
                return createReference(expression.access, expression.place, line);
        }
    };

    const execute = (statements: Statement[]): void => {
        for (const statement of statements) {
            switch (statement.kind) {
                case "declare": {
                    const value = evaluate(statement.value, statement.line);
                    cellsByName.set(statement.name, { name: statement.name, value, freedStep: null, freedLine: null });
                    break;
                }
                case "assign": {
                    const value = evaluate(statement.value, statement.line);
                    const target = resolvePlace(statement.target, "write", statement.line);
                    recordAccess(target, "write", statement.line);
                    target.cell.value = value;
                    break;
                }
                case "block":
                    executeBlock(statement.body, statement.endLine);
                    break;
                case "if":
                    if (takeChoice()) {
                        executeBlock(statement.then, statement.thenEndLine);
                    } else if (statement.otherwise) {
                        executeBlock(statement.otherwise, statement.otherwiseEndLine);
                    }
                    break;
                case "while":
                    for (let iteration = 0; iteration < maxLoopIterations && takeChoice(); iteration++) {
                        executeBlock(statement.body, statement.endLine);
                    }
                    break;
            }
        }
    };

    const executeBlock = (body: Statement[], endLine: number): void => {
        execute(body);
        const freedStep = takeStep();
        for (const inner of body) {
            if (inner.kind === "declare") {
                const cell = findCell(inner.name);
                cell.freedStep = freedStep;
                cell.freedLine = endLine;
            }
        }
    };

    try {
        execute(program.body);
    } catch (error) {
        if (!(error instanceof UseAfterFree)) {
            throw error;
        }
    }

    violations.push(...findIntervalViolations(tags, lastUseStepByTag, accesses));
    violations.sort((left, right) => left.step - right.step);

    return {
        violations: violations.map(({ kind, line, message }) => ({ kind, line, message })),
        finalValues: collectFinalValues(program, cellsByName),
    };
}

function findIntervalViolations(tags: Tag[], lastUseStepByTag: Map<Tag, number>, accesses: MemoryAccess[]): StepViolation[] {
    const violations: StepViolation[] = [];
    const reportedKeys = new Set<string>();
    const report = (violation: StepViolation): void => {
        const key = `${violation.kind}@${violation.step}`;
        if (!reportedKeys.has(key)) {
            reportedKeys.add(key);
            violations.push(violation);
        }
    };

    for (const tag of tags) {
        const lastUseStep = lastUseStepByTag.get(tag);
        if (lastUseStep === undefined) {
            continue;
        }
        for (const access of accesses) {
            if (access.cell !== tag.cell || access.step <= tag.createdStep || access.step > lastUseStep) {
                continue;
            }
            const tagDescription = `${tag.kind === "shared" ? "read" : "write"} reference to '${tag.cell.name}' from line ${tag.line}`;
            if (tag.kind === "shared" && access.mode === "write") {
                report({
                    kind: "shared-write",
                    line: access.line,
                    step: access.step,
                    message: `line ${access.line}: writes '${tag.cell.name}' while the ${tagDescription} is still used`,
                });
            }
            if (tag.kind === "unique" && !isSelfOrDescendant(access.via, tag)) {
                report({
                    kind: "unique-alias",
                    line: access.line,
                    step: access.step,
                    message: `line ${access.line}: ${access.mode}s '${tag.cell.name}' around the ${tagDescription} while it is still used`,
                });
            }
        }
    }

    return violations;
}

function isSelfOrDescendant(candidate: Tag | null, ancestor: Tag): boolean {
    for (let current = candidate; current; current = current.parent) {
        if (current === ancestor) {
            return true;
        }
    }

    return false;
}

function collectFinalValues(program: Program, cellsByName: Map<string, Cell>): Map<string, number> {
    const finalValues = new Map<string, number>();
    for (const statement of program.body) {
        const cell = statement.kind === "declare" ? cellsByName.get(statement.name) : undefined;
        if (cell && cell.value.kind === "int") {
            finalValues.set(cell.name, cell.value.value);
        }
    }

    return finalValues;
}
