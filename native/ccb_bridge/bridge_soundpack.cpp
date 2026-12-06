#include "bridge_soundpack.hpp"
#include "bridge_state.hpp"

#include "calendar.h"
#include "cata_path.h"
#include "character.h"
#include "debug.h"
#include "game.h"
#include "map.h"
#include "music.h"
#include "options.h"
#include "path_info.h"
#include "sounds.h"
#include "translations.h"

#include <algorithm>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <map>
#include <mutex>
#include <string>
#include <unordered_set>
#include <vector>

extern std::map<std::string, cata_path> SOUNDPACKS;

namespace sounds {
bool sound_enabled = true;
} // namespace sounds

namespace ccb_bridge {

namespace {

std::mutex g_sp_mtx;

std::string trim_sp(const std::string &s) {
    size_t b = 0;
    while (b < s.size() && (s[b] == ' ' || s[b] == '\t' || s[b] == '\r' || s[b] == '\n')) {
        ++b;
    }
    size_t e = s.size();
    while (e > b && (s[e - 1] == ' ' || s[e - 1] == '\t' || s[e - 1] == '\r' || s[e - 1] == '\n')) {
        --e;
    }
    return s.substr(b, e - b);
}

void append_json_escaped(std::string &out, const std::string &s) {
    out.push_back('"');
    for (unsigned char c : s) {
        switch (c) {
            case '"':  out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\b': out += "\\b"; break;
            case '\f': out += "\\f"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned>(c));
                    out += buf;
                } else {
                    out.push_back(static_cast<char>(c));
                }
                break;
        }
    }
    out.push_back('"');
}

struct ParsedSoundpackTxt {
    std::string name;
    std::string view;
    bool found_txt = false;
};

ParsedSoundpackTxt parse_soundpack_txt(const std::filesystem::path &dir) {
    ParsedSoundpackTxt out;
    const std::filesystem::path txt = dir / "soundpack.txt";
    std::ifstream fin(txt);
    if (!fin.is_open()) {
        return out;
    }
    out.found_txt = true;
    std::string line;
    while (std::getline(fin, line)) {
        // Strip UTF-8 BOM if present on first line
        if (line.size() >= 3 && static_cast<unsigned char>(line[0]) == 0xEF &&
            static_cast<unsigned char>(line[1]) == 0xBB && static_cast<unsigned char>(line[2]) == 0xBF) {
            line.erase(0, 3);
        }
        const std::string t = trim_sp(line);
        if (t.empty() || t[0] == '#') {
            continue;
        }
        const size_t colon = t.find(':');
        if (colon == std::string::npos) {
            continue;
        }
        const std::string key = trim_sp(t.substr(0, colon));
        const std::string val = trim_sp(t.substr(colon + 1));
        if (key == "NAME") {
            out.name = val;
        } else if (key == "VIEW") {
            out.view = val;
        }
    }
    return out;
}

bool dir_looks_like_soundpack(const std::filesystem::path &dir) {
    std::error_code ec;
    if (std::filesystem::exists(dir / "soundpack.txt", ec)) {
        return true;
    }
    if (std::filesystem::exists(dir / "soundset.json", ec)) {
        return true;
    }
    if (std::filesystem::exists(dir / "musicset.json", ec)) {
        return true;
    }
    return false;
}

void register_soundpack_dir(const std::filesystem::path &dir,
                            std::vector<options_manager::id_and_option> &items,
                            std::unordered_set<std::string> &seen_ids) {
    const std::string folder_name = dir.filename().u8string();
    if (folder_name.empty() || folder_name[0] == '.') {
        return;
    }
    const ParsedSoundpackTxt meta = parse_soundpack_txt(dir);
    const std::string sp_id = meta.name.empty() ? folder_name : meta.name;
    const std::string sp_view = meta.view.empty() ? sp_id : meta.view;
    if (SOUNDPACKS.find(sp_id) == SOUNDPACKS.end()) {
        SOUNDPACKS.emplace(sp_id, cata_path(cata_path::root_path::unknown, dir));
    }
    if (seen_ids.insert(sp_id).second) {
        items.emplace_back(sp_id, no_translation(sp_view));
    }
}

