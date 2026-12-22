// someweb: draws a web wallpaper (Wallpaper Engine type "web", or any HTML
// file) on the Background layer of the monitors, with Wallpaper Engine's
// JavaScript API. The shell starts it like somewall and talks to it the same
// way, JSON lines on stdin:
//   load {path, props}, set_prop {key, value}, fps {value}, scale {value},
//   pause / resume {monitor}, status, quit; and only here:
//   react {on}        the page may hear the levels of what plays (now)
//   output            the default output changed
//   media {state, title, artist, album, kind, cover, position, duration}
//   button {monitor, x, y, down}   the left button on the desktop
//   shot {path, monitor}           save what it shows
// and on stdout: ready, loaded, error, status, shot. `wants` in them says
// what the page listens to: audio, media, cursor.
#include "host.hpp"

#include <QCommandLineParser>
#include <QFile>
#include <QGuiApplication>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>

#include <csignal>
#include <cstdio>

int main(int argc, char **argv) {
    Options o;
    bool gpuVideo = true;
    for (int i = 1; i < argc; i++) {
        const QString a = QString::fromLocal8Bit(argv[i]);
        auto next = [&] { return i + 1 < argc ? QString::fromLocal8Bit(argv[++i]) : QString(); };
        if (a == "--stdin-ipc") o.stdinIpc = true;
        else if (a == "--output") o.outputs = next().split(',', Qt::SkipEmptyParts);
        else if (a == "--fps") o.fps = std::clamp(next().toInt(), 1, 240);
        else if (a == "--scale") o.scale = std::clamp(next().toDouble(), 0.25, 1.0);
        else if (a == "--prop") {
            const QString kv = next();
            o.props[kv.section('=', 0, 0)] = kv.section('=', 1);
        }
        else if (a == "--headless-shot") o.shot = next();
        else if (a == "--frames") o.frames = next().toInt();
        else if (a == "--size") {
            const auto wh = next().split('x');
            if (wh.size() == 2 && wh[0].toInt() > 0 && wh[1].toInt() > 0) o.size = {wh[0].toInt(), wh[1].toInt()};
        }
        else if (a == "--assets" || a == "--fit" || a == "--speed" || a == "--texres") next();
        else if (a == "--hwdec") gpuVideo = next() != "none";
        else if (a.startsWith("--")) { std::fprintf(stderr, "someweb: unknown option %s\n", argv[i]); return 2; }
        else o.path = a;
    }
    if (o.path.isEmpty()) {
        std::fprintf(stderr, "Usage: someweb [--stdin-ipc] [--output A,B] [--fps n] [--scale f] [--prop k=v]\n"
                             "               [--headless-shot file --size WxH --frames n] <wallpaper folder or .html>\n");
        return 2;
    }

    // Set by hand for something else, these would only get in the way
    qunsetenv("QTWEBENGINE_DISABLE_SANDBOX");
    qunsetenv("QTWEBENGINE_REMOTE_DEBUGGING");
    qunsetenv("QT_QPA_PLATFORMTHEME");
    qunsetenv("QT_SCALE_FACTOR");
    // A page opened from a file may change its address (pages with a router
    // do), as in Wallpaper Engine. Which files it can read is still up to Gate.
    QByteArray flags = "--blink-settings=allowUniversalAccessFromFileURLs=true";
    if (o.shot.isEmpty()) {
        qputenv("QT_QPA_PLATFORM", "wayland");
        if (gpuVideo) {
            // Videos in a page decoded by the GPU (a 4K60 one took three CPU
            // cores). On NVIDIA that needs GBM buffers, which Qt leaves off,
            // and nvidia-vaapi-driver; without them Chromium uses the CPU.
            flags += " --ignore-gpu-blocklist --enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,"
                     "VaapiOnNvidiaGPUs,VaapiIgnoreDriverChecks";
            if (QFile::exists("/proc/driver/nvidia/version")) qputenv("QTWEBENGINE_FORCE_USE_GBM", "1");
        }
    } else {
        // One picture without a window: no screen, no GPU
        qputenv("QT_QPA_PLATFORM", "offscreen");
        flags += " --use-gl=angle --use-angle=swiftshader --enable-unsafe-swiftshader";
    }
    // More switches for a test
    flags += " " + qgetenv("SOMEWEB_FLAGS");
    qputenv("QTWEBENGINE_CHROMIUM_FLAGS", flags);

    QtWebEngineQuick::initialize();
    QGuiApplication app(argc, argv);
    app.setApplicationName("someweb");
    app.setQuitOnLastWindowClosed(false);
    std::signal(SIGPIPE, SIG_IGN);

    Host host(o);
    if (!host.start()) return 1;
    return app.exec();
}
