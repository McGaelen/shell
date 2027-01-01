const std = @import("std");
const Command = @import("Command.zig");
const parser = @import("parser.zig");
const runner = @import("runner.zig");

const print = std.debug.print;
const fatal = std.process.fatal;
const Io = std.Io;
const ArrayList = std.ArrayList;

pub fn main(init: std.process.Init) !void {
  const process_arena = init.arena;
  const process_alloc = process_arena.allocator();
  const io = init.io;

  // Accessing command line arguments:
  const args = try init.minimal.args.toSlice(process_alloc);
  if (args.len < 2) {
    fatal("Please provide a script to execute", .{});
  }

  // In order to do I/O operations need an `Io` instance.
  const script_file = try Io.Dir.cwd().openFile(io, args[1], .{});

  _ = process_arena.reset(.retain_capacity);

  var file_buf: [100]u8 = undefined;
  var file_reader: Io.File.Reader = .init(script_file, io, &file_buf);
  const file = &file_reader.interface;

  var cmds: ArrayList(Command) = try .initCapacity(process_alloc, 10);
  parser.parseActuallyFlat(process_alloc, file, &cmds) catch |err| switch (err) {
    error.EndOfStream => {},
    else => return err,
  };

  print("\n========== Parser ==========\n", .{});
  try Command.printList(&cmds, process_alloc, 0);

  print("\n========== Runner ==========\n", .{});
  try runner.run(process_alloc, io, cmds);
}
