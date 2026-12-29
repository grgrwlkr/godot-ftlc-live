#include <ftlc_live.hpp>

int main(int argc, char **argv) {
    ftlc::Frame frame(argc, argv);
    const auto height = frame.slider("Height", 2.0, 0.5, 5.0);
    frame.box({0, height / 2, 0}, {2, height, 2}, 0x387fc9);
    frame.sphere({0, height + 0.5, 0}, 0.5, 0xff9838);
    return frame.finish();
}
