// someshell-watch: reads the text in a box of one window as it changes
// (the Translate panel of the game overlay, shell/services/Overlay.qml).
//
//   someshell-watch <window> <x> <y> <w> <h> <languages>
//       window     the window's ext-foreign-toplevel id (Hyprland: stableId)
//       x y w h    the box, as fractions (0..1) of the window
//       languages  tesseract's, e.g. eng or jpn+eng
//   someshell-watch --read <picture.pgm> <languages>
//       reads one grey picture as if it were the box (tests)
//
// One JSON line per change on stdout:
//   {"text":"…"}   the text now in the box ("" when it went away)
//   {"error":"…"}  and the process ends (the window closed, no protocol)
//
// The window itself is captured, not the screen, so what the shell draws over
// it is never read. The compositor sends a frame only after the window
// changed, and at most one every FRAME_GAP is asked for. A frame costs a copy
// and a few passes over the box; tesseract runs only when the text-like pixels
// changed and then stood still for SETTLE, or, when they never stand still
// (subtitles over a moving picture), every IMPATIENT.

use std::io::Write;
use std::os::fd::{AsFd, AsRawFd, FromRawFd, OwnedFd};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

use wayland_client::protocol::{wl_buffer, wl_registry, wl_shm, wl_shm_pool};
use wayland_client::{delegate_noop, event_created_child, Connection, Dispatch, EventQueue, QueueHandle, WEnum};
use wayland_protocols::ext::foreign_toplevel_list::v1::client::{
    ext_foreign_toplevel_handle_v1::{self, ExtForeignToplevelHandleV1},
    ext_foreign_toplevel_list_v1::{self, ExtForeignToplevelListV1},
};
use wayland_protocols::ext::image_capture_source::v1::client::{
    ext_foreign_toplevel_image_capture_source_manager_v1::ExtForeignToplevelImageCaptureSourceManagerV1,
    ext_image_capture_source_v1::ExtImageCaptureSourceV1,
};
use wayland_protocols::ext::image_copy_capture::v1::client::{
    ext_image_copy_capture_frame_v1::{self, ExtImageCopyCaptureFrameV1},
    ext_image_copy_capture_manager_v1::{self, ExtImageCopyCaptureManagerV1},
    ext_image_copy_capture_session_v1::{self, ExtImageCopyCaptureSessionV1},
};

const FRAME_GAP: Duration = Duration::from_millis(250);
const SETTLE: Duration = Duration::from_millis(300);
const IMPATIENT: Duration = Duration::from_millis(1500);
// A new line is read once more after this: the first look can catch it half
// faded in, or with something bright behind it
const SECOND_LOOK: Duration = Duration::from_millis(900);
// The text-like pixels are compared in cells of this many pixels
const CELL: usize = 8;

// ── The window's frames ─────────────────────────────────────────────────

#[derive(Default)]
struct State {
    shm: Option<wl_shm::WlShm>,
    list: Option<ExtForeignToplevelListV1>,
    sources: Option<ExtForeignToplevelImageCaptureSourceManagerV1>,
    copier: Option<ExtImageCopyCaptureManagerV1>,
    windows: Vec<(ExtForeignToplevelHandleV1, String)>,

    // What the session wants its buffers to be
    size: (u32, u32),
    format: Option<wl_shm::Format>,
    ready_for_buffers: bool,
    frame_ready: bool,
    frame_failed: bool,
    stopped: bool,
}

impl State {
    // The first of a new set of buffer wishes: the old ones no longer count
    fn renew(&mut self) {
        if self.ready_for_buffers {
            self.ready_for_buffers = false;
            self.format = None;
        }
    }
}

impl Dispatch<wl_registry::WlRegistry, ()> for State {
    fn event(s: &mut Self, reg: &wl_registry::WlRegistry, ev: wl_registry::Event, _: &(), _: &Connection, qh: &QueueHandle<Self>) {
        if let wl_registry::Event::Global { name, interface, .. } = ev {
            match interface.as_str() {
                "wl_shm" => s.shm = Some(reg.bind(name, 1, qh, ())),
                "ext_foreign_toplevel_list_v1" => s.list = Some(reg.bind(name, 1, qh, ())),
                "ext_foreign_toplevel_image_capture_source_manager_v1" => s.sources = Some(reg.bind(name, 1, qh, ())),
                "ext_image_copy_capture_manager_v1" => s.copier = Some(reg.bind(name, 1, qh, ())),
                _ => {}
            }
        }
    }
}

