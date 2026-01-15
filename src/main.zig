// TODO: Update to use 128 bit time before Nov 25, 292279027178 CE

const std = @import("std");
const trm = @import("thermit");
const playback = @import("playback.zig");

const State = struct {
    const TimerState = enum {
        Work,
        Break,
    };

    /// Remaining seconds
    remaining: i64,

    /// Sub second timer
    timer: std.time.Timer,

    mode: TimerState = .Work,
    paused: bool = false,

    pub fn init() !State {
        const timer = try std.time.Timer.start();

        return State{
            .remaining = 25 * 60,
            .timer = timer,
        };
    }
};

pub const ServerHandle = struct {
    soundthread: std.Thread,
    soundpipe: std.posix.fd_t,

    pub fn spawn() !ServerHandle {
        const soundPipe = try std.posix.pipe();
        const alsaThread = try std.Thread.spawn(.{}, playback.soundthread, .{soundPipe[0]});

        return .{
            .soundthread = alsaThread,
            .soundpipe = soundPipe[1],
        };
    }

    pub fn playsound(self: *ServerHandle) !void {
        _ = try std.posix.write(self.soundpipe, "x");
    }

    pub fn deinit(handle: ServerHandle) void {
        var self = handle;

        std.posix.close(self.soundpipe);
        self.soundthread.join();
    }
};

pub fn main() !void {
    var tty = try trm.Terminal.init(std.io.getStdErr());
    defer tty.deinit();

    const wr = tty.f.writer();

    try tty.enableRawMode();
    defer tty.disableRawMode() catch unreachable;

    try trm.enterAlternateScreen(wr);
    try trm.moveTo(wr, 0, 0);
    defer trm.leaveAlternateScreen(wr) catch unreachable;

    var handle = try ServerHandle.spawn();
    defer handle.deinit();

    var timeleft: i32 = std.time.ms_per_s;
    var state = try State.init();

    try render(wr, &state);

    while (true) {
        // TODO: if a key is held down it is possible for events to be caught in queue
        const event = try tty.read(timeleft);

        var shouldrender = false;
        switch (event) {
            .Timeout => shouldrender = true,
            .Key => |key| switch (trm.keys.bits(key)) {
                trm.keys.norm('q') => break,
                trm.keys.norm('p') => try handle.playsound(),
                trm.keys.norm('S') => {
                    // TODO: make function

                    switch (state.mode) {
                        .Work => {
                            state.mode = .Break;
                            state.remaining = 5 * 60;
                        },
                        .Break => {
                            state.mode = .Work;
                            state.remaining = 25 * 60;
                        },
                    }

                    state.timer.reset();

                    shouldrender = true;
                },
                trm.keys.bits(.{ .character = trm.KeySymbol.Space.toBits() }) => {
                    // TODO: pause
                },
                else => {
                    // TODO: random key
                },
            },
            .End => {
                try wr.writeAll("tty closed\n");
                break;
            },
            else => {},
        }

        if (state.timer.read() >= std.time.ns_per_s) {
            state.timer.reset();
            state.remaining -= 1;
        }

        timeleft = std.time.ms_per_s - @as(i32, @intCast(state.timer.read() / std.time.ns_per_ms));
        if (timeleft < 0) timeleft = 0; // @max

        if (shouldrender) try render(wr, &state);
    }
}

fn render(wr: std.fs.File.Writer, state: *const State) !void {
    try trm.clear(wr, .All);
    try trm.moveTo(wr, 0, 0);
    try std.fmt.format(wr, "Pomodoro ({any})\n", .{state.mode});

    try formatTime(wr.any(), .{ .seconds = state.remaining });

    try std.fmt.format(wr, "[Q]: quit, [Shift S]: Skip, [Space]: pause/resume\n", .{});
    try std.fmt.format(wr, "Session 1", .{});
}

const TimeOptions = struct {
    seconds: i64,
};

fn formatTime(wr: std.io.AnyWriter, options: TimeOptions) !void {
    const seconds = options.seconds;
    const isOvertime = seconds < 0;

    const sec: u64 = if (isOvertime) @bitCast(-seconds) else @bitCast(seconds);

    if (isOvertime) try wr.print("+", .{});
    if (sec > 60 * 60) try wr.print("{d}:", .{sec / 60 * 60});
    try wr.print("{d:0>2}:{d:0>2}\n", .{ (sec % (60 * 60)) / 60, sec % 60 });
}
