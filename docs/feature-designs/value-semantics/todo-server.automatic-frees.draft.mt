// DRAFT from 2026-12-15. This file does not compile. It is `todo-server.draft.mt` with option B of open point 20.1
// in `learning-matcha-systems.draft.mt`: memory is freed automatically, and resources stay explicit.
// Put the two files side by side to compare them. Only the frees differ.
// Open point 20.1 was decided for this option on 2026-12-16, so this is the current version of the program.
// The findings of the port, and each "friction N" in the comments, are in `todo-server.draft.mt`.
//
// The rules of option B:
// 1. An owner that only owns memory (`String`, `List`, and `owning` types built from them) is freed by the
//    compiler at the end of its scope, unless it was moved. An assignment to such a place frees the old value first,
//    so `overwrite` is not needed. `free(^x)` still exists, to free something early.
// 2. A resource (an `opaque owning` type such as `File` or `Connection`) and each future must still be consumed
//    explicitly. For them, `defer`, `errdefer`, and the rule for branches stay as before.
// 3. Allocation stays explicit: each allocation names its allocator, and each `try` stays (open point 20.3).
//
// What changes in this program:
// - 7 lines go away: the `defer free` lines for each query result, the JSON tree, the read buffer, and the response.
// - What stays: `defer db.release(io)`, `defer connection.close(io)`, `defer listener.close(system.io)`, and
//   `defer tasks.awaitAll(system.io)`. A database connection, a network connection, and a task group are resources.
// - The handlers become shorter by one line each. The `try` lines stay.


item { Allocator, createPool, OutOfMemory } = import "standard/memory";
item { System, Io, Output, Connection, NetworkError, TaskGroup } = import "standard/io";
item { Database, DatabaseConnection, DatabaseError, QueryResult } = import "standard/database";
item { JsonParser, JsonError, Json, writeQuoted } = import "todo-api-round-trip.draft.mt";


// # Data

// A query parameter. Its `Text` case points into the caller's data, so the union is an alias union.
item SqlParameter = alias union {
    Text: text,
    Int: int,
};

// A todo as one row of a query result. An alias structure: the title is not copied out of the result.
item TodoRow = alias structure {
    id: int;
    alias title: text;
    completed: boolean;

    // The columns are `id`, `title`, and `completed`, in this order.
    item fromResult(result: QueryResult, row: int): alias TodoRow = .{
        id = result.int(row, 0),
        title = result.text(row, 1),
        completed = result.boolean(row, 2),
    };

    item writeJson(self: TodoRow, &out: String, allocator: Allocator): unit ! OutOfMemory = {
        try out.append("{\"id\":", allocator);
        try out.appendInt(self.id, allocator);
        try out.append(",\"title\":", allocator);
        try writeQuoted(&out, self.title, allocator);
        try out.append(",\"completed\":", allocator);
        try out.append(if self.completed { "true" } else { "false" }, allocator);
        try out.append("}", allocator);
    };
};


// # Requests

item RequestError = error {
    BadRequestLine,
    BadHeader,
    BadContentLength,
    TooLarge,
};

// An alias structure over the read buffer: no part of a request is copied.
item Request = alias structure {
    alias method: text;
    alias path: text;
    alias body: text;

    // Parses "POST /todos HTTP/1.1\r\nContent-Length: 20\r\n\r\n{...}".
    // Returns `none` while the buffer does not hold the whole request yet. `T?` is planned, not designed.
    item parse(buffer: text): alias Request? ! RequestError = {
        val header_end = buffer.find("\r\n\r\n");
        if header_end < 0 {
            return none;
        }

        alias head = buffer[0..header_end];
        alias request_line = head.lineAt(0);
        val first_space = request_line.findByte(' ', 0);
        val second_space = request_line.findByte(' ', first_space + 1);
        if first_space < 0 or second_space < 0 {
            return .BadRequestLine;
        }

        var content_length = 0;
        var is_request_line = true;
        for header in head.lines() { // A generator can only feed a `for` loop, so the first line is skipped by hand.
            if is_request_line {
                is_request_line = false;
                continue;
            }
            val colon = header.findByte(':', 0);
            if colon < 0 {
                return .BadHeader;
            }
            if header[0..colon].equalsIgnoringCase("content-length") {
                content_length = header[colon + 1..].trim().toInt() catch { else => return .BadContentLength };
            }
        }

        val body_start = header_end + 4;
        if buffer.length < body_start + content_length {
            return none; // The body is not complete yet.
        }

        return .{
            method = request_line[0..first_space],
            path = request_line[first_space + 1..second_space],
            body = buffer[body_start..body_start + content_length],
        };
    };
};


