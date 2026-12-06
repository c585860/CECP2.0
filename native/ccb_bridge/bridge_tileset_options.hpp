#pragma once

#include <string>

namespace ccb_bridge {

// Unhides CCB's native USE_TILES and TILES options under Settings -> Graphics
// and discovers all tilesets in gfx/ and user_gfx/ at runtime (zero recompilation).
void enable_native_tileset_options();

struct TilesetConfig {
    bool use_tiles = true;
    std::string name;
    std::string dir;
    std::string json_file = "tile_config.json";
};
// Publish on the CCB thread when options change. Renderers read the last published copy.
void refresh_active_tileset_config();
TilesetConfig get_active_tileset_config();

// Builds/returns cached "id=looks_like\n" table across all CCB terrains, furniture,
// items, monsters, fields, and vehicle parts for 100% authentic tileset fallback.
const std::string &get_looks_like_table();

} // namespace ccb_bridge
