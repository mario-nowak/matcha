import { getRootName, type Expression, type Place, type Program, type Statement, type Type } from "./ast.ts";
import { checkTypes, type NameInfo } from "./types.ts";

export type Rule = "type" | "R2" | "R3" | "R4" | "R8" | "R9" | "R10";

export type CheckResult = { accepted: true } | { accepted: false; rule: Rule; line: number; message: string };

type LoanKind = "shared" | "unique";
type Loan = { kind: LoanKind; cell: string };
// A name that currently holds a reference: where it points, the loans it holds, and the holders it was reached through.
type Holder = { target: string; loans: Loan[]; parents: Set<string> };

type Step =
    | { kind: "statement"; statement: Exclude<Statement, { kind: "block" }> }
    | { kind: "free"; names: string[]; line: number };

type ResolvedPlace = { cell: string; via: string | null; holders: string[] };

type PassResult = { result: CheckResult; usesByStep: string[][] };

class Rejection extends Error {
    constructor(
        readonly rule: Rule,
        readonly line: number,
        message: string,
    ) {
        super(message);
    }
}

function flattenStatements(statements: Statement[], steps: Step[]): void {
    for (const statement of statements) {
        if (statement.kind === "block") {
            flattenStatements(statement.body, steps);
            const names = statement.body.flatMap((inner) => (inner.kind === "declare" ? [inner.name] : []));
            steps.push({ kind: "free", names, line: statement.endLine });
        } else {
            steps.push({ kind: "statement", statement });
        }
    }
}

function getAssignedName(step: Step): string | null {
    if (step.kind === "free") {
        return null;
    }
    const statement = step.statement;
    if (statement.kind === "declare") {
        return statement.name;
    }

    return statement.target.kind === "name" ? statement.target.name : null;
}

// The checker runs twice. The first pass only records which values every step reads, in order, including
// values read through references (R6, R7). The second pass checks the rules against those reads.
export function checkProgram(program: Program): CheckResult {
    const typeResult = checkTypes(program);
    if (!typeResult.ok) {
        return { accepted: false, rule: "type", line: typeResult.line, message: typeResult.message };
    }
    const names = typeResult.names;
    const steps: Step[] = [];
    flattenStatements(program.body, steps);
    const assignedNames = steps.map(getAssignedName);
    const recording = runPass(names, steps, assignedNames, null);

    return runPass(names, steps, assignedNames, recording.usesByStep).result;
}

