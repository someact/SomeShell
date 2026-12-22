// Wallpaper Engine's JavaScript API for web wallpapers, added to the page
// before its own scripts run (docs.wallpaperengine.io, "Web Wallpaper").
// The helper calls window.__someshell.*; the page talks back through marked
// console messages (host.cpp reads them, nothing else can listen).
(() => {
    "use strict";
    const say = msg => console.debug("\u0001someshell:" + msg);
    const wants = new Set();
    const want = w => { if (!wants.has(w)) { wants.add(w); say("want " + w); } };
    // A wallpaper's own mistake must not stop the rest
    const call = (fn, self, ...args) => {
        if (typeof fn !== "function") return;
        try { fn.apply(self, args); } catch (e) { console.error(e); }
    };
    const listener = (name, ...args) => call(window.wallpaperPropertyListener?.[name], window.wallpaperPropertyListener, ...args);

    // ── Sound and media ──
    const COVER_NONE = { thumbnail: "data:image/png;base64,", primaryColor: "#000000", secondaryColor: "#000000", tertiaryColor: "#000000", textColor: "#000000", highContrastColor: "#000000" };
    const cb = {};
    const media = {
        status: { enabled: true },
        properties: { title: "", artist: "", subTitle: "", albumTitle: "", albumArtist: "", genres: "", contentType: "" },
        thumbnail: COVER_NONE,
        playback: { state: 0 },
        timeline: null
    };
    window.wallpaperMediaIntegration = Object.freeze({ PLAYBACK_STOPPED: 0, PLAYBACK_PLAYING: 1, PLAYBACK_PAUSED: 2 });
    window.wallpaperRegisterAudioListener = fn => { cb.audio = fn; want("audio"); };
    const register = kind => fn => {
        cb[kind] = fn;
        want("media");
        // The state now, shortly after registering
        setTimeout(() => {
            if (cb[kind] !== fn || !media[kind]) return;
            if (kind === "playback" && media.playback.state === 0) return;
            call(fn, window, { ...media[kind] });
        }, 0);
    };
    window.wallpaperRegisterMediaStatusListener = register("status");
    window.wallpaperRegisterMediaPropertiesListener = register("properties");
    window.wallpaperRegisterMediaThumbnailListener = register("thumbnail");
    window.wallpaperRegisterMediaPlaybackListener = register("playback");
    window.wallpaperRegisterMediaTimelineListener = register("timeline");
    window.wallpaperGetUtilities = () => ({ isScreensaver: () => false, isWallpaper: () => true });

    // ── Directories ──
    // key → { mode, files, queue }
    const dirs = {};
    window.wallpaperRequestRandomFileForProperty = (key, fn) => {
        setTimeout(() => {
            const d = dirs[key];
            let file = "";
            if (d?.files.length) {
                if (!d.queue.length) {
                    // Shuffled; the last one shown does not come first again
                    d.queue = d.files.slice();
                    for (let i = d.queue.length - 1; i > 0; i--) {
                        const j = Math.floor(Math.random() * (i + 1));
                        [d.queue[i], d.queue[j]] = [d.queue[j], d.queue[i]];
                    }
                    if (d.queue.length > 1 && d.queue[d.queue.length - 1] === d.last) d.queue.unshift(d.queue.pop());
                }
                file = d.last = d.queue.pop();
            }
            call(fn, window, key, file);
        }, 0);
    };
    const batches = (list, fn) => { for (let i = 0; i < list.length; i += 200) fn(list.slice(i, i + 200)); };
    const encoded = list => list.map(f => f.split("/").map(encodeURIComponent).join("/"));
    function setDir(key, mode, files) {
        const old = dirs[key]?.files ?? [];
        dirs[key] = { mode, files, queue: [] };
        if (mode !== "fetchall") return;
        const was = new Set(old), now = new Set(files);
        batches(encoded(old.filter(f => !now.has(f))), l => listener("userDirectoryFilesRemoved", key, l));
        batches(encoded(files.filter(f => !was.has(f))), l => listener("userDirectoryFilesAddedOrChanged", key, l));
    }

    // ── Frame rate ──
    // Wallpaper Engine only tells the page its limit; most pages ignore it.
    // Here requestAnimationFrame itself keeps to it, so the setting works.
    let every = 0, last = 0, pumping = false, frameId = 0;
    let frames = new Map();
    const realFrame = window.requestAnimationFrame.bind(window);
    function pump(t) {
        if (every && t - last < every - 1) { realFrame(pump); return; }
        last = every && t - last < every * 2 ? last + every : t;
        pumping = false;
        const now = frames;
        frames = new Map();
        for (const fn of now.values()) call(fn, window, t);
    }
    window.requestAnimationFrame = fn => {
        frames.set(++frameId, fn);
        if (!pumping) { pumping = true; realFrame(pump); }
        return frameId;
    };
    window.cancelAnimationFrame = id => { frames.delete(id); };

    // ── The mouse: only followed for a page that listens to it ──
    const mouse = /^(mouse(move|over|out|enter|leave)|pointer(move|over|out|enter|leave|rawupdate))$/;
    const add = EventTarget.prototype.addEventListener;
    EventTarget.prototype.addEventListener = function (type, ...rest) {
        if (mouse.test(type)) want("cursor");
        return add.call(this, type, ...rest);
    };
    function handlers() {
        for (const o of [window, document, document.documentElement, document.body])
            for (const k of ["onmousemove", "onmouseover", "onmouseenter", "onpointermove"])
                if (o?.[k]) want("cursor");
        if (document.querySelector("[onmousemove],[onmouseover],[onmouseenter],[onpointermove]")) want("cursor");
        try {
            for (const s of document.styleSheets)
                for (const r of s.cssRules ?? [])
                    if (r.selectorText?.includes(":hover")) return want("cursor");
        } catch (e) { /* a sheet from another site cannot be read */ }
    }

    let begun = false;
    Object.defineProperty(window, "__someshell", {
        enumerable: false,
        value: Object.freeze({
            // Once, right after the page has loaded (Qt also says "loaded"
            // when a page with a router only changes its address)
            start(s) {
                if (begun) return;
                begun = true;
                // The frame rate first: pages start timers with it
                this.general(s.general);
                for (const k in s.dirs) setDir(k, s.dirs[k].mode, s.dirs[k].files);
                listener("applyUserProperties", s.props);
                handlers();
                setTimeout(handlers, 1500);
            },
            props(p) { listener("applyUserProperties", p); },
            dir(key, mode, files) { setDir(key, mode, files); },
            general(g) {
                every = g.fps > 0 ? 1000 / g.fps : 0;
                listener("applyGeneralProperties", g);
            },
            paused(on) {
                listener("setPaused", on);
                for (const m of document.querySelectorAll("video,audio")) {
                    if (on && !m.paused) { m.pause(); m.__someshellPaused = true; }
                    else if (!on && m.__someshellPaused) { m.__someshellPaused = false; m.play().catch(() => {}); }
                }
            },
            audio(v) { call(cb.audio, window, v); },
            media(kind, v) {
                media[kind] = v;
                if (cb[kind]) call(cb[kind], window, { ...v });
            }
        })
    });
})();
