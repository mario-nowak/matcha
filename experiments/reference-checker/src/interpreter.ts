import type { Access, Expression, FunctionDeclaration, Place, Program, Statement } from "./ast.ts";
import { findCaptures, type CaptureMode } from "./types.ts";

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
// A list owns its buffer cell in the same way. The buffer's sub-cells are the elements.
// A slice remembers the buffer and its element cells from when it was created. Its tag is on the buffer.
// A closure keeps its captures from when it was created. Like a box heap, a cell it owns has no container.
type ScalarValue =
    | { kind: "int"; value: number }
    | { kind: "unit" }
    | { kind: "reference"; cell: Cell; tag: Tag }
    | { kind: "box"; heap: Cell }
    | { kind: "list"; buffer: Cell }
    | { kind: "slice"; buffer: Cell; elements: Cell[]; tag: Tag }
    | { kind: "closure"; code: ClosureExpression; captures: Capture[]; writes: boolean };

type ClosureExpression = Extract<Expression, { kind: "closure" }>;

// A `read` or `write` capture has a tag on the captured cell. A `move` capture has no tag: the closure owns its cell.
type Capture = { name: string; mode: CaptureMode; cell: Cell; tag: Tag | null };

type Value = ScalarValue | { kind: "structure"; fields: Map<string, Value> };

type MemoryAccess = { step: number; cell: Cell; mode: Access; via: Tag | null; line: number };

type ResolvedPlace = { cell: Cell; via: Tag | null };

// A name in a frame. Inside a closure call, a captured name resolves through the capture.
type Binding = ResolvedPlace & { captured: boolean };

type StepViolation = Violation & { step: number };

// Thrown after a use after free, a use after move or a double free. The run stops there.
class RunStopped extends Error {}

