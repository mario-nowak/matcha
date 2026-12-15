// DRAFT from 2026-12-15. This file does not compile. It is `todo-server.draft.mt` with option B of open point 20.1
// in `learning-matcha-systems.draft.mt`: memory is freed automatically, and resources stay explicit.
// Put the two files side by side to compare them. Only the frees differ.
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
// - 4 lines go away: the `defer free` lines for the JSON tree, the read buffer, the response, and the store.
// - What stays: `defer connection.close(io)` and `defer listener.close(system.io)`, because connections are resources.
// - The friction about freeing for each request mostly disappears. An arena (open point 20.2) would still
//   make each request cheaper, but the code no longer needs it to read well.


item { Allocator, createPool, OutOfMemory } = import "standard/memory";
item { System, Io, Listener, Connection, NetworkError } = import "standard/io";
item { Json, JsonParser, JsonError, writeQuoted } = import "todo-api-round-trip.draft.mt";


// # Data

item Todo = owning structure {
    id: int;
    title: String;
    completed: boolean;

    item writeJson(self: Todo, &out: String, allocator: Allocator): unit ! OutOfMemory = {
        try out.append("{\"id\":", allocator);
        try out.appendInt(self.id, allocator);
        try out.append(",\"title\":", allocator);
        try writeQuoted(&out, self.title, allocator);
        try out.append(",\"completed\":", allocator);
        try out.append(if self.completed { "true" } else { "false" }, allocator);
        try out.append("}", allocator);
    };
};

// Owned by `main`. It lives as long as the server.
item TodoStore = owning structure {
    todos: List<Todo>;
    next_id: int;

    item add(&self: TodoStore, ^title: String, allocator: Allocator): int ! OutOfMemory = {
        val id = self.next_id;
        try self.todos.append(.{ id = id, title = title, completed = false }, allocator);
        self.next_id += 1;

        return id;
    };

    // Returns -1 when there is no todo with this id.
    item indexOf(self: TodoStore, id: int): int = self.todos.findIndex((todo) => todo.id == id);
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
    OutOfMemory,
};

// Writes the whole response into `response`. No `Io`: this can be tested without a network.
item route(request: Request, &store: TodoStore, &response: String, allocator: Allocator): unit ! RouteError = {
    alias path = request.path;
    return match {
        path == "/todos" => match request.method {
            "GET" => listTodos(store, &response, allocator),
            "POST" => addTodo(request.body, &store, &response, allocator),
            else => .MethodNotAllowed,
        },
        path.startsWith("/todos/") and path.endsWith("/complete") => match request.method {
            "POST" => completeTodo(try parseId(path[7..path.length - 9]), &store, &response, allocator),
            else => .MethodNotAllowed,
        },
        path.startsWith("/todos/") => match request.method {
            "GET" => showTodo(try parseId(path[7..path.length]), store, &response, allocator),
            else => .MethodNotAllowed,
        },
        else => .NotFound,
    };
};

item parseId(digits: text): int ! RouteError = digits.toInt() catch { else => return .NotFound };

// A read parameter: listing cannot change the store.
item listTodos(store: TodoStore, &response: String, allocator: Allocator): unit ! RouteError = {
    try writeHead(&response, 200, allocator);
    try response.append("[", allocator);
    var is_first = true;
    for todo in store.todos {
        if not is_first {
            try response.append(",", allocator);
        }
        is_first = false;
        try todo.writeJson(&response, allocator);
    }
    try response.append("]", allocator);
};

item addTodo(body: text, &store: TodoStore, &response: String, allocator: Allocator): unit ! RouteError = {
    val json = try JsonParser.parse(body, allocator) as .InvalidJson;

    alias title = try findTitle(json);
    val id = try store.add(try String(title, allocator), allocator);

    try writeHead(&response, 201, allocator);
    try store.todos[store.indexOf(id)].writeJson(&response, allocator);
};

// Returns an alias into `json`: the title is not copied until the store keeps it.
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

item showTodo(id: int, store: TodoStore, &response: String, allocator: Allocator): unit ! RouteError = {
    val index = store.indexOf(id);
    if index < 0 {
        return .NotFound;
    }
    try writeHead(&response, 200, allocator);
    try store.todos[index].writeJson(&response, allocator);
};

