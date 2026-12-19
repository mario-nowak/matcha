import type { Access, Expression, FunctionDeclaration, Place, Program, Statement } from "./ast.ts";

export type Violation = { kind: "use-after-free" | "shared-write" | "unique-alias" | "use-after-move" | "double-free"; line: number; message: string };

export type RunResult = { violations: Violation[]; finalValues: Map<string, number> };

// A structure cell holds one sub-cell per field. `path` names the cell, for example `line.from`.
// `freedReason` completes "freed ...". `movedOutLine` is set when the box in this cell was moved out.
type Cell = {
    path: string;
    container: Cell | null;
    content: ScalarValue | Map<string, Cell>;
    freedStep: number | null;
    freedReason: string | null;
    movedOutLine: number | null;
};

type Tag = { id: number; kind: "shared" | "unique"; cell: Cell; parent: Tag | null; createdStep: number; line: number };

// A box owns its heap cell. The heap cell has no container, so it never overlaps the cell that holds the box.
type ScalarValue = { kind: "int"; value: number } | { kind: "unit" } | { kind: "reference"; cell: Cell; tag: Tag } | { kind: "box"; heap: Cell };

type Value = ScalarValue | { kind: "structure"; fields: Map<string, Value> };

type MemoryAccess = { step: number; cell: Cell; mode: Access; via: Tag | null; line: number };

type ResolvedPlace = { cell: Cell; via: Tag | null };

type StepViolation = Violation & { step: number };

// Thrown after a use after free, a use after move or a double free. The run stops there.
class RunStopped extends Error {}

class RecursionLimit extends Error {}

const maxLoopIterations = 6;

const maxCallDepth = 64;

