#pragma once

namespace sw {

// What scripts see besides Wallpaper Engine's vector classes: layers, effects,
// animations, the scene, the engine. Written against the declarations it
// ships for its editor (lib.sceneScript.d.ts). Everything goes through
// `N`, the functions of script.cpp: a thing is [handle, a, b] of a kind.
// Returns the side script.cpp calls.
inline const char* const kScriptApi = R"JS(
(function (N) {
'use strict';
const LAYER = 0, EFFECT = 1, MATERIAL = 2, PARTICLES = 3, ANIMATION = 4, SCENE = 5, SPRITE = 6;
const quiet = (o, k, v) => Object.defineProperty(o, k, { value: v, configurable: true });

function accessors(type, kind, names) {
    for (const n of names)
        Object.defineProperty(type.prototype, n, {
            configurable: true, enumerable: true,
            get() { const t = this.__t; return N.get(kind, t[0], t[1], t[2], n); },
            set(v) { const t = this.__t; N.set(kind, t[0], t[1], t[2], n, v); }
        });
}
const thing = (type, h, a = 0, b = 0) => quiet(new type(), '__t', [h, a, b]) ;

// ── Animations ──
const ended = [];
class Playback {
    play() { this.playing = true; }
    pause() { this.playing = false; }
    stop() { this.playing = false; this.frame = 0; }
    isPlaying() { return !!this.playing; }
    getFrame() { return this.frame; }
    setFrame(f) { this.frame = f; }
    join() {}
    addEndedCallback(f) { if (this.__t) ended.push({ of: this, f, seen: this.ended || 0 }); }
}
class AnimationLayer extends Playback { getAnimation() { return new NoAnimation(); } }
accessors(AnimationLayer, ANIMATION, ['fps', 'frameCount', 'duration', 'name', 'rate', 'blend', 'visible', 'playing', 'frame', 'ended']);
class TextureAnimation extends Playback {}
accessors(TextureAnimation, SPRITE, ['frameCount', 'duration', 'rate', 'playing', 'frame']);
// Keyframed values and videos inside a scene play on their own
class NoAnimation extends Playback {
    constructor() { super(); this.fps = 30; this.frameCount = 0; this.duration = 0; this.name = ''; this.rate = 1; this.loop = true; this.playing = false; this.frame = 0; }
    getCurrentTime() { return 0; }
    setCurrentTime() {}
}

// ── Effects and materials ──
const material = (h, a, b) => new Proxy({}, {
    get: (o, k) => typeof k === 'string' ? (k === 'getAnimation' ? () => new NoAnimation() : N.get(MATERIAL, h, a, b, k)) : undefined,
    set: (o, k, v) => { N.set(MATERIAL, h, a, b, k, v); return true; },
    has: (o, k) => typeof k === 'string' && N.get(MATERIAL, h, a, b, k) !== undefined
});
class Effect {
    getMaterialCount() { return N.get(EFFECT, this.__t[0], this.__t[1], 0, 'materials') || 0; }
    getMaterial(i) { return i >= 0 && i < this.getMaterialCount() ? material(this.__t[0], this.__t[1], i) : undefined; }
    setMaterialProperty(k, v) { for (let i = 0; i < this.getMaterialCount(); i++) N.set(MATERIAL, this.__t[0], this.__t[1], i, k, v); }
    executeMaterialFunction() {}
    getAnimation() { return new NoAnimation(); }
}
accessors(Effect, EFFECT, ['visible', 'name']);
class ParticleInstance {}
accessors(ParticleInstance, PARTICLES, ['alpha', 'size', 'count', 'speed', 'lifetime', 'rate', 'colorn', 'color', 'brightness',
    'controlpoint0', 'controlpoint1', 'controlpoint2', 'controlpoint3', 'controlpoint4', 'controlpoint5', 'controlpoint6', 'controlpoint7']);

// ── Layers ──
const layers = new Map();
const mat4 = m => { const r = new Mat4(); if (m) for (let i = 0; i < 16; i++) r.m[i] = m[i]; return r; };
const handle = x => x === undefined || x === null ? 0 : typeof x === 'object' ? (x.__t ? x.__t[0] : 0) : N.find(x, 0);
function layer(h) {
    if (!h) return undefined;
    let l = layers.get(h);
    if (!l) layers.set(h, l = thing(Layer, h));
    return l;
}
class Layer {
    play() { N.play(this.__t[0], 1); }
    pause() { N.play(this.__t[0], 2); }
    stop() { N.play(this.__t[0], 0); }
    isPlaying() { return N.play(this.__t[0], 3); }
    emitParticles(n = 1) { N.play(this.__t[0], 4, n); }
    get instance() { return thing(ParticleInstance, this.__t[0]); }

    getTextureAnimation() { return thing(TextureAnimation, this.__t[0]); }
    getVideoTexture() { return new NoAnimation(); }
    getAnimation() { return new NoAnimation(); }

    getEffectCount() { return N.count(this.__t[0], 'effects'); }
    getEffect(x) {
        const n = this.getEffectCount();
        for (let i = 0; i < n; i++) {
            const e = thing(Effect, this.__t[0], i);
            if (typeof x === 'number' ? i === x : e.name === x) return e;
        }
        return undefined;
    }
    getMaterialCount() { return 1; }
    getMaterial() { return material(this.__t[0], -1, 0); }

    getAnimationLayerCount() { return N.count(this.__t[0], 'animations'); }
    getAnimationLayer(x) { const u = N.animation(this.__t[0], x); return u ? thing(AnimationLayer, this.__t[0], u) : undefined; }
    createAnimationLayer(x, more) { return this.#add(x, more, false); }
    playSingleAnimation(x, more) { return this.#add(x, more, true); }
    #add(x, more, once) {
        const c = Object.assign({}, typeof x === 'object' ? x : { animation: x }, more);
        const u = N.addAnimation(this.__t[0], c, once);
        return u ? thing(AnimationLayer, this.__t[0], u) : undefined;
    }
    destroyAnimationLayer(x) {
        const u = x && x.__t ? x.__t[1] : N.animation(this.__t[0], x);
        return N.dropAnimation(this.__t[0], u);
    }

    getBoneCount() { return N.count(this.__t[0], 'bones'); }
    getBoneIndex(n) { return N.bone(this.__t[0], n, 'index'); }
    getBoneParentIndex(b) { return N.bone(this.__t[0], b, 'parent'); }
    getBoneTransform(b) { return mat4(N.bone(this.__t[0], b, 'world')); }
    setBoneTransform(b, m) { N.bone(this.__t[0], b, 'world', m.m); }
    getLocalBoneTransform(b) { return mat4(N.bone(this.__t[0], b, 'local')); }
    setLocalBoneTransform(b, m) { N.bone(this.__t[0], b, 'local', m.m); }
    getLocalBoneAngles(b) { return N.bone(this.__t[0], b, 'angles') || new Vec3(0, 0, 0); }
    setLocalBoneAngles(b, v) { N.bone(this.__t[0], b, 'angles', v); }
    getLocalBoneOrigin(b) { return N.bone(this.__t[0], b, 'origin') || new Vec3(0, 0, 0); }
    setLocalBoneOrigin(b, v) { N.bone(this.__t[0], b, 'origin', v); }
    applyBonePhysicsImpulse() {}
    resetBonePhysicsSimulation() {}
    getBlendShapeIndex() { return -1; }
    getBlendShapeWeight() { return 0; }
    setBlendShapeWeight() {}

    getTransformMatrix() { return mat4(N.matrix(this.__t[0])); }
    rotateObjectSpace(v) { const a = this.angles; this.angles = new Vec3(a.x + v.x, a.y + v.y, a.z + v.z); }
    lookAt() {}
    lookAtYaw() {}
    getParent() { return layer(N.parent(this.__t[0])); }
    setParent(p, a, b) { N.setParent(this.__t[0], handle(p), !!(typeof a === 'boolean' ? a : b)); }
    getChildren() { return N.list(this.__t[0]).map(layer); }
    getAttachmentIndex() { return -1; }
    getAttachmentMatrix() { return this.getTransformMatrix(); }
    getAttachmentOrigin() { return this.getTransformMatrix().translation(); }
    getAttachmentAngles() { return this.angles; }
    transformAttachmentToTexture() { return new Mat3(); }
    toConfigString() { return this.name; }
}
accessors(Layer, LAYER, ['origin', 'angles', 'scale', 'parallaxDepth', 'name', 'visible', 'id', 'alpha', 'color', 'brightness', 'alignment',
    'size', 'solid', 'perspective', 'text', 'opaquebackground', 'backgroundcolor', 'pointsize', 'font', 'padding', 'horizontalalign',
    'verticalalign', 'anchor', 'limitrows', 'maxrows', 'limitwidth', 'maxwidth', 'volume', 'fov', 'zoom', 'rootmotion']);

// ── The scene ──
class Scene {
    getLayer(x) { return layer(handle(x)); }
    getLayerByID(x) { return layer(N.find(Number(x), 1)); }
    getLayerCount() { return N.list(0).length; }
    enumerateLayers() { return N.list(0).map(layer); }
    getLayerIndex(x) { return N.order(handle(x)); }
    sortLayer(x, i) { return N.order(handle(x), i) >= 0; }
    createLayer(c) {
        if (c === undefined || c === null) return undefined;
        const file = typeof c === 'string' ? c : c.__file;
        return layer(N.create(file || '', file ? '' : _Internal.stringifyConfig(c)));
    }
    destroyLayer(x) { return N.destroy(handle(x)); }
    getInitialLayerConfig(x) { const c = N.config(handle(x)); return c ? JSON.parse(c) : undefined; }
    getCameraTransforms() {
        const c = N.camera();
        return { eye: c[0], center: c[1], up: c[2], zoom: c[3] };
    }
    setCameraTransforms(c) { if (c) N.camera(c.eye, c.center, c.up, c.zoom); }
    getAnimation() { return new NoAnimation(); }
    createModelData() { return undefined; }
    destroyModelData() {}
}
accessors(Scene, SCENE, ['bloom', 'bloomstrength', 'bloomthreshold', 'clearenabled', 'clearcolor', 'ambientcolor', 'skylightcolor',
    'fov', 'nearz', 'farz', 'zoom', 'camerafade', 'camerashake', 'camerashakespeed', 'camerashakeamplitude', 'camerashakeroughness',
    'cameraparallax', 'cameraparallaxamount', 'cameraparallaxdelay', 'cameraparallaxmouseinfluence']);
const scene = thing(Scene, 0);

// ── The engine ──
const now = { dt: 0, t: 0, day: 0, w: 1920, h: 1080, cw: 1920, ch: 1080, x: 0, y: 0, sx: 0, sy: 0, down: false, props: {} };
const audio = [];
let timers = [];
function timer(f, ms, again) {
    const t = { f, every: again ? Math.max(1, ms || 0) : 0, at: now.t * 1000 + (ms || 0) };
    timers.push(t);
    return () => { t.f = null; };
}
class Asset { toConfigString() { return this.__file; } }
const engine = {
    isRunningInEditor: () => false,
    isPortrait: () => now.h > now.w,
    isLandscape: () => now.w >= now.h,
    isDesktopDevice: () => true,
    isMobileDevice: () => false,
    isWallpaper: () => true,
    isScreensaver: () => false,
    AUDIO_RESOLUTION_16: 16, AUDIO_RESOLUTION_32: 32, AUDIO_RESOLUTION_64: 64,
    registerAudioBuffers(n) {
        n = n === 16 || n === 32 ? n : 64;
        const b = { left: new Float32Array(n), right: new Float32Array(n), average: new Float32Array(n) };
        audio.push(b);
        return b;
    },
    registerAsset(file) { return quiet(new Asset(), '__file', String(file)); },
    setTimeout: (f, ms) => timer(f, ms, false),
    setInterval: (f, ms) => timer(f, ms, true),
    openUserShortcut: () => false,
    get screenResolution() { return new Vec2(now.w, now.h); },
    get canvasSize() { return new Vec2(now.cw, now.ch); },
    get userProperties() { return now.props; },
    get timeOfDay() { return now.day; },
    get frametime() { return now.dt; },
    get runtime() { return now.t; }
};
const input = {
    get cursorWorldPosition() { return new Vec3(now.x, now.y, 0); },
    get cursorScreenPosition() { return new Vec2(now.sx, now.sy); },
    get cursorLeftDown() { return now.down; }
};
const where = l => l === 'global' ? 'global' : 'screen';
const localStorage = {
    LOCATION_GLOBAL: 'global', LOCATION_SCREEN: 'screen',
    set(k, v, l) { N.store(where(l) + ':' + k, JSON.stringify(v)); },
    get(k, l) { const v = N.store(where(l) + ':' + k); return v === undefined ? undefined : JSON.parse(v); },
    delete(k, l) { const had = N.store(where(l) + ':' + k) !== undefined; N.store(where(l) + ':' + k, null); return had; },
    clear(l) { N.store(where(l) + ':', null); }
};
const say = (...a) => N.log(a.map(x => {
    if (typeof x === 'string') return x;
    try { return x && x.toConfigString ? x.toConfigString() : JSON.stringify(x); } catch (e) { return String(x); }
}).join(' '));

Object.assign(globalThis, {
    engine, input, localStorage, thisScene: scene, shared: {}, renderContext: {},
    console: { log: say, error: say, warn: say, info: say, debug: say },
    setTimeout: engine.setTimeout, setInterval: engine.setInterval, clearTimeout: f => f && f(), clearInterval: f => f && f(),
    CursorEvent: class CursorEvent {}, AnimationEvent: class AnimationEvent {}, CameraTransforms: class CameraTransforms {}
});
if (!globalThis.MediaPlaybackEvent) globalThis.MediaPlaybackEvent = { PLAYBACK_STOPPED: 0, PLAYBACK_PLAYING: 1, PLAYBACK_PAUSED: 2 };

const things = {
    [LAYER]: h => layer(h),
    [EFFECT]: (h, a) => thing(Effect, h, a),
    [MATERIAL]: material,
    [PARTICLES]: h => layer(h),
    [ANIMATION]: (h, a) => thing(AnimationLayer, h, a),
    [SCENE]: () => scene,
    [SPRITE]: h => layer(h)
};
return {
    thing: (kind, h, a, b) => things[kind](h, a, b),
    layer,
    gone(h) { layers.delete(h); },
    tick(dt, t, day, w, h, cw, ch, x, y, sx, sy, down) {
        Object.assign(now, { dt, t, day, w, h, cw, ch, x, y, sx, sy, down });
        for (const e of ended.slice()) {
            const n = e.of.ended;
            if (n === undefined) { ended.splice(ended.indexOf(e), 1); continue; }
            if (n > e.seen) { e.seen = n; e.f(); }
        }
        if (!timers.length) return;
        const due = timers.filter(q => q.f && q.at <= t * 1000);
        for (const q of due) {
            const f = q.f;
            if (q.every) q.at = Math.max(q.at + q.every, t * 1000);
            else q.f = null;
            if (f) f();
        }
        timers = timers.filter(q => q.f);
    },
    settings(json) {
        const changed = _Internal.convertUserProperties(json);
        now.props = Object.assign({}, now.props, changed);
        return changed;
    },
    properties(module, json) { if (module.scriptProperties) _Internal.updateScriptProperties(module, json); },
    pointer(wx, wy, lx, ly) { return { worldPosition: new Vec3(wx, wy, 0), localPosition: new Vec3(lx, ly, 0), screenPosition: new Vec2(now.sx, now.sy), button: 0 }; },
    screen: () => new Vec2(now.w, now.h),
    vectors: () => [Vec2, Vec3, Vec4]
};
})
)JS";

} // namespace sw
