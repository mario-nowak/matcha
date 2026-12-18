// DRAFT from 2026-12-17. This file does not compile. It is `one-billion-row-challenge.automatic-frees.draft.mt`, ported to the model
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
// 1. Two arrows in the whole program: `Measurement.fromLine` and `LineReader.nextLine`.
// 2. `Measurement` is a normal structure. Nothing else about it changes.
// 3. `nextLine` writes its reader and returns a slice of its buffer: `text -> self.buffer`. The caller's reader is
//    blocked while the line is used, as before.
// 4. In `StationTable.record`, the write to an element is now visible: `&self.stations[station_index]`.
//    Before, `alias statistics = ...` could write because `self` could, and the line did not show it.
// 5. Nothing became harder. About twenty lines change, and most of them only move the `&` of `self`.


// # polynomial_hash.mt

// A polynomial rolling hash over the bytes, with the base 31 like Java's `String.hashCode`.
export item hashPolynomial(content: text): int = {
    val BASE = 31;
    val MODULUS = 1000003;

    var hash = 0;
    var index = 0;
    while index < content.length : index += 1 {
        hash = (hash * BASE + content.getByteAt(index)) % MODULUS;
    }

    return hash;
};


// # temperature.mt

item { Allocator, OutOfMemory } = import "standard/memory";

// Parses "-12.3" or "4.5" into tenths. It gets a slice of the line, not a copy.
export item parseTemperatureTenths(content: text): int = {
    val MINUS_BYTE = 45;
    val DOT_BYTE = 46;
    val ZERO_BYTE = 48;

    var sign = 1;
    var index = 0;
    if content.getByteAt(0) == MINUS_BYTE {
        sign = -1;
        index = 1;
    }

    var tenths_absolute = 0;
    while index < content.length : index += 1 {
        val byte = content.getByteAt(index);
        if byte != DOT_BYTE {
            tenths_absolute = tenths_absolute * 10 + byte - ZERO_BYTE;
        }
    }

    return sign * tenths_absolute;
};

// Was `formatTemperatureTenths`, which returned a new string. It now writes into `out`.
// Each write can grow `out`, so each takes the allocator and can fail. See friction 1 in `one-billion-row-challenge.draft.mt`.
export item writeTemperatureTenths(out: &String, temperature_tenths: int, allocator: Allocator): unit ! OutOfMemory = {
    if temperature_tenths < 0 {
        try out.append("-", allocator);
    }
    val tenths_absolute = if temperature_tenths < 0 { -temperature_tenths } else { temperature_tenths };
    try out.appendInt(tenths_absolute / 10, allocator);
    try out.append(".", allocator);
    try out.appendInt(tenths_absolute % 10, allocator);
};

// `divideRoundingHalfUp` and `divideRoundingDown` are unchanged.


// # measurement.mt

// `station` is a slice of the line. A `Measurement` is a normal value. While it is used, it blocks what the line points into.
export item Measurement = structure {
    station: text;
    temperature_tenths: int;

    // A line looks like "Hamburg;12.0". The search for ';' starts at the end, where the temperature has at most five bytes.
    item fromLine(line: text): Measurement -> line = {
        val SEMICOLON_BYTE = 59;
        var separator_index = line.length - 1;
        while line.getByteAt(separator_index) != SEMICOLON_BYTE {
            separator_index -= 1;
        }

        return .{
            station = line[0..separator_index],
            temperature_tenths = parseTemperatureTenths(line[separator_index + 1..line.length]),
        };
    };
};


// # line_reader.mt

item { System, File, Io } = import "standard/io";

export item ReadError = error {
    NotFound,
    PermissionDenied,
    InvalidUtf8,
    LineTooLong, // See friction 4 in `one-billion-row-challenge.draft.mt`.
    OutOfMemory,
};

