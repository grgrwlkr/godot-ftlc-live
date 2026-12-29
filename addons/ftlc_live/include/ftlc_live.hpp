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

// Keep one frame per program. The editor commits it only after finish() and exit 0.
class Frame {
public:
    explicit Frame(int argc = 0, char **argv = nullptr) : argc_(argc), argv_(argv) {
        std::puts("@ftlc 1");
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
        std::printf("@box %.9g %.9g %.9g %.9g %.9g %.9g %u %.9g %.9g\n",
                    center.x, center.y, center.z, size.x, size.y, size.z,
                    static_cast<unsigned>(rgb), yaw, glow);
        ++count_;
    }

    void sphere(Vec3 center, double radius, Color rgb, double glow = 0) {
        std::printf("@sphere %.9g %.9g %.9g %.9g %u %.9g\n",
                    center.x, center.y, center.z, radius, static_cast<unsigned>(rgb), glow);
        ++count_;
    }

    // A cylinder, truncated cone or beam between arbitrary 3D endpoints.
    void cylinder(Vec3 a, Vec3 b, double radius_a, double radius_b, Color rgb, double glow = 0) {
        std::printf("@cylinder %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %u %.9g\n",
                    a.x, a.y, a.z, b.x, b.y, b.z, radius_a, radius_b,
                    static_cast<unsigned>(rgb), glow);
        ++count_;
    }

    void line(Vec3 a, Vec3 b, double radius, Color rgb, double glow = 0) {
        cylinder(a, b, radius, radius, rgb, glow);
    }

    void triangle(Vec3 a, Vec3 b, Vec3 c, Color rgb, double glow = 0) {
        std::printf("@triangle %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %u %.9g\n",
                    a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z,
                    static_cast<unsigned>(rgb), glow);
        ++count_;
    }

    [[nodiscard]] int finish() const {
        std::printf("@end %u\n", count_);
        return std::fflush(stdout) == 0 ? 0 : 1;
    }

private:
    int argc_;
    char **argv_;
    unsigned count_{};
};

} // namespace ftlc
