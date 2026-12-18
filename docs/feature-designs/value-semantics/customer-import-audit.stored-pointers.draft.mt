// DRAFT from 2026-12-17. This file does not compile. It is `customer-import-audit.automatic-frees.draft.mt`, ported to the model
// with stored pointers. `stored-pointers-findings.md` has the reasoning and the findings of all four ports.
// Put the two files side by side to compare them.
//
// The rules that this port uses:
// 1. There is no `alias` keyword. A pointer is a value with a type: `*T` reads one value, `&T` writes one value,
//    `[]T` is a slice, `&[]T` is a slice that can write, and `text` is a slice of valid UTF-8 bytes.
//    All type signs are on the left: `?Request`, `[]StationStatistics`.
// 2. A structure can hold a pointer in a field. It needs no special kind, so `alias structure` is gone.
// 3. Parameters: `x: T` reads, `x: &T` writes and is called with `f(&x)`, `^x: T` owns and is called with `f(^x)`.
//    A method call takes the pointer that `self` asks for.
// 4. The compiler tracks for each place what it points into. While a pointer is used, nothing may free or move
//    the memory that it points into.
// 5. A function that keeps a pointer says what the pointer points into, with an arrow from the pointer to that
//    memory. After a type, the whole value points there: `): text -> content`. In braces after a type, one field
//    points there: `): Test { firstName -> row }`. The arrow can point at a path, such as `self.content`.
//    The same two forms stand on a `&` parameter that keeps a pointer: `words: &List<text> -> word`.
//    A signature without an arrow keeps nothing. This port writes each arrow, to count them.
//    The compiler could infer the arrows of functions that are not exported.
// 6. `val x = list[0]` is a copy for a plain type and an error for an owning type. `*list[0]` and `&list[0]` point at it.
// 7. Everything else is as in `learning-matcha-systems.draft.mt`: allocators, automatic frees, resources, errors, and `Io`.
//
// Two assumptions that were not discussed:
// a. A `for` or `match` binding reads the element or the payload without a copy.
// b. A function that has a write pointer `out: &String` passes it on as `&out`, so each call that writes shows the `&`.
//
// What the port shows:
// 1. Two arrows in the whole program: `CustomerSubscription.fromRow` and `Cursor.nextField`.
// 2. The cursor is bound with `var`, because its position changes. Before, it had to be an `alias`,
//    although the cursor itself was a new value.
// 3. `nextField` needs an arrow that points at a path: `text -> self.content`. Its result is a slice of what
//    `self.content` points into. It does not point into the cursor. That difference matters: `fromRow` calls
//    `nextField` again while it still uses the first result, and that is only legal if the first result does not
//    block the cursor. The type of the field decides the meaning: `content` is a `text`, so the result points
//    where it points. For a `String` field, the result would point into the string.
// 4. `fromRow` returns a structure with three `text` fields, and the braces say which two come from the row:
//    `CustomerSubscription { customerId -> row, importedPlan -> row }`.
// 5. The `plan` field always holds a literal. A literal lives forever, so it blocks nothing and has no arrow.


item { System, Output, ReadError } = import "standard/io";
item { Allocator, OutOfMemory } = import "standard/memory";


// A problem is plain data. Its text is made only when it is written.
item Problem = union {
    UnknownPlan,
    NonPositiveSeats,
    InactiveWithSeats,
    EnterpriseWithFewSeats,
    BasicWithManySeats,

    item describe(self: Problem): text = match self {
        .UnknownPlan => "unknown imported plan",
        .NonPositiveSeats => "non-positive seat count",
        .InactiveWithSeats => "inactive account still has seats assigned",
        .EnterpriseWithFewSeats => "enterprise account with very low seats",
        .BasicWithManySeats => "basic plan with unusually high seats",
    };
};

// A decision is exactly one of three cases. Only the problem cases carry a reason.
item AuditDecision = union {
    Valid,
    Invalid: Problem,
    Suspicious: Problem,

    item needsAttention(self: AuditDecision): boolean = match self {
        .Valid => false,
        else => true,
    };
};

item RowError = error {
    MissingField: structure { position: int; },
    InvalidNumber: structure { position: int; },
};

