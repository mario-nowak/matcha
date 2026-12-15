// DRAFT from 2026-12-13. This file does not compile. It is a paper port of
// `matcha-compiler/examples/one-billion-row-challenge` to the model in `learning-matcha-systems.draft.mt`.
// The modules of the example are sections of this one file. The program does the same work in the same order.
//
// What the port shows:
//
// Good:
// 1. Aliases remove almost all allocations. The original allocates about three strings per line
//    (`split` and two `slice` calls), so about three billion allocations for the full input.
//    Here a line, a station name, and a temperature are ranges into the read buffer.
//    The port allocates two strings per chunk of 1 MB and one string per new station.
// 2. The minimal alias rule accepts the hash table as it is. In the `.Empty` arm, `record` writes the
//    union that it matches on. No binding points into the payload, so the write is legal. The lock rule of
//    `learning-matcha.draft.mt` would reject it.
// 3. Explicit frees are not tiring here: three `defer` lines in `main`, one `defer` and one `replace` in the reader.
//    Most values are aliases or plain values, and those need no free.
// 4. Insertion sort needs no move out of an element (open point 17.12). It swaps neighbors instead.
// 5. The `System` (section 16 of the draft) shows where input and output happen: only `main` and the reader
//    take it. Parsing, hashing, the table, sorting, and formatting have no `Io`, so they cannot do input or output.
// 6. With an `Io`, the reader holds an open `File` instead of a copy of its path.
//
// Friction:
// 1. A normal structure cannot hold an alias. `Measurement` is an alias structure (section 12 of the draft),
//    so it can hold the station name as a range into the line. A first version used an end index instead.
// 2. Text output needs a growable text buffer. `+` cannot allocate (open point 17.2), and strings are
//    immutable. The port assumes a library type `TextBuffer` (open point 17.19).
// 3. Each call that can grow takes the allocator (open point 17.1, decided). So no structure stores an allocator,
//    and `table.record(...)` shows that it can allocate. The cost is in formatting: each `out.write` can grow,
//    so `writeResult`, `writeTo`, and `writeTemperatureTenths` pass the allocator down to each write.
// 4. `nextLine` changes the reader and returns an alias. An alias from an `&` parameter can write,
//    though `main` only reads it. A form for "changes self, returns a read-only alias" is missing (open point 17.20).
// 5. The repeat literal is needed for a growable array with a count known at run time:
//    `[.Empty; SLOT_COUNT] in allocator`. Section 14 of the draft has it only for fixed arrays (open point 17.2).
// 6. `File` stands for an open file and has only plain fields. It must not copy, and it must be closed exactly once.
//    That needs open point 17.5, option A: a marker that makes it an owning type.
// 7. `readChunk` allocates a new chunk for each read. Reading into an existing buffer needs a mutable buffer (open point 17.19).
// 8. `copy`, `replace`, and `swap` need generics or compiler intrinsics (open point 17.11).
// 9. Opening and reading a file can fail. The port ignores errors, because Matcha has no error design yet (open point 17.17).


// # polynomial_hash.mt (unchanged)

// A polynomial rolling hash over the bytes, with the base 31 like Java's `String.hashCode`.
export item hashPolynomial(text: string): int = {
    val BASE = 31;
    val MODULUS = 1000003;

    var hash = 0;
    var index = 0;
    while index < text.length : index += 1 {
        hash = (hash * BASE + text.getByteAt(index)) % MODULUS;
    }

    return hash;
};


// # temperature.mt

item { TextBuffer } = import "standard/text";

// Parses "-12.3" or "4.5" into tenths. Unchanged, but it now gets a range instead of a copy.
export item parseTemperatureTenths(text: string): int = {
    val MINUS_BYTE = 45;
    val DOT_BYTE = 46;
    val ZERO_BYTE = 48;

    var sign = 1;
    var index = 0;
    if text.getByteAt(0) == MINUS_BYTE {
        sign = -1;
        index = 1;
    }

    var tenths_absolute = 0;
    while index < text.length : index += 1 {
        val byte = text.getByteAt(index);
        if byte != DOT_BYTE {
            tenths_absolute = tenths_absolute * 10 + byte - ZERO_BYTE;
        }
    }

    return sign * tenths_absolute;
};

