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

pub fn run(a: Allocator, io: Io, cmds: ArrayList(Command)) !void {
  for (cmds.items) |cmd| {
    var argv = try ArrayList([]const u8).initCapacity(a, cmd.argv.items.len);
    var current = Io.Writer.Allocating.init(a);

    for (cmd.argv.items) |arg| switch (arg) {
      .string => _ = try current.writer.write(arg.string),
      .whitespace => try argv.append(a, try current.toOwnedSlice()),
      .inline_script => {
        fatal("inline_script not implemented!", .{});
        // run(a, arg.inline_script, false);
      },
      .substitution => {
        fatal("inline_script not implemented!", .{});
      },
    };

    // If current has bytes in it, add them to argv.
    // This happens when a command isn't followed by whitespace.
    if (current.written().len > 0) {
      try argv.append(a, try current.toOwnedSlice());
    }

    print("\n==== Command:\n", .{});
    for (argv.items) |arg| {
      print("\"{s}\" ", .{arg});
    }
    print("\n==== Output:\n", .{});

    var child = try std.process.spawn(io, .{
      .argv = try argv.toOwnedSlice(a),
      .stdin = .inherit,
      .stdout = if (cmd.piped or cmd.stdout != null) .pipe else .inherit,
    });
    defer child.kill(io);

    // Set stdin if we need to
//     if (child.stdin) |child_stdin_file| {
//       defer {
//         child_stdin_file.close(io);
//         child.stdin = null;
//       }
//
//       if (vars.get("%")) |pipeVar| {
//         var buf: [100]u8 = undefined;
//         var child_stdin: Io.File.Writer = .init(child_stdin_file, io, &buf);
//
//         try child_stdin.interface.writeAll(pipeVar);
//         try child_stdin.interface.flush();
//       }
//     }

    // Capture standard out if we need to
    if (child.stdout) |child_stdout| {
      defer {
        child_stdout.close(io);
        child.stdout = null;
      }

      var buf: [100]u8 = undefined;
      var reader = child_stdout.readerStreaming(io, &buf);
      var writer: Io.Writer.Allocating = try .initCapacity(a, 100);
      _ = try reader.interface.streamRemaining(&writer.writer);

      // const child_stdout_bytes = writer.written();
      // print("{s}\n", .{child_stdout_bytes});

      // if (cmd.piped) {
        // set the % variable
        // try vars.put("%", child_stdout_bytes);
      // } else switch (redirect_type) {
        // .file => {
          // TODO: open the file
          // print("Open file {s} and write output {s}", .{redirect_name.items, child_stdout_bytes});
        // },
        // .variable => try vars.put(redirect_name.items, child_stdout_bytes),
        // .none => unreachable,
      // }
    }

    // Wait for the child to finish, then blow up if it returned an error.
    var term = try child.wait(io);
    if (!term.success()) {
      std.process.fatal("process failed", .{});
    }
  }
}
