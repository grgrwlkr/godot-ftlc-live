// A deterministic producer shared by FTLC, sanitizer and Godot tests.
#include <ftlc_live.hpp>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace {
void shapes(ftlc::Frame &f) {
    f.box({1, 2, 3}, {2, 3, 4}, 0xcf2431, 37, 1.5);
    f.sphere({0, 0, 2}, 1.25, 0x223355);
    f.cylinder({-2, -4, 3}, {4, 0, 1}, 1.5, 0.75, 0x886644);
    f.line({3, 2, -1}, {3, -2, -1}, 0.25, 0x113355);
    f.cylinder({0, 1, 0}, {0, 3, 0}, 0, 1, 0x996644);
    f.triangle({-1, 2, 3}, {3, 2, 2}, {1, 4, 5}, 0x12ff56);
    std::puts("snapshot");
    (void)f.slider("Height", 1, 0, 2);
}
} // namespace

int main(int argc, char **argv) {
    if (argc == 1) return ftlc::serve(argc, argv, shapes);
    ftlc::Frame f(argc, argv);
    const char *scenario = argv[1];
    if (!std::strcmp(scenario, "mixed")) {
        shapes(f);
    } else if (!std::strcmp(scenario, "flat")) {
        f.triangle({0, 0, 0}, {1, 1, 1}, {2, 2, 2}, 0);
    } else if (!std::strcmp(scenario, "nan")) {
        f.sphere({0, NAN, 0}, 1, 0);
    } else if (!std::strcmp(scenario, "infinite")) {
        f.line({0, 1, 0}, {0, 0, 0}, INFINITY, 0);
    } else if (!std::strcmp(scenario, "zero")) {
        f.box({0, 0, 0}, {1, 0, 1}, 0);
    } else if (!std::strcmp(scenario, "range")) {
        f.sphere({100001, 0, 0}, 1, 0);
    } else if (!std::strcmp(scenario, "groups")) {
        for (int i = 0; i < 4097; ++i)
            f.cylinder({0, 0, 0}, {0, 1, 0}, 1, i / 5000.0, 0);
    } else {
        const int count = std::atoi(scenario);
        const int colors = argc > 2 ? std::atoi(argv[2]) : 8;
        if (count < 0 || colors <= 0) return 2;
        for (int i = 0; i < count; ++i)
            f.box({double(i % 400), 1, double(i / 400)}, {1, 2, 1},
                  static_cast<ftlc::Color>(0xab0000 + i % colors));
    }
    return f.finish();
}
