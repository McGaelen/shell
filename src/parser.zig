const std = @import("std");
const Script = @import("Script.zig");

const Io = std.Io;
const print = std.debug.print;
const fatal = std.process.fatal;
const log = std.log;
const posix = std.posix;
const ArrayList = std.ArrayList;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const testing = std.testing;

pub fn parse(allocator: Allocator, file: *Io.Reader, script: *Script) !void {
  script: while (takeBytePrint(file)) |sc| {
    try script.lines.append(allocator, undefined);
    const block_ref: *Script.Block = script.lines.lastPtr().?;

    // Block
    block: switch (sc) {

      ';' => fatal("Empty command block!", .{}),

      '{' =>  fatal("inline_script is unimplemented!", .{}),

      // Comment
      '#' => {
        _ = try file.discardDelimiterInclusive('\n');
        continue :block try takeBytePrint(file);
      },

      ' ', '\t', '\n' => {
        try discardWhitespace(file);
        continue :block try takeBytePrint(file);
      },

      else => |cc| {
        block_ref.* = Script.Block{ .command_list = try .initCapacity(allocator, 3) };
        const command_list: *ArrayList(Script.Block.Command) = &(block_ref.*.command_list);

        command_list: switch (cc) {
          '@' => fatal("builtin_command not implemented", .{}),
          '!' => fatal("function_call not implemented", .{}),
          '>', '<' => fatal("redirect not implemented", .{}),
          '|' => fatal("pipe not implemented", .{}),

          // End of block - go back to script level and start a new block.
          ';' => continue :script,

          else => |scc| {
            try command_list.append(allocator, .{
              .system_command = .{
                .argv = try .initCapacity(allocator, 4),
                .redirect = null
              }
            });

            const argv: *ArrayList(Script.String) = &(command_list.lastPtr().?.system_command.argv);
            try argv.append(allocator, try .initCapacity(allocator, 4));
            var current_arg: *Script.String = argv.lastPtr().?;

            system_command: switch (scc) {
              ' ', '\t', '\n' => {
                // start new argv
                try discardWhitespace(file);

                try argv.append(allocator, try .initCapacity(allocator, 4));
                current_arg = argv.lastPtr().?;
                continue :system_command try takeBytePrint(file);
              },

              '(' => fatal("substitution is unimplemented!", .{}),

              '|', ';', '>', '<' => |terminator_or_redirect| continue :command_list terminator_or_redirect,
              else => |argc| {
                // append to latest argv
                try current_arg.*.append(allocator, .{ .char = argc });
                continue :system_command try takeBytePrint(file);
              },
            }
          }
        }
      }
    }
  } else |err| return err;
}

// TODO: 2 scenarios needed for discarding characters:
// - Discard chars while they are one of the chars in a given set
//    (discard only whitespace characters until any non-whitespace character)
// - Collect chars until we hit any of the chars in a given set, exclusive.
//    (collect all characters for a command argument until we hit any of the whitespace characters)

pub fn discardWhitespace(r: *Io.Reader) !void {
  _ = std.mem.findAny(u8, try r.peek(1), " \t\n") orelse return;
  while (takeBytePrint(r)) |c| {
    _ = std.mem.findAny(u8, &.{c}, " \t\n") orelse return;
  } else |e| return e;
}

pub fn takeBytePrint(r: *Io.Reader) !u8 {
  const c = try r.takeByte();
  print("{c}", .{c});
  return c;
}

test "should parse basic system_commands" {
  var test_file = Io.Reader.fixed(
    \\cmd1 --arg1 foo --arg2 bar;
    \\cmd2 --poopy;
    \\f;
    \\d;
  );

  var arena = ArenaAllocator.init(testing.allocator);
  defer arena.deinit();
  const allocator = arena.allocator();

  var actual: Script = try .init(allocator);
  defer actual.deinit();

  parse(allocator, &test_file, &actual) catch |err| switch (err) {
    error.EndOfStream => {},
    else => return err,
  };

  var str = Io.Writer.Allocating.init(allocator);
  try actual.toString(&str, 0);
  print("\n{s}", .{ try str.toOwnedSlice() });

  // try pretty.print(allocator, actual, .{});

  // const expected: Script = .{
  //   .allocator = testing.allocator,
  //   .lines = .fromOwnedSlice(@constCast(&[_]Script.Block{
  //     .{
  //       .command_list = .fromOwnedSlice(@constCast(&[_]Script.Block.Command{
  //         .{
  //           .system_command = .{
  //             .argv = .fromOwnedSlice(@constCast(&[_]Script.String{
  //               .fromOwnedSlice(@constCast(&[_]Script.StringPart{
  //                 .{ .char = 'c' },
  //                 .{ .char = 'm' },
  //                 .{ .char = 'd' },
  //                 .{ .char = '1' },
  //               })),
  //               .fromOwnedSlice(@constCast(&[_]Script.StringPart{
  //                 .{ .char = '-' },
  //                 .{ .char = '-' },
  //                 .{ .char = 'a' },
  //                 .{ .char = 'r' },
  //                 .{ .char = 'g' },
  //                 .{ .char = '1' },
  //               })),
  //               .fromOwnedSlice(@constCast(&[_]Script.StringPart{
  //                 .{ .char = 'f' },
  //                 .{ .char = 'o' },
  //                 .{ .char = 'o' },
  //               })),
  //               .fromOwnedSlice(@constCast(&[_]Script.StringPart{
  //                 .{ .char = '-' },
  //                 .{ .char = '-' },
  //                 .{ .char = 'a' },
  //                 .{ .char = 'r' },
  //                 .{ .char = 'g' },
  //                 .{ .char = '2' },
  //               })),
  //               .fromOwnedSlice(@constCast(&[_]Script.StringPart{
  //                 .{ .char = 'b' },
  //                 .{ .char = 'a' },
  //                 .{ .char = 'r' },
  //               })),
  //             })),
  //             .redirect = null,
  //           }
  //         }
  //       }))
  //     }
  //   })),
  // };

  // try testing.expectEqualDeep(expected, actual);
}