void discover_extra_soundpacks(std::vector<options_manager::id_and_option> &items) {
    std::unordered_set<std::string> seen_ids;
    for (const auto &kv : items) {
        seen_ids.insert(kv.first);
    }

    const std::filesystem::path base_p = PATH_INFO::base_path().get_unrelative_path();
    const std::vector<std::filesystem::path> roots = {
        PATH_INFO::user_sound().get_unrelative_path(),
        PATH_INFO::data_sound().get_unrelative_path(),
        (base_p / ".." / "sound").lexically_normal(),
        (base_p / ".." / "data" / "sound").lexically_normal(),
        (base_p / "sound").lexically_normal(),
    };

    for (const auto &root : roots) {
        std::error_code ec;
        if (!std::filesystem::exists(root, ec) || !std::filesystem::is_directory(root, ec)) {
            continue;
        }
        for (const auto &entry : std::filesystem::directory_iterator(root, ec)) {
            if (!entry.is_directory(ec)) {
                continue;
            }
            const std::filesystem::path dir = entry.path();
            if (dir_looks_like_soundpack(dir)) {
                register_soundpack_dir(dir, items, seen_ids);
            } else {
                // Handle common 1-level nested unzip (e.g. sound/Otopack/Otopack/soundpack.txt)
                for (const auto &sub : std::filesystem::directory_iterator(dir, ec)) {
                    if (sub.is_directory(ec) && dir_looks_like_soundpack(sub.path())) {
                        register_soundpack_dir(sub.path(), items, seen_ids);
                    }
                }
            }
        }
    }
}

std::string resolve_soundpack_dir(const std::string &sp_name) {
    auto it = SOUNDPACKS.find(sp_name);
    if (it != SOUNDPACKS.end()) {
        return it->second.get_unrelative_path().u8string();
    }
    if (!SOUNDPACKS.empty()) {
        return SOUNDPACKS.begin()->second.get_unrelative_path().u8string();
    }
    return {};
}

const char *season_to_str(season_type s) {
    switch (s) {
        case SPRING: return "spring";
        case SUMMER: return "summer";
        case AUTUMN: return "autumn";
        case WINTER: return "winter";
        default: return "spring";
    }
}

} // namespace

void enable_native_soundpack_options() {
    std::lock_guard<std::mutex> lk(g_sp_mtx);
    options_manager &om = get_options();
    if (!om.has_option("SOUND_ENABLED") || !om.has_option("SOUNDPACKS")) {
        return;
    }

    std::vector<options_manager::id_and_option> items = om.get_option("SOUNDPACKS").getItems();
    discover_extra_soundpacks(items);
    if (items.empty()) {
        items.emplace_back("Menu_Sound_Test", no_translation("Menu_Sound_Test"));
    }

    // Prefer CC-Sounds or any user-installed third-party soundpack over Menu_Sound_Test/basic
    std::string default_sp = items.front().first;
    bool found_preferred = false;
    for (const auto &it : items) {
        if (it.first == "CC-Sounds") {
            default_sp = it.first;
            found_preferred = true;
            break;
        }
    }
    if (!found_preferred) {
        for (const auto &it : items) {
            if (it.first != "Menu_Sound_Test" && it.first != "basic") {
                default_sp = it.first;
                break;
            }
        }
    }

    const bool prev_test_mode = test_mode;
    test_mode = true;
    (void)capture_debugmsg_during([&]() {
        om.add(
            "SOUND_ENABLED", "general",
            to_translation("Sound enabled"),
            to_translation("If true, music and sound are enabled."),
            true,
            options_manager::COPT_NO_HIDE
        );
        om.add(
            "SOUNDPACKS", "general",
            to_translation("Choose soundpack"),
            to_translation("Choose the soundpack you want to use (takes effect immediately; drop packs into user_data/sound/ or ccb_data/data/sound/)."),
            items,
            default_sp,
            options_manager::COPT_NO_HIDE
        );
        om.add(
            "MUSIC_VOLUME", "general",
            to_translation("Music volume"),
            to_translation("Adjust the volume of the music being played in the background."),
            0, 128, 100,
            options_manager::COPT_NO_HIDE
        );
        om.add(
            "SOUND_EFFECT_VOLUME", "general",
            to_translation("Sound effect volume"),
            to_translation("Adjust the volume of sound effects being played by the game."),
            0, 128, 100,
            options_manager::COPT_NO_HIDE
        );
        om.add(
            "AMBIENT_SOUND_VOLUME", "general",
            to_translation("Ambient sound volume"),
            to_translation("Adjust the volume of ambient sounds being played by the game."),
            0, 128, 100,
            options_manager::COPT_NO_HIDE
        );
    });
    test_mode = prev_test_mode;

    om.get_option("SOUNDPACKS").setPrerequisite("SOUND_ENABLED");
    om.get_option("MUSIC_VOLUME").setPrerequisite("SOUND_ENABLED");
    om.get_option("SOUND_EFFECT_VOLUME").setPrerequisite("SOUND_ENABLED");
    om.get_option("AMBIENT_SOUND_VOLUME").setPrerequisite("SOUND_ENABLED");
    sounds::sound_enabled = om.get_option("SOUND_ENABLED").value_as<bool>();
}

