#include "cover.hpp"

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libswscale/swscale.h>
}

#include <algorithm>
#include <array>
#include <cmath>
#include <map>

namespace sw {

namespace {

float luminance(const glm::vec3& c) {
    glm::vec3 l;
    for (int i = 0; i < 3; ++i) l[i] = c[i] <= 0.03928f ? c[i] / 12.92f : std::pow((c[i] + 0.055f) / 1.055f, 2.4f);
    return glm::dot(l, glm::vec3(0.2126f, 0.7152f, 0.0722f));
}

float contrast(const glm::vec3& a, const glm::vec3& b) {
    const float x = luminance(a), y = luminance(b);
    return (std::max(x, y) + 0.05f) / (std::min(x, y) + 0.05f);
}

// The most common colors, far enough from each other
void pick_colors(Cover& c) {
    struct Sum {
        int n = 0;
        glm::vec3 rgb{0.0f};
    };
    std::map<int, Sum> bins;
    const int step = std::max(1, std::min(c.width, c.height) / 48);
    for (int y = 0; y < c.height; y += step)
        for (int x = 0; x < c.width; x += step) {
            const uint8_t* p = &c.rgba[(static_cast<size_t>(y) * static_cast<size_t>(c.width) + static_cast<size_t>(x)) * 4];
            auto& s = bins[(p[0] >> 5) << 6 | (p[1] >> 5) << 3 | (p[2] >> 5)];
            ++s.n;
            s.rgb += glm::vec3(p[0], p[1], p[2]) / 255.0f;
        }
    std::vector<Sum> order;
    for (const auto& [k, s] : bins) order.push_back(s);
    std::sort(order.begin(), order.end(), [](const Sum& a, const Sum& b) { return a.n > b.n; });
    std::array<glm::vec3, 3> got{};
    size_t have = 0;
    for (const float far : {0.35f, 0.18f, 0.0f}) {
        for (const auto& s : order) {
            if (have == got.size()) break;
            const glm::vec3 k = s.rgb / static_cast<float>(s.n);
            bool ok = true;
            for (size_t i = 0; i < have; ++i) {
                const glm::vec3 d = glm::abs(k - got[i]);
                ok = ok && d.r + d.g + d.b > far;
            }
            if (ok) got[have++] = k;
        }
    }
    for (; have > 0 && have < got.size(); ++have) got[have] = got[have - 1];
    c.primary = got[0];
    c.secondary = got[1];
    c.tertiary = got[2];
    c.contrast = contrast(glm::vec3(1.0f), got[0]) >= contrast(glm::vec3(0.0f), got[0]) ? glm::vec3(1.0f) : glm::vec3(0.0f);
    c.text = contrast(got[1], got[0]) >= 4.5f ? got[1] : contrast(got[2], got[0]) >= 4.5f ? got[2] : c.contrast;
}

} // namespace

Cover load_cover(const std::string& from, std::shared_ptr<std::atomic<bool>> cancel) {
    Cover c;
    if (from.empty()) return c;
    AVFormatContext* fmt = avformat_alloc_context();
    if (!fmt) return c;
    fmt->interrupt_callback = {[](void* p) { return static_cast<std::atomic<bool>*>(p)->load() ? 1 : 0; }, cancel.get()};
    AVDictionary* opt = nullptr;
    av_dict_set(&opt, "protocol_whitelist", "file,http,https,tls,tcp,data,crypto,httpproxy", 0);
    av_dict_set(&opt, "rw_timeout", "10000000", 0);
    const std::string at = from.rfind("file://", 0) == 0 ? "file:" + [&] {
        // %20 and the like
        std::string o;
        for (size_t i = 7; i < from.size(); ++i) {
            if (from[i] == '%' && i + 2 < from.size()) {
                o += static_cast<char>(std::strtol(from.substr(i + 1, 2).c_str(), nullptr, 16));
                i += 2;
            } else o += from[i];
        }
        return o;
    }() : from[0] == '/' ? "file:" + from : from;
    AVCodecContext* dec = nullptr;
    AVPacket* pkt = av_packet_alloc();
    AVFrame* frame = av_frame_alloc();
    SwsContext* sws = nullptr;
    // Freed by avformat_open_input when it fails
    if (avformat_open_input(&fmt, at.c_str(), nullptr, &opt) == 0) {
        const AVCodec* codec = nullptr;
        const int s = avformat_find_stream_info(fmt, nullptr) >= 0 ? av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, &codec, 0) : -1;
        if (s >= 0 && codec && (dec = avcodec_alloc_context3(codec)) && avcodec_parameters_to_context(dec, fmt->streams[s]->codecpar) >= 0 &&
            avcodec_open2(dec, codec, nullptr) == 0) {
            bool got = false;
            while (!got && av_read_frame(fmt, pkt) >= 0) {
                if (pkt->stream_index == s && avcodec_send_packet(dec, pkt) == 0) got = avcodec_receive_frame(dec, frame) == 0;
                av_packet_unref(pkt);
            }
            if (!got && avcodec_send_packet(dec, nullptr) == 0) got = avcodec_receive_frame(dec, frame) == 0;
            if (got && frame->width > 0 && frame->height > 0) {
                const float k = std::min(1.0f, 512.0f / static_cast<float>(std::max(frame->width, frame->height)));
                const int w = std::max(1, static_cast<int>(static_cast<float>(frame->width) * k)), h = std::max(1, static_cast<int>(static_cast<float>(frame->height) * k));
                sws = sws_getContext(frame->width, frame->height, static_cast<AVPixelFormat>(frame->format), w, h, AV_PIX_FMT_RGBA, SWS_AREA, nullptr, nullptr, nullptr);
                if (sws) {
                    // Rows a little wider than needed: swscale writes in steps
                    const int line = (w * 4 + 63) / 64 * 64;
                    std::vector<uint8_t> px(static_cast<size_t>(line) * static_cast<size_t>(h) + 64);
                    uint8_t* out[4] = {px.data(), nullptr, nullptr, nullptr};
                    const int lines[4] = {line, 0, 0, 0};
                    sws_scale(sws, frame->data, frame->linesize, 0, frame->height, out, lines);
                    c.width = w;
                    c.height = h;
                    c.rgba.resize(static_cast<size_t>(w) * static_cast<size_t>(h) * 4);
                    for (int y = 0; y < h; ++y)
                        std::copy_n(px.data() + static_cast<size_t>(y) * static_cast<size_t>(line), static_cast<size_t>(w) * 4, c.rgba.data() + static_cast<size_t>(y) * static_cast<size_t>(w) * 4);
                    pick_colors(c);
                }
            }
        }
    }
    sws_freeContext(sws);
    av_frame_free(&frame);
    av_packet_free(&pkt);
    avcodec_free_context(&dec);
    if (fmt) avformat_close_input(&fmt);
    av_dict_free(&opt);
    return c;
}

} // namespace sw
