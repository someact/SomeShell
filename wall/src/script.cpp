#include "script.hpp"

#include "script_api.hpp"

#include <glm/gtc/matrix_transform.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <ctime>
#include <fstream>
#include <iostream>
#include <sstream>

namespace sw {

namespace {

namespace fs = std::filesystem;

const char* const kEvents[] = {
    "init", "update", "destroy", "resizeScreen", "applyUserProperties", "applyGeneralSettings",
    "cursorEnter", "cursorLeave", "cursorMove", "cursorDown", "cursorUp", "cursorClick",
    "mediaStatusChanged", "mediaPlaybackChanged", "mediaPropertiesChanged", "mediaThumbnailChanged", "mediaTimelineChanged",
};

enum class Native {
    Get, Set, Find, Play, Count, FindAnimation, AddAnimation, DropAnimation, Bone, Matrix, Parent, SetParent, List, Order,
    Create, Destroy, Config, Camera, Store, Log
};
const char* const kNative[] = {
    "get", "set", "find", "play", "count", "animation", "addAnimation", "dropAnimation", "bone", "matrix", "parent", "setParent", "list", "order",
    "create", "destroy", "config", "camera", "store", "log"
};

constexpr size_t kMemory = 256u * 1024 * 1024;
constexpr size_t kStore = 1024 * 1024; // what a wallpaper may keep on the disk

double seconds() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

std::string text_of(JSContext* ctx, JSValueConst v) {
    size_t n = 0;
    const char* s = JS_ToCStringLen(ctx, &n, v);
    if (!s) {
        JS_FreeValue(ctx, JS_GetException(ctx));
        return {};
    }
    std::string o(s, n);
    JS_FreeCString(ctx, s);
    return o;
}

int int_of(JSContext* ctx, JSValueConst v, int def = 0) {
    double d = 0.0;
    if (JS_IsUndefined(v) || JS_ToFloat64(ctx, &d, v) < 0) {
        JS_FreeValue(ctx, JS_GetException(ctx));
        return def;
    }
    return std::isfinite(d) && std::abs(d) < 2e9 ? static_cast<int>(d) : def;
}

// Scripts belong to the layers only while these run; the file keeps its own
Json without_scripts(const Json& j) {
    if (j.is_object()) {
        if (j.has("script") && j.has("value")) return without_scripts(j["value"]);
        Json::Object o;
        for (const auto& [k, v] : j.as_object()) o[k] = without_scripts(v);
        return o;
    }
    if (j.is_array()) {
        Json::Array a;
        for (const auto& v : j.as_array()) a.push_back(without_scripts(v));
        return a;
    }
    return j;
}

} // namespace

ScriptEngine::ScriptEngine(Scene& scene) : scene_(scene) {
    for (auto& v : vec_) v = JS_UNDEFINED;
}

ScriptEngine::~ScriptEngine() {
    if (!ctx_) return;
    limit(2.0);
    // By number: what runs here may add a layer, and with it scripts
    for (size_t i = 0; i < scripts_.size(); ++i) {
        if (scripts_[i]->started && !scripts_[i]->dead) call(*scripts_[i], Destroy, 0, nullptr);
    }
    for (auto& s : scripts_) {
        for (auto& f : s->on) JS_FreeValue(ctx_, f);
        JS_FreeValue(ctx_, s->module);
    }
    save_store();
    for (auto& v : vec_) JS_FreeValue(ctx_, v);
    JS_FreeValue(ctx_, api_);
    JS_FreeContext(ctx_);
    JS_FreeRuntime(rt_);
}

void ScriptEngine::add(const Target& t, const std::string& source, const Json& properties) {
    auto s = std::make_unique<Script>();
    for (auto& f : s->on) f = JS_UNDEFINED;
    s->target = t;
    s->source = source;
    s->properties = properties;
    s->label = (t.obj ? (t.obj->name.empty() ? "#" + std::to_string(t.obj->id) : t.obj->name) : "scene") + "/" + t.prop;
    auto has = [&](const char* w) { return source.find(w) != std::string::npos; };
    cursor_ = cursor_ || has("cursor");
    button_ = button_ || has("cursorDown") || has("cursorUp") || has("cursorClick") || has("cursorLeftDown");
    media_ = media_ || has("function media");
    scripts_.push_back(std::move(s));
}

void ScriptEngine::forget(SceneObject* obj) {
    for (size_t i = 0; i < scripts_.size(); ++i) { // by number: see above
        Script* s = scripts_[i].get();
        if (s->target.obj != obj) continue;
        if (s->started && !s->dead) call(*s, Destroy, 0, nullptr);
        s->dead = true;
        if (!ctx_) continue;
        for (auto& f : s->on) { JS_FreeValue(ctx_, f); f = JS_UNDEFINED; }
        JS_FreeValue(ctx_, s->module);
        s->module = JS_UNDEFINED;
    }
    std::erase_if(scripts_, [&](const auto& s) { return s->target.obj == obj; });
    if (ctx_) {
        JSValue h = JS_NewInt32(ctx_, obj->handle);
        JS_FreeValue(ctx_, api("gone", 1, &h));
    }
}

// ── The world they live in ──────────────────────────────────────────────

int ScriptEngine::interrupted(JSContext*, void* opaque) {
    return seconds() > static_cast<ScriptEngine*>(opaque)->deadline_ ? 1 : 0;
}

void ScriptEngine::limit(double s) {
    deadline_ = seconds() + s;
}

void ScriptEngine::jobs() {
    JSContext* c = nullptr;
    for (int i = 0; i < 10000; ++i) {
        const int r = JS_ExecutePendingJob(rt_, &c);
        if (r == 0) return;
        if (r < 0) JS_FreeValue(ctx_, JS_GetException(ctx_));
    }
}

JSModuleDef* ScriptEngine::load_module(JSContext* ctx, const char* name, void* opaque) {
    auto* self = static_cast<ScriptEngine*>(opaque);
    const std::string n = name;
    // What `thisLayer` and `thisObject` are for one script: "self:kind:handle:a:b"
    if (n.rfind("self:", 0) == 0) {
        JSModuleDef* m = JS_NewCModule(ctx, name, [](JSContext* c, JSModuleDef* md) {
            auto* e = static_cast<ScriptEngine*>(JS_GetContextOpaque(c));
            const JSAtom at = JS_GetModuleName(c, md);
            const char* s = JS_AtomToCString(c, at);
            int v[4] = {};
            if (s) std::sscanf(s, "self:%d:%d:%d:%d", &v[0], &v[1], &v[2], &v[3]);
            JS_FreeCString(c, s);
            JS_FreeAtom(c, at);
            JSValue args[4] = {JS_NewInt32(c, v[0]), JS_NewInt32(c, v[1]), JS_NewInt32(c, v[2]), JS_NewInt32(c, v[3])};
            JS_SetModuleExport(c, md, "thisObject", e->api("thing", 4, args));
            JS_SetModuleExport(c, md, "thisLayer", e->api("layer", 1, &args[1]));
            return 0;
        });
        if (!m) return nullptr;
        JS_AddModuleExport(ctx, m, "thisObject");
        JS_AddModuleExport(ctx, m, "thisLayer");
        return m;
    }
    std::string file = n;
    std::transform(file.begin(), file.end(), file.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    std::optional<std::string> text;
    if (file.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_") == std::string::npos) text = self->scene_.vfs_.read_text("scripts/jsmodules/" + file + ".js");
    if (!text) {
        JS_ThrowReferenceError(ctx, "there is no module '%s'", name);
        return nullptr;
    }
    JSValue f = JS_Eval(ctx, text->c_str(), text->size(), name, JS_EVAL_TYPE_MODULE | JS_EVAL_FLAG_COMPILE_ONLY);
    if (JS_IsException(f)) return nullptr;
    auto* m = static_cast<JSModuleDef*>(JS_VALUE_GET_PTR(f));
    JS_FreeValue(ctx, f);
    return m;
}

bool ScriptEngine::boot() {
    if (ctx_) return true;
    if (broken_) return false;
    broken_ = true;
    // The scene that owns it, or the assets folder
    auto classes = scene_.vfs_.read_text("scripts/jsclasses/baseclasses.js");
    if (!classes) {
        std::cerr << "[script] scripts/jsclasses/baseclasses.js is missing in the assets folder: this scene's scripts do not run\n";
        return false;
    }
    rt_ = JS_NewRuntime();
    if (!rt_) return false;
    JS_SetMemoryLimit(rt_, kMemory);
    ctx_ = JS_NewContext(rt_);
    if (!ctx_) {
        JS_FreeRuntime(rt_);
        rt_ = nullptr;
        return false;
    }
    JS_SetContextOpaque(ctx_, this);
    JS_SetInterruptHandler(rt_, interrupted, this);
    JS_SetModuleLoaderFunc(rt_, nullptr, load_module, this);
    limit(5.0);

    JSValue r = JS_Eval(ctx_, classes->c_str(), classes->size(), "baseclasses.js", JS_EVAL_TYPE_GLOBAL);
    bool ok = !JS_IsException(r);
    JS_FreeValue(ctx_, r);
    if (ok) {
        JSValue f = JS_Eval(ctx_, kScriptApi, std::char_traits<char>::length(kScriptApi), "script_api.js", JS_EVAL_TYPE_GLOBAL);
        ok = JS_IsFunction(ctx_, f);
        if (ok) {
            JSValue n = JS_NewObject(ctx_);
            for (int i = 0; i <= static_cast<int>(Native::Log); ++i) JS_SetPropertyStr(ctx_, n, kNative[i], JS_NewCFunctionMagic(ctx_, native, kNative[i], 6, JS_CFUNC_generic_magic, i));
            api_ = JS_Call(ctx_, f, JS_UNDEFINED, 1, &n);
            JS_FreeValue(ctx_, n);
            ok = JS_IsObject(api_);
        }
        JS_FreeValue(ctx_, f);
    }
    if (ok) {
        JSValue v = api("vectors", 0, nullptr);
        for (uint32_t i = 0; i < 3; ++i) vec_[i] = JS_GetPropertyUint32(ctx_, v, i);
        JS_FreeValue(ctx_, v);
        broken_ = false;
        return true;
    }
    JSValue e = JS_GetException(ctx_);
    std::cerr << "[script] the script API does not start: " << text_of(ctx_, e) << "\n";
    JS_FreeValue(ctx_, e);
    JS_FreeValue(ctx_, api_);
    api_ = JS_UNDEFINED;
    JS_FreeContext(ctx_);
    JS_FreeRuntime(rt_);
    ctx_ = nullptr;
    rt_ = nullptr;
    return false;
}

JSValue ScriptEngine::api(const char* name, int argc, JSValueConst* argv) {
    JSValue f = JS_GetPropertyStr(ctx_, api_, name);
    JSValue r = JS_Call(ctx_, f, api_, argc, argv);
    JS_FreeValue(ctx_, f);
    if (!JS_IsException(r)) return r;
    JSValue e = JS_GetException(ctx_);
    std::cerr << "[script] " << name << ": " << text_of(ctx_, e) << "\n";
    JS_FreeValue(ctx_, e);
    return JS_UNDEFINED;
}

SceneObject* ScriptEngine::object(int handle) const {
    if (handle <= 0) return nullptr;
    for (const auto& o : scene_.objects_)
        if (o->handle == handle) return o.get();
    return nullptr;
}

// ── Values ──────────────────────────────────────────────────────────────

JSValue ScriptEngine::to_js(const Json& v) {
    if (auto* b = std::get_if<bool>(&v.data)) return JS_NewBool(ctx_, *b);
    if (auto* n = std::get_if<double>(&v.data)) return JS_NewFloat64(ctx_, *n);
    if (auto* s = std::get_if<std::string>(&v.data)) return JS_NewStringLen(ctx_, s->data(), s->size());
    if (auto* x = std::get_if<Json::Vec>(&v.data)) {
        JSValue args[4];
        for (int i = 0; i < 4; ++i) args[i] = JS_NewFloat64(ctx_, static_cast<double>(x->v[i]));
        return JS_CallConstructor(ctx_, vec_[x->n - 2], x->n, args);
    }
    if (v.is_null()) return JS_UNDEFINED;
    const std::string t = v.dump();
    return JS_ParseJSON(ctx_, t.c_str(), t.size(), "value");
}

Json ScriptEngine::from_js(JSValueConst v) {
    if (JS_IsBool(v)) return JS_ToBool(ctx_, v) != 0;
    if (JS_IsNumber(v)) {
        double d = 0.0;
        JS_ToFloat64(ctx_, &d, v);
        return d;
    }
    if (JS_IsString(v)) return text_of(ctx_, v);
    if (!JS_IsObject(v)) return {};
    // Anything with an x and a y: scripts also make vectors by hand
    Json::Vec r;
    r.n = 0;
    for (const char* c : {"x", "y", "z", "w"}) {
        JSValue p = JS_GetPropertyStr(ctx_, v, c);
        double d = 0.0;
        const bool is = JS_IsNumber(p) && JS_ToFloat64(ctx_, &d, p) == 0;
        if (JS_IsException(p)) JS_FreeValue(ctx_, JS_GetException(ctx_));
        JS_FreeValue(ctx_, p);
        if (!is) break;
        r.v[r.n++] = static_cast<float>(d);
    }
    Json out;
    if (r.n >= 2) {
        out.data = r;
        return out;
    }
    JSValue t = JS_JSONStringify(ctx_, v, JS_UNDEFINED, JS_UNDEFINED);
    if (JS_IsString(t)) out = Json::parse(text_of(ctx_, t));
    else JS_FreeValue(ctx_, JS_GetException(ctx_));
    JS_FreeValue(ctx_, t);
    return out;
}

JSValue ScriptEngine::settings(const std::string& only) {
    Json::Object all;
    for (const auto& [k, v] : scene_.user_props_) {
        if (!only.empty() && k != only) continue;
        auto t = scene_.user_types_.find(k);
        const std::string type = t == scene_.user_types_.end() ? "" : t->second;
        // The choices and texts of a wallpaper are text, also when they read as a number
        const bool text = type == "combo" || type == "textinput" || type == "text" || type == "file" || type == "directory";
        all[k] = Json::Object{{"type", type}, {"value", text ? Json(v.as_string()) : v}, {"isbound", false}, {"commandtype", ""}, {"file", ""}};
    }
    const std::string json = Json(std::move(all)).dump();
    JSValue s = JS_NewStringLen(ctx_, json.data(), json.size());
    JSValue r = api("settings", 1, &s);
    JS_FreeValue(ctx_, s);
    return r;
}

// ── Running them ────────────────────────────────────────────────────────

void ScriptEngine::complain(Script& s, const char* what) {
    JSValue e = JS_GetException(ctx_);
    if (seconds() > deadline_) {
        // One that never ends would do so again
        std::cerr << "[script] " << s.label << ": " << what << " took too long, stopped for good\n";
        s.dead = true;
        limit(1.0);
    } else if (!s.complained) {
        s.complained = true;
        std::string where;
        if (JS_IsError(e)) {
            JSValue st = JS_GetPropertyStr(ctx_, e, "stack");
            if (!JS_IsUndefined(st)) where = text_of(ctx_, st);
            JS_FreeValue(ctx_, st);
            while (!where.empty() && std::isspace(static_cast<unsigned char>(where.back()))) where.pop_back();
        }
        std::cerr << "[script] " << s.label << ": " << what << ": " << text_of(ctx_, e) << (where.empty() ? "" : "\n") << where << "\n";
    }
    JS_FreeValue(ctx_, e);
}

bool ScriptEngine::call(Script& s, Event e, int argc, JSValueConst* argv, JSValue* result) {
    if (s.dead || JS_IsUndefined(s.on[e])) return false;
    limit(e == Init ? 10.0 : 2.0);
    JSValue r = JS_Call(ctx_, s.on[e], JS_UNDEFINED, argc, argv);
    if (JS_IsException(r)) {
        complain(s, kEvents[e]);
        return false;
    }
    if (result) *result = r;
    else JS_FreeValue(ctx_, r);
    return true;
}

void ScriptEngine::run(Script& s, Event e, JSValue arg) {
    JSValue r = JS_UNDEFINED;
    if (call(s, e, 1, &arg, &r)) {
        if ((e == Init || e == Update) && !JS_IsUndefined(r) && !JS_IsNull(r)) {
            Json v = from_js(r);
            // A number, a list or an object shown as text
            if (s.target.kind == Target::Kind::Layer && s.target.prop == "text" && !v.is_string()) v = text_of(ctx_, r);
            scene_.set_value(s.target, v);
        }
        JS_FreeValue(ctx_, r);
    }
    JS_FreeValue(ctx_, arg);
}

void ScriptEngine::send(Event e, JSValue arg) {
    for (size_t i = 0; i < scripts_.size(); ++i)
        if (scripts_[i]->started) call(*scripts_[i], e, 1, &arg);
    JS_FreeValue(ctx_, arg);
}

void ScriptEngine::give_properties(Script& s) {
    if (!s.properties.is_object() || s.properties.as_object().empty()) return;
    Json::Object now;
    for (const auto& [k, v] : s.properties.as_object()) now[k] = scene_.resolve_binding(scene_.parse_binding(v));
    const std::string json = Json(std::move(now)).dump();
    JSValue args[2] = {s.module, JS_NewStringLen(ctx_, json.data(), json.size())};
    JS_FreeValue(ctx_, api("properties", 2, args));
    JS_FreeValue(ctx_, args[1]);
}

void ScriptEngine::start(Script& s) {
    s.started = true;
    const Target& t = s.target;
    // On the first line, so the lines in messages stay the script's own
    std::string text = "import{thisLayer,thisObject}from'self:" + std::to_string(static_cast<int>(t.kind)) + ":" + std::to_string(t.obj ? t.obj->handle : 0) + ":" +
                       std::to_string(t.a) + ":" + std::to_string(t.b) + "';" + s.source;
    s.source.clear();
    limit(10.0);
    JSValue f = JS_Eval(ctx_, text.c_str(), text.size(), s.label.c_str(), JS_EVAL_TYPE_MODULE | JS_EVAL_FLAG_COMPILE_ONLY);
    if (JS_IsException(f)) {
        complain(s, "does not read");
        s.dead = true;
        return;
    }
    auto* m = static_cast<JSModuleDef*>(JS_VALUE_GET_PTR(f));
    JSValue done = JS_EvalFunction(ctx_, f); // takes f
    jobs();
    if (JS_IsPromise(done) && JS_PromiseState(ctx_, done) == JS_PROMISE_REJECTED) {
        JS_PromiseMarkAsHandled(ctx_, done);
        JS_Throw(ctx_, JS_PromiseResult(ctx_, done));
        JS_FreeValue(ctx_, done);
        done = JS_EXCEPTION;
    }
    if (JS_IsException(done)) {
        complain(s, "does not start");
        s.dead = true;
        return;
    }
    JS_FreeValue(ctx_, done);
    s.module = JS_GetModuleNamespace(ctx_, m);
    for (int e = 0; e < Events; ++e) {
        JSValue v = JS_GetPropertyStr(ctx_, s.module, kEvents[e]);
        if (JS_IsFunction(ctx_, v)) s.on[e] = v;
        else JS_FreeValue(ctx_, v);
    }
    give_properties(s);
}

void ScriptEngine::init(Script& s) {
    if (!JS_IsUndefined(s.on[Init])) run(s, Init, to_js(scene_.get_value(s.target)));
    if (!JS_IsUndefined(s.on[UserProperties])) run(s, UserProperties, settings(""));
    if (!JS_IsUndefined(s.on[GeneralSettings])) run(s, GeneralSettings, JS_NewObject(ctx_));
    media_events(&s);
}

void ScriptEngine::setting_changed(const std::string& key) {
    if (!ctx_) return;
    JSValue changed = settings(key);
    for (size_t i = 0; i < scripts_.size(); ++i) {
        Script& s = *scripts_[i];
        if (!s.started || s.dead) continue;
        for (const auto& [k, v] : s.properties.as_object()) {
            if (!v.is_object()) continue;
            give_properties(s);
            break;
        }
        call(s, UserProperties, 1, &changed);
    }
    JS_FreeValue(ctx_, changed);
}

void ScriptEngine::frame(double dt) {
    if (scripts_.empty() || !boot()) return;
    // The stack is measured from where it is now: the engine may be driven
    // from another depth than it was made at
    JS_UpdateStackTop(rt_);

    const std::time_t t = std::time(nullptr);
    std::tm tm{};
    localtime_r(&t, &tm);
    const glm::vec3 at = scene_.cursor_world();
    const int w = scene_.screen_w_, h = scene_.screen_h_;
    const double args[] = {dt, scene_.time_sec_, (tm.tm_hour * 3600 + tm.tm_min * 60 + tm.tm_sec) / 86400.0, static_cast<double>(w), static_cast<double>(h),
                           scene_.ortho_w_, scene_.ortho_h_, at.x, at.y, scene_.raw_cursor_.x * static_cast<float>(w), scene_.raw_cursor_.y * static_cast<float>(h)};
    JSValue js[12];
    for (size_t i = 0; i < 11; ++i) js[i] = JS_NewFloat64(ctx_, args[i]);
    js[11] = JS_NewBool(ctx_, down_);
    limit(2.0);
    JS_FreeValue(ctx_, api("tick", 12, js));

    // New ones: all are read before any starts, so what one shares is there
    // for the others
    bool fresh = false;
    for (size_t i = 0; i < scripts_.size(); ++i) fresh = fresh || !scripts_[i]->started;
    if (fresh) {
        JS_FreeValue(ctx_, settings(""));
        std::vector<Script*> made;
        for (size_t i = 0; i < scripts_.size(); ++i) {
            if (scripts_[i]->started) continue;
            start(*scripts_[i]);
            made.push_back(scripts_[i].get());
        }
        for (Script* s : made) init(*s);
    }
    if ((w != screen_w_ || h != screen_h_)) {
        const bool first = screen_w_ == 0;
        screen_w_ = w;
        screen_h_ = h;
        if (!first) send(ResizeScreen, api("screen", 0, nullptr));
    }

    cursor_events();
    media_events(nullptr);
    for (size_t i = 0; i < scripts_.size(); ++i) {
        Script& s = *scripts_[i];
        if (s.started && !s.dead && !JS_IsUndefined(s.on[Update])) run(s, Update, to_js(scene_.get_value(s.target)));
    }
    limit(1.0);
    jobs();

    for (bool again = true; again;) {
        again = false;
        for (const auto& o : scene_.objects_) {
            if (!o->doomed) continue;
            scene_.remove_object(o.get());
            again = true;
            break;
        }
    }
    save_store();
}

// ── The cursor ──────────────────────────────────────────────────────────

void ScriptEngine::cursor_events() {
    if (!cursor_) return;
    const glm::vec2 at(scene_.cursor_world());
    const bool moved = at != cursor_at_;
    cursor_at_ = at;
    auto tell = [&](Script& s, Event e, const glm::vec2& local) {
        if (JS_IsUndefined(s.on[e])) return;
        JSValue a[4] = {JS_NewFloat64(ctx_, at.x), JS_NewFloat64(ctx_, at.y), JS_NewFloat64(ctx_, local.x), JS_NewFloat64(ctx_, local.y)};
        run(s, e, api("pointer", 4, a));
    };
    auto listens = [](const Script& s) {
        if (!s.started || s.dead || !s.target.obj) return false;
        for (int e = CursorEnter; e <= CursorClick; ++e)
            if (!JS_IsUndefined(s.on[e])) return true;
        return false;
    };
    for (size_t i = 0; i < scripts_.size(); ++i) {
        Script& s = *scripts_[i];
        if (!listens(s)) continue;
        glm::vec2 local(0.0f);
        const bool on = s.target.obj->solid && scene_.shown(*s.target.obj) && scene_.hit(*s.target.obj, at, local);
        if (on != s.hovered) {
            s.hovered = on;
            tell(s, on ? CursorEnter : CursorLeave, local);
        }
        if (on && moved) tell(s, CursorMove, local);
    }
    const auto presses = std::exchange(presses_, {});
    for (const bool down : presses) {
        down_ = down;
        for (size_t i = 0; i < scripts_.size(); ++i) {
            Script& s = *scripts_[i];
            if (!listens(s)) continue;
            glm::vec2 local(0.0f);
            if (s.hovered) scene_.hit(*s.target.obj, at, local);
            if (down) {
                s.pressed = s.hovered;
                if (s.hovered) tell(s, CursorDown, local);
            } else {
                // Also to the one that was pressed, when the cursor slid off it
                if (s.hovered || s.pressed) tell(s, CursorUp, local);
                if (s.hovered && s.pressed) tell(s, CursorClick, local);
                s.pressed = false;
            }
        }
    }
}

// ── What plays ──────────────────────────────────────────────────────────

void ScriptEngine::cover(const Cover& c) {
    cover_ = c;
    cover_.rgba.clear();
    covered_ = c.ok();
    media_sent_.erase("thumbnail");
}

void ScriptEngine::media_events(Script* only) {
    if (!media_) return;
    const Json& m = scene_.media_;
    const std::string state = m["state"].as_string();
    const std::map<std::string, std::pair<Event, Json>> parts = {
        {"1status", {MediaStatus, Json::Object{{"enabled", true}}}},
        {"playback", {MediaPlayback, Json::Object{{"state", state == "playing" ? 1 : state == "paused" ? 2 : 0}}}},
        {"properties", {MediaProperties, Json::Object{{"title", m["title"].as_string()}, {"artist", m["artist"].as_string()}, {"subTitle", ""},
                            {"albumTitle", m["album"].as_string()}, {"albumArtist", m["artist"].as_string()}, {"genres", ""}, {"contentType", m["kind"].as_string()}}}},
        {"thumbnail", {MediaThumbnail, Json::Object{{"hasThumbnail", covered_}}}},
        {"timeline", {MediaTimeline, Json::Object{{"position", std::floor(m["position"].as_double())}, {"duration", std::floor(m["duration"].as_double())}}}},
    };
    for (const auto& [name, part] : parts) {
        const auto& [event, value] = part;
        if (event == MediaTimeline && m["duration"].as_double() <= 0.0) continue;
        if (only) {
            media_sent_.emplace(name, value); // the first ones hear it here, not again below
        } else {
            auto it = media_sent_.find(name);
            if (it != media_sent_.end() && it->second.dump() == value.dump()) continue;
            media_sent_[name] = value;
        }
        JSValue v = to_js(value);
        if (event == MediaThumbnail) {
            for (const auto& [k, c] : {std::pair<const char*, glm::vec3>{"primaryColor", cover_.primary}, {"secondaryColor", cover_.secondary},
                                       {"tertiaryColor", cover_.tertiary}, {"textColor", cover_.text}, {"highContrastColor", cover_.contrast}})
                JS_SetPropertyStr(ctx_, v, k, to_js(c));
        }
        if (only) run(*only, event, v);
        else send(event, v);
    }
}

// ── What they keep ──────────────────────────────────────────────────────

void ScriptEngine::load_store() {
    if (store_loaded_) return;
    store_loaded_ = true;
    if (scene_.storage_dir_.empty()) return;
    std::ifstream f(scene_.storage_dir_ / (scene_.key_ + ".json"));
    std::stringstream s;
    s << f.rdbuf();
    if (f) store_ = Json::parse(s.str()).as_object();
}

void ScriptEngine::save_store() {
    if (!store_changed_) return;
    store_changed_ = false;
    if (scene_.storage_dir_.empty()) return;
    std::error_code ec;
    fs::create_directories(scene_.storage_dir_, ec);
    const fs::path to = scene_.storage_dir_ / (scene_.key_ + ".json"), part = to.string() + ".part";
    std::ofstream f(part);
    f << Json(store_).dump();
    f.close();
    if (f) fs::rename(part, to, ec);
}

// ── What the API calls ──────────────────────────────────────────────────

JSValue ScriptEngine::native(JSContext* ctx, JSValueConst, int argc, JSValueConst* argv, int magic) {
    const auto which = static_cast<Native>(magic);
    auto* self = static_cast<ScriptEngine*>(JS_GetContextOpaque(ctx));
    Scene& scene = self->scene_;
    // Missing arguments read as undefined (JavaScript fills up to six)
    auto num = [&](int i, int def = 0) { return i < argc ? int_of(ctx, argv[i], def) : def; };
    auto undefined = [&](int i) { return i >= argc || JS_IsUndefined(argv[i]); };
    auto matrix = [&](const glm::mat4& m) {
        JSValue a = JS_NewArray(ctx);
        for (int i = 0; i < 16; ++i) JS_SetPropertyUint32(ctx, a, static_cast<uint32_t>(i), JS_NewFloat64(ctx, static_cast<double>(m[i / 4][i % 4])));
        return a;
    };

    if (which == Native::Get || which == Native::Set) {
        const int kind = num(0);
        const Target t{static_cast<Target::Kind>(kind), self->object(num(1)), num(2), num(3), text_of(ctx, argv[4])};
        if (which == Native::Get) return self->to_js(scene.get_value(t));
        if (!undefined(5)) scene.set_value(t, self->from_js(argv[5]));
        return JS_UNDEFINED;
    }
    if (which == Native::Log) {
        std::cerr << "[script] says: " << text_of(ctx, argv[0]).substr(0, 500) << "\n";
        return JS_UNDEFINED;
    }
    if (which == Native::Store) {
        self->load_store();
        const std::string key = text_of(ctx, argv[0]);
        if (undefined(1)) {
            auto it = self->store_.find(key);
            return it == self->store_.end() ? JS_UNDEFINED : self->to_js(it->second.as_string());
        }
        if (JS_IsNull(argv[1])) {
            // "global:" alone: all of them
            const bool all = !key.empty() && key.back() == ':';
            std::erase_if(self->store_, [&](const auto& kv) { return all ? kv.first.rfind(key, 0) == 0 : kv.first == key; });
        } else {
            const std::string v = text_of(ctx, argv[1]);
            size_t all = key.size() + v.size();
            for (const auto& [k, o] : self->store_) all += k.size() + o.as_string().size();
            if (all > kStore) return JS_UNDEFINED;
            if (auto it = self->store_.find(key); it != self->store_.end() && it->second.as_string() == v) return JS_UNDEFINED;
            self->store_[key] = v;
        }
        self->store_changed_ = true;
        return JS_UNDEFINED;
    }
    if (which == Native::Find) {
        if (JS_IsString(argv[0])) {
            const std::string name = text_of(ctx, argv[0]);
            for (const auto& o : scene.objects_)
                if (!o->doomed && o->name == name) return JS_NewInt32(ctx, o->handle);
            return JS_NewInt32(ctx, 0);
        }
        const int n = num(0, -1);
        if (num(1) == 0 && n >= 0 && n < static_cast<int>(scene.objects_.size())) return JS_NewInt32(ctx, scene.objects_[static_cast<size_t>(n)]->handle);
        for (const auto& o : scene.objects_)
            if (o->id == n) return JS_NewInt32(ctx, o->handle);
        return JS_NewInt32(ctx, 0);
    }
    if (which == Native::List) {
        JSValue a = JS_NewArray(ctx);
        const int inside = num(0);
        uint32_t i = 0;
        for (const auto& o : scene.objects_)
            if (!inside || (o->parent && o->parent->handle == inside)) JS_SetPropertyUint32(ctx, a, i++, JS_NewInt32(ctx, o->handle));
        return a;
    }
    if (which == Native::Camera) {
        if (!undefined(0)) {
            scene.cam_eye_ = self->from_js(argv[0]).as_vec3(scene.cam_eye_);
            scene.cam_center_ = self->from_js(argv[1]).as_vec3(scene.cam_center_);
            scene.cam_up_ = self->from_js(argv[2]).as_vec3(scene.cam_up_);
            if (const float z = self->from_js(argv[3]).as_float(0.0f); z > 0.0f) scene.cam_zoom_ = z;
        }
        JSValue a = JS_NewArray(ctx);
        const Json v[] = {scene.cam_eye_, scene.cam_center_, scene.cam_up_, static_cast<double>(scene.cam_zoom_)};
        for (uint32_t i = 0; i < 4; ++i) JS_SetPropertyUint32(ctx, a, i, self->to_js(v[i]));
        return a;
    }
    if (which == Native::Create) {
        const std::string file = text_of(ctx, argv[0]);
        Json c;
        if (file.empty()) {
            c = Json::parse(text_of(ctx, argv[1]));
        } else if (file.ends_with(".ogg") || file.ends_with(".mp3") || file.ends_with(".wav") || file.ends_with(".flac")) {
            c = Json::Object{{"sound", Json::Array{file}}};
        } else {
            const auto text = scene.vfs_.read_text(file);
            c = Json::Object{{text && Json::parse(*text).has("emitter") ? "particle" : "image", file}};
        }
        if (!c.is_object() || scene.objects_.size() > 5000) return JS_NewInt32(ctx, 0);
        // Scripts turn in degrees, files in radians
        if (c.has("angles")) std::get<Json::Object>(c.data)["angles"] = glm::radians(c["angles"].as_vec3());
        SceneObject* o = scene.add_object(c);
        if (!o) return JS_NewInt32(ctx, 0);
        if (!o->id) o->id = 1000000 + o->handle;
        if (const int p = c["parent"].as_int(0)) {
            for (const auto& q : scene.objects_)
                if (q->id == p && q.get() != o) { scene.set_parent(*o, q.get()); break; }
        }
        if (!o->covers.empty()) scene.put_covers();
        return JS_NewInt32(ctx, o->handle);
    }

    // The rest is about one layer
    SceneObject* o = self->object(num(0));
    if (!o) return which == Native::Destroy || which == Native::Play ? JS_FALSE : which == Native::Order ? JS_NewInt32(ctx, -1) : which == Native::Count ? JS_NewInt32(ctx, 0) : JS_UNDEFINED;
    switch (which) {
    case Native::Destroy:
        o->doomed = true;
        return JS_TRUE;
    case Native::Config: {
        const std::string t = without_scripts(o->config).dump();
        return JS_NewStringLen(ctx, t.data(), t.size());
    }
    case Native::Matrix: return matrix(scene.world_matrix(*o));
    case Native::Parent: return JS_NewInt32(ctx, o->parent ? o->parent->handle : 0);
    case Native::SetParent: {
        SceneObject* p = self->object(num(1));
        const glm::mat4 before = scene.world_matrix(*o);
        scene.set_parent(*o, p);
        if (JS_ToBool(ctx, argv[2]) && o->parent == p) {
            // It stays where it was on the screen
            const glm::mat4 own = (p ? glm::inverse(scene.world_matrix(*p)) : glm::mat4(1.0f)) * before;
            o->origin = glm::vec3(own[3]);
            o->scale = {glm::length(glm::vec3(own[0])), glm::length(glm::vec3(own[1])), glm::length(glm::vec3(own[2]))};
            if (glm::determinant(glm::mat2(own)) < 0.0f) o->scale.x = -o->scale.x;
            o->angles.z = std::atan2(own[1][0] == 0.0f && own[1][1] == 0.0f ? own[0][1] : -own[1][0], own[1][1]);
        }
        return JS_UNDEFINED;
    }
    case Native::Order: {
        auto& all = scene.objects_;
        auto at = std::find_if(all.begin(), all.end(), [&](const auto& q) { return q.get() == o; });
        if (undefined(1)) return JS_NewInt32(ctx, static_cast<int>(at - all.begin()));
        const int to = std::clamp(num(1), 0, static_cast<int>(all.size()) - 1);
        auto own = std::move(*at);
        all.erase(at);
        all.insert(all.begin() + to, std::move(own));
        return JS_NewInt32(ctx, to);
    }
    case Native::Play: {
        const int op = num(1);
        if (o->particle_sys) {
            if (op == 0) o->particle_sys->stop();
            else if (op == 1) o->particle_sys->play();
            else if (op == 2) o->particle_sys->pause();
            else if (op == 4) o->particle_sys->emit(num(2, 1));
            else return JS_NewBool(ctx, o->particle_sys->is_playing());
        } else if (o->kind == SceneObject::Kind::Sound) {
            if (op == 1) o->sound_until = scene.time_sec_ + 2.0;
            else if (op == 3) return JS_NewBool(ctx, !o->sound_loops && scene.time_sec_ < o->sound_until);
            else o->sound_until = -1.0;
        } else if (op == 3) {
            return JS_FALSE;
        }
        return JS_UNDEFINED;
    }
    case Native::Count: {
        const std::string what = text_of(ctx, argv[1]);
        return JS_NewInt32(ctx, what == "effects" ? static_cast<int>(o->effects.size()) : what == "animations" ? static_cast<int>(o->puppet_layers.size()) : o->puppet ? o->puppet->bone_count() : 0);
    }
    case Native::FindAnimation: {
        if (JS_IsString(argv[1])) {
            const std::string name = text_of(ctx, argv[1]);
            for (const auto& l : o->puppet_layers)
                if (l.name == name) return JS_NewInt32(ctx, l.uid);
            return JS_NewInt32(ctx, 0);
        }
        const int i = num(1, -1);
        return JS_NewInt32(ctx, i >= 0 && i < static_cast<int>(o->puppet_layers.size()) ? o->puppet_layers[static_cast<size_t>(i)].uid : 0);
    }
    case Native::AddAnimation: {
        const Json c = self->from_js(argv[1]);
        if (!o->puppet || o->puppet_layers.size() > 200) return JS_NewInt32(ctx, 0);
        PuppetLayer l;
        l.animation = c["animation"].is_string() ? o->puppet->animation_id(c["animation"].as_string()) : c["animation"].as_int(0);
        Puppet::AnimationInfo info;
        if (!o->puppet->animation(l.animation, info)) return JS_NewInt32(ctx, 0);
        l.uid = scene.next_handle_++;
        l.name = c["name"].as_string();
        l.blend = c["blend"].as_float(1.0f);
        l.rate = c["rate"].as_float(1.0f);
        l.visible = c["visible"].as_bool(true);
        l.additive = c["additive"].as_bool(false);
        const float time = c["blendtime"].as_float(0.5f);
        if (c["blendin"].as_bool(false)) l.blend_in = time;
        if (c["blendout"].as_bool(false)) l.blend_out = time;
        l.once = JS_ToBool(ctx, argv[2]) != 0;
        const int uid = l.uid;
        auto at = o->puppet_layers.end();
        if (c["autosort"].as_bool(false) && !l.additive) at = std::find_if(o->puppet_layers.begin(), o->puppet_layers.end(), [](const auto& q) { return q.additive; });
        o->puppet_layers.insert(at, std::move(l));
        return JS_NewInt32(ctx, uid);
    }
    case Native::DropAnimation: return JS_NewBool(ctx, std::erase_if(o->puppet_layers, [&](const auto& l) { return l.uid == num(1); }) > 0);
    case Native::Bone: {
        if (!o->puppet) return JS_UNDEFINED;
        Puppet& p = *o->puppet;
        const int b = JS_IsString(argv[1]) ? p.bone_index(text_of(ctx, argv[1])) : num(1, -1);
        const std::string op = text_of(ctx, argv[2]);
        if (op == "index") return JS_NewInt32(ctx, b);
        if (b < 0 || b >= p.bone_count()) return op == "parent" ? JS_NewInt32(ctx, -1) : JS_UNDEFINED;
        if (op == "parent") return JS_NewInt32(ctx, p.bone_parent(b));
        const bool set = !undefined(3);
        if (op == "angles") {
            if (!set) return self->to_js(p.local_angles(b));
            const glm::vec3 a = self->from_js(argv[3]).as_vec3(glm::vec3(NAN));
            if (std::isfinite(a.x + a.y + a.z)) p.set_local_angles(b, a);
            return JS_UNDEFINED;
        }
        if (op == "origin") {
            glm::mat4 m = p.local(b);
            if (!set) return self->to_js(glm::vec3(m[3]));
            const glm::vec3 a = self->from_js(argv[3]).as_vec3(glm::vec3(NAN));
            if (!std::isfinite(a.x + a.y + a.z)) return JS_UNDEFINED;
            m[3] = glm::vec4(a, 1.0f);
            p.set_local(b, m);
            return JS_UNDEFINED;
        }
        const bool world = op == "world";
        if (!set) return matrix(world ? scene.world_matrix(*o) * p.world(b) : p.local(b));
        glm::mat4 m(1.0f);
        for (uint32_t i = 0; i < 16; ++i) {
            JSValue v = JS_GetPropertyUint32(ctx, argv[3], i);
            double d = NAN;
            JS_ToFloat64(ctx, &d, v);
            JS_FreeValue(ctx, v);
            if (!std::isfinite(d)) return JS_UNDEFINED;
            m[static_cast<int>(i / 4)][static_cast<int>(i % 4)] = static_cast<float>(d);
        }
        if (world) p.set_world(b, glm::inverse(scene.world_matrix(*o)) * m);
        else p.set_local(b, m);
        return JS_UNDEFINED;
    }
    default: return JS_UNDEFINED;
    }
}

} // namespace sw
