#include "host.hpp"

#include <LayerShellQt/Window>

#include <QtWebEngineQuick/qquickwebengineprofile.h>

#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHostAddress>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocale>
#include <QMouseEvent>
#include <QNetworkReply>
#include <QQuickItem>
#include <QScreen>
#include <QSocketNotifier>
#include <QStandardPaths>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fcntl.h>
#include <unistd.h>

namespace {
QString js(const QJsonValue &v) {
    // One value as a JavaScript literal
    QByteArray a = QJsonDocument(QJsonArray{v}).toJson(QJsonDocument::Compact);
    return QString::fromUtf8(a.mid(1, a.size() - 2));
}
// An absolute path as Wallpaper Engine gives it to a page: percent-encoded,
// to be put behind "file:///" (so without the first slash)
QString encodedPath(const QString &p) {
    return QString::fromLatin1(QUrl::toPercentEncoding(p.startsWith('/') ? p.mid(1) : p, "/"));
}
double luminance(const QColor &c) {
    auto f = [](double v) { return v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4); };
    return 0.2126 * f(c.redF()) + 0.7152 * f(c.greenF()) + 0.0722 * f(c.blueF());
}
double contrast(const QColor &a, const QColor &b) {
    const double x = luminance(a), y = luminance(b);
    return (std::max(x, y) + 0.05) / (std::min(x, y) + 0.05);
}
} // namespace

// ── Gate ────────────────────────────────────────────────────────────────

void Gate::setRoot(const QString &dir) {
    const QMutexLocker lock(&mutex_);
    root_ = QFileInfo(dir).canonicalFilePath();
}
void Gate::setChosen(const QStringList &paths) {
    const QMutexLocker lock(&mutex_);
    chosen_.clear();
    for (const auto &p : paths) {
        const QString c = QFileInfo(p).canonicalFilePath();
        if (!c.isEmpty()) chosen_ << c;
    }
}
bool Gate::allowed(const QString &file) const {
    // The real place of the file: ".." and links cannot lead out
    const QString c = QFileInfo(file).canonicalFilePath();
    if (c.isEmpty()) return false;
    const QMutexLocker lock(&mutex_);
    if (!root_.isEmpty() && c.startsWith(root_ + '/')) return true;
    for (const auto &p : chosen_)
        if (c == p || c.startsWith(p + '/')) return true;
    return false;
}
// This computer and the home network (a router's page, a local server): a
// wallpaper has no business there
bool Gate::local(const QString &host) {
    const QString h = host.toLower();
    if (h.isEmpty() || h == "localhost" || h.endsWith(".localhost") || h.endsWith(".local") || h.endsWith(".lan") || h.endsWith(".home.arpa")) return true;
    QHostAddress a;
    if (!a.setAddress(h)) return !h.contains('.'); // a bare name is a machine nearby
    bool v4 = false;
    const quint32 ip = a.toIPv4Address(&v4);
    if (v4) a = QHostAddress(ip);
    return !a.isGlobal() || a.isPrivateUse();
}
void Gate::interceptRequest(QWebEngineUrlRequestInfo &info) {
    const QUrl url = info.requestUrl();
    const QString s = url.scheme();
    if (s == "file") {
        if (!allowed(url.toLocalFile())) info.block(true);
    } else if (s != "http" && s != "https" && s != "ws" && s != "wss" && s != "data" && s != "blob") {
        info.block(true);
    } else if (s != "data" && s != "blob" && local(url.host())) {
        info.block(true);
    }
}

// ── Start ───────────────────────────────────────────────────────────────

