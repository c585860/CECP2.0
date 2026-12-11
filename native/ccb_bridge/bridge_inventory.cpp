#include "bridge_state.hpp"

#include "activity_actor_definitions.h"
#include "avatar.h"
#include "avatar_action.h"
#include "bionics.h"
#include "bodypart.h"
#include "calendar.h"
#include "character.h"
#include "character_attire.h"
#include "character_martial_arts.h"
#include "coordinates.h"
#include "creature.h"
#include "display.h"
#include "effect.h"
#include "game.h"
#include "item.h"
#include "item_contents.h"
#include "item_location.h"
#include "item_pocket.h"
#include "itype.h"
#include "map.h"
#include "map_selector.h"
#include "messages.h"
#include "mutation.h"
#include "omdata.h"
#include "output.h"
#include "overmapbuffer.h"
#include "skill.h"
#include "units.h"
#include "veh_type.h"
#include "vehicle.h"
#include "vehicle_selector.h"
#include "vpart_position.h"
#include "weather.h"
#include "weather_type.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <list>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace ccb_bridge {

namespace {

enum SourceKind : int {
    SRC_WIELDED = 0,
    SRC_WORN    = 1,
    SRC_POCKET  = 2,
    SRC_GROUND  = 3,
    SRC_VEHICLE = 4
};

struct LiveItemRef {
    item *ptr = nullptr;
    item_location loc;
    int source_kind = SRC_POCKET;
    int dx = 0;
    int dy = 0;
    int veh_part_idx = -1;
};

struct LiveContainerRef {
    item *ptr = nullptr;
    item_location loc;
    std::vector<item_pocket *> pockets;
};

// Worker-thread only registries rebuilt on each snapshot capture
std::unordered_map<uint64_t, LiveItemRef> g_live_items;
std::unordered_map<uint64_t, LiveContainerRef> g_live_containers;

uint64_t ptr_handle(const item *it) {
    return static_cast<uint64_t>(reinterpret_cast<uintptr_t>(it));
}

void append_json_escaped(std::string &out, const std::string &s) {
    out.push_back('"');
    for (unsigned char c : s) {
        switch (c) {
            case '"':  out.append("\\\""); break;
            case '\\': out.append("\\\\"); break;
            case '\b': out.append("\\b"); break;
            case '\f': out.append("\\f"); break;
            case '\n': out.append("\\n"); break;
            case '\r': out.append("\\r"); break;
            case '\t': out.append("\\t"); break;
            default:
                if (c < 0x20u) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned int>(c));
                    out.append(buf);
                } else {
                    out.push_back(static_cast<char>(c));
                }
                break;
        }
    }
    out.push_back('"');
}

void append_kv_str(std::string &out, const char *k, const std::string &v, bool comma = true) {
    if (comma) out.push_back(',');
    out.push_back('"');
    out.append(k);
    out.append("\":");
    append_json_escaped(out, v);
}

void append_kv_i64(std::string &out, const char *k, int64_t v, bool comma = true) {
    if (comma) out.push_back(',');
    out.push_back('"');
    out.append(k);
    out.append("\":");
    out.append(std::to_string(v));
}

void append_kv_bool(std::string &out, const char *k, bool v, bool comma = true) {
    if (comma) out.push_back(',');
    out.push_back('"');
    out.append(k);
    out.append("\":");
    out.append(v ? "true" : "false");
}

bool is_item_ancestor_of(const item *possible_ancestor, const item *candidate, int depth = 0) {
    if (!possible_ancestor || !candidate || depth > 8) {
        return false;
    }
    if (possible_ancestor == candidate) {
        return true;
    }
    for (const item_pocket *pkt : possible_ancestor->get_contents().get_container_pockets()) {
        if (!pkt) continue;
        for (const item *child : pkt->all_items_top()) {
            if (is_item_ancestor_of(child, candidate, depth + 1)) {
                return true;
            }
        }
    }
    return false;
}

void notify_parent_chain_changed(item_location loc) {
    int guard = 0;
    while (loc && guard++ < 8) {
        if (item *it = loc.get_item()) {
            it->on_contents_changed();
        }
        if (!loc.has_parent()) {
            break;
        }
        loc = loc.parent_item();
    }
}

std::string item_sprite_id(const item &it) {
    if (it.is_corpse()) {
        return "corpse";
    }
    return it.typeId().str();
}

std::string safe_clean_name(const item &it) {
    std::string raw = it.tname(1, false);
    std::string clean = remove_color_tags(raw);
    if (clean.empty()) {
        clean = it.typeId().str();
    }
    return clean;
}

std::string pocket_restriction_hint(const pocket_data *pd) {
    if (!pd) return "";
    const auto &flags = pd->get_flag_restrictions();
    if (flags.empty()) return "";
    for (const auto &f : flags) {
        const std::string fs = f.str();
        if (fs == "BANK_NOTE_SHAPED") return "纸币";
        if (fs == "CREDIT_CARD_SHAPED") return "卡片";
        if (fs == "COIN_SHAPED") return "硬币";
        if (fs == "MAG_COMPACT" || fs == "MAG_BULKY") return "弹匣";
        if (fs == "SHEATH_KNIFE" || fs == "SHEATH_SWORD") return "刃鞘";
        if (fs == "BELT_CLIP") return "腰挂";
        if (fs == "GRENADE") return "手雷";
    }
    return "";
}