// Each `if` and each loop iteration takes the next choice. Missing choices are false.
export function interpret(program: Program, choices: boolean[] = []): RunResult {
    let stepCounter = 0;
    let choiceIndex = 0;
    let nextTagId = 0;
    let nextBoxNumber = 1;
    let callDepth = 0;
    const functionsByName = new Map(program.functions.map((declaration) => [declaration.name, declaration]));
    const topLevelCellsByName = new Map<string, Cell>();
    // Each call gets fresh cells for its parameters and locals. Function bodies see only their own frame.
    let cellsByName = topLevelCellsByName;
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
                message: `line ${line}: follows a reference to '${value.cell.path}', which was freed ${value.cell.freedReason}`,
            });
            throw new RunStopped();
        }
        recordUse(value.tag, step);

        return { cell: value.cell, via: value.tag };
    };

    const stopWithViolation = (kind: Violation["kind"], line: number, message: string): never => {
        violations.push({ kind, line, step: takeStep(), message: `line ${line}: ${message}` });
        throw new RunStopped();
    };

    // A box has no tag, so the heap cell is reached with the tag of the place that holds the box.
    const followBox = (holder: ResolvedPlace, box: { heap: Cell }, line: number): ResolvedPlace => {
        if (holder.cell.movedOutLine !== null) {
            stopWithViolation("use-after-move", line, `follows the box in '${holder.cell.path}', which was moved out on line ${holder.cell.movedOutLine}`);
        }
        if (box.heap.freedStep !== null) {
            stopWithViolation("use-after-free", line, `follows the box in '${holder.cell.path}' to '${box.heap.path}', which was freed ${box.heap.freedReason}`);
        }

        return { cell: box.heap, via: holder.via };
    };

    // Reading a value for a binding, an assignment, an argument, a field or a return moves every box in it.
    const moveCellValue = (cell: Cell, line: number): Value => {
        if (cell.content instanceof Map) {
            return { kind: "structure", fields: new Map([...cell.content].map(([field, subCell]) => [field, moveCellValue(subCell, line)])) };
        }
        if (cell.content.kind === "box") {
            if (cell.movedOutLine !== null) {
                stopWithViolation("use-after-move", line, `reads the box in '${cell.path}', which was moved out on line ${cell.movedOutLine}`);
            }
            cell.movedOutLine = line;
        }

        return cell.content;
    };

    const freeCell = (cell: Cell, step: number, line: number, reason: string): void => {
        markFreed(cell, step, reason);
        dropBoxesIn(cell, step, line, reason);
    };

    // Drops every box in the cell that was not moved out. A dropped heap cell drops the boxes inside it too.
    const dropBoxesIn = (cell: Cell, step: number, line: number, reason: string): void => {
        if (cell.content instanceof Map) {
            for (const subCell of cell.content.values()) {
                dropBoxesIn(subCell, step, line, reason);
            }

            return;
        }
        if (cell.content.kind !== "box" || cell.movedOutLine !== null) {
            return;
        }
        const heap = cell.content.heap;
        if (heap.freedStep !== null) {
            stopWithViolation("double-free", line, `drops the box in '${cell.path}', but '${heap.path}' was already freed ${heap.freedReason}`);
        }
        markFreed(heap, step, `with the box in '${cell.path}' ${reason}`);
        dropBoxesIn(heap, step, line, reason);
    };

    const resolvePlace = (place: Place, mode: Access, line: number): ResolvedPlace => {
        if (place.kind === "name") {
            return { cell: findCell(place.name), via: null };
        }
        const inner = resolvePlace(place.of, mode, line);
        if (place.kind === "field") {
            return { cell: findSubCell(inner.cell, place.field), via: inner.via };
        }
        recordAccess(inner, mode, line);
        const pointer = readCellValue(inner.cell);
        if (pointer.kind === "box") {
            return followBox(inner, pointer, line);
        }

        return followReference(pointer, line);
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

                return moveCellValue(resolved.cell, line);
            }
            case "borrow":
                return createReference(expression.access, expression.place, line);
            case "structure":
                return { kind: "structure", fields: new Map(expression.fields.map((field) => [field.name, evaluate(field.value, line)])) };
            case "box":
                return { kind: "box", heap: createCell(`box ${nextBoxNumber++} from line ${line}`, null, evaluate(expression.value, line)) };
            case "call":
                return callFunction(findFunction(expression.callee), expression.arguments.map((argument) => evaluate(argument.value, line)));
        }
    };

    const findFunction = (name: string): FunctionDeclaration => {
        const declaration = functionsByName.get(name);
        if (!declaration) {
            throw new Error(`unknown function '${name}'`);
        }

        return declaration;
    };

    const callFunction = (declaration: FunctionDeclaration, argumentValues: Value[]): Value => {
        if (callDepth >= maxCallDepth) {
            throw new RecursionLimit();
        }
        const callerCellsByName = cellsByName;
        const frame = new Map<string, Cell>();
        for (const [index, parameter] of declaration.parameters.entries()) {
            frame.set(parameter.name, createCell(parameter.name, null, argumentValues[index] as Value));
        }
        callDepth += 1;
        cellsByName = frame;
        try {
            execute(declaration.body);
            const result: Value = declaration.result ? evaluate(declaration.result, declaration.resultLine) : { kind: "unit" };
            const freedStep = takeStep();
            const frameNames = [...declaration.parameters.map((parameter) => parameter.name), ...declaration.body.flatMap((inner) => (inner.kind === "declare" ? [inner.name] : []))];
            for (const name of frameNames) {
                freeCell(findCell(name), freedStep, declaration.endLine, `at the end of the block on line ${declaration.endLine}`);
            }

            return result;
        } finally {
            cellsByName = callerCellsByName;
            callDepth -= 1;
        }
    };

    const execute = (statements: Statement[]): void => {
        for (const statement of statements) {
            switch (statement.kind) {
                case "declare": {
                    const value = evaluate(statement.value, statement.line);
                    cellsByName.set(statement.name, createCell(statement.name, null, value));
                    break;
                }
                case "assign": {
                    const value = evaluate(statement.value, statement.line);
                    const target = resolvePlace(statement.target, "write", statement.line);
                    recordAccess(target, "write", statement.line);
                    dropBoxesIn(target.cell, takeStep(), statement.line, `when '${target.cell.path}' was overwritten on line ${statement.line}`);
                    writeCellValue(target.cell, value);
                    break;
                }
                case "expression":
                    evaluate(statement.value, statement.line);
                    break;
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
                freeCell(findCell(inner.name), freedStep, endLine, `at the end of the block on line ${endLine}`);
            }
        }
    };

    try {
        execute(program.body);
    } catch (error) {
        if (!(error instanceof RunStopped) && !(error instanceof RecursionLimit)) {
            throw error;
        }
    }

    violations.push(...findIntervalViolations(tags, lastUseStepByTag, accesses));
    violations.sort((left, right) => left.step - right.step);

    return {
        violations: violations.map(({ kind, line, message }) => ({ kind, line, message })),
        finalValues: collectFinalValues(program, topLevelCellsByName),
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
            if (!doCellsOverlap(access.cell, tag.cell) || access.step <= tag.createdStep || access.step > lastUseStep) {
                continue;
            }
            const tagDescription = `${tag.kind === "shared" ? "read" : "write"} reference to '${tag.cell.path}' from line ${tag.line}`;
            if (tag.kind === "shared" && access.mode === "write") {
                report({
                    kind: "shared-write",
                    line: access.line,
                    step: access.step,
                    message: `line ${access.line}: writes '${access.cell.path}' while the ${tagDescription} is still used`,
                });
            }
            if (tag.kind === "unique" && !isSelfOrDescendant(access.via, tag)) {
                report({
                    kind: "unique-alias",
                    line: access.line,
                    step: access.step,
                    message: `line ${access.line}: ${access.mode}s '${access.cell.path}' around the ${tagDescription} while it is still used`,
                });
            }
        }
    }

    return violations;
}

