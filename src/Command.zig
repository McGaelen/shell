const std = @import("std");

const Io = std.Io;
const print = std.debug.print;
const fatal = std.process.fatal;
const log = std.log;
const posix = std.posix;
const ArrayList = std.ArrayList;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const testing = std.testing;

const Command = @This();

argv: ArrayList(Arg),

stdin: ?RedirectTarget = null,
stdout: ?RedirectTarget = null,
stderr: ?RedirectTarget = null,

piped: bool = false,
final: bool = false,

pub const Arg = union(enum) {
  string: []const u8,
  inline_script: ArrayList(Command),
  substitution: ArrayList(Command),
  whitespace,
};

pub const RedirectTarget = union(enum) {
  variable: []const u8,
  file: ArrayList(FileNameFragment),

  pub const FileNameFragment = union(enum) {
    string: []const u8,
    substitution: ArrayList(Arg)
  };
};

pub fn init(a: Allocator) !Command {
  return .{
    .argv = try .initCapacity(a, 10),
  };
}

pub fn upsert(cmds: *ArrayList(Command), a: Allocator, arg: Arg) !void {
  if (cmds.last().?.final) {
    try cmds.append(a, try .init(a));
  }

  try cmds.lastPtr().?.argv.append(a, arg);
}

pub fn printList(cmds: *const ArrayList(Command), a: Allocator, depth: u32) !void {
  print("{s}", .{try indent(a, depth)});
  for (cmds.items) |cmd| {
    for (cmd.argv.items) |arg| switch (arg) {
      .string => print("'{s}', ", .{arg.string}),
      .inline_script, .substitution => |val| {
        print("\n{s}<{t}>\n", .{try indent(a, depth + 1), arg});
        try printList(&val, a, depth + 2);
        print("{s}</{t}>,\n", .{try indent(a, depth + 1), arg});
      },
      .whitespace => print("w, ", .{}),
    };

    // TODO: log redirects here
    if (cmd.stdout) |stdout| {
      print("> ", .{});
      switch (stdout) {
        .variable => |val| print("{s} ", .{val}),
        .file => fatal("unimplemented", .{}),
      }
    }

    if (cmd.piped) {
      print("|\n", .{});
    } else {
      print(";\n", .{});
    }
  }
}

fn indent(allocator: std.mem.Allocator, depth: u32) ![]const u8 {
  const tab_width: comptime_int = 2;

  var list = try ArrayList(u8).initCapacity(allocator, depth * tab_width);
  list.appendNTimesAssumeCapacity(' ', depth * tab_width);
  return try list.toOwnedSlice(allocator);
}