void serialize_item_node(std::string &out, item *it, const item_location &loc,
                         int source_kind, int dx, int dy, int veh_part_idx, int depth) {
    if (!it) {
        out.append("null");
        return;
    }
    const uint64_t h = ptr_handle(it);
    g_live_items[h] = LiveItemRef{it, loc, source_kind, dx, dy, veh_part_idx};

    const int64_t vol_ml = std::max<int64_t>(0, units::to_milliliter<int64_t>(it->volume()));
    const int64_t len_mm = std::max<int64_t>(0, units::to_millimeter<int64_t>(it->length()));
    const int64_t wt_g   = std::max<int64_t>(0, units::to_gram<int64_t>(it->weight()));
    const int64_t qty    = it->count_by_charges() ? std::max<int64_t>(1, it->charges) : 1;
    const bool is_armor  = it->is_armor();
    const bool is_liquid = it->made_of_from_type(phase_id::LIQUID);

    std::vector<item_pocket *> pockets;
    if (depth < 4) {
        pockets = it->get_contents().get_container_pockets();
    }
    const bool is_cont = !pockets.empty() || it->is_container();
    if (!pockets.empty()) {
        g_live_containers[h] = LiveContainerRef{it, loc, pockets};
    }

    out.push_back('{');
    append_kv_str(out, "h", std::to_string(h), false);
    append_kv_str(out, "id", it->typeId().str());
    append_kv_str(out, "sprite", item_sprite_id(*it));
    append_kv_str(out, "name", safe_clean_name(*it));
    append_kv_i64(out, "qty", qty);
    append_kv_i64(out, "vol_ml", vol_ml);
    append_kv_i64(out, "len_mm", len_mm);
    append_kv_i64(out, "wt_g", wt_g);
    const avatar &av = get_avatar();
    append_kv_bool(out, "is_armor", is_armor);
    append_kv_bool(out, "is_container", is_cont);
    append_kv_bool(out, "is_liquid", is_liquid);
    append_kv_i64(out, "source_kind", source_kind);
    append_kv_bool(out, "favorite", it->is_favorite);
    append_kv_bool(out, "can_use", (it->type && it->type->has_use()) || av.can_use(*it));
    append_kv_bool(out, "can_eat", it->is_comestible());
    append_kv_bool(out, "can_read", it->is_book());
    append_kv_bool(out, "can_reload", it->is_reloadable() || av.rate_action_reload(*it) != hint_rating::cant);
    append_kv_bool(out, "can_unload", av.rate_action_unload(*it) != hint_rating::cant);
    append_kv_bool(out, "can_disassemble", it->is_disassemblable());
    if (source_kind == SRC_WORN && is_armor) {
        const auto layers = it->get_layer();
        const char *layer_zh = "常规";
        if (!layers.empty()) {
            switch (layers.back()) {
                case layer_level::PERSONAL:  layer_zh = "贴身光环"; break;
                case layer_level::SKINTIGHT: layer_zh = "贴身"; break;
                case layer_level::NORMAL:    layer_zh = "常规"; break;
                case layer_level::WAIST:     layer_zh = "腰部"; break;
                case layer_level::OUTER:     layer_zh = "外层"; break;
                case layer_level::BELTED:    layer_zh = "背负"; break;
                case layer_level::AURA:      layer_zh = "护盾"; break;
                default:                     layer_zh = "常规"; break;
            }
        }
        append_kv_str(out, "layer", layer_zh);
        append_kv_i64(out, "coverage", it->get_avg_coverage());
        append_kv_i64(out, "warmth", it->get_warmth());
        int max_enc = 0;
        for (const bodypart_id &bp : av.get_all_body_parts()) {
            if (it->covers(bp)) {
                max_enc = std::max(max_enc, it->get_encumber(av, bp));
            }
        }
        append_kv_i64(out, "encumb", max_enc);
    }

    out.append(",\"pockets\":[");
    bool first_pkt = true;
    for (size_t pi = 0; pi < pockets.size(); ++pi) {
        item_pocket *pkt = pockets[pi];
        if (!pkt) continue;
        if (!first_pkt) out.push_back(',');
        first_pkt = false;

        const pocket_data *pd = pkt->get_pocket_data();
        const int64_t max_vol = std::max<int64_t>(0, units::to_milliliter<int64_t>(pkt->volume_capacity()));
        const int64_t rem_vol = std::max<int64_t>(0, units::to_milliliter<int64_t>(pkt->remaining_volume()));
        const int64_t used_vol = std::max<int64_t>(0, max_vol - rem_vol);
        const int64_t used_wt = std::max<int64_t>(0, units::to_gram<int64_t>(pkt->contains_weight()));
        const int64_t rem_wt  = std::max<int64_t>(0, units::to_gram<int64_t>(pkt->remaining_weight()));
        const int64_t max_wt  = pd ? std::max<int64_t>(0, units::to_gram<int64_t>(pd->max_contains_weight)) : (used_wt + rem_wt);
        const int64_t max_len = pd ? std::max<int64_t>(0, units::to_millimeter<int64_t>(pd->max_item_length)) : 0;

        std::string pname = remove_color_tags(pkt->get_name().translated());
        const std::string hint = pocket_restriction_hint(pd);
        if (!hint.empty()) {
            pname = hint;
        } else if (pname.empty()) {
            pname = pockets.size() == 1 ? "主隔层" : ("口袋#" + std::to_string(pi + 1));
        }

        out.push_back('{');
        append_kv_i64(out, "idx", static_cast<int64_t>(pi), false);
        append_kv_str(out, "name", pname);
        append_kv_str(out, "hint", hint);
        append_kv_i64(out, "max_vol_ml", max_vol);
        append_kv_i64(out, "rem_vol_ml", rem_vol);
        append_kv_i64(out, "used_vol_ml", used_vol);
        append_kv_i64(out, "max_wt_g", max_wt);
        append_kv_i64(out, "rem_wt_g", rem_wt);
        append_kv_i64(out, "used_wt_g", used_wt);
        append_kv_i64(out, "max_len_mm", max_len);
        append_kv_bool(out, "rigid", pkt->rigid());
        append_kv_bool(out, "sealed", pkt->sealed());
        append_kv_bool(out, "holster", pkt->is_holster());
        append_kv_bool(out, "watertight", pkt->watertight());
        append_kv_i64(out, "moves", pkt->moves());

        out.append(",\"items\":[");
        bool first_child = true;
        int child_count = 0;
        for (item *child : pkt->all_items_top()) {
            if (!child) continue;
            if (++child_count > 120) break;
            if (!first_child) out.push_back(',');
            first_child = false;
            item_location child_loc(loc, child);
            serialize_item_node(out, child, child_loc, SRC_POCKET, dx, dy, veh_part_idx, depth + 1);
        }
        out.append("]}");
    }
    out.append("]}");
}

void set_feedback(bool ok, const std::string &msg) {
    auto &st = state();
    st.inv_feedback_seq += 1;
    st.inv_feedback_ok = ok;
    st.inv_feedback_msg = msg;
}

const char *dir_label_zh(int dx, int dy) {
    if (dx == 0 && dy == 0) return "脚下";
    if (dx == 0 && dy == -1) return "北";
    if (dx == 1 && dy == -1) return "东北";
    if (dx == 1 && dy == 0) return "东";
    if (dx == 1 && dy == 1) return "东南";
    if (dx == 0 && dy == 1) return "南";
    if (dx == -1 && dy == 1) return "西南";
    if (dx == -1 && dy == 0) return "西";
    if (dx == -1 && dy == -1) return "西北";
    return "附近";
}

int octant_from_delta(int dx, int dy) {
    // 0=NW, 1=N, 2=NE, 3=W, 4=E, 5=SW, 6=S, 7=SE
    const double ang = std::atan2(static_cast<double>(dy), static_cast<double>(dx)); // -pi..pi, 0=E, -pi/2=N
    const double deg = ang * (180.0 / 3.14159265358979323846);
    if (deg >= -157.5 && deg < -112.5) return 0; // NW
    if (deg >= -112.5 && deg < -67.5)  return 1; // N
    if (deg >= -67.5  && deg < -22.5)  return 2; // NE
    if (deg >= -22.5  && deg < 22.5)   return 4; // E
    if (deg >= 22.5   && deg < 67.5)   return 7; // SE
    if (deg >= 67.5   && deg < 112.5)  return 6; // S
    if (deg >= 112.5  && deg < 157.5)  return 5; // SW
    return 3; // W
}

const char *wind_dir_zh(int deg) {
    const int d = ((deg % 360) + 360) % 360;
    if (d < 23 || d >= 338) return "北风";
    if (d < 68)  return "东北风";
    if (d < 113) return "东风";
    if (d < 158) return "东南风";
    if (d < 203) return "南风";
    if (d < 248) return "西南风";
    if (d < 293) return "西风";
    return "西北风";
}