impl Dispatch<ExtForeignToplevelListV1, ()> for State {
    fn event(s: &mut Self, _: &ExtForeignToplevelListV1, ev: ext_foreign_toplevel_list_v1::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {
        if let ext_foreign_toplevel_list_v1::Event::Toplevel { toplevel } = ev {
            s.windows.push((toplevel, String::new()));
        }
    }
    event_created_child!(State, ExtForeignToplevelListV1, [
        ext_foreign_toplevel_list_v1::EVT_TOPLEVEL_OPCODE => (ExtForeignToplevelHandleV1, ()),
    ]);
}

impl Dispatch<ExtForeignToplevelHandleV1, ()> for State {
    fn event(s: &mut Self, h: &ExtForeignToplevelHandleV1, ev: ext_foreign_toplevel_handle_v1::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {
        if let ext_foreign_toplevel_handle_v1::Event::Identifier { identifier } = ev {
            if let Some(w) = s.windows.iter_mut().find(|w| w.0 == *h) {
                w.1 = identifier;
            }
        }
    }
}

impl Dispatch<ExtImageCopyCaptureSessionV1, ()> for State {
    fn event(s: &mut Self, _: &ExtImageCopyCaptureSessionV1, ev: ext_image_copy_capture_session_v1::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {
        use ext_image_copy_capture_session_v1::Event;
        match ev {
            // Size and formats come in any order, all of them again after a
            // change, and end with Done
            Event::BufferSize { width, height } => {
                s.renew();
                s.size = (width, height);
            }
            Event::ShmFormat { format } => {
                s.renew();
                if let WEnum::Value(f) = format {
                    if bytes_of(f).is_some() && s.format.is_none() {
                        s.format = Some(f);
                    }
                }
            }
            Event::Done => s.ready_for_buffers = true,
            Event::Stopped => s.stopped = true,
            _ => {}
        }
    }
}

impl Dispatch<ExtImageCopyCaptureFrameV1, ()> for State {
    fn event(s: &mut Self, _: &ExtImageCopyCaptureFrameV1, ev: ext_image_copy_capture_frame_v1::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {
        match ev {
            ext_image_copy_capture_frame_v1::Event::Ready => s.frame_ready = true,
            ext_image_copy_capture_frame_v1::Event::Failed { .. } => s.frame_failed = true,
            _ => {}
        }
    }
}

delegate_noop!(State: ignore wl_shm::WlShm);
delegate_noop!(State: ignore wl_shm_pool::WlShmPool);
delegate_noop!(State: ignore wl_buffer::WlBuffer);
delegate_noop!(State: ignore ExtForeignToplevelImageCaptureSourceManagerV1);
delegate_noop!(State: ignore ExtImageCaptureSourceV1);
delegate_noop!(State: ignore ExtImageCopyCaptureManagerV1);

// Where red, green and blue are in a pixel: shifts and bits per channel
fn bytes_of(f: wl_shm::Format) -> Option<([u32; 3], u32)> {
    use wl_shm::Format::*;
    Some(match f {
        Argb8888 | Xrgb8888 => ([16, 8, 0], 8),
        Abgr8888 | Xbgr8888 => ([0, 8, 16], 8),
        Argb2101010 | Xrgb2101010 => ([20, 10, 0], 10),
        Abgr2101010 | Xbgr2101010 => ([0, 10, 20], 10),
        _ => return None,
    })
}

// One shared buffer the compositor copies the window into
struct Shared {
    map: *mut u8,
    len: usize,
    size: (u32, u32),
    format: wl_shm::Format,
    buffer: wl_buffer::WlBuffer,
}

impl Shared {
    fn new(shm: &wl_shm::WlShm, size: (u32, u32), format: wl_shm::Format, qh: &QueueHandle<State>) -> Option<Shared> {
        let stride = size.0 as usize * 4;
        let len = stride * size.1 as usize;
        // (the pool wants a size that fits an i32)
        if len == 0 || len > i32::MAX as usize {
            return None;
        }
        unsafe {
            let raw = libc::memfd_create(c"someshell-watch".as_ptr(), libc::MFD_CLOEXEC);
            if raw < 0 {
                return None;
            }
            let fd = OwnedFd::from_raw_fd(raw);
            if libc::ftruncate(raw, len as libc::off_t) != 0 {
                return None;
            }
            let map = libc::mmap(std::ptr::null_mut(), len, libc::PROT_READ | libc::PROT_WRITE, libc::MAP_SHARED, raw, 0);
            if map == libc::MAP_FAILED {
                return None;
            }
            let pool = shm.create_pool(fd.as_fd(), len as i32, qh, ());
            let buffer = pool.create_buffer(0, size.0 as i32, size.1 as i32, stride as i32, format, qh, ());
            pool.destroy();
            Some(Shared { map: map as *mut u8, len, size, format, buffer })
        }
    }

