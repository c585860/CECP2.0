#pragma once

#include "output.h"

namespace ccb_bridge {

void show_scrollable_text(const std::function<catacurses::window()> &init_window,
                          const std::string &title, const std::string &text,
                          input_context &context, nc_color border);

} // namespace ccb_bridge