function createCell(path: string, container: Cell | null, value: Value): Cell {
    const cell: Cell = { path, container, content: new Map(), freedStep: null, freedReason: null, movedOutLine: null };
    if (value.kind === "structure") {
        for (const [field, fieldValue] of value.fields) {
            (cell.content as Map<string, Cell>).set(field, createCell(`${path}.${field}`, cell, fieldValue));
        }
    } else {
        cell.content = value;
    }

    return cell;
}

function findSubCell(cell: Cell, field: string): Cell {
    const subCell = cell.content instanceof Map ? cell.content.get(field) : undefined;
    if (!subCell) {
        throw new Error(`'${cell.path}' has no field '${field}'`);
    }

    return subCell;
}

// References inside a structure are copied as pointers: same cell, same tag. Boxes are not moved.
function readCellValue(cell: Cell): Value {
    if (!(cell.content instanceof Map)) {
        return cell.content;
    }

    return { kind: "structure", fields: new Map([...cell.content].map(([field, subCell]) => [field, readCellValue(subCell)])) };
}

// Sub-cells keep their identity, so references into them see the new contents.
function writeCellValue(cell: Cell, value: Value): void {
    if (!(cell.content instanceof Map)) {
        if (value.kind === "structure") {
            throw new Error(`cannot write a structure into '${cell.path}'`);
        }
        cell.content = value;
        cell.movedOutLine = null;

        return;
    }
    if (value.kind !== "structure") {
        throw new Error(`cannot write a ${value.kind} into the structure '${cell.path}'`);
    }
    for (const [field, fieldValue] of value.fields) {
        writeCellValue(findSubCell(cell, field), fieldValue);
    }
}

function markFreed(cell: Cell, step: number, reason: string): void {
    cell.freedStep = step;
    cell.freedReason = reason;
    if (cell.content instanceof Map) {
        for (const subCell of cell.content.values()) {
            markFreed(subCell, step, reason);
        }
    }
}

function doCellsOverlap(left: Cell, right: Cell): boolean {
    return isSelfOrContainedIn(left, right) || isSelfOrContainedIn(right, left);
}

function isSelfOrContainedIn(candidate: Cell, container: Cell): boolean {
    for (let current: Cell | null = candidate; current; current = current.container) {
        if (current === container) {
            return true;
        }
    }

    return false;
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
        if (cell && !(cell.content instanceof Map) && cell.content.kind === "int") {
            finalValues.set(cell.path, cell.content.value);
        }
    }

    return finalValues;
}