Host::Host(Options o, QObject *parent) : QObject(parent), o_(std::move(o)) {
    QFile f(":/api.js");
    if (f.open(QIODevice::ReadOnly)) api_ = QString::fromUtf8(f.readAll());

    connect(&levels_, &Levels::levels, this, [this](const QVector<double> &v) {
        QString a = "[";
        for (double x : v) a += QString::number(x, 'g', 4) + ',';
        a += ']';
        for (auto &p : pages_)
            if (!p.paused && p.wants.contains("audio")) run(p, "window.__someshell?.audio(" + a + ")");
    });

    const QString runDir = qEnvironmentVariable("XDG_RUNTIME_DIR"), sig = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    if (!runDir.isEmpty() && !sig.isEmpty()) hyprSocket_ = runDir + "/hypr/" + sig + "/.socket.sock";
    cursorTimer_.setInterval(33);
    connect(&cursorTimer_, &QTimer::timeout, this, &Host::askCursor);
    connect(&cursorSocket_, &QLocalSocket::connected, this, [this] { cursorSocket_.write("cursorpos"); cursorSocket_.flush(); });
    connect(&cursorSocket_, &QLocalSocket::readyRead, this, [this] {
        const auto xy = cursorSocket_.readAll().trimmed().split(',');
        if (xy.size() == 2) moveCursor(QPointF(xy[0].trimmed().toDouble(), xy[1].trimmed().toDouble()));
    });

    // Loaded is not yet painted: a moment before the shell hides its picture
    settle_.setSingleShot(true);
    settle_.setInterval(350);
    connect(&settle_, &QTimer::timeout, this, [this] { finishLoad(true, ""); });

    // Files added to or taken from a chosen folder
    connect(&watcher_, &QFileSystemWatcher::directoryChanged, this, [this](const QString &d) {
        for (auto it = defs_.begin(); it != defs_.end(); ++it) {
            if (it.value()[u"type"].toString() != "directory" || !d.startsWith(chosenPath(it.key()))) continue;
            const QString call = "window.__someshell?.dir(" + js(it.key()) + "," + js(it.value()[u"mode"].toString()) + ","
                + js(QJsonArray::fromStringList(dirFiles(it.key()))) + ")";
            for (auto &p : pages_) run(p, call);
        }
    });
}

Host::~Host() {
    closePages();
    delete profile_;
}

bool Host::readProject(const QString &path) {
    error_.clear();
    QString html;
    QFileInfo in(path);
    QJsonObject proj;
    if (in.isFile() && in.fileName() != "project.json") {
        dir_ = in.absolutePath();
        html = in.fileName();
    } else {
        dir_ = in.isFile() ? in.absolutePath() : in.absoluteFilePath();
        QFile f(dir_ + "/project.json");
        if (!f.open(QIODevice::ReadOnly)) { error_ = "it has no project.json"; return false; }
        QByteArray data = f.readAll();
        if (data.startsWith("\xEF\xBB\xBF")) data.remove(0, 3);
        proj = QJsonDocument::fromJson(data).object();
        html = proj["file"].toString("index.html");
    }
    QFileInfo page(dir_ + "/" + html);
    if (!page.isFile() || !page.canonicalFilePath().startsWith(QFileInfo(dir_).canonicalFilePath() + '/')) {
        error_ = "its page is missing (" + html + ")";
        return false;
    }
    page_ = QUrl::fromLocalFile(page.absoluteFilePath());
    defs_ = proj["general"][u"properties"].toObject();
    values_ = {};
    return true;
}