    // The box, as the two kinds of text it can hold: light (white letters are
    // bright in every colour, so the weakest one tells them from a coloured
    // picture) and dark (the same, turned over)
    fn planes(&self, b: &[f64; 4]) -> [Grey; 2] {
        let (fw, fh) = (self.size.0 as f64, self.size.1 as f64);
        let x0 = ((b[0] * fw) as usize).min(self.size.0 as usize - 1);
        let y0 = ((b[1] * fh) as usize).min(self.size.1 as usize - 1);
        let w = ((b[2] * fw).round() as usize).clamp(1, self.size.0 as usize - x0);
        let h = ((b[3] * fh).round() as usize).clamp(1, self.size.1 as usize - y0);
        let (at, bits) = bytes_of(self.format).unwrap();
        let mask = (1u32 << bits) - 1;
        let mut light = Vec::with_capacity(w * h);
        let mut dark = Vec::with_capacity(w * h);
        for y in y0..y0 + h {
            for x in x0..x0 + w {
                let i = (y * self.size.0 as usize + x) * 4;
                // The compositor is done with the buffer (frame ready) until
                // the next capture is asked for
                let v = unsafe { (self.map.add(i) as *const u32).read_volatile() };
                let c = at.map(|a| (((v >> a) & mask) >> (bits - 8)) as u8);
                light.push(c[0].min(c[1]).min(c[2]));
                dark.push(255 - c[0].max(c[1]).max(c[2]));
            }
        }
        [Grey::new(w, h, light), Grey::new(w, h, dark)]
    }
}

impl Drop for Shared {
    fn drop(&mut self) {
        self.buffer.destroy();
        unsafe { libc::munmap(self.map as *mut libc::c_void, self.len) };
    }
}

// ── The picture: which pixels are text ──────────────────────────────────

// One plane of the box where text is bright
struct Grey {
    w: usize,
    h: usize,
    px: Vec<u8>,
    // The brightness where text begins and where it is full; None when
    // nothing stands out
    ink: Option<(u8, u8)>,
}

impl Grey {
    fn new(w: usize, h: usize, px: Vec<u8>) -> Grey {
        let mut count = [0usize; 256];
        for &p in &px {
            count[p as usize] += 1;
        }
        // The brightness under which `part` of the pixels are
        let level = |part: f64| {
            let want = (px.len() as f64 * part) as usize;
            let mut sum = 0;
            for (v, n) in count.iter().enumerate() {
                sum += n;
                if sum > want {
                    return v as i32;
                }
            }
            255
        };
        let (mid, mut high) = (level(0.5), level(0.99));
        // A short line in a roomy box is less than that hundredth: as few
        // bright pixels as a word has
        if high - mid < 40 {
            high = level(1.0 - 80.0 / px.len().max(8000) as f64);
        }
        let ink = (high - mid >= 40).then(|| ((mid + (high - mid) * 2 / 5) as u8, (mid + (high - mid) * 9 / 10) as u8));
        Grey { w, h, px, ink }
    }
    fn contrast(&self) -> u8 {
        self.ink.map_or(0, |i| i.1 - i.0)
    }

