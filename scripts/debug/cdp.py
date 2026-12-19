#!/usr/bin/env python3
"""Minimal Chrome DevTools Protocol client (stdlib only) for a Chromium/QtWebEngine/Electron
app started with a remote-debugging port.

    cdp.py [--port N] targets
    cdp.py [--port N] info                 window + <video> state of the YouTube page
    cdp.py [--port N] eval 'JS'            evaluate, print the JSON result
    cdp.py [--port N] nav URL
    cdp.py [--port N] media [SECONDS]      decoder / codec / resolution from the Media domain
    cdp.py [--port N] frames SECONDS       decoded vs dropped frames over a window
    cdp.py [--port N] shot FILE.png        page screenshot
    cdp.py [--port N] gpuinfo              GPU feature status, video decoders, the browser's command line

The port: --port N, else $CDP_PORT, else 9222.
"""
import base64
import json
import os
import select
import socket
import struct
import sys
import time
import urllib.request

args = sys.argv[1:]


def port_number(text, where):
    """A TCP port, 1 to 65535; anything else ends the tool with a message."""
    try:
        port = int(text)
    except ValueError:
        port = 0
    if not 0 < port < 65536:
        sys.exit("cdp: %s takes a port number from 1 to 65535, not '%s'" % (where, text))
    return port


if args and args[0] == "--port":
    if len(args) < 2:
        sys.exit(__doc__)
    PORT = port_number(args[1], "--port")
    args = args[2:]
else:
    # CDP_PORT only counts without --port
    PORT = port_number(os.environ.get("CDP_PORT", "9222"), "CDP_PORT")


def targets():
    return json.load(urllib.request.urlopen("http://127.0.0.1:%d/json" % PORT, timeout=5))


