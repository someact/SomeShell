// Three- and four-finger gestures on a touch screen (SomeShell.md section 5,
// "Touch"). Hyprland's own gestures only listen to touchpads, so this reads
// the touch screen beside the compositor (it never grabs it: apps and one- or
// two-finger touches work as if it were not there) and
//   - prints what the fingers did, a line each, for services/Gestures.qml:
//       ready follow|steps   started; `follow`: the virtual touchpad works
//       begin <n>            n (3 or 4) fingers are down
//       swipe <n> <left|right|up|down>
//                            as soon as they went far enough
//       tap <n> <x> <y>      down and up again without moving, around there
//                            (logical px on the monitor)
//       grab <hold|pinch> <x> <y>
//                            four fingers rested, or went apart or together:
//                            they have the window there until `drop`
//       drag <dx> <dy> <sx> <sy>
//                            how far they went since `grab`, and how much wider
//                            and taller the hand is
//       drop
//       end                  all fingers of a gesture lifted
//   - passes a sideways three-finger swipe on through a virtual touchpad
//     (uinput) with four fingers on it, which is Hyprland's workspace swipe:
//     the workspaces follow the fingers and settle by Hyprland's own rules.
//     Without uinput it prints `swipe 3 left|right` instead.
// Arguments: <width> <height> <transform>, the monitor's logical size and its
// Hyprland transform. Standard input, a line each:
//   avoid <x> <y> <w> <h>    touches that start here (logical px) are never
//                            part of a gesture (the on-screen keys)
//   avoid                    nothing to avoid
// It ends when standard input closes.

use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::fd::{AsRawFd, RawFd};
use std::os::unix::fs::OpenOptionsExt;
use std::time::{Duration, Instant};

const EV_SYN: u16 = 0;
const EV_KEY: u16 = 1;
const EV_ABS: u16 = 3;
const SYN_REPORT: u16 = 0;
const SYN_DROPPED: u16 = 3;
const ABS_X: u16 = 0x00;
const ABS_Y: u16 = 0x01;
const MT_SLOT: u16 = 0x2f;
const MT_X: u16 = 0x35;
const MT_Y: u16 = 0x36;
const MT_ID: u16 = 0x39;
const BTN_LEFT: u16 = 0x110;
const BTN_TOOL_FINGER: u16 = 0x145;
const BTN_TOUCH: u16 = 0x14a;
const BTN_TOOL_QUADTAP: u16 = 0x14f;

// Fingers of one gesture land within this time of the first
const LAND: Duration = Duration::from_millis(350);
const TAP: Duration = Duration::from_millis(300);
// Logical px: a tap stays within, a swipe is decided after, and acts after
const TAP_MOVE: f64 = 18.0;
const DECIDE: f64 = 24.0;
const ACT: f64 = 90.0;
// Four fingers resting this long have the window; so does a pinch this wide
const HOLD: Duration = Duration::from_millis(320);
const PINCH: f64 = 36.0;

fn say(line: &str) {
    let mut out = io::stdout().lock();
    if writeln!(out, "{line}").and_then(|_| out.flush()).is_err() {
        std::process::exit(0);
    }
}

// ---- Reading the touch screen ---------------------------------------------

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct AbsInfo {
    value: i32,
    minimum: i32,
    maximum: i32,
    fuzz: i32,
    flat: i32,
    resolution: i32,
}

fn abs_info(fd: RawFd, axis: u16) -> Option<AbsInfo> {
    let mut info = AbsInfo::default();
    // EVIOCGABS(axis) = _IOR('E', 0x40 + axis, struct input_absinfo)
    let req = 0x8018_4540u64 + axis as u64;
    let ok = unsafe { libc::ioctl(fd, req as _, &mut info) } >= 0;
    (ok && info.maximum > info.minimum).then_some(info)
}

#[derive(Clone, Copy, Default)]
struct Slot {
    down: bool,
    new: bool,
    x: f64, // 0..1 on the raw panel
    y: f64,
}