// # Routing

// Each failure maps to one status. The match in `writeError` checks that each case has one.
item RouteError = error {
    NotFound,
    MethodNotAllowed,
    InvalidJson: JsonError,
    MissingTitle,
    Database: DatabaseError,
    OutOfMemory,
};

// Takes one connection from the pool for this request, and gives it back at the end.
item route(request: Request, database: Database, io: Io, &response: String, allocator: Allocator): unit ! RouteError = {
    var db = try database.acquire(io) as .Database; // Fails with `PoolExhausted` when each connection is in use.
    defer db.release(io);                           // A resource: it must go back to the pool exactly once.

    alias path = request.path;
    return match {
        path == "/todos" => match request.method {
            "GET" => listTodos(&db, io, &response, allocator),
            "POST" => addTodo(request.body, &db, io, &response, allocator),
            else => .MethodNotAllowed,
        },
        path.startsWith("/todos/") and path.endsWith("/complete") => match request.method {
            "POST" => completeTodo(try parseId(path[7..path.length - 9]), &db, io, &response, allocator),
            else => .MethodNotAllowed,
        },
        path.startsWith("/todos/") => match request.method {
            "GET" => showTodo(try parseId(path[7..path.length]), &db, io, &response, allocator),
            else => .MethodNotAllowed,
        },
        else => .NotFound,
    };
};

item parseId(digits: text): int ! RouteError = digits.toInt() catch { else => return .NotFound };

item listTodos(&db: DatabaseConnection, io: Io, &response: String, allocator: Allocator): unit ! RouteError = {
    val result = try db.query(io, "SELECT id, title, completed FROM todos ORDER BY id", [], allocator) as .Database;

    try writeHead(&response, 200, allocator);
    try response.append("[", allocator);
    var row = 0;
    while row < result.rowCount : row += 1 {
        if row > 0 {
            try response.append(",", allocator);
        }
        try TodoRow.fromResult(result, row).writeJson(&response, allocator);
    }
    try response.append("]", allocator);
};

item addTodo(body: text, &db: DatabaseConnection, io: Io, &response: String, allocator: Allocator): unit ! RouteError = {
    val json = try JsonParser.parse(body, allocator) as .InvalidJson;
    alias title = try findTitle(json);

    // `title` is an alias into `json`. It goes to the database as a parameter, without a copy.
    val result = try db.query(io,
        "INSERT INTO todos (title, completed) VALUES ($1, false) RETURNING id, title, completed",
        [.Text(title)], allocator) as .Database;

    try writeHead(&response, 201, allocator);
    try TodoRow.fromResult(result, 0).writeJson(&response, allocator);
};

// Returns an alias into `json`: the title is never copied.
item findTitle(json: Json): alias text ! RouteError = {
    alias members = match json {
        .Object(members) => members,
        else => return .MissingTitle,
    };
    for member in members {
        if member.key == "title" {
            return match member.value {
                .Text(title) => title,
                else => .MissingTitle,
            };
        }
    }

    return .MissingTitle;
};

item showTodo(id: int, &db: DatabaseConnection, io: Io, &response: String, allocator: Allocator): unit ! RouteError = {
    val result = try db.query(io, "SELECT id, title, completed FROM todos WHERE id = $1", [.Int(id)], allocator) as .Database;
    if result.rowCount == 0 {
        return .NotFound;
    }

    try writeHead(&response, 200, allocator);
    try TodoRow.fromResult(result, 0).writeJson(&response, allocator);
};

item completeTodo(id: int, &db: DatabaseConnection, io: Io, &response: String, allocator: Allocator): unit ! RouteError = {
    val result = try db.query(io,
        "UPDATE todos SET completed = true WHERE id = $1 RETURNING id, title, completed",
        [.Int(id)], allocator) as .Database;
    if result.rowCount == 0 {
        return .NotFound;
    }

    try writeHead(&response, 200, allocator);
    try TodoRow.fromResult(result, 0).writeJson(&response, allocator);
};

