const std = @import("std");

const CommandSegmentList = @import("CommandSegmentList.zig");

const Io = std.Io;
const print = std.debug.print;
const log = std.log;
const posix = std.posix;
const ArrayList = std.ArrayList;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

pub fn main(init: std.process.Init) !void {
  const allocator = init.arena.allocator();
  const io = init.io;

  // Accessing command line arguments:
  const args = try init.minimal.args.toSlice(allocator);
  if (args.len < 2) {
    std.process.fatal("Please provide a script to execute", .{});
  }

  // In order to do I/O operations need an `Io` instance.
  const script_file: Io.File = Io.Dir.cwd().openFile(io, args[1], .{}) catch |err| {
    std.process.fatal("{t}", .{err});
  };

  _ = init.arena.reset(.retain_capacity);

  var script_buf: [100]u8 = undefined;
  var script_reader: Io.File.Reader = .init(script_file, io, &script_buf);
  const script = &script_reader.interface;

  run(init.arena, init.gpa, io, script) catch |err| switch (err) {
    error.EndOfStream => log.info("Finished running script.", .{}),
    else => return err,
  };
}

const Argv = struct {
  list:  ArrayList(ArrayList(u8)),

  allocator: Allocator,

  fn init(allocator: Allocator) !@This() {
    var list = try ArrayList(ArrayList(u8)).initCapacity(allocator, 1);
    try list.append(allocator, try .initCapacity(allocator, 10));
    return .{
      .list = list,
      .allocator = allocator,
    };
  }

  fn next(argv: *Argv) !void {
    try argv.list.append(argv.allocator, try .initCapacity(argv.allocator, 10));
  }

  fn nextIfLastNotEmpty(argv: *Argv) !void {
    const last = argv.list.lastPtr().?;
    if (last.items.len > 0) try argv.next();
  }

  fn append(argv: *Argv, char: u8) !void {
    try argv.list.lastPtr().?.append(argv.allocator, char);
  }

  fn appendSlice(argv: *Argv, chars: []const u8) !void {
    try argv.list.lastPtr().?.appendSlice(argv.allocator, chars);
  }

  fn toSlices(argv: *Argv) ![]const []const u8 {
    // TODO: Need to figure out why there is sometimes a final empty arg...
    // probably because of the whitespace handling.
    if (argv.list.last().?.items.len == 0) {
      _ = argv.list.pop();
    }

    var sliceArgs = try ArrayList([]const u8).initCapacity(argv.allocator, 10);
    for (argv.list.items) |*arg| {
      try sliceArgs.append(argv.allocator, try arg.toOwnedSlice(argv.allocator));
    }

    return try sliceArgs.toOwnedSlice(argv.allocator);
  }
};

const RedirectionType = enum { none, file, variable };

