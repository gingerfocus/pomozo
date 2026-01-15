// TODO: Update to use 128 bit time before Nov 25, 292279027178 CE

const std = @import("std");
const trm = @import("thermit");
const playback = @import("playback.zig");

const WorkTime: i64 = 25 * 60;
const RestTime: i64 = 5 * 60;

const State = struct {
    const TimerState = enum {
        Work,
        Rest,
    };

    /// Remaining seconds
    remaining: i64,

    /// Sub second timer
    timer: std.time.Timer,

    mode: TimerState = .Work,
    paused: bool = false,

    cycles: usize = 1,

    tty: trm.Terminal,

    pub fn init() !State {
        var tty = try trm.Terminal.init(std.io.getStdErr());

        try tty.enableRawMode();

        const wr = tty.f.writer();
        try trm.enterAlternateScreen(wr);

        const timer = try std.time.Timer.start();

        return State{
            .remaining = WorkTime,
            .timer = timer,
            .tty = tty,
        };
    }

    pub fn next(state: *State) void {
        switch (state.mode) {
            .Work => {
                state.mode = .Break;
                state.remaining = RestTime;
            },
            .Break => {
                state.cycles += 1;
                state.mode = .Work;
                state.remaining = WorkTime;
            },
        }

        state.paused = false;
        state.timer.reset();
    }

    pub fn render(state: *const State) !void {
        const wr = state.tty.f.writer();

        const isOvertime = state.remaining < 0;
        const seconds: u64 = if (isOvertime) @bitCast(-state.remaining) else @bitCast(state.remaining);

        try trm.clear(wr, .All);
        try trm.moveTo(wr, 0, 0);

        try std.fmt.format(wr, "Pomodoro ({s})\n", .{@tagName(state.mode)});

        // TODO: add color to thermit

        {
            if (isOvertime) try wr.print("+", .{});
            if (seconds > 60 * 60) try wr.print("{d}:", .{seconds / 60 * 60});
            try wr.print("{d:0>2}:{d:0>2}\n", .{ (seconds % (60 * 60)) / 60, seconds % 60 });
        }

        if (isOvertime) {
            try std.fmt.format(wr, "[Q]: quit, [Enter]: Next\n", .{});
        } else {
            try std.fmt.format(wr, "[Q]: quit, [Shift S]: Skip, [Space]: pause/resume\n", .{});
        }

        try std.fmt.format(wr, "Session {}", .{state.cycles});
    }

    pub fn deinit(state: State) void {
        const wr = state.tty.f.writer();

        trm.leaveAlternateScreen(wr) catch unreachable;
        state.tty.disableRawMode() catch unreachable;
        state.tty.deinit();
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
    var handle = try ServerHandle.spawn();
    defer handle.deinit();

    var state = try State.init();
    defer state.deinit();

    var polltimeout: i32 = std.time.ms_per_s;

    while (true) {
        state.render();

        // TODO: if a key is held down it is possible for events to be caught in queue
        const event = try state.tty.read(polltimeout);

        switch (event) {
            .Timeout => {},
            .Key => |key| switch (trm.keys.bits(key)) {
                trm.keys.norm('q') => break,

                // testing thing
                trm.keys.norm('p') => try handle.playsound(),

                // skip if not ellapsed
                trm.keys.norm('S') => if (state.remaining > 0) {
                    state.next();
                },
                // pause if not ellapsed
                trm.keys.bits(.{ .character = trm.KeySymbol.Space.toBits() }) => if (state.remaining > 0) {
                    state.paused = !state.paused;
                    state.timer.reset();
                },
                // Move to next if ellapsed
                trm.keys.bits(.{ .character = trm.KeySymbol.Return.toBits() }) => if (state.remaining <= 0) {
                    state.next();
                },

                else => {},
            },
            .End => {
                // try wr.writeAll("tty closed\n");
                break;
            },
            else => {},
        }

        if (!state.paused) {
            if (state.timer.read() >= std.time.ns_per_s) {
                state.timer.reset();
                state.remaining -= 1;
            }

            polltimeout = std.time.ms_per_s - @as(i32, @intCast(state.timer.read() / std.time.ns_per_ms));
            if (polltimeout < 0) polltimeout = 0; // @max
        }
    }
}
