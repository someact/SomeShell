#pragma once

#include "cover.hpp"
#include "json.hpp"
#include "scene.hpp"

#include <map>
#include <memory>
#include <quickjs.h>
#include <string>
#include <utility>
#include <vector>

namespace sw {

// SceneScript: the JavaScript in a scene. Each script is a module that belongs
// to one value (a layer's origin, an effect's setting...): it gets the value
// each frame and gives the new one, and it can reach every layer. They all
// live in one world, so they can share things (`shared`). The API they see is
// in script_api.hpp, over a few functions made here; the vectors and matrices
// are Wallpaper Engine's own (assets/scripts).
//
// A script can do nothing outside the scene: no files, no network, no
// programs, and one that never ends is stopped.
class ScriptEngine {
public:
    explicit ScriptEngine(Scene& scene);
    ~ScriptEngine();
    ScriptEngine(const ScriptEngine&) = delete;
    ScriptEngine& operator=(const ScriptEngine&) = delete;

    // They run from the first frame on: until then the user's settings come in
    void add(const Target& t, const std::string& source, const Json& properties);
    void forget(SceneObject* obj); // calls its destroy()

    bool wants_cursor() const { return cursor_; }
    bool wants_button() const { return button_; }
    bool wants_media() const { return media_; }

    void setting_changed(const std::string& key);
    void button(bool down) { presses_.push_back(down); }
    void cover(const Cover& c);

    void frame(double dt);

private:
    enum Event {
        Init, Update, Destroy, ResizeScreen, UserProperties, GeneralSettings,
        CursorEnter, CursorLeave, CursorMove, CursorDown, CursorUp, CursorClick,
        MediaStatus, MediaPlayback, MediaProperties, MediaThumbnail, MediaTimeline,
        Events
    };
    struct Script {
        Target target;
        std::string source;
        std::string label; // for messages
        Json properties;
        JSValue module = JS_UNDEFINED;
        JSValue on[Events];
        bool started = false;
        bool dead = false;
        bool complained = false;
        bool hovered = false, pressed = false;
    };

    bool boot();
    void start(Script& s);
    void init(Script& s);
    // False when it threw. `result` (may be nullptr) is then left alone
    bool call(Script& s, Event e, int argc, JSValueConst* argv, JSValue* result = nullptr);
    void run(Script& s, Event e, JSValue arg); // frees arg; sets the value from init and update
    void send(Event e, JSValue arg);           // to every script that listens; frees arg
    void complain(Script& s, const char* what);
    void give_properties(Script& s);
    void cursor_events();
    void media_events(Script* only);
    void limit(double seconds);
    void jobs();
    void load_store();
    void save_store();

    JSValue api(const char* name, int argc, JSValueConst* argv); // a function of the API's own side
    JSValue to_js(const Json& v);
    Json from_js(JSValueConst v);
    JSValue settings(const std::string& only); // "": all of them
    SceneObject* object(int handle) const;

    static JSValue native(JSContext* ctx, JSValueConst self, int argc, JSValueConst* argv, int which);
    static JSModuleDef* load_module(JSContext* ctx, const char* name, void* opaque);
    static int interrupted(JSContext* ctx, void* opaque);

    Scene& scene_;
    JSRuntime* rt_ = nullptr;
    JSContext* ctx_ = nullptr;
    JSValue api_ = JS_UNDEFINED;
    JSValue vec_[3];
    std::vector<std::unique_ptr<Script>> scripts_;
    bool broken_ = false;
    bool cursor_ = false, button_ = false, media_ = false;

    double deadline_ = 0.0;
    std::vector<bool> presses_;
    bool down_ = false;
    glm::vec2 cursor_at_{-1e9f};
    int screen_w_ = 0, screen_h_ = 0;
    std::map<std::string, Json> media_sent_; // each part of what plays, as last told
    Cover cover_;
    bool covered_ = false;

    Json::Object store_;
    bool store_loaded_ = false, store_changed_ = false;
};

} // namespace sw