// Reads a file one chunk at a time into one buffer. The buffer holds the incomplete line of the previous
// chunk at its start, and then the new chunk. `nextLine` returns a slice of the buffer.
// The original split each chunk into new strings.
export item LineReader = owning structure {
    file: File;
    buffer: String;
    line_start: int; // Start of the next line in `buffer`.
    line_end: int; // End of the next line. `hasNextLine` sets it.
    is_at_end_of_file: boolean;

    item open(path: text, system: System): LineReader ! ReadError = {
        val CHUNK_LENGTH_BYTES = 1048576;
        var file = try system.io.openFile(path);
        errdefer file.close(system.io);
        val buffer = try String.withCapacity(CHUNK_LENGTH_BYTES, system.allocator); // The only allocation.

        return .{
            file = file,
            buffer = buffer,
            line_start = 0,
            line_end = 0,
            is_at_end_of_file = false,
        };
    };

    // Closes the file. `reader.close(io)` moves the reader without a marker. The buffer is freed automatically.
    item close(^self: LineReader, io: Io): unit = {
        val .{ file, .. } = self;
        file.close(io);
    };

    item hasNextLine(self: &LineReader, io: Io): boolean ! ReadError = {
        val NEWLINE_BYTE = 10;
        loop {
            // `findByte` returns -1 when the byte is not found, also when the start is past the end.
            val newline_index = self.buffer.findByte(NEWLINE_BYTE, self.line_start);
            if newline_index >= 0 {
                self.line_end = newline_index;
                return true;
            }
            if self.is_at_end_of_file {
                // The last line has no newline after it. It is empty when the file ends with a newline.
                self.line_end = self.buffer.length;
                return self.line_start < self.buffer.length;
            }
            try self.readNextChunk(io);
        }
    };

    // Call only after `hasNextLine` returned true. The result points into the buffer of the reader,
    // so the reader is blocked while the result is used.
    // A `text` is read-only, so the caller cannot write into the buffer.
    item nextLine(self: &LineReader): text -> self.buffer = {
        val start = self.line_start;
        self.line_start = self.line_end + 1;

        return self.buffer[start..self.line_end];
    };

    item readNextChunk(self: &LineReader, io: Io): unit ! ReadError = {
        // Moves the incomplete line to the start of the buffer. It shifts bytes and never grows the buffer.
        self.buffer.removeFront(self.line_start);
        self.line_start = 0;
        if self.buffer.length == self.buffer.capacity {
            return .LineTooLong;
        }

        // Fills the free capacity. It checks UTF-8 and stops before a character that the chunk cuts in half.
        val count = try self.file.readInto(&self.buffer, io);
        if count == 0 {
            self.is_at_end_of_file = true;
        }
    };
};


// # station_statistics.mt

export item StationStatistics = owning structure {
    name: String;
    temperature_tenths_minimum: int;
    temperature_tenths_maximum: int;
    temperature_tenths_sum: int;
    measurement_count: int;

    item create(^name: String, temperature_tenths: int): StationStatistics = .{
        name = name,
        temperature_tenths_minimum = temperature_tenths,
        temperature_tenths_maximum = temperature_tenths,
        temperature_tenths_sum = temperature_tenths,
        measurement_count = 1,
    };

    item record(self: &StationStatistics, temperature_tenths: int): unit = {
        if temperature_tenths < self.temperature_tenths_minimum {
            self.temperature_tenths_minimum = temperature_tenths;
        }
        if temperature_tenths > self.temperature_tenths_maximum {
            self.temperature_tenths_maximum = temperature_tenths;
        }
        self.temperature_tenths_sum += temperature_tenths;
        self.measurement_count += 1;
    };

    // Writes "Hamburg=-23.0/18.0/59.2", which is minimum/mean/maximum. Was `format`, which built a new string with `+`.
    item writeTo(self: StationStatistics, out: &String, allocator: Allocator): unit ! OutOfMemory = {
        try out.append(self.name, allocator);
        try out.append("=", allocator);
        try writeTemperatureTenths(&out, self.temperature_tenths_minimum, allocator);
        try out.append("/", allocator);
        try writeTemperatureTenths(&out, divideRoundingHalfUp(self.temperature_tenths_sum, self.measurement_count), allocator);
        try out.append("/", allocator);
        try writeTemperatureTenths(&out, self.temperature_tenths_maximum, allocator);
    };
};


