import type { Access, Expression, FunctionDeclaration, Place, Program, Statement } from "./ast.ts";
import { hiddenField } from "./parser.ts";
import { findCapturedPlaces, formatCapturedPath, writesCaptures } from "./captures.ts";
import type { CaptureMode } from "./types.ts";

// `leak`: memory or an open file loses its last owner without being freed or closed.
export type Violation = { kind: "use-after-free" | "shared-write" | "unique-alias" | "use-after-move" | "double-free" | "leak"; line: number; message: string };

export type RunResult = { violations: Violation[]; finalValues: Map<string, number> };

// A structure cell holds one sub-cell per field. `path` names the cell, for example `line.from`.
// A union cell (`isUnion`) holds one sub-cell, named after the active case: the payload.
// `freedReason` completes "freed ...". `movedOutLine` is set when the box in this cell was moved out.
type Cell = {
    path: string;
    container: Cell | null;
    content: ScalarValue | Map<string, Cell>;
    isUnion: boolean;
    freedStep: number | null;
    freedReason: string | null;
    movedOutLine: number | null;
};

type Tag = { id: number; kind: "shared" | "unique"; cell: Cell; parent: Tag | null; createdStep: number; line: number };

// A box owns its heap cell. The heap cell has no container, so it never overlaps the cell that holds the box.
// A list owns its buffer cell in the same way. The buffer's sub-cells are the elements.
// A slice remembers the buffer and its element cells from when it was created. Its tag is on the buffer.
// A closure keeps its captures from when it was created. Like a box heap, a cell it owns has no container.
// A file owns a handle cell. Closing the file frees the handle.
// Hidden places are the sub-cells of a region cell. Its owner frees the region, and with it all of them.
type ScalarValue =
    | { kind: "int"; value: number }
    | { kind: "unit" }
    | { kind: "reference"; cell: Cell; tag: Tag }
    | { kind: "box"; heap: Cell }
    | { kind: "list"; buffer: Cell }
    | { kind: "slice"; buffer: Cell; elements: Cell[]; tag: Tag }
    | { kind: "closure"; code: ClosureExpression; captures: Capture[]; writes: boolean }
    | { kind: "file"; handle: Cell }
    | { kind: "hidden"; region: Cell };

type ClosureExpression = Extract<Expression, { kind: "closure" }>;

// A `read` or `write` capture has a tag on the cell its path resolved to at creation. A `move` capture has no tag: the closure owns its cell.
// `path` is a captured path such as `stats.hits` or `counter.*`. A `move` capture's path is the whole name.
type Capture = { path: string; mode: CaptureMode; cell: Cell; tag: Tag | null };

type Value = ScalarValue | { kind: "structure"; fields: Map<string, Value> } | { kind: "union"; caseName: string; payload: Value };

type MemoryAccess = { step: number; cell: Cell; mode: Access; via: Tag | null; line: number };

type ResolvedPlace = { cell: Cell; via: Tag | null };

// A name in a frame. Inside a closure call, a captured name has no cell of its own: each use resolves through the captured place it lies in.
type Binding = { kind: "cell"; cell: Cell } | { kind: "captured"; placesByPath: Map<string, ResolvedPlace> };

type StepViolation = Violation & { step: number };

type ReleaseStatement = Extract<Statement, { kind: "free" | "close" }>;

type DeferredRelease = { statement: ReleaseStatement; onError: boolean };

// The cells that die at the end of a block, an iteration, a call or the program, and the statements deferred to that end.
type Scope = { cells: Cell[]; deferred: DeferredRelease[] };

type MatchStatement = Extract<Statement, { kind: "match" }>;

// Thrown after a use after free, a use after move or a double free. The run stops there.
class RunStopped extends Error {}

class RecursionLimit extends Error {}

// Thrown by `return` and by an error (`fail;` or a failing call). Each block it leaves runs its deferred statements and ends its names.
// A `return` stops at its function. An error goes on to the caller, and at the top level it ends the program.
class ExitSignal {
    readonly kind: "return" | "error";
    readonly line: number;
    readonly value: Value;

    constructor(kind: "return" | "error", line: number, value: Value) {
        this.kind = kind;
        this.line = line;
        this.value = value;
    }
}

const unitValue: Value = { kind: "unit" };

// An index out of range stops the run without a violation.
class BoundsPanic extends Error {}

const maxLoopIterations = 6;

const maxCallDepth = 64;