// Each text field is a slice of the row, or a literal. A literal lives forever, so it blocks nothing.
item CustomerSubscription = structure {
    customerId: text;
    importedPlan: text;
    plan: text;
    seats: int;
    active: boolean;

    // A row looks like "C-1001 | starter | 12 | 1".
    // Keeps the imported and the normalized plan, so the audit can show the cleanup of the source data.
    item fromRow(row: text): CustomerSubscription { customerId -> row, importedPlan -> row } ! RowError = {
        var cursor = Cursor { content = row, position = 0 };
        val customer_id = try cursor.nextField();
        val imported_plan = try cursor.nextField();
        val seats = try cursor.nextNumber();
        val active = try cursor.nextNumber();

        return .{
            customerId = customer_id,
            importedPlan = imported_plan,
            plan = match imported_plan {
                "basic" => "basic",
                "starter" => "basic",
                "team" => "team",
                "pro" => "team",
                "enterprise" => "enterprise",
                "corp" => "enterprise",
                else => "unknown",
            },
            seats = seats,
            active = active == 1,
        };
    };

    item classify(self: CustomerSubscription): AuditDecision = match {
        self.plan == "unknown" => .Invalid(.UnknownPlan),
        self.seats <= 0 => .Invalid(.NonPositiveSeats),
        self.active == false and self.seats > 0 => .Suspicious(.InactiveWithSeats),
        self.plan == "enterprise" and self.seats < 100 => .Suspicious(.EnterpriseWithFewSeats),
        self.plan == "basic" and self.seats > 50 => .Suspicious(.BasicWithManySeats),
        else => .Valid,
    };

    // Writes "C-1003 [invalid]: unknown imported plan: platinum (plan platinum -> unknown)".
    item writeFinding(self: CustomerSubscription, decision: AuditDecision, out: Output): unit = {
        out.write(self.customerId);
        match decision {
            .Valid => out.write(" [valid]: ok"),
            .Invalid(problem) => {
                out.write(" [invalid]: ");
                out.write(problem.describe());
            },
            .Suspicious(problem) => {
                out.write(" [suspicious]: ");
                out.write(problem.describe());
            },
        };
        if decision == .Invalid(.UnknownPlan) {
            out.write(": ");
            out.write(self.importedPlan);
        }
        if self.importedPlan != self.plan {
            out.write(" (plan ");
            out.write(self.importedPlan);
            out.write(" -> ");
            out.write(self.plan);
            out.write(")");
        }
        out.write("\n");
    };
};

// Reads the fields of a row in order. The original used `split("|")` and `trim()`, which allocate.
item Cursor = structure {
    content: text;
    position: int;

    // The result is a slice of what `self.content` points into. It does not point into the cursor itself,
    // so the caller can call `nextField` again while it still uses the first result. See finding 3.
    item nextField(self: &Cursor): text -> self.content ! RowError = {
        val PIPE_BYTE = 124;
        if self.position > self.content.length {
            return .MissingField(.{ position = self.position });
        }
        val start = self.position;
        while self.position < self.content.length and self.content.getByteAt(self.position) != PIPE_BYTE : self.position += 1 {}
        val end = self.position;
        self.position += 1;

        return self.content[start..end].trim(); // `trim` returns a slice: no copy.
    };

    item nextNumber(self: &Cursor): int ! RowError = {
        val position = self.position;
        val field = try self.nextField();

        return field.toInt() catch {
            .InvalidNumber => return .InvalidNumber(.{ position = position }),
        };
    };
};

// A plain structure: four counters.
item AuditSummary = structure {
    valid: int;
    invalid: int;
    suspicious: int;

    item empty(): AuditSummary = .{ valid = 0, invalid = 0, suspicious = 0 };

    // The match is exhaustive, so a new decision case cannot be silently miscounted.
    item record(self: &AuditSummary, decision: AuditDecision): unit = match decision {
        .Valid => {
            self.valid += 1;
        },
        .Invalid => {
            self.invalid += 1;
        },
        .Suspicious => {
            self.suspicious += 1;
        },
    };

    item write(self: AuditSummary, out: Output): unit = {
        out.write("Total: ");
        out.writeInt(self.valid + self.invalid + self.suspicious);
        out.write("\nValid: ");
        out.writeInt(self.valid);
        out.write("\nInvalid: ");
        out.writeInt(self.invalid);
        out.write("\nSuspicious: ");
        out.writeInt(self.suspicious);
        out.write("\n");
    };
};

item AuditError = error {
    Read: ReadError,
    Row: structure { line: int; error: RowError; },
    OutOfMemory,
};

// Takes the content, not the path, so it cannot do input. It can only write findings.
item auditContent(content: text, out: Output): AuditSummary ! AuditError = {
    var summary = AuditSummary.empty();
    var line_number = 0;

    for row in content.trim().lines() { // `lines` is a generator: each row is a slice of `content`.
        line_number += 1;
        val subscription = CustomerSubscription.fromRow(row) catch (error) {
            return .Row(.{ line = line_number, error = error });
        };
        val decision = subscription.classify();
        summary.record(decision);

        if decision.needsAttention() {
            subscription.writeFinding(decision, out);
        }
    }

    return summary;
};

item main(system: System): unit ! AuditError = {
    val out = system.io.output();
    val arguments = system.io.arguments();
    if arguments.length != 1 {
        out.write("Usage: customer-import-audit <file>\n");
        return;
    }

    val content = try system.io.readFile(arguments[0], system.allocator) as .Read; // The only allocation.

    val summary = try auditContent(content, out);
    summary.write(out);
};
