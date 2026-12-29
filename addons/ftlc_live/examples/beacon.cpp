// Edit the two FTLC_LIVE values in draw_beacon() and save to update the model.
#include <ftlc_live.hpp>
#include <cmath>
#include <initializer_list>

namespace {
using ftlc::Frame;
using ftlc::Vec3;
constexpr double tau = 6.283185307179586;
constexpr ftlc::Color cream = 0xffefd2;
constexpr ftlc::Color iron = 0x23394b;
constexpr ftlc::Color stone = 0x586781;
constexpr ftlc::Color gold = 0xffba50;

void pine(Frame &f, double x, double z, double h) {
    f.line({x, 0.50, z}, {x, 0.50 + h * 0.6, z}, 0.05 * h, 0x794d38);
    for (int i = 0; i < 3; ++i) {
        const auto y = 0.50 + h * (0.19 + 0.22 * i);
        f.cylinder({x, y, z}, {x, y + h * 0.50, z}, h * (0.29 - i * 0.047), 0,
                   i == 0 ? 0x155555 : (i == 1 ? 0x247569 : 0x41967b));
    }
}

void lighthouse(Frame &f, double h, ftlc::Color stripe) {
    constexpr double x = -0.64;
    constexpr double z = -0.68;
    constexpr double base = 0.77;
    const auto top = base + h;
    const auto ring = [&](double lo, double hi, double r1, double r2, ftlc::Color color) {
        f.cylinder({x, lo, z}, {x, hi, z}, r1, r2, color);
    };
    ring(0.50, base, 1.13, 1.05, stone);
    for (int i = 0; i < 5; ++i) {
        ring(base + h * i / 5, base + h * (i + 1) / 5, 0.93 - 0.067 * i,
             0.93 - 0.067 * (i + 1), i % 2 == 0 ? cream : stripe);
    }
    f.box({x, base + 0.49, z + 0.905}, {0.46, 0.98, 0.11}, iron);
    f.box({x, base + 1.04, z + 0.95}, {0.62, 0.10, 0.36}, stripe);
    for (int i = 1; i <= 4; ++i) {
        const auto a = i % 2 ? 0.93 : -0.14;
        const auto r = 0.93 - 0.067 * i;
        f.box({x + r * std::sin(a), base + h * i / 5, z + r * std::cos(a)},
              {0.215, 0.33, 0.09}, iron, a * 360.0 / tau);
    }
    ring(top, top + 0.2, 0.70, 0.99, iron);
    ring(top + 0.2, top + 0.28, 1.00, 1.00, cream);
    f.cylinder({x, top + 0.28, z}, {x, top + 1.13, z}, 0.52, 0.52, gold, 1.45);
    for (int i = 0; i < 12; ++i) {
        const auto a = tau * i / 12;
        const auto b = tau * (i + 1) / 12;
        const auto p = [&](double angle, double r, double y) -> Vec3 {
            return {x + r * std::sin(angle), top + y, z + r * std::cos(angle)};
        };
        f.line(p(a, 0.92, 0.24), p(a, 0.92, 0.60), 0.022, iron);
        f.line(p(a, 0.92, 0.60), p(b, 0.92, 0.60), 0.023, iron);
        if (i % 2 == 0) f.line(p(a, 0.54, 0.28), p(a, 0.54, 1.14), 0.036, iron);
    }
    ring(top + 1.12, top + 1.23, 0.75, 0.76, iron);
    ring(top + 1.23, top + 1.75, 0.78, 0.08, stripe);
    ring(top + 1.75, top + 2.17, 0.033, 0.033, iron);
    f.sphere({x, top + 2.17, z}, 0.082, gold, 0.75);
}

void cottage(Frame &f, ftlc::Color stripe) {
    f.box({1.45, 1.05, 0.48}, {1.46, 1.0, 1.25}, cream);
    for (const auto side : {-1.0, 1.0}) {
        const auto z = 0.48 + side * 0.81;
        const Vec3 a{0.58, 1.52, z}, b{2.32, 1.52, z};
        const Vec3 c{0.58, 2.12, 0.48}, d{2.32, 2.12, 0.48};
        f.triangle(a, b, c, stripe);
        f.triangle(c, b, d, stripe);
        const auto x = 1.45 + side * 0.73;
        f.triangle({x, 1.53, -0.15}, {x, 1.53, 1.11}, {x, 2.11, 0.48}, cream);
    }
    f.box({1.85, 1.98, 0.19}, {0.24, 0.75, 0.24}, iron);
    f.box({1.11, 0.93, 1.12}, {0.37, 0.77, 0.06}, iron);
    f.box({1.81, 1.09, 1.12}, {0.48, 0.43, 0.06}, gold, 0, 0.5);
    f.box({1.81, 1.09, 1.16}, {0.045, 0.46, 0.04}, iron);
}

void island(Frame &f, double tide, int trees) {
    f.cylinder({0, -0.84, 0}, {0, -0.51, 0}, 5.00, 5.20, 0x133954);
    f.cylinder({0, -0.51, 0}, {0, tide, 0}, 5.20, 5.20, 0x209695);
    f.cylinder({0, -0.42, 0}, {0, 0.44, 0}, 3.46, 2.97, stone);
    f.cylinder({0, 0.44, 0}, {0, 0.56, 0}, 3.00, 2.92, 0x80aa68);
    for (int i = 0; i < 34; ++i) {
        const auto a = i * tau / 34;
        const auto r = 3.05 + 0.15 * std::cos(5 * a);
        const auto x = r * std::cos(a), z = r * std::sin(a);
        f.cylinder({x, -0.32, z}, {x, 0.23 + 0.16 * std::sin(7 * a), z},
                   0.51, 0.36, i % 3 == 0 ? 0x758598 : 0x465674);
    }
    for (int i = 0; i < trees; ++i) {
        const auto angle = 1.68 + 3.97 * i / trees;
        const auto radius = i % 2 == 0 ? 2.57 : 2.11;
        pine(f, radius * std::cos(angle), radius * std::sin(angle), 1.25 + 0.58 * std::cos(3.7 * i));
    }
    for (int i = 0; i < 22; ++i) {
        const auto angle = i * tau / 22;
        const auto r = 4.20 + 0.44 * std::sin(5.0 * angle);
        f.box({r * std::cos(angle), tide + 0.012, r * std::sin(angle)},
              {0.29 + 0.11 * (i % 4), 0.025, 0.046}, 0x8fe3d4, 15);
    }
    for (int i = 0; i < 14; ++i) {
        const auto z = 1.64 + 0.204 * i;
        f.box({0.62, 0.62, z}, {1.05, 0.12, 0.184}, i % 2 == 0 ? 0xbd774c : 0xcf875c);
        if (i % 4 == 1) {
            for (double x : {0.14, 1.10}) {
                f.line({x, -0.36, z}, {x, 0.85, z}, 0.064, 0x704c42);
            }
        }
    }
}
} // namespace

void draw_beacon(Frame &frame) {
    const auto tower_height = FTLC_LIVE(frame, TowerHeight, 4.6);
    const ftlc::Color stripe = FTLC_LIVE(frame, Stripe, 0xe64b38);
    const auto height = tower_height * frame.slider("Tower_scale", 1.0, 0.45, 1.55, 0.05);
    const auto tide = frame.slider("Tide", 0.0, -0.30, 0.18, 0.02);
    const auto trees = static_cast<int>(frame.slider("Pines", 11, 0, 18, 1));
    island(frame, tide, trees);
    lighthouse(frame, height, stripe);
    cottage(frame, stripe);
    std::printf("Beacon  /  %.2f m  /  %d pines\n", height, trees);
}

int main(int argc, char **argv) {
    return ftlc::serve(argc, argv, draw_beacon);
}