// Was `formatTemperatureTenths`, which returned a new string. It now writes into a buffer and allocates nothing
// beyond the growth of `out`. Each write can grow `out`, so each takes the allocator. See friction 3.
export item writeTemperatureTenths(&out: TextBuffer, temperature_tenths: int, allocator: Allocator): unit = {
    if temperature_tenths < 0 {
        out.write("-", allocator);
    }
    val tenths_absolute = if temperature_tenths < 0 { -temperature_tenths } else { temperature_tenths };
    out.writeInt(tenths_absolute / 10, allocator);
    out.write(".", allocator);
    out.writeInt(tenths_absolute % 10, allocator);
};

// `divideRoundingHalfUp` and `divideRoundingDown` are unchanged.


// # measurement.mt

// An alias structure: `station` is a range into the line. See friction 1.
export item Measurement = alias structure {
    alias station: string;
    temperature_tenths: int;

    // A line looks like "Hamburg;12.0". The search for ';' starts at the end, where the temperature has at most five bytes.
    item fromLine(line: string): alias Measurement = {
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

item { Allocator, copy, free, replace, concat } = import "standard/memory";
item { System, File } = import "standard/io";
item { findByte } = import "builtin";

// Reads a file one chunk at a time. `buffer` holds the incomplete line of the previous chunk and then the new chunk.
// `nextLine` returns an alias into `buffer`. The original split each chunk into new strings.
// The reader stores no `Io` and no allocator. Each call that reads takes the system.
export item LineReader = structure {
    file: File;
    buffer: string;
    line_start: int; // Start of the next line in `buffer`.
    line_end: int; // End of the next line. `hasNextLine` sets it.
    is_at_end_of_file: boolean;

    item open(path: string, system: System): LineReader = .{
        file = system.io.openFile(path), // Can fail. See friction 9.
        buffer = "", // A literal in static memory. Its free does nothing.
        line_start = 0,
        line_end = 0,
        is_at_end_of_file = false,
    };

    // Closes the file and frees the buffer. `reader.close(system)` moves the reader without a marker.
    // Destructuring takes `self` apart. `..` skips the plain fields.
    item close(^self: LineReader, system: System): unit = {
        val .{ file, buffer, .. } = self;
        system.io.close(^file);
        free(^buffer);
    };

    item hasNextLine(&self: LineReader, system: System): boolean = {
        val NEWLINE_BYTE = 10;
        loop {
            // `findByte` returns -1 when the byte is not found, also when the start is past the end.
            val newline_index = findByte(self.buffer, NEWLINE_BYTE, self.line_start);
            if newline_index >= 0 {
                self.line_end = newline_index;
                return true;
            }
            if self.is_at_end_of_file {
                // The last line has no newline after it. It is empty when the file ends with a newline.
                self.line_end = self.buffer.length;
                return self.line_start < self.buffer.length;
            }
            self.readNextChunk(system);
        }
    };

    // Call only after `hasNextLine` returned true. The alias stays valid until the next call on the reader.
    // It needs no system: it only returns a part of the buffer.
    item nextLine(&self: LineReader): alias string = {
        val start = self.line_start;
        self.line_start = self.line_end + 1;

        return self.buffer[start..self.line_end];
    };

    item readNextChunk(&self: LineReader, system: System): unit = {
        val CHUNK_LENGTH_BYTES = 1048576;
        val chunk = self.file.readChunk(system.io, CHUNK_LENGTH_BYTES, system.allocator); // Can fail. See friction 9.
        defer free(^chunk);
        if chunk.length == 0 {
            self.is_at_end_of_file = true;
            return;
        }

        // The range is the incomplete line. Its last use is in `concat`, so `replace` may write `self.buffer` after it.
        val next_buffer = concat(self.buffer[self.line_start..self.buffer.length], chunk, system.allocator);
        free(replace(&self.buffer, ^next_buffer)); // Open point 17.3: an overwrite needs `replace`.
        self.line_start = 0;
    };
};


// # station_statistics.mt

export item StationStatistics = structure {
    name: string;
    temperature_tenths_minimum: int;
    temperature_tenths_maximum: int;
    temperature_tenths_sum: int;
    measurement_count: int;

    item create(^name: string, temperature_tenths: int): StationStatistics = .{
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
    item writeTo(self: StationStatistics, &out: TextBuffer, allocator: Allocator): unit = {
        out.write(self.name, allocator);
        out.write("=", allocator);
        writeTemperatureTenths(&out, self.temperature_tenths_minimum, allocator);
        out.write("/", allocator);
        writeTemperatureTenths(&out, divideRoundingHalfUp(self.temperature_tenths_sum, self.measurement_count), allocator);
        out.write("/", allocator);
        writeTemperatureTenths(&out, self.temperature_tenths_maximum, allocator);
    };
};


// # station_table.mt

// A slot holds the index of a station in `StationTable.stations`.
item Slot = union { Empty, Station: int };

// A hash table with open addressing and linear probing. `stations` keeps the statistics in insertion order.
export item StationTable = structure {
    slots: Slot[];
    stations: StationStatistics[];

    // 1BRC has at most 10,000 stations, so 16,384 slots keep the table at most 61% full.
    item create(allocator: Allocator): StationTable = {
        val SLOT_COUNT = 16384;

        return .{
            slots = [.Empty; SLOT_COUNT] in allocator, // See friction 5.
            stations = [],
        };
    };

    // `station` is a range into the line. The table copies it only for a new station, with `allocator`.
    // The growth of `stations` uses `allocator` too. See friction 3.
    item record(&self: StationTable, station: string, temperature_tenths: int, allocator: Allocator): unit = {
        var slot_index = hashPolynomial(station) % self.slots.length;
        loop {
            match self.slots[slot_index] {
                .Empty => {
                    // Writes the union that this `match` looks at. Legal: no binding points into its payload.
                    self.slots[slot_index] = .Station(self.stations.length);
                    self.stations.append(StationStatistics.create(copy(station, allocator), temperature_tenths), allocator);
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
// (open point 17.12), so this version swaps neighbors. That writes more, but each swap only exchanges headers.
export item sortStationsByName(&stations: StationStatistics[]): unit = {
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

// `main` gets the system from the runtime. Nothing else in the program can do input or output.
item main(system: System): unit = {
    val output = system.io.output();
    alias arguments = system.io.arguments(); // The runtime owns the arguments, so there is nothing to free.
    if arguments.length != 1 {
        output.write("Usage: main <measurements file>");
        return;
    }

    var table = StationTable.create(system.allocator);
    defer free(^table);
    var reader = LineReader.open(arguments[0], system);
    defer reader.close(system);
    while reader.hasNextLine(system) {
        alias line = reader.nextLine(); // Locks `reader` until the last use of `line`.
        if line.length > 0 {
            alias measurement = Measurement.fromLine(line);
            table.record(measurement.station, measurement.temperature_tenths, system.allocator);
        }
    }

    sortStationsByName(&table.stations);

    var out = TextBuffer.empty();
    defer free(^out);
    writeResult(&out, table.stations, system.allocator);
    output.write(out.text()); // `text` returns an alias: `item text(self: TextBuffer): alias string`.
};

// Was `formatResult`, which collected the parts in a `string[]` and joined them.
item writeResult(&out: TextBuffer, stations: StationStatistics[], allocator: Allocator): unit = {
    out.write("{", allocator);
    var is_first = true;
    for station in stations {
        if not is_first {
            out.write(", ", allocator);
        }
        is_first = false;
        station.writeTo(&out, allocator);
    }
    out.write("}", allocator);
};

// The runtime calls `main` with a `System`.
