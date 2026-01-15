const std = @import("std");

pub fn main() !void {
    const fd = try std.posix.socket(std.posix.AF.UNIX, std.posix.SOCK.RAW, std.posix.IPPROTO.RAW);
    _ = fd; // autofix
    const addr = std.posix.sockaddr.un{
        .path = "/tmp/pomozo.sock",
    };
    _ = addr; // autofix
    // std.posix.bind(fd, &addr, @ );

}
