const std = @import("std");

const CommandSegmentList = @import("CommandSegmentList.zig");

const Io = std.Io;
const print = std.debug.print;
const log = std.log;
const posix = std.posix;
const ArrayList = std.ArrayList;

const TokenizerState = enum {
  start,

  comment,

  string,

  interpol_start,
  interpol_variable,
  interpol_subcommand,
  interpol_end,

  redirect_start,
  redirect_file,
  redirect_variable,

  end,

  // TODO:
  // multiline string '\\'
  // raw string ''
};

pub fn main(init: std.process.Init) !void {
  const allocator = init.arena.allocator();

  // Accessing command line arguments:
  const args = try init.minimal.args.toSlice(allocator);
  if (args.len < 2) {
    std.process.fatal("Please provide a script to execute", .{});
  }

  // In order to do I/O operations need an `Io` instance.
  const io = init.io;
  const script_file: Io.File = Io.Dir.cwd().openFile(io, args[1], .{}) catch |err| {
    std.process.fatal("{t}", .{err});
  };

  var script_buf: [1]u8 = undefined;
  var script_reader: Io.File.Reader = .init(script_file, io, &script_buf);
  const script = &script_reader.interface;

  var tokenizer_state: TokenizerState = .start;
  var csl = try CommandSegmentList.init(allocator);
  var vars = std.StringHashMap([]const u8).init(init.gpa);
  defer vars.deinit();

  while (script.takeByte()) |char| {

    // If we're inside a comment, skip all chars until we reach a newline.
    if (tokenizer_state == .comment) {
      if (char == '\n') {
        tokenizer_state = .start;
      }
      continue;
    }

    tokenizer_state = switch (char) {
      '#' => .comment,

      // Interpolations start with a left curly.
      // If it's immediately followed by a '$', then it's considered a variable.
      // If it's any other character, it's considered a subcommand (see else prong).
      '{' => .interpol_start,
      '$' => switch (tokenizer_state) {
        .interpol_start => .interpol_variable,
        .redirect_start => .redirect_variable,
        else => .string,
      },
      '}' => .interpol_end,

      // Anytime we see this, it means a redirect is starting.
      // Anything after this is considered part of the redirection (which can include an interpolation)
      '>' => .redirect_start,

      // Whitespace handling:
      // Any whitespace should be effectively ignored, allowing flexible formatting of scripts.
      // This makes it easy to add newlines and indentations around special characters like '>' or '{ $var }'
      // This is why differentiating between the start of a segment and the actual content of the segment is useful.
      // We can ignore any whitespace around the start, and once we're inside the actual content, then whitespace is counted to preserve the meaning of the command.
      ' ', '\n', '\t' => tokenizer_state,

      // We're ready to run the command.
      ';', '|' => .end,

      else => switch (tokenizer_state) {
        .interpol_start => .interpol_subcommand,
        .redirect_start => .redirect_file,
        // If we aren't in an interpolation, a redirect, or a comment, then we must be in a string segment.
        .start, .string, .interpol_end, .end => .string,
        // For all other chars, latch to whatever the prev state was, so it keeps appending chars.
        .interpol_subcommand, .interpol_variable, .redirect_file, .redirect_variable, .comment => tokenizer_state,
      },
    };

    switch (tokenizer_state) {
      .start => {},
      .comment => continue, // skip printing it

      .string =>
        if (csl.list.items.len == 0) {
          // If the list is empty currently, then just create a new string.
          try csl.startString(allocator, char);
        } else switch (csl.list.items[csl.list.items.len - 1]) {
          // If the last item is a string, continue appending to it.
          .string => |*string| try string.append(allocator, char),
          // If the last item is an interpol, then we need to append a new string to the list and append to it.
          .interpol => try csl.startString(allocator, char),
        },

      .interpol_start => try csl.startInterpol(allocator),
      .interpol_variable =>
        if (csl.list.items.len == 0) {
          // If the list is empty, that means we never saw an interpol_start, which is an error.
          std.process.fatal("Found interpol_variable, but the csl is empty!", .{});
        } else switch (csl.list.items[csl.list.items.len - 1]) {
          // If the last item is a string, that's an error
          .string => std.process.fatal("Found interpol_variable, but current csl item is a string.", .{}),
          .interpol => |*interpol| switch (interpol.*) {
            .variable => |*variable| try variable.append(allocator, char),
            // If the last item is an interpol, but it's a subcommand, that's an error
            .subcommand => std.process.fatal("Found interpol_variable, but current csl item is an interpol subcommand.", .{}),
          },
        },
      .interpol_subcommand => {},
      // .interpol_end,

      // .redirect_start,
      .redirect_file => {
        csl.redirect_type = .file;
        try csl.redirect_name.append(allocator, char);
      },
      .redirect_variable => {
        csl.redirect_type = .variable;
        try csl.redirect_name.append(allocator, char);
      },

      .end => {
        // Run it!

        // 0. Print the parsed version for debugging
        const will_pipe_next = char == '|';
        csl.printSelf();
        print("is_piped: {}\n", .{will_pipe_next});


        // 1. Apply interpolations for the command
        // TODO


        // 2. Do command/argv splitting on the result
        //    - this means spaces within interpolations will be accounted for during arg splitting, similar to bash/sh. (fish doesn't do that!)
        const argv = try csl.toArgv(allocator, &vars);
        print("argv: ", .{});
        for (argv) |arg| {
          print("\"{s}\" ", .{arg});
        }
        print("\n\n", .{});


        // 3. Prepare redirection destination:
        //    - if it's a variable, create it if it doesn't exist
        //    - if it's a file, apply interpolations (supports variables and subcommands)
        //      - if the interpolation resolves to something that starts with $, it is saved to a file with that literal name! It does NOT go back to being saved to a variable.
        // TODO


        // 4. If it's piped, create the % variable
        // TODO


        // 5. Call execvp()/std.process.spawn()
        var child = try std.process.spawn(io, .{
          .argv = argv,
          .stdin = if (vars.contains("$%")) .pipe else .inherit,
          .stdout = if (will_pipe_next or csl.redirect_type != .none) .pipe else .inherit,
        });
        defer child.kill(io);

        // Set stdin if we need to
        if (child.stdin) |childStdinFile| {
          // defer childStdinFile.close(io);

          if (vars.get("$%")) |pipeVar| {
            var buf: [100]u8 = undefined;
            var childStdoutReader: Io.File.Writer = .init(childStdinFile, io, &buf);
            const childStdin = &childStdoutReader.interface;

            try childStdin.writeAll(pipeVar);
            try childStdin.flush();
            childStdinFile.close(io);
            child.stdin = null;
          }
        }

        // Capture standard out if we need to
        if (child.stdout) |childStdoutFile| {
          var buf: [100]u8 = undefined;
          var childStdoutReader: Io.File.Reader = .init(childStdoutFile, io, &buf);
          const childStdout = &childStdoutReader.interface;
          var childStdoutArray = try ArrayList(u8).initCapacity(allocator, 100);

          while (childStdout.take(100)) |chunk| {
            try childStdoutArray.appendSlice(allocator, chunk);
          } else |err| if (err != error.EndOfStream) {
            std.process.fatal("Error while capturing stdout from child.", .{});
          }

          const childStdoutSlice = try childStdoutArray.toOwnedSlice(allocator);
          // print("{s}\n", .{childStdoutSlice});

          if (will_pipe_next) {
            // set the % variable
            try vars.put("$%", childStdoutSlice);
          } else switch (csl.redirect_type) {
            .file => {
              // TODO: open the file
            },
            .variable => try vars.put(csl.redirect_name.items, childStdoutSlice),
            .none => unreachable,
          }
        }


        // Wait for the child to finish, then blow up if it returned an error.
        var term = try child.wait(io);
        if (!term.success()) {
          std.process.fatal("process failed", .{});
        }


        // 6. Cleanup - free the arena and prep the next go round
        _ = init.arena.reset(.retain_capacity);
        csl = try CommandSegmentList.init(allocator);


        // start it all again!
        tokenizer_state = .start;
      },
      else => {},
    }

    // print("{c} {}\n", .{ char, tokenizer_state });
  } else |err| switch (err) {
    error.EndOfStream => log.info("Finished running script.", .{}),
    else => return err,
  }
}
