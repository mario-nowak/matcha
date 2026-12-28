// DRAFT from 2026-12-15. This file does not compile. It is a paper port of
// `matcha-compiler/examples/one-billion-row-challenge` to the model in `learning-matcha-systems.draft.mt` (now in mario-brain).
// The modules of the example are sections of this one file. The program does the same work in the same order.
// Open point 20.1 was decided for automatic frees of memory on 2026-12-16. This file keeps the explicit frees
// as a record of the option that was not chosen. The automatic-frees version, `one-billion-row-challenge.automatic-frees.draft.mt`, moved to mario-brain on 2026-12-21. Since 2026-12-20 explicit frees are decided (open point 20.1 in `open-points.draft.mt`), so this file is current again.
//
// What the port shows:
//
// Good:
// 1. Aliases remove almost all allocations. The original allocates about three strings per line
//    (`split` and two `slice` calls), so about three billion allocations for the full input.
//    Here a line, a station name, and a temperature are ranges into one read buffer.
//    The port allocates the buffer once, the hash table once, and one `String` per new station.
//    Reading allocates nothing: `readInto` fills the buffer that exists.
// 2. The minimal alias rule accepts the hash table as it is. In the `.Empty` arm, `record` writes the
//    union that it matches on. No binding points into the payload, so the write is legal.
// 3. The `System` shows where input and output happen: only `main` and the reader take it.
//    Parsing, hashing, the table, sorting, and formatting have no `Io`, so they cannot do input or output.
// 4. UTF-8 is checked once for each chunk, when the bytes enter the buffer. Lines are ranges and need no check.
// 5. `close` takes the reader apart with destructuring, and `File` can only be consumed by its own `close`.
// 6. `text` and `String` read well. Parameters take `text`, and only stored names are `String`.
//
// Friction:
// 1. `try` before each allocation (open point 20.3). Formatting the result has fifteen `try` lines,
//    because each write into the output `String` can grow it.
// 2. Explicit frees (open point 20.1): `main` needs three `defer` lines, and `open`, `create`, and `record`
//    need one `errdefer` each. That is less than feared, because most values are aliases or plain.
// 3. Error sets: the reader has its own `ReadError`, and `main` wraps it in `MainError`. Fine, but `main`
//    also needs an `OutOfMemory` case for the table and the output.
// 4. A line longer than the buffer cannot be handled. The reader returns `LineTooLong`.
//    The original grew its buffer without limit, by concatenating strings.
// 5. `copy`, `swap`, and `removeFront` work for each element type, so they need generics or intrinsics (open point 20.8).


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

// Parses "-12.3" or "4.5" into tenths. It gets a range of the line, not a copy.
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
// Each write can grow `out`, so each takes the allocator and can fail. See friction 1.
export item writeTemperatureTenths(&out: String, temperature_tenths: int, allocator: Allocator): unit ! OutOfMemory = {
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

// An alias structure: `station` is a range into the line.
export item Measurement = alias structure {
    alias station: text;
    temperature_tenths: int;

    // A line looks like "Hamburg;12.0". The search for ';' starts at the end, where the temperature has at most five bytes.
    item fromLine(line: text): alias Measurement = {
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

item { free } = import "standard/memory";
item { System, File, Io } = import "standard/io";

export item ReadError = error {
    NotFound,
    PermissionDenied,
    InvalidUtf8,
    LineTooLong, // See friction 4.
    OutOfMemory,
};

// Reads a file one chunk at a time into one buffer. The buffer holds the incomplete line of the previous
// chunk at its start, and then the new chunk. `nextLine` returns a range of the buffer.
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

    // Closes the file and frees the buffer. `reader.close(io)` moves the reader without a marker.
    item close(^self: LineReader, io: Io): unit = {
        val .{ file, buffer, .. } = self;
        file.close(io);
        free(^buffer);
    };

    item hasNextLine(&self: LineReader, io: Io): boolean ! ReadError = {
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

    // Call only after `hasNextLine` returned true. The alias stays valid until the next call on the reader.
    // A `text` is read-only, so the caller cannot write into the buffer.
    item nextLine(&self: LineReader): alias text = {
        val start = self.line_start;
        self.line_start = self.line_end + 1;

        return self.buffer[start..self.line_end];
    };

    item readNextChunk(&self: LineReader, io: Io): unit ! ReadError = {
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

    item record(&self: StationStatistics, temperature_tenths: int): unit = {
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
    item writeTo(self: StationStatistics, &out: String, allocator: Allocator): unit ! OutOfMemory = {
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
        errdefer free(^slots);
        try slots.resize(SLOT_COUNT, .Empty, allocator);

        return .{ slots = slots, stations = [] };
    };

    // `station` is a range into the line. The table copies it only for a new station.
    item record(&self: StationTable, station: text, temperature_tenths: int, allocator: Allocator): unit ! OutOfMemory = {
        var slot_index = hashPolynomial(station) % self.slots.length;
        loop {
            match self.slots[slot_index] {
                .Empty => {
                    val name = try String(station, allocator);
                    errdefer free(^name);
                    try self.stations.append(StationStatistics.create(^name, temperature_tenths), allocator);
                    // Writes the union that this `match` looks at. Legal: no binding points into its payload.
                    self.slots[slot_index] = .Station(self.stations.length - 1);
                    return;
                },
                .Station(station_index) => {
                    alias statistics = self.stations[station_index];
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
// (open point 20.6), so this version swaps neighbors. Each swap only exchanges headers.
export item sortStationsByName(&stations: List<StationStatistics>): unit = {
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
    alias arguments = system.io.arguments(); // The runtime owns the arguments, so there is nothing to free.
    if arguments.length != 1 {
        output.write("Usage: main <measurements file>");
        return;
    }

    var table = try StationTable.create(system.allocator);
    defer free(^table);
    var reader = try LineReader.open(arguments[0], system) as .Read;
    defer reader.close(system.io);
    while try reader.hasNextLine(system.io) as .Read {
        alias line = reader.nextLine(); // Locks `reader` until the last use of `line`.
        if line.length > 0 {
            alias measurement = Measurement.fromLine(line);
            try table.record(measurement.station, measurement.temperature_tenths, system.allocator);
        }
    }

    sortStationsByName(&table.stations);

    var out = String.empty();
    defer free(^out);
    try writeResult(&out, table.stations, system.allocator);
    output.write(out);
};

// Was `formatResult`, which collected the parts in a list of strings and joined them.
item writeResult(&out: String, stations: List<StationStatistics>, allocator: Allocator): unit ! OutOfMemory = {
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
