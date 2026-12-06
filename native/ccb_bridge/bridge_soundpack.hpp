#pragma once

#include <cstdint>
#include <string>

namespace ccb_bridge {

// Unhides CCB's native SOUND_ENABLED, SOUNDPACKS, MUSIC_VOLUME, SOUND_EFFECT_VOLUME,
// and AMBIENT_SOUND_VOLUME under Settings -> General -> Soundpack options, and
// discovers all soundpacks in user_sound/, data/sound/, and portable release/sound/.
void enable_native_soundpack_options();

// Serializes active soundpack settings + resolved folder path + live music playlist
// + world context (in_game/indoors/night/season) to JSON for Godot's native audio engine.
void build_soundpack_config_json(std::string &out_json);

// Serializes all queued soundpack audio events with seq > since_seq to a JSON array.
void build_soundpack_events_json(uint64_t since_seq, std::string &out_json);

} // namespace ccb_bridge
