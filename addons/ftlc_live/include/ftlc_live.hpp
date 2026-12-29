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

// FTLC emits notes only for macros reached by the preprocessor. Keep the
// actual literal out of the executable, while checking its type in C++.
// Without the editor, use the literal as an ordinary C++ expression.
#if defined(FTLC_LIVE_PACKED) && defined(FTLC_LIVE_VALUES)
#include <type_traits>
#define FTLC_DETAIL_NOTE(x) _Pragma(#x)
#define FTLC_LIVE(frame, key, literal) \
    FTLC_DETAIL_NOTE(message("FTLC-Live/value/1 " #key " " #literal)) \
    (frame).source_value<decltype(literal)>("@" #key)
#else
#define FTLC_LIVE(frame, key, literal) (literal)
#endif

namespace ftlc {

// One frame per invocation. Use serve() to opt in to repeated parameter updates.
class Frame {
public:
    explicit Frame(int argc = 0, char **argv = nullptr) : argc_(argc), argv_(argv) {
#ifdef FTLC_LIVE_PACKED
        std::puts("@ftlc 2");
#else
        std::puts("@ftlc 1");
#endif
    }

    Frame(const Frame &) = delete;
    Frame &operator=(const Frame &) = delete;

#if defined(FTLC_LIVE_PACKED) && defined(FTLC_LIVE_VALUES)
    template<class T>
    [[nodiscard]] T source_value(const char *key) const {
        static_assert(std::is_same_v<T, double> || std::is_same_v<T, int>,
                      "FTLC_LIVE expects an int, a double or an RGB literal");
        for (int i = 1; i + 1 < argc_; i += 2) {
            if (std::strcmp(argv_[i], key) != 0) continue;
            char *tail = nullptr;
            const char *text = argv_[i + 1];
            if constexpr (std::is_same_v<T, int>) {
                const auto value = std::strtol(text, &tail, 0);
                if (tail != text && !*tail && value >= -2147483647L && value <= 2147483647L)
                    return static_cast<int>(value);
            } else {
                const auto value = std::strtod(text, &tail);
                if (tail != text && !*tail && std::isfinite(value)) return value;
            }
            break;
        }
        std::fprintf(stderr, "FTLC Live: missing or invalid value %s. Pass argc and argv to Frame.\n", key);
        std::exit(1);
    }
#endif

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
    int argc_;
    char **argv_;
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
