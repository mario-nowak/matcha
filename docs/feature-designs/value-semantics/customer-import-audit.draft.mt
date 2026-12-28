// DRAFT from 2026-12-15. This file does not compile. It is a paper port of
// `matcha-compiler/examples/customer-import-audit.mt` to the model in `learning-matcha-systems.draft.mt` (now in mario-brain).
// The program does the same work: it reads rows like "C-1001 | starter | 12 | 1", classifies each customer,
// prints the rows that need attention, and prints a summary.
// Open point 20.1 was decided for automatic frees of memory on 2026-12-16. This file keeps the explicit frees
// as a record of the option that was not chosen. The automatic-frees version, `customer-import-audit.automatic-frees.draft.mt`, moved to mario-brain on 2026-12-21. Since 2026-12-20 explicit frees are decided (open point 20.1 in `open-points.draft.mt`), so this file is current again.
//
// What the port shows:
//
// Good:
// 1. Only one allocation: the file content. The original allocates a string for each field of each row
//    (`split`, `trim`) and for each message (`+`). Here a row and its fields are ranges of the content,
//    and messages are written straight to the output.
// 2. `CustomerSubscription` is an alias structure over its row. It costs nothing to create.
//    Its `plan` field points into static memory, because the normalized plan is always a literal.
// 3. The reasons are plain data (`Problem`), not strings. The text is made where it is written.
//    The compiler checks that each problem has a description.
// 4. One `defer` for the whole program. No `errdefer` is needed.
// 5. Only `main` and the writing functions take an `Output`. Classifying a customer cannot do input or output.
//
// Friction:
// 1. The original reads `fields[1]` by index after `split`. Without a list of fields, the port reads the
//    fields in order with a cursor. That is fine for this format, but random access to fields would need
//    a `List<text>`, which is a list of aliases (open point 20.12).
// 2. A row with a bad number now gives an error with its line number. The original panicked.
//    The error set `RowError` and its wrapping into `AuditError` add a few lines.
// 3. `print` with a number needs `out.writeInt`. There is no formatting such as "Total: {}" yet.
// 4. Writing to the output is assumed never to fail, as in the 1BRC port. A real `Output` can fail,
//    for example on a closed pipe. Then each `write` would need a `try`.


item { System, Output, ReadError } = import "standard/io";
item { Allocator, free, OutOfMemory } = import "standard/memory";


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

// An alias structure over one row. Each text field is a range of the row, or a literal.
item CustomerSubscription = alias structure {
    alias customerId: text;
    alias importedPlan: text;
    alias plan: text;
    seats: int;
    active: boolean;

    // A row looks like "C-1001 | starter | 12 | 1".
    // Keeps the imported and the normalized plan, so the audit can show the cleanup of the source data.
    item fromRow(row: text): alias CustomerSubscription ! RowError = {
        alias cursor = Cursor { content = row, position = 0 };
        alias customer_id = try cursor.nextField();
        alias imported_plan = try cursor.nextField();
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
item Cursor = alias structure {
    alias content: text;
    position: int;

    item nextField(&self: Cursor): alias text from self.content ! RowError = {
        val PIPE_BYTE = 124;
        if self.position > self.content.length {
            return .MissingField(.{ position = self.position });
        }
        val start = self.position;
        while self.position < self.content.length and self.content.getByteAt(self.position) != PIPE_BYTE : self.position += 1 {}
        val end = self.position;
        self.position += 1;

        return self.content[start..end].trim(); // `trim` returns a range: no copy.
    };

    item nextNumber(&self: Cursor): int ! RowError = {
        val position = self.position;
        alias field = try self.nextField();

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
    item record(&self: AuditSummary, decision: AuditDecision): unit = match decision {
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

    for row in content.trim().lines() { // `lines` is a generator: each row is a range of `content`.
        line_number += 1;
        alias subscription = CustomerSubscription.fromRow(row) catch (error) {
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
    alias arguments = system.io.arguments();
    if arguments.length != 1 {
        out.write("Usage: customer-import-audit <file>\n");
        return;
    }

    val content = try system.io.readFile(arguments[0], system.allocator) as .Read; // The only allocation.
    defer free(^content);

    val summary = try auditContent(content, out);
    summary.write(out);
};