class RecursionLimit extends Error {}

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
    let callDepth = 0;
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

    const findCell = (name: string): Cell => findBinding(name).cell;

    const bindCell = (frame: Map<string, Binding>, name: string, cell: Cell): void => {
        frame.set(name, { cell, via: null, captured: false });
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
        if (getOwnedCells(cell.content).length > 0) {
            if (cell.movedOutLine !== null) {
                stopWithViolation("use-after-move", line, `reads the ${cell.content.kind} in '${cell.path}', which was moved out on line ${cell.movedOutLine}`);
            }
            cell.movedOutLine = line;
        }

        return cell.content;
    };

    const freeCell = (cell: Cell, step: number, line: number, reason: string): void => {
        markFreed(cell, step, reason);
        dropBoxesIn(cell, step, line, reason);
    };

    // Drops every box, list and owning closure in the cell that was not moved out. A dropped owned cell drops what it owns too.
    const dropBoxesIn = (cell: Cell, step: number, line: number, reason: string): void => {
        if (cell.content instanceof Map) {
            for (const subCell of cell.content.values()) {
                dropBoxesIn(subCell, step, line, reason);
            }

            return;
        }
        if (cell.movedOutLine !== null) {
            return;
        }
        for (const owned of getOwnedCells(cell.content)) {
            if (owned.freedStep !== null) {
                stopWithViolation("double-free", line, `drops the ${cell.content.kind} in '${cell.path}', but '${owned.path}' was already freed ${owned.freedReason}`);
            }
            markFreed(owned, step, `with the ${cell.content.kind} in '${cell.path}' ${reason}`);
            dropBoxesIn(owned, step, line, reason);
        }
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
        const buffer: Cell = { path: `buffer ${nextBufferNumber++} from line ${line}`, container: null, content: new Map(), freedStep: null, freedReason: null, movedOutLine: null };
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

    // A closure may be called after a cell it captured was freed. Using the name then follows the freed cell.
    const resolveName = (name: string, line: number): ResolvedPlace => {
        const binding = findBinding(name);
        if (binding.captured && binding.cell.freedStep !== null) {
            stopWithViolation("use-after-free", line, `follows the capture of '${binding.cell.path}', which was freed ${binding.cell.freedReason}`);
        }

        return { cell: binding.cell, via: binding.via };
    };

    const resolvePlace = (place: Place, mode: Access, line: number): ResolvedPlace => {
        if (place.kind === "name") {
            return resolveName(place.name, line);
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
            case "structure":
                return { kind: "structure", fields: new Map(expression.fields.map((field) => [field.name, evaluate(field.value, line)])) };
            case "box":
                return { kind: "box", heap: createCell(`box ${nextBoxNumber++} from line ${line}`, null, evaluate(expression.value, line)) };
            case "list":
                return { kind: "list", buffer: createBuffer(line, expression.elements.map((element) => evaluate(element, line))) };
            case "items":
                return createSlice(expression.access, expression.place, line);
            case "closure":
                return createClosure(expression, line);
            case "call": {
                const declaration = functionsByName.get(expression.callee);
                const argumentValues = expression.arguments.map((argument) => evaluate(argument.value, line));

                return declaration ? callFunction(declaration, argumentValues) : callClosure(expression.callee, argumentValues, line);
            }
        }
    };

    const holdsWritingClosure = (name: string): boolean => {
        const content = bindingsByName.get(name)?.cell.content;

        return content !== undefined && !(content instanceof Map) && content.kind === "closure" && content.writes;
    };

    // A `read` capture is `*name`, a `write` capture is `&name`, a `move` capture is `^name` into a cell the closure owns.
    const createClosure = (code: ClosureExpression, line: number): Value => {
        const modesByName = findCaptures(code, (name) => bindingsByName.has(name), holdsWritingClosure);
        const captures: Capture[] = [];
        for (const [name, mode] of modesByName) {
            if (mode === "move") {
                const value = evaluate({ kind: "place", place: { kind: "name", name } }, line);
                captures.push({ name, mode, cell: createCell(`${name} in the closure from line ${code.line}`, null, value), tag: null });
            } else {
                const reference = createReference(mode, { kind: "name", name }, line) as Extract<ScalarValue, { kind: "reference" }>;
                captures.push({ name, mode, cell: reference.cell, tag: reference.tag });
            }
        }

        return { kind: "closure", code, captures, writes: [...modesByName.values()].includes("write") };
    };

    // Reaches the closure like `name.*` or `name` in the mode of its calls: `write` if it writes a capture.
    const reachClosure = (name: string, line: number): { place: ResolvedPlace; closure: Extract<ScalarValue, { kind: "closure" }> } => {
        const held = readCellValue(findCell(name));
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
            frame.set(capture.name, { cell: capture.cell, via: capture.mode === "move" ? place.via : capture.tag, captured: true });
        }
        callDepth += 1;
        bindingsByName = frame;
        try {
            execute(code.body);
            const result: Value = code.result ? evaluate(code.result, code.endLine) : { kind: "unit" };
            const freedStep = takeStep();
            const frameNames = [...code.parameters.map((parameter) => parameter.name), ...code.body.flatMap((inner) => (inner.kind === "declare" ? [inner.name] : []))];
            for (const frameName of frameNames) {
                freeCell(findCell(frameName), freedStep, code.endLine, `at the end of the block on line ${code.endLine}`);
            }

            return result;
        } finally {
            bindingsByName = callerBindingsByName;
            callDepth -= 1;
        }
    };

    const callFunction = (declaration: FunctionDeclaration, argumentValues: Value[]): Value => {
        if (callDepth >= maxCallDepth) {
            throw new RecursionLimit();
        }
        const callerBindingsByName = bindingsByName;
        const frame = new Map<string, Binding>();
        for (const [index, parameter] of declaration.parameters.entries()) {
            bindCell(frame, parameter.name, createCell(parameter.name, null, argumentValues[index] as Value));
        }
        callDepth += 1;
        bindingsByName = frame;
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
            bindingsByName = callerBindingsByName;
            callDepth -= 1;
        }
    };

    const execute = (statements: Statement[]): void => {
        for (const statement of statements) {
            switch (statement.kind) {
                case "declare": {
                    const value = evaluate(statement.value, statement.line);
                    bindCell(bindingsByName, statement.name, createCell(statement.name, null, value));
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
                case "append":
                    appendToList(statement.list, statement.value, statement.line);
                    break;
                case "for":
                    executeFor(statement.binding, statement.iterable, statement.body, statement.line, statement.endLine);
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
        const holder = resolvePlace(place, "write", line);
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
            bindCell(bindingsByName, binding, createCell(binding, null, { kind: "reference", cell: element.cell, tag: createTag(access, element, line) }));
            execute(body);
            const freedStep = takeStep();
            freeCell(findCell(binding), freedStep, endLine, `at the end of the iteration on line ${endLine}`);
            for (const inner of body) {
                if (inner.kind === "declare") {
                    freeCell(findCell(inner.name), freedStep, endLine, `at the end of the iteration on line ${endLine}`);
                }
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
        if (!(error instanceof RunStopped) && !(error instanceof RecursionLimit) && !(error instanceof BoundsPanic)) {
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

// The copy keeps the contents and the moved-out marks. Boxes and lists in it now belong to the copy.
function copyCell(source: Cell, path: string, container: Cell | null): Cell {
    const copy: Cell = { path, container, content: new Map(), freedStep: null, freedReason: null, movedOutLine: source.movedOutLine };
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

function collectFinalValues(program: Program, bindingsByName: Map<string, Binding>): Map<string, number> {
    const finalValues = new Map<string, number>();
    for (const statement of program.body) {
        const cell = statement.kind === "declare" ? bindingsByName.get(statement.name)?.cell : undefined;
        if (cell && !(cell.content instanceof Map) && cell.content.kind === "int") {
            finalValues.set(cell.path, cell.content.value);
        }
    }

    return finalValues;
}