struct Screen {
    file: File,
    ax: AbsInfo,
    ay: AbsInfo,
    slots: Vec<Slot>,
    slot: usize,
    dropped: bool,
}

// Bit `n` of a sysfs capability mask (hex words, the lowest last)
fn sysfs_bit(path: &str, n: usize) -> bool {
    let text = fs::read_to_string(path).unwrap_or_default();
    let words: Vec<u64> = text.split_whitespace().rev().filter_map(|w| u64::from_str_radix(w, 16).ok()).collect();
    words.get(n / 64).is_some_and(|w| w >> (n % 64) & 1 == 1)
}

fn screens() -> Vec<Screen> {
    let mut out = Vec::new();
    let Ok(dir) = fs::read_dir("/sys/class/input") else { return out };
    for e in dir.flatten() {
        let name = e.file_name().to_string_lossy().into_owned();
        if !name.starts_with("event") {
            continue;
        }
        let at = format!("/sys/class/input/{name}/device");
        // INPUT_PROP_DIRECT with multitouch: a touch screen (a pen has no slots)
        if !sysfs_bit(&format!("{at}/properties"), 1) || !sysfs_bit(&format!("{at}/capabilities/abs"), MT_X as usize) {
            continue;
        }
        let Ok(file) = OpenOptions::new().read(true).custom_flags(libc::O_NONBLOCK).open(format!("/dev/input/{name}")) else { continue };
        let fd = file.as_raw_fd();
        let (Some(ax), Some(ay)) = (abs_info(fd, MT_X), abs_info(fd, MT_Y)) else { continue };
        let slots = abs_info(fd, MT_SLOT).map_or(10, |i| i.maximum as usize + 1);
        out.push(Screen { file, ax, ay, slots: vec![Slot::default(); slots], slot: 0, dropped: false });
    }
    out
}

impl Screen {
    // Reads what is there; `frame` runs after each complete report. False
    // when the device is gone.
    fn read(&mut self, mut frame: impl FnMut(&mut [Slot])) -> bool {
        const SIZE: usize = std::mem::size_of::<libc::input_event>();
        let mut buf = [0u8; SIZE * 64];
        loop {
            let n = match self.file.read(&mut buf) {
                Ok(0) => return false,
                Ok(n) => n,
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => return true,
                Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                Err(_) => return false,
            };
            for chunk in buf[..n].chunks_exact(SIZE) {
                let ev: libc::input_event = unsafe { std::ptr::read_unaligned(chunk.as_ptr() as *const _) };
                self.event(ev.type_, ev.code, ev.value, &mut frame);
            }
        }
    }

    fn event(&mut self, kind: u16, code: u16, value: i32, frame: &mut impl FnMut(&mut [Slot])) {
        match (kind, code) {
            (EV_SYN, SYN_DROPPED) => self.dropped = true,
            (EV_SYN, SYN_REPORT) => {
                // Events were lost: forget the fingers, new ones count again
                if self.dropped {
                    self.dropped = false;
                    self.slots.iter_mut().for_each(|s| *s = Slot::default());
                }
                frame(&mut self.slots);
                self.slots.iter_mut().for_each(|s| s.new = false);
            }
            (EV_ABS, MT_SLOT) => self.slot = (value.max(0) as usize).min(self.slots.len() - 1),
            (EV_ABS, MT_ID) => {
                let s = &mut self.slots[self.slot];
                s.down = value >= 0;
                s.new = s.down;
            }
            (EV_ABS, MT_X) => self.slots[self.slot].x = part(value, &self.ax),
            (EV_ABS, MT_Y) => self.slots[self.slot].y = part(value, &self.ay),
            _ => {}
        }
    }
}

fn part(v: i32, a: &AbsInfo) -> f64 {
    (v - a.minimum) as f64 / (a.maximum - a.minimum) as f64
}

// ---- The virtual touchpad ---------------------------------------------------