// Each `if` and each loop iteration takes the next choice. Missing choices are false.
export function interpret(program: Program, choices: boolean[] = []): RunResult {
    let stepCounter = 0;
    let choiceIndex = 0;
    let nextTagId = 0;
    let nextBoxNumber = 1;
    let nextBufferNumber = 1;
    let nextFileNumber = 1;
    let nextRegionNumber = 1;
    let callDepth = 0;
    // In explicit mode, memory that loses its owner leaks. In automatic mode, it is freed.
    const freesAutomatically = !program.explicitFrees;
    let currentScope: Scope = { cells: [], deferred: [] };
    const functionsByName = new Map(program.functions.map((declaration) => [declaration.name, declaration]));
    const topLevelBindingsByName = new Map<string, Binding>();
    // Each call gets fresh cells for its parameters and locals. Function bodies see only their own frame.
    let bindingsByName = topLevelBindingsByName;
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

    const findBinding = (name: string): Binding => {
        const binding = bindingsByName.get(name);
        if (!binding) {
            throw new Error(`unknown name '${name}'`);
        }

        return binding;
    };

    const bindCell = (frame: Map<string, Binding>, name: string, cell: Cell): void => {
        frame.set(name, { kind: "cell", cell });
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
        if (cell.isUnion) {
            const [caseName, payloadCell] = findPayload(cell);

            return { kind: "union", caseName, payload: moveCellValue(payloadCell, line) };
        }
        if (cell.content instanceof Map) {
            return { kind: "structure", fields: new Map([...cell.content].map(([field, subCell]) => [field, moveCellValue(subCell, line)])) };
        }
        if (cell.content.kind === "file") {
            stopIfFileClosed(cell, cell.content, "reads", line);
        }
        if (getOwnedCells(cell.content).length > 0) {
            if (cell.movedOutLine !== null) {
                stopWithViolation("use-after-move", line, `reads the ${cell.content.kind} in '${cell.path}', which was moved out on line ${cell.movedOutLine}`);
            }
            cell.movedOutLine = line;
        }

        return cell.content;
    };

    // The stack cell of a name dies with its scope in both modes. What it still owns is released.
    const endCell = (cell: Cell, step: number, line: number, reason: string): void => {
        markFreed(cell, step, reason);
        releaseOwnedCells(cell, step, line, reason, freesAutomatically);
    };

    const reportLeak = (line: number, step: number, message: string): void => {
        violations.push({ kind: "leak", line, step, message: `line ${line}: ${message}` });
    };

    // Releases every box, list, owning closure, hidden place and file in the cell that was not moved out.
    // `freesMemory`: owned memory is freed, recursively. Otherwise it leaks. An open file is never closed here, so it leaks.
    const releaseOwnedCells = (cell: Cell, step: number, line: number, reason: string, freesMemory: boolean): void => {
        if (cell.content instanceof Map) {
            for (const subCell of cell.content.values()) {
                releaseOwnedCells(subCell, step, line, reason, freesMemory);
            }

            return;
        }
        if (cell.movedOutLine !== null) {
            return;
        }
        const content = cell.content;
        if (content.kind === "file") {
            if (content.handle.freedStep === null) {
                reportLeak(line, step, `the file '${content.handle.path}' in '${cell.path}' is still open ${reason}`);
            }

            return;
        }
        for (const owned of getOwnedCells(content)) {
            if (!freesMemory) {
                reportLeak(line, step, `'${cell.path}' still owns '${owned.path}' ${reason}`);
                continue;
            }
            if (owned.freedStep !== null) {
                stopWithViolation("double-free", line, `drops the ${content.kind} in '${cell.path}', but '${owned.path}' was already freed ${owned.freedReason}`);
            }
            markFreed(owned, step, `with the ${content.kind === "hidden" ? "hidden places" : content.kind} in '${cell.path}' ${reason}`);
            releaseOwnedCells(owned, step, line, reason, true);
        }
    };

    // A value that no cell holds, such as the result of an expression statement, is released through a temporary cell.
    const releaseValue = (value: Value, path: string, line: number, reason: string, freesMemory: boolean): void => {
        releaseOwnedCells(createCell(path, null, value), takeStep(), line, reason, freesMemory);
    };

    // The deferred statements run in reverse order, then the cells die. `errdefer` statements run only when an error leaves the scope.
    const endScope = (scope: Scope, isError: boolean, line: number, reason: string): void => {
        for (const deferred of [...scope.deferred].reverse()) {
            if (isError || !deferred.onError) {
                executeRelease(deferred.statement);
            }
        }
        const step = takeStep();
        for (const cell of scope.cells) {
            endCell(cell, step, line, reason);
        }
    };

    // Runs a block, an iteration, a call body or the program body, then ends it.
    // A `return` or an error that leaves the scope ends it at the line of the exit.
    const runScope = <T>(cells: Cell[], line: number, reason: string, run: () => T): T => {
        const outerScope = currentScope;
        const scope: Scope = { cells: [...cells], deferred: [] };
        currentScope = scope;
        try {
            let result: T;
            try {
                result = run();
            } catch (error) {
                if (error instanceof ExitSignal) {
                    endScope(scope, error.kind === "error", error.line, describeExit(error));
                }
                throw error;
            }
            endScope(scope, false, line, reason);

            return result;
        } finally {
            currentScope = outerScope;
        }
    };

    const describeExit = (exit: ExitSignal): string => (exit.kind === "return" ? `at the return on line ${exit.line}` : `at the error on line ${exit.line}`);

    // Values that an expression already evaluated die when a later part of it fails, before any enclosing block ends.
    const releaseOnError = <T>(values: Value[], line: number, run: () => T): T => {
        try {
            return run();
        } catch (error) {
            if (error instanceof ExitSignal) {
                for (const value of values) {
                    releaseValue(value, `a temporary on line ${line}`, error.line, describeExit(error), freesAutomatically);
                }
            }
            throw error;
        }
    };

    const evaluateInOrder = (expressions: Expression[], line: number): Value[] => {
        const values: Value[] = [];
        for (const expression of expressions) {
            values.push(releaseOnError(values, line, () => evaluate(expression, line)));
        }

        return values;
    };

    // A failed call fails its caller at the line of the call.
    const callAt = (line: number, call: () => Value): Value => {
        try {
            return call();
        } catch (error) {
            if (error instanceof ExitSignal && error.kind === "error") {
                throw new ExitSignal("error", line, unitValue);
            }
            throw error;
        }
    };

    // A `return` stops at the function whose body it leaves.
    const runFunctionBody = (run: () => Value): Value => {
        try {
            return run();
        } catch (error) {
            if (error instanceof ExitSignal && error.kind === "return") {
                return error.value;
            }
            throw error;
        }
    };

    // Using a closed file, or closing it again, is a use after free, even though closing also moved the name.
    const stopIfFileClosed = (cell: Cell, file: Extract<ScalarValue, { kind: "file" }>, verb: string, line: number): void => {
        if (file.handle.freedStep !== null) {
            stopWithViolation("use-after-free", line, `${verb} the file in '${cell.path}', but '${file.handle.path}' was closed ${file.handle.freedReason}`);
        }
    };

    const findOpenFile = (cell: Cell, verb: string, line: number): Extract<ScalarValue, { kind: "file" }> => {
        const file = readCellValue(cell);
        if (file.kind !== "file") {
            throw new Error(`line ${line}: '${cell.path}' holds no file`);
        }
        stopIfFileClosed(cell, file, verb, line);
        if (cell.movedOutLine !== null) {
            stopWithViolation("use-after-move", line, `${verb} the file in '${cell.path}', which was moved out on line ${cell.movedOutLine}`);
        }

        return file;
    };

    const closeFile = (name: string, line: number): void => {
        const holder = resolveName(name, line);
        recordAccess(holder, "read", line);
        const file = findOpenFile(holder.cell, "closes", line);
        holder.cell.movedOutLine = line;
        markFreed(file.handle, takeStep(), `on line ${line}`);
    };

    const freeName = (name: string, line: number): void => {
        const value = evaluate({ kind: "place", place: { kind: "name", name } }, line);
        releaseValue(value, name, line, `when '${name}' was freed on line ${line}`, true);
    };

    const executeRelease = (statement: ReleaseStatement): void => {
        if (statement.kind === "free") {
            freeName(statement.name, statement.line);
        } else {
            closeFile(statement.name, statement.line);
        }
    };

    // Each new cell is its own sub-cell of the region, so references to two cells never overlap. No access touches the region itself.
    const createHiddenPlace = (expression: Extract<Expression, { kind: "create" }>, line: number): Value => {
        const value = evaluate(expression.value, line);
        const holder = releaseOnError([value], line, () => resolvePlace(expression.owner, "read", line));
        recordAccess(holder, "read", line);
        const owner = readCellValue(holder.cell);
        if (owner.kind !== "hidden") {
            throw new Error(`line ${line}: '${holder.cell.path}' has no hidden places`);
        }
        if (holder.cell.movedOutLine !== null) {
            stopWithViolation("use-after-move", line, `makes a new place in '${holder.cell.path}', which was moved out on line ${holder.cell.movedOutLine}`);
        }
        if (owner.region.freedStep !== null) {
            stopWithViolation("use-after-free", line, `makes a new place in '${holder.cell.path}', but '${owner.region.path}' was freed ${owner.region.freedReason}`);
        }
        const region = owner.region.content as Map<string, Cell>;
        const index = region.size;
        const cell = createCell(`${owner.region.path}[${index}]`, owner.region, value);
        region.set(String(index), cell);
        const created: ResolvedPlace = { cell, via: null };
        recordAccess(created, expression.access, line);

        return { kind: "reference", cell, tag: createTag(expression.access, created, line) };
    };

    const replaceValue = (expression: Extract<Expression, { kind: "replace" }>, line: number): Value => {
        const value = evaluate(expression.value, line);
        const target = releaseOnError([value], line, () => resolvePlace(expression.place, "write", line));
        recordAccess(target, "write", line);
        const oldValue = moveCellValue(target.cell, line);
        const step = takeStep();
        writeCellValue(target.cell, value, (payload) => markFreed(payload, step, `when '${target.cell.path}' got another case on line ${line}`));

        return oldValue;
    };

    // A list has no tag, so its buffer is reached with the tag of the place that holds the list.
    const followList = (holder: ResolvedPlace, line: number): { cell: Cell; via: Tag | null } => {
        const list = readCellValue(holder.cell);
        if (list.kind !== "list") {
            throw new Error(`line ${line}: '${holder.cell.path}' holds no list`);
        }
        if (holder.cell.movedOutLine !== null) {
            stopWithViolation("use-after-move", line, `uses the list in '${holder.cell.path}', which was moved out on line ${holder.cell.movedOutLine}`);
        }
        if (list.buffer.freedStep !== null) {
            stopWithViolation("use-after-free", line, `uses the list in '${holder.cell.path}' with '${list.buffer.path}', which was freed ${list.buffer.freedReason}`);
        }

        return { cell: list.buffer, via: holder.via };
    };

    const createBuffer = (line: number, values: Value[]): Cell => {
        const buffer: Cell = { path: `buffer ${nextBufferNumber++} from line ${line}`, container: null, content: new Map(), isUnion: false, freedStep: null, freedReason: null, movedOutLine: null };
        for (const [index, value] of values.entries()) {
            (buffer.content as Map<string, Cell>).set(String(index), createCell(`${buffer.path}[${index}]`, buffer, value));
        }

        return buffer;
    };

    const getElementCells = (buffer: Cell): Cell[] => [...(buffer.content as Map<string, Cell>).values()];

    // Following a slice is a use of its tag. The element cell must still be alive.
    const followSlice = (slice: Value, line: number): Extract<ScalarValue, { kind: "slice" }> => {
        if (slice.kind !== "slice") {
            throw new Error(`line ${line}: cannot index a ${slice.kind}`);
        }
        const step = takeStep();
        if (slice.buffer.freedStep !== null) {
            violations.push({
                kind: "use-after-free",
                line,
                step,
                message: `line ${line}: follows a slice of '${slice.buffer.path}', which was freed ${slice.buffer.freedReason}`,
            });
            throw new RunStopped();
        }
        recordUse(slice.tag, step);

        return slice;
    };

    const findElementCell = (slice: Extract<ScalarValue, { kind: "slice" }>, index: number, line: number): Cell => {
        const element = slice.elements[index];
        if (!element) {
            throw new BoundsPanic();
        }
        if (element.freedStep !== null) {
            stopWithViolation("use-after-free", line, `reaches '${element.path}', which was freed ${element.freedReason}`);
        }

        return element;
    };

    // A closure may be called after a cell it captured was freed. Using the captured place then follows the freed cell.
    const followCapture = (captured: ResolvedPlace, line: number): ResolvedPlace => {
        if (captured.cell.freedStep !== null) {
            stopWithViolation("use-after-free", line, `follows the capture of '${captured.cell.path}', which was freed ${captured.cell.freedReason}`);
        }

        return captured;
    };

    // findCapturedPlaces covers every use of a captured name, so a use outside the captured places is a bug in it.
    const resolveName = (name: string, line: number): ResolvedPlace => {
        const binding = findBinding(name);
        if (binding.kind === "cell") {
            return { cell: binding.cell, via: null };
        }
        const captured = binding.placesByPath.get(name);
        if (!captured) {
            throw new Error(`line ${line}: '${name}' is used outside the places the closure captured: ${[...binding.placesByPath.keys()].join(", ")}`);
        }

        return followCapture(captured, line);
    };

    // An index place is never a captured path itself: `values[0]` lies inside the captured `values`.
    const findCapturedPlace = (place: Place): ResolvedPlace | null => {
        if (place.kind === "name" || place.kind === "index") {
            return null;
        }
        const binding = bindingsByName.get(findRootName(place));
        if (binding?.kind !== "captured") {
            return null;
        }

        return binding.placesByPath.get(formatCapturedPath(place)) ?? null;
    };

    const resolvePlace = (place: Place, mode: Access, line: number): ResolvedPlace => {
        if (place.kind === "name") {
            return resolveName(place.name, line);
        }
        const captured = findCapturedPlace(place);
        if (captured) {
            return followCapture(captured, line);
        }
        const inner = resolvePlace(place.of, mode, line);
        if (place.kind === "field") {
            return { cell: findSubCell(inner.cell, place.field), via: inner.via };
        }
        recordAccess(inner, mode, line);
        const pointer = readCellValue(inner.cell);
        if (place.kind === "index") {
            const slice = followSlice(pointer, line);
            const index = evaluate(place.index, line);
            if (index.kind !== "int") {
                throw new Error(`line ${line}: an index must be an int`);
            }

            return { cell: findElementCell(slice, index.value, line), via: slice.tag };
        }
        if (pointer.kind === "box") {
            return followBox(inner, pointer, line);
        }

        return followReference(pointer, line);
    };

    const createTag = (access: Access, resolved: ResolvedPlace, line: number): Tag => {
        const tag: Tag = {
            id: nextTagId++,
            kind: access === "read" ? "shared" : "unique",
            cell: resolved.cell,
            parent: resolved.via,
            createdStep: takeStep(),
            line,
        };
        tags.push(tag);

        return tag;
    };

    const createReference = (access: Access, place: Place, line: number): Value => {
        const resolved = resolvePlace(place, access, line);
        recordAccess(resolved, access, line);

        return { kind: "reference", cell: resolved.cell, tag: createTag(access, resolved, line) };
    };

    // Like `&list.*` on a box: the holder of the list is accessed with the slice's mode, then the buffer.
    const createSlice = (access: Access, place: Place, line: number): Value => {
        const holder = resolvePlace(place, access, line);
        recordAccess(holder, access, line);
        const buffer = followList(holder, line);
        recordAccess(buffer, access, line);

        return { kind: "slice", buffer: buffer.cell, elements: getElementCells(buffer.cell), tag: createTag(access, buffer, line) };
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
            case "structure": {
                const values = evaluateInOrder(expression.fields.map((field) => field.value), line);

                return { kind: "structure", fields: new Map(expression.fields.map((field, index) => [field.name, values[index] as Value])) };
            }
            case "box":
                return { kind: "box", heap: createCell(`box ${nextBoxNumber++} from line ${line}`, null, evaluate(expression.value, line)) };
            case "list":
                return { kind: "list", buffer: createBuffer(line, evaluateInOrder(expression.elements, line)) };
            case "items":
                return createSlice(expression.access, expression.place, line);
            case "closure":
                return createClosure(expression, line);
            case "call": {
                const declaration = functionsByName.get(expression.callee);
                const argumentValues = evaluateInOrder(expression.arguments.map((argument) => argument.value), line);

                return callAt(line, () => (declaration ? callFunction(declaration, argumentValues, line) : callClosure(expression.callee, argumentValues, line)));
            }
            case "try":
                return evaluate(expression.call, line);
            case "variant":
                return { kind: "union", caseName: expression.caseName, payload: evaluate(expression.value, line) };
            case "open":
                return { kind: "file", handle: createCell(`file ${nextFileNumber++} from line ${line}`, null, { kind: "unit" }) };
            case "size": {
                const resolved = resolvePlace(expression.place, "read", line);
                recordAccess(resolved, "read", line);
                findOpenFile(resolved.cell, "reads", line);

                return { kind: "int", value: 0 };
            }
            case "replace":
                return replaceValue(expression, line);
            case "hidden":
                return { kind: "hidden", region: createCell(`region ${nextRegionNumber++} from line ${line}`, null, { kind: "structure", fields: new Map() }) };
            case "create":
                return createHiddenPlace(expression, line);
        }
    };

    const holdsWritingClosure = (name: string): boolean => {
        const binding = bindingsByName.get(name);
        const content = binding?.kind === "captured" ? binding.placesByPath.get(name)?.cell.content : binding?.cell.content;

        return content !== undefined && !(content instanceof Map) && content.kind === "closure" && content.writes;
    };

    // A `read` capture of `counter.*` is `*counter.*`, a `write` capture is `&counter.*`. Each path is resolved here, once.
    // A `move` capture is `^name` into a cell the closure owns.
    const createClosure = (code: ClosureExpression, line: number): Value => {
        const modesByPath = findCapturedPlaces(code, (name) => bindingsByName.has(name), holdsWritingClosure);
        const captures: Capture[] = [];
        for (const [path, mode] of modesByPath) {
            if (mode === "move") {
                const value = evaluate({ kind: "place", place: { kind: "name", name: path } }, line);
                captures.push({ path, mode, cell: createCell(`${path} in the closure from line ${code.line}`, null, value), tag: null });
            } else {
                const reference = createReference(mode, parseCapturedPath(path), line) as Extract<ScalarValue, { kind: "reference" }>;
                captures.push({ path, mode, cell: reference.cell, tag: reference.tag });
            }
        }

        return { kind: "closure", code, captures, writes: writesCaptures(code, (name) => bindingsByName.has(name), holdsWritingClosure) };
    };

    // Reaches the closure like `name.*` or `name` in the mode of its calls: `write` if it writes a capture.
    const reachClosure = (name: string, line: number): { place: ResolvedPlace; closure: Extract<ScalarValue, { kind: "closure" }> } => {
        const held = readCellValue(resolveName(name, line).cell);
        const isReference = held.kind === "reference";
        const peeked = isReference ? readCellValue(held.cell) : held;
        if (peeked.kind !== "closure") {
            throw new Error(`line ${line}: '${name}' holds no closure`);
        }
        const mode: Access = peeked.writes ? "write" : "read";
        const place = resolvePlace(isReference ? { kind: "dereference", of: { kind: "name", name } } : { kind: "name", name }, mode, line);
        recordAccess(place, mode, line);
        if (place.cell.movedOutLine !== null) {
            stopWithViolation("use-after-move", line, `calls the closure in '${place.cell.path}', which was moved out on line ${place.cell.movedOutLine}`);
        }

        return { place, closure: readCellValue(place.cell) as Extract<ScalarValue, { kind: "closure" }> };
    };

    // Cells the closure owns are reached with the tag that reached the closure, like the heap cell of a box.
    const callClosure = (name: string, argumentValues: Value[], line: number): Value => {
        if (callDepth >= maxCallDepth) {
            throw new RecursionLimit();
        }
        const { place, closure } = reachClosure(name, line);
        const code = closure.code;
        const callerBindingsByName = bindingsByName;
        const frame = new Map<string, Binding>();
        for (const [index, parameter] of code.parameters.entries()) {
            bindCell(frame, parameter.name, createCell(parameter.name, null, argumentValues[index] as Value));
        }
        for (const capture of closure.captures) {
            const root = findPathRoot(capture.path);
            const binding = frame.get(root);
            const placesByPath = binding?.kind === "captured" ? binding.placesByPath : new Map<string, ResolvedPlace>();
            placesByPath.set(capture.path, { cell: capture.cell, via: capture.mode === "move" ? place.via : capture.tag });
            frame.set(root, { kind: "captured", placesByPath });
        }
        const parameterCells = code.parameters.map((parameter) => findCellIn(frame, parameter.name));
        callDepth += 1;
        bindingsByName = frame;
        try {
            return runFunctionBody(() =>
                runScope(parameterCells, code.endLine, `at the end of the block on line ${code.endLine}`, (): Value => {
                    execute(code.body);

                    return code.result ? evaluate(code.result, code.endLine) : unitValue;
                }),
            );
        } finally {
            bindingsByName = callerBindingsByName;
            callDepth -= 1;
        }
    };

    // `line`: the line of the call. A trusted function has no lines of its own, so its errors count there.
    const callFunction = (declaration: FunctionDeclaration, argumentValues: Value[], line: number): Value => {
        if (callDepth >= maxCallDepth) {
            throw new RecursionLimit();
        }
        const callerBindingsByName = bindingsByName;
        const frame = new Map<string, Binding>();
        for (const [index, parameter] of declaration.parameters.entries()) {
            bindCell(frame, parameter.name, createCell(parameter.name, null, argumentValues[index] as Value));
        }
        const parameterCells = declaration.parameters.map((parameter) => findCellIn(frame, parameter.name));
        callDepth += 1;
        bindingsByName = frame;
        try {
            return runFunctionBody(() =>
                runScope(parameterCells, declaration.endLine, `at the end of the block on line ${declaration.endLine}`, (): Value => {
                    execute(declaration.body);

                    return declaration.result ? evaluate(declaration.result, declaration.trusted ? line : declaration.resultLine) : unitValue;
                }),
            );
        } finally {
            bindingsByName = callerBindingsByName;
            callDepth -= 1;
        }
    };

    const execute = (statements: Statement[]): void => {
        for (const statement of statements) {
            switch (statement.kind) {
                case "declare": {
                    const value = evaluate(statement.value, statement.line);
                    const cell = createCell(statement.name, null, value);
                    bindCell(bindingsByName, statement.name, cell);
                    currentScope.cells.push(cell);
                    break;
                }
                case "assign": {
                    const value = evaluate(statement.value, statement.line);
                    const target = releaseOnError([value], statement.line, () => resolvePlace(statement.target, "write", statement.line));
                    recordAccess(target, "write", statement.line);
                    const step = takeStep();
                    releaseOwnedCells(target.cell, step, statement.line, `when '${target.cell.path}' was overwritten on line ${statement.line}`, freesAutomatically);
                    writeCellValue(target.cell, value, (payload) => markFreed(payload, step, `when '${target.cell.path}' got another case on line ${statement.line}`));
                    break;
                }
                case "expression": {
                    const value = evaluate(statement.value, statement.line);
                    releaseValue(value, `the result on line ${statement.line}`, statement.line, `when it was dropped on line ${statement.line}`, freesAutomatically);
                    break;
                }
                case "free":
                case "close":
                    executeRelease(statement);
                    break;
                case "defer":
                    currentScope.deferred.push({ statement: statement.statement, onError: statement.onError });
                    break;
                case "return":
                    throw new ExitSignal("return", statement.line, statement.value ? evaluate(statement.value, statement.line) : unitValue);
                case "fail":
                    throw new ExitSignal("error", statement.line, unitValue);
                case "match":
                    executeMatch(statement);
                    break;
                case "append":
                    appendToList(statement.list, statement.value, statement.line);
                    break;
                case "for":
                    if (statement.drain) {
                        executeDrain(statement.binding, statement.iterable, statement.body, statement.line, statement.endLine);
                    } else {
                        executeFor(statement.binding, statement.iterable, statement.body, statement.line, statement.endLine);
                    }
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

    // Every append reallocates: the elements move to a fresh buffer and the old buffer is freed.
    const appendToList = (place: Place, valueExpression: Expression, line: number): void => {
        const value = evaluate(valueExpression, line);
        const holder = releaseOnError([value], line, () => resolvePlace(place, "write", line));
        recordAccess(holder, "write", line);
        const oldBuffer = followList(holder, line).cell;
        const newBuffer = createBuffer(line, []);
        const oldElements = getElementCells(oldBuffer);
        const newElements = newBuffer.content as Map<string, Cell>;
        for (const [index, element] of oldElements.entries()) {
            newElements.set(String(index), copyCell(element, `${newBuffer.path}[${index}]`, newBuffer));
        }
        newElements.set(String(oldElements.length), createCell(`${newBuffer.path}[${oldElements.length}]`, newBuffer, value));
        markFreed(oldBuffer, takeStep(), `when '${holder.cell.path}' grew on line ${line}`);
        holder.cell.content = { kind: "list", buffer: newBuffer };
    };

    const executeFor = (binding: string, iterable: Expression, body: Statement[], line: number, endLine: number): void => {
        const slice = evaluate(iterable, line);
        if (slice.kind !== "slice") {
            throw new Error(`line ${line}: for needs a slice`);
        }
        const access: Access = slice.tag.kind === "shared" ? "read" : "write";
        for (const index of slice.elements.keys()) {
            followSlice(slice, line);
            const element: ResolvedPlace = { cell: findElementCell(slice, index, line), via: slice.tag };
            recordAccess(element, access, line);
            const bindingCell = createCell(binding, null, { kind: "reference", cell: element.cell, tag: createTag(access, element, line) });
            bindCell(bindingsByName, binding, bindingCell);
            runScope([bindingCell], endLine, `at the end of the iteration on line ${endLine}`, () => execute(body));
        }
    };

    // Moves the list out of the name, then moves each element into the binding. The emptied buffer is freed in both modes.
    const executeDrain = (binding: string, iterable: Expression, body: Statement[], line: number, endLine: number): void => {
        if (iterable.kind !== "place" || iterable.place.kind !== "name") {
            throw new Error(`line ${line}: drain needs a name`);
        }
        const holder = resolveName(iterable.place.name, line);
        recordAccess(holder, "read", line);
        const list = moveCellValue(holder.cell, line);
        if (list.kind !== "list") {
            throw new Error(`line ${line}: drain needs a list`);
        }
        if (list.buffer.freedStep !== null) {
            stopWithViolation("use-after-free", line, `drains the list in '${holder.cell.path}', but '${list.buffer.path}' was freed ${list.buffer.freedReason}`);
        }
        try {
            for (const element of getElementCells(list.buffer)) {
                recordAccess({ cell: element, via: holder.via }, "read", line);
                const bindingCell = createCell(binding, null, moveCellValue(element, line));
                bindCell(bindingsByName, binding, bindingCell);
                runScope([bindingCell], endLine, `at the end of the iteration on line ${endLine}`, () => execute(body));
            }
        } catch (error) {
            // The elements that were not drained yet lose their owner like the names of a block.
            if (error instanceof ExitSignal) {
                const step = takeStep();
                releaseOwnedCells(list.buffer, step, error.line, describeExit(error), freesAutomatically);
                markFreed(list.buffer, step, describeExit(error));
            }
            throw error;
        }
        const step = takeStep();
        const reason = `when the drain on line ${line} ended`;
        markFreed(list.buffer, step, reason);
        releaseOwnedCells(list.buffer, step, line, reason, true);
    };

    // The binding is a reference to the payload of the active case, like `*place.Case` or `&place.Case`.
    const executeMatch = (statement: MatchStatement): void => {
        const union = resolvePlace(statement.place, statement.access, statement.line);
        const [caseName, payloadCell] = findPayload(union.cell);
        const arm = statement.arms.find((candidate) => candidate.caseName === caseName);
        if (!arm) {
            throw new Error(`line ${statement.line}: no arm for the case '${caseName}'`);
        }
        const payload: ResolvedPlace = { cell: payloadCell, via: union.via };
        recordAccess(payload, statement.access, statement.line);
        const bindingCell = createCell(arm.binding, null, { kind: "reference", cell: payloadCell, tag: createTag(statement.access, payload, statement.line) });
        bindCell(bindingsByName, arm.binding, bindingCell);
        runScope([bindingCell], arm.endLine, `at the end of the block on line ${arm.endLine}`, () => execute(arm.body));
    };

    const executeBlock = (body: Statement[], endLine: number): void => {
        runScope([], endLine, `at the end of the block on line ${endLine}`, () => execute(body));
    };

    const programEndLine = findLastLine(program.body);
    try {
        runScope([], programEndLine, `at the end of the program on line ${programEndLine}`, () => execute(program.body));
    } catch (error) {
        if (!(error instanceof RunStopped) && !(error instanceof RecursionLimit) && !(error instanceof BoundsPanic) && !(error instanceof ExitSignal)) {
            throw error;
        }
    }

    violations.push(...findIntervalViolations(tags, lastUseStepByTag, accesses));
    violations.sort((left, right) => left.step - right.step);

    return {
        violations: violations.map(({ kind, line, message }) => ({ kind, line, message })),
        finalValues: collectFinalValues(program, topLevelBindingsByName),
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

function findLastLine(statements: Statement[]): number {
    const last = statements[statements.length - 1];
    if (!last) {
        return 0;
    }
    switch (last.kind) {
        case "block":
        case "while":
        case "for":
        case "match":
            return last.endLine;
        case "if":
            return last.otherwise ? last.otherwiseEndLine : last.thenEndLine;
        default:
            return last.line;
    }
}

function findCellIn(frame: Map<string, Binding>, name: string): Cell {
    const binding = frame.get(name);
    if (binding?.kind !== "cell") {
        throw new Error(`no cell for the name '${name}'`);
    }

    return binding.cell;
}

function findRootName(place: Place): string {
    return place.kind === "name" ? place.name : findRootName(place.of);
}

function findPathRoot(path: string): string {
    return path.split(".")[0] as string;
}

// The inverse of formatCapturedPath: `counter.*` is a dereference of `counter`, `stats.hits` a field of `stats`.
function parseCapturedPath(path: string): Place {
    const [root, ...steps] = path.split(".");
    let place: Place = { kind: "name", name: root as string };
    for (const step of steps) {
        place = step === "*" ? { kind: "dereference", of: place } : { kind: "field", of: place, field: step };
    }

    return place;
}

function createCell(path: string, container: Cell | null, value: Value): Cell {
    const cell: Cell = { path, container, content: new Map(), isUnion: false, freedStep: null, freedReason: null, movedOutLine: null };
    if (value.kind === "union") {
        cell.isUnion = true;
        (cell.content as Map<string, Cell>).set(value.caseName, createCell(`${path}.${value.caseName}`, cell, value.payload));
    } else if (value.kind === "structure") {
        for (const [field, fieldValue] of value.fields) {
            (cell.content as Map<string, Cell>).set(field, createCell(field === hiddenField ? path : `${path}.${field}`, cell, fieldValue));
        }
    } else {
        cell.content = value;
    }

    return cell;
}

// The copy keeps the contents and the moved-out marks. Boxes and lists in it now belong to the copy.
function copyCell(source: Cell, path: string, container: Cell | null): Cell {
    const copy: Cell = { path, container, content: new Map(), isUnion: source.isUnion, freedStep: null, freedReason: null, movedOutLine: source.movedOutLine };
    if (source.content instanceof Map) {
        for (const [field, subCell] of source.content) {
            (copy.content as Map<string, Cell>).set(field, copyCell(subCell, `${path}.${field}`, copy));
        }
    } else {
        copy.content = source.content;
    }

    return copy;
}

function getOwnedCells(content: ScalarValue): Cell[] {
    if (content.kind === "box") {
        return [content.heap];
    }
    if (content.kind === "list") {
        return [content.buffer];
    }
    if (content.kind === "closure") {
        return content.captures.flatMap((capture) => (capture.mode === "move" ? [capture.cell] : []));
    }
    if (content.kind === "file") {
        return [content.handle];
    }
    if (content.kind === "hidden") {
        return [content.region];
    }

    return [];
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
    if (cell.isUnion) {
        const [caseName, payloadCell] = findPayload(cell);

        return { kind: "union", caseName, payload: readCellValue(payloadCell) };
    }

    return { kind: "structure", fields: new Map([...cell.content].map(([field, subCell]) => [field, readCellValue(subCell)])) };
}

function findPayload(union: Cell): [string, Cell] {
    const entry = union.content instanceof Map ? [...union.content][0] : undefined;
    if (!entry) {
        throw new Error(`'${union.path}' holds no union`);
    }

    return entry;
}

// Sub-cells keep their identity, so references into them see the new contents.
// A union that keeps its case writes the payload in place. Another case drops the old payload cell and creates a new one.
function writeCellValue(cell: Cell, value: Value, dropPayload: (payload: Cell) => void): void {
    if (value.kind === "union") {
        if (!cell.isUnion) {
            throw new Error(`cannot write a union into '${cell.path}'`);
        }
        const [caseName, payloadCell] = findPayload(cell);
        if (caseName === value.caseName) {
            writeCellValue(payloadCell, value.payload, dropPayload);

            return;
        }
        dropPayload(payloadCell);
        cell.content = new Map([[value.caseName, createCell(`${cell.path}.${value.caseName}`, cell, value.payload)]]);

        return;
    }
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
        writeCellValue(findSubCell(cell, field), fieldValue, dropPayload);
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

function collectFinalValues(program: Program, bindingsByName: Map<string, Binding>): Map<string, number> {
    const finalValues = new Map<string, number>();
    for (const statement of program.body) {
        const binding = statement.kind === "declare" ? bindingsByName.get(statement.name) : undefined;
        const cell = binding?.kind === "cell" ? binding.cell : undefined;
        if (cell && !(cell.content instanceof Map) && cell.content.kind === "int") {
            finalValues.set(cell.path, cell.content.value);
        }
    }

    return finalValues;
}
