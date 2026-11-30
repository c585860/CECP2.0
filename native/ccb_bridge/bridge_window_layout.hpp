#pragma once

namespace ccb_bridge {

// Distances from the frame to content, measured in terminal columns and rows.
inline constexpr int window_pad_x = 2;
inline constexpr int window_pad_y = 1;

struct WindowPadding {
    int x;
    int y;
};
inline constexpr WindowPadding standard_padding{window_pad_x, window_pad_y};
inline constexpr WindowPadding short_dialog_padding{1, 1};
inline constexpr WindowPadding short_menu_padding{1, 0};

// Per root, in terminal cells. Restoring standard padding removes the override.
void set_window_padding(const void *window, WindowPadding padding);
WindowPadding get_window_padding(const void *window);

} // namespace ccb_bridge