// libinput needs a moment to see four fingers and drops the first bit of
// their way and any jump, so a quick flick handed over as it is was lost. The
// fingers go down on the pad as soon as three are on the screen, and their way
// is played to it in small steps, to its end even when they lifted already.
struct Pad {
    file: File,
    next_id: i32,
    down: Option<Instant>,
    at: f64,        // where the pad's fingers are, and where they should be
    goal: f64,
    leaving: bool,  // lift once there
}

// 300 x 200 mm at 20 units a millimetre: room for any swipe from the middle
const PAD_W: i32 = 6000;
const PAD_H: i32 = 4000;
const PAD_RES: i32 = 20;
const PAD_FINGERS: usize = 4;
// Pad units for a swipe across the whole screen, and the ones libinput drops at
// the start. Measured with Hyprland's workspace swipe distance of 700
// (input.lua): the screen moves as far as the fingers.
const PAD_SWIPE: f64 = 1171.0;
const PAD_LOST: f64 = 80.0;
// Rest before moving, the time between steps, the longest step (2.5 mm)
const PAD_REST: Duration = Duration::from_millis(40);
const PAD_TICK: i32 = 7;
const PAD_STEP: f64 = 50.0;

#[repr(C)]
struct UinputSetup {
    bus: u16,
    vendor: u16,
    product: u16,
    version: u16,
    name: [u8; 80],
    ff_effects_max: u32,
}
#[repr(C)]
struct UinputAbs {
    code: u16,
    info: AbsInfo,
}

impl Pad {
    fn new() -> io::Result<Pad> {
        let file = OpenOptions::new().write(true).custom_flags(libc::O_NONBLOCK).open("/dev/uinput")?;
        let fd = file.as_raw_fd();
        let set = |req: u32, v: u16| io_ok(unsafe { libc::ioctl(fd, req as _, v as libc::c_int) });
        const UI_SET_EVBIT: u32 = 0x4004_5564;
        const UI_SET_KEYBIT: u32 = 0x4004_5565;
        const UI_SET_ABSBIT: u32 = 0x4004_5567;
        const UI_SET_PROPBIT: u32 = 0x4004_556e;
        const UI_DEV_SETUP: u32 = 0x405c_5503;
        const UI_ABS_SETUP: u32 = 0x401c_5504;
        const UI_DEV_CREATE: u32 = 0x5501;
        set(UI_SET_EVBIT, EV_KEY)?;
        set(UI_SET_EVBIT, EV_ABS)?;
        // Finger, touch, and the double to quintuple tap tools
        for k in [BTN_LEFT, BTN_TOOL_FINGER, BTN_TOUCH, 0x14d, 0x14e, BTN_TOOL_QUADTAP] {
            set(UI_SET_KEYBIT, k)?;
        }
        set(UI_SET_PROPBIT, 0)?; // INPUT_PROP_POINTER
        set(UI_SET_PROPBIT, 2)?; // INPUT_PROP_BUTTONPAD
        for (code, max, res) in [
            (ABS_X, PAD_W, PAD_RES),
            (ABS_Y, PAD_H, PAD_RES),
            (MT_SLOT, PAD_FINGERS as i32 - 1, 0),
            (MT_X, PAD_W, PAD_RES),
            (MT_Y, PAD_H, PAD_RES),
            (MT_ID, 65535, 0),
        ] {
            set(UI_SET_ABSBIT, code)?;
            let abs = UinputAbs { code, info: AbsInfo { maximum: max, resolution: res, ..Default::default() } };
            io_ok(unsafe { libc::ioctl(fd, UI_ABS_SETUP as _, &abs) })?;
        }
        let mut setup = UinputSetup { bus: 6, vendor: 0x5353, product: 0x0003, version: 1, name: [0; 80], ff_effects_max: 0 };
        let name = b"someshell-gestures";
        setup.name[..name.len()].copy_from_slice(name);
        io_ok(unsafe { libc::ioctl(fd, UI_DEV_SETUP as _, &setup) })?;
        io_ok(unsafe { libc::ioctl(fd, UI_DEV_CREATE as _) })?;
        Ok(Pad { file, next_id: 1, down: None, at: 0.0, goal: 0.0, leaving: false })
    }