const char *moon_phase_zh(moon_phase mp) {
    switch (mp) {
        case MOON_NEW:              return "新月";
        case MOON_WAXING_CRESCENT:  return "峨眉月";
        case MOON_HALF_MOON_WAXING: return "上弦月";
        case MOON_WAXING_GIBBOUS:   return "盈凸月";
        case MOON_FULL:             return "满月";
        case MOON_WANING_GIBBOUS:   return "亏凸月";
        case MOON_HALF_MOON_WANING: return "下弦月";
        case MOON_WANING_CRESCENT:  return "残月";
        default:                    return "未知";
    }
}

const char *light_level_zh(float lv) {
    if (lv >= 12.0f) return "明亮";
    if (lv >= 5.0f)  return "较亮";
    if (lv >= 2.0f)  return "昏暗";
    if (lv >= 0.8f)  return "微光";
    return "黑暗";
}

} // namespace

bool capture_hud_inv_snapshot(std::string &out_json) {
    if (!g || !g->w_terrain) {
        g_live_items.clear();
        g_live_containers.clear();
        out_json = "{\"valid\":false}";
        return false;
    }

    avatar &u = get_avatar();
    map &here = get_map();
    auto &st = state();
    const tripoint_bub_ms upos = u.pos_bub();

    g_live_items.clear();
    g_live_containers.clear();

    out_json.clear();
    out_json.reserve(40960);
    out_json.push_back('{');
    append_kv_bool(out_json, "valid", true, false);
    append_kv_i64(out_json, "turn", to_turns<int64_t>(calendar::turn - calendar::turn_zero));

    // Action feedback
    out_json.append(",\"feedback\":{");
    append_kv_i64(out_json, "seq", static_cast<int64_t>(st.inv_feedback_seq), false);
    append_kv_bool(out_json, "ok", st.inv_feedback_ok);
    append_kv_str(out_json, "msg", st.inv_feedback_msg);
    out_json.push_back('}');

    // Native Item Detail inspection snapshot (full CCB item::info(true) with color markup)
    out_json.append(",\"inspected\":{");
    append_kv_i64(out_json, "seq", static_cast<int64_t>(st.inv_inspect_seq), false);
    append_kv_str(out_json, "h", st.inv_inspect_handle);
    append_kv_str(out_json, "name", st.inv_inspect_name);
    append_kv_str(out_json, "sprite", st.inv_inspect_sprite);
    append_kv_str(out_json, "info", st.inv_inspect_info);
    out_json.push_back('}');

    // HUD status, attributes, environment, and compass
    const int mins = to_minutes<int>(time_past_midnight(calendar::turn));
    const int hh = (mins / 60) % 24;
    const int mm = mins % 60;
    const int day = day_of_season<int>(calendar::turn) + 1;
    static constexpr const char *kSeasonZh[4] = {"春", "夏", "秋", "冬"};
    const int sidx = std::clamp(static_cast<int>(season_of_year(calendar::turn)), 0, 3);
    char time_buf[64];
    std::snprintf(time_buf, sizeof(time_buf), "%s 第%d天 %02d:%02d", kSeasonZh[sidx], day, hh, mm);

    auto &wman = get_weather();
    std::string weather_name;
    if (wman.weather_id.is_valid()) {
        weather_name = remove_color_tags(wman.weather_id->name.translated());
    }
    if (weather_name.empty()) {
        weather_name = wman.weather_id.str();
    }

    std::string loc_name;
    const oter_id &ot = overmap_buffer.ter(u.pos_abs_omt());
    if (ot.is_valid()) {
        loc_name = remove_color_tags(ot->get_name(om_vision_level::full));
    }
    if (loc_name.empty()) loc_name = "荒野";

    const int temp_c = static_cast<int>(std::lround(units::to_celsius(wman.get_temperature(upos))));
    const float amb_light = here.ambient_light_at(upos);
    const std::string style_name = remove_color_tags(u.martial_arts_data->selected_style_name(u));
    const char *mmode = u.is_running() ? "奔跑" : (u.is_crouching() ? "潜行" : "步行");

    out_json.append(",\"hud\":{");
    append_kv_str(out_json, "name", u.get_name(), false);
    append_kv_str(out_json, "move_mode", mmode);
    append_kv_i64(out_json, "safe_mode", static_cast<int64_t>(g->safe_mode));
    append_kv_i64(out_json, "speed", u.get_speed());
    append_kv_i64(out_json, "moves", u.get_moves());
    append_kv_i64(out_json, "stamina", u.get_stamina());
    append_kv_i64(out_json, "stamina_max", std::max(1, u.get_stamina_max()));
    append_kv_i64(out_json, "focus", u.get_focus());
    append_kv_i64(out_json, "pain", u.get_pain());
    append_kv_i64(out_json, "morale", u.get_morale_level());
    append_kv_i64(out_json, "hunger", u.get_hunger());
    append_kv_i64(out_json, "thirst", u.get_thirst());
    append_kv_i64(out_json, "sleepiness", u.get_sleepiness());
    append_kv_i64(out_json, "weariness", u.weariness_level());
    append_kv_i64(out_json, "kcal", u.get_stored_kcal());
    append_kv_i64(out_json, "str", u.get_str());
    append_kv_i64(out_json, "str_base", u.get_str_base());
    append_kv_i64(out_json, "dex", u.get_dex());
    append_kv_i64(out_json, "dex_base", u.get_dex_base());
    append_kv_i64(out_json, "int", u.get_int());
    append_kv_i64(out_json, "int_base", u.get_int_base());
    append_kv_i64(out_json, "per", u.get_per());
    append_kv_i64(out_json, "per_base", u.get_per_base());
    append_kv_i64(out_json, "power_kj", units::to_kilojoule(u.get_power_level()));
    append_kv_i64(out_json, "max_power_kj", units::to_kilojoule(u.get_max_power_level()));
    append_kv_str(out_json, "style", style_name.empty() ? "无流派" : style_name);
    append_kv_i64(out_json, "weight_g", std::max<int64_t>(0, units::to_gram<int64_t>(u.weight_carried())));
    append_kv_i64(out_json, "weight_cap_g", std::max<int64_t>(1, units::to_gram<int64_t>(u.weight_capacity())));
    append_kv_i64(out_json, "vol_ml", std::max<int64_t>(0, units::to_milliliter<int64_t>(u.volume_carried())));
    append_kv_i64(out_json, "vol_cap_ml", std::max<int64_t>(0, units::to_milliliter<int64_t>(u.volume_capacity())));
    append_kv_str(out_json, "time_str", time_buf);
    append_kv_str(out_json, "weather_str", weather_name);
    append_kv_str(out_json, "location", loc_name);
    append_kv_str(out_json, "light_str", light_level_zh(amb_light));
    append_kv_str(out_json, "moon_str", moon_phase_zh(get_moon_phase(calendar::turn)));
    append_kv_i64(out_json, "temp_c", temp_c);
    append_kv_i64(out_json, "wind_speed", wman.windspeed);
    append_kv_str(out_json, "wind_dir", wman.windspeed <= 2 ? "无风" : wind_dir_zh(wman.winddirection));
    append_kv_i64(out_json, "radiation", u.get_rad());
    append_kv_i64(out_json, "pkill", u.get_painkiller());
    append_kv_i64(out_json, "stim", u.get_stim());
    append_kv_i64(out_json, "eyes_env", u.get_env_resist(body_part_eyes.id()));
    append_kv_i64(out_json, "mouth_env", u.get_env_resist(body_part_mouth.id()));
    append_kv_i64(out_json, "eyes_encumb", u.encumb(body_part_eyes.id()));
    append_kv_i64(out_json, "mouth_encumb", u.encumb(body_part_mouth.id()));
    append_kv_i64(out_json, "hands_encumb", u.encumb(body_part_hand_l.id()));
    append_kv_i64(out_json, "feet_encumb", u.encumb(body_part_foot_l.id()));

    // 6 core body parts HP + per-limb medical status
    static const efftype_id kEffBleed("bleed");
    static const efftype_id kEffBite("bite");
    static const efftype_id kEffInfected("infected");
    static const efftype_id kEffBandaged("bandaged");
    static const efftype_id kEffDisinfected("disinfected");
    struct PartSpec {
        const bodypart_str_id *bp;
        const char *id;
        const char *label;
    };
    const std::array<PartSpec, 6> parts = {{
        {&body_part_head,  "head",  "头部"},
        {&body_part_torso, "torso", "躯干"},
        {&body_part_arm_l, "arm_l", "左臂"},
        {&body_part_arm_r, "arm_r", "右臂"},
        {&body_part_leg_l, "leg_l", "左腿"},
        {&body_part_leg_r, "leg_r", "右腿"}
    }};
    out_json.append(",\"parts\":[");
    for (size_t i = 0; i < parts.size(); ++i) {
        if (i > 0) out_json.push_back(',');
        const bodypart_id bpid = parts[i].bp->id();
        out_json.push_back('{');
        append_kv_str(out_json, "id", parts[i].id, false);
        append_kv_str(out_json, "label", parts[i].label);
        append_kv_i64(out_json, "hp", u.get_part_hp_cur(bpid));
        append_kv_i64(out_json, "max", std::max(1, u.get_part_hp_max(bpid)));
        append_kv_i64(out_json, "encumb", u.encumb(bpid));
        append_kv_i64(out_json, "temp_c", static_cast<int64_t>(std::lround(units::to_celsius(u.get_part_temp_cur(bpid)))));
        append_kv_i64(out_json, "wet_pct", static_cast<int64_t>(std::lround(u.get_part_wetness_percentage(bpid) * 100.0f)));
        append_kv_i64(out_json, "bleed", kEffBleed.is_valid() ? std::max(0, u.get_effect_int(kEffBleed, bpid)) : 0);
        append_kv_i64(out_json, "bite", (kEffBite.is_valid() && u.has_effect(kEffBite, bpid)) ? 1 : 0);
        append_kv_i64(out_json, "infected", (kEffInfected.is_valid() && u.has_effect(kEffInfected, bpid)) ? 1 : 0);
        append_kv_i64(out_json, "bandaged", (kEffBandaged.is_valid() && u.has_effect(kEffBandaged, bpid)) ? 1 : 0);
        append_kv_i64(out_json, "disinfected", (kEffDisinfected.is_valid() && u.has_effect(kEffDisinfected, bpid)) ? 1 : 0);
        append_kv_i64(out_json, "broken", u.is_limb_broken(bpid) ? 1 : 0);
        out_json.push_back('}');
    }
    out_json.push_back(']');

    // Character Skills (sorted by level desc, then name)
    struct SkillRow {
        std::string id;
        std::string name;
        int level;
        int theory;
        int progress;
    };
    std::vector<SkillRow> skill_rows;
    const SkillLevelMap smap = u.get_all_skills();
    for (const auto &kv : smap) {
        if (!kv.first.is_valid()) continue;
        const Skill &sk = kv.first.obj();
        const int lv = kv.second.level();
        const int th = kv.second.knowledgeLevel();
        const int ex = std::clamp(kv.second.exercise(false), 0, 99);
        skill_rows.push_back(SkillRow{kv.first.str(), remove_color_tags(sk.name()), lv, th, ex});
    }
    std::sort(skill_rows.begin(), skill_rows.end(), [](const SkillRow &a, const SkillRow &b) {
        if (a.level != b.level) return a.level > b.level;
        if (a.theory != b.theory) return a.theory > b.theory;
        return a.name < b.name;
    });
    out_json.append(",\"skills\":[");
    for (size_t i = 0; i < skill_rows.size(); ++i) {
        if (i > 0) out_json.push_back(',');
        out_json.push_back('{');
        append_kv_str(out_json, "id", skill_rows[i].id, false);
        append_kv_str(out_json, "name", skill_rows[i].name);
        append_kv_i64(out_json, "level", skill_rows[i].level);
        append_kv_i64(out_json, "theory", skill_rows[i].theory);
        append_kv_i64(out_json, "progress", skill_rows[i].progress);
        out_json.push_back('}');
    }
    out_json.push_back(']');

    // Traits & Mutations
    out_json.append(",\"traits\":[");
    bool first_tr = true;
    for (const trait_id &tid : u.get_mutations(false)) {
        if (!tid.is_valid()) continue;
        if (!first_tr) out_json.push_back(',');
        first_tr = false;
        out_json.push_back('{');
        append_kv_str(out_json, "name", remove_color_tags(tid->name()), false);
        append_kv_bool(out_json, "active", u.has_active_mutation(tid));
        out_json.push_back('}');
    }
    out_json.push_back(']');

    // Installed Bionics (CBMs)
    out_json.append(",\"bionics\":[");
    bool first_bio = true;
    for (const bionic_id &bid : u.get_bionics()) {
        if (!bid.is_valid()) continue;
        if (!first_bio) out_json.push_back(',');
        first_bio = false;
        out_json.push_back('{');
        append_kv_str(out_json, "name", remove_color_tags(bid->name.translated()), false);
        append_kv_bool(out_json, "active", u.has_active_bionic(bid));
        out_json.push_back('}');
    }
    out_json.push_back(']');

    // Active Status Effects
    out_json.append(",\"effects\":[");
    bool first_eff = true;
    for (const effect &eff : u.get_effects()) {
        const std::string ename = remove_color_tags(eff.disp_name());
        if (ename.empty()) continue;
        if (!first_eff) out_json.push_back(',');
        first_eff = false;
        out_json.push_back('{');
        append_kv_str(out_json, "name", ename, false);
        append_kv_str(out_json, "desc", remove_color_tags(eff.disp_short_desc()));
        out_json.push_back('}');
    }
    out_json.push_back(']');

    // Live 8-direction tactical compass (visible creatures sorted by distance)
    struct CompassEntry {
        int dir;
        int dist;
        std::string name;
        const char *att;
    };
    std::vector<CompassEntry> comp;
    for (const Creature *cr : u.get_visible_creatures(60)) {
        if (!cr || cr == &u) continue;
        const tripoint_bub_ms cp = cr->pos_bub();
        const int dx = cp.x() - upos.x();
        const int dy = cp.y() - upos.y();
        if (dx == 0 && dy == 0) continue;
        const int dist = std::max(std::abs(dx), std::abs(dy));
        const Creature::Attitude att = cr->attitude_to(u);
        const char *att_s = (att == Creature::Attitude::HOSTILE) ? "hostile"
                          : (att == Creature::Attitude::FRIENDLY) ? "friendly" : "neutral";
        comp.push_back(CompassEntry{octant_from_delta(dx, dy), dist, remove_color_tags(cr->disp_name()), att_s});
    }
    std::sort(comp.begin(), comp.end(), [](const CompassEntry &a, const CompassEntry &b) {
        return a.dist < b.dist;
    });
    out_json.append(",\"compass\":[");
    const size_t comp_n = std::min<size_t>(comp.size(), 24);
    for (size_t i = 0; i < comp_n; ++i) {
        if (i > 0) out_json.push_back(',');
        out_json.push_back('{');
        append_kv_i64(out_json, "dir", comp[i].dir, false);
        append_kv_i64(out_json, "dist", comp[i].dist);
        append_kv_str(out_json, "name", comp[i].name);
        append_kv_str(out_json, "att", comp[i].att);
        out_json.push_back('}');
    }
    out_json.push_back(']');

    // Recent messages (preserve semantic severity & category before stripping color tags)
    const auto recent = Messages::recent_messages(40);
    auto classify_msg = [](const std::string &raw, const std::string &clean,
                           const char *&out_sev, const char *&out_cat) {
        if (raw.find("color_light_red") != std::string::npos ||
            raw.find("color_red") != std::string::npos) {
            out_sev = "bad";
        } else if (raw.find("color_yellow") != std::string::npos ||
                   raw.find("color_brown") != std::string::npos) {
            out_sev = "warn";
        } else if (raw.find("color_light_green") != std::string::npos ||
                   raw.find("color_green") != std::string::npos) {
            out_sev = "good";
        } else {
            out_sev = "info";
        }

        if (clean.find("「") != std::string::npos || clean.find("喊") != std::string::npos ||
            clean.find("说") != std::string::npos || clean.find("广播") != std::string::npos ||
            clean.find("下令") != std::string::npos || clean.find("怒吼") != std::string::npos) {
            out_cat = "speech";
        } else if (clean.find("命中") != std::string::npos || clean.find("伤害") != std::string::npos ||
                   clean.find("击毙") != std::string::npos || clean.find("开火") != std::string::npos ||
                   clean.find("流血") != std::string::npos || clean.find("暴击") != std::string::npos ||
                   clean.find("斩首") != std::string::npos || std::strcmp(out_sev, "bad") == 0) {
            out_cat = "combat";
        } else if (clean.find("拾取") != std::string::npos || clean.find("获得") != std::string::npos ||
                   clean.find("装备") != std::string::npos || clean.find("背包") != std::string::npos ||
                   clean.find("建成") != std::string::npos || clean.find("制作") != std::string::npos) {
            out_cat = "loot";
        } else {
            out_cat = "system";
        }
    };
    out_json.append(",\"messages\":[");
    for (size_t i = 0; i < recent.size(); ++i) {
        if (i > 0) out_json.push_back(',');
        const std::string clean_txt = remove_color_tags(recent[i].second);
        const char *sev = "info";
        const char *cat = "system";
        classify_msg(recent[i].second, clean_txt, sev, cat);
        out_json.push_back('{');
        append_kv_str(out_json, "ts", remove_color_tags(recent[i].first), false);
        append_kv_str(out_json, "text", clean_txt);
        append_kv_str(out_json, "sev", sev);
        append_kv_str(out_json, "cat", cat);
        out_json.push_back('}');
    }
    out_json.push_back(']');

    // Live Vehicle Driving Telemetry (for native speedometer / dashboard HUD)
    out_json.append(",\"vehicle\":{");
    vehicle *driven_veh = display::vehicle_driven(u);
    if (driven_veh != nullptr) {
        static const itype_id kFuelBattery("battery");
        static const itype_id kFuelMuscle("muscle");
        const int cur_spd = static_cast<int>(std::llround(convert_velocity(driven_veh->velocity, VU_VEHICLE)));
        const int cruise_spd = static_cast<int>(std::llround(convert_velocity(driven_veh->cruise_velocity, VU_VEHICLE)));
        const int safe_spd = static_cast<int>(std::llround(convert_velocity(driven_veh->safe_velocity(here), VU_VEHICLE)));
        const int max_spd = static_cast<int>(std::llround(convert_velocity(driven_veh->max_velocity(here), VU_VEHICLE)));
        const double strain_val = static_cast<double>(driven_veh->strain(here));
        const int strain_pct = static_cast<int>(std::llround(std::clamp(strain_val, 0.0, 2.0) * 100.0));
        const int heading_deg = static_cast<int>(std::llround(units::to_degrees(driven_veh->face.dir())));

        itype_id fuel_type = itype_id::NULL_ID();
        for (const int ep : driven_veh->engines) {
            const vehicle_part &vp = driven_veh->part(ep);
            if (driven_veh->is_engine_on(vp) &&
                !driven_veh->is_perpetual_type(vp) &&
                !driven_veh->is_engine_type(vp, kFuelBattery) &&
                !driven_veh->is_engine_type(vp, kFuelMuscle)) {
                fuel_type = vp.fuel_current();
            }
        }
        int fuel_pct = -1;
        if (!fuel_type.is_null()) {
            const int64_t max_f = driven_veh->fuel_capacity(here, fuel_type);
            if (max_f > 0) {
                fuel_pct = static_cast<int>(std::clamp<int64_t>(driven_veh->fuel_left(here, fuel_type) * 100 / max_f, 0, 100));
            }
        }
        int bat_pct = -1;
        const int64_t max_b = driven_veh->fuel_capacity(here, kFuelBattery);
        if (max_b > 0) {
            bat_pct = static_cast<int>(std::clamp<int64_t>(driven_veh->fuel_left(here, kFuelBattery) * 100 / max_b, 0, 100));
        }

        append_kv_bool(out_json, "active", true, false);
        append_kv_str(out_json, "name", remove_color_tags(driven_veh->name));
        append_kv_i64(out_json, "speed", cur_spd);
        append_kv_i64(out_json, "cruise", cruise_spd);
        append_kv_i64(out_json, "safe_speed", safe_spd);
        append_kv_i64(out_json, "max_speed", max_spd);
        append_kv_str(out_json, "unit", velocity_units(VU_VEHICLE));
        append_kv_bool(out_json, "skidding", driven_veh->skidding);
        append_kv_bool(out_json, "engine_on", driven_veh->engine_on);
        append_kv_bool(out_json, "lights_on", !driven_veh->lights().empty());
        append_kv_i64(out_json, "strain_pct", strain_pct);
        append_kv_str(out_json, "azimuth", driven_veh->face.to_string_azimuth_from_north());
        append_kv_i64(out_json, "heading_deg", heading_deg);
        append_kv_i64(out_json, "fuel_pct", fuel_pct);
        append_kv_i64(out_json, "battery_pct", bat_pct);
    } else {
        append_kv_bool(out_json, "active", false, false);
    }
    out_json.append("}}");

    // Wielded item
    out_json.append(",\"wielded\":");
    item_location wield_loc = u.get_wielded_item();
    if (wield_loc && wield_loc.get_item() != nullptr) {
        serialize_item_node(out_json, wield_loc.get_item(), wield_loc, SRC_WIELDED, 0, 0, -1, 0);
    } else {
        out_json.append("null");
    }

    // Worn items (and all their container pockets + nested contents)
    out_json.append(",\"worn\":[");
    std::vector<item_location> worn_locs = u.worn.top_items_loc(u);
    bool first_worn = true;
    for (item_location &wloc : worn_locs) {
        if (!wloc || wloc.get_item() == nullptr) continue;
        if (!first_worn) out_json.push_back(',');
        first_worn = false;
        serialize_item_node(out_json, wloc.get_item(), wloc, SRC_WORN, 0, 0, -1, 0);
    }
    out_json.push_back(']');

    // 3x3 surrounding ground tiles (center first, then cardinal & diagonal)
    static constexpr std::array<std::pair<int, int>, 9> kOffsets = {{
        {0, 0}, {0, -1}, {1, 0}, {0, 1}, {-1, 0},
        {1, -1}, {1, 1}, {-1, 1}, {-1, -1}
    }};

    out_json.append(",\"ground\":[");
    bool first_g = true;
    for (const auto &off : kOffsets) {
        const tripoint_bub_ms tp = upos + tripoint_rel_ms(off.first, off.second, 0);
        if (!here.inbounds(tp)) continue;
        map_stack mstack = here.i_at(tp);
        if (off.first != 0 || off.second != 0) {
            if (mstack.empty()) continue;
        }
        if (!first_g) out_json.push_back(',');
        first_g = false;
        const int64_t gmax = std::max<int64_t>(1000, units::to_milliliter<int64_t>(mstack.max_volume()));
        const int64_t gused = std::max<int64_t>(0, units::to_milliliter<int64_t>(mstack.stored_volume()));
        out_json.push_back('{');
        append_kv_i64(out_json, "dx", off.first, false);
        append_kv_i64(out_json, "dy", off.second);
        append_kv_str(out_json, "label", dir_label_zh(off.first, off.second));
        append_kv_i64(out_json, "used_vol_ml", gused);
        append_kv_i64(out_json, "max_vol_ml", gmax);
        out_json.append(",\"items\":[");
        bool first_gi = true;
        int gcount = 0;
        map_cursor mcur(&here, tp);
        for (item &git : mstack) {
            if (++gcount > 80) break;
            if (!first_gi) out_json.push_back(',');
            first_gi = false;
            item_location gloc(mcur, &git);
            serialize_item_node(out_json, &git, gloc, SRC_GROUND, off.first, off.second, -1, 1);
        }
        out_json.append("]}");
    }
    out_json.push_back(']');

    // Adjacent 3x3 vehicle cargo parts
    out_json.append(",\"vehicles\":[");
    bool first_v = true;
    for (const auto &off : kOffsets) {
        const tripoint_bub_ms tp = upos + tripoint_rel_ms(off.first, off.second, 0);
        if (!here.inbounds(tp)) continue;
        const optional_vpart_position vp = here.veh_at(tp);
        if (!vp) continue;
        const std::optional<vpart_reference> cargo_ref = vp->part_with_feature("CARGO", true);
        if (!cargo_ref) continue;
        vehicle &veh = cargo_ref->vehicle();
        const int p_idx = static_cast<int>(cargo_ref->part_index());
        vehicle_part &vpart = veh.part(p_idx);
        vehicle_stack vstack = veh.get_items(vpart);

        if (!first_v) out_json.push_back(',');
        first_v = false;
        const int64_t vmax = std::max<int64_t>(1000, units::to_milliliter<int64_t>(vstack.max_volume()));
        const int64_t vused = std::max<int64_t>(0, units::to_milliliter<int64_t>(vstack.stored_volume()));
        out_json.push_back('{');
        append_kv_i64(out_json, "dx", off.first, false);
        append_kv_i64(out_json, "dy", off.second);
        append_kv_i64(out_json, "part_idx", p_idx);
        append_kv_str(out_json, "dir_label", dir_label_zh(off.first, off.second));
        append_kv_str(out_json, "veh_name", remove_color_tags(veh.name));
        append_kv_str(out_json, "part_name", remove_color_tags(vpart.name()));
        append_kv_i64(out_json, "used_vol_ml", vused);
        append_kv_i64(out_json, "max_vol_ml", vmax);
        out_json.append(",\"items\":[");
        bool first_vi = true;
        int vcount = 0;
        vehicle_cursor vcur(veh, p_idx);
        for (item &vit : vstack) {
            if (++vcount > 80) break;
            if (!first_vi) out_json.push_back(',');
            first_vi = false;
            item_location vloc(vcur, &vit);
            serialize_item_node(out_json, &vit, vloc, SRC_VEHICLE, off.first, off.second, p_idx, 1);
        }
        out_json.append("]}");
    }
    out_json.append("]}");
    return true;
}

