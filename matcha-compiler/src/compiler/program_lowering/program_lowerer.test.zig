const std = @import("std");
const printLoweredProgram = @import("testing").printLoweredProgram;
const setupProgramLowererFixture = @import("testing").setupProgramLowererFixture;
const expect = @import("testing").expect;

pub const ProgramLowerer = struct {
    pub const lowerProgram = struct {
        pub const values = struct {
            test "copies a whole structure into the new binding" {
                const source =
                    \\item Point = structure { x: i64; y: i64; };
                    \\item main(): unit = {
                    \\    val point = Point { x = 1, y = 2 };
                    \\    val copied = point;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  val point: Point
                    \\  val copied: Point
                    \\block0:
                    \\  t0 = Point(1, 2)
                    \\  store point, t0
                    \\  t1 = copy point
                    \\  store copied, t1
                    \\  return unit
                    \\
                );
            }

            test "lists structure fields in the order of the type but computes them in the order of the source" {
                const source =
                    \\item one(): i64 = 1;
                    \\item two(): i64 = 2;
                    \\item Point = structure { x: i64; y: i64; };
                    \\item main(): unit = {
                    \\    val point = Point { y = two(), x = one() };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function one(): i64
                    \\block0:
                    \\  return 1
                    \\
                    \\function two(): i64
                    \\block0:
                    \\  return 2
                    \\
                    \\function main(): unit
                    \\  val point: Point
                    \\block0:
                    \\  t0 = call two()
                    \\  t1 = call one()
                    \\  t2 = Point(t1, t0)
                    \\  store point, t2
                    \\  return unit
                    \\
                );
            }

            test "computes the operands of a binary expression from left to right" {
                const source =
                    \\item one(): i64 = 1;
                    \\item two(): i64 = 2;
                    \\item main(): unit = {
                    \\    val sum = one() + two() * 3;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function one(): i64
                    \\block0:
                    \\  return 1
                    \\
                    \\function two(): i64
                    \\block0:
                    \\  return 2
                    \\
                    \\function main(): unit
                    \\  val sum: i64
                    \\block0:
                    \\  t0 = call one()
                    \\  t1 = call two()
                    \\  t2 = multiply t1, 3
                    \\  t3 = add t0, t2
                    \\  store sum, t3
                    \\  return unit
                    \\
                );
            }

            test "uses the declared length for the length of an array" {
                const source =
                    \\item main(): unit = {
                    \\    val numbers = [1, 2, 3];
                    \\    val length = numbers.length;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  val numbers: [3]i64
                    \\  val length: i64
                    \\block0:
                    \\  t0 = [1, 2, 3]
                    \\  store numbers, t0
                    \\  store length, 3
                    \\  return unit
                    \\
                );
            }

            test "uses one constant for a negated literal" {
                const source =
                    \\item main(): unit = {
                    \\    val smallest: i8 = -128;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  val smallest: i8
                    \\block0:
                    \\  store smallest, -128
                    \\  return unit
                    \\
                );
            }

            test "copies a slice before it computes the index" {
                const source =
                    \\item main(): unit = {
                    \\    val name = "Ada";
                    \\    val first = name[0];
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  val name: []u8
                    \\  val first: u8
                    \\block0:
                    \\  t0 = "Ada"
                    \\  store name, t0
                    \\  t1 = copy name
                    \\  t2 = slice_length t1
                    \\  check_index 0, t2
                    \\  t3 = copy t1[0]
                    \\  store first, t3
                    \\  return unit
                    \\
                );
            }

            test "uses the length as the end of a range without an end" {
                const source =
                    \\item rest(text: []u8, start: i64): []u8 = text[start..];
                    \\item main(): unit = unit;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function rest(text: []u8, start: i64): []u8
                    \\block0:
                    \\  t0 = copy text
                    \\  t1 = slice_length t0
                    \\  t2 = copy start
                    \\  check_range t2..t1, t1
                    \\  t3 = part t0[t2..t1]
                    \\  return t3
                    \\
                    \\function main(): unit
                    \\block0:
                    \\  return unit
                    \\
                );
            }

            test "borrows the receiver of a method that writes" {
                const source =
                    \\item Counter = structure {
                    \\    count: i64;
                    \\    item set(self: &Counter, count: i64): unit = { self.*.count = count; };
                    \\};
                    \\item main(): unit = {
                    \\    var counter = Counter { count = 1 };
                    \\    counter.set(2);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function Counter.set(self: &Counter, count: i64): unit
                    \\block0:
                    \\  t0 = copy count
                    \\  store self.*.count, t0
                    \\  return unit
                    \\
                    \\function main(): unit
                    \\  var counter: Counter
                    \\block0:
                    \\  t0 = Counter(1)
                    \\  store counter, t0
                    \\  t1 = reference counter
                    \\  t2 = call Counter.set(t1, 2)
                    \\  end counter
                    \\  return unit
                    \\
                );
            }

            test "gives a union case without a payload the payload unit" {
                const source =
                    \\item Answer = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val none = Answer.None;
                    \\    val some = Answer.Some(4);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  val none: Answer
                    \\  val some: Answer
                    \\block0:
                    \\  t0 = Answer.None(unit)
                    \\  store none, t0
                    \\  t1 = Answer.Some(4)
                    \\  store some, t1
                    \\  return unit
                    \\
                );
            }
        };

        pub const places = struct {
            test "writes to a nested part of a binding" {
                const source =
                    \\item Line = structure { ends: [2]i64; };
                    \\item main(): unit = {
                    \\    var line = Line { ends = [1, 2] };
                    \\    line.ends[0] = 3;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  var line: Line
                    \\block0:
                    \\  t0 = [1, 2]
                    \\  t1 = Line(t0)
                    \\  store line, t1
                    \\  check_index 0, 2
                    \\  store line.ends[0], 3
                    \\  return unit
                    \\
                );
            }

            test "checks the index before it computes the assigned value" {
                const source =
                    \\item one(): i64 = 1;
                    \\item main(): unit = {
                    \\    var numbers = [1, 2];
                    \\    numbers[one()] = one();
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function one(): i64
                    \\block0:
                    \\  return 1
                    \\
                    \\function main(): unit
                    \\  var numbers: [2]i64
                    \\block0:
                    \\  t0 = [1, 2]
                    \\  store numbers, t0
                    \\  t1 = call one()
                    \\  check_index t1, 2
                    \\  t2 = call one()
                    \\  store numbers[t1], t2
                    \\  return unit
                    \\
                );
            }

            test "reads the current value after it computes the right side of a compound assignment" {
                const source =
                    \\item one(): i64 = 1;
                    \\item main(): unit = {
                    \\    var number = 5;
                    \\    number += one();
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function one(): i64
                    \\block0:
                    \\  return 1
                    \\
                    \\function main(): unit
                    \\  var number: i64
                    \\block0:
                    \\  store number, 5
                    \\  t0 = call one()
                    \\  t1 = copy number
                    \\  t2 = add t1, t0
                    \\  store number, t2
                    \\  return unit
                    \\
                );
            }
        };

        pub const calls = struct {
            test "passes the receiver of a method as the first argument" {
                const source =
                    \\item Counter = structure { count: i64; item plus(self: Counter, amount: i64): i64 = self.count + amount; };
                    \\item main(): unit = {
                    \\    val counter = Counter { count = 1 };
                    \\    val sum = counter.plus(2);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function Counter.plus(self: Counter, amount: i64): i64
                    \\block0:
                    \\  t0 = copy self.count
                    \\  t1 = copy amount
                    \\  t2 = add t0, t1
                    \\  return t2
                    \\
                    \\function main(): unit
                    \\  val counter: Counter
                    \\  val sum: i64
                    \\block0:
                    \\  t0 = Counter(1)
                    \\  store counter, t0
                    \\  t1 = copy counter
                    \\  t2 = call Counter.plus(t1, 2)
                    \\  store sum, t2
                    \\  return unit
                    \\
                );
            }

            test "returns unit when a return statement has no value" {
                const source =
                    \\item stop(): unit = { return; };
                    \\item main(): unit = unit;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function stop(): unit
                    \\block0:
                    \\  return unit
                    \\
                    \\function main(): unit
                    \\block0:
                    \\  return unit
                    \\
                );
            }
        };

        pub const branches = struct {
            test "fills one temporary from both branches of an if expression" {
                const source =
                    \\item main(): unit = {
                    \\    val number = if true { 1 } else { 2 };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  val number: i64
                    \\block0:
                    \\  branch true, block1, block2
                    \\block1:
                    \\  store t0, 1
                    \\  jump block3
                    \\block2:
                    \\  store t0, 2
                    \\  jump block3
                    \\block3:
                    \\  store number, t0
                    \\  return unit
                    \\
                );
            }

            test "skips the right side of an and expression when the left side is false" {
                const source =
                    \\item isReady(): boolean = true;
                    \\item main(): unit = {
                    \\    val both = isReady() and isReady();
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function isReady(): boolean
                    \\block0:
                    \\  return true
                    \\
                    \\function main(): unit
                    \\  val both: boolean
                    \\block0:
                    \\  t1 = call isReady()
                    \\  store t0, t1
                    \\  branch t1, block1, block2
                    \\block1:
                    \\  t2 = call isReady()
                    \\  store t0, t2
                    \\  jump block2
                    \\block2:
                    \\  store both, t0
                    \\  return unit
                    \\
                );
            }

            test "skips the right side of an or expression when the left side is true" {
                const source =
                    \\item isReady(): boolean = true;
                    \\item main(): unit = {
                    \\    val either = isReady() or isReady();
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function isReady(): boolean
                    \\block0:
                    \\  return true
                    \\
                    \\function main(): unit
                    \\  val either: boolean
                    \\block0:
                    \\  t1 = call isReady()
                    \\  store t0, t1
                    \\  branch t1, block2, block1
                    \\block1:
                    \\  t2 = call isReady()
                    \\  store t0, t2
                    \\  jump block2
                    \\block2:
                    \\  store either, t0
                    \\  return unit
                    \\
                );
            }

            test "ends the block after a call of a function that returns never" {
                const source =
                    \\item spin(): never = { loop { unit; } };
                    \\item main(): unit = {
                    \\    val value = 1;
                    \\    spin();
                    \\    val other = 2;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function spin(): never
                    \\block0:
                    \\  jump block1
                    \\block1:
                    \\  jump block1
                    \\
                    \\function main(): unit
                    \\  val value: i64
                    \\  val other: i64
                    \\block0:
                    \\  store value, 1
                    \\  t0 = call spin()
                    \\  unreachable
                    \\
                );
            }

            test "drops the code after a return" {
                const source =
                    \\item getFirst(): i64 = { return 1; return 2; };
                    \\item main(): unit = unit;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function getFirst(): i64
                    \\block0:
                    \\  return 1
                    \\
                    \\function main(): unit
                    \\block0:
                    \\  return unit
                    \\
                );
            }

            test "has no block after an if expression when both branches return" {
                const source =
                    \\item choose(flag: boolean): i64 = { if flag { return 1; } else { return 2; } };
                    \\item main(): unit = unit;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function choose(flag: boolean): i64
                    \\block0:
                    \\  t0 = copy flag
                    \\  branch t0, block1, block2
                    \\block1:
                    \\  return 1
                    \\block2:
                    \\  return 2
                    \\
                    \\function main(): unit
                    \\block0:
                    \\  return unit
                    \\
                );
            }
        };

        pub const matches = struct {
            test "binds the payload of a case and needs no test for the last case" {
                const source =
                    \\item Shape = union { Empty, Square: i64 };
                    \\item measure(shape: Shape): i64 = match shape {
                    \\    .Empty => 0,
                    \\    .Square(side) => side,
                    \\};
                    \\item main(): unit = unit;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function measure(shape: Shape): i64
                    \\  val side: i64
                    \\block0:
                    \\  t0 = copy shape
                    \\  t2 = union_case_index t0
                    \\  t3 = equal t2, 0
                    \\  branch t3, block1, block2
                    \\block1:
                    \\  store t1, 0
                    \\  jump block3
                    \\block2:
                    \\  t4 = copy t0.Square
                    \\  store side, t4
                    \\  t5 = copy side
                    \\  store t1, t5
                    \\  jump block3
                    \\block3:
                    \\  return t1
                    \\
                    \\function main(): unit
                    \\block0:
                    \\  return unit
                    \\
                );
            }

            test "falls through to the else arm when no pattern matches" {
                const source =
                    \\item name(number: i64): i64 = match number {
                    \\    1 => 10,
                    \\    -2 => 20,
                    \\    else => 30,
                    \\};
                    \\item main(): unit = unit;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function name(number: i64): i64
                    \\block0:
                    \\  t0 = copy number
                    \\  t2 = equal t0, 1
                    \\  branch t2, block1, block2
                    \\block1:
                    \\  store t1, 10
                    \\  jump block5
                    \\block2:
                    \\  t3 = equal t0, -2
                    \\  branch t3, block3, block4
                    \\block3:
                    \\  store t1, 20
                    \\  jump block5
                    \\block4:
                    \\  store t1, 30
                    \\  jump block5
                    \\block5:
                    \\  return t1
                    \\
                    \\function main(): unit
                    \\block0:
                    \\  return unit
                    \\
                );
            }

            test "tests the conditions of a match without a subject in order" {
                const source =
                    \\item sign(number: i64): i64 = match {
                    \\    number < 0 => -1,
                    \\    number > 0 => 1,
                    \\    else => 0,
                    \\};
                    \\item main(): unit = unit;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function sign(number: i64): i64
                    \\block0:
                    \\  t1 = copy number
                    \\  t2 = less_than t1, 0
                    \\  branch t2, block1, block2
                    \\block1:
                    \\  store t0, -1
                    \\  jump block5
                    \\block2:
                    \\  t3 = copy number
                    \\  t4 = greater_than t3, 0
                    \\  branch t4, block3, block4
                    \\block3:
                    \\  store t0, 1
                    \\  jump block5
                    \\block4:
                    \\  store t0, 0
                    \\  jump block5
                    \\block5:
                    \\  return t0
                    \\
                    \\function main(): unit
                    \\block0:
                    \\  return unit
                    \\
                );
            }
        };

        pub const loops = struct {
            test "runs the update of a while loop after a continue" {
                const source =
                    \\item main(): unit = {
                    \\    var index = 0;
                    \\    while index < 3 : index += 1 {
                    \\        if index == 1 { continue; }
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  var index: i64
                    \\block0:
                    \\  store index, 0
                    \\  jump block1
                    \\block1:
                    \\  t0 = copy index
                    \\  t1 = less_than t0, 3
                    \\  branch t1, block2, block6
                    \\block2:
                    \\  t2 = copy index
                    \\  t3 = equal t2, 1
                    \\  branch t3, block3, block4
                    \\block3:
                    \\  jump block5
                    \\block4:
                    \\  jump block5
                    \\block5:
                    \\  t4 = copy index
                    \\  t5 = add t4, 1
                    \\  store index, t5
                    \\  jump block1
                    \\block6:
                    \\  return unit
                    \\
                );
            }

            test "continues after a loop at the target of leave" {
                const source =
                    \\item main(): unit = {
                    \\    loop { leave; }
                    \\    val after = 1;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  val after: i64
                    \\block0:
                    \\  jump block1
                    \\block1:
                    \\  jump block2
                    \\block2:
                    \\  store after, 1
                    \\  return unit
                    \\
                );
            }

            test "has no block after a loop that never leaves" {
                const source =
                    \\item wait(): i64 = { loop { continue; } };
                    \\item main(): unit = unit;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function wait(): i64
                    \\block0:
                    \\  jump block1
                    \\block1:
                    \\  jump block1
                    \\
                    \\function main(): unit
                    \\block0:
                    \\  return unit
                    \\
                );
            }

            test "iterates over a copy of the array" {
                const source =
                    \\item main(): unit = {
                    \\    var numbers = [1, 2];
                    \\    for number in numbers { numbers[0] = number; }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupProgramLowererFixture(&arena, source);

                const lowered_program = try fixture.program_lowerer.lowerProgram(fixture.analyzed_program);

                try expect(try printLoweredProgram(&arena, &lowered_program)).toMatch(
                    \\function main(): unit
                    \\  var numbers: [2]i64
                    \\  val number: i64
                    \\block0:
                    \\  t0 = [1, 2]
                    \\  store numbers, t0
                    \\  t1 = copy numbers
                    \\  store t2, 0
                    \\  jump block1
                    \\block1:
                    \\  t3 = less_than t2, 2
                    \\  branch t3, block2, block4
                    \\block2:
                    \\  t4 = copy t1[t2]
                    \\  store number, t4
                    \\  check_index 0, 2
                    \\  t5 = copy number
                    \\  store numbers[0], t5
                    \\  jump block3
                    \\block3:
                    \\  t6 = add t2, 1
                    \\  store t2, t6
                    \\  jump block1
                    \\block4:
                    \\  return unit
                    \\
                );
            }
        };
    };
};
