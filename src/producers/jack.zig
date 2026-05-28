const std = @import("std");
const jack = @import("../audio/linux/jack.zig");

const AudioProducerEntry = @import("./AudioProducerEntry.zig");

pub fn enumerateAudioProducers(list: *AudioProducerEntry.List) !void {
    const client = jack.jack_client_open(
        "bob-enumerate",
        0,
        null,
    ) orelse return error.@"Failed to open JACK client";
    defer _ = jack.jack_client_close(client);

    const port_type = jack.JACK_DEFAULT_AUDIO_TYPE;
    const port_flags = jack.JackPortIsOutput;
    const port_list = jack.jack_get_ports(client, "", port_type, port_flags) orelse return;
    defer jack.jack_free(@ptrCast(port_list));

    var i: usize = 0;
    while (port_list[i]) |port| : (i += 1) {

        // Super hacky. We set the PID to the port name,
        // so that the Jack client may connect to it.
        // Jack has a way of querying PID per client, but
        // since a single client may have multiple ports,
        // it's not obvious which port to connect to.
        // A possible alternative would be to connect all
        // ports on the selected client/process and
        // manually interleave their samples. Then we would
        // probably just want to list clients here and not
        // ports.

        var entry: AudioProducerEntry = undefined;
        const name_len = @min(std.mem.len(port), entry.name.len - 1);
        @memcpy(entry.name[0..name_len], std.mem.span(port));
        @memcpy(entry.process_id[0..name_len], std.mem.span(port));
        entry.name[name_len] = 0;
        entry.process_id[name_len] = 0;
        list.append(entry) catch undefined;
    }
}