void execute_inv_action(const HostEvent &ev) {
    if (!g || !g->w_terrain) {
        set_feedback(false, "当前不在游戏世界中");
        return;
    }

    if (ev.inv_action_kind == CCB_INV_ACT_REFRESH) {
        set_feedback(true, "");
        return;
    }

    avatar &u = get_avatar();
    map &here = get_map();

    auto it_src = g_live_items.find(ev.inv_item_handle);
    if (it_src == g_live_items.end()) {
        set_feedback(false, "物品状态已变化，请重试");
        return;
    }
    LiveItemRef src = it_src->second;
    if (!src.ptr || !src.loc || src.loc.get_item() != src.ptr) {
        set_feedback(false, "物品位置已失效，请刷新");
        return;
    }

    const int act = ev.inv_action_kind;

    if (act == CCB_INV_ACT_TRANSFER_POCKET) {
        auto it_dst = g_live_containers.find(ev.inv_dst_container);
        if (it_dst == g_live_containers.end()) {
            set_feedback(false, "目标容器已失效");
            return;
        }
        LiveContainerRef dst = it_dst->second;
        if (!dst.ptr || !dst.loc || dst.loc.get_item() != dst.ptr) {
            set_feedback(false, "目标容器位置已失效");
            return;
        }
        if (dst.pockets.empty()) {
            set_feedback(false, "目标容器无可用隔层");
            return;
        }
        if (is_item_ancestor_of(src.ptr, dst.ptr)) {
            set_feedback(false, "无法将容器放入自身或子容器内");
            return;
        }

        // Reject if transferring a worn item without taking it off first
        if (src.source_kind == SRC_WORN) {
            const ret_val<void> can_off = u.can_takeoff(*src.ptr);
            if (!can_off.success()) {
                set_feedback(false, remove_color_tags(can_off.str()));
                return;
            }
        }

        // Smart pocket selection: try requested pocket first (if >= 0), and if auto (-1) or incompatible,
        // automatically try all other container pockets on dst (fixes multi-pocket items like wallets!).
        item_pocket *chosen_pkt = nullptr;
        std::string first_err;
        if (ev.inv_dst_pocket >= 0 && ev.inv_dst_pocket < static_cast<int>(dst.pockets.size())) {
            item_pocket *req_pkt = dst.pockets[static_cast<size_t>(ev.inv_dst_pocket)];
            if (req_pkt) {
                const ret_val<item_pocket::contain_code> can = req_pkt->can_contain(*src.ptr);
                if (can.success()) {
                    chosen_pkt = req_pkt;
                } else {
                    first_err = remove_color_tags(can.str());
                }
            }
        }
        if (!chosen_pkt) {
            for (size_t pi = 0; pi < dst.pockets.size(); ++pi) {
                if (static_cast<int>(pi) == ev.inv_dst_pocket) continue;
                item_pocket *cand = dst.pockets[pi];
                if (!cand) continue;
                const ret_val<item_pocket::contain_code> can = cand->can_contain(*src.ptr);
                if (can.success()) {
                    chosen_pkt = cand;
                    break;
                } else if (first_err.empty()) {
                    first_err = remove_color_tags(can.str());
                }
            }
        }
        if (!chosen_pkt) {
            if (first_err.empty()) first_err = "目标容器无法容纳此物品";
            set_feedback(false, first_err);
            return;
        }

        item_location src_parent = src.loc.has_parent() ? src.loc.parent_item() : item_location();
        item moved_copy = *src.ptr;
        const ret_val<item *> ins = chosen_pkt->insert_item(moved_copy);
        if (!ins.success()) {
            std::string reason = remove_color_tags(ins.str());
            if (reason.empty()) reason = "放入容器失败";
            set_feedback(false, reason);
            return;
        }

        // Remove from original location ONLY after insert succeeded (atomic!)
        if (src.source_kind == SRC_WIELDED) {
            u.remove_weapon();
        } else {
            src.loc.remove_item();
        }
        notify_parent_chain_changed(src_parent);
        notify_parent_chain_changed(dst.loc);
        u.invalidate_weight_carried_cache();
        const int move_cost = std::clamp(chosen_pkt->moves() / 2, 15, 100);
        u.mod_moves(-move_cost);
        set_feedback(true, "已放入 " + safe_clean_name(*dst.ptr));
        return;
    }

    if (act == CCB_INV_ACT_DROP_GROUND) {
        const int dx = std::clamp(ev.inv_dst_dx, -1, 1);
        const int dy = std::clamp(ev.inv_dst_dy, -1, 1);
        const tripoint_bub_ms dst_pos = u.pos_bub() + tripoint_rel_ms(dx, dy, 0);
        if (!here.inbounds(dst_pos)) {
            set_feedback(false, "目标位置越界");
            return;
        }
        if (src.source_kind == SRC_WORN) {
            std::list<item> res;
            if (!u.takeoff(src.loc, &res)) {
                set_feedback(false, "无法脱下该装备");
                return;
            }
            for (item &dropped : res) {
                here.add_item_or_charges(dst_pos, std::move(dropped));
            }
            u.invalidate_weight_carried_cache();
            set_feedback(true, "已脱下并放置到" + std::string(dir_label_zh(dx, dy)));
            return;
        }
        if (src.source_kind == SRC_WIELDED) {
            item dropped = u.remove_weapon();
            here.add_item_or_charges(dst_pos, std::move(dropped));
            u.invalidate_weight_carried_cache();
            u.mod_moves(-20);
            set_feedback(true, "已放下手持物品");
            return;
        }
        item_location src_parent = src.loc.has_parent() ? src.loc.parent_item() : item_location();
        item moved_copy = *src.ptr;
        src.loc.remove_item();
        notify_parent_chain_changed(src_parent);
        here.add_item_or_charges(dst_pos, std::move(moved_copy));
        u.invalidate_weight_carried_cache();
        u.mod_moves(-25);
        set_feedback(true, "已放置到" + std::string(dir_label_zh(dx, dy)));
        return;
    }

    if (act == CCB_INV_ACT_WIELD) {
        if (src.source_kind == SRC_WIELDED) {
            set_feedback(true, "已手持该物品");
            return;
        }
        const ret_val<void> cw = u.can_wield(*src.ptr);
        if (!cw.success()) {
            std::string reason = remove_color_tags(cw.str());
            if (reason.empty()) reason = "无法手持该物品";
            set_feedback(false, reason);
            return;
        }
        if (u.wield(src.loc)) {
            u.invalidate_weight_carried_cache();
            set_feedback(true, "已切换手持物品");
        } else {
            set_feedback(false, "手持物品失败");
        }
        return;
    }

    if (act == CCB_INV_ACT_WEAR) {
        if (src.source_kind == SRC_WORN) {
            set_feedback(true, "已穿戴该物品");
            return;
        }
        if (!src.ptr->is_armor()) {
            set_feedback(false, "该物品无法穿戴");
            return;
        }
        item_location src_parent = src.loc.has_parent() ? src.loc.parent_item() : item_location();
        item to_wear = *src.ptr;
        const auto res = u.wear_item(to_wear, false, true, true, true);
        if (!res.has_value()) {
            set_feedback(false, "无法穿戴该装备");
            return;
        }
        if (src.source_kind == SRC_WIELDED) {
            u.remove_weapon();
        } else {
            src.loc.remove_item();
            notify_parent_chain_changed(src_parent);
        }
        u.invalidate_weight_carried_cache();
        u.mod_moves(-50);
        set_feedback(true, "已穿戴 " + safe_clean_name(to_wear));
        return;
    }

    if (act == CCB_INV_ACT_TAKEOFF) {
        if (src.source_kind != SRC_WORN) {
            set_feedback(false, "该物品未穿戴");
            return;
        }
        std::list<item> res;
        if (!u.takeoff(src.loc, &res)) {
            set_feedback(false, "无法脱下该装备");
            return;
        }
        const tripoint_bub_ms dst_pos = u.pos_bub();
        for (item &dropped : res) {
            here.add_item_or_charges(dst_pos, std::move(dropped));
        }
        u.invalidate_weight_carried_cache();
        set_feedback(true, "已脱下装备到脚下");
        return;
    }

    if (act == CCB_INV_ACT_TRANSFER_VEH) {
        const int dx = std::clamp(ev.inv_dst_dx, -1, 1);
        const int dy = std::clamp(ev.inv_dst_dy, -1, 1);
        const tripoint_bub_ms tp = u.pos_bub() + tripoint_rel_ms(dx, dy, 0);
        const optional_vpart_position vp = here.veh_at(tp);
        if (!vp) {
            set_feedback(false, "目标位置无载具");
            return;
        }
        vehicle &veh = vp->vehicle();
        if (ev.inv_dst_veh_part < 0 || ev.inv_dst_veh_part >= veh.part_count()) {
            set_feedback(false, "载具货箱索引无效");
            return;
        }
        vehicle_part &vpart = veh.part(ev.inv_dst_veh_part);
        vehicle_stack vstack = veh.get_items(vpart);
        if (src.ptr->volume() > vstack.free_volume()) {
            set_feedback(false, "载具货箱剩余容积不足");
            return;
        }
        item_location src_parent = src.loc.has_parent() ? src.loc.parent_item() : item_location();
        item moved_copy = *src.ptr;
        const auto added = veh.add_item(here, vpart, moved_copy);
        if (!added.has_value()) {
            set_feedback(false, "无法放入载具货箱");
            return;
        }
        if (src.source_kind == SRC_WIELDED) {
            u.remove_weapon();
        } else {
            src.loc.remove_item();
            notify_parent_chain_changed(src_parent);
        }
        u.invalidate_weight_carried_cache();
        u.mod_moves(-40);
        set_feedback(true, "已放入载具 " + remove_color_tags(vpart.name()));
        return;
    }

    if (act == CCB_INV_ACT_USE) {
        const std::string nm = safe_clean_name(*src.ptr);
        avatar_action::use_item(u, src.loc);
        u.invalidate_weight_carried_cache();
        set_feedback(true, "已使用 " + nm);
        return;
    }

    if (act == CCB_INV_ACT_EAT) {
        const std::string nm = safe_clean_name(*src.ptr);
        avatar_action::eat(u, src.loc);
        u.invalidate_weight_carried_cache();
        set_feedback(true, "已食用/使用 " + nm);
        return;
    }

    if (act == CCB_INV_ACT_READ) {
        const std::string nm = safe_clean_name(*src.ptr);
        if (u.read(src.loc)) {
            set_feedback(true, "开始阅读 " + nm);
        } else {
            set_feedback(false, "当前无法阅读 " + nm);
        }
        return;
    }

    if (act == CCB_INV_ACT_RELOAD) {
        const std::string nm = safe_clean_name(*src.ptr);
        if (u.rate_action_reload(*src.ptr) == hint_rating::cant) {
            set_feedback(false, "无法装弹/充电：" + nm);
            return;
        }
        item_location loc = src.loc;
        if (!u.has_item(*loc)) {
            loc = loc.obtain(u);
            if (!loc) {
                set_feedback(false, "无法拿取物品：" + nm);
                return;
            }
        }
        item::reload_option opt = u.select_ammo(loc, true);
        if (!opt || opt.ammo.get_item() == nullptr) {
            set_feedback(false, "未找到可用弹药或电源：" + nm);
            return;
        }
        const int extra_moves = loc->get_var("dirt", 0) > 7800 ? 2500 : 0;
        u.assign_activity(reload_activity_actor(std::move(opt), extra_moves));
        u.invalidate_weight_carried_cache();
        set_feedback(true, "开始装弹/充电：" + nm);
        return;
    }

    if (act == CCB_INV_ACT_UNLOAD) {
        const std::string nm = safe_clean_name(*src.ptr);
        if (u.unload(src.loc)) {
            u.invalidate_weight_carried_cache();
            set_feedback(true, "已卸载 " + nm);
        } else {
            set_feedback(false, "无法卸载 " + nm);
        }
        return;
    }

    if (act == CCB_INV_ACT_THROW) {
        avatar_action::plthrow(u, src.loc);
        u.invalidate_weight_carried_cache();
        return;
    }

    if (act == CCB_INV_ACT_DISASSEMBLE) {
        const std::string nm = safe_clean_name(*src.ptr);
        if (u.disassemble(src.loc, true)) {
            set_feedback(true, "开始拆解 " + nm);
        } else {
            set_feedback(false, "无法拆解 " + nm);
        }
        return;
    }

    if (act == CCB_INV_ACT_FAVORITE) {
        const bool next_fav = !src.ptr->is_favorite;
        src.ptr->set_favorite(next_fav);
        set_feedback(true, std::string(next_fav ? "已收藏 " : "已取消收藏 ") + safe_clean_name(*src.ptr));
        return;
    }

    if (act == CCB_INV_ACT_PICKUP_AUTO) {
        if (src.source_kind == SRC_POCKET || src.source_kind == SRC_WORN) {
            set_feedback(true, "该物品已在随身背包中");
            return;
        }
        // Find the first worn container pocket that can hold src.ptr
        item_pocket *chosen_pkt = nullptr;
        item_location dst_loc;
        std::string dst_name;
        std::vector<item_location> worn_locs = u.worn.top_items_loc(u);
        for (item_location &wloc : worn_locs) {
            if (!wloc || wloc.get_item() == nullptr) continue;
            item *w_it = wloc.get_item();
            if (is_item_ancestor_of(src.ptr, w_it)) continue;
            for (item_pocket *pkt : w_it->get_contents().get_container_pockets()) {
                if (!pkt) continue;
                if (pkt->can_contain(*src.ptr).success()) {
                    chosen_pkt = pkt;
                    dst_loc = wloc;
                    dst_name = safe_clean_name(*w_it);
                    break;
                }
            }
            if (chosen_pkt) break;
        }
        if (!chosen_pkt) {
            set_feedback(false, "随身背包无合适空间可容纳该物品");
            return;
        }
        item_location src_parent = src.loc.has_parent() ? src.loc.parent_item() : item_location();
        item moved_copy = *src.ptr;
        const ret_val<item *> ins = chosen_pkt->insert_item(moved_copy);
        if (!ins.success()) {
            set_feedback(false, remove_color_tags(ins.str()));
            return;
        }
        if (src.source_kind == SRC_WIELDED) {
            u.remove_weapon();
        } else {
            src.loc.remove_item();
        }
        notify_parent_chain_changed(src_parent);
        notify_parent_chain_changed(dst_loc);
        u.invalidate_weight_carried_cache();
        u.mod_moves(-std::clamp(chosen_pkt->moves() / 2, 15, 80));
        set_feedback(true, "已收入 " + dst_name);
        return;
    }

    if (act == CCB_INV_ACT_INSPECT) {
        auto &st = state();
        st.inv_inspect_seq += 1;
        st.inv_inspect_handle = std::to_string(ev.inv_item_handle);
        st.inv_inspect_name = safe_clean_name(*src.ptr);
        st.inv_inspect_sprite = item_sprite_id(*src.ptr);
        st.inv_inspect_info = src.ptr->info(true);
        return;
    }

    set_feedback(false, "未知物品操作");
}

} // namespace ccb_bridge