item completeTodo(id: int, &store: TodoStore, &response: String, allocator: Allocator): unit ! RouteError = {
    val index = store.indexOf(id);
    if index < 0 {
        return .NotFound;
    }
    alias todo = store.todos[index];
    todo.completed = true;
    try writeHead(&response, 200, allocator);
    try todo.writeJson(&response, allocator);
};

item writeHead(&response: String, status: int, allocator: Allocator): unit ! OutOfMemory = {
    try response.append("HTTP/1.1 ", allocator);
    try response.appendInt(status, allocator);
    try response.append(match status {
        200 => " OK",
        201 => " Created",
        400 => " Bad Request",
        404 => " Not Found",
        405 => " Method Not Allowed",
        413 => " Content Too Large",
        else => " Internal Server Error",
    }, allocator);
    try response.append("\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n", allocator);
};

// Replaces whatever a failed route wrote with an error response. Writing a fixed text cannot need more
// memory than `response` already has, because it is reserved when the connection starts.
item writeError(&response: String, error: RouteError || RequestError): unit = {
    val status_and_body: text = match error {
        .NotFound => "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n",
        .MethodNotAllowed => "HTTP/1.1 405 Method Not Allowed\r\nConnection: close\r\n\r\n",
        .InvalidJson, .MissingTitle, .BadRequestLine, .BadHeader, .BadContentLength =>
            "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n",
        .TooLarge => "HTTP/1.1 413 Content Too Large\r\nConnection: close\r\n\r\n",
        .OutOfMemory => "HTTP/1.1 500 Internal Server Error\r\nConnection: close\r\n\r\n",
    };
    response.clear();
    response.appendWithinCapacity(status_and_body); // Cannot grow, so no allocator and no `try`.
};


// # Connections

item ServerError = error {
    Network: NetworkError,
    OutOfMemory,
};

// Reads one request, routes it, writes one response. The only function that does input or output.
item serveConnection(^connection: Connection, &store: TodoStore, io: Io, allocator: Allocator): unit ! ServerError = {
    val MAX_REQUEST_BYTES = 65536;
    val RESPONSE_RESERVE_BYTES = 256;
    defer connection.close(io);

    var buffer = try String.withCapacity(MAX_REQUEST_BYTES, allocator);
    var response = try String.withCapacity(RESPONSE_RESERVE_BYTES, allocator);

    loop {
        if buffer.length == buffer.capacity {
            writeError(&response, .TooLarge);
            break;
        }
        val count = try connection.readInto(&buffer, io) as .Network;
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
                route(request, &store, &response, allocator) catch (error) {
                    writeError(&response, error);
                };
                break;
            },
        };
    }

    try connection.writeAll(response, io) as .Network;
};

item main(system: System): unit ! ServerError = {
    val out = system.io.output();
    val request_pool = createPool(1024 * 1024); // Reuses the memory of each request for the next one.

    var store = TodoStore { todos = [], next_id = 1 };

    var listener = try system.io.listen(8080) as .Network;
    defer listener.close(system.io);
    out.write("Listening on port 8080\n");

    loop {
        var connection = try listener.accept(system.io) as .Network;
        serveConnection(^connection, &store, system.io, request_pool) catch (error) {
            out.write("A connection failed.\n"); // The server keeps running.
        };
    }
};


// # Concurrency: the gap
//
// The natural next step serves each connection in its own task:
//     loop {
//         var connection = try listener.accept(system.io) as .Network;
//         var task = system.io.async([^connection, &store] () =>
//             serveConnection(^connection, &store, system.io, request_pool));
//         // error: the future `task` can write `store`, and the next round of the loop starts another
//         // future that writes `store` too. The overlap rule allows only one of them.
//     }
// It also never awaits `task`, which the linear rule rejects as well.
//
// Three ways forward, all part of open point 20.7:
// 1. One task owns the store, and connection tasks send it messages through a queue. Each message carries
//    the parsed request as moved values, and the answer comes back through a second queue.
//    It needs a `Queue` type that several tasks can use at once, which lives in the unsafe layer.
// 2. A lock type that owns the store and gives out one `&store` at a time. The same unsafe layer applies.
// 3. Copies: each task works on its own data, and the store is only read. That does not fit a store
//    that changes.
// Option 1 matches the model best: no state is shared, and every value that crosses between tasks moves.