void Host::makeProfile() {
    delete profile_;
    // Each wallpaper has its own storage (localStorage, cache), so one never
    // reads what another kept
    const QString key = QString::fromLatin1(QCryptographicHash::hash(dir_.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
    profile_ = new QQuickWebEngineProfile;
    profile_->setStorageName("wall-" + key);
    if (!o_.shot.isEmpty()) {
        profile_->setOffTheRecord(true);
    } else {
        profile_->setOffTheRecord(false);
        profile_->setPersistentStoragePath(QDir::homePath() + "/.local/state/someshell/web/" + key);
        profile_->setCachePath(QDir::homePath() + "/.cache/someshell/web/" + key);
    }
    profile_->setHttpCacheMaximumSize(50 * 1024 * 1024);
    profile_->setPersistentPermissionsPolicy(QQuickWebEngineProfile::PersistentPermissionsPolicy::AskEveryTime);
    gate_ = new Gate(profile_);
    gate_->setRoot(dir_);
    profile_->setUrlRequestInterceptor(gate_);
    updateChosen();
}

bool Host::start() {
    if (!readProject(o_.path)) {
        report("error", {{"reason", error_}});
        return false;
    }
    for (auto it = o_.props.begin(); it != o_.props.end(); ++it) setProp(it.key(), it.value());
    makeProfile();
    loading_ = true;
    if (!o_.shot.isEmpty()) {
        openPage(nullptr);
        QTimer::singleShot(25000, this, [] { std::fprintf(stderr, "[someweb] no picture in time\n"); _exit(1); });
        return true;
    }
    openPages();
    connect(qApp, &QGuiApplication::screenAdded, this, [this](QScreen *s) { if (shownOn(s->name())) openPage(s); });
    connect(qApp, &QGuiApplication::screenRemoved, this, [this](QScreen *s) {
        const Page p = pages_.take(s->name());
        delete p.view.data();
        needs();
    });
    if (o_.stdinIpc) {
        ::fcntl(STDIN_FILENO, F_SETFL, ::fcntl(STDIN_FILENO, F_GETFL, 0) | O_NONBLOCK);
        stdin_ = new QSocketNotifier(STDIN_FILENO, QSocketNotifier::Read, this);
        connect(stdin_, &QSocketNotifier::activated, this, &Host::readStdin);
    }
    return true;
}

bool Host::shownOn(const QString &monitor) const {
    // Qt invents a nameless screen while no monitor is there
    return !monitor.isEmpty() && (o_.outputs.isEmpty() || o_.outputs.contains(monitor));
}

void Host::openPages() {
    for (QScreen *s : QGuiApplication::screens())
        if (shownOn(s->name())) openPage(s);
}

void Host::closePages() {
    for (auto &p : pages_) delete p.view.data();
    pages_.clear();
}

void Host::openPage(QScreen *screen) {
    const QString name = screen ? screen->name() : QString("shot");
    if (pages_.contains(name)) return;
    Page p;
    auto *v = new QQuickView;
    p.view = v;
    v->setColor(Qt::black);
    v->setResizeMode(QQuickView::SizeRootObjectToView);
    v->setInitialProperties({{"host", QVariant::fromValue(this)}, {"monitor", name}, {"pageProfile", QVariant::fromValue(profile_)},
        {"page", page_}, {"api", api_}, {"renderScale", o_.scale}});
    if (screen) {
        v->setScreen(screen);
        v->setGeometry(screen->geometry());
        // Input goes to the shell's window above; it sends the clicks here
        v->setFlags(Qt::FramelessWindowHint | Qt::WindowTransparentForInput | Qt::WindowDoesNotAcceptFocus);
        auto *l = LayerShellQt::Window::get(v);
        using L = LayerShellQt::Window;
        l->setLayer(L::LayerBackground);
        l->setAnchors(L::Anchors(L::AnchorTop | L::AnchorBottom | L::AnchorLeft | L::AnchorRight));
        l->setExclusiveZone(-1);
        l->setKeyboardInteractivity(L::KeyboardInteractivityNone);
        l->setScope("someweb");
        l->setScreen(screen);
    } else {
        v->resize(o_.size);
    }
    pages_.insert(name, p);
    v->setSource(QUrl("qrc:/Page.qml"));
    if (v->status() == QQuickView::Error) {
        for (const auto &e : v->errors()) std::fprintf(stderr, "[someweb] %s\n", qPrintable(e.toString()));
        std::exit(1);
    }
    v->show();
}

// ── Pages ───────────────────────────────────────────────────────────────

void Host::run(Page &p, const QString &code) {
    if (p.view && p.view->rootObject()) QMetaObject::invokeMethod(p.view->rootObject(), "run", Q_ARG(QVariant, code));
}

void Host::begin(Page &p) {
    QJsonObject dirs;
    for (auto it = defs_.begin(); it != defs_.end(); ++it)
        if (it.value()[u"type"].toString() == "directory")
            dirs[it.key()] = QJsonObject{{"mode", it.value()[u"mode"]}, {"files", QJsonArray::fromStringList(dirFiles(it.key()))}};
    run(p, "window.__someshell?.start(" + js(QJsonObject{{"props", allProps()}, {"general", general()}, {"dirs", dirs}}) + ")");
}

bool Host::mayGo(const QUrl &url) const {
    if (!url.isLocalFile()) return false;
    const QString root = QFileInfo(dir_).absoluteFilePath(), to = QDir::cleanPath(url.toLocalFile());
    return to == root || to.startsWith(root + '/');
}

void Host::pageLoaded(const QString &monitor) {
    auto it = pages_.find(monitor);
    if (it == pages_.end()) return;
    begin(*it);
    if (it->loaded) return;
    it->loaded = true;
    sendMedia(*it);
    if (!o_.shot.isEmpty()) {
        // Some pages show nothing until the mouse has moved
        for (int i = 0; i < 6; i++)
            QTimer::singleShot(300 + 100 * i, this, [this, i] {
                auto &s = pages_["shot"];
                const QPointF at(o_.size.width() * (0.45 + 0.01 * i), o_.size.height() / 2.0);
                QMouseEvent e(QEvent::MouseMove, at, at, at, Qt::NoButton, Qt::NoButton, Qt::NoModifier);
                if (s.view) QCoreApplication::sendEvent(s.view, &e);
            });
        QTimer::singleShot(std::max(500, o_.frames * 1000 / 30), this, [this] { takeShot(o_.shot, "shot"); });
        return;
    }
    if (loading_ && std::all_of(pages_.cbegin(), pages_.cend(), [](const Page &p) { return p.loaded; })) settle_.start();
}

void Host::pageFailed(const QString &, const QString &error) {
    settle_.stop();
    if (loading_) finishLoad(false, error.isEmpty() ? "the page did not load" : error);
}

void Host::finishLoad(bool ok, const QString &reason) {
    if (!loading_) return;
    loading_ = false;
    if (!everReady_) {
        // The first one: somewall's way is "ready", or "error" and exit 1
        if (!ok) {
            report("error", {{"reason", reason}});
            _exit(1);
        }
        everReady_ = true;
        report("ready");
        return;
    }
    QJsonObject e{{"ok", ok}};
    if (!ok) e["reason"] = reason;
    report("loaded", e);
}

void Host::pageCrashed(int status, int code) {
    std::fprintf(stderr, "[someweb] the page's process ended (%d, %d)\n", status, code);
    // Counted as a crash: the shell starts a new one, up to three times
    _exit(70);
}

void Host::pageSaid(const QString &monitor, int level, const QString &message, int line, const QString &source) {
    static const QString mark = QStringLiteral("\u0001someshell:");
    if (message.startsWith(mark)) {
        auto it = pages_.find(monitor);
        const QString what = message.mid(mark.size());
        if (it != pages_.end() && (what == "want audio" || what == "want media" || what == "want cursor")) {
            it->wants.insert(what.mid(5));
            needs();
            report("status");
        }
        return;
    }
    // Errors only: many pages log all the time
    if (level >= 2) std::fprintf(stderr, "[page] %s (%s:%d)\n", qPrintable(message.left(300)), qPrintable(QUrl(source).fileName()), line);
}

// Start and stop what costs something: the levels and the cursor
void Host::needs() {
    bool audio = false, cursor = false;
    for (const auto &p : std::as_const(pages_)) {
        if (p.paused) continue;
        audio |= p.wants.contains("audio");
        cursor |= p.wants.contains("cursor");
    }
    levels_.setRunning(audio && react_);
    if (cursor && !hyprSocket_.isEmpty()) {
        if (!cursorTimer_.isActive()) cursorTimer_.start();
    } else {
        cursorTimer_.stop();
    }
}

// ── Properties ──────────────────────────────────────────────────────────

QString Host::chosenPath(const QString &key) const {
    QString v = (values_.contains(key) ? values_[key] : defs_[key][u"value"]).toString();
    if (v.startsWith("file://")) v = QUrl(v).toLocalFile();
    if (v.startsWith("~/")) v = QDir::homePath() + v.mid(1);
    if (v.isEmpty()) return v;
    return QDir::isAbsolutePath(v) ? QDir::cleanPath(v) : QDir::cleanPath(dir_ + "/" + v);
}

QJsonObject Host::propObject(const QString &key) const {
    // The whole definition, with the value as it is now
    QJsonObject d = defs_[key].toObject();
    if (values_.contains(key)) d[u"value"] = values_[key];
    const QString t = d[u"type"].toString();
    if (t == "file" || t == "directory") d[u"value"] = encodedPath(chosenPath(key));
    return d;
}

QJsonObject Host::allProps() const {
    QJsonObject out;
    for (const QString &k : defs_.keys()) out[k] = propObject(k);
    return out;
}

void Host::setProp(const QString &key, const QJsonValue &value) {
    if (!defs_.contains(key)) return;
    const QString t = defs_[key][u"type"].toString();
    // The command line only has text
    if (value.isString() && t == "bool") values_[key] = value.toString() == "true" || value.toString() == "1";
    else if (value.isString() && t == "slider") values_[key] = value.toString().toDouble();
    else if (!value.isString() && t == "combo" && defs_[key][u"value"].isString()) values_[key] = value.toVariant().toString();
    else values_[key] = value;
}

QStringList Host::dirFiles(const QString &key) const {
    const QString d = chosenPath(key);
    QStringList out;
    if (d.isEmpty() || !QFileInfo(d).isDir()) return out;
    const bool video = defs_[key][u"fileType"].toString(defs_[key][u"filetype"].toString()).contains("video", Qt::CaseInsensitive);
    const QStringList names = video ? QStringList{"*.webm", "*.ogv", "*.mp4"}
        : QStringList{"*.png", "*.apng", "*.jpg", "*.jpeg", "*.bmp", "*.gif", "*.svg", "*.webp"};
    QDirIterator it(d, names, QDir::Files | QDir::Readable, QDirIterator::Subdirectories);
    while (it.hasNext() && out.size() < 20000) out << it.next().mid(1);
    out.sort();
    return out;
}

void Host::updateChosen() {
    QStringList files, folders;
    for (auto it = defs_.begin(); it != defs_.end(); ++it) {
        const QString t = it.value()[u"type"].toString();
        if (t != "file" && t != "directory") continue;
        // Only what the user chose: a wallpaper's own default must not open
        // a door out of its folder
        if (!values_.contains(it.key())) continue;
        const QString p = chosenPath(it.key());
        // Never the whole home or disk
        if (p.isEmpty() || p == "/" || p == QDir::homePath() || QDir::homePath().startsWith(p + "/")) continue;
        files << p;
        if (t == "directory" && QFileInfo(p).isDir()) folders << p;
    }
    if (gate_) gate_->setChosen(files);
    if (!watcher_.directories().isEmpty()) watcher_.removePaths(watcher_.directories());
    if (!folders.isEmpty()) watcher_.addPaths(folders);
}

QJsonObject Host::general() const {
    return {{"fps", o_.fps}, {"language", QLocale::system().name().toLower().replace('_', '-')}};
}

// ── Protocol ────────────────────────────────────────────────────────────

void Host::report(const char *event, QJsonObject e) {
    QSet<QString> wants;
    bool all = !pages_.isEmpty();
    for (const auto &p : std::as_const(pages_)) {
        wants.unite(p.wants);
        all &= p.paused;
    }
    QStringList w(wants.cbegin(), wants.cend());
    w.sort();
    e["event"] = event;
    e[u"type"] = "web";
    e["cursor"] = wants.contains("cursor");
    e["wants"] = QJsonArray::fromStringList(w);
    e["listening"] = levels_.running();
    e["fps"] = o_.fps;
    e["scale"] = o_.scale;
    e["paused"] = all;
    const QByteArray line = QJsonDocument(e).toJson(QJsonDocument::Compact) + "\n";
    std::fwrite(line.constData(), 1, size_t(line.size()), stdout);
    std::fflush(stdout);
}

void Host::readStdin() {
    char buf[65536];
    for (;;) {
        const ssize_t n = ::read(STDIN_FILENO, buf, sizeof buf);
        if (n > 0) { in_.append(buf, n); continue; }
        if (n == 0) { stdin_->setEnabled(false); qApp->quit(); return; } // the shell is gone
        break;
    }
    qsizetype nl;
    while ((nl = in_.indexOf('\n')) >= 0) {
        const QByteArray line = in_.left(nl);
        in_.remove(0, nl + 1);
        const auto doc = QJsonDocument::fromJson(line);
        if (doc.isObject()) handle(doc.object());
    }
}

void Host::handle(const QJsonObject &m) {
    const QString cmd = m["cmd"].toString();
    if (cmd == "quit") {
        qApp->quit();
    } else if (cmd == "pause" || cmd == "resume") {
        setPaused(m["monitor"].toString(), cmd == "pause");
    } else if (cmd == "load") {
        QHash<QString, bool> paused;
        for (auto it = pages_.cbegin(); it != pages_.cend(); ++it) paused[it.key()] = it->paused;
        settle_.stop();
        loading_ = true;
        if (!readProject(m["path"].toString())) { finishLoad(false, error_); return; }
        const QJsonObject props = m["props"].toObject();
        for (auto it = props.begin(); it != props.end(); ++it) setProp(it.key(), it.value());
        closePages();
        makeProfile();
        openPages();
        for (auto it = paused.cbegin(); it != paused.cend(); ++it) if (it.value()) setPaused(it.key(), true);
        needs();
    } else if (cmd == "set_prop") {
        const QString k = m["key"].toString();
        if (!defs_.contains(k)) return;
        setProp(k, m[u"value"]);
        const QString t = defs_[k][u"type"].toString();
        if (t == "file" || t == "directory") updateChosen();
        const QString dir = t == "directory" ? "window.__someshell?.dir(" + js(k) + "," + js(defs_[k][u"mode"].toString()) + ","
            + js(QJsonArray::fromStringList(dirFiles(k))) + ");" : QString();
        for (auto &p : pages_) {
            if (p.paused) p.missed[k] = true;
            else run(p, dir + "window.__someshell?.props(" + js(QJsonObject{{k, propObject(k)}}) + ")");
        }
    } else if (cmd == "fps") {
        o_.fps = std::clamp(m[u"value"].toInt(60), 1, 240);
        for (auto &p : pages_) run(p, "window.__someshell?.general(" + js(general()) + ")");
        report("status");
    } else if (cmd == "scale") {
        o_.scale = std::clamp(m[u"value"].toDouble(1.0), 0.25, 1.0);
        for (auto &p : pages_) if (p.view && p.view->rootObject()) p.view->rootObject()->setProperty("renderScale", o_.scale);
        report("status");
    } else if (cmd == "react") {
        // The levels are allowed, and something plays
        react_ = m["on"].toBool();
        needs();
    } else if (cmd == "output") {
        levels_.restart();
    } else if (cmd == "media") {
        setMedia(m);
    } else if (cmd == "button") {
        button(m["monitor"].toString(), QPointF(m["x"].toDouble(), m["y"].toDouble()), m["down"].toBool());
    } else if (cmd == "shot") {
        takeShot(m["path"].toString(), m["monitor"].toString());
    } else if (cmd == "status") {
        report("status");
    }
}

void Host::setPaused(const QString &monitor, bool on) {
    for (auto it = pages_.begin(); it != pages_.end(); ++it) {
        if ((!monitor.isEmpty() && it.key() != monitor) || it->paused == on) continue;
        it->paused = on;
        if (it->view && it->view->rootObject()) it->view->rootObject()->setProperty("paused", on);
        if (on) continue;
        if (!it->missed.isEmpty()) {
            QJsonObject now;
            for (const QString &k : it->missed.keys()) now[k] = propObject(k);
            it->missed = {};
            run(*it, "window.__someshell?.props(" + js(now) + ")");
        }
        run(*it, "window.__someshell?.general(" + js(general()) + ")");
        sendMedia(*it);
    }
    needs();
}

// ── Mouse ───────────────────────────────────────────────────────────────

void Host::askCursor() {
    if (cursorSocket_.state() == QLocalSocket::UnconnectedState) cursorSocket_.connectToServer(hyprSocket_);
}

void Host::moveCursor(const QPointF &global) {
    for (auto &p : pages_) {
        if (!p.view || p.paused || !p.wants.contains("cursor")) continue;
        const QRectF area = p.view->screen()->geometry();
        const QPointF at = global - area.topLeft();
        if (at == p.cursor) continue;
        const bool in = area.contains(global);
        if (!in && p.cursor.x() < 0) continue;
        p.cursor = in ? at : QPointF(-1, -1);
        if (!in) continue;
        QMouseEvent e(QEvent::MouseMove, at, at, global, Qt::NoButton, p.down ? Qt::LeftButton : Qt::NoButton, Qt::NoModifier);
        QCoreApplication::sendEvent(p.view, &e);
    }
}

void Host::button(const QString &monitor, const QPointF &at, bool down) {
    auto it = pages_.find(monitor);
    if (it == pages_.end() || !it->view || it->paused || it->down == down) return;
    const QPointF global = at + it->view->screen()->geometry().topLeft();
    if (down) {
        // The page must know where the mouse is before it is pressed
        QMouseEvent move(QEvent::MouseMove, at, at, global, Qt::NoButton, Qt::NoButton, Qt::NoModifier);
        QCoreApplication::sendEvent(it->view, &move);
    }
    it->down = down;
    QMouseEvent e(down ? QEvent::MouseButtonPress : QEvent::MouseButtonRelease, at, at, global, Qt::LeftButton,
        down ? Qt::LeftButton : Qt::NoButton, Qt::NoModifier);
    QCoreApplication::sendEvent(it->view, &e);
}

// ── What plays ──────────────────────────────────────────────────────────

void Host::sendMedia(Page &p) {
    if (media_.isEmpty() || p.paused || !p.wants.contains("media")) return;
    auto send = [&](const char *kind, const QJsonObject &v) { run(p, QString("window.__someshell?.media('%1',%2)").arg(kind, js(v))); };
    send("properties", media_["properties"].toObject());
    send("playback", media_["playback"].toObject());
    if (!media_["timeline"].toObject().isEmpty()) send("timeline", media_["timeline"].toObject());
    if (!cover_.isEmpty()) send("thumbnail", cover_);
}

void Host::setMedia(const QJsonObject &m) {
    const QJsonObject before = media_;
    media_["properties"] = QJsonObject{{"title", m["title"].toString()}, {"artist", m["artist"].toString()}, {"subTitle", ""},
        {"albumTitle", m["album"].toString()}, {"albumArtist", m["artist"].toString()}, {"genres", ""}, {"contentType", m["kind"].toString()}};
    const QString state = m["state"].toString();
    media_["playback"] = QJsonObject{{"state", state == "playing" ? 1 : state == "paused" ? 2 : 0}};
    media_["timeline"] = QJsonObject{{"position", std::floor(m["position"].toDouble())}, {"duration", std::floor(m["duration"].toDouble())}};
    // Each listener only hears about its own part
    for (const char *kind : {"properties", "playback", "timeline"}) {
        if (before[kind] == media_[kind]) continue;
        for (auto &p : pages_)
            if (!p.paused && p.wants.contains("media")) run(p, QString("window.__someshell?.media('%1',%2)").arg(kind, js(media_[kind])));
    }
    loadCover(m["cover"].toString());
}

void Host::loadCover(const QString &from) {
    if (from == coverFrom_) return;
    coverFrom_ = from;
    const QUrl url = from.startsWith('/') ? QUrl::fromLocalFile(from) : QUrl(from);
    if (url.isLocalFile()) {
        QFile f(url.toLocalFile());
        setCover(f.open(QIODevice::ReadOnly) ? f.read(20 * 1024 * 1024) : QByteArray());
    } else if (url.scheme() == "http" || url.scheme() == "https") {
        QNetworkRequest r(url);
        r.setTransferTimeout(10000);
        auto *reply = net_.get(r);
        connect(reply, &QNetworkReply::finished, this, [this, reply, from] {
            reply->deleteLater();
            if (from == coverFrom_) setCover(reply->error() == QNetworkReply::NoError ? reply->readAll() : QByteArray());
        });
    } else if (from.startsWith("data:")) {
        setCover(QByteArray::fromBase64(from.section(',', 1).toLatin1()));
    } else {
        setCover({});
    }
}

void Host::setCover(const QByteArray &data) {
    QImage img = QImage::fromData(data);
    QColor c[3] = {Qt::black, Qt::black, Qt::black};
    QColor text = Qt::black, high = Qt::black;
    QByteArray png;
    if (!img.isNull()) {
        img = img.scaled(300, 300, Qt::KeepAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
        QBuffer b(&png);
        b.open(QIODevice::WriteOnly);
        img.save(&b, "PNG");
        // The most common colors, far enough from each other
        const QImage small = img.scaled(48, 48, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        struct Sum { int n = 0; long r = 0, g = 0, b = 0; };
        QHash<int, Sum> bins;
        for (int y = 0; y < small.height(); y++)
            for (int x = 0; x < small.width(); x++) {
                const QRgb p = small.pixel(x, y);
                auto &s = bins[(qRed(p) >> 5) << 6 | (qGreen(p) >> 5) << 3 | (qBlue(p) >> 5)];
                s.n++; s.r += qRed(p); s.g += qGreen(p); s.b += qBlue(p);
            }
        QList<Sum> order = bins.values();
        std::sort(order.begin(), order.end(), [](const Sum &a, const Sum &b) { return a.n > b.n; });
        int have = 0;
        for (int far : {90, 45, 0}) {
            for (const auto &s : std::as_const(order)) {
                if (have == 3) break;
                const QColor k(int(s.r / s.n), int(s.g / s.n), int(s.b / s.n));
                bool ok = true;
                for (int i = 0; i < have; i++)
                    ok &= std::abs(k.red() - c[i].red()) + std::abs(k.green() - c[i].green()) + std::abs(k.blue() - c[i].blue()) > far;
                if (ok) c[have++] = k;
            }
        }
        for (; have > 0 && have < 3; have++) c[have] = c[have - 1];
        high = contrast(Qt::white, c[0]) >= contrast(Qt::black, c[0]) ? Qt::white : Qt::black;
        text = contrast(c[1], c[0]) >= 4.5 ? c[1] : contrast(c[2], c[0]) >= 4.5 ? c[2] : high;
    }
    cover_ = {{"thumbnail", "data:image/png;base64," + QString::fromLatin1(png.toBase64())},
        {"primaryColor", c[0].name().toUpper()}, {"secondaryColor", c[1].name().toUpper()}, {"tertiaryColor", c[2].name().toUpper()},
        {"textColor", text.name().toUpper()}, {"highContrastColor", high.name().toUpper()}};
    for (auto &p : pages_)
        if (!p.paused && p.wants.contains("media")) run(p, "window.__someshell?.media('thumbnail'," + js(cover_) + ")");
}

// ── Pictures ────────────────────────────────────────────────────────────

void Host::takeShot(const QString &file, const QString &monitor) {
    auto it = monitor.isEmpty() ? pages_.begin() : pages_.find(monitor);
    bool ok = false;
    if (it != pages_.end() && it->view) {
        const QImage img = it->view->grabWindow();
        ok = !img.isNull() && img.save(file);
    }
    if (!o_.shot.isEmpty()) _exit(ok ? 0 : 1);
    report("shot", {{"path", file}, {"ok", ok}});
}
