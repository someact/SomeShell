#pragma once

#include <QByteArray>
#include <QObject>
#include <QProcess>
#include <QTimer>

#include <array>
#include <vector>

// The loudness of what the computer plays, as Wallpaper Engine gives it to
// web wallpapers: 128 numbers about 30 times a second, 64 frequency bands
// from bass to treble for the left channel, then 64 for the right.
// Read from the default output's monitor through parec (PulseAudio or
// PipeWire); only the last fraction of a second is held, nothing is kept.
class Levels : public QObject {
    Q_OBJECT
public:
    explicit Levels(QObject *parent = nullptr);
    ~Levels() override;
    void setRunning(bool on);
    bool running() const { return on_; }
    // The output changed: listen to the new one
    void restart();

signals:
    void levels(const QVector<double> &values);

private:
    void start();
    void read();
    void analyse();

    static constexpr int N = 2048;
    static constexpr int kRate = 44100;
    static constexpr int kBands = 64;
    bool on_ = false;
    bool silent_ = false;
    QProcess proc_;
    QTimer tick_;
    QTimer again_;
    QByteArray rest_;
    std::array<std::vector<float>, 2> ring_;
    int at_ = 0;
    bool fresh_ = false;
};
