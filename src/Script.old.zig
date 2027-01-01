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

const Script = @This();

lines: ArrayList(Block),
// vars: std.StringHashMap([]const u8),
allocator: Allocator,

pub fn init(allocator: Allocator) !@This() {
  return .{
    .lines = try .initCapacity(allocator, 20),
    // .vars = .init(allocator),
    .allocator = allocator,
  };
}

pub fn deinit(self: *Script) void {
  // self.vars.deinit();
  self.lines.deinit(self.allocator);
  self.* = undefined;
}

pub fn toString(self: *const Script, dest: *Io.Writer.Allocating, depth: ?u32) !void {
  const d = depth orelse 1;

  try dest.writer.print("{s}Script:\n", .{ try indent(self.allocator, d) });

  for (self.lines.items) |block| {
    try block.toString(self.allocator, dest, d + 1);
  }
}

pub const Block = union(enum) {
  // This is an arraylist because multiple commands can be piped,
  // and multiple piped commands need to be included in a Substitution.
  // If there is more than one command in the list, then assume they are piped in the order in the list.
  command_list: ArrayList(Command),
  inline_script: Script,

  pub const Command = union(enum) {
    system_command: System,
    builtin_command: Builtin,
    function_call: FunctionCall,

    pub const System = struct {
      argv: ArrayList(String),
      redirect: ?Redirect,

      pub fn toString(system: *const System, allocator: Allocator, dest: *Io.Writer.Allocating, depth: ?u32) error{WriteFailed,OutOfMemory}!void {
        for (system.argv.items) |arg| {
          try dest.writer.print("\"", .{});
          for (arg.items) |string_part| {
            try string_part.toString(allocator, dest, depth);
          }
          try dest.writer.print("\" ", .{});
        }

        if (system.redirect) |redirect| {
          try redirect.toString(allocator, dest, depth);
        }
      }
    };

    pub const Builtin = struct {
      cmd: union(enum) {
        variable_initializer: struct {
          mutable: enum { @"var", @"const" },
          name: VariableName,
          value: union(enum) { variable: VariableName, string: String, },
        },
        function_declaration: struct {
          name: []const u8,
          params: ArrayList(VariableName),
          inline_script: Script,
        },
        if_statement: struct {
          // There should always be at least 1 element in this arraylist to represent the first @if condition.
          branches: ArrayList(struct {
            condition: Substitution,
            then_block: Block,
          }),
          else_block: Block,
        },
        each_statement: struct {
          list: VariableName,
          delimiter: []const u8,
          element_capture: VariableName,
          index_capture: ?VariableName,
          body: Block,
        },
        catch_statement: struct {
          try_block: Block,
          error_capture: ?VariableName,
          catch_block: Block
        },
        status_statement: Block, // This doesn't have any other metadata, so it's just a Block.
        exit_return_statement: struct {
          quit: enum { exit, @"return" },
          status_code: u32,
        },
      },
      redirect: ?Redirect,
    };

    // Function calls must start with a !, and we're not allowing substitutions for the names of functions, so it can't just be an ArrayList like system_command is.
    // Its arguments can be substitutions, though.
    pub const FunctionCall = struct {
      name: []const u8,
      args: ArrayList(String),
      redirect: ?Redirect,
    };

    pub const Redirect = struct {
      stream: enum { stdin, stdout, stderr },
      dest: union(enum) {
        variable: []const u8,
        file: String
      },

      pub fn toString(_: *const Redirect, _: Allocator, _: *Io.Writer.Allocating, _: ?u32) error{WriteFailed,OutOfMemory}!void {
        fatal("printing redirect not implemented!", .{});
      }
    };

    pub fn toString(command: *const Command, allocator: Allocator, dest: *Io.Writer.Allocating, depth: ?u32) error{WriteFailed,OutOfMemory}!void {
      const d = depth orelse 1;

      switch (command.*) {
        .system_command => |system| {
          try dest.writer.print("{s}Command.system_command: ", .{ try indent(allocator, d) });
          try system.toString(allocator, dest, depth);
          try dest.writer.print("\n", .{});
        },
        .builtin_command => fatal("printing builtins not implemented", .{}),
        .function_call => fatal("printing function_calls not implemented", .{}),
      }
    }
  };

  pub fn toString(block: *const Block, allocator: Allocator, dest: *Io.Writer.Allocating, depth: ?u32) error{WriteFailed,OutOfMemory}!void {
    const d = depth orelse 1;

    switch (block.*) {
      .command_list => |command_list| {
        try dest.writer.print("{s}Block.command_list:\n", .{ try indent(allocator, d) });
        for (command_list.items) |command| {
          try command.toString(allocator, dest, d + 1);
        }
      },
      .inline_script => |inline_script| try inline_script.toString(dest, d + 1),
    }
  }
};

pub const StringPart = union(enum) {
  char: u8,
  substitution: Substitution,

  pub fn toString(string_part: *const StringPart, allocator: Allocator, dest: *Io.Writer.Allocating, depth: ?u32) !void {
    switch (string_part.*) {
      .char => |c| try dest.writer.print("{c}", .{ c }),
      .substitution => |sub| try sub.toString(allocator, dest, depth),
    }
  }
};
pub const String = ArrayList(StringPart);

pub const Substitution = union(enum) {
  block: Script.Block,
  variable: VariableName,

  pub fn toString(_: *const Substitution, _: Allocator, _: *Io.Writer.Allocating, _: ?u32) !void {
    fatal("printing substitution not implemented!", .{});
  }
};

pub const VariableName = []const u8;

fn indent(allocator: std.mem.Allocator, depth: u32) ![]const u8 {
  const tab_width: comptime_int = 2;

  var list = try ArrayList(u8).initCapacity(allocator, depth * tab_width);
  list.appendNTimesAssumeCapacity(' ', depth * tab_width);
  return try list.toOwnedSlice(allocator);
}
