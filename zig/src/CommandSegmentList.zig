const std = @import("std");
const Io = std.Io;
const print = std.debug.print;
const ArrayList = std.ArrayList;

const CommandSegmentList = @This();

const RedirectionType = enum { none, file, variable };

const Interpolation = union(enum) {
  variable: ArrayList(u8),
  subcommand: CommandSegmentList,
};

const CommandSegment = union(enum) {
  string: ArrayList(u8),
  interpol: Interpolation,
};

list: ArrayList(CommandSegment),
redirect_type: RedirectionType,
redirect_name: ArrayList(u8),

pub fn init(allocator: std.mem.Allocator) !CommandSegmentList {
  return CommandSegmentList{
    .list = try ArrayList(CommandSegment).initCapacity(allocator, 5),
    .redirect_type = .none,
    .redirect_name = try ArrayList(u8).initCapacity(allocator, 30),
  };
}

pub fn startString(self: *CommandSegmentList, allocator: std.mem.Allocator, first_char: u8) !void {
  var cs = CommandSegment{ .string = try ArrayList(u8).initCapacity(allocator, 40) };
  try cs.string.append(allocator, first_char);
  try self.list.append(allocator, cs);
}

pub fn startInterpol(self: *CommandSegmentList, allocator: std.mem.Allocator) !void {
  const cs = CommandSegment{
    .interpol = undefined,
  };
  try self.list.append(allocator, cs);
}

pub fn printSelf(self: *CommandSegmentList) void {
  for (self.list.items) |cs| {
    switch (cs) {
      .string => |string| print("\"{s}\", ", .{string.items}),
      .interpol => |interpol| switch (interpol) {
        .variable => |variable| print("{{{s}}}, ", .{variable.items}),
        .subcommand => {},
      },
    }
  }
  if (self.redirect_name.items.len > 0) {
    print("> {s}", .{self.redirect_name.items});
  }
  print("\ncsl length: {}\n", .{self.list.items.len});
  print("redirect_type: {}\n", .{self.redirect_type});
}

pub fn toArgv(self: *CommandSegmentList, allocator: std.mem.Allocator, vars: *const std.StringHashMap([]const u8)) ![]const []const u8 {
  var wasWhitespace = false;
  var argv = try ArrayList(ArrayList(u8)).initCapacity(allocator, 10);
  try argv.append(allocator, try .initCapacity(allocator, 10));

  for (self.list.items) |cs| switch (cs) {

    .string => |string| for (string.items) |c| switch (c) {
      // If whitespace, start a new string, then keep ignoring any further consecutive whitespace
      ' ', '\t', '\n' => wasWhitespace = true,
      else => {
        if (wasWhitespace) {
          try argv.append(allocator, try .initCapacity(allocator, 10));
        }
        try argv.items[argv.items.len - 1].append(allocator, c);
        wasWhitespace = false;
      }
    },

    .interpol => |interpol| switch (interpol) {
      .variable => |variable|
        if (vars.get(variable.items)) |value| for (value) |c| switch (c) {
          // If whitespace, start a new variable, then keep ignoring any further consecutive whitespace
          ' ', '\t', '\n' => wasWhitespace = true,
          else => {
            if (wasWhitespace) {
              try argv.append(allocator, try .initCapacity(allocator, 10));
            }
            try argv.items[argv.items.len - 1].append(allocator, c);
            wasWhitespace = false;
          }
        },
      .subcommand => {},
    },
  };

  var sliceArgs = try ArrayList([]const u8).initCapacity(allocator, 10);
  for (argv.items) |*arg| {
    try sliceArgs.append(allocator, try arg.toOwnedSlice(allocator));
  }

  return try sliceArgs.toOwnedSlice(allocator);
}
