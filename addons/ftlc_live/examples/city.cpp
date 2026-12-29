// Try 1,000, 10,000 and 100,000 instances. Cross 16 colors to switch
// between shared materials and a single per-instance color buffer.
#include <ftlc_live.hpp>
#include <cmath>
#include <cstdio>

namespace {
constexpr ftlc::Color palette[]{0x157677, 0x299a90, 0xf1b361, 0xe4664c,
                                0xf7dbaa, 0x486597, 0x7b9fc2, 0x365977};

void city(ftlc::Frame &frame) {
    const int default_count = FTLC_LIVE(frame, BuildingCount, 10000);
    const int default_colors = FTLC_LIVE(frame, PaletteSize, 8);
    const double default_scale = FTLC_LIVE(frame, Scale, 1.0);
    const double default_glow = FTLC_LIVE(frame, Emission, 0.0);
    const auto count = int(frame.slider("Objects", default_count, 1000, 100000, 1000));
    const auto colors = int(frame.slider("Colors", default_colors, 1, 1024, 1));
    const auto scale = frame.slider("Height", default_scale, 0.25, 3.0, 0.05);
    const auto glow = frame.slider("Glow", default_glow, 0, 2, 0.05);
    const int width = int(std::sqrt(1.6 * count) / 5) * 5;
    const int depth = (count + width - 1) / width;
    for (int i = 0; i < count; ++i) {
        const auto hash = unsigned(i) * 2654435761u;
        const double h = (1.0 + ((hash >> 13u) % 40u) * 0.25 + (i % 4) * 0.125) * scale;
        const int shade = i % colors;
        const auto rgb = shade < 8 ? palette[shade] : ftlc::Color(0x300000 + shade * 1229);
        const double x = (i % width) * 2 - width + 1;
        const double z = (i / width) * 2 - depth + 1;
        frame.box({x, h / 2, z}, {1.5, h, 1.5}, rgb, 0, glow);
    }
    std::printf("%d buildings  /  %d colors  /  %.2fx\n", count, colors, scale);
}
} // namespace

int main(int argc, char **argv) {
    return ftlc::serve(argc, argv, city);
}
