const std = @import("std");
const Script = @import("Script.zig");
const parser = @import("parser.zig");

const fatal = std.process.fatal;
const Io = std.Io;

pub fn main(init: std.process.Init) !void {
  const process_arena = init.arena;
  const io = init.io;

  // Accessing command line arguments:
  const args = try init.minimal.args.toSlice(process_arena.allocator());
  if (args.len < 2) {
    fatal("Please provide a script to execute", .{});
  }

  // In order to do I/O operations need an `Io` instance.
  const script_file = try Io.Dir.cwd().openFile(io, args[1], .{});

  _ = process_arena.reset(.retain_capacity);

  var file_buf: [100]u8 = undefined;
  var file_reader: Io.File.Reader = .init(script_file, io, &file_buf);
  const file = &file_reader.interface;

  var script: Script = try .init(process_arena.allocator());
  parser.parseTree(process_arena.allocator(), file, &script) catch |err| switch (err) {
    error.EndOfStream => {},
    else => return err,
  };
}