fn run(arena: *ArenaAllocator, gpa: Allocator, io: Io, script: *std.Io.Reader) !void {
  // vars are persisted for the entire script
  var vars = std.StringHashMap([]const u8).init(gpa);
  defer vars.deinit();

  // csl is reset after every command
  const allocator = arena.allocator();
  var argv = try Argv.init(allocator);

  var redirect_type: RedirectionType = .none;
  var redirect_name = try ArrayList(u8).initCapacity(allocator, 20);

  tk: switch (try script.takeByte()) {
    // Comment
    '#' => {
      _ = try script.discardDelimiterInclusive('\n');
      continue :tk try script.takeByte();
    },

    // Interpolations
    '{' => switch (try script.takeByte()) {
      '$' => {
        var variableName = try ArrayList(u8).initCapacity(allocator, 10);
        variable: switch (try script.takeByte()) {
          '}' => {
            if (vars.get(try variableName.toOwnedSlice(allocator))) |value| {
              try argv.appendSlice(value);
            }
            continue :tk try script.takeByte();
          },
          else => |char| {
            try variableName.append(allocator, char);
            continue :variable try script.takeByte();
          }
        }
      },
      else => {
        std.process.fatal("Subcommands are unimplemented.", .{});
      }
    },

    '>' => {
      redirection: switch (try script.takeByte()) {
        // skip any initial whitespace
        ' ', '\t', '\n' => continue :redirection try script.takeByte(),
        else => |char| {
          if (redirect_type == .none) {
            redirect_type = if (char == '$') .variable else .file;
          }

          // Skip the dollar sign if it's a variable name
          const first = if (redirect_type == .variable) try script.takeByte() else char;

          var ended = false;
          redirection_name: switch (first) {
            // whitespace means we end the redirect, but we still need to continue until we find a terminator
            // before popping back out to the main loop.
            ' ', '\t', '\n' => {
              ended = true;
              continue :redirection_name try script.takeByte();
            },
            // end the redirection and pop back to main loop once we find a terminator
            '|', ';' => |c| continue :tk c,
            else => |c| {
              if (ended) {
                std.process.fatal("Found trailing characters after redirection.", .{});
              }
              try redirect_name.append(allocator, c);
              continue :redirection_name try script.takeByte();
            }
          }
        }
      }
      unreachable;
      // continue :tk try script.takeByte();
    },

    // Whitespace
    ' ', '\t', '\n' => {
      try argv.nextIfLastNotEmpty();
      continue :tk try script.takeByte();
    },

    // Command terminator
    '|', ';' =>  |terminator| {
      const is_pipe = terminator == '|';
      const raw = try argv.toSlices();

      // print out what we're going to run
      for (raw) |arg| {
        print("\"{s}\" ", .{arg});
      }
      print("\nis_pipe: {}\nredirect_type: {}\nredirect_name: {s}\n\n", .{is_pipe, redirect_type, redirect_name.items});

      var child = try std.process.spawn(io, .{
        .argv = raw,
        .stdin = if (vars.contains("%")) .pipe else .inherit,
        .stdout = if (is_pipe or redirect_type != .none) .pipe else .inherit,
      });
      defer child.kill(io);

      // Set stdin if we need to
      if (child.stdin) |child_stdin_file| {
        defer {
          child_stdin_file.close(io);
          child.stdin = null;
        }

        if (vars.get("%")) |pipeVar| {
          var buf: [100]u8 = undefined;
          var child_stdin: Io.File.Writer = .init(child_stdin_file, io, &buf);

          try child_stdin.interface.writeAll(pipeVar);
          try child_stdin.interface.flush();
        }
      }

      // Capture standard out if we need to
      if (child.stdout) |child_stdout| {
        defer {
          child_stdout.close(io);
          child.stdout = null;
        }

        var buf: [100]u8 = undefined;
        var reader = child_stdout.readerStreaming(io, &buf);
        var writer: Io.Writer.Allocating = try .initCapacity(allocator, 100);
        _ = try reader.interface.streamRemaining(&writer.writer);

        const child_stdout_bytes = writer.written();
        // print("{s}\n", .{child_stdout_bytes});

        if (is_pipe) {
          // set the % variable
          try vars.put("%", child_stdout_bytes);
        } else switch (redirect_type) {
          .file => {
            // TODO: open the file
            print("Open file {s} and write output {s}", .{redirect_name.items, child_stdout_bytes});
          },
          .variable => try vars.put(redirect_name.items, child_stdout_bytes),
          .none => unreachable,
        }
      }

      // Wait for the child to finish, then blow up if it returned an error.
      var term = try child.wait(io);
      if (!term.success()) {
        std.process.fatal("process failed", .{});
      }

      _ = arena.reset(.retain_capacity);
      argv = try Argv.init(allocator);
      redirect_type = .none;
      redirect_name = try ArrayList(u8).initCapacity(allocator, 20);

      continue :tk try script.takeByte();
    },

    else => |char| {
      try argv.append(char);
      // append to current string segment
      continue :tk try script.takeByte();
    }
  }
}
