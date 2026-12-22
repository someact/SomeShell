#include "levels.hpp"

#include <algorithm>
#include <cmath>
#include <complex>
#include <cstring>

namespace {
// In-place radix-2 FFT (n a power of two)
void fft(std::vector<std::complex<float>> &a) {
    const size_t n = a.size();
    for (size_t i = 1, j = 0; i < n; i++) {
        size_t bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) std::swap(a[i], a[j]);
    }
    for (size_t len = 2; len <= n; len <<= 1) {
        const float ang = -2.0f * float(M_PI) / float(len);
        const std::complex<float> step(std::cos(ang), std::sin(ang));
        for (size_t i = 0; i < n; i += len) {
            std::complex<float> w(1.0f, 0.0f);
            for (size_t k = 0; k < len / 2; k++) {
                const auto u = a[i + k];
                const auto v = a[i + k + len / 2] * w;
                a[i + k] = u + v;
                a[i + k + len / 2] = u - v;
                w *= step;
            }
        }
    }
}
} // namespace

Levels::Levels(QObject *parent) : QObject(parent) {
    ring_[0].assign(N, 0.0f);
    ring_[1].assign(N, 0.0f);
    connect(&proc_, &QProcess::readyReadStandardOutput, this, &Levels::read);
    // The sound server restarted, or parec is missing: try again, not at once
    again_.setSingleShot(true);
    again_.setInterval(3000);
    connect(&again_, &QTimer::timeout, this, &Levels::start);
    connect(&proc_, &QProcess::finished, this, [this] { if (on_) again_.start(); });
    connect(&proc_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (on_ && e == QProcess::FailedToStart) again_.start();
    });
    tick_.setInterval(33);
    connect(&tick_, &QTimer::timeout, this, &Levels::analyse);
}

Levels::~Levels() {
    on_ = false;
    proc_.kill();
    proc_.waitForFinished(300);
}

void Levels::start() {
    if (!on_ || proc_.state() != QProcess::NotRunning) return;
    rest_.clear();
    proc_.start("parec", {"--raw", "--device=@DEFAULT_MONITOR@", "--format=float32le", "--rate=" + QString::number(kRate),
        "--channels=2", "--latency-msec=20", "--client-name=SomeShell wallpaper", "--stream-name=Levels for the wallpaper"});
}

void Levels::setRunning(bool on) {
    if (on == on_) return;
    on_ = on;
    if (on) {
        silent_ = false;
        start();
        tick_.start();
        return;
    }
    again_.stop();
    tick_.stop();
    proc_.terminate();
    for (auto &r : ring_) std::fill(r.begin(), r.end(), 0.0f);
    // The bars fall to nothing instead of standing at the last level
    emit levels(QVector<double>(kBands * 2, 0.0));
}

void Levels::restart() {
    if (on_ && proc_.state() != QProcess::NotRunning) {
        proc_.kill();
        proc_.waitForFinished(300);
        again_.stop();
        start();
    }
}

void Levels::read() {
    rest_ += proc_.readAllStandardOutput();
    const int frames = int(rest_.size() / 8);
    // Far behind (the process slept): only the newest part matters
    const int from = std::max(0, frames - N);
    for (int i = from; i < frames; i++) {
        float lr[2];
        std::memcpy(lr, rest_.constData() + i * 8, 8);
        ring_[0][at_] = lr[0];
        ring_[1][at_] = lr[1];
        at_ = (at_ + 1) % N;
    }
    if (frames) fresh_ = true;
    rest_.remove(0, frames * 8);
}

void Levels::analyse() {
    if (!fresh_) return;
    fresh_ = false;
    float peak = 0.0f;
    for (const auto &r : ring_)
        for (float v : r) peak = std::max(peak, std::abs(v));
    // Silence is told once, then nothing until there is sound
    if (peak < 1e-5f) {
        if (!silent_) emit levels(QVector<double>(kBands * 2, 0.0));
        silent_ = true;
        return;
    }
    silent_ = false;

    static const std::vector<float> window = [] {
        std::vector<float> w(N);
        for (int i = 0; i < N; i++) w[i] = 0.5f - 0.5f * std::cos(2.0f * float(M_PI) * i / (N - 1));
        return w;
    }();
    QVector<double> out(kBands * 2);
    std::vector<std::complex<float>> buf(N);
    for (int ch = 0; ch < 2; ch++) {
        for (int i = 0; i < N; i++) buf[i] = ring_[ch][(at_ + i) % N] * window[i];
        fft(buf);
        // Amplitude of a sine at a (fractional) bin; the window halves it
        auto amp = [&](int b) { return std::abs(buf[std::clamp(b, 1, N / 2 - 1)]) * 4.0f / N; };
        // Bands grow with the frequency, like hearing: 30 Hz to 16 kHz
        const double lo = 30.0, hi = 16000.0, hz = double(kRate) / N;
        for (int b = 0; b < kBands; b++) {
            const double f0 = lo * std::pow(hi / lo, double(b) / kBands) / hz;
            const double f1 = lo * std::pow(hi / lo, double(b + 1) / kBands) / hz;
            float v = 0.0f;
            if (f1 - f0 < 1.0) {
                // Narrower than one bin: between its neighbours
                const double m = (f0 + f1) / 2;
                const int i = int(m);
                v = float(amp(i) * (1.0 - (m - i)) + amp(i + 1) * (m - i));
            } else {
                for (int i = int(std::ceil(f0)); i < f1; i++) v = std::max(v, amp(i));
            }
            // Treble is much quieter than bass in music: lifted, so every bar moves
            out[ch * kBands + b] = 2.0 * double(v) * (1.0 + 3.0 * b / kBands);
        }
    }
    emit levels(out);
}