    // How many text-like pixels each cell has: what is compared between frames,
    // so a picture moving behind white letters does not count as new text
    fn cells(&self) -> Vec<u8> {
        let Some((from, full)) = self.ink else { return Vec::new() };
        let cut = ((from as u16 + full as u16) / 2) as u8;
        let cols = self.w.div_ceil(CELL);
        let mut out = vec![0u8; cols * self.h.div_ceil(CELL)];
        for (i, &p) in self.px.iter().enumerate() {
            if p >= cut {
                let c = &mut out[i / self.w / CELL * cols + i % self.w / CELL];
                *c += 1;
            }
        }
        out
    }

    // Black on white, larger, as tesseract likes it (binary PGM)
    fn page(&self) -> Option<Vec<u8>> {
        let (from, full) = self.ink?;
        let area = self.w * self.h;
        let grow = if area < 60_000 { 3 } else if area < 600_000 { 2 } else { 1 };
        let margin = 10;
        let (w, h) = (self.w * grow + 2 * margin, self.h * grow + 2 * margin);
        let ink = |x: usize, y: usize| -> f32 {
            let p = self.px[y.min(self.h - 1) * self.w + x.min(self.w - 1)];
            ((p.saturating_sub(from)) as f32 / (full - from).max(1) as f32).min(1.0)
        };
        let mut out = format!("P5\n{w} {h}\n255\n").into_bytes();
        for y in 0..h {
            for x in 0..w {
                if x < margin || y < margin || x >= w - margin || y >= h - margin {
                    out.push(255);
                    continue;
                }
                let (fx, fy) = ((x - margin) as f32 / grow as f32, (y - margin) as f32 / grow as f32);
                let (x0, y0) = (fx as usize, fy as usize);
                let (dx, dy) = (fx - x0 as f32, fy - y0 as f32);
                let v = ink(x0, y0) * (1.0 - dx) * (1.0 - dy) + ink(x0 + 1, y0) * dx * (1.0 - dy)
                    + ink(x0, y0 + 1) * (1.0 - dx) * dy + ink(x0 + 1, y0 + 1) * dx * dy;
                out.push(255 - (v * 255.0) as u8);
            }
        }
        Some(out)
    }
}

// How much of the text changed: 0 the same, 1 all of it
fn difference(a: &[u8], b: &[u8]) -> f64 {
    if a.len() != b.len() {
        return 1.0;
    }
    let (mut used, mut changed) = (0, 0);
    for (&x, &y) in a.iter().zip(b) {
        if x > 6 || y > 6 {
            used += 1;
            changed += (x.abs_diff(y) > 12) as usize;
        }
    }
    if used == 0 { 0.0 } else { changed as f64 / used as f64 }
}

// ── The text ────────────────────────────────────────────────────────────

// What tesseract is sure of in a page
fn read_text(page: &[u8], languages: &str) -> Option<String> {
    let mut child = Command::new("tesseract")
        .args(["stdin", "stdout", "-l", languages, "--psm", "6", "-c", "tessedit_do_invert=0", "tsv"])
        // One core: the game needs the others
        .env("OMP_THREAD_LIMIT", "1")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let mut stdin = child.stdin.take()?;
    let _ = stdin.write_all(page);
    drop(stdin);
    let out = child.wait_with_output().ok()?;
    if !out.status.success() {
        return None;
    }
    Some(sure_words(&String::from_utf8_lossy(&out.stdout), languages))
}

fn is_thai(c: char) -> bool {
    ('\u{0e00}'..='\u{0e7f}').contains(&c)
}
// A letter or a number (Thai vowels and tone marks do not count as such)
fn is_letter(c: char) -> bool {
    c.is_alphanumeric() || is_thai(c)
}
// Thai, Chinese, Japanese: words are not kept apart by spaces
fn is_joined(c: char) -> bool {
    is_thai(c) || ('\u{2e80}'..='\u{9fff}').contains(&c) || ('\u{f900}'..='\u{ffef}').contains(&c)
}

// The lines of tesseract's table, without what a picture behind the text left:
// words it is unsure of, and lines that are hardly letters
fn sure_words(table: &str, languages: &str) -> String {
    let both = languages.contains("tha") && languages.contains("eng");
    struct Word<'a> { left: i32, width: i32, height: i32, sure: f32, text: &'a str }
    let mut lines: Vec<(String, Vec<Word>)> = Vec::new();
    for row in table.lines() {
        let c: Vec<&str> = row.split('\t').collect();
        if c.len() < 12 || c[0] != "5" || c[11].trim().is_empty() {
            continue;
        }
        let n = |i: usize| c[i].parse::<i32>().unwrap_or(0);
        let line = c[1..5].join(".");
        if lines.last().map(|l| &l.0) != Some(&line) {
            lines.push((line, Vec::new()));
        }
        let word = Word { left: n(6), width: n(8), height: n(9), sure: c[10].parse().unwrap_or(0.0), text: c[11].trim() };
        lines.last_mut().unwrap().1.push(word);
    }
    let mut out = Vec::new();
    for (_, mut words) in lines {
        let latin = words.iter().any(|w| w.sure >= 30.0 && w.text.chars().filter(char::is_ascii_alphabetic).count() >= 3);
        words.retain(|w| w.sure >= 30.0
            // English read as Thai: loose one- or two-letter bits between Latin words
            && !(both && latin && w.text.chars().count() <= 2 && w.text.chars().all(is_thai)));
        let weight: f32 = words.iter().map(|w| w.text.chars().count() as f32).sum();
        let sure: f32 = words.iter().map(|w| w.sure * w.text.chars().count() as f32).sum::<f32>() / weight.max(1.0);
        let letters = words.iter().flat_map(|w| w.text.chars()).filter(|&c| is_letter(c)).count();
        let longest = words.iter().map(|w| w.text.chars().filter(|&c| is_letter(c)).count()).max().unwrap_or(0);
        if sure < 60.0 || (letters as f32) < weight * 0.6 || letters < 2 || (longest < 2 && !words[0].text.chars().any(is_joined)) {
            continue;
        }
        let mut text = String::new();
        let mut end = 0;
        for w in &words {
            let joined = text.chars().last().is_some_and(is_joined) && w.text.chars().next().is_some_and(is_joined);
            if !text.is_empty() && (!joined || (w.left - end) * 3 > w.height) {
                text.push(' ');
            }
            text.push_str(w.text);
            end = w.left + w.width;
        }
        out.push(text);
    }
    out.join("\n")
}

fn letters(text: &str) -> usize {
    text.chars().filter(|&c| is_letter(c)).count()
}

// The same line read slightly differently is not a new line
fn alike(a: &str, b: &str) -> bool {
    let norm = |s: &str| -> Vec<char> { s.chars().filter(|&c| is_letter(c)).flat_map(char::to_lowercase).collect() };
    let (a, b) = (norm(a), norm(b));
    let longer = a.len().max(b.len());
    if longer == 0 || a == b {
        return true;
    }
    if a.is_empty() || b.is_empty() || longer > 600 {
        return false;
    }
    let mut row: Vec<usize> = (0..=b.len()).collect();
    for (i, ca) in a.iter().enumerate() {
        let mut corner = row[0];
        row[0] = i + 1;
        for (j, cb) in b.iter().enumerate() {
            let cost = corner + (ca != cb) as usize;
            corner = row[j + 1];
            row[j + 1] = cost.min(row[j] + 1).min(corner + 1);
        }
    }
    row[b.len()] * 10 <= longer
}

fn say(key: &str, value: &str) {
    let mut out = format!("{{\"{key}\":\"");
    for c in value.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            c if (c as u32) < 32 => out.push(' '),
            c => out.push(c),
        }
    }
    out.push_str("\"}\n");
    let mut stdout = std::io::stdout();
    // Nobody listens any more: the shell is gone
    if stdout.write_all(out.as_bytes()).and_then(|_| stdout.flush()).is_err() {
        std::process::exit(0);
    }
}

fn fail(why: &str) -> ! {
    say("error", why);
    std::process::exit(1);
}

// ── The watch ───────────────────────────────────────────────────────────

struct Watch {
    // The last frame's planes (light text, dark text), and which one is the
    // text's: known once a reading found words
    planes: Option<[Grey; 2]>,
    kind: Option<usize>,
    // The text-like pixels of the last frame, and of the one last read
    last: Vec<u8>,
    seen: Vec<u8>,
    changed: Option<Instant>, // when they last changed (None: read already)
    since: Option<Instant>,   // when the first unread change came
    again: Option<Instant>,   // when to take the second look
    told: String,
    languages: String,
}

impl Watch {
    // The plane to follow: the text's, or the one with more contrast
    fn follow(&self, p: &[Grey; 2]) -> usize {
        self.kind.unwrap_or((p[1].contrast() > p[0].contrast()) as usize)
    }

