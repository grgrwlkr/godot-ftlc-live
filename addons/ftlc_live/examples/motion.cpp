// Called by the running demo, not the geometry preview tab.
#include <cmath>
#include <cstdlib>
#include <ftlc_tick.hpp>

int main(int argc, char **argv) {
    [[maybe_unused]] const ftlc::Values inputs(argc, argv);
    const auto speed = FTLC_LIVE(inputs, Speed, 2.0);
    return ftlc::run_steps([speed](const char *input, char *out, int capacity) {
        char *rest = nullptr;
        const auto position = std::strtod(input, &rest);
        if (rest == input || *rest != ' ') return -1;
        const auto *delta = rest + 1;
        const auto seconds = std::strtod(delta, &rest);
        const auto next = position + speed * seconds;
        if (rest == delta || *rest || !std::isfinite(next)) return -1;
        return std::snprintf(out, capacity, "%.12g", next);
    });
}
