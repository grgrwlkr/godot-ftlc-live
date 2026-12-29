// Echo only after the SDK has assembled and validated a complete request.
#include <ftlc_tick.hpp>

int main() {
    return ftlc::run_steps([](const char *input, char *out, int capacity) {
        if (std::strcmp(input, "reject") == 0) {
            std::fputs("Rejected fixture input.\n", stderr);
            return -1;
        }
        return std::snprintf(out, capacity, "%s", input);
    });
}