function runPass(names: Map<string, NameInfo>, steps: Step[], assignedNames: (string | null)[], plannedUses: string[][] | null): PassResult {
    const isChecking = plannedUses !== null;
    const usedNames = (plannedUses ?? steps.map(() => [])).map((uses) => new Set(uses));
    const recordedUses: string[][] = steps.map(() => []);
    const holders = new Map<string, Holder>();
    const consumed = new Set<string>();
    let inUse = new Set<string>();
    let line = 0;
    let currentIndex = 0;
    let pendingUses: string[] = [];

    const getInfo = (name: string): NameInfo => names.get(name) as NameInfo;
    const getStepLine = (index: number): number => {
        const step = steps[index] as Step;

        return step.kind === "free" ? step.line : step.statement.line;
    };

    // R6: the current value of a name is in use if a later step reads it before the name is assigned again.
    const findNextUse = (name: string, index: number): number | null => {
        for (let later = index + 1; later < steps.length; later += 1) {
            if ((usedNames[later] as Set<string>).has(name)) {
                return later;
            }
            if (assignedNames[later] === name) {
                return null;
            }
        }

        return null;
    };

    // R7: a holder in use keeps every place it points into in use.
    // `pending` holds the reads that come later within the current statement.
    const computeNamesInUse = (index: number, pending: string[]): Set<string> => {
        const result = new Set<string>(pending);
        for (const name of names.keys()) {
            if (assignedNames[index] !== name && findNextUse(name, index) !== null) {
                result.add(name);
            }
        }
        let changed = true;
        while (changed) {
            changed = false;
            for (const name of [...result]) {
                for (const loan of holders.get(name)?.loans ?? []) {
                    if (!result.has(loan.cell)) {
                        result.add(loan.cell);
                        changed = true;
                    }
                }
            }
        }

        return result;
    };

    const markUse = (name: string): void => {
        (recordedUses[currentIndex] as string[]).push(name);
        if (!isChecking) {
            return;
        }
        const position = pendingUses.indexOf(name);
        if (position >= 0) {
            pendingUses.splice(position, 1);
        }
        inUse = computeNamesInUse(currentIndex, pendingUses);
    };

    const collectAncestors = (name: string): Set<string> => {
        const ancestors = new Set<string>();
        const pending = [...(holders.get(name)?.parents ?? [])];
        while (pending.length > 0) {
            const parent = pending.pop() as string;
            if (!ancestors.has(parent)) {
                ancestors.add(parent);
                pending.push(...(holders.get(parent)?.parents ?? []));
            }
        }

        return ancestors;
    };

    // R8, R9, R12: an access conflicts with a loan on the same cell held by another holder that is in use.
    // The accessing holder and every holder it was reached through are exempt.
    const accessCell = (cell: string, mode: "read" | "write", via: string | null): void => {
        if (!isChecking) {
            return;
        }
        const exempt = via === null ? new Set<string>() : new Set([via, ...collectAncestors(via)]);
        for (const [holderName, holder] of holders) {
            if (!inUse.has(holderName) || exempt.has(holderName)) {
                continue;
            }
            for (const loan of holder.loans) {
                if (loan.cell !== cell) {
                    continue;
                }
                if (loan.kind === "unique") {
                    throw new Rejection("R9", line, `'${cell}' is used while the write reference '${holderName}' into it is still in use`);
                }
                if (mode === "write") {
                    throw new Rejection("R8", line, `'${cell}' is written while the read reference '${holderName}' into it is still in use`);
                }
            }
        }
    };

    const reject = (rule: Rule, message: string): void => {
        if (isChecking) {
            throw new Rejection(rule, line, message);
        }
    };

    const requireNotConsumed = (place: Place): void => {
        const root = getRootName(place);
        if (consumed.has(root)) {
            reject("R4", `'${root}' was moved and is used again`);
        }
    };

    const getPlaceType = (place: Place): Type => {
        if (place.kind === "name") {
            return getInfo(place.name).type;
        }
        const inner = getPlaceType(place.of);
        if (inner.kind !== "reference") {
            throw new Error("internal: dereference of a non-reference");
        }

        return inner.target;
    };

    // R2: every reference on the path to a written place must be a write reference.
    const isWritablePath = (place: Place): boolean => {
        if (place.kind === "name") {
            return true;
        }
        const innerType = getPlaceType(place.of);

        return innerType.kind === "reference" && innerType.access === "write" && isWritablePath(place.of);
    };

    const isWritablePlace = (place: Place): boolean => (place.kind === "name" ? getInfo(place.name).mutable : isWritablePath(place));

    // R13: every reference on the path is accessed with the mode of the final operation.
    // Following a reference reads the value of the name that holds it, so it is a use of that name.
    const resolvePlace = (place: Place, mode: "read" | "write"): ResolvedPlace => {
        if (place.kind === "name") {
            return { cell: place.name, via: null, holders: [] };
        }
        const inner = resolvePlace(place.of, mode);
        markUse(inner.cell);
        accessCell(inner.cell, mode, inner.via);
        const holder = holders.get(inner.cell);
        if (!holder) {
            throw new Error(`internal: '${inner.cell}' holds no reference`);
        }

        return { cell: holder.target, via: inner.cell, holders: [...inner.holders, inner.cell] };
    };

    // Returns the holder data of the value, if the value is a reference.
    const evaluateExpression = (expression: Expression): Holder | null => {
        switch (expression.kind) {
            case "literal":
                return null;
            case "add":
                evaluateExpression(expression.left);
                evaluateExpression(expression.right);
                return null;
            case "place": {
                requireNotConsumed(expression.place);
                const type = getPlaceType(expression.place);
                // R8: a move ends the source, so it counts as a write.
                const isMove = type.kind === "reference" && type.access === "write";
                const mode = isMove ? "write" : "read";
                const resolved = resolvePlace(expression.place, mode);
                markUse(resolved.cell);
                accessCell(resolved.cell, mode, resolved.via);
                if (type.kind !== "reference") {
                    return null;
                }
                const source = holders.get(resolved.cell) as Holder;
                const copy: Holder = { target: source.target, loans: source.loans.map((loan) => ({ ...loan })), parents: new Set(source.parents) };
                if (isMove) {
                    if (expression.place.kind !== "name") {
                        reject("R3", "a write reference cannot be moved out of a place behind a reference");
                    } else if (isChecking) {
                        consumed.add(expression.place.name);
                        holders.delete(expression.place.name);
                    }
                }

                return copy;
            }
            case "borrow": {
                requireNotConsumed(expression.place);
                const mode = expression.access === "write" ? "write" : "read";
                if (mode === "write" && !isWritablePlace(expression.place)) {
                    reject("R2", "a write reference needs a var, or a place behind write references only");
                }
                const resolved = resolvePlace(expression.place, mode);
                accessCell(resolved.cell, mode, resolved.via);
                const kind: LoanKind = mode === "write" ? "unique" : "shared";
                const loans: Loan[] = [{ kind, cell: resolved.cell }, ...resolved.holders.map((cell) => ({ kind, cell }))];

                return { target: resolved.cell, loans, parents: new Set(resolved.holders) };
            }
        }
    };

    const executeStep = (step: Step, index: number): void => {
        if (step.kind === "free") {
            // R1, R10: a place cannot be freed while a reference into it is still in use.
            // The first pass keeps the holders, so that it can still record reads through them.
            if (!isChecking) {
                return;
            }
            for (const freedName of step.names) {
                for (const [holderName, holder] of holders) {
                    if (step.names.includes(holderName) || !inUse.has(holderName) || !holder.loans.some((loan) => loan.cell === freedName)) {
                        continue;
                    }
                    const nextUse = findNextUse(holderName, index);
                    const reportedLine = nextUse === null ? line : getStepLine(nextUse);
                    throw new Rejection("R10", reportedLine, `'${holderName}' points into '${freedName}', which is freed at the end of its block`);
                }
            }
            for (const freedName of step.names) {
                holders.delete(freedName);
                consumed.delete(freedName);
            }

            return;
        }
        const statement = step.statement;
        const value = evaluateExpression(statement.value);
        if (statement.kind === "declare") {
            if (value) {
                holders.set(statement.name, value);
            }

            return;
        }
        const target = statement.target;
        if (target.kind === "name") {
            if (!getInfo(target.name).mutable) {
                reject("R2", `'${target.name}' is a val and cannot be assigned`);
            }
            accessCell(target.name, "write", null);
            // R11: the assignment replaces the arrows of the old value. R4: it also revives a moved name.
            consumed.delete(target.name);
            if (value) {
                holders.set(target.name, value);
            } else {
                holders.delete(target.name);
            }

            return;
        }
        requireNotConsumed(target);
        if (!isWritablePlace(target)) {
            reject("R2", "writing through a reference needs write references only");
        }
        const resolved = resolvePlace(target, "write");
        accessCell(resolved.cell, "write", resolved.via);
        if (value) {
            holders.set(resolved.cell, value);
        }
    };

    try {
        for (let index = 0; index < steps.length; index += 1) {
            currentIndex = index;
            line = getStepLine(index);
            pendingUses = [...((plannedUses ?? [])[index] ?? [])];
            inUse = computeNamesInUse(index, pendingUses);
            executeStep(steps[index] as Step, index);
        }
    } catch (error) {
        if (error instanceof Rejection) {
            return { result: { accepted: false, rule: error.rule, line: error.line, message: error.message }, usesByStep: recordedUses };
        }
        throw error;
    }

    return { result: { accepted: true }, usesByStep: recordedUses };
}
