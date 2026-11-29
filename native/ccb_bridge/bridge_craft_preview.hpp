#pragma once

#include <cstdint>
#include <string>
#include <tuple>

namespace ccb_bridge {

// Only the CCB worker writes the staging record. The published copy is protected by snap_mtx.
struct CraftPreviewStaging {
    bool valid = false;
    uint32_t owner_window = 0;
    int x = 0, y = 0, w = 0, h = 0;
    int clip_x = 0, clip_y = 0, clip_w = 0, clip_h = 0;
    uint32_t fallback_cp = '?';
    uint32_t fallback_fg = 0;
    std::string item_id;
    std::string variant;

    auto visible_fields() const {
        return std::tie(x, y, w, h, clip_x, clip_y, clip_w, clip_h, fallback_cp,
                        fallback_fg, item_id, variant);
    }
};

inline CraftPreviewStaging craft_preview_staging;

uint32_t front_imgui_root();

inline void clear_craft_preview(uint32_t owner_window = 0) {
    craft_preview_staging.valid = false;
    craft_preview_staging.owner_window = owner_window;
}

inline bool craft_preview_matches(const CraftPreviewStaging &a, const CraftPreviewStaging &b) {
    return a.valid == b.valid && (!a.valid || a.visible_fields() == b.visible_fields());
}

} // namespace ccb_bridge
