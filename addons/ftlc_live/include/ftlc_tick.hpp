// MIT License. Stateless steps for a running game. No editor dependencies.
#pragma once

#include <cstdio>
#include <cstring>
#include <type_traits>

#include "ftlc_values.hpp"

namespace ftlc {

// Return the number of output bytes, as for snprintf, or a negative error.
// The caller owns all state. A replacement build receives a test input first.
template <class Step>
[[nodiscard]] inline int run_steps(Step step) {
    if constexpr (std::is_pointer_v<Step>) {
        if (!step) return 1;
    }
#ifdef FTLC_LIVE_BINARY
    // The editor preview and a running game's step channel are separate.
    std::puts("This program handles game steps. Press Play (F5) in the host project.");
    return 0;
#else
    char input[4097];
    char output[32769];
    unsigned sequence = 0;
    while (std::fgets(input, sizeof(input), stdin)) {
        char *end = std::strchr(input, '\n');
        if (!end || std::strchr(input, '\r')) return 1;
        *end = '\0';
        char prefix[24];
        const int offset = std::snprintf(prefix, sizeof(prefix), "%u ", sequence);
        if (offset <= 0 || std::strncmp(input, prefix, offset) || !input[offset]) return 1;
        const int count = step(input + offset, output, sizeof(output));
        if (count <= 0 || count >= static_cast<int>(sizeof(output))) return 1;
        for (int i = 0; i < count; ++i) {
            if (!output[i] || output[i] == '\r' || output[i] == '\n') return 1;
        }
        if (std::fputs(prefix, stdout) < 0 ||
            std::fwrite(output, 1, count, stdout) != static_cast<unsigned>(count) ||
            std::fputc('\n', stdout) == EOF || std::fflush(stdout))
            return 1;
        ++sequence;
    }
    return std::feof(stdin) ? 0 : 1;
#endif
}

} // namespace ftlc
