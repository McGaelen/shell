const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Main exe
    const exe = b.addExecutable(.{
      .name = "zig_practice",
      .use_llvm = true,
      .root_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
      })
    });
    b.installArtifact(exe);

    // Run Step for main exe
    const run_cmd = b.addRunArtifact(exe);
    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    // Tests exe
    const parser_tests = b.addTest(.{
      .name = "zig_practice_test",
      .use_llvm = true,
      .root_module = b.createModule(.{
        .root_source_file = b.path("src/parser.zig"),
        .target = target,
        .optimize = optimize,
      }),
    });
    b.installArtifact(parser_tests);

    // Run Step for test exe
    const run_exe_tests = b.addRunArtifact(parser_tests);
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_exe_tests.step);
}