    fn send(&mut self, events: &[(u16, u16, i32)]) {
        const SIZE: usize = std::mem::size_of::<libc::input_event>();
        let mut bytes = Vec::with_capacity(events.len() * SIZE);
        for &(type_, code, value) in events {
            let mut ev: libc::input_event = unsafe { std::mem::zeroed() };
            ev.type_ = type_;
            ev.code = code;
            ev.value = value;
            bytes.extend_from_slice(unsafe { std::slice::from_raw_parts(&ev as *const _ as *const u8, SIZE) });
        }
        let _ = self.file.write_all(&bytes);
    }

    fn place(i: usize, dx: f64) -> i32 {
        // Fingers 15 mm apart around the middle
        PAD_W / 2 + (i as i32 * 2 - 3) * 150 + dx.round() as i32
    }

    fn press(&mut self) {
        // A new swipe while the last one still plays out: that one ends here
        self.lift();
        self.down = Some(Instant::now());
        self.at = 0.0;
        self.goal = 0.0;
        self.leaving = false;
        let mut e = Vec::new();
        for i in 0..PAD_FINGERS {
            e.push((EV_ABS, MT_SLOT, i as i32));
            e.push((EV_ABS, MT_ID, self.next_id));
            e.push((EV_ABS, MT_X, Self::place(i, 0.0)));
            e.push((EV_ABS, MT_Y, PAD_H / 2));
            self.next_id = self.next_id % 60000 + 1;
        }
        e.extend([(EV_ABS, ABS_X, Self::place(0, 0.0)), (EV_ABS, ABS_Y, PAD_H / 2)]);
        e.extend([(EV_KEY, BTN_TOUCH, 1), (EV_KEY, BTN_TOOL_QUADTAP, 1), (EV_SYN, SYN_REPORT, 0)]);
        self.send(&e);
    }

    fn slide(&mut self, dx: f64) {
        let mut e = Vec::new();
        for i in 0..PAD_FINGERS {
            e.push((EV_ABS, MT_SLOT, i as i32));
            e.push((EV_ABS, MT_X, Self::place(i, dx)));
        }
        e.extend([(EV_ABS, ABS_X, Self::place(0, dx)), (EV_SYN, SYN_REPORT, 0)]);
        self.send(&e);
    }

    // One step towards the goal. False when there is nothing left to do now
    fn tick(&mut self) -> bool {
        let Some(since) = self.down else { return false };
        if since.elapsed() < PAD_REST {
            return self.goal != 0.0 || self.leaving;
        }
        let left = self.goal - self.at;
        if left.abs() >= 1.0 {
            self.at += left.clamp(-PAD_STEP, PAD_STEP);
            self.slide(self.at);
            return true;
        }
        if self.leaving {
            self.lift();
        }
        false
    }

    fn lift(&mut self) {
        if self.down.take().is_none() {
            return;
        }
        let mut e = Vec::new();
        for i in 0..PAD_FINGERS {
            e.push((EV_ABS, MT_SLOT, i as i32));
            e.push((EV_ABS, MT_ID, -1));
        }
        e.extend([(EV_KEY, BTN_TOUCH, 0), (EV_KEY, BTN_TOOL_QUADTAP, 0), (EV_SYN, SYN_REPORT, 0)]);
        self.send(&e);
    }
}

fn io_ok(r: libc::c_int) -> io::Result<()> {
    if r < 0 { Err(io::Error::last_os_error()) } else { Ok(()) }
}

// ---- Telling the gesture ------------------------------------------------------

#[derive(Clone, Copy, PartialEq)]
enum State {
    Idle,     // fewer than three fingers
    Open,     // three or four are down, not decided yet
    Sideways, // three fingers sideways: the pad follows
    Grab,     // four fingers have a window
    Done,     // acted, or not a gesture: wait until all fingers lift
}

