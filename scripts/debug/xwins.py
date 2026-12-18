#!/usr/bin/env python3
"""List the X11 windows of the gamescope session (pure-python X11: QueryTree, GetGeometry,
GetWindowAttributes, a few properties). Read-only.  usage: python3 xwins.py [:0]"""
import socket
import struct
import sys

disp = (sys.argv[1] if len(sys.argv) > 1 else ":0").lstrip(":")
s = socket.socket(socket.AF_UNIX)
s.connect("/tmp/.X11-unix/X" + disp)


def recvn(n):
    b = b""
    while len(b) < n:
        c = s.recv(n - len(b))
        if not c:
            raise EOFError
        b += c
    return b


s.sendall(struct.pack("<BxHHHHxx", 0x6C, 11, 0, 0, 0))
hdr = recvn(8)
ok, _, major, minor, extra = struct.unpack("<BBHHH", hdr)
body = recvn(extra * 4)
if ok != 1:
    sys.exit("X connection refused: %r" % body[:60])
vendor_len = struct.unpack_from("<H", body, 16)[0]
nfmt = body[21]
off = 32 + ((vendor_len + 3) & ~3) + nfmt * 8
root, = struct.unpack_from("<I", body, off)
rw, rh = struct.unpack_from("<HH", body, off + 20)
print("root 0x%x %dx%d" % (root, rw, rh))


def req(opcode, data, b1=0):
    ln = (4 + len(data) + 3) // 4
    s.sendall(struct.pack("<BBH", opcode, b1, ln) + data + b"\0" * (ln * 4 - 4 - len(data)))
    h = recvn(32)
    if h[0] == 0:
        return None, b""
    extra_len = struct.unpack_from("<I", h, 4)[0]
    return h, recvn(extra_len * 4)


def atom(name):
    h, _ = req(16, struct.pack("<H2x", len(name)) + name.encode(), 1)
    return struct.unpack_from("<I", h, 8)[0] if h else 0


def prop(win, name, length=64):
    a = atom(name)
    if not a:
        return None, b""
    h, d = req(20, struct.pack("<IIIII", win, a, 0, 0, length))
    if not h:
        return None, b""
    fmt = h[1]
    n = struct.unpack_from("<I", h, 16)[0]
    return fmt, d[: n * (fmt // 8 or 1)]


def walk(win, depth):
    h, d = req(15, struct.pack("<I", win))
    if not h:
        return
    kids = struct.unpack("<%dI" % (len(d) // 4), d) if d else ()
    for k in kids:
        g, _ = req(14, struct.pack("<I", k))
        a, _ = req(3, struct.pack("<I", k))
        if not g or not a:
            continue
        depth_bits = g[1]
        x, y, w, hgt = struct.unpack_from("<hhHH", g, 12)
        visual, = struct.unpack_from("<I", a, 8)
        klass, = struct.unpack_from("<H", a, 12)
        map_state = a[26]
        override = a[27]
        _, name = prop(k, "WM_NAME")
        _, cls = prop(k, "WM_CLASS")
        f, ov = prop(k, "STEAM_OVERLAY")
        f2, op = prop(k, "_NET_WM_WINDOW_OPACITY")
        f3, wt = prop(k, "_NET_WM_WINDOW_TYPE")
        wtn = ""
        if wt:
            wa = struct.unpack_from("<I", wt)[0]
            hh, dd = req(17, struct.pack("<I", wa))
            if hh:
                wtn = dd[: struct.unpack_from("<H", hh, 8)[0]].decode(errors="replace")
        if w > 8 and hgt > 8 and (map_state or name or cls):
            print("%s0x%x %dx%d+%d+%d depth=%d %s%s%s name=%r class=%r%s%s%s" % (
                "  " * depth, k, w, hgt, x, y, depth_bits,
                ["unmapped", "unviewable", "MAPPED"][map_state],
                " override-redirect" if override else "", " InputOnly" if klass == 2 else "",
                name.decode(errors="replace")[:50], cls.replace(b"\0", b" ").decode(errors="replace").strip(),
                " STEAM_OVERLAY=%d" % struct.unpack_from("<I", ov)[0] if ov else "",
                " opacity=0x%x" % struct.unpack_from("<I", op)[0] if op else "",
                " type=" + wtn if wtn else ""))
        if depth < 3:
            walk(k, depth + 1)


walk(root, 0)
for rp in ("GAMESCOPE_FOCUSED_WINDOW", "GAMESCOPE_FOCUSED_APP", "GAMESCOPE_FOCUSABLE_WINDOWS", "GAMESCOPE_HDR_OUTPUT_FEEDBACK",
           "GAMESCOPE_FPS_LIMIT", "GAMESCOPE_DYNAMIC_REFRESH", "GAMESCOPE_XWAYLAND_MODE_CONTROL"):
    f, d = prop(root, rp)
    if d:
        print(rp, [hex(v) for v in struct.unpack("<%dI" % (len(d) // 4), d[: len(d) // 4 * 4])])