// # station_table.mt

// A slot holds the index of a station in `StationTable.stations`.
item Slot = union { Empty, Station: int };

// A hash table with open addressing and linear probing. `stations` keeps the statistics in insertion order.
export item StationTable = owning structure {
    slots: List<Slot>;
    stations: List<StationStatistics>;

    // 1BRC has at most 10,000 stations, so 16,384 slots keep the table at most 61% full.
    item create(allocator: Allocator): StationTable ! OutOfMemory = {
        val SLOT_COUNT = 16384;
        var slots: List<Slot> = [];
        try slots.resize(SLOT_COUNT, .Empty, allocator);

        return .{ slots = slots, stations = [] };
    };

    // `station` is a slice into the line. The table copies it only for a new station.
    item record(self: &StationTable, station: text, temperature_tenths: int, allocator: Allocator): unit ! OutOfMemory = {
        var slot_index = hashPolynomial(station) % self.slots.length;
        loop {
            match self.slots[slot_index] {
                .Empty => {
                    val name = try String(station, allocator);
                    try self.stations.append(StationStatistics.create(^name, temperature_tenths), allocator);
                    // Writes the union that this `match` looks at. Legal: no binding points into its payload.
                    self.slots[slot_index] = .Station(self.stations.length - 1);
                    return;
                },
                .Station(station_index) => {
                    // A write pointer to the element. Without the `&`, this is an error: an owner cannot be copied out.
                    val statistics = &self.stations[station_index];
                    if statistics.name == station {
                        statistics.record(temperature_tenths);
                        return;
                    }
                },
            };
            slot_index = (slot_index + 1) % self.slots.length;
        }
    };
};


// # station_sorting.mt

// Sorts in place, byte by byte by name. Insertion sort is O(n²), which is fast enough for at most 10,000 stations.
// The original moved `stations[index]` out and shifted the others. Moving out of an element is forbidden
// (open point 20.6 of `learning-matcha-systems.draft.mt`), so this version swaps neighbors. Each swap only exchanges headers.
export item sortStationsByName(stations: &List<StationStatistics>): unit = {
    var index = 1;
    while index < stations.length : index += 1 {
        var position = index;
        while position > 0 and stations[position - 1].name > stations[position].name {
            stations.swap(position - 1, position);
            position -= 1;
        }
    }
};


// # main.mt

item MainError = error {
    Read: ReadError,
    OutOfMemory,
};

// `main` gets the system from the runtime. Nothing else in the program can do input or output.
// If it returns an error, the runtime prints the case and exits with status 1.
item main(system: System): unit ! MainError = {
    val output = system.io.output();
    val arguments = system.io.arguments(); // The runtime owns the arguments, so there is nothing to free.
    if arguments.length != 1 {
        output.write("Usage: main <measurements file>");
        return;
    }

    var table = try StationTable.create(system.allocator);
    var reader = try LineReader.open(arguments[0], system) as .Read;
    defer reader.close(system.io);
    while try reader.hasNextLine(system.io) as .Read {
        val line = reader.nextLine(); // `line` points into `reader`, so `reader` is blocked until the last use of `line`.
        if line.length > 0 {
            val measurement = Measurement.fromLine(line);
            try table.record(measurement.station, measurement.temperature_tenths, system.allocator);
        }
    }

    sortStationsByName(&table.stations);

    var out = String.empty();
    try writeResult(&out, table.stations, system.allocator);
    output.write(out);
};

// Was `formatResult`, which collected the parts in a list of strings and joined them.
item writeResult(out: &String, stations: []StationStatistics, allocator: Allocator): unit ! OutOfMemory = {
    try out.append("{", allocator);
    var is_first = true;
    for station in stations {
        if not is_first {
            try out.append(", ", allocator);
        }
        is_first = false;
        try station.writeTo(&out, allocator);
    }
    try out.append("}", allocator);
};

// The runtime calls `main` with a `System`.