struct Gestures {
    w: f64,
    h: f64,
    transform: u32,
    avoid: Option<[f64; 4]>,
    pad: Option<Pad>,
    state: State,
    first: Instant,   // the first finger landed
    began: Instant,   // the third one did
    said: bool,       // `begin` was printed, `end` is due
    count: usize,     // most fingers down at once
    start: Vec<Option<(f64, f64)>>, // where each slot landed
    base: (f64, f64), // how far the fingers were when the count last changed
    moved: f64,
    grab: [f64; 4],   // travel and spread when it was grabbed
    side: f64,        // which way a sideways swipe set out: -1 left, 1 right
}

impl Gestures {
    // Raw panel (0..1) to logical px on the turned monitor
    fn place(&self, s: &Slot) -> (f64, f64) {
        let (mut x, y) = match self.transform % 4 {
            1 => (1.0 - s.y, s.x),
            2 => (1.0 - s.x, 1.0 - s.y),
            3 => (s.y, 1.0 - s.x),
            _ => (s.x, s.y),
        };
        if self.transform >= 4 {
            x = 1.0 - x;
        }
        (x * self.w, y * self.h)
    }

    // How far the fingers that are down went, on average
    fn travel(&self, slots: &[Slot]) -> (f64, f64) {
        let (mut x, mut y, mut n) = (0.0, 0.0, 0.0);
        for (i, s) in slots.iter().enumerate() {
            if let (true, Some(from)) = (s.down, self.start[i]) {
                let at = self.place(s);
                x += at.0 - from.0;
                y += at.1 - from.1;
                n += 1.0;
            }
        }
        if n == 0.0 { (0.0, 0.0) } else { (x / n, y / n) }
    }

    // How much wider and taller the hand is than when it landed
    fn spread(&self, slots: &[Slot]) -> (f64, f64) {
        // Smallest and largest x and y, then and now
        let mut then = [f64::MAX, f64::MIN, f64::MAX, f64::MIN];
        let mut now = then;
        for (i, s) in slots.iter().enumerate() {
            if let (true, Some(from)) = (s.down, self.start[i]) {
                for (b, p) in [(&mut then, from), (&mut now, self.place(s))] {
                    *b = [b[0].min(p.0), b[1].max(p.0), b[2].min(p.1), b[3].max(p.1)];
                }
            }
        }
        (now[1] - now[0] - then[1] + then[0], now[3] - now[2] - then[3] + then[2])
    }

    // The middle of the fingers that are down, or were
    fn middle(&self) -> (f64, f64) {
        let on: Vec<_> = self.start.iter().flatten().collect();
        let n = on.len().max(1) as f64;
        (on.iter().map(|p| p.0).sum::<f64>() / n, on.iter().map(|p| p.1).sum::<f64>() / n)
    }

    fn grab(&mut self, how: &str, slots: &[Slot]) {
        let (t, s) = (self.travel(slots), self.spread(slots));
        let m = self.middle();
        self.grab = [t.0, t.1, s.0, s.1];
        self.state = State::Grab;
        say(&format!("grab {how} {:.0} {:.0}", m.0 + t.0, m.1 + t.1));
    }

    // Four fingers that may still turn into a hold: how long until they do
    // (fingers at rest send nothing, so the loop has to wake for it)
    fn hold_in(&self) -> Option<Duration> {
        // (all four still down: with one lifted early nothing would end the wait)
        let down = self.start.iter().flatten().count();
        (self.state == State::Open && self.count == 4 && down == 4 && self.moved < TAP_MOVE).then(|| HOLD.saturating_sub(self.began.elapsed()))
    }
    fn wake(&mut self, slots: &[Slot]) {
        if self.hold_in() == Some(Duration::ZERO) && slots.iter().filter(|s| s.down).count() == 4 {
            self.grab("hold", slots);
        }
    }

