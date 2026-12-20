// DRAFT from 2026-12-20. This file does not compile. It is the automatic-frees version of
// `log-export.explicit-frees.draft.mt`. It uses option B of open point 20.1: the compiler frees memory automatically.
// Resources stay explicit. Put the two files side by side to compare them. Only the frees differ.
//
// A request handler that exports log files:
//     GET /logs?days=3    sends the logs of the last 3 days, one file for each day
// It opens all files first, so a missing day fails before anything is sent.
//
// The rules this file assumes, beyond draft2:
// 1. The compiler frees an owner that only owns memory at the end of its scope, unless it was moved.
//    This covers `List`, `String`, `Arena`, and structures of them. `free(^x)` still frees something early.
// 2. A resource must still be consumed on each path: moved, or closed by its own destructor.
//    `File`, `Connection`, and `Listener` are resources. A `List<File>` holds resources, so it is consumed too.
//    An owner that owns nothing (`int`, `text`, `*T`, a structure of them) may disappear.
// 3. A destructor cannot fail. Work that can fail, such as `flush`, is a separate method that keeps the value alive.
// 4. `defer` runs on each exit of the block, `errdefer` only on an exit through an error.
// 5. An arena is memory, so the compiler frees it at the end of its scope. A value from an arena is a reference
//    to a new place in the arena, written `-> new arena`. It needs no free.
//    The arena cannot be freed while such a value is in use.
// 6. `drain(^list)` consumes a list and moves each element out. Each iteration must consume its element.
// 7. Allocation stays explicit. Each allocation names its allocator, and each `try` stays.
//
// What changes in this program:
// - 2 lines go away: `defer free(^scratch)` and `defer free(^body)`.
// - What stays: the `errdefer` and `defer` loops that close each `File`, and `defer connection.close()`.
// - `reserve` and `appendWithinCapacity` stay. They make sure that an open `File` always has a place.

item { Allocator, Arena, OutOfMemory } = import "standard/memory";
item { Io, File, Connection, Listener, IoError } = import "standard/io";
item { format, toInt } = import "standard/text";

item RequestError = error {
    BadRequest,
    NotFound,
};

item Request = structure {
    days: int;
};

item parseRequest(bytes: []byte): Request ! RequestError = {
    val line = validateText(bytes) catch { // line -> bytes[_]
        else => return .BadRequest
    };
    if not line.startsWith("GET /logs?days=") {
        return .NotFound;
    }
    val days = line["GET /logs?days=".length..].trim().toInt() catch {
        else => return .BadRequest
    };
    if days < 1 or days > 30 {
        return .BadRequest;
    }
    return Request { days = days };
};

// Returns an owner, so each exit through an error must give back what it opened so far.
item openLogs(days: int, scratch: *Arena, io: Io, allocator: Allocator): List<File> ! IoError || OutOfMemory = {
    var files = List<File>.empty(allocator);
    // On an error, close what is open, then free the list.
    errdefer for ^file in drain(^files) {
        file.close();
    };
    for day in 0..days {
        val name = try format(scratch, "logs/day-{}.txt", day); // text -> new scratch.*
        try files.reserve(1);                  // May fail. Nothing is open yet, so nothing is stuck.
        val file = try io.open(name);          // `name` is no longer used after this line.
        files.appendWithinCapacity(^file);     // Cannot fail, so `file` always has a place.
    }
    return files;
};

item handle(connection: &Connection, io: Io, allocator: Allocator): unit ! RequestError || IoError || OutOfMemory = {
    var buffer: [4096]byte;
    val count = try connection.*.readInto(buffer[..]);
    val request = try parseRequest(buffer[0..count]);

    var scratch = try Arena(allocator);

    var files = try openLogs(request.days, *scratch, io, allocator);
    defer for ^file in drain(^files) {
        file.close();
    };

    var body = String.empty(allocator);
    for file in files.mutableItems() {
        try file.*.readAllInto(&body);
    }
    try connection.*.writeAll(body.asText());
};

item serve(listener: &Listener, io: Io, allocator: Allocator): unit = {
    while true {
        var connection = listener.*.accept() catch {
            else => continue
        };
        defer connection.close();              // Cannot fail.
        handle(&connection, io, allocator) catch (error) {
            val status: text = match error {
                .BadRequest => "400 Bad Request",
                .NotFound => "404 Not Found",
                .OutOfMemory => "503 Service Unavailable",
                else => "500 Internal Server Error",
            };
            connection.writeAll(status) catch {
                else => {}
            };
        };
    }
};
