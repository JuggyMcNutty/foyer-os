#!/usr/bin/env python3
"""Frame-pacing probe for a foyer-os box (run as root on the box).

Measures what reaches the TV: every completed page flip, from the kernel's
drm_vblank_event_delivered tracepoint (a private trace instance, removed on
exit), plus GPU clock/load, package power and CPU per process/thread over the
same window.

    ssh root@BOX 'python3 - 20 label' < frame-pacing.py

Reading the output: "dseq" is the number of refresh periods between two
consecutive flips. A 60 fps video on a 60 Hz output should be all 1s, 30 fps
all 2s, 24 fps an even 2/3 mix (3:2 pulldown). Stray 1s and 3s inside a run
of 2s (or 2s inside a run of 1s) are the judder.
"""
import glob
import os
import re
import signal
import sys
import time

secs = float(sys.argv[1]) if len(sys.argv) > 1 else 15
label = sys.argv[2] if len(sys.argv) > 2 else ""
T = "/sys/kernel/tracing"
INST = T + "/instances/foyer_pacing"
HZ = os.sysconf("SC_CLK_TCK")


def w(path, val):
    with open(path, "w") as f:
        f.write(val)


def r(path):
    try:
        # errors="replace": a /proc/PID/cmdline can hold bytes that are not UTF-8
        with open(path, errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def snap():
    procs, threads = {}, {}
    for p in glob.glob("/proc/[0-9]*"):
        pid = p[6:]
        s = r(p + "/stat")
        if not s:
            continue
        rp = s.rfind(")")
        f = s[rp + 2:].split()
        cmd = r(p + "/cmdline").replace("\0", " ")
        m = re.search(r"--type=(\S+)", cmd)
        comm = s[s.find("(") + 1:rp]
        procs[pid] = (comm + ("/" + m.group(1) if m else ""), int(f[11]) + int(f[12]))
        for t in glob.glob(p + "/task/[0-9]*"):
            ts = r(t + "/stat")
            if not ts:
                continue
            trp = ts.rfind(")")
            tf = ts[trp + 2:].split()
            threads[(pid, t.rsplit("/", 1)[1])] = (ts[ts.find("(") + 1:trp], int(tf[11]) + int(tf[12]))
    return procs, threads


def gpu_snap():
    """GPU engine time (ns) per process, from DRM fdinfo; clients deduplicated by id."""
    out = {}
    for p in glob.glob("/proc/[0-9]*"):
        seen, total = set(), {}
        for fdi in glob.glob(p + "/fdinfo/*"):
            txt = r(fdi)
            if "drm-client-id" not in txt:
                continue
            cid = re.search(r"drm-client-id:\s*(\d+)", txt).group(1)
            if cid in seen:
                continue
            seen.add(cid)
            for eng, ns in re.findall(r"drm-engine-(\w+):\s*(\d+) ns", txt):
                total[eng] = total.get(eng, 0) + int(ns)
        if total:
            out[p[6:]] = total
    return out


def planes():
    """Active planes and the framebuffers they scan out (debugfs)."""
    res = []
    for st in sorted(glob.glob("/sys/kernel/debug/dri/*/state"))[:1]:
        base = os.path.dirname(st)
        fbs = {}
        for blk in re.split(r"\n(?=framebuffer\[)", r(base + "/framebuffer")):
            m = re.match(r"framebuffer\[(\d+)\]", blk)
            if m:
                by = re.search(r"allocated by = (.+)", blk)
                fmt = re.search(r"format=(\S+)", blk)
                size = re.search(r"size=(\S+)", blk)
                fbs[m.group(1)] = "%s %s by %s" % (fmt.group(1) if fmt else "?", size.group(1) if size else "?",
                                                   by.group(1).strip() if by else "?")
        for blk in re.split(r"\n(?=plane\[)", r(st)):
            m = re.match(r"plane\[(\d+)\]: (\S+)", blk)
            fb = re.search(r"\n\s*fb=(\d+)", blk)
            if m and fb and fb.group(1) != "0":
                res.append("%s <- fb %s (%s)" % (m.group(2), fb.group(1), fbs.get(fb.group(1), "?")))
    return res


def first(pattern):
    g = sorted(glob.glob(pattern))
    return g[0] if g else None


dev = first("/sys/class/drm/card[0-9]/device/pp_dpm_sclk")
dev = os.path.dirname(dev) if dev else None
rapl = "/sys/class/powercap/intel-rapl:0/energy_uj"


def sclk():
    for line in r(dev + "/pp_dpm_sclk").splitlines() if dev else []:
        if "*" in line:
            return line.split(":")[1].replace("*", "").strip()
    return "?"


def stop(signum, frame):
    """A kill or a dropped ssh session: leave through the clean-up below,
    which a signal that ends the process would skip."""
    sys.exit(1)


signal.signal(signal.SIGTERM, stop)
signal.signal(signal.SIGHUP, stop)
try:
    # inside the try: a signal while the instance is being made leaves through
    # the clean-up too
    os.makedirs(INST, exist_ok=True)
    w(INST + "/tracing_on", "0")
    w(INST + "/trace", "")
    w(INST + "/trace_clock", "mono")
    for ev in ("drm_vblank_event_delivered", "drm_vblank_event"):
        w("%s/events/drm/%s/enable" % (INST, ev), "1")
    p0, t0 = snap()
    g0 = gpu_snap()
    e0 = r(rapl)
    w(INST + "/tracing_on", "1")
    start = time.monotonic()
    clk, busy = {}, []
    while time.monotonic() - start < secs:
        c = sclk()
        clk[c] = clk.get(c, 0) + 1
        b = r(dev + "/gpu_busy_percent").strip() if dev else ""
        if b.isdigit():
            busy.append(int(b))
        time.sleep(0.1)
    w(INST + "/tracing_on", "0")
    dur = time.monotonic() - start
    e1 = r(rapl)
    g1 = gpu_snap()
    p1, t1 = snap()
    trace = r(INST + "/trace")
finally:
    # a second signal must not cut the clean-up short: until it is done, the
    # signals that end the script are ignored
    held = (signal.SIGTERM, signal.SIGHUP, signal.SIGINT)
    before = [signal.signal(sig, signal.SIG_IGN) for sig in held]
    try:
        w(INST + "/tracing_on", "0")
        os.rmdir(INST)
    except OSError:
        pass
    for sig, handler in zip(held, before):
        signal.signal(sig, handler)

flips, vbl = [], []
for line in trace.splitlines():
    m = re.match(r"\s*.+?-\d+\s+\[\d+\]\s+\S+\s+([\d.]+):\s+(\w+):\s+(.*)$", line)
    if not m:
        continue
    ts, ev, rest = float(m.group(1)), m.group(2), m.group(3)
    q = re.search(r"seq=(\d+)", rest)
    c = re.search(r"crtc=(\d+)", rest)
    if not q or not c or c.group(1) != "0":
        continue
    (flips if ev == "drm_vblank_event_delivered" else vbl).append((ts, int(q.group(1))))

mode = ""
for st in glob.glob("/sys/kernel/debug/dri/*/state"):
    m = re.search(r'mode: "(\S+?)": (\d+)', r(st))
    if m:
        mode = "%s@%s" % (m.group(1), m.group(2))
        break
level = r(dev + "/power_dpm_force_performance_level").strip() if dev else "?"
print("== %s  (%.1f s, mode %s, dpm %s)" % (label, dur, mode, level))
dseq = [b[1] - a[1] for a, b in zip(flips, flips[1:])]
dt = sorted((b[0] - a[0]) * 1000 for a, b in zip(flips, flips[1:]))
print("flips: %d  = %.2f/s   (vblank irqs seen: %d)" % (len(flips), len(flips) / dur, len(vbl)))
if dseq:
    hist = {}
    for d in dseq:
        hist[d] = hist.get(d, 0) + 1
    print("dseq histogram: " + "  ".join("%d:%d (%.1f%%)" % (k, v, 100.0 * v / len(dseq)) for k, v in sorted(hist.items())))
    n = len(dt)
    print("flip interval ms: min %.1f  p5 %.1f  p50 %.1f  p95 %.1f  max %.1f" % (dt[0], dt[n // 20], dt[n // 2], dt[min(n - 1, n * 19 // 20)], dt[-1]))
    s = "".join(str(d) if d < 10 else "+" for d in dseq)
    for i in range(0, min(len(s), 360), 120):
        print("  " + s[i:i + 120])
tot = sum(clk.values()) or 1
print("gpu sclk: " + "  ".join("%s %.0f%%" % (k, 100.0 * v / tot) for k, v in sorted(clk.items())) +
      ("   busy avg %.0f%% max %d%%" % (sum(busy) / len(busy), max(busy)) if busy else ""))
gu = []
for pid, eng in g1.items():
    for name, ns in eng.items():
        d = ns - g0.get(pid, {}).get(name, 0)
        if d > 0:
            gu.append((d / 1e6 / dur, p1.get(pid, ("?", 0))[0], pid, name))
gu.sort(reverse=True)
nf = max(len(flips), 1)
print("gpu time by process (ms per second | ms per flip): " +
      "  ".join("%s[%s].%s %.0f|%.1f" % (n, p, e, ms, ms * dur / nf) for ms, n, p, e in gu[:6]))
for pl in planes():
    print("plane " + pl)
if e0.strip().isdigit() and e1.strip().isdigit():
    used = int(e1) - int(e0)
    if used < 0:
        # the energy counter wrapped during the window: it counts up to
        # max_energy_range_uj and starts again
        top = r(os.path.dirname(rapl) + "/max_energy_range_uj").strip()
        used = used + int(top) if top.isdigit() else None
    if used is not None:
        print("package power: %.1f W" % (used / 1e6 / dur))
use = []
for pid, (name, j) in p1.items():
    if pid in p0:
        d = j - p0[pid][1]
        if d > 0:
            use.append((100.0 * d / HZ / dur, name, pid))
use.sort(reverse=True)
print("cpu by process (% of one core): " + "  ".join("%s[%s] %.0f" % (n, p, u) for u, n, p in use[:7]))
tu = []
for key, (name, j) in t1.items():
    if key in t0:
        d = j - t0[key][1]
        if d > 0:
            tu.append((100.0 * d / HZ / dur, name, key[0]))
tu.sort(reverse=True)
print("cpu by thread: " + "  ".join("%s[%s] %.0f" % (n, p, u) for u, n, p in tu[:14]))