class WS:
    def __init__(self, url):
        hostport, path = url[5:].split("/", 1)
        host, port = hostport.split(":")
        self.s = socket.create_connection((host, int(port)), timeout=20)
        key = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall(("GET /%s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                        "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % (path, hostport, key)).encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            c = self.s.recv(4096)
            if not c:
                raise EOFError("connection closed during the WebSocket handshake")
            buf += c
        head, self.buf = buf.split(b"\r\n\r\n", 1)
        if b" 101 " not in head.split(b"\r\n")[0]:
            raise RuntimeError(head.decode(errors="replace"))
        self.id = 0

    def send(self, obj):
        data = json.dumps(obj).encode()
        mask = os.urandom(4)
        n = len(data)
        hdr = bytes([0x81])
        if n < 126:
            hdr += bytes([0x80 | n])
        elif n < 65536:
            hdr += bytes([0x80 | 126]) + struct.pack(">H", n)
        else:
            hdr += bytes([0x80 | 127]) + struct.pack(">Q", n)
        self.s.sendall(hdr + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def _read(self, n):
        while len(self.buf) < n:
            c = self.s.recv(65536)
            if not c:
                raise EOFError
            self.buf += c
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def recv(self):
        msg = b""
        while True:
            b0, b1 = self._read(2)
            n = b1 & 0x7F
            if n == 126:
                n = struct.unpack(">H", self._read(2))[0]
            elif n == 127:
                n = struct.unpack(">Q", self._read(8))[0]
            payload = self._read(n)
            op = b0 & 0x0F
            if op == 8:
                raise EOFError
            if op in (0, 1, 2):
                msg += payload
                if b0 & 0x80:
                    return json.loads(msg)

    def call(self, method, **params):
        self.id += 1
        self.send({"id": self.id, "method": method, "params": params})
        events = []
        while True:
            m = self.recv()
            if m.get("id") == self.id:
                return m, events
            events.append(m)


def page():
    ts = [t for t in targets() if t.get("type") == "page"]
    yt = [t for t in ts if "youtube.com" in t.get("url", "")]
    if not ts:
        sys.exit("cdp: the browser on port %d has no page target" % PORT)
    t = (yt or ts)[0]
    return WS(t["webSocketDebuggerUrl"]), t


def evaluate(ws, expr):
    m, _ = ws.call("Runtime.evaluate", expression=expr, returnByValue=True, awaitPromise=True)
    r = m.get("result", {})
    if "exceptionDetails" in r:
        return {"exception": r["exceptionDetails"].get("text"), "detail": r.get("result", {}).get("description")}
    return r.get("result", {}).get("value")


VIDEO_JS = """(() => {
  const v = document.querySelector('video');
  const o = {href: location.href, inner: [innerWidth, innerHeight], dpr: devicePixelRatio,
             screen: [screen.width, screen.height], ua: navigator.userAgent, hidden: document.hidden};
  if (v) {
    const q = v.getVideoPlaybackQuality();
    Object.assign(o, {video: [v.videoWidth, v.videoHeight], t: +v.currentTime.toFixed(2), paused: v.paused,
      rate: v.playbackRate, ready: v.readyState, total: q.totalVideoFrames, dropped: q.droppedVideoFrames,
      box: [v.clientWidth, v.clientHeight], dur: v.duration});
  }
  return o;
})()"""

cmd = args[0] if args else "targets"
if cmd in ("eval", "nav", "shot", "frames") and len(args) < 2:
    sys.exit(__doc__)
if cmd == "targets":
    for t in targets():
        print(t.get("type"), t.get("url", "")[:110], "|", t.get("title", "")[:50])
elif cmd == "info":
    ws, t = page()
    print(json.dumps(evaluate(ws, VIDEO_JS)))
elif cmd == "eval":
    ws, t = page()
    print(json.dumps(evaluate(ws, args[1])))
elif cmd == "nav":
    ws, t = page()
    m, _ = ws.call("Page.navigate", url=args[1])
    print(json.dumps(m.get("result", m)))
elif cmd == "shot":
    ws, t = page()
    m, _ = ws.call("Page.captureScreenshot", format="png")
    open(args[1], "wb").write(base64.b64decode(m["result"]["data"]))
    print("wrote", args[1])
elif cmd == "frames":
    # the rates are per second of the window: it needs a length
    try:
        secs = float(args[1])
    except ValueError:
        secs = 0
    if not 0 < secs < float("inf"):
        sys.exit("cdp: frames takes a number of seconds above 0, not '%s'" % args[1])
    ws, t = page()
    a = evaluate(ws, VIDEO_JS)
    time.sleep(secs)
    b = evaluate(ws, VIDEO_JS)
    # either sample is None when the browser returned no value for it
    if not a or not b or "total" not in a or "total" not in b:
        print(json.dumps(b))
    else:
        dt = b["t"] - a["t"]
        print("video %sx%s  media time advanced %.2fs in %.1fs wall  decoded %d (%.2f/s)  dropped %d (%.1f%%)" % (
            b["video"][0], b["video"][1], dt, secs, b["total"] - a["total"], (b["total"] - a["total"]) / secs,
            b["dropped"] - a["dropped"], 100.0 * (b["dropped"] - a["dropped"]) / max(1, b["total"] - a["total"])))
elif cmd == "media":
    # how long to listen for the player's events; 0 takes only those that
    # came with the browser's answer
    secs = 4
    if len(args) > 1:
        try:
            secs = float(args[1])
        except ValueError:
            secs = -1
        if not 0 <= secs < float("inf"):
            sys.exit("cdp: media takes a number of seconds from 0 up, not '%s'" % args[1])
    ws, t = page()
    m, ev = ws.call("Media.enable")
    props = {}
    msgs = []
    end = time.time() + secs
    while True:
        for e in ev:
            p = e.get("params", {})
            if e.get("method") == "Media.playerPropertiesChanged":
                for pr in p.get("properties", []):
                    props.setdefault(p.get("playerId"), {})[pr["name"]] = pr["value"]
            elif e.get("method") in ("Media.playerMessagesLogged", "Media.playerErrorsRaised"):
                for mm in p.get("messages", p.get("errors", [])):
                    msgs.append(json.dumps(mm)[:300])
        ev = []
        left = end - time.time()
        if left <= 0:
            break
        # Wait for the start of the next message, then read all of it: a read
        # that gave up in the middle of a frame would lose the frame's header
        # and take the rest of the stream for garbage.
        if ws.buf or select.select([ws.s], [], [], left)[0]:
            ev = [ws.recv()]
    for pid, pr in props.items():
        print("player", pid)
        for k in sorted(pr):
            print("   %s = %s" % (k, str(pr[k])[:400]))
    for mm in msgs[-12:]:
        print("   msg", mm)
elif cmd == "gpuinfo":
    ver = json.load(urllib.request.urlopen("http://127.0.0.1:%d/json/version" % PORT, timeout=5))
    print("browser:", ver.get("Browser"), "| UA:", ver.get("User-Agent", "")[:80])
    ws = WS(ver["webSocketDebuggerUrl"])
    m, _ = ws.call("SystemInfo.getInfo")
    r = m.get("result", m)
    g = r.get("gpu", {})
    for d in g.get("devices", []):
        print("device:", d.get("vendorString"), d.get("deviceString"), "driver", d.get("driverVendor"), d.get("driverVersion"))
    print("featureStatus:", json.dumps(g.get("featureStatus", {})))
    print("workarounds:", " ".join(g.get("driverBugWorkarounds", [])))
    aux = g.get("auxAttributes", {})
    for k in sorted(aux):
        if any(s in k.lower() for s in ("gl", "angle", "vulkan", "skia", "display", "passthrough", "renderer", "decode")):
            print("  aux %s = %s" % (k, str(aux[k])[:160]))
    print("videoDecoding:", json.dumps(g.get("videoDecoding", []))[:1500])
    print("commandLine:", r.get("commandLine", "")[:1200])
else:
    sys.exit(__doc__)
