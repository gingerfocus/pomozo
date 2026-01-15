const std = @import("std");

const alsa = @cImport({
    @cInclude("alsa/asoundlib.h");
    // @cInclude("alsa/pcm.h");
});

const sound = @embedFile("output.raw");
comptime {
    std.debug.assert(sound.len > 48000);
}

const SAMPLE_RATE = 48000;

pub fn soundthread(events: std.posix.fd_t) !void {
    defer std.posix.close(events);
    var device = try AlsaDevice.init();
    defer device.deinit();

    var buf: [8]u8 = .{0} ** 8;

    while (true) {
        const rs = try std.posix.read(events, &buf);
        if (rs == 0) return;
        std.debug.assert(std.mem.eql(u8, "x", buf[0..rs]));

        try device.playsound();
    }
}

const AlsaDevice = struct {
    const Error = error{
        external,
        card_open,
        get_hw_params,
    };

    pcm: *alsa.snd_pcm_t,

    pub fn init() !AlsaDevice {
        var pcm: ?*alsa.snd_pcm_t = null;
        try check(alsa.snd_pcm_open(&pcm, "default", alsa.SND_PCM_STREAM_PLAYBACK, 0));
        if (pcm == null) return error.card_open;

        // configure the card
        var hw_params: ?*alsa.snd_pcm_hw_params_t = null;
        try check(alsa.snd_pcm_hw_params_malloc(&hw_params));
        if (hw_params == null) return error.get_hw_params;
        defer alsa.snd_pcm_hw_params_free(hw_params);

        try check(alsa.snd_pcm_hw_params_any(pcm, hw_params)); // defaults

        try check(alsa.snd_pcm_hw_params_set_access(pcm, hw_params, alsa.SND_PCM_ACCESS_RW_INTERLEAVED)); // mono means same data in left and right ear
        try check(alsa.snd_pcm_hw_params_set_format(pcm, hw_params, alsa.SND_PCM_FORMAT_S16_LE)); // same as ffmpeg config
        try check(alsa.snd_pcm_hw_params_set_channels(pcm, hw_params, 1)); // mono (again)
        try check(alsa.snd_pcm_hw_params_set_rate(pcm, hw_params, SAMPLE_RATE, 0));

        // 10 writes per sample (1 sample per second)
        try check(alsa.snd_pcm_hw_params_set_periods(pcm, hw_params, 10, 0));
        try check(alsa.snd_pcm_hw_params_set_period_time(pcm, hw_params, 100000, 0)); // 0.1 seconds

        try check(alsa.snd_pcm_hw_params(pcm, hw_params));

        return .{ .pcm = pcm.? };
    }

    pub fn deinit(self: AlsaDevice) void {
        check(alsa.snd_pcm_drain(self.pcm)) catch unreachable;
        check(alsa.snd_pcm_close(self.pcm)) catch unreachable;
    }

    pub fn playsound(self: AlsaDevice) !void {
        try check(alsa.snd_pcm_prepare(self.pcm));
        try check(alsa.snd_pcm_drain(self.pcm));

        var offset: usize = 0;

        while (offset < sound.len) {
            var chunk_sample_count: c_ulong = SAMPLE_RATE;
            const chunk_size = chunk_sample_count * @sizeOf(i16);
            if (offset + chunk_size > sound.len) {
                chunk_sample_count = (sound.len - offset) / @sizeOf(i16);
            }

            const frames: c_long = alsa.snd_pcm_writei(self.pcm, sound[offset..].ptr, chunk_sample_count);
            if (frames < 0) {
                std.debug.print("err: {s}\n", .{std.mem.span(alsa.snd_strerror(@intCast(frames)))});
                // continue;
                return;
            }

            offset += @as(usize, @intCast(frames)) * 2;
        }
    }

    fn check(ret: c_int) Error!void {
        if (ret < 0) {
            const err = alsa.snd_strerror(ret);
            std.log.err("{s} ({})", .{ std.mem.span(err), ret });
            return Error.external;
        }
    }
};