    fn frame(&mut self, planes: [Grey; 2]) {
        let now = Instant::now();
        let cells = planes[self.follow(&planes)].cells();
        self.planes = Some(planes);
        if difference(&cells, &self.last) > 0.08 {
            self.changed = Some(now);
            self.since.get_or_insert(now);
        }
        self.last = cells;
    }

    // When to read next, if anything waits
    fn due(&self) -> Option<Instant> {
        let change = self.changed.zip(self.since).map(|(c, s)| (c + SETTLE).min(s + IMPATIENT));
        match (change, self.again) {
            (Some(a), Some(b)) => Some(a.min(b)),
            (a, b) => a.or(b),
        }
    }

    fn read(&mut self) {
        self.changed = None;
        self.since = None;
        let second = self.again.take().is_some();
        let Some(planes) = &self.planes else { return };
        // Back to what was read already
        if !second && !self.seen.is_empty() && !self.told.is_empty() && difference(&self.last, &self.seen) <= 0.04 {
            return;
        }
        let first = self.follow(planes);
        let try_one = |i: usize| planes[i].page().and_then(|p| read_text(&p, &self.languages)).unwrap_or_default();
        let mut text = try_one(first);
        let mut kind = first;
        // Not sure yet which kind the text is, or it is not there: the other too
        if self.kind.is_none() || letters(&text) < 2 {
            let other = try_one(1 - first);
            if letters(&other) > letters(&text) {
                text = other;
                kind = 1 - first;
            }
        }
        if letters(&text) >= 2 && self.kind != Some(kind) {
            self.kind = Some(kind);
            self.last = planes[kind].cells();
        }
        let same = !text.is_empty() && !self.told.is_empty() && difference(&self.last, &self.seen) <= 0.3;
        self.seen = self.last.clone();
        if text.is_empty() == self.told.is_empty() && alike(&text, &self.told) {
            return;
        }
        // The second look at the same line only counts when it read more of it
        if second && same && letters(&text) <= letters(&self.told) {
            return;
        }
        // (another line that came meanwhile gets a second look of its own)
        if !(second && same) && !text.is_empty() {
            self.again = Some(Instant::now() + SECOND_LOOK);
        }
        say("text", &text);
        self.told = text;
    }
}

// Handles events until `until`; false when the connection is gone
fn wait(queue: &mut EventQueue<State>, state: &mut State, until: Option<Instant>) -> bool {
    if queue.dispatch_pending(state).is_err() || queue.flush().is_err() {
        return false;
    }
    let Some(guard) = queue.prepare_read() else { return true };
    let ms = match until {
        Some(t) => t.saturating_duration_since(Instant::now()).as_millis() as i32 + 1,
        None => -1,
    };
    let mut p = libc::pollfd { fd: guard.connection_fd().as_raw_fd(), events: libc::POLLIN, revents: 0 };
    let n = unsafe { libc::poll(&mut p, 1, ms) };
    if n > 0 {
        if guard.read().is_err() {
            return false;
        }
    } else {
        drop(guard);
    }
    queue.dispatch_pending(state).is_ok()
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() == 3 && args[0] == "--read" {
        let raw = std::fs::read(&args[1]).unwrap_or_default();
        // P5, width, height, 255 and one white space, then the pixels
        let head: Vec<String> = raw.splitn(4, |&b| b == b'\n' || b == b' ').take(3).map(|s| String::from_utf8_lossy(s).into()).collect();
        let (w, h): (usize, usize) = (head[1].parse().unwrap_or(0), head[2].parse().unwrap_or(0));
        if w == 0 || h == 0 || raw.len() < w * h {
            fail("not a grey picture");
        }
        let px = raw[raw.len() - w * h..].to_vec();
        let turned = px.iter().map(|p| 255 - p).collect();
        let text = [Grey::new(w, h, px), Grey::new(w, h, turned)]
            .iter()
            .filter_map(|g| read_text(&g.page()?, &args[2]))
            .max_by_key(|t| letters(t))
            .unwrap_or_default();
        return say("text", &text);
    }
    let b: Vec<f64> = args.iter().skip(1).take(4).filter_map(|a| a.parse().ok()).collect();
    if args.len() != 6 || b.len() != 4 || b.iter().any(|v| !(0.0..=1.0).contains(v)) || args[5].starts_with('-') {
        eprintln!("usage: someshell-watch <window> <x> <y> <w> <h> <languages> | --read <picture.pgm> <languages>");
        std::process::exit(2);
    }
    let area = [b[0], b[1], b[2], b[3]];
    // Gone with the shell that started it
    unsafe { libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM) };

