const std = @import("std");

// Although this function looks imperative, note that its job is to
// declaratively construct a build graph that will be executed by an external
// runner.
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ------------------------------------------------------------------------

    if (b.option([]const u8, "sound", "Notification sound to play")) |sound| {
        const soundPath = b.path(sound);

        const ffmpeg = b.addSystemCommand(&.{
            "ffmpeg",
            "-acodec",
            "pcm_s16le",
            "-f",
            "s16le",
            "-ac",
            "1",
            "-ar",
            "48000",
        });
        ffmpeg.addArg("-i");
        ffmpeg.addFileArg(soundPath);
        const output = ffmpeg.addOutputFileArg("output.raw");

        _ = output;

        ffmpeg.step.dependOn(b.getInstallStep());

        // ffmpeg -i input.mp3 -acodec pcm_s16le -f s16le -ac 1 -ar 48000 output.raw
    }

    // ------------------------------------------------------------------------

    const exe = b.addExecutable(.{
        .name = "pomozo",
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        // .single_threaded = true,
    });
    exe.linkSystemLibrary("asound");
    exe.linkLibC();

    const thermit = b.dependency("thermit", .{});
    exe.root_module.addImport("thermit", thermit.module("thermit"));

    b.installArtifact(exe);

    // ------------------------------------------------------------------------

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| run_cmd.addArgs(args);
    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);

    // ------------------------------------------------------------------------

    // const exe_unit_tests = b.addTest(.{
    //     .root_source_file = b.path("src/main.zig"),
    //     .target = target,
    //     .optimize = optimize,
    // });
    // const run_exe_unit_tests = b.addRunArtifact(exe_unit_tests);
    // const test_step = b.step("test", "Run unit tests");
    // test_step.dependOn(&run_exe_unit_tests.step);
}
