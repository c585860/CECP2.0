#pragma once

#include <cstdint>

namespace ccb_bridge {

struct BridgeState;

// These hooks are called only on the CCB UI thread. Scope identity is local to
// the engine; the frame protocol publishes opaque numeric IDs instead.
class ModalScope {
    const void *owner_;
public:
    explicit ModalScope(const void *owner);
    ~ModalScope();
    ModalScope(const ModalScope &) = delete;
    ModalScope &operator=(const ModalScope &) = delete;
};

void identify_window(const void *owner);
void register_window_adaptor(const void *adaptor);
void forget_window_adaptor(const void *adaptor);
void begin_window_pass();
int submitted_window_count();
void record_window_adaptor(const void *adaptor, bool imgui, bool debug_dialog,
                           int x, int y, int w, int h, int first_submission);

// Only the completed ImTui draw captures fresh pixels. Curses-only updates
// and input polling can publish again using the last completed layers.
void capture_window_layers(const BridgeState &st);
void composite_window_layers(BridgeState &st);
uint32_t front_imgui_root();
void reset_window_layers();

} // namespace ccb_bridge