    fn frame(&mut self, slots: &[Slot]) {
        let now = Instant::now();
        self.start.resize(slots.len(), None);
        let before = self.start.iter().filter(|s| s.is_some()).count();
        // (before a finger that lifts now is forgotten)
        let middle = self.middle();
        let mut landed = false;
        let mut lifted = false;
        for (i, s) in slots.iter().enumerate() {
            if s.new {
                if self.start.iter().all(|s| s.is_none()) {
                    self.first = now;
                    self.count = 0;
                    self.moved = 0.0;
                    self.state = State::Idle;
                }
                let at = self.place(s);
                let hit = self.avoid.is_some_and(|[x, y, w, h]| at.0 >= x && at.1 >= y && at.0 <= x + w && at.1 <= y + h);
                // On the keys, or too late to belong to the others
                if (hit || now - self.first > LAND) && !matches!(self.state, State::Sideways | State::Grab) {
                    self.state = State::Done;
                }
                self.start[i] = Some(at);
                landed = true;
            } else if !s.down && self.start[i].take().is_some() {
                lifted = true;
            }
        }
        let down = self.start.iter().filter(|s| s.is_some()).count();
        if down == 0 && before == 0 {
            return;
        }

        if landed && matches!(self.state, State::Idle | State::Open) && down > self.count {
            self.count = down;
            self.base = self.travel(slots);
            match down {
                // (Four can land in one report, without a three before)
                3 | 4 => {
                    if self.state == State::Idle {
                        self.began = now;
                    }
                    self.state = State::Open;
                    self.said = true;
                    say(&format!("begin {down}"));
                    if let Some(pad) = &mut self.pad {
                        if down == 3 { pad.press() } else { pad.lift() }
                    }
                }
                5.. => self.state = State::Done,
                _ => {}
            }
        }

        if self.state == State::Open && !lifted {
            let t = self.travel(slots);
            let (dx, dy) = (t.0 - self.base.0, t.1 - self.base.1);
            self.moved = self.moved.max(dx.hypot(dy));
            let sideways = dx.abs() > dy.abs();
            if self.count == 4 {
                let (sx, sy) = self.spread(slots);
                let wider = sx.abs().max(sy.abs());
                if wider > PINCH && wider > 1.5 * dx.hypot(dy) {
                    self.grab("pinch", slots);
                } else {
                    self.wake(slots);
                }
            }
            if self.count == 3 && self.pad.is_some() {
                if sideways && dx.abs() > DECIDE {
                    self.state = State::Sideways;
                    self.side = dx.signum();
                    self.pad.as_mut().unwrap().goal = dx / self.w * PAD_SWIPE + PAD_LOST * self.side;
                }
            }
            if self.state == State::Open && dx.abs().max(dy.abs()) > ACT {
                let way = match (sideways, if sideways { dx > 0.0 } else { dy > 0.0 }) {
                    (true, true) => "right",
                    (true, false) => "left",
                    (false, true) => "down",
                    (false, false) => "up",
                };
                say(&format!("swipe {} {way}", self.count));
                self.state = State::Done;
            }
        } else if self.state == State::Grab {
            if lifted || landed {
                say("drop");
                self.state = State::Done;
            } else {
                let (t, s, g) = (self.travel(slots), self.spread(slots), self.grab);
                say(&format!("drag {:.0} {:.0} {:.0} {:.0}", t.0 - g[0], t.1 - g[1], s.0 - g[2], s.1 - g[3]));
            }
        } else if self.state == State::Sideways {
            if lifted {
                // The first finger up ends it, so the average does not jump
                self.pad.as_mut().unwrap().leaving = true;
                self.state = State::Done;
            } else if !landed {
                let dx = self.travel(slots).0 - self.base.0;
                self.pad.as_mut().unwrap().goal = dx / self.w * PAD_SWIPE + PAD_LOST * self.side;
            }
        }
        // Not sideways after all: the pad's fingers leave where they landed
        if !matches!(self.state, State::Open | State::Sideways) || self.state == State::Open && lifted {
            if let Some(pad) = &mut self.pad {
                if !pad.leaving {
                    pad.lift();
                }
            }
        }

        if down == 0 {
            if self.state == State::Open && self.moved < TAP_MOVE && now - self.began < TAP {
                say(&format!("tap {} {:.0} {:.0}", self.count, middle.0, middle.1));
            }
            self.state = State::Idle;
            self.count = 0;
            if self.said {
                self.said = false;
                say("end");
            }
        }
    }