extern "C" {

CCB_API uint64_t ccb_get_hud_inv_generation(void) {
    return ccb_bridge::state().hud_inv_generation.load(std::memory_order_acquire);
}

CCB_API int ccb_copy_hud_inv_json(char *out_buf, int max_bytes) {
    auto &st = ccb_bridge::state();
    std::lock_guard<std::mutex> lk(st.snap_mtx);
    const int total = static_cast<int>(st.published_hud_inv_json.size());
    if (out_buf && max_bytes > 0) {
        const int n = std::min(total, max_bytes - 1);
        if (n > 0) {
            std::memcpy(out_buf, st.published_hud_inv_json.data(), static_cast<size_t>(n));
        }
        out_buf[n] = '\0';
        return n;
    }
    return total;
}

CCB_API void ccb_push_inv_action(
    int action_kind,
    uint64_t item_handle,
    uint64_t dst_container_handle,
    int dst_pocket_idx,
    int dst_dx,
    int dst_dy,
    int dst_veh_part_idx)
{
    auto &st = ccb_bridge::state();
    if (!st.running.load(std::memory_order_acquire)) {
        return;
    }
    ccb_bridge::HostEvent ev{};
    ev.kind = ccb_bridge::HostEventKind::InvAction;
    ev.inv_action_kind = action_kind;
    ev.inv_item_handle = item_handle;
    ev.inv_dst_container = dst_container_handle;
    ev.inv_dst_pocket = dst_pocket_idx;
    ev.inv_dst_dx = dst_dx;
    ev.inv_dst_dy = dst_dy;
    ev.inv_dst_veh_part = dst_veh_part_idx;
    {
        std::lock_guard<std::mutex> lk(st.input_mtx);
        st.input_queue.push_back(std::move(ev));
    }
    st.input_cv.notify_one();
}

} // extern "C"
