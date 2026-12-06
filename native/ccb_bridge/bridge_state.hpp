#pragma once

#include "ccb_bridge_api.h"
#include "bridge_craft_preview.hpp"
#include "creator_view.hpp"

#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <exception>
#include <mutex>
#include <string>
#include <vector>

class Creature;

namespace ccb_bridge {

inline uint32_t creature_render_uid(const Creature &creature, bool is_player) {
    if (is_player) return 1u;
    const auto uid = static_cast<uint32_t>((reinterpret_cast<uintptr_t>(&creature) >> 3) ^ 0x9E3779B9u);
    return uid != 0u ? uid : 2u;
}

struct ShutdownException : public std::exception {
    const char *what() const noexcept override { return "ccb_bridge shutdown requested"; }
};

enum class HostEventKind {
    Key,
    TextInput,
    ImeEdit,
    Mouse,
    Resize,
    Refresh3D,
    InvAction,
    Shutdown
};

struct HostEvent {
    HostEventKind kind = HostEventKind::Key;
    int key_code = 0;
    std::string utf8_text;
    bool ctrl = false;
    bool alt = false;
    bool shift = false;
    int mouse_action = 0;
    int cell_x = 0;
    int cell_y = 0;
    int wheel = 0;
    int cols = 0;
    int rows = 0;
    int inv_action_kind = 0;
    uint64_t inv_item_handle = 0;
    uint64_t inv_dst_container = 0;
    int inv_dst_pocket = -1;
    int inv_dst_dx = 0;
    int inv_dst_dy = 0;
    int inv_dst_veh_part = -1;
};

struct TermSnapshot {
    CcbTermHeader header{};
    std::vector<CcbTermCell> cells;
    std::vector<CcbTermWindow> windows;
};

struct WorldSnapshot {
    CcbWorldHeader header{};
    std::vector<CcbWorldTile> tiles;
    std::vector<char> strings;
    std::vector<CcbWorldCreature> creatures;
    std::vector<CcbWorldLight> lights;
    std::vector<CcbWorldPathPoint> path_points;
    std::vector<CcbWorldSct> sct_entries;
    std::string worn_csv;
    std::vector<uint8_t> minimap_rgba;
};

struct Scene3DSnapshot {
    CcbScene3DHeader header{};
    std::vector<CcbScene3DItem> items;
    std::vector<char> strings;
    std::vector<CcbScene3DLight> lights;
};

struct BridgeState {
    // Lifecycle
    std::atomic<bool> started{false};
    std::atomic<bool> running{false};
    std::atomic<bool> shutdown_requested{false};
    std::atomic<bool> waiting_resume{false};
    std::atomic<bool> resume_signal{false};
    std::atomic<uint64_t> generation{0};
    std::atomic<uint64_t> world_generation{0};
    std::atomic<int> map_zoom_steps{0};
    std::atomic<uint64_t> scene3d_generation{0};
    std::atomic<uint64_t> hud_inv_generation{0};
    std::atomic<int> capture_rad_x{22};
    std::atomic<int> capture_rad_y{16};
    std::atomic<bool> force_world_refresh{false};
    std::atomic<bool> force_inv_refresh{false};

    std::mutex status_mtx;
    std::string status_message = "idle";

    // Input queue
    std::mutex input_mtx;
    std::condition_variable input_cv;
    std::deque<HostEvent> input_queue;

    // Pending resize / logical terminal size
    std::atomic<int> term_cols{160};
    std::atomic<int> term_rows{45};

    // Resume condition variable (when CCB main menu exits to Core Pack Launcher)
    std::mutex resume_mtx;
    std::condition_variable resume_cv;

    // 16-color + 256-color RGBA palette (R | G<<8 | B<<16 | A<<24)
    std::array<uint32_t, 256> palette{};
    std::array<std::pair<short, short>, 256> color_pairs{};

    // Working screen buffer on CCB thread
    int work_cols = 0;
    int work_rows = 0;
    int work_terrain_x = 0;
    int work_terrain_y = 0;
    int work_terrain_w = 0;
    int work_terrain_h = 0;
    int work_cursor_x = 0;
    int work_cursor_y = 0;
    bool work_cursor_active = false;
    std::vector<CcbTermCell> work_cells;
    std::vector<CcbTermWindow> work_windows;
    std::vector<CcbTermCell> curses_layer; // persistent curses screen before ImTui overlay

    // Vanilla loading screen state (gfx/loading_screens/ artwork + tips + real-time steps)
    std::mutex loading_mtx;
    CcbLoadingState loading_state{};

    // Transient gunfire / muzzle flash / beam / explosion VFX ring buffer
    std::mutex vfx_mtx;
    std::deque<CcbWorldVfx> vfx_ring;
    std::atomic<uint64_t> next_vfx_id{1};

    // Real-time physical combat & world audio event ring buffer (gunshots, bursts, explosions, hits)
    std::mutex audio_mtx;
    std::deque<CcbAudioEvent> audio_ring;
    std::atomic<float> sound_effect_gain{1.0f};
    std::atomic<uint64_t> next_audio_id{1};
    std::atomic<uint64_t> next_burst_id{1};

