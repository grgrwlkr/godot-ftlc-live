// MIT License. Named literals for native previews and running games.
#pragma once

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

// FTLC emits notes only for macros reached by the preprocessor. Keep the
// actual literal out of the executable, while checking its type in C++.
// Without the editor, use the literal as an ordinary C++ expression.
#if defined(FTLC_LIVE_VALUES) && !defined(FTLC_LIVE_TEXT) && \
    (defined(FTLC_LIVE_BINARY) || defined(FTLC_LIVE_STEPS))
#include <type_traits>
#define FTLC_DETAIL_NOTE(x) _Pragma(#x)
#define FTLC_LIVE(frame, key, literal) \
    FTLC_DETAIL_NOTE(message("FTLC-Live/value/1 " #key " " #literal)) \
    (frame).source_value<decltype(literal)>("@" #key)
#else
#define FTLC_LIVE(frame, key, literal) (literal)
#endif

namespace ftlc {

class Values {
public:
    explicit Values(int argc, char **argv) : argc_(argv ? argc : 0), argv_(argv) {}

#if defined(FTLC_LIVE_VALUES) && !defined(FTLC_LIVE_TEXT) && \
    (defined(FTLC_LIVE_BINARY) || defined(FTLC_LIVE_STEPS))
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
        std::fprintf(stderr, "FTLC Live: missing or invalid value %s. Pass argc and argv to Frame or Values.\n", key);
        std::exit(1);
    }
#endif

protected:
    int argc_;
    char **argv_;
};

} // namespace ftlc
