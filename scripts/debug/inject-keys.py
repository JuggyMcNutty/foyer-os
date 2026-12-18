#!/usr/bin/env python3
"""Type keys on a foyer-os box through a temporary uinput keyboard (as root).

gamescope routes it like any keyboard, so the key goes to whatever is in
front (Foyer or the running app), the same path as Foyer's remote proxy.

    ssh root@BOX 'python3 - enter sleep=2 down down enter' < inject-keys.py
"""
import fcntl
import os
import struct
import sys
import time

KEYS = {"esc": 1, "backspace": 14, "tab": 15, "enter": 28, "space": 57, "f12": 88,
        "home": 102, "up": 103, "left": 105, "right": 106, "down": 108,
        "k": 37, "m": 50, "f": 33, "i": 23, "s": 31}
UI_SET_EVBIT, UI_SET_KEYBIT, UI_DEV_CREATE, UI_DEV_DESTROY = 0x40045564, 0x40045565, 0x5501, 0x5502
EV_SYN, EV_KEY = 0, 1

# Check every step before the keyboard exists: a typo must not leave half a
# sequence typed on the TV. That goes for a time that time.sleep() would
# refuse, too (negative, nan, inf, too large).
steps = []      # (key name, key code) or (None, seconds to sleep)
for arg in sys.argv[1:]:
    if arg.startswith("sleep="):
        try:
            secs = float(arg[6:])
        except ValueError:
            secs = None
        # nan fails the comparison
        if secs is None or not 0 <= secs <= 3600:
            sys.exit("inject-keys: bad step '%s' (sleep=SECONDS, 0 to 3600)" % arg)
        steps.append((None, secs))
    elif arg in KEYS:
        steps.append((arg, KEYS[arg]))
    else:
        sys.exit("inject-keys: unknown key '%s' (known: %s, sleep=SECONDS)" % (arg, " ".join(sorted(KEYS))))
if not steps:
    sys.exit(__doc__)

fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
for code in range(1, 128):          # a whole keyboard block, so libinput classifies it as one
    fcntl.ioctl(fd, UI_SET_KEYBIT, code)
os.write(fd, struct.pack("80sHHHHi", b"foyer-debug-keys", 0x03, 0x1209, 0x0001, 1, 0) + b"\0" * (4 * 64 * 4))
fcntl.ioctl(fd, UI_DEV_CREATE)
time.sleep(1.5)                     # udev + gamescope's libinput need a moment to add it


def emit(etype, code, value):
    os.write(fd, struct.pack("llHHi", 0, 0, etype, code, value))


try:
    for name, value in steps:
        if name is None:
            time.sleep(value)
            continue
        emit(EV_KEY, value, 1); emit(EV_SYN, 0, 0)
        time.sleep(0.06)
        emit(EV_KEY, value, 0); emit(EV_SYN, 0, 0)
        time.sleep(0.4)
        print("key", name)
finally:
    time.sleep(0.3)
    fcntl.ioctl(fd, UI_DEV_DESTROY)
    os.close(fd)