    // Native Soundpack event ring buffer (100% CCB soundset.json / musicset.json playback via Godot)
    struct SoundpackEvent {
        uint64_t seq = 0;
        uint8_t kind = 0; // 0=oneshot, 1=ambient_start, 2=ambient_stop, 3=activity_start, 4=activity_stop, 5=stop_all
        int channel = -1;
        int volume = 100;
        int angle_deg = 0;
        int fade_ms = 0;
        int loops = 0;
        float pitch_min = 1.0f;
        float pitch_max = 1.0f;
        int8_t indoors = -1;
        int8_t night = -1;
        std::string id;
        std::string variant;
        std::string season;
    };
    std::mutex sp_audio_mtx;
    std::deque<SoundpackEvent> sp_audio_ring;
    std::atomic<uint64_t> next_sp_audio_seq{1};

    // Active burst synchronization context (set on CCB worker thread in generate_gun_sound, read in play_vfx / do_projectile_hit)
    uint64_t active_burst_id = 0;
    uint16_t active_shot_delay_ms = 0;
    uint16_t active_shot_rpm = 0;
    uint8_t  active_shot_index = 0;
    uint8_t  active_gun_caliber = CCB_CALIBER_DEFAULT;
    uint8_t  active_vfx_flags = 0;
    bool     active_tracer_emitted = false;
    std::chrono::steady_clock::time_point active_burst_origin_tp{};
    std::chrono::steady_clock::time_point active_shot_wall_tp{};

    // Published snapshots (locked only on swap/copy) + reusable worker-thread double buffers (zero heap churn!)
    std::mutex snap_mtx;
    TermSnapshot published_term;
    CreatorFrame published_creator;
    CraftPreviewStaging published_preview;
    WorldSnapshot published_world;
    Scene3DSnapshot published_scene3d;
    WorldSnapshot work_world;
    Scene3DSnapshot work_scene3d;
    std::string published_hud_inv_json;
    std::string work_hud_inv_json;
    bool last_hud_inv_valid = false;
    uint64_t inv_feedback_seq = 0;
    bool inv_feedback_ok = true;
    std::string inv_feedback_msg;
    uint64_t inv_inspect_seq = 0;
    std::string inv_inspect_handle;
    std::string inv_inspect_name;
    std::string inv_inspect_sprite;
    std::string inv_inspect_info;

    // Worker-thread change detection signatures (skip full 2D/3D world recapture during menu/sidebar-only updates!)
    uint64_t last_world_sig = 0;
    bool     last_world_valid = false;
    uint64_t last_scene3d_sig = 0;
    bool     last_scene3d_valid = false;
    uint64_t last_minimap_sig = 0;
    uint32_t minimap_seq_counter = 0;

    // Live Godot 3D renderer mode flags (zero cost when render3d_enabled == false)
    std::atomic<bool> render3d_enabled{false};
    std::atomic<bool> render3d_same_level_only{false};
    std::atomic<bool> render3d_refresh_requested{false};

    void set_status(const std::string &msg);
    std::string get_status();
    void push_vfx_event(uint8_t kind, int ox, int oy, int tx, int ty, int z,
                        float radius, float light_intensity, uint32_t color_rgba,
                        uint16_t arc_deg = 0, uint16_t delay_ms = 0,
                        uint8_t caliber_class = CCB_CALIBER_DEFAULT,
                        uint8_t shot_index = 0, uint8_t flags = 0);
    void push_audio_event(uint8_t kind, uint8_t subtype, int x, int y, int z,
                          float volume, float pan, float radius,
                          uint64_t burst_id = 0, uint16_t rpm = 0, uint16_t delay_ms = 0,
                          uint8_t shot_index = 0, uint8_t flags = 0);
    void push_soundpack_event(uint8_t kind, std::string_view id, std::string_view variant,
                              int volume, int angle_deg = 0, int channel = -1,
                              int fade_ms = 0, int loops = 0,
                              float pitch_min = 1.0f, float pitch_max = 1.0f,
                              int8_t indoors = -1, int8_t night = -1,
                              std::string_view season = {});
    bool has_recent_shot_context() const;
    void init_default_palette();
    uint32_t palette_rgba(int color_idx) const;
    void resize_work_buffers(int cols, int rows);
    void clear_work_buffers();
    void publish_frame();
};

BridgeState &state();

// Fast signature of live world + visible w_terrain curses state (skips redundant captures when only menus/sidebar update)
uint64_t compute_world_state_sig(bool has_terrain, int rad_x, int rad_y);

// Populates WorldSnapshot from live CCB game state (called on CCB thread during publish_frame)
void capture_world_snapshot(WorldSnapshot &out, uint64_t gen, bool has_terrain);

// Populates multi-Z Scene3DSnapshot using CCB's exact 3D renderer logic (called only when render3d_enabled)
void capture_scene3d_snapshot(Scene3DSnapshot &out, uint64_t gen, bool has_terrain);

// Populates live HUD + container/pocket/ground/vehicle JSON snapshot on CCB worker thread
bool capture_hud_inv_snapshot(std::string &out_json);

// Executes an atomic inventory/container transfer or equipment action on CCB worker thread
void execute_inv_action(const HostEvent &ev);

// Resize helper called from platform_input when HostEventKind::Resize arrives
void apply_host_resize(int cols, int rows);

} // namespace ccb_bridge
