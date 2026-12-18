// DRAFT from 2026-12-17. This file does not compile. It is `todo-server.automatic-frees.draft.mt`, ported to the model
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
// 1. Three arrows in the whole program: `TodoRow.fromResult`, `Request.parse`, and `findTitle`.
// 2. Two of them point into an owner, so the parameter is a read pointer and the call shows it:
//    `TodoRow.fromResult(*result, row)` and `findTitle(*json)`. A reader sees at the call that something is kept.
// 3. `SqlParameter` is a normal union with a `text` case, and `Request.parse` returns a normal `?Request`.
//    Open points 20.15 and 20.18 of `learning-matcha-systems.draft.mt` do not come up.
// 4. The tasks are unchanged. Each closure takes its connection with `^` and shares only handles.
// 5. No function in the four ports stores a pointer into another parameter, so no arrow stands on a parameter. Only a library function such as `append` on a `List<text>` would need it.


item { Allocator, createPool, OutOfMemory } = import "standard/memory";
item { System, Io, Output, Connection, NetworkError, TaskGroup } = import "standard/io";
item { Database, DatabaseConnection, DatabaseError, QueryResult } = import "standard/database";
item { JsonParser, JsonError, Json, writeQuoted } = import "todo-api-round-trip.draft.mt";


// # Data

// A query parameter. Its `Text` case points into the caller's data. It is a normal union.
item SqlParameter = union {
    Text: text,
    Int: int,
};

// A todo as one row of a query result. The title points into the result, so it is not copied.
item TodoRow = structure {
    id: int;
    title: text;
    completed: boolean;

    // The columns are `id`, `title`, and `completed`, in this order.
    item fromResult(result: *QueryResult, row: int): TodoRow { title -> result } = .{
        id = result.int(row, 0),
        title = result.text(row, 1),
        completed = result.boolean(row, 2),
    };

    item writeJson(self: TodoRow, out: &String, allocator: Allocator): unit ! OutOfMemory = {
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

// Three slices of the read buffer: no part of a request is copied.
item Request = structure {
    method: text;
    path: text;
    body: text;

    // Parses "POST /todos HTTP/1.1\r\nContent-Length: 20\r\n\r\n{...}".
    // Returns `none` while the buffer does not hold the whole request yet. `?T` is planned, not designed.
    item parse(buffer: text): ?Request -> buffer ! RequestError = {
        val header_end = buffer.find("\r\n\r\n");
        if header_end < 0 {
            return none;
        }

        val head = buffer[0..header_end];
        val request_line = head.lineAt(0);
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
item route(request: Request, database: Database, io: Io, response: &String, allocator: Allocator): unit ! RouteError = {
    var db = try database.acquire(io) as .Database; // Fails with `PoolExhausted` when each connection is in use.
    defer db.release(io);                           // A resource: it must go back to the pool exactly once.

    val path = request.path;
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

item listTodos(db: &DatabaseConnection, io: Io, response: &String, allocator: Allocator): unit ! RouteError = {
    val result = try db.query(io, "SELECT id, title, completed FROM todos ORDER BY id", [], allocator) as .Database;

    try writeHead(&response, 200, allocator);
    try response.append("[", allocator);
    var row = 0;
    while row < result.rowCount : row += 1 {
        if row > 0 {
            try response.append(",", allocator);
        }
        try TodoRow.fromResult(*result, row).writeJson(&response, allocator);
    }
    try response.append("]", allocator);
};

item addTodo(body: text, db: &DatabaseConnection, io: Io, response: &String, allocator: Allocator): unit ! RouteError = {
    val json = try JsonParser.parse(body, allocator) as .InvalidJson;
    val title = try findTitle(*json);

    // `title` points into `json`. It goes to the database as a parameter, without a copy.
    val result = try db.query(io,
        "INSERT INTO todos (title, completed) VALUES ($1, false) RETURNING id, title, completed",
        [.Text(title)], allocator) as .Database;

    try writeHead(&response, 201, allocator);
    try TodoRow.fromResult(*result, 0).writeJson(&response, allocator);
};

// Returns a slice of a string inside `json`: the title is never copied.
item findTitle(json: *Json): text -> json ! RouteError = {
    val members = match json {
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

item showTodo(id: int, db: &DatabaseConnection, io: Io, response: &String, allocator: Allocator): unit ! RouteError = {
    val result = try db.query(io, "SELECT id, title, completed FROM todos WHERE id = $1", [.Int(id)], allocator) as .Database;
    if result.rowCount == 0 {
        return .NotFound;
    }

    try writeHead(&response, 200, allocator);
    try TodoRow.fromResult(*result, 0).writeJson(&response, allocator);
};

item completeTodo(id: int, db: &DatabaseConnection, io: Io, response: &String, allocator: Allocator): unit ! RouteError = {
    val result = try db.query(io,
        "UPDATE todos SET completed = true WHERE id = $1 RETURNING id, title, completed",
        [.Int(id)], allocator) as .Database;
    if result.rowCount == 0 {
        return .NotFound;
    }

    try writeHead(&response, 200, allocator);
    try TodoRow.fromResult(*result, 0).writeJson(&response, allocator);
};

item writeHead(response: &String, status: int, allocator: Allocator): unit ! OutOfMemory = {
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
item writeError(response: &String, error: RouteError || RequestError): unit = {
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

        val parsed = Request.parse(buffer) catch (error) { // Points into `buffer`: no copy.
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
// These would be library types behind handles too, the same way as `Database`. Open point 20.7 of `learning-matcha-systems.draft.mt` covers them.
