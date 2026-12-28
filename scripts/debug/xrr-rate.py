#!/usr/bin/env python3
"""What refresh rate does the X server (gamescope's Xwayland) tell its clients? Chromium under
X11 has no vsync signal and runs its frame clock from this number. Reads the current mode of
every active CRTC through libXrandr (ctypes; no X tool needed). Changes nothing.

    DISPLAY=:0 python3 xrr-rate.py
"""
import ctypes
import ctypes.util
import os
import sys


class XRRModeInfo(ctypes.Structure):
    _fields_ = [("id", ctypes.c_ulong), ("width", ctypes.c_uint), ("height", ctypes.c_uint),
                ("dotClock", ctypes.c_ulong), ("hSyncStart", ctypes.c_uint), ("hSyncEnd", ctypes.c_uint),
                ("hTotal", ctypes.c_uint), ("hSkew", ctypes.c_uint), ("vSyncStart", ctypes.c_uint),
                ("vSyncEnd", ctypes.c_uint), ("vTotal", ctypes.c_uint), ("name", ctypes.c_char_p),
                ("nameLength", ctypes.c_uint), ("modeFlags", ctypes.c_ulong)]


class XRRScreenResources(ctypes.Structure):
    _fields_ = [("timestamp", ctypes.c_ulong), ("configTimestamp", ctypes.c_ulong),
                ("ncrtc", ctypes.c_int), ("crtcs", ctypes.POINTER(ctypes.c_ulong)),
                ("noutput", ctypes.c_int), ("outputs", ctypes.POINTER(ctypes.c_ulong)),
                ("nmode", ctypes.c_int), ("modes", ctypes.POINTER(XRRModeInfo))]


class XRRCrtcInfo(ctypes.Structure):
    _fields_ = [("timestamp", ctypes.c_ulong), ("x", ctypes.c_int), ("y", ctypes.c_int),
                ("width", ctypes.c_uint), ("height", ctypes.c_uint), ("mode", ctypes.c_ulong),
                ("rotation", ctypes.c_ushort), ("noutput", ctypes.c_int),
                ("outputs", ctypes.POINTER(ctypes.c_ulong)), ("rotations", ctypes.c_ushort),
                ("npossible", ctypes.c_int), ("possible", ctypes.POINTER(ctypes.c_ulong))]


def lib(name, fallback):
    return ctypes.CDLL(ctypes.util.find_library(name) or fallback)


def main():
    x11 = lib("X11", "libX11.so.6")
    xrr = lib("Xrandr", "libXrandr.so.2")
    x11.XOpenDisplay.restype = ctypes.c_void_p
    x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XDefaultRootWindow.restype = ctypes.c_ulong
    x11.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
    xrr.XRRGetScreenResourcesCurrent.restype = ctypes.POINTER(XRRScreenResources)
    xrr.XRRGetScreenResourcesCurrent.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    xrr.XRRGetCrtcInfo.restype = ctypes.POINTER(XRRCrtcInfo)
    xrr.XRRGetCrtcInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(XRRScreenResources), ctypes.c_ulong]
    name = os.environ.get("DISPLAY", ":0")
    dpy = x11.XOpenDisplay(name.encode())
    if not dpy:
        sys.exit("cannot open display %s" % name)
    res = xrr.XRRGetScreenResourcesCurrent(dpy, x11.XDefaultRootWindow(dpy))
    if not res:
        sys.exit("no RandR screen resources")
    r = res.contents
    modes = {r.modes[i].id: r.modes[i] for i in range(r.nmode)}
    print("display %s: %d crtc, %d output, %d modes" % (name, r.ncrtc, r.noutput, r.nmode))
    for i in range(r.ncrtc):
        ci = xrr.XRRGetCrtcInfo(dpy, res, r.crtcs[i])
        if not ci or not ci.contents.mode:
            continue
        m = modes.get(ci.contents.mode)
        if m is None or not m.hTotal or not m.vTotal:
            print("crtc %d: mode id %d not in the list" % (i, ci.contents.mode))
            continue
        hz = m.dotClock / float(m.hTotal * m.vTotal)
        print("crtc %d: %dx%d  mode '%s'  dot clock %d Hz, total %d x %d  ->  %.4f Hz (%.4f ms per frame)" % (
            i, m.width, m.height, (m.name or b"").decode("ascii", "replace"), m.dotClock, m.hTotal, m.vTotal,
            hz, 1000.0 / hz))
    for i in range(r.nmode):
        m = r.modes[i]
        if m.hTotal and m.vTotal:
            print("  mode '%s': %.4f Hz" % ((m.name or b"").decode("ascii", "replace"),
                                           m.dotClock / float(m.hTotal * m.vTotal)))


if __name__ == "__main__":
    main()
