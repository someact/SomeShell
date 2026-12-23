#pragma once

#include "levels.hpp"

#include <QColor>
#include <QFileSystemWatcher>
#include <QHash>
#include <QJsonObject>
#include <QLocalSocket>
#include <QNetworkAccessManager>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickView>
#include <QSet>
#include <QTimer>
#include <QUrl>
#include <QWebEngineUrlRequestInterceptor>

class QQuickWebEngineProfile;
class QScreen;
class QSocketNotifier;

// What the command line said (the same names as somewall's, so the shell
// starts either; what makes no sense for a page is accepted and ignored)
struct Options {
    QString path;
    QStringList outputs;
    int fps = 60;
    double scale = 1.0;
    QJsonObject props;
    bool stdinIpc = false;
    QString shot;
    QSize size{1280, 720};
    int frames = 90;
};

// Which addresses a page may load: its own folder, the files and folders the
// user chose in its settings, and the internet (not this computer's servers
// or the home network). No other local file (links that
// lead out of the folder included), no browser-internal page.
class Gate : public QWebEngineUrlRequestInterceptor {
public:
    using QWebEngineUrlRequestInterceptor::QWebEngineUrlRequestInterceptor;
    void interceptRequest(QWebEngineUrlRequestInfo &info) override;
    void setRoot(const QString &dir);
    void setChosen(const QStringList &paths);

private:
    bool allowed(const QString &file) const;
    static bool local(const QString &host);
    // Requests may be asked about on another thread than the settings change on
    mutable QMutex mutex_;
    QString root_;
    QStringList chosen_;
};

class Host : public QObject {
    Q_OBJECT
public:
    explicit Host(Options o, QObject *parent = nullptr);
    ~Host() override;
    bool start();

    // From Page.qml
    // Whether the page may go to an address: within its own folder only
    Q_INVOKABLE bool mayGo(const QUrl &url) const;
    Q_INVOKABLE void pageLoaded(const QString &monitor);
    Q_INVOKABLE void pageFailed(const QString &monitor, const QString &error);
    Q_INVOKABLE void pageCrashed(int status, int code);
    Q_INVOKABLE void pageSaid(const QString &monitor, int level, const QString &message, int line, const QString &source);

private:
    struct Page {
        QPointer<QQuickView> view;
        bool loaded = false;
        bool paused = false;
        QSet<QString> wants;
        // Properties changed while it was frozen, for when it goes on
        QJsonObject missed;
        QPointF cursor{-1, -1};
        bool down = false;
    };

    bool readProject(const QString &path);
    void makeProfile();
    void openPages();
    void closePages();
    void openPage(QScreen *screen);
    void begin(Page &p);
    void run(Page &p, const QString &js);
    bool shownOn(const QString &monitor) const;

    void readStdin();
    void handle(const QJsonObject &msg);
    void setPaused(const QString &monitor, bool on);
    void setProp(const QString &key, const QJsonValue &value);
    void report(const char *event, QJsonObject extra = {});
    void finishLoad(bool ok, const QString &reason);
    void needs();

    QJsonObject propObject(const QString &key) const;
    QJsonObject allProps() const;
    QString chosenPath(const QString &key) const;
    QStringList dirFiles(const QString &key) const;
    void updateChosen();
    QJsonObject general() const;

    void askCursor();
    void moveCursor(const QPointF &global);
    void button(const QString &monitor, const QPointF &at, bool down);
    void setMedia(const QJsonObject &m);
    void loadCover(const QString &from);
    void setCover(const QByteArray &data);
    void sendMedia(Page &p);

    void takeShot(const QString &file, const QString &monitor);

    Options o_;
    QString dir_;
    QUrl page_;
    QString error_;
    QJsonObject defs_;
    QJsonObject values_;
    QHash<QString, Page> pages_;
    QQuickWebEngineProfile *profile_ = nullptr;
    Gate *gate_ = nullptr;
    QString api_;

    QSocketNotifier *stdin_ = nullptr;
    QByteArray in_;
    QTimer settle_;
    bool everReady_ = false;
    bool loading_ = false;

    Levels levels_;
    bool react_ = false;
    QTimer cursorTimer_;
    QLocalSocket cursorSocket_;
    QString hyprSocket_;

    QNetworkAccessManager net_;
    QJsonObject media_;
    QJsonObject cover_;
    QString coverFrom_;
    QFileSystemWatcher watcher_;
};
