#!/usr/bin/env python3
# Virtual multitouch screen through uinput, for scripted touch tests.
# Usage: vtouch.py "<cmd>; <cmd>; ..."
#   down X Y | move X Y | up | down2 X Y | up2 (a second finger) | wait SEC |
#   fswipe N X1 Y1 X2 Y2 SEC [HOLD] | fdrag N X1 Y1 X2 Y2 HOLD SEC [SPREAD] (rest, then move; SPREAD: the
#   finger distance grows to that many times) | ftap N X Y (N fingers around the point, 0.05 apart along raw Y) | flift N X Y SEC (one of N lifts
#   early, the rest stay) | tap X Y | hold X Y SEC | swipe X1 Y1 X2 Y2 SEC
# X and Y are 0..1 fractions of the raw panel, before Hyprland's
# touchdevice transform. Tablet (DSI-1, transform 3, 1440x900 logical):
# logical (x, y) -> raw (1 - y/900, x/1440). Needs the input group (uinput).
import os, sys, struct, fcntl, time

W, H = 1800, 2880
EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
BTN_TOUCH = 0x14a
ABS_X, ABS_Y = 0, 1
ABS_MT_SLOT, ABS_MT_POSITION_X, ABS_MT_POSITION_Y, ABS_MT_TRACKING_ID = 0x2f, 0x35, 0x36, 0x39
INPUT_PROP_DIRECT = 1
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT, UI_SET_PROPBIT = 0x40045564, 0x40045565, 0x40045567, 0x4004556e
UI_DEV_SETUP, UI_ABS_SETUP, UI_DEV_CREATE, UI_DEV_DESTROY = 0x405c5503, 0x401c5504, 0x5501, 0x5502

fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
for ev in (EV_SYN, EV_KEY, EV_ABS):
    fcntl.ioctl(fd, UI_SET_EVBIT, ev)
fcntl.ioctl(fd, UI_SET_KEYBIT, BTN_TOUCH)
fcntl.ioctl(fd, UI_SET_PROPBIT, INPUT_PROP_DIRECT)
for code, mx in ((ABS_X, W - 1), (ABS_Y, H - 1), (ABS_MT_SLOT, 9), (ABS_MT_POSITION_X, W - 1),
                 (ABS_MT_POSITION_Y, H - 1), (ABS_MT_TRACKING_ID, 65535)):
    fcntl.ioctl(fd, UI_SET_ABSBIT, code)
    fcntl.ioctl(fd, UI_ABS_SETUP, struct.pack("HHiiiiii", code, 0, 0, 0, mx, 0, 0, 10))
fcntl.ioctl(fd, UI_DEV_SETUP, struct.pack("HHHH80sI", 3, 0x1234, 0x5678, 1, b"someshell-vtouch", 0))
fcntl.ioctl(fd, UI_DEV_CREATE)
time.sleep(1.0)  # let the compositor open it

def emit(t, c, v):
    os.write(fd, struct.pack("qqHHi", 0, 0, t, c, v))
def syn():
    emit(EV_SYN, 0, 0)
tid = [100]
def pos(x, y, key=False):
    X, Y = int(x * (W - 1)), int(y * (H - 1))
    emit(EV_ABS, ABS_MT_POSITION_X, X); emit(EV_ABS, ABS_MT_POSITION_Y, Y)
    if key: emit(EV_KEY, BTN_TOUCH, 1)
    emit(EV_ABS, ABS_X, X); emit(EV_ABS, ABS_Y, Y); syn()
def down(x, y):
    tid[0] += 1
    emit(EV_ABS, ABS_MT_SLOT, 0); emit(EV_ABS, ABS_MT_TRACKING_ID, tid[0])
    pos(x, y, key=True)
def up():
    emit(EV_ABS, ABS_MT_SLOT, 0); emit(EV_ABS, ABS_MT_TRACKING_ID, -1)
    emit(EV_KEY, BTN_TOUCH, 0); syn()

