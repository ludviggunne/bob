const std = @import("std");
const jack = @import("jack.zig");

const RingBuffer = @import("../buffer.zig").RingBuffer;
const Config = @import("../Config.zig");

const Error = error{
    open_client_failed,
    register_port_failed,
    port_connect_failed,
    sample_rate_mismatch,
} || std.mem.Allocator.Error;

const ThreadData = struct {
    buffer: RingBuffer,
    port: *jack.jack_port_t,
};

client: *jack.jack_client_t,
thread_data: *ThreadData,

fn process_callback(n: u32, args: ?*anyopaque) callconv(.C) c_int {
    const thread_data: *ThreadData = @ptrCast(@alignCast(args.?));
    const ptr = jack.jack_port_get_buffer(thread_data.port, n);
    const buffer: [*]const f32 = @ptrCast(@alignCast(ptr));
    thread_data.buffer.send(buffer[0..n]);
    return 0;
}

pub fn init(config: Config, allocator: std.mem.Allocator) Error!@This() {
    const client = jack.jack_client_open("bob", 0, null) orelse {
        return Error.open_client_failed;
    };
    errdefer _ = jack.jack_client_close(client);

    const sr = jack.jack_get_sample_rate(client);
    if (sr != Config.sample_rate) {
        // TODO: sample rate UI/command line/build option
        std.debug.print("{d} != {d}\n", .{ sr, Config.sample_rate });
        return Error.sample_rate_mismatch;
    }

    const port_type = jack.JACK_DEFAULT_AUDIO_TYPE;
    const port_flags = jack.JackPortIsInput;
    const port = jack.jack_port_register(
        client,
        "capture",
        port_type,
        port_flags,
        0,
    ) orelse return Error.register_port_failed;
    errdefer _ = jack.jack_port_unregister(client, port);

    // See comment in producers/jack.zig
    const src_port: [*c]const u8 = @ptrCast(config.process_id);
    const dst_port: [*c]const u8 = jack.jack_port_name(port);
    if (jack.jack_connect(client, src_port, dst_port) != 0) {
        return Error.port_connect_failed;
    }

    var buffer = try RingBuffer.init(Config.windowSize() * 8, allocator);
    errdefer buffer.deinit(allocator);

    const thread_data = try allocator.create(ThreadData);
    thread_data.buffer = buffer;
    thread_data.port = port;

    _ = jack.jack_set_process_callback(client, process_callback, @ptrCast(thread_data));

    return .{
        .client = client,
        .thread_data = thread_data,
    };
}

pub fn deinit(self: *@This(), allocator: std.mem.Allocator) void {
    self.thread_data.buffer.deinit(allocator);
    _ = jack.jack_port_unregister(self.client, self.thread_data.port);
    _ = jack.jack_client_close(self.client);
    allocator.destroy(self.thread_data);
}

pub fn start(self: *@This()) !void {
    _ = jack.jack_activate(self.client);
}

pub fn stop(self: *@This()) !void {
    _ = jack.jack_deactivate(self.client);
}

pub fn sample(self: *@This()) []const f32 {
    return self.thread_data.buffer.receive();
}