    let Ok(conn) = Connection::connect_to_env() else { fail("no Wayland") };
    let mut queue = conn.new_event_queue::<State>();
    let qh = queue.handle();
    let mut state = State::default();
    conn.display().get_registry(&qh, ());
    // The globals, then the windows, then their ids
    for _ in 0..3 {
        if queue.roundtrip(&mut state).is_err() {
            fail("no Wayland");
        }
    }
    let (Some(shm), Some(sources), Some(copier)) = (state.shm.clone(), state.sources.clone(), state.copier.clone()) else {
        fail("this compositor cannot capture a window");
    };
    let Some(window) = state.windows.iter().find(|w| w.1 == args[0]).map(|w| w.0.clone()) else { fail("no such window") };
    let source = sources.create_source(&window, &qh, ());
    let session = copier.create_session(&source, ext_image_copy_capture_manager_v1::Options::empty(), &qh, ());

    let mut watch = Watch {
        planes: None,
        kind: None,
        last: Vec::new(),
        seen: Vec::new(),
        changed: None,
        since: None,
        again: None,
        told: String::new(),
        languages: args[5].clone(),
    };
    let mut shared: Option<Shared> = None;
    let mut frame: Option<ExtImageCopyCaptureFrameV1> = None;
    let mut next = Instant::now(); // when a frame may be asked for again