# A second finger, down or up while the first one is on the screen
def down2(x, y):
    tid[0] += 1
    emit(EV_ABS, ABS_MT_SLOT, 1); emit(EV_ABS, ABS_MT_TRACKING_ID, tid[0])
    emit(EV_ABS, ABS_MT_POSITION_X, int(x * (W - 1))); emit(EV_ABS, ABS_MT_POSITION_Y, int(y * (H - 1))); syn()
def up2():
    emit(EV_ABS, ABS_MT_SLOT, 1); emit(EV_ABS, ABS_MT_TRACKING_ID, -1); syn()

# N fingers together, side by side on the turned tablet
def fdown(n, x, y):
    for i in range(n):
        tid[0] += 1
        emit(EV_ABS, ABS_MT_SLOT, i); emit(EV_ABS, ABS_MT_TRACKING_ID, tid[0])
        fpos(i, n, x, y)
    emit(EV_KEY, BTN_TOUCH, 1); syn()
def fpos(i, n, x, y, k=1):
    emit(EV_ABS, ABS_MT_POSITION_X, int(x * (W - 1)))
    emit(EV_ABS, ABS_MT_POSITION_Y, int((y + (i - (n - 1) / 2) * 0.05 * k) * (H - 1)))
def fmove(n, x, y, k=1):
    for i in range(n):
        emit(EV_ABS, ABS_MT_SLOT, i); fpos(i, n, x, y, k)
    syn()
def fup(n):
    for i in range(n):
        emit(EV_ABS, ABS_MT_SLOT, i); emit(EV_ABS, ABS_MT_TRACKING_ID, -1)
    emit(EV_KEY, BTN_TOUCH, 0); syn()

try:
    for cmd in sys.argv[1].split(";"):
        a = cmd.split()
        if not a: continue
        f = [float(v) for v in a[1:]]
        if a[0] == "down": down(f[0], f[1])
        elif a[0] == "move": pos(f[0], f[1])
        elif a[0] == "up": up()
        elif a[0] == "ftap": fdown(int(f[0]), f[1], f[2]); time.sleep(0.08); fup(int(f[0]))
        elif a[0] == "flift":
            c = int(f[0]); fdown(c, f[1], f[2]); time.sleep(0.1)
            emit(EV_ABS, ABS_MT_SLOT, c - 1); emit(EV_ABS, ABS_MT_TRACKING_ID, -1); syn()
            time.sleep(f[3]); fup(c - 1)
        elif a[0] == "fdrag":
            c, n, k = int(f[0]), max(2, int(f[6] * 60)), f[7] if len(f) > 7 else 1
            fdown(c, f[1], f[2]); time.sleep(f[5])
            for i in range(1, n + 1):
                time.sleep(f[6] / n); fmove(c, f[1] + (f[3] - f[1]) * i / n, f[2] + (f[4] - f[2]) * i / n, 1 + (k - 1) * i / n)
            time.sleep(0.1); fup(c)
        elif a[0] == "fswipe":
            c, n = int(f[0]), max(2, int(f[5] * 60))
            fdown(c, f[1], f[2])
            for i in range(1, n + 1):
                time.sleep(f[5] / n); fmove(c, f[1] + (f[3] - f[1]) * i / n, f[2] + (f[4] - f[2]) * i / n)
            if len(f) > 6: time.sleep(f[6])
            fup(c)
        elif a[0] == "down2": down2(f[0], f[1])
        elif a[0] == "up2": up2()
        elif a[0] == "wait": time.sleep(f[0])
        elif a[0] == "tap": down(f[0], f[1]); time.sleep(0.08); up()
        elif a[0] == "hold": down(f[0], f[1]); time.sleep(f[2]); up()
        elif a[0] == "swipe":
            n = max(2, int(f[4] * 60))
            down(f[0], f[1])
            for i in range(1, n + 1):
                time.sleep(f[4] / n); pos(f[0] + (f[2] - f[0]) * i / n, f[1] + (f[3] - f[1]) * i / n)
            up()
        time.sleep(0.03)
    time.sleep(0.3)
finally:
    fcntl.ioctl(fd, UI_DEV_DESTROY)
    os.close(fd)