item writeHead(&response: String, status: int, allocator: Allocator): unit ! OutOfMemory = {
    try response.append("HTTP/1.1 ", allocator);
    try response.appendInt(status, allocator);
    try response.append(match status {
        200 => " OK",
        201 => " Created",
        else => " Error",
    }, allocator);
    try response.append("\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n", allocator);
};

// Replaces whatever a failed route wrote with an error response. Writing a fixed text cannot need more
// memory than `response` already has, because it is reserved when the connection starts.
item writeError(&response: String, error: RouteError || RequestError): unit = {
    val status_line: text = match error {
        .NotFound => "HTTP/1.1 404 Not Found",
        .MethodNotAllowed => "HTTP/1.1 405 Method Not Allowed",
        .InvalidJson, .MissingTitle, .BadRequestLine, .BadHeader, .BadContentLength => "HTTP/1.1 400 Bad Request",
        .TooLarge => "HTTP/1.1 413 Content Too Large",
        .Database(.PoolExhausted) => "HTTP/1.1 503 Service Unavailable",
        .Database, .OutOfMemory => "HTTP/1.1 500 Internal Server Error",
    };
    response.clear();
    response.appendWithinCapacity(status_line); // Cannot grow, so no allocator and no `try`.
    response.appendWithinCapacity("\r\nConnection: close\r\n\r\n");
};


// # Connections

// Reads one request, routes it, writes one response, and closes the connection.
// It handles each of its own errors, so it cannot fail. That is what the task group requires.
item serveConnection(^connection: Connection, database: Database, io: Io, log: Output, allocator: Allocator): unit = {
    val MAX_REQUEST_BYTES = 65536;
    val RESPONSE_RESERVE_BYTES = 256;
    defer connection.close(io);

    var buffer = String.withCapacity(MAX_REQUEST_BYTES, allocator) catch {
        log.write("Out of memory for a new connection.\n");
        return;
    };
    var response = String.withCapacity(RESPONSE_RESERVE_BYTES, allocator) catch {
        log.write("Out of memory for a new connection.\n");
        return;
    };

    loop {
        if buffer.length == buffer.capacity {
            writeError(&response, .TooLarge);
            break;
        }
        val count = connection.readInto(&buffer, io) catch {
            log.write("A connection failed while reading.\n");
            return;
        };
        if count == 0 {
            return; // The client closed the connection before the request was complete.
        }

        alias parsed = Request.parse(buffer) catch (error) { // An alias into `buffer`: no copy.
            writeError(&response, error);
            break;
        };
        match parsed {
            none => unit, // Read more.
            .Some(request) => {
                route(request, database, io, &response, allocator) catch (error) {
                    writeError(&response, error);
                };
                break;
            },
        };
    }

    connection.writeAll(response, io) catch {
        log.write("A connection failed while writing.\n");
    };
};

item ServerError = error {
    Network: NetworkError,
    Database: DatabaseError,
    OutOfMemory,
};

item main(system: System): unit ! ServerError = {
    val log = system.io.output();
    val request_pool = createPool(1024 * 1024); // Reuses the memory of each request for the next ones.

    // A handle for a pool of ten connections. It lives as long as the program, so it is a plain value.
    val database = try system.io.openDatabase("postgres://localhost/todos", 10) as .Database;

    var listener = try system.io.listen(8080) as .Network;
    defer listener.close(system.io);

    // A task group keeps the tasks it starts and waits for all of them before it is consumed.
    // It is a resource, like a future: forgetting `awaitAll` is a compile error.
    var tasks = TaskGroup.empty();
    defer tasks.awaitAll(system.io);
    log.write("Listening on port 8080\n");

    loop {
        var connection = try listener.accept(system.io) as .Network;
        // An owning closure: `connection` is moved in, and `database`, `system`, `log`, and `request_pool`
        // are plain handles, so they are copied. The task shares nothing that can change.
        try tasks.spawn(system.io, [^connection] () =>
            serveConnection(^connection, database, system.io, log, request_pool), system.allocator);
    }
};


// # What sharing remains
//
// The tasks share three handles: `database`, `log`, and `request_pool`. Each of them names something that
// lives as long as the program, and each library makes its own concurrent use safe, inside the unsafe layer.
// Nothing in this program writes a place that another task reads.
//
// Real servers share a few more things: a cache, metrics counters, or a rate limiter.
// These would be library types behind handles too, the same way as `Database`. Open point 20.7 covers them.