    fn command(&mut self, line: &str) {
        let mut words = line.split_whitespace();
        if words.next() == Some("avoid") {
            let v: Vec<f64> = words.filter_map(|w| w.parse().ok()).collect();
            self.avoid = <[f64; 4]>::try_from(v).ok();
        }
    }
}

fn main() {
    let args: Vec<f64> = std::env::args().skip(1).filter_map(|a| a.parse().ok()).collect();
    let [w, h, transform] = args[..] else {
        eprintln!("usage: someshell-touch <width> <height> <transform>");
        std::process::exit(2);
    };
    let mut screens = screens();
    if screens.is_empty() {
        eprintln!("no touch screen that can be read");
        std::process::exit(1);
    }
    let pad = Pad::new().map_err(|e| eprintln!("no virtual touchpad: {e}")).ok();
    let now = Instant::now();
    say(if pad.is_some() { "ready follow" } else { "ready steps" });
    let mut g = Gestures {
        w, h, transform: transform as u32, avoid: None, pad, state: State::Idle, first: now, began: now,
        said: false, count: 0, start: Vec::new(), base: (0.0, 0.0), moved: 0.0, grab: [0.0; 4], side: 0.0,
    };
    // Fingers of two touch screens do not make one gesture: the one touched
    // first has it until it is empty
    let mut owner: Option<usize> = None;
    let mut input = Vec::new();
    let mut playing = false;
    let mut next = Instant::now();
    loop {
        let mut fds: Vec<libc::pollfd> = std::iter::once(0)
            .chain(screens.iter().map(|s| s.file.as_raw_fd()))
            .map(|fd| libc::pollfd { fd, events: libc::POLLIN, revents: 0 })
            .collect();
        // Until the pad's next step, or until four resting fingers are a hold
        let hold = g.hold_in().map_or(-1, |d| d.as_millis() as i32 + 1);
        let wait = if playing { PAD_TICK } else { hold };
        if unsafe { libc::poll(fds.as_mut_ptr(), fds.len() as _, wait) } < 0 {
            if io::Error::last_os_error().kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return;
        }
        if next.elapsed() >= Duration::from_millis(PAD_TICK as u64 - 1) {
            next = Instant::now();
            playing = g.pad.as_mut().is_some_and(|p| p.tick());
        }
        if let Some(i) = owner {
            g.wake(&screens[i].slots);
        }
        if fds[0].revents != 0 {
            let mut buf = [0u8; 512];
            match unsafe { libc::read(0, buf.as_mut_ptr() as *mut _, buf.len()) } {
                n if n <= 0 => return,
                n => input.extend_from_slice(&buf[..n as usize]),
            }
            while let Some(end) = input.iter().position(|&b| b == b'\n') {
                let line: Vec<u8> = input.drain(..=end).collect();
                g.command(&String::from_utf8_lossy(&line));
            }
        }
        for i in 0..screens.len() {
            if fds[i + 1].revents == 0 {
                continue;
            }
            let alive = screens[i].read(|slots| {
                let any = slots.iter().any(|s| s.down);
                if owner.is_none() && any {
                    owner = Some(i);
                }
                if owner == Some(i) {
                    g.frame(slots);
                    if !any {
                        owner = None;
                    }
                }
            });
            playing |= g.pad.as_ref().is_some_and(|p| p.down.is_some() && (p.goal != p.at || p.leaving));
            if !alive {
                // Unplugged: the shell starts this again with what is left.
                // Leaving also lifts the virtual fingers
                return;
            }
        }
    }
}
