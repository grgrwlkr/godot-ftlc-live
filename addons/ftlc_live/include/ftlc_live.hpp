// MIT License. Standalone C++ preview protocol for the FTLC Live editor plugin.
#pragma once

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace ftlc {

struct Vec3 {
    double x, y, z;
};

using Color = std::uint32_t; // 0xRRGGBB, sRGB

} // namespace ftlc

#if defined(FTLC_LIVE_BINARY) && !defined(FTLC_LIVE_TEXT)
#define FTLC_LIVE_PACKED
#include "ftlc_live_binary.hpp"
#endif

#include "ftlc_values.hpp"

namespace ftlc {

// One frame per invocation. Use serve() to opt in to repeated parameter updates.
class Frame : public Values {
public:
    explicit Frame(int argc = 0, char **argv = nullptr) : Values(argc, argv) {
#ifdef FTLC_LIVE_PACKED
        std::puts("@ftlc 2");
#else
        std::puts("@ftlc 1");
#endif
    }

    Frame(const Frame &) = delete;
    Frame &operator=(const Frame &) = delete;

    // Keys match [A-Za-z][A-Za-z0-9_]*. The editor passes overrides as key/value pairs.
    [[nodiscard]] double slider(const char *key, double initial, double low, double high,
                                double step = 0.1) const {
        auto value = initial;
        for (int i = 1; i + 1 < argc_; i += 2) {
            if (std::strcmp(key, argv_[i]) != 0) continue;
            char *tail = nullptr;
            const auto parsed = std::strtod(argv_[i + 1], &tail);
            if (tail != argv_[i + 1] && *tail == '\0' && parsed >= low && parsed <= high) {
                value = parsed;
            }
        }
        std::printf("@slider %s %.12g %.12g %.12g %.12g\n", key, value, low, high, step);
        return value;
    }

    // Positions and full dimensions use Godot coordinates (Y up). Yaw is in degrees.
    void box(Vec3 center, Vec3 size, Color rgb, double yaw = 0, double glow = 0) {
#ifdef FTLC_LIVE_PACKED
        snapshot_.box(center, size, rgb, yaw, glow);
#else
        std::printf("@box %.9g %.9g %.9g %.9g %.9g %.9g %u %.9g %.9g\n",
                    center.x, center.y, center.z, size.x, size.y, size.z,
                    static_cast<unsigned>(rgb), yaw, glow);
        ++count_;
#endif
    }

    void sphere(Vec3 center, double radius, Color rgb, double glow = 0) {
#ifdef FTLC_LIVE_PACKED
        snapshot_.sphere(center, radius, rgb, glow);
#else
        std::printf("@sphere %.9g %.9g %.9g %.9g %u %.9g\n",
                    center.x, center.y, center.z, radius, static_cast<unsigned>(rgb), glow);
        ++count_;
#endif
    }

    // A cylinder, truncated cone or beam between arbitrary 3D endpoints.
    void cylinder(Vec3 a, Vec3 b, double radius_a, double radius_b, Color rgb, double glow = 0) {
#ifdef FTLC_LIVE_PACKED
        snapshot_.cylinder(a, b, radius_a, radius_b, rgb, glow);
#else
        std::printf("@cylinder %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %u %.9g\n",
                    a.x, a.y, a.z, b.x, b.y, b.z, radius_a, radius_b,
                    static_cast<unsigned>(rgb), glow);
        ++count_;
#endif
    }

    void line(Vec3 a, Vec3 b, double radius, Color rgb, double glow = 0) {
        cylinder(a, b, radius, radius, rgb, glow);
    }

    void triangle(Vec3 a, Vec3 b, Vec3 c, Color rgb, double glow = 0) {
#ifdef FTLC_LIVE_PACKED
        snapshot_.triangle(a, b, c, rgb, glow);
#else
        std::printf("@triangle %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %u %.9g\n",
                    a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z,
                    static_cast<unsigned>(rgb), glow);
        ++count_;
#endif
    }

    [[nodiscard]] int finish() const {
#ifdef FTLC_LIVE_PACKED
        return snapshot_.finish(false, 0);
#else
        std::printf("@end %u\n", count_);
        return std::fflush(stdout) == 0 ? 0 : 1;
#endif
    }

private:
    friend int serve(int, char **, void (*)(Frame &));
#ifdef FTLC_LIVE_PACKED
    detail::Snapshot snapshot_;
#else
    unsigned count_{};
#endif
};

// A callback describes one complete frame. Only the editor's packed mode
// keeps the process alive. Globals persist, but each frame starts empty.
[[nodiscard]] inline int serve(int argc, char **argv, void (*draw)(Frame &)) {
    if (!draw || (argc > 0 && !argv)) return 1;
#ifdef FTLC_LIVE_PACKED
    // At most 16 sliders and 16 named source values, each a key/value pair.
    char request[4096];
    char *args[65]{};
    args[0] = argc > 0 ? argv[0] : nullptr;
    for (std::uint32_t sequence = 0; ; ++sequence) {
        {
            Frame frame(argc, argv);
            draw(frame);
            if (frame.snapshot_.finish(true, sequence)) return 1;
        }
        if (!std::fgets(request, sizeof(request), stdin)) return std::feof(stdin) ? 0 : 1;
        if (std::strncmp(request, "@next ", 6) != 0) return 1;
        char *tail = nullptr;
        const auto number = std::strtoul(request + 6, &tail, 10);
        if (number != sequence + 1u) return 1;
        argc = 1;
        argv = args;
        while (*tail == ' ') {
            if (argc >= 65) return 1;
            *tail++ = '\0';
            args[argc++] = tail;
            while (*tail && *tail != ' ' && *tail != '\n') ++tail;
        }
        if (*tail != '\n' || argc % 2 != 1) return 1;
        *tail = '\0';
    }
#else
    Frame frame(argc, argv);
    draw(frame);
    return frame.finish();
#endif
}

} // namespace ftlc

#undef FTLC_LIVE_PACKED
