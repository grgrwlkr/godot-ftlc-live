// MIT License. Private implementation of <ftlc_live.hpp>, protocol version 2.
#pragma once

#include <array>
#include <cmath>
#include <map>
#include <utility>
#include <vector>

namespace ftlc::detail {

using Word = std::uint32_t;
using Matrix = std::array<float, 12>;
constexpr Word max_shapes = 100000;
constexpr Word max_batches = 4096;
constexpr Word max_palette = 16;
constexpr double minimum_size = 0.00001;
constexpr double max_value = 100000.0;
enum class Kind : Word { box, sphere, cylinder, triangle };

inline Vec3 sub(Vec3 a, Vec3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline Vec3 scale(Vec3 a, double s) { return {a.x * s, a.y * s, a.z * s}; }
inline double dot(Vec3 a, Vec3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec3 cross(Vec3 a, Vec3 b) {
    return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}
inline bool valid(double x) { return x >= -max_value && x <= max_value; }
inline bool valid(Vec3 v) { return valid(v.x) && valid(v.y) && valid(v.z); }

struct Range {
    double low = 1e10, high = -1e10;
    void include(double p, double extent = 0) {
        if (p - extent < low) low = p - extent;
        if (p + extent > high) high = p + extent;
    }
    double center() const { return (low + high) * 0.5; }
    float size() const { return float(high - low); }
};

struct Transform {
    Vec3 x, y, z, origin;
    Matrix rows() const {
        return {float(x.x), float(y.x), float(z.x), float(origin.x),
                float(x.y), float(y.y), float(z.y), float(origin.y),
                float(x.z), float(y.z), float(z.z), float(origin.z)};
    }
};

// The first three axes give the transformed mesh AABB. The last two fit the
// actual silhouettes at the editor's reset pose (yaw 30°, pitch 24°).
struct Bounds {
    static constexpr Vec3 right{0.8660254037844386, 0, -0.5};
    static constexpr Vec3 up{-0.2033683215379001, 0.9135454576426009, -0.352244265553647};
    Range x, y, z, u, v;

    void include(Kind kind, const Transform &t, double bottom, double top) {
        axis(x, kind, t.origin.x, t.x.x, t.y.x, t.z.x, false, bottom, top);
        axis(y, kind, t.origin.y, t.x.y, t.y.y, t.z.y, false, bottom, top);
        axis(z, kind, t.origin.z, t.x.z, t.y.z, t.z.z, false, bottom, top);
        axis(u, kind, dot(t.origin, right), dot(t.x, right), dot(t.y, right), dot(t.z, right), true, bottom, top);
        axis(v, kind, dot(t.origin, up), dot(t.x, up), dot(t.y, up), dot(t.z, up), true, bottom, top);
    }

    static void axis(Range &r, Kind kind, double p, double a, double b, double c,
                     bool projected, double bottom, double top) {
        switch (kind) {
        case Kind::box:
            r.include(p, (std::abs(a) + std::abs(b) + std::abs(c)) * 0.5);
            break;
        case Kind::sphere:
            r.include(p, projected ? std::sqrt(a*a + b*b + c*c) : std::abs(a) + std::abs(b) + std::abs(c));
            break;
        case Kind::cylinder:
            if (projected) {
                const double width = std::sqrt(a*a + c*c);
                r.include(p - b * 0.5, width * bottom);
                r.include(p + b * 0.5, width * top);
            } else {
                r.include(p, std::abs(a) + std::abs(b) * 0.5 + std::abs(c));
            }
            break;
        case Kind::triangle:
            r.include(p);
            r.include(p + a);
            r.include(p + b);
            if (!projected) r.include(p + a + b);
            break;
        }
    }

    std::array<float, 11> encode() const {
        const Vec3 mid{x.center(), y.center(), z.center()};
        const double du = u.center() - dot(mid, right);
        const double dv = v.center() - dot(mid, up);
        return {float(x.low), float(y.low), float(z.low), x.size(), y.size(), z.size(),
                float(mid.x + right.x * du + up.x * dv), float(mid.y + up.y * dv),
                float(mid.z + right.z * du + up.z * dv), u.size(), v.size()};
    }
};

inline bool write_bytes(const void *data, std::size_t bytes) {
    return std::fwrite(data, 1, bytes, stdout) == bytes;
}

struct Batch {
    Color color = 0xffffff;
    std::vector<float> buffer;
    void append(const Matrix &m) {
        buffer.insert(buffer.end(), m.begin(), m.end());
    }
    void tint(Color rgb) {
        buffer.push_back(float(rgb >> 16) / 255.f);
        buffer.push_back(float((rgb >> 8) & 255) / 255.f);
        buffer.push_back(float(rgb & 255) / 255.f);
        buffer.push_back(1.f);
    }
};

// Share a mesh and emission setting. Small palettes save 16 bytes per item.
// Switch only once if a growing palette would cause too many draw calls.
struct Family {
    Kind kind;
    float glow, bottom, top;
    bool tinted = false;
    std::vector<Batch> batches;

    void append(const Matrix &matrix, Color rgb) {
        if (!tinted) {
            for (auto &batch : batches) {
                if (batch.color == rgb) {
                    batch.append(matrix);
                    return;
                }
            }
            if (batches.size() < max_palette) {
                batches.push_back({rgb, {}});
                batches.back().append(matrix);
                return;
            }
            Batch combined;
            for (const auto &batch : batches) {
                for (std::size_t i = 0; i < batch.buffer.size(); i += 12) {
                    const float *row = batch.buffer.data() + i;
                    combined.buffer.insert(combined.buffer.end(), row, row + 12);
                    combined.tint(batch.color);
                }
            }
            batches.clear();
            batches.push_back(std::move(combined));
            tinted = true;
        }
        batches.front().append(matrix);
        batches.front().tint(rgb);
    }

    bool write() const {
        const Word stride = tinted ? 16 : 12;
        for (const auto &batch : batches) {
            const Word fields[]{Word(kind), stride, Word(batch.buffer.size() / stride), batch.color};
            const float material[]{glow, bottom, top};
            if (!write_bytes(fields, sizeof(fields)) || !write_bytes(material, sizeof(material)) ||
                !write_bytes(batch.buffer.data(), batch.buffer.size() * sizeof(float))) return false;
        }
        return true;
    }
};

class Snapshot {
public:
    void box(Vec3 p, Vec3 size, Color color, double yaw, double glow) {
        if (!valid(p) || !valid(size) || !valid(yaw) || size.x <= minimum_size ||
            size.y <= minimum_size || size.z <= minimum_size) return fail("invalid box");
        const auto angle = yaw * (3.141592653589793 / 180);
        const auto s = std::sin(angle), c = std::cos(angle);
        add(Kind::box, {{size.x*c, 0, -size.x*s}, {0, size.y, 0}, {size.z*s, 0, size.z*c}, p}, color, glow);
    }

    void sphere(Vec3 p, double radius, Color color, double glow) {
        if (!valid(p) || !valid(radius) || radius <= minimum_size) return fail("invalid sphere");
        add(Kind::sphere, {{radius, 0, 0}, {0, radius, 0}, {0, 0, radius}, p}, color, glow);
    }

    void cylinder(Vec3 a, Vec3 b, double ra, double rb, Color color, double glow) {
        const auto axis = sub(b, a);
        const auto radius = ra > rb ? ra : rb;
        if (!valid(a) || !valid(b) || !valid(ra) || !valid(rb) || ra < 0 || rb < 0 ||
            radius <= minimum_size || dot(axis, axis) <= 1e-10) return fail("invalid cylinder");
        const auto direction = scale(axis, 1.0 / std::sqrt(dot(axis, axis)));
        const double x = direction.x, y = direction.y, z = direction.z;
        // Shortest rotation from +Y, including an exactly downward beam.
        const double radial = x*x + z*z;
        Vec3 right{-1, 0, 0}, back{0, 0, 1};
        if (y >= 0 || radial > 0) {
            const double k = y >= 0 ? 1.0 / (1.0 + y) : (1.0 - y) / radial;
            right = {1 - x*x*k, -x, -x*z*k};
            back = {-x*z*k, -z, 1 - z*z*k};
        }
        const Vec3 mid{(a.x+b.x)*0.5, (a.y+b.y)*0.5, (a.z+b.z)*0.5};
        add(Kind::cylinder, {scale(right, radius), axis, scale(back, radius), mid},
            color, glow, float(ra / radius), float(rb / radius));
    }

    void triangle(Vec3 a, Vec3 b, Vec3 c, Color color, double glow) {
        const auto x = sub(b, a), y = sub(c, a), normal = cross(x, y);
        const double length2 = dot(normal, normal);
        if (!valid(a) || !valid(b) || !valid(c) || length2 <= 1e-14) return fail("invalid triangle");
        add(Kind::triangle, {x, y, scale(normal, 1.0 / std::sqrt(length2)), a}, color, glow);
    }

    int finish(bool live, Word sequence) const {
        static_assert(sizeof(float) == 4 && sizeof(Word) == 4);
        if (error_) return 1;
        Word groups = 0, bytes = 68 + 4; // header, bounds and END2
        for (const auto &family : families_) {
            groups += Word(family.batches.size());
            for (const auto &batch : family.batches) bytes += 28 + Word(batch.buffer.size()) * 4;
        }
        if (groups > max_batches) {
            std::fputs("FTLC Live: more than 4096 batches\n", stderr);
            return 1;
        }
        const Word header[]{0x324c5446, bytes, count_, groups, live ? 1u : 0u, sequence};
        const auto envelope = count_ ? bounds_.encode() : std::array<float, 11>{};
        if (std::putchar(0) == EOF || !write_bytes(header, sizeof(header)) ||
            !write_bytes(envelope.data(), 44)) return 1;
        for (const auto &family : families_) if (!family.write()) return 1;
        return write_bytes("END2", 4) && std::fflush(stdout) == 0 ? 0 : 1;
    }

private:
    std::map<std::array<float, 4>, std::size_t> index_;
    std::vector<Family> families_;
    Bounds bounds_;
    Word count_ = 0;
    bool error_ = false;

    void fail(const char *message) {
        if (!error_) std::fprintf(stderr, "FTLC Live: %s (shape %u)\n", message, unsigned(count_ + 1));
        error_ = true;
    }
    void add(Kind kind, const Transform &t, Color rgb, double glow, float bottom = 1, float top = 1) {
        if (error_) return;
        if (count_ >= max_shapes) return fail("more than 100000 shapes");
        if (rgb > 0xffffff || !(glow >= 0 && glow <= 16)) return fail("invalid color or glow");
        const std::array<float, 4> key{float(kind), float(glow), bottom, top};
        const auto slot = index_.emplace(key, families_.size());
        if (slot.second) {
            if (families_.size() >= max_batches) return fail("more than 4096 mesh/material combinations");
            families_.push_back({kind, float(glow), bottom, top, false, {}});
        }
        families_[slot.first->second].append(t.rows(), rgb);
        bounds_.include(kind, t, bottom, top);
        ++count_;
    }
};

} // namespace ftlc::detail