void build_soundpack_config_json(std::string &out_json) {
    std::lock_guard<std::mutex> lk(g_sp_mtx);
    out_json.clear();
    options_manager &om = get_options();
    const bool enabled = om.has_option("SOUND_ENABLED") ? om.get_option("SOUND_ENABLED").value_as<bool>() : true;
    sounds::sound_enabled = enabled;
    const std::string sp_name = om.has_option("SOUNDPACKS") ? om.get_option("SOUNDPACKS").value_as<std::string>() : "";
    const int music_vol = om.has_option("MUSIC_VOLUME") ? om.get_option("MUSIC_VOLUME").value_as<int>() : 100;
    const int sfx_vol = om.has_option("SOUND_EFFECT_VOLUME") ? om.get_option("SOUND_EFFECT_VOLUME").value_as<int>() : 100;
    const int ambient_vol = om.has_option("AMBIENT_SOUND_VOLUME") ? om.get_option("AMBIENT_SOUND_VOLUME").value_as<int>() : 100;
    const std::string sp_dir = resolve_soundpack_dir(sp_name);

    std::string playlist = "title";
    try {
        playlist = music::get_music_id_string();
    } catch (...) {
        playlist = "title";
    }

    bool in_game = false;
    bool indoors = false;
    bool night = false;
    std::string season = "spring";
    {
        auto &st = state();
        std::lock_guard<std::mutex> slk(st.snap_mtx);
        in_game = st.published_term.header.in_game != 0;
        if (st.published_world.header.valid) {
            indoors = st.published_world.header.player_indoors != 0;
            night = st.published_world.header.daylight_level < 12.0f;
            season = season_to_str(static_cast<season_type>(st.published_world.header.season));
        }
    }

    out_json.reserve(320);
    out_json += "{\"enabled\":";
    out_json += (enabled ? "true" : "false");
    out_json += ",\"name\":";
    append_json_escaped(out_json, sp_name);
    out_json += ",\"dir\":";
    append_json_escaped(out_json, sp_dir);
    out_json += ",\"music_vol\":" + std::to_string(music_vol);
    out_json += ",\"sfx_vol\":" + std::to_string(sfx_vol);
    out_json += ",\"ambient_vol\":" + std::to_string(ambient_vol);
    out_json += ",\"playlist\":";
    append_json_escaped(out_json, playlist);
    out_json += ",\"in_game\":";
    out_json += (in_game ? "true" : "false");
    out_json += ",\"indoors\":";
    out_json += (indoors ? "true" : "false");
    out_json += ",\"night\":";
    out_json += (night ? "true" : "false");
    out_json += ",\"season\":";
    append_json_escaped(out_json, season);
    out_json += "}";
}

void build_soundpack_events_json(uint64_t since_seq, std::string &out_json) {
    out_json.clear();
    out_json.push_back('[');
    auto &st = state();
    std::lock_guard<std::mutex> lk(st.sp_audio_mtx);
    bool first = true;
    for (const auto &ev : st.sp_audio_ring) {
        if (ev.seq <= since_seq) {
            continue;
        }
        if (!first) {
            out_json.push_back(',');
        }
        first = false;
        out_json += "{\"seq\":" + std::to_string(ev.seq);
        out_json += ",\"kind\":" + std::to_string(static_cast<int>(ev.kind));
        out_json += ",\"id\":";
        append_json_escaped(out_json, ev.id);
        out_json += ",\"variant\":";
        append_json_escaped(out_json, ev.variant);
        out_json += ",\"vol\":" + std::to_string(ev.volume);
        out_json += ",\"ang\":" + std::to_string(ev.angle_deg);
        out_json += ",\"ch\":" + std::to_string(ev.channel);
        out_json += ",\"fade\":" + std::to_string(ev.fade_ms);
        out_json += ",\"loops\":" + std::to_string(ev.loops);
        char pbuf[64];
        std::snprintf(pbuf, sizeof(pbuf), ",\"pmin\":%.3f,\"pmax\":%.3f", ev.pitch_min, ev.pitch_max);
        out_json += pbuf;
        out_json += ",\"ind\":" + std::to_string(static_cast<int>(ev.indoors));
        out_json += ",\"ngt\":" + std::to_string(static_cast<int>(ev.night));
        if (!ev.season.empty()) {
            out_json += ",\"sea\":";
            append_json_escaped(out_json, ev.season);
        }
        out_json.push_back('}');
    }
    out_json.push_back(']');
}

} // namespace ccb_bridge
