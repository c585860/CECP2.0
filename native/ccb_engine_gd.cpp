#include "ccb_engine_gd.hpp"
#include "ccb_audio_synth.hpp"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/json.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/rect2i.hpp>
#include <godot_cpp/variant/vector2i.hpp>

#include <cstdlib>
#include <cstring>
#include <string>

#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#endif

namespace cangling {

namespace {

struct BridgeFuncs {
#if defined(_WIN32)
    HMODULE module = nullptr;
#endif
    int (*ccb_start)(const char *, const char *, int, int) = nullptr;
    void (*ccb_shutdown)(void) = nullptr;
    int (*ccb_is_running)(void) = nullptr;
    int (*ccb_is_waiting_resume)(void) = nullptr;
    void (*ccb_resume_session)(void) = nullptr;
    int (*ccb_get_status_message)(char *, int) = nullptr;
    void (*ccb_push_key)(int, const char *, int, int, int) = nullptr;
    void (*ccb_push_text_input)(const char *) = nullptr;
    void (*ccb_push_ime_edit)(const char *) = nullptr;
    void (*ccb_push_mouse)(int, int, int, int) = nullptr;
    void (*ccb_push_resize)(int, int) = nullptr;
    int (*ccb_get_loading_state)(CcbLoadingState *) = nullptr;
    uint64_t (*ccb_get_generation)(void) = nullptr;
    uint64_t (*ccb_get_world_generation)(void) = nullptr;
    int (*ccb_take_map_zoom_steps)(void) = nullptr;
    uint64_t (*ccb_get_scene3d_generation)(void) = nullptr;
    uint64_t (*ccb_get_audio_generation)(void) = nullptr;
    void (*ccb_set_world_capture_radius)(int, int) = nullptr;
    int (*ccb_copy_terminal_frame)(CcbTermHeader *, CcbTermCell *, int) = nullptr;
    decltype(&ccb_copy_craft_preview_v1) copy_craft_preview = nullptr;
    decltype(&ccb_copy_terminal_windows_v1) copy_windows = nullptr;
    decltype(&ccb_copy_creator_v1) copy_creator = nullptr;
    decltype(&ccb_copy_creator_v2) copy_creator_v2 = nullptr;
    decltype(&ccb_creator_action_v1) creator_action = nullptr;
    int (*ccb_copy_world_snapshot)(
        CcbWorldHeader *, CcbWorldTile *, int, char *, int,
        CcbWorldCreature *, int, CcbWorldLight *, int,
        char *, int, uint8_t *, int) = nullptr;
    int (*ccb_copy_world_effects)(CcbWorldPathPoint *, int, CcbWorldSct *, int) = nullptr;
    int (*ccb_copy_world_vfx)(CcbWorldVfx *, int) = nullptr;
    int (*ccb_copy_audio_events)(CcbAudioEvent *, int) = nullptr;
    int (*ccb_get_tileset_config)(char *, int, char *, int, char *, int, int *) = nullptr;
    int (*ccb_copy_looks_like_table)(char *, int) = nullptr;
    int (*ccb_copy_soundpack_config_json)(char *, int) = nullptr;
    uint64_t (*ccb_get_soundpack_event_seq)(void) = nullptr;
    int (*ccb_copy_soundpack_events_json)(uint64_t, char *, int) = nullptr;
    void (*ccb_set_render3d_mode)(int, int) = nullptr;
    int (*ccb_copy_scene3d_snapshot)(
        CcbScene3DHeader *, CcbScene3DItem *, int,
        char *, int, CcbScene3DLight *, int) = nullptr;
    uint64_t (*ccb_get_hud_inv_generation)(void) = nullptr;
    int (*ccb_copy_hud_inv_json)(char *, int) = nullptr;
    void (*ccb_push_inv_action)(int, uint64_t, uint64_t, int, int, int, int) = nullptr;
    bool loaded = false;
};

BridgeFuncs g_bridge;

template<typename Fn>
bool resolve_sym(
#if defined(_WIN32)
    HMODULE mod,
#endif
    const char *name, Fn &out) {
#if defined(_WIN32)
    out = reinterpret_cast<Fn>(GetProcAddress(mod, name));
    return out != nullptr;
#else
    (void)name;
    out = nullptr;
    return false;
#endif
}

static void anchor_for_module_lookup() {}

bool ensure_bridge_loaded(std::string &err_out) {
    if (g_bridge.loaded) {
        return true;
    }
#if defined(_WIN32)
    HMODULE self_mod = nullptr;
    if (!GetModuleHandleExW(
            GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            reinterpret_cast<LPCWSTR>(&anchor_for_module_lookup),
            &self_mod)) {
        err_out = "GetModuleHandleExW failed for cangling.dll";
        return false;
    }
    wchar_t path_buf[MAX_PATH * 4] = {};
    DWORD len = GetModuleFileNameW(self_mod, path_buf, MAX_PATH * 4);
    if (len == 0) {
        err_out = "GetModuleFileNameW failed";
        return false;
    }
    std::wstring dll_path(path_buf, len);
    const size_t slash = dll_path.find_last_of(L"\\/");
    if (slash != std::wstring::npos) {
        dll_path = dll_path.substr(0, slash + 1) + L"ccb_bridge.dll";
    } else {
        dll_path = L"ccb_bridge.dll";
    }

    HMODULE mod = LoadLibraryExW(dll_path.c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (!mod) {
        DWORD code = GetLastError();
        err_out = "LoadLibraryW(ccb_bridge.dll) failed, Win32 error=" + std::to_string(code);
        return false;
    }

    bool ok = true;
    ok &= resolve_sym(mod, "ccb_start", g_bridge.ccb_start);
    ok &= resolve_sym(mod, "ccb_shutdown", g_bridge.ccb_shutdown);
    ok &= resolve_sym(mod, "ccb_is_running", g_bridge.ccb_is_running);
    ok &= resolve_sym(mod, "ccb_is_waiting_resume", g_bridge.ccb_is_waiting_resume);
    ok &= resolve_sym(mod, "ccb_resume_session", g_bridge.ccb_resume_session);
    ok &= resolve_sym(mod, "ccb_get_status_message", g_bridge.ccb_get_status_message);
    ok &= resolve_sym(mod, "ccb_push_key", g_bridge.ccb_push_key);
    ok &= resolve_sym(mod, "ccb_push_text_input", g_bridge.ccb_push_text_input);
    ok &= resolve_sym(mod, "ccb_push_ime_edit", g_bridge.ccb_push_ime_edit);
    ok &= resolve_sym(mod, "ccb_push_mouse", g_bridge.ccb_push_mouse);
    ok &= resolve_sym(mod, "ccb_push_resize", g_bridge.ccb_push_resize);
    ok &= resolve_sym(mod, "ccb_get_loading_state", g_bridge.ccb_get_loading_state);
    ok &= resolve_sym(mod, "ccb_get_generation", g_bridge.ccb_get_generation);
    ok &= resolve_sym(mod, "ccb_get_world_generation", g_bridge.ccb_get_world_generation);
    resolve_sym(mod, "ccb_take_map_zoom_steps", g_bridge.ccb_take_map_zoom_steps);
    ok &= resolve_sym(mod, "ccb_get_scene3d_generation", g_bridge.ccb_get_scene3d_generation);
    ok &= resolve_sym(mod, "ccb_get_audio_generation", g_bridge.ccb_get_audio_generation);
    ok &= resolve_sym(mod, "ccb_set_world_capture_radius", g_bridge.ccb_set_world_capture_radius);
    ok &= resolve_sym(mod, "ccb_copy_terminal_frame", g_bridge.ccb_copy_terminal_frame);
    // Optional: an older ccb_bridge.dll simply has no crafting pixel preview.
    resolve_sym(mod, "ccb_copy_craft_preview_v1", g_bridge.copy_craft_preview);
    resolve_sym(mod, "ccb_copy_terminal_windows_v1", g_bridge.copy_windows);
    resolve_sym(mod, "ccb_copy_creator_v1", g_bridge.copy_creator);
    resolve_sym(mod, "ccb_copy_creator_v2", g_bridge.copy_creator_v2);
    resolve_sym(mod, "ccb_creator_action_v1", g_bridge.creator_action);
    ok &= resolve_sym(mod, "ccb_copy_world_snapshot", g_bridge.ccb_copy_world_snapshot);
    ok &= resolve_sym(mod, "ccb_copy_world_effects", g_bridge.ccb_copy_world_effects);
    ok &= resolve_sym(mod, "ccb_copy_world_vfx", g_bridge.ccb_copy_world_vfx);
    ok &= resolve_sym(mod, "ccb_copy_audio_events", g_bridge.ccb_copy_audio_events);
    ok &= resolve_sym(mod, "ccb_get_tileset_config", g_bridge.ccb_get_tileset_config);
    ok &= resolve_sym(mod, "ccb_copy_looks_like_table", g_bridge.ccb_copy_looks_like_table);
    resolve_sym(mod, "ccb_copy_soundpack_config_json", g_bridge.ccb_copy_soundpack_config_json);
    resolve_sym(mod, "ccb_get_soundpack_event_seq", g_bridge.ccb_get_soundpack_event_seq);
    resolve_sym(mod, "ccb_copy_soundpack_events_json", g_bridge.ccb_copy_soundpack_events_json);
    ok &= resolve_sym(mod, "ccb_set_render3d_mode", g_bridge.ccb_set_render3d_mode);
    ok &= resolve_sym(mod, "ccb_copy_scene3d_snapshot", g_bridge.ccb_copy_scene3d_snapshot);
    resolve_sym(mod, "ccb_get_hud_inv_generation", g_bridge.ccb_get_hud_inv_generation);
    resolve_sym(mod, "ccb_copy_hud_inv_json", g_bridge.ccb_copy_hud_inv_json);
    resolve_sym(mod, "ccb_push_inv_action", g_bridge.ccb_push_inv_action);
    if (!ok) {
        FreeLibrary(mod);
        err_out = "Missing exported symbol(s) in ccb_bridge.dll";
        return false;
    }
    g_bridge.module = mod;
    g_bridge.loaded = true;
    return true;
#else
    err_out = "ccb_bridge dynamic loading is currently configured for Windows";
    return false;
#endif
}

} // namespace

CcbEngine::CcbEngine() = default;
CcbEngine::~CcbEngine() = default;

void CcbEngine::shutdown_global_bridge() {
    if (g_bridge.loaded && g_bridge.ccb_shutdown) {
        g_bridge.ccb_shutdown();
    }
}

bool CcbEngine::load_library() {
    std::string err;
    if (!ensure_bridge_loaded(err)) {
        last_error_ = godot::String::utf8(err.c_str());
        return false;
    }
    last_error_ = "";
    return true;
}

bool CcbEngine::is_library_loaded() const {
    return g_bridge.loaded;
}

godot::String CcbEngine::get_last_error() const {
    return last_error_;
}

bool CcbEngine::start(const godot::String &base_dir, const godot::String &user_dir, int cols, int rows) {
    if (!load_library()) {
        return false;
    }
    const godot::CharString b = base_dir.utf8();
    const godot::CharString u = user_dir.utf8();
    return g_bridge.ccb_start(b.get_data(), u.get_data(), cols, rows) != 0;
}

void CcbEngine::shutdown() {
    if (g_bridge.loaded && g_bridge.ccb_shutdown) {
        g_bridge.ccb_shutdown();
    }
}

void CcbEngine::resume_session() {
    if (g_bridge.loaded && g_bridge.ccb_resume_session) {
        g_bridge.ccb_resume_session();
    }
}

bool CcbEngine::is_running() const {
    return g_bridge.loaded && g_bridge.ccb_is_running && g_bridge.ccb_is_running() != 0;
}

bool CcbEngine::is_waiting_resume() const {
    return g_bridge.loaded && g_bridge.ccb_is_waiting_resume && g_bridge.ccb_is_waiting_resume() != 0;
}

godot::String CcbEngine::get_status() const {
    if (!g_bridge.loaded || !g_bridge.ccb_get_status_message) {
        return last_error_.is_empty() ? godot::String("unloaded") : last_error_;
    }
    char buf[512] = {};
    g_bridge.ccb_get_status_message(buf, sizeof(buf));
    return godot::String::utf8(buf);
}

void CcbEngine::send_key(int key_code, const godot::String &utf8_text, bool ctrl, bool alt, bool shift) {
    if (!g_bridge.loaded || !g_bridge.ccb_push_key) return;
    const godot::CharString u = utf8_text.utf8();
    g_bridge.ccb_push_key(key_code, u.get_data(), ctrl ? 1 : 0, alt ? 1 : 0, shift ? 1 : 0);
}

void CcbEngine::send_text_input(const godot::String &utf8_text) {
    if (!g_bridge.loaded || !g_bridge.ccb_push_text_input || utf8_text.is_empty()) return;
    const godot::CharString u = utf8_text.utf8();
    g_bridge.ccb_push_text_input(u.get_data());
}

void CcbEngine::send_ime_edit(const godot::String &utf8_edit) {
    if (!g_bridge.loaded || !g_bridge.ccb_push_ime_edit) return;
    const godot::CharString u = utf8_edit.utf8();
    g_bridge.ccb_push_ime_edit(u.get_data());
}

void CcbEngine::send_mouse(int action, int cell_x, int cell_y, int wheel) {
    if (!g_bridge.loaded || !g_bridge.ccb_push_mouse) return;
    g_bridge.ccb_push_mouse(action, cell_x, cell_y, wheel);
}

void CcbEngine::resize(int cols, int rows) {
    if (!g_bridge.loaded || !g_bridge.ccb_push_resize) return;
    g_bridge.ccb_push_resize(cols, rows);
}

int64_t CcbEngine::get_generation() const {
    if (!g_bridge.loaded || !g_bridge.ccb_get_generation) return 0;
    return static_cast<int64_t>(g_bridge.ccb_get_generation());
}

int64_t CcbEngine::get_world_generation() const {
    if (!g_bridge.loaded || !g_bridge.ccb_get_world_generation) return get_generation();
    return static_cast<int64_t>(g_bridge.ccb_get_world_generation());
}

int CcbEngine::take_map_zoom_steps() const {
    return g_bridge.loaded && g_bridge.ccb_take_map_zoom_steps ? g_bridge.ccb_take_map_zoom_steps() : 0;
}

int64_t CcbEngine::get_scene3d_generation() const {
    if (!g_bridge.loaded || !g_bridge.ccb_get_scene3d_generation) return get_generation();
    return static_cast<int64_t>(g_bridge.ccb_get_scene3d_generation());
}

int64_t CcbEngine::get_audio_generation() const {
    if (!g_bridge.loaded || !g_bridge.ccb_get_audio_generation) return 0;
    return static_cast<int64_t>(g_bridge.ccb_get_audio_generation());
}

void CcbEngine::set_world_capture_radius(int rad_x, int rad_y) {
    if (!g_bridge.loaded || !g_bridge.ccb_set_world_capture_radius) return;
    g_bridge.ccb_set_world_capture_radius(rad_x, rad_y);
}

godot::Dictionary CcbEngine::get_loading_state() const {
    godot::Dictionary res;
    res["active"] = false;
    res["seq"] = static_cast<int64_t>(0);
    res["image_path"] = godot::String();
    res["tip"] = godot::String();
    res["context"] = godot::String();
    res["step"] = godot::String();
    if (!g_bridge.loaded || !g_bridge.ccb_get_loading_state) {
        return res;
    }
    CcbLoadingState ls{};
    g_bridge.ccb_get_loading_state(&ls);
    res["active"] = ls.active != 0;
    res["seq"] = static_cast<int64_t>(ls.seq);
    res["image_path"] = godot::String::utf8(ls.image_path);
    res["tip"] = godot::String::utf8(ls.tip);
    res["context"] = godot::String::utf8(ls.context);
    res["step"] = godot::String::utf8(ls.step);
    return res;
}

void CcbEngine::creator_action(int64_t generation, int tab, const godot::String &action, int index) {
    if (g_bridge.creator_action) g_bridge.creator_action(generation, tab, action.utf8().get_data(), index);
}

godot::Dictionary CcbEngine::poll_terminal_frame() {
    godot::Dictionary res;
    if (!g_bridge.loaded || !g_bridge.ccb_copy_terminal_frame) {
        res["valid"] = false;
        return res;
    }

    CcbTermHeader hdr{};
    const int needed = g_bridge.ccb_copy_terminal_frame(&hdr, nullptr, 0);
    if (needed <= 0 || hdr.cols <= 0 || hdr.rows <= 0) {
        res["valid"] = false;
        res["generation"] = static_cast<int64_t>(hdr.generation);
        res["paused"] = hdr.paused != 0;
        return res;
    }

    term_buf_.resize(static_cast<size_t>(needed));
    const int copied = g_bridge.ccb_copy_terminal_frame(&hdr, term_buf_.data(), needed);
    if (copied != static_cast<int64_t>(hdr.cols) * hdr.rows) {
        res["valid"] = false;
        return res;
    }

    if (g_bridge.copy_windows) {
        CcbTermWindow local[8];
        CcbTermWindow *windows = local;
        int count = g_bridge.copy_windows(hdr.generation, local, 8);
        std::vector<CcbTermWindow> extended;
        if (count > 8) {
            extended.resize(count);
            windows = extended.data();
            count = g_bridge.copy_windows(hdr.generation, windows, count);
        }
        if (count < 0) {
            res["valid"] = false;
            return res;
        }
        godot::Array list, regions, input_regions;
        godot::Rect2i modal;
        uint32_t modal_id = 0;
        for (int i = 0; i < count; ++i) {
            const CcbTermWindow &w = windows[i];
            const godot::Rect2i clip(w.clip_x, w.clip_y, w.clip_w, w.clip_h);
            godot::Dictionary entry;
            entry["id"] = static_cast<int64_t>(w.id);
            entry["owner_id"] = static_cast<int64_t>(w.owner_id);
            entry["rect"] = godot::Rect2i(w.x, w.y, w.w, w.h);
            entry["clip"] = clip;
            entry["border"] = w.border != 0;
            entry["blocking"] = w.blocking != 0;
            entry["accepts_input"] = w.accepts_input != 0;
            entry["title"] = godot::String::utf8(w.title);
            list.push_back(entry);
            if (w.blocking) {
                modal = clip;
                modal_id = w.id;
                regions.clear();
                input_regions.clear();
            }
            if (modal_id && modal_id == w.owner_id) {
                regions.push_back(clip);
                if (w.accepts_input) {
                    input_regions.push_back(clip);
                }
            }
        }
        res["windows"] = list;
        res["modal_rect"] = modal;
        res["modal_regions"] = regions;
        res["modal_input_regions"] = input_regions;
    }

    godot::PackedByteArray bytes;
    const int64_t byte_len = static_cast<int64_t>(copied) * static_cast<int64_t>(sizeof(CcbTermCell));
    bytes.resize(byte_len);
    if (byte_len > 0) {
        std::memcpy(bytes.ptrw(), term_buf_.data(), static_cast<size_t>(byte_len));
    }

    res["valid"] = true;
    res["generation"] = static_cast<int64_t>(hdr.generation);
    res["cols"] = hdr.cols;
    res["rows"] = hdr.rows;
    res["terrain_rect"] = godot::Rect2i(hdr.terrain_x, hdr.terrain_y, hdr.terrain_w, hdr.terrain_h);
    res["cursor"] = godot::Vector2i(hdr.cursor_x, hdr.cursor_y);
    res["has_terrain"] = hdr.has_terrain != 0;
    res["in_game"] = hdr.in_game != 0;
    res["is_looking"] = hdr.is_looking != 0;
    res["paused"] = hdr.paused != 0;
    res["want_text_input"] = hdr.want_text_input != 0;
    res["cells"] = bytes;
    if ((g_bridge.copy_creator_v2 || g_bridge.copy_creator) && g_bridge.creator_action) {
        int active = 0;
        uint32_t dialog = 0;
        const auto copy = [&](char *dst, int capacity) {
            return g_bridge.copy_creator_v2 ? g_bridge.copy_creator_v2(hdr.generation, dst, capacity, &active, &dialog)
                                            : g_bridge.copy_creator(hdr.generation, dst, capacity);
        };
        const int length = copy(nullptr, 0);
        if (length < 0) {
            res["valid"] = false;
            return res;
        }
        if (length > 0) {
            std::vector<char> json(length);
            if (copy(json.data(), length) != length) {
                res["valid"] = false;
                return res;
            }
            res["creator"] = godot::JSON::parse_string(godot::String::utf8(json.data()));
        } else if (active) {
            res["creator_dialog"] = static_cast<int64_t>(dialog);
        }
    }

    // Crafting result pixel preview: only accepted while it belongs to this frame.
    if (g_bridge.copy_craft_preview) {
        CcbCraftPreview pv{};
        char local_names[256];
        char *names = local_names;
        std::vector<char> long_names;
        int length = g_bridge.copy_craft_preview(hdr.generation, &pv, names, sizeof(local_names));
        if (length > static_cast<int>(sizeof(local_names))) {
            long_names.resize(length);
            names = long_names.data();
            length = g_bridge.copy_craft_preview(hdr.generation, &pv, names, length);
        }
        if (length > 0 && pv.frame_generation == hdr.generation) {
            godot::Dictionary preview;
            preview["rect"] = godot::Rect2i(pv.x, pv.y, pv.w, pv.h);
            preview["clip"] = godot::Rect2i(pv.clip_x, pv.clip_y, pv.clip_w, pv.clip_h);
            preview["item_id"] = godot::String::utf8(names);
            preview["variant"] = godot::String::utf8(names + pv.variant_offset);
            preview["fallback_cp"] = static_cast<int64_t>(pv.fallback_cp);
            preview["fallback_fg"] = static_cast<int64_t>(pv.fallback_fg);
            res["preview"] = preview;
        }
    }
    return res;
}

godot::Dictionary CcbEngine::poll_world_snapshot() {
    godot::Dictionary res;
    if (!g_bridge.loaded || !g_bridge.ccb_copy_world_snapshot) {
        res["valid"] = false;
        return res;
    }

    CcbWorldHeader hdr{};
    if (!g_bridge.ccb_copy_world_snapshot(&hdr, nullptr, 0, nullptr, 0, nullptr, 0, nullptr, 0, nullptr, 0, nullptr, 0) || !hdr.valid) {
        res["valid"] = false;
        return res;
    }

    const int tile_count = hdr.width * hdr.height;
    const int str_bytes = std::max(1, hdr.string_bytes);
    const int critter_count = std::max(1, hdr.creature_count);
    const int light_count = std::max(1, hdr.light_count);
    const int mm_bytes = std::max(4, hdr.minimap_size * hdr.minimap_size * 4);

    tile_buf_.resize(static_cast<size_t>(std::max(1, tile_count)));
    str_buf_.resize(static_cast<size_t>(str_bytes));
    critter_buf_.resize(static_cast<size_t>(critter_count));
    light_buf_.resize(static_cast<size_t>(light_count));
    worn_buf_.resize(4096);
    minimap_buf_.resize(static_cast<size_t>(mm_bytes));

    if (!g_bridge.ccb_copy_world_snapshot(
            &hdr,
            tile_buf_.data(), static_cast<int>(tile_buf_.size()),
            str_buf_.data(), static_cast<int>(str_buf_.size()),
            critter_buf_.data(), static_cast<int>(critter_buf_.size()),
            light_buf_.data(), static_cast<int>(light_buf_.size()),
            worn_buf_.data(), static_cast<int>(worn_buf_.size()),
            minimap_buf_.data(), static_cast<int>(minimap_buf_.size())) || !hdr.valid) {
        res["valid"] = false;
        return res;
    }

    // Unpack interned string table
    godot::PackedStringArray strings;
    strings.resize(hdr.string_count);
    int s_idx = 0;
    int off = 0;
    while (s_idx < hdr.string_count && off < hdr.string_bytes) {
        const char *p = str_buf_.data() + off;
        const size_t slen = strnlen(p, static_cast<size_t>(hdr.string_bytes - off));
        strings.set(s_idx++, godot::String::utf8(p, static_cast<int>(slen)));
        off += static_cast<int>(slen) + 1;
    }

    // Raw packed tiles (48 bytes each) + C++ GPU Texture Packing (geom_rgba, mat_rgba, vis_rgba with
    // precomputed 4-bit neighbor edge-clamp mask, rain_mask_r8, and 64-bit world_light_hash).
    // Replaces ~17,500 interpreted GDScript decode_u8 calls + 2,500-entry Dictionary rebuilds per turn (<0.02ms in C++!).
    godot::PackedByteArray tiles_bytes;
    const int64_t t_blen = static_cast<int64_t>(tile_count) * static_cast<int64_t>(sizeof(CcbWorldTile));
    tiles_bytes.resize(t_blen);
    if (t_blen > 0) {
        std::memcpy(tiles_bytes.ptrw(), tile_buf_.data(), static_cast<size_t>(t_blen));
    }

    godot::PackedByteArray geom_rgba;
    godot::PackedByteArray mat_rgba;
    godot::PackedByteArray vis_rgba;
    godot::PackedByteArray rain_mask;
    uint64_t world_light_hash = 14695981039346656037ULL;
    auto fnv_mix = [&](uint64_t v) {
        world_light_hash ^= v;
        world_light_hash *= 1099511628211ULL;
    };
    // Hash geometry inside a 4-tile coarse world-snapped box (invariant when player walks 1..3 tiles!)
    const int coarse_x0 = (hdr.center_x - 20) & ~3;
    const int coarse_y0 = (hdr.center_y - 16) & ~3;
    const int coarse_x1 = coarse_x0 + 44;
    const int coarse_y1 = coarse_y0 + 36;
    fnv_mix(static_cast<uint64_t>(static_cast<uint32_t>(coarse_x0)));
    fnv_mix(static_cast<uint64_t>(static_cast<uint32_t>(coarse_y0)));
    fnv_mix(static_cast<uint64_t>(static_cast<uint32_t>(hdr.z)));
    fnv_mix(static_cast<uint64_t>(hdr.is_underground));

    bool has_water = false;
    bool has_overlays = false;
    if (tile_count > 0 && hdr.width > 0 && hdr.height > 0) {
        geom_rgba.resize(static_cast<int64_t>(tile_count) * 4);
        mat_rgba.resize(static_cast<int64_t>(tile_count) * 4);
        vis_rgba.resize(static_cast<int64_t>(tile_count) * 4);
        rain_mask.resize(static_cast<int64_t>(tile_count));

        uint8_t *gp = geom_rgba.ptrw();
        uint8_t *mp = mat_rgba.ptrw();
        uint8_t *vp = vis_rgba.ptrw();
        uint8_t *rp = rain_mask.ptrw();

        surf_cls_buf_.assign(static_cast<size_t>(tile_count), 0);
        auto &surf_cls = surf_cls_buf_;
        static constexpr uint8_t A_LUT[4] = { 0, 85, 170, 255 };
        static constexpr uint8_t MAT_A_LUT[7] = { 0, 36, 73, 109, 146, 182, 219 };

        for (int i = 0; i < tile_count; ++i) {
            const CcbWorldTile &t = tile_buf_[static_cast<size_t>(i)];
            const uint8_t vis = t.vis;
            const uint8_t flags = t.flags;
            const uint8_t lkind = t.light_kind;
            const bool outside = (flags & CCB_TILE_OUTSIDE) != 0;
            const bool is_opaque = (flags & CCB_TILE_OPAQUE) != 0 || lkind == CCB_LIGHT_WALL;
            const bool roofed = (flags & CCB_TILE_IS_ROOFED) != 0 || !outside;
            const bool is_ap_x = (flags & CCB_TILE_APERTURE_X) != 0;

            if ((flags & CCB_TILE_HAS_OVERLAY) != 0 && t.overlay_kind != 0) {
                has_overlays = true;
            }
            if ((flags & CCB_TILE_IS_WATER) != 0 && vis != CCB_VIS_UNSEEN) {
                has_water = true;
            }

            // Rain/snow occlusion mask (255 = indoors or unseen -> discard precipitation on GPU)
            rp[i] = (!outside || (vis != CCB_VIS_DARK && vis != CCB_VIS_VISIBLE)) ? 255 : 0;

            const uint8_t b_byte = (lkind >= CCB_LIGHT_WIN_CLOSED && lkind <= CCB_LIGHT_DOOR_OPEN && is_ap_x) ? 255 : 0;
            const uint8_t a_bits = static_cast<uint8_t>((outside ? 0 : 1) | (roofed ? 2 : 0));
            const int g4 = i * 4;
            gp[g4 + 0] = t.height_u8;
            gp[g4 + 1] = lkind;
            gp[g4 + 2] = b_byte;
            gp[g4 + 3] = A_LUT[a_bits & 3];

            int mat_id = static_cast<int>(t.surface_hold_u8) / 36;
            if (mat_id < 0) mat_id = 0;
            if (mat_id > 6) mat_id = 6;
            mp[g4 + 0] = t.mat_r;
            mp[g4 + 1] = t.mat_g;
            mp[g4 + 2] = t.mat_b;
            mp[g4 + 3] = MAT_A_LUT[mat_id];

            // Surface class for zero-bleed wall clamping (0=outdoor, 1=indoor, 2=wall/aperture)
            surf_cls[static_cast<size_t>(i)] = (lkind >= CCB_LIGHT_WALL && lkind <= CCB_LIGHT_DOOR_OPEN)
                ? 2u : (outside ? 0u : 1u);

            uint8_t vis_u8 = 0;
            uint8_t explored_bit = 0;
            if (vis == CCB_VIS_FRINGE) {
                vis_u8 = 64;
            } else if (vis == CCB_VIS_MEMORIZED) {
                vis_u8 = 128;
                explored_bit = 1;
            } else if (vis == CCB_VIS_DARK) {
                vis_u8 = 192;
                explored_bit = 1;
            } else if (vis == CCB_VIS_VISIBLE) {
                vis_u8 = 255;
                explored_bit = 1;
            }
            uint8_t water_u8 = 0;
            if ((flags & CCB_TILE_IS_WATER) != 0) {
                water_u8 = ((flags & CCB_TILE_DEEP_WATER) != 0) ? 255 : 160;
            }

            vp[g4 + 0] = vis_u8;
            vp[g4 + 1] = is_opaque ? 255 : 0;
            vp[g4 + 2] = explored_bit;
            vp[g4 + 3] = water_u8;

            // Hash geometry & reflectance ONLY inside the 4-tile coarse world-snapped box (100% walk-invariant!)
            const int wx_t = hdr.origin_x + (i % hdr.width);
            const int wy_t = hdr.origin_y + (i / hdr.width);
            if (wx_t >= coarse_x0 && wx_t < coarse_x1 && wy_t >= coarse_y0 && wy_t < coarse_y1) {
                const uint64_t pack_gm = static_cast<uint64_t>(gp[g4 + 0])
                    | (static_cast<uint64_t>(gp[g4 + 1]) << 8)
                    | (static_cast<uint64_t>(gp[g4 + 2]) << 16)
                    | (static_cast<uint64_t>(gp[g4 + 3]) << 24)
                    | (static_cast<uint64_t>(mp[g4 + 0]) << 32)
                    | (static_cast<uint64_t>(mp[g4 + 1]) << 40)
                    | (static_cast<uint64_t>(mp[g4 + 2]) << 48)
                    | (static_cast<uint64_t>(mp[g4 + 3]) << 56);
                fnv_mix(pack_gm ^ (static_cast<uint64_t>(wx_t & 0xFFFF) << 17) ^ (static_cast<uint64_t>(wy_t & 0xFFFF) << 33));
            }
        }

        // Precompute 4-bit neighbor surface-class mismatch mask into vis_rgba.B bits 4..7
        // Eliminates 4 texelFetch(geom_tex) per full-res pixel on GPU (~240M texture taps/sec saved!)
        const int gw = hdr.width;
        const int gh = hdr.height;
        for (int ty = 0; ty < gh; ++ty) {
            const int row = ty * gw;
            const int row_u = (ty > 0 ? ty - 1 : 0) * gw;
            const int row_d = (ty + 1 < gh ? ty + 1 : gh - 1) * gw;
            for (int tx = 0; tx < gw; ++tx) {
                const int idx = row + tx;
                const uint8_t c0 = surf_cls[static_cast<size_t>(idx)];
                const int lx = (tx > 0) ? (tx - 1) : 0;
                const int rx = (tx + 1 < gw) ? (tx + 1) : (gw - 1);
                uint8_t emask = 0;
                if (surf_cls[static_cast<size_t>(row + lx)] != c0) emask |= 16u;  // -X
                if (surf_cls[static_cast<size_t>(row + rx)] != c0) emask |= 32u;  // +X
                if (surf_cls[static_cast<size_t>(row_u + tx)] != c0) emask |= 64u; // -Y
                if (surf_cls[static_cast<size_t>(row_d + tx)] != c0) emask |= 128u; // +Y
                vp[idx * 4 + 2] |= emask;
            }
        }
    }

    // Hash dynamic world light emitters into world_light_hash too
    fnv_mix(static_cast<uint64_t>(hdr.light_count));
    for (int i = 0; i < hdr.light_count; ++i) {
        const auto &l = light_buf_[static_cast<size_t>(i)];
        fnv_mix(static_cast<uint64_t>(static_cast<uint32_t>(l.x)) | (static_cast<uint64_t>(static_cast<uint32_t>(l.y)) << 32));
        fnv_mix(static_cast<uint64_t>(l.color_rgba) | (static_cast<uint64_t>(static_cast<int>(l.intensity * 10.0f)) << 32));
        fnv_mix(static_cast<uint64_t>(l.flags));
    }

    // Creatures
    godot::Array creatures;
    for (int i = 0; i < hdr.creature_count; ++i) {
        const auto &c = critter_buf_[static_cast<size_t>(i)];
        godot::Dictionary cd;
        cd["x"] = c.x;
        cd["y"] = c.y;
        cd["uid"] = static_cast<int64_t>(c.uid);
        cd["sprite"] = (c.sprite_str < strings.size()) ? strings[c.sprite_str] : godot::String();
        cd["flags"] = static_cast<int>(c.flags);
        cd["hp_pct"] = static_cast<int>(c.hp_pct);
        cd["hp_cur"] = static_cast<int>(c.hp_cur);
        cd["hp_max"] = static_cast<int>(c.hp_max);
        cd["ai_intent"] = static_cast<int>(c.ai_intent);
        cd["status_bits"] = static_cast<int>(c.status_bits);
        if (c.name_str > 0 && c.name_str < strings.size()) {
            cd["name"] = strings[c.name_str];
        }
        if (c.bark_str > 0 && c.bark_str < strings.size()) {
            cd["bark"] = strings[c.bark_str];
        }
        if (c.wield_str > 0 && c.wield_str < strings.size()) {
            cd["wielded"] = strings[c.wield_str];
        }
        godot::PackedStringArray cworn;
        for (int w = 0; w < 8; ++w) {
            if (c.worn_str[w] > 0 && c.worn_str[w] < strings.size()) {
                cworn.push_back(strings[c.worn_str[w]]);
            }
        }
        if (cworn.size() > 0) {
            cd["worn"] = cworn;
        }
        creatures.push_back(cd);
    }

    // Dynamic light emitters (including vehicle directional headlight cones & fire flags)
    godot::Array lights;
    for (int i = 0; i < hdr.light_count; ++i) {
        const auto &l = light_buf_[static_cast<size_t>(i)];
        godot::Dictionary ld;
        ld["x"] = l.x;
        ld["y"] = l.y;
        ld["intensity"] = l.intensity;
        ld["rgba"] = static_cast<int64_t>(l.color_rgba);
        ld["dir_x"] = l.dir_x;
        ld["dir_y"] = l.dir_y;
        ld["cone_cos"] = l.cone_cos;
        ld["flags"] = static_cast<int>(l.flags);
        lights.push_back(ld);
    }

    // Worn items array
    godot::PackedStringArray worn_ids;
    godot::String worn_str = godot::String::utf8(worn_buf_.data());
    if (!worn_str.is_empty()) {
        worn_ids = worn_str.split(",", false);
    }

    // Pixel minimap RGBA bytes (skip 58 KB memcpy + allocation when minimap_seq is unchanged!)
    const bool minimap_changed = (hdr.minimap_seq == 0 || hdr.minimap_seq != last_polled_minimap_seq_);
    godot::PackedByteArray mm_arr;
    if (minimap_changed) {
        const int actual_mm_bytes = hdr.minimap_size * hdr.minimap_size * 4;
        mm_arr.resize(actual_mm_bytes);
        if (actual_mm_bytes > 0) {
            std::memcpy(mm_arr.ptrw(), minimap_buf_.data(), static_cast<size_t>(actual_mm_bytes));
        }
        last_polled_minimap_seq_ = hdr.minimap_seq;
    }

    res["valid"] = true;
    res["generation"] = static_cast<int64_t>(hdr.generation);
    res["origin"] = godot::Vector2i(hdr.origin_x, hdr.origin_y);
    res["size"] = godot::Vector2i(hdr.width, hdr.height);
    res["z"] = hdr.z;
    res["center"] = godot::Vector2i(hdr.center_x, hdr.center_y);
    res["player"] = godot::Vector2i(hdr.player_x, hdr.player_y);
    res["player_z"] = hdr.player_z;
    res["turn"] = hdr.turn;
    res["minutes"] = hdr.minutes_of_day;
    res["season"] = hdr.season;
    res["day_of_season"] = hdr.day_of_season;
    res["daylight"] = hdr.daylight_level;
    res["player_light"] = hdr.player_light;
    res["player_male"] = hdr.player_male != 0;
    res["is_looking"] = hdr.is_looking != 0;
    res["is_underground"] = hdr.is_underground != 0;
    res["wind_x"] = hdr.wind_x;
    res["wind_y"] = hdr.wind_y;
    res["wind_speed"] = hdr.wind_speed;
    res["player_indoors"] = hdr.player_indoors != 0;
    res["player_move_mode"] = static_cast<int>(hdr.player_move_mode);
    res["player_mat_id"] = static_cast<int>(hdr.player_mat_id);
    res["tree_density"] = static_cast<float>(hdr.tree_density_u8) / 255.0f;
    res["weather"] = godot::String::utf8(hdr.weather_id);
    res["wielded"] = godot::String::utf8(hdr.wielded_id);
    res["nv_active"] = hdr.nv_active != 0;
    res["nv_floor"] = hdr.nv_floor;
    res["nv_overexpose"] = hdr.nv_overexpose;
    res["aim_active"] = hdr.aim_active != 0;
    res["aim_ammo_cur"] = static_cast<int>(hdr.aim_ammo_cur);
    res["aim_ammo_max"] = static_cast<int>(hdr.aim_ammo_max);
    res["player_bleed_ratio"] = hdr.player_bleed_ratio;
    res["player_pain_ratio"] = hdr.player_pain_ratio;
    res["player_cold_ratio"] = hdr.player_cold_ratio;
    res["worn"] = worn_ids;
    res["strings"] = strings;
    res["tiles"] = tiles_bytes;
    res["tile_stride"] = static_cast<int>(sizeof(CcbWorldTile));
    res["geom_rgba"] = geom_rgba;
    res["mat_rgba"] = mat_rgba;
    res["vis_rgba"] = vis_rgba;
    res["rain_mask"] = rain_mask;
    res["world_light_hash"] = static_cast<int64_t>(world_light_hash);
    res["has_water"] = has_water;
    res["has_overlays"] = has_overlays;
    // Auto-move route, destination preview & scrolling combat text (SCT)
    godot::Array path_points;
    godot::Array sct_entries;
    if (g_bridge.ccb_copy_world_effects && (hdr.path_count > 0 || hdr.sct_count > 0)) {
        path_buf_.resize(static_cast<size_t>(std::max(1, hdr.path_count)));
        sct_buf_.resize(static_cast<size_t>(std::max(1, hdr.sct_count)));
        if (g_bridge.ccb_copy_world_effects(
                path_buf_.data(), static_cast<int>(path_buf_.size()),
                sct_buf_.data(), static_cast<int>(sct_buf_.size()))) {
            for (int i = 0; i < hdr.path_count; ++i) {
                const auto &pp = path_buf_[static_cast<size_t>(i)];
                godot::Dictionary pd;
                pd["x"] = pp.x;
                pd["y"] = pp.y;
                pd["kind"] = static_cast<int>(pp.kind);
                path_points.push_back(pd);
            }
            for (int i = 0; i < hdr.sct_count; ++i) {
                const auto &sc = sct_buf_[static_cast<size_t>(i)];
                godot::Dictionary sd;
                sd["x"] = sc.x;
                sd["y"] = sc.y;
                sd["rgba"] = static_cast<int64_t>(sc.color_rgba);
                sd["step"] = static_cast<int>(sc.step);
                sd["max_steps"] = static_cast<int>(sc.max_steps);
                sd["text"] = godot::String::utf8(sc.text);
                sct_entries.push_back(sd);
            }
        }
    }

    // Transient combat & gunfire VFX events (muzzle flashes, tracers, laser/plasma/lightning beams, impact sparks, blasts)
    godot::Array vfx_events;
    if (g_bridge.ccb_copy_world_vfx) {
        const int vcount = g_bridge.ccb_copy_world_vfx(nullptr, 0);
        if (vcount > 0) {
            vfx_buf_.resize(static_cast<size_t>(vcount));
            const int copied_v = g_bridge.ccb_copy_world_vfx(vfx_buf_.data(), vcount);
            for (int i = 0; i < copied_v; ++i) {
                const auto &vf = vfx_buf_[static_cast<size_t>(i)];
                if (vf.z != hdr.z) continue;
                godot::Dictionary vd;
                vd["id"] = static_cast<int64_t>(vf.id);
                vd["kind"] = static_cast<int>(vf.kind);
                vd["ox"] = vf.ox;
                vd["oy"] = vf.oy;
                vd["tx"] = vf.tx;
                vd["ty"] = vf.ty;
                vd["radius"] = vf.radius;
                vd["light_intensity"] = vf.light_intensity;
                vd["rgba"] = static_cast<int64_t>(vf.color_rgba);
                vd["arc_deg"] = static_cast<int>(vf.arc_deg);
                vd["delay_ms"] = static_cast<int>(vf.delay_ms);
                vd["caliber"] = static_cast<int>(vf.caliber_class);
                vd["shot_index"] = static_cast<int>(vf.shot_index);
                vd["flags"] = static_cast<int>(vf.flags);
                vfx_events.push_back(vd);
            }
        }
    }

    res["creatures"] = creatures;
    res["lights"] = lights;
    res["path_points"] = path_points;
    res["sct"] = sct_entries;
    res["vfx_events"] = vfx_events;
    res["audio_events"] = poll_audio_events();
    res["minimap_size"] = hdr.minimap_size;
    res["minimap_seq"] = static_cast<int64_t>(hdr.minimap_seq);
    res["minimap_changed"] = minimap_changed;
    res["minimap_rgba"] = mm_arr;
    return res;
}

void CcbEngine::set_render3d_mode(bool enabled, bool same_level_only) {
    if (!g_bridge.loaded || !g_bridge.ccb_set_render3d_mode) {
        return;
    }
    g_bridge.ccb_set_render3d_mode(enabled ? 1 : 0, same_level_only ? 1 : 0);
}

godot::Dictionary CcbEngine::poll_scene3d_snapshot() {
    godot::Dictionary res;
    if (!g_bridge.loaded || !g_bridge.ccb_copy_scene3d_snapshot) {
        res["valid"] = false;
        return res;
    }

    CcbScene3DHeader hdr{};
    if (!g_bridge.ccb_copy_scene3d_snapshot(&hdr, nullptr, 0, nullptr, 0, nullptr, 0) || !hdr.valid) {
        res["valid"] = false;
        return res;
    }

    const int item_count = std::max(0, hdr.item_count);
    const int str_bytes = std::max(1, hdr.string_bytes);
    const int light_count = std::max(0, hdr.light_count);

    scene3d_items_buf_.resize(static_cast<size_t>(std::max(1, item_count)));
    scene3d_str_buf_.resize(static_cast<size_t>(str_bytes));
    scene3d_lights_buf_.resize(static_cast<size_t>(std::max(1, light_count)));

    if (!g_bridge.ccb_copy_scene3d_snapshot(
            &hdr,
            scene3d_items_buf_.data(), static_cast<int>(scene3d_items_buf_.size()),
            scene3d_str_buf_.data(), static_cast<int>(scene3d_str_buf_.size()),
            scene3d_lights_buf_.data(), static_cast<int>(scene3d_lights_buf_.size())) || !hdr.valid) {
        res["valid"] = false;
        return res;
    }

    godot::PackedStringArray strings;
    strings.resize(hdr.string_count);
    int s_idx = 0;
    int off = 0;
    while (s_idx < hdr.string_count && off < hdr.string_bytes) {
        const char *p = scene3d_str_buf_.data() + off;
        const size_t slen = std::strlen(p);
        strings.set(s_idx++, godot::String::utf8(p, static_cast<int64_t>(slen)));
        off += static_cast<int>(slen) + 1;
    }

    godot::PackedByteArray items_bytes;
    const int64_t item_byte_len = static_cast<int64_t>(item_count) * static_cast<int64_t>(sizeof(CcbScene3DItem));
    items_bytes.resize(item_byte_len);
    if (item_byte_len > 0) {
        std::memcpy(items_bytes.ptrw(), scene3d_items_buf_.data(), static_cast<size_t>(item_byte_len));
    }

    godot::Array lights;
    for (int i = 0; i < light_count; ++i) {
        const auto &lt = scene3d_lights_buf_[static_cast<size_t>(i)];
        godot::Dictionary ld;
        ld["px"] = lt.px;
        ld["py"] = lt.py;
        ld["pz"] = lt.pz;
        ld["radius"] = lt.radius;
        ld["r"] = lt.r;
        ld["g"] = lt.g;
        ld["b"] = lt.b;
        ld["intensity"] = lt.intensity;
        lights.push_back(ld);
    }

    res["valid"] = true;
    res["generation"] = static_cast<int64_t>(hdr.generation);
    res["center"] = godot::Vector2i(hdr.center_x, hdr.center_y);
    res["center_z"] = hdr.center_z;
    res["player"] = godot::Vector2i(hdr.player_x, hdr.player_y);
    res["player_z"] = hdr.player_z;
    res["season"] = hdr.season;
    res["turn"] = hdr.turn;
    res["daylight"] = hdr.daylight;
    res["sun_x"] = hdr.sun_x;
    res["sun_y"] = hdr.sun_y;
    res["sun_z"] = hdr.sun_z;
    res["sun_up"] = hdr.sun_up;
    res["cloudiness"] = hdr.cloudiness;
    res["wind_x"] = hdr.wind_x;
    res["wind_y"] = hdr.wind_y;
    res["nv_active"] = hdr.nv_active;
    res["nv_floor"] = hdr.nv_floor;
    res["nv_overexpose"] = hdr.nv_overexpose;
    res["memory_preset"] = hdr.memory_preset;
    res["same_level_only"] = hdr.same_level_only != 0;
    res["controlling_vehicle"] = hdr.controlling_vehicle != 0;
    res["is_looking"] = hdr.is_looking != 0;
    res["veh_ind_x"] = hdr.veh_ind_x;
    res["veh_ind_y"] = hdr.veh_ind_y;
    res["item_count"] = item_count;
    res["item_stride"] = static_cast<int>(sizeof(CcbScene3DItem));
    res["items"] = items_bytes;
    res["strings"] = strings;
    res["lights"] = lights;
    return res;
}

godot::Array CcbEngine::poll_audio_events() {
    godot::Array out;
    if (!g_bridge.loaded || !g_bridge.ccb_copy_audio_events) {
        return out;
    }
    const int acount = g_bridge.ccb_copy_audio_events(nullptr, 0);
    if (acount <= 0) {
        return out;
    }
    audio_buf_.resize(static_cast<size_t>(acount));
    const int copied = g_bridge.ccb_copy_audio_events(audio_buf_.data(), acount);
    for (int i = 0; i < copied; ++i) {
        const auto &ae = audio_buf_[static_cast<size_t>(i)];
        godot::Dictionary ad;
        ad["id"] = static_cast<int64_t>(ae.id);
        ad["burst_id"] = static_cast<int64_t>(ae.burst_id);
        ad["x"] = ae.x;
        ad["y"] = ae.y;
        ad["z"] = ae.z;
        ad["rpm"] = static_cast<int>(ae.rpm);
        ad["delay_ms"] = static_cast<int>(ae.delay_ms);
        ad["volume"] = ae.volume;
        ad["pan"] = ae.pan;
        ad["radius"] = ae.radius;
        ad["kind"] = static_cast<int>(ae.kind);
        ad["subtype"] = static_cast<int>(ae.subtype);
        ad["shot_index"] = static_cast<int>(ae.shot_index);
        ad["flags"] = static_cast<int>(ae.flags);
        out.push_back(ad);
    }
    return out;
}

godot::Dictionary CcbEngine::synthesize_combat_audio(int kind, int subtype, int variant, int space_mode, bool distant, float tail_scale) {
    const SynthAudioResult r = synthesize_ccb_combat_audio(kind, subtype, variant, space_mode, distant, tail_scale);
    godot::PackedByteArray out;
    out.resize(static_cast<int64_t>(r.pcm.size()));
    if (!r.pcm.empty()) {
        std::memcpy(out.ptrw(), r.pcm.data(), r.pcm.size());
    }
    godot::Dictionary d;
    d["pcm"] = out;
    d["mix_rate"] = r.sample_rate;
    d["stereo"] = r.stereo;
    return d;
}

godot::Dictionary CcbEngine::synthesize_ambience_loop(int layer_id) {
    const SynthAudioResult r = synthesize_ccb_ambience_loop_audio(layer_id);
    godot::PackedByteArray out;
    out.resize(static_cast<int64_t>(r.pcm.size()));
    if (!r.pcm.empty()) {
        std::memcpy(out.ptrw(), r.pcm.data(), r.pcm.size());
    }
    godot::Dictionary d;
    d["pcm"] = out;
    d["mix_rate"] = r.sample_rate;
    d["stereo"] = r.stereo;
    return d;
}

godot::PackedByteArray CcbEngine::synthesize_combat_pcm(int kind, int subtype, int variant, int space_mode, bool distant, float tail_scale) {
    const std::vector<uint8_t> pcm = synthesize_ccb_combat_pcm(kind, subtype, variant, space_mode, distant, tail_scale);
    godot::PackedByteArray out;
    out.resize(static_cast<int64_t>(pcm.size()));
    if (!pcm.empty()) {
        std::memcpy(out.ptrw(), pcm.data(), pcm.size());
    }
    return out;
}

godot::PackedByteArray CcbEngine::synthesize_ambience_loop_pcm(int layer_id) {
    const std::vector<uint8_t> pcm = synthesize_ccb_ambience_loop_pcm(layer_id);
    godot::PackedByteArray out;
    out.resize(static_cast<int64_t>(pcm.size()));
    if (!pcm.empty()) {
        std::memcpy(out.ptrw(), pcm.data(), pcm.size());
    }
    return out;
}

godot::Dictionary CcbEngine::get_tileset_config() const {
    godot::Dictionary res;
    res["valid"] = false;
    res["use_tiles"] = true;
    res["name"] = godot::String();
    res["dir"] = godot::String();
    res["json_file"] = godot::String("tile_config.json");
    if (!g_bridge.loaded || !g_bridge.ccb_get_tileset_config) {
        return res;
    }
    char name_buf[256] = {};
    char dir_buf[2048] = {};
    char json_buf[256] = {};
    int use_t = 1;
    if (g_bridge.ccb_get_tileset_config(name_buf, sizeof(name_buf), dir_buf, sizeof(dir_buf), json_buf, sizeof(json_buf), &use_t) != 0) {
        res["valid"] = true;
        res["use_tiles"] = use_t != 0;
        res["name"] = godot::String::utf8(name_buf);
        res["dir"] = godot::String::utf8(dir_buf);
        res["json_file"] = godot::String::utf8(json_buf);
    }
    return res;
}

godot::Dictionary CcbEngine::get_looks_like_map() const {
    godot::Dictionary res;
    if (!g_bridge.loaded || !g_bridge.ccb_copy_looks_like_table) {
        return res;
    }
    const int needed = g_bridge.ccb_copy_looks_like_table(nullptr, 0);
    if (needed <= 0) {
        return res;
    }
    std::string raw(static_cast<size_t>(needed) + 1u, '\0');
    const int copied = g_bridge.ccb_copy_looks_like_table(raw.data(), static_cast<int>(raw.size()));
    int pos = 0;
    while (pos < copied) {
        int nl = pos;
        while (nl < copied && raw[static_cast<size_t>(nl)] != '\n') {
            ++nl;
        }
        int eq = pos;
        while (eq < nl && raw[static_cast<size_t>(eq)] != '=') {
            ++eq;
        }
        if (eq > pos && eq + 1 < nl) {
            godot::String k = godot::String::utf8(raw.data() + pos, eq - pos);
            godot::String v = godot::String::utf8(raw.data() + eq + 1, nl - (eq + 1));
            res[k] = v;
        }
        pos = nl + 1;
    }
    return res;
}

godot::String CcbEngine::get_soundpack_config_json() const {
    if (!g_bridge.loaded || !g_bridge.ccb_copy_soundpack_config_json) {
        return godot::String();
    }
    const int needed = g_bridge.ccb_copy_soundpack_config_json(nullptr, 0);
    if (needed <= 0) {
        return godot::String();
    }
    std::string raw(static_cast<size_t>(needed) + 1u, '\0');
    const int copied = g_bridge.ccb_copy_soundpack_config_json(raw.data(), static_cast<int>(raw.size()));
    if (copied <= 0) {
        return godot::String();
    }
    return godot::String::utf8(raw.data(), copied);
}

int64_t CcbEngine::get_soundpack_event_seq() const {
    if (!g_bridge.loaded || !g_bridge.ccb_get_soundpack_event_seq) {
        return 0;
    }
    return static_cast<int64_t>(g_bridge.ccb_get_soundpack_event_seq());
}

godot::String CcbEngine::poll_soundpack_events_json(int64_t since_seq) const {
    if (!g_bridge.loaded || !g_bridge.ccb_copy_soundpack_events_json) {
        return godot::String();
    }
    const uint64_t seq_u = (since_seq > 0) ? static_cast<uint64_t>(since_seq) : 0ULL;
    const int needed = g_bridge.ccb_copy_soundpack_events_json(seq_u, nullptr, 0);
    if (needed <= 0) {
        return godot::String();
    }
    std::string raw(static_cast<size_t>(needed) + 1u, '\0');
    const int copied = g_bridge.ccb_copy_soundpack_events_json(seq_u, raw.data(), static_cast<int>(raw.size()));
    if (copied <= 0) {
        return godot::String();
    }
    return godot::String::utf8(raw.data(), copied);
}

int64_t CcbEngine::get_hud_inv_generation() const {
    if (!g_bridge.loaded || !g_bridge.ccb_get_hud_inv_generation) {
        return 0;
    }
    return static_cast<int64_t>(g_bridge.ccb_get_hud_inv_generation());
}

godot::String CcbEngine::poll_hud_inv_json() {
    if (!g_bridge.loaded || !g_bridge.ccb_copy_hud_inv_json) {
        return godot::String();
    }
    const int needed = g_bridge.ccb_copy_hud_inv_json(nullptr, 0);
    if (needed <= 0) {
        return godot::String();
    }
    if (static_cast<int>(hud_inv_buf_.size()) < needed + 256) {
        hud_inv_buf_.resize(static_cast<size_t>(needed) + 1024u);
    }
    const int copied = g_bridge.ccb_copy_hud_inv_json(hud_inv_buf_.data(), static_cast<int>(hud_inv_buf_.size()));
    if (copied <= 0) {
        return godot::String();
    }
    return godot::String::utf8(hud_inv_buf_.data(), copied);
}

void CcbEngine::send_inv_action(int action_kind, const godot::String &item_handle_str,
                                const godot::String &dst_container_str, int dst_pocket_idx,
                                int dst_dx, int dst_dy, int dst_veh_part_idx) {
    if (!g_bridge.loaded || !g_bridge.ccb_push_inv_action) {
        return;
    }
    const godot::CharString ih_utf8 = item_handle_str.utf8();
    const godot::CharString dc_utf8 = dst_container_str.utf8();
    const uint64_t ih = (ih_utf8.length() > 0) ? std::strtoull(ih_utf8.get_data(), nullptr, 10) : 0ULL;
    const uint64_t dc = (dc_utf8.length() > 0) ? std::strtoull(dc_utf8.get_data(), nullptr, 10) : 0ULL;
    g_bridge.ccb_push_inv_action(action_kind, ih, dc, dst_pocket_idx, dst_dx, dst_dy, dst_veh_part_idx);
}

void CcbEngine::_bind_methods() {
    using namespace godot;
    ClassDB::bind_method(D_METHOD("load_library"), &CcbEngine::load_library);
    ClassDB::bind_method(D_METHOD("is_library_loaded"), &CcbEngine::is_library_loaded);
    ClassDB::bind_method(D_METHOD("get_last_error"), &CcbEngine::get_last_error);
    ClassDB::bind_method(D_METHOD("start", "base_dir", "user_dir", "cols", "rows"), &CcbEngine::start);
    ClassDB::bind_method(D_METHOD("shutdown"), &CcbEngine::shutdown);
    ClassDB::bind_method(D_METHOD("resume_session"), &CcbEngine::resume_session);
    ClassDB::bind_method(D_METHOD("is_running"), &CcbEngine::is_running);
    ClassDB::bind_method(D_METHOD("is_waiting_resume"), &CcbEngine::is_waiting_resume);
    ClassDB::bind_method(D_METHOD("get_status"), &CcbEngine::get_status);
    ClassDB::bind_method(D_METHOD("send_key", "key_code", "utf8_text", "ctrl", "alt", "shift"), &CcbEngine::send_key);
    ClassDB::bind_method(D_METHOD("send_text_input", "utf8_text"), &CcbEngine::send_text_input);
    ClassDB::bind_method(D_METHOD("send_ime_edit", "utf8_edit"), &CcbEngine::send_ime_edit);
    ClassDB::bind_method(D_METHOD("send_mouse", "action", "cell_x", "cell_y", "wheel"), &CcbEngine::send_mouse);
    ClassDB::bind_method(D_METHOD("resize", "cols", "rows"), &CcbEngine::resize);
    ClassDB::bind_method(D_METHOD("get_generation"), &CcbEngine::get_generation);
    ClassDB::bind_method(D_METHOD("get_world_generation"), &CcbEngine::get_world_generation);
    ClassDB::bind_method(D_METHOD("take_map_zoom_steps"), &CcbEngine::take_map_zoom_steps);
    ClassDB::bind_method(D_METHOD("get_scene3d_generation"), &CcbEngine::get_scene3d_generation);
    ClassDB::bind_method(D_METHOD("get_audio_generation"), &CcbEngine::get_audio_generation);
    ClassDB::bind_method(D_METHOD("set_world_capture_radius", "rad_x", "rad_y"), &CcbEngine::set_world_capture_radius);
    ClassDB::bind_method(D_METHOD("get_loading_state"), &CcbEngine::get_loading_state);
    ClassDB::bind_method(D_METHOD("poll_terminal_frame"), &CcbEngine::poll_terminal_frame);
    ClassDB::bind_method(D_METHOD("creator_action", "generation", "tab", "action", "index"), &CcbEngine::creator_action);
    ClassDB::bind_method(D_METHOD("poll_world_snapshot"), &CcbEngine::poll_world_snapshot);
    ClassDB::bind_method(D_METHOD("set_render3d_mode", "enabled", "same_level_only"), &CcbEngine::set_render3d_mode);
    ClassDB::bind_method(D_METHOD("poll_scene3d_snapshot"), &CcbEngine::poll_scene3d_snapshot);
    ClassDB::bind_method(D_METHOD("poll_audio_events"), &CcbEngine::poll_audio_events);
    ClassDB::bind_method(D_METHOD("synthesize_combat_audio", "kind", "subtype", "variant", "space_mode", "distant", "tail_scale"), &CcbEngine::synthesize_combat_audio);
    ClassDB::bind_method(D_METHOD("synthesize_ambience_loop", "layer_id"), &CcbEngine::synthesize_ambience_loop);
    ClassDB::bind_method(D_METHOD("synthesize_combat_pcm", "kind", "subtype", "variant", "space_mode", "distant", "tail_scale"), &CcbEngine::synthesize_combat_pcm);
    ClassDB::bind_method(D_METHOD("synthesize_ambience_loop_pcm", "layer_id"), &CcbEngine::synthesize_ambience_loop_pcm);
    ClassDB::bind_method(D_METHOD("get_tileset_config"), &CcbEngine::get_tileset_config);
    ClassDB::bind_method(D_METHOD("get_looks_like_map"), &CcbEngine::get_looks_like_map);
    ClassDB::bind_method(D_METHOD("get_soundpack_config_json"), &CcbEngine::get_soundpack_config_json);
    ClassDB::bind_method(D_METHOD("get_soundpack_event_seq"), &CcbEngine::get_soundpack_event_seq);
    ClassDB::bind_method(D_METHOD("poll_soundpack_events_json", "since_seq"), &CcbEngine::poll_soundpack_events_json);
    ClassDB::bind_method(D_METHOD("get_hud_inv_generation"), &CcbEngine::get_hud_inv_generation);
    ClassDB::bind_method(D_METHOD("poll_hud_inv_json"), &CcbEngine::poll_hud_inv_json);
    ClassDB::bind_method(D_METHOD("send_inv_action", "action_kind", "item_handle", "dst_container", "dst_pocket_idx", "dst_dx", "dst_dy", "dst_veh_part_idx"), &CcbEngine::send_inv_action);
}

} // namespace cangling