    loop {
        if state.stopped {
            fail("the window closed");
        }
        let now = Instant::now();
        if frame.is_none() && state.ready_for_buffers && now >= next {
            // A new size or format: a new buffer
            let Some(format) = state.format else { fail("no picture format in common") };
            if shared.as_ref().map(|s| (s.size, s.format)) != Some((state.size, format)) {
                shared = Shared::new(&shm, state.size, format, &qh);
            }
            if let Some(s) = &shared {
                let f = session.create_frame(&qh, ());
                f.attach_buffer(&s.buffer);
                f.damage_buffer(0, 0, s.size.0 as i32, s.size.1 as i32);
                f.capture();
                frame = Some(f);
            } else {
                fail("no memory for the picture");
            }
        }
        if watch.due().is_some_and(|t| t <= now) {
            watch.read();
            continue;
        }
        let ask = if frame.is_none() && state.ready_for_buffers { Some(next) } else { None };
        let until = match (watch.due(), ask) {
            (Some(a), Some(b)) => Some(a.min(b)),
            (a, b) => a.or(b),
        };
        if !wait(&mut queue, &mut state, until) {
            fail("the compositor went away");
        }
        if state.frame_ready || state.frame_failed {
            if state.frame_ready {
                if let Some(s) = &shared {
                    watch.frame(s.planes(&area));
                }
            }
            state.frame_ready = false;
            state.frame_failed = false;
            if let Some(f) = frame.take() {
                f.destroy();
            }
            next = Instant::now() + FRAME_GAP;
        }
    }
}
