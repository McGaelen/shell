const std = @import("std");
const Command = @import("Command.zig");

const Io = std.Io;
const print = std.debug.print;
const fatal = std.process.fatal;
const log = std.log;
const posix = std.posix;
const ArrayList = std.ArrayList;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const testing = std.testing;

const Arg = Command.Arg;

const SPECIAL_CHARS: []const u8 = " \n\t;|#{}()><";
var nest_level: i32 = 0;

pub fn parseActuallyFlat(a: Allocator, file: *Io.Reader, cmds: *ArrayList(Command)) !void {
  std.debug.assert(cmds.items.len == 0);

  try cmds.append(a, try .init(a));

  next_arg: switch (try takeBytePrint(file)) {
    '#' => {
      try discardFrom(file, .until_any_of, "\n");
      continue :next_arg try takeBytePrint(file);
    },

    ' ', '\t', '\n' => {
      try discardWhitespace(file);

      // Only upsert a whitespace arg if it's not immediately after a finalized command and isn't after an existing whitespace.
      if (cmds.last()) |last_cmd| {
        const last_arg = last_cmd.argv.last();
        if (!last_cmd.final and last_arg != null and last_arg.? != .whitespace) {
          try Command.upsert(cmds, a, .whitespace);
        }
      }

      continue :next_arg try takeBytePrint(file);
    },

    '{' => {
      var sub_args: ArrayList(Command) = try .initCapacity(a, 10);
      try parseActuallyFlat(a, file, &sub_args);
      try Command.upsert(cmds, a, .{ .inline_script = sub_args });
      continue :next_arg try takeBytePrint(file);
    },

    '(' => {
      var sub_args: ArrayList(Command) = try .initCapacity(a, 10);
      try parseActuallyFlat(a, file, &sub_args);
      try Command.upsert(cmds, a, .{ .substitution = sub_args });
      continue :next_arg try takeBytePrint(file);
    },

    ')', '}' => {
      cmds.lastPtr().?.final = true;
      return;
    },

    '>' => {
       const cmd = cmds.lastPtr().?;
       if (cmd.stdout != null) fatal("only one stdout redirect is allowed", .{});

       try discardWhitespace(file);

       const next_char = file.peekByte() catch |err| switch (err) {
         error.EndOfStream => fatal("dangling redirect", .{}),
         else => return err,
       };

       switch (next_char) {
         '$' => {
           const variable = try takeUntilAnyDelimiter(a, file, SPECIAL_CHARS, null);
           cmd.stdout = .{ .variable = variable };
         },
         else => {
           fatal("unimplemented", .{});
           // const file: ArrayList(Command.RedirectTarget.FileNameFragment) = try .initCapacity(a, 3);
         },
       }

       continue :next_arg try takeBytePrint(file);
    },

    '|' => {
      const last = cmds.lastPtr().?;
      last.final = true;
      last.piped = true;
      continue :next_arg try takeBytePrint(file);
    },

    ';' => {
      cmds.lastPtr().?.final = true;
      continue :next_arg try takeBytePrint(file);
    },

    else => |char| {
      const str = try takeUntilAnyDelimiter(a, file, SPECIAL_CHARS, char);
      try Command.upsert(cmds, a, .{ .string = str });
      continue :next_arg try takeBytePrint(file);
    }
  }
}

pub fn discardWhitespace(r: *Io.Reader) !void {
  try discardFrom(r, .while_any_of, " \n\t");
}

const DiscardMode = enum { until_any_of, while_any_of };
pub fn discardFrom(r: *Io.Reader, mode: DiscardMode, delimiters: []const u8) !void {
  while (true) {
    const next = r.peek(1) catch |err| switch (err) {
      error.EndOfStream => break,
      else => return err,
    };

    const found = if (std.mem.findAny(u8, next, delimiters) == null) false else true;

    switch (mode) {
      .until_any_of => if (found) {
        // .until_any_of should be inclusive, so we need to consume 1 more character
        _ = takeBytePrint(r) catch |err| switch (err) {
          error.EndOfStream => break, // if we're already at the end, then just break since there's no extra character to consume.
          else => return err,
        };
        break;
      },
      .while_any_of => if (!found) {
        // .while_any_of is exclusive because we want the script parsing to be able to handle it.
        // No need to consume 1 more character then.
        break;
      }
    }

    // Consume the next character (advances seek position) and print it.
    _ = try takeBytePrint(r);
  }
}

pub fn takeUntilAnyDelimiter(allocator: Allocator, r: *Io.Reader, delimiters: []const u8, first: ?u8) ![]const u8 {
  var buf_alloc = Io.Writer.Allocating.init(allocator);
  defer buf_alloc.deinit();

  if (first) |c| {
    _ = try buf_alloc.writer.write(&.{ c });
  }

  while (true) {
    const next = r.peek(1) catch |err| switch (err) {
      error.EndOfStream => break,
      else => return err,
    };

    // Break if we hit one of the delimiters
    if (std.mem.findAny(u8, next, delimiters) != null) break;

    _ = try buf_alloc.writer.write(&.{ try takeBytePrint(r) });
  }

  return try buf_alloc.toOwnedSlice();
}

pub fn takeBytePrint(r: *Io.Reader) !u8 {
  const c = try r.takeByte();
  print("{c}", .{c});
  return c;
}

test "should parse basic system_commands" {
  var test_file = Io.Reader.fixed(
    \\# some comment
    \\# second comment   ;# jkf
    \\
    \\cmd1 --arg1 foo --arg2 bar; # comment at end of ;line
  );

  var arena = ArenaAllocator.init(testing.allocator);
  defer arena.deinit();
  const allocator = arena.allocator();

  var actual: ArrayList(Command) = try .initCapacity(allocator, 10);
  defer actual.deinit(allocator);

  parseActuallyFlat(allocator, &test_file, &actual) catch |err| switch (err) {
    error.EndOfStream => {},
    else => return err,
  };

  print("\n\n", .{});
  try Command.printList(&actual, allocator, 0);

  const expected = ArrayList(Command).fromOwnedSlice(try allocator.dupe(Command, &.{
    Command{
      .argv = .fromOwnedSlice(try allocator.dupe(Arg, &.{
        Arg{ .string = "cmd1"},
        .whitespace,
        Arg{ .string = "--arg1"},
        .whitespace,
        Arg{ .string = "foo"},
        .whitespace,
        Arg{ .string = "--arg2"},
        .whitespace,
        Arg{ .string = "bar"},
      })),
      .final = true,
    },
  }));


  for (expected.items, actual.items) |e, a| {
    for (e.argv.items, a.argv.items) |ev, av| {
      try testing.expectEqualDeep(ev, av);
    }
  }


  // try testing.expectEqualDeep(expected, actual);
}
