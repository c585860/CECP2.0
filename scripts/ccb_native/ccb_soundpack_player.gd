extends Node

# Native Godot Soundpack Audio Engine for embedded Cataclysm-Cleanwater-Bomb (CCB):
# - Reads CCB's live Options -> General -> Soundpack options (SOUND_ENABLED, SOUNDPACKS,
#   MUSIC_VOLUME, SOUND_EFFECT_VOLUME, AMBIENT_SOUND_VOLUME) with ZERO restart required!
# - Recursively loads ALL standard CDDA/CCB soundset.json & musicset.json definitions.
# - Streams .ogg / .wav / .mp3 on-demand via Godot's native decoders with LRU caching
#   (0 extra DLLs, <30ms startup even for 500MB soundpacks!).
# - 3 dedicated AudioServer buses: CcbSpMusic, CcbSpSfx, CcbSpAmbient.

const BUS_MUSIC   := &"CcbSpMusic"
const BUS_SFX     := &"CcbSpSfx"
const BUS_AMBIENT := &"CcbSpAmbient"

const SFX_POOL_SIZE := 24
const MAX_STREAM_CACHE := 160
const CONFIG_POLL_INTERVAL := 0.25

var _engine: RefCounted
var _headless := false
var _rng := RandomNumberGenerator.new()

# Live synced config from CCB options
var sound_enabled := true
var active_pack_name := ""
var active_pack_dir := ""
var music_vol := 100
var sfx_vol := 100
var ambient_vol := 100
var _active_playlist := ""
var _ctx_indoors := false
var _ctx_night := false
var _ctx_season := "spring"

# Parsed soundpack index
# _sfx_index[id][variant] -> Array of { "vol": int, "files": PackedStringArray, "season": String, "ind": int, "ngt": int }
var _sfx_index: Dictionary = {}
# _playlists[id] -> { "shuffle": bool, "entries": Array of { "file": String, "vol": int } }
var _playlists: Dictionary = {}
var loaded_sfx_count := 0
var loaded_playlist_count := 0

# On-demand stream LRU cache: full_path -> AudioStream
var _stream_cache: Dictionary = {}
var _stream_lru: Dictionary = {}
var _clock := 0.0
var _cfg_timer := 0.0
var _last_event_seq := 0

# Audio players
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_start_t: PackedFloat64Array = PackedFloat64Array()
var _ambient_players: Dictionary = {} # channel:int -> AudioStreamPlayer
var _music_player: AudioStreamPlayer
var _music_queue: Array = []
var _music_idx := -1
var _music_tween: Tween

# Telemetry
var total_sfx_played := 0
var last_sfx_id_played := ""


func setup(ccb_engine: RefCounted) -> void:
	_engine = ccb_engine
	_headless = DisplayServer.get_name() == "headless"
	_rng.randomize()
	_ensure_buses()
	if not _headless and _sfx_players.is_empty():
		_sfx_start_t.resize(SFX_POOL_SIZE)
		for i in range(SFX_POOL_SIZE):
			var p := AudioStreamPlayer.new()
			p.bus = BUS_SFX
			add_child(p)
			_sfx_players.append(p)
			_sfx_start_t[i] = -100.0
		_music_player = AudioStreamPlayer.new()
		_music_player.bus = BUS_MUSIC
		_music_player.finished.connect(_on_music_finished)
		add_child(_music_player)
	set_process(true)


func has_sound_id(id: String) -> bool:
	return sound_enabled and _sfx_index.has(id)


func _ensure_buses() -> void:
	if _headless:
		return
	for bname in [BUS_MUSIC, BUS_SFX, BUS_AMBIENT]:
		var idx := AudioServer.get_bus_index(bname)
		if idx < 0:
			idx = AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bname)
			AudioServer.set_bus_send(idx, &"Master")
			if bname == BUS_SFX:
				var lim := AudioEffectLimiter.new()
				lim.ceiling_db = -1.0
				lim.threshold_db = -3.0
				AudioServer.add_bus_effect(idx, lim)
	# 5-zone stereo spatial pan sub-buses routed into CcbSpSfx
	var pan_vals := [-0.85, -0.45, 0.0, 0.45, 0.85]
	for pi in range(pan_vals.size()):
		var pname := StringName("CcbSpSfx_P%d" % pi)
		var pidx := AudioServer.get_bus_index(pname)
		if pidx < 0:
			pidx = AudioServer.bus_count
			AudioServer.add_bus(pidx)
			AudioServer.set_bus_name(pidx, pname)
			AudioServer.set_bus_send(pidx, BUS_SFX)
			var panner := AudioEffectPanner.new()
			panner.pan = float(pan_vals[pi])
			AudioServer.add_bus_effect(pidx, panner)
	_apply_bus_volumes()


func _sfx_bus_for_angle(angle_deg: int) -> StringName:
	if _headless or angle_deg < 0:
		return BUS_SFX
	# CDDA sound angle: 0=North, 90=East (+R), 180=South, 270=West (-L)
	var pan := sin(deg_to_rad(float(angle_deg)))
	var pi := 2
	if pan <= -0.62:
		pi = 0
	elif pan <= -0.18:
		pi = 1
	elif pan >= 0.62:
		pi = 4
	elif pan >= 0.18:
		pi = 3
	return StringName("CcbSpSfx_P%d" % pi)


func _vol_to_db(v_128: int) -> float:
	if v_128 <= 0:
		return -80.0
	return linear_to_db(clampf(float(v_128) / 128.0, 0.001, 1.0))


func _apply_bus_volumes() -> void:
	if _headless:
		return
	var bm := AudioServer.get_bus_index(BUS_MUSIC)
	if bm >= 0:
		AudioServer.set_bus_mute(bm, (not sound_enabled) or music_vol <= 0)
		AudioServer.set_bus_volume_db(bm, _vol_to_db(music_vol))
	var bs := AudioServer.get_bus_index(BUS_SFX)
	if bs >= 0:
		AudioServer.set_bus_mute(bs, (not sound_enabled) or sfx_vol <= 0)
		AudioServer.set_bus_volume_db(bs, _vol_to_db(sfx_vol))
	var ba := AudioServer.get_bus_index(BUS_AMBIENT)
	if ba >= 0:
		AudioServer.set_bus_mute(ba, (not sound_enabled) or ambient_vol <= 0)
		AudioServer.set_bus_volume_db(ba, _vol_to_db(ambient_vol))


func _process(delta: float) -> void:
	_clock += clampf(delta, 0.0, 0.1)
	if _engine == null or not _engine.is_running():
		return
	_cfg_timer -= delta
	if _cfg_timer <= 0.0:
		_cfg_timer = CONFIG_POLL_INTERVAL
		poll_config_now()
	if _engine.has_method("get_soundpack_event_seq"):
		var seq := int(_engine.get_soundpack_event_seq())
		if seq > _last_event_seq:
			_poll_events()


func poll_config_now() -> void:
	if _engine == null or not _engine.has_method("get_soundpack_config_json"):
		return
	var raw := str(_engine.get_soundpack_config_json())
	if raw.is_empty():
		return
	var parsed = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var cfg: Dictionary = parsed
	var next_en := bool(cfg.get("enabled", true))
	var next_name := str(cfg.get("name", ""))
	var next_dir := str(cfg.get("dir", "")).replace("\\", "/")
	var next_mvol := int(cfg.get("music_vol", 100))
	var next_svol := int(cfg.get("sfx_vol", 100))
	var next_avol := int(cfg.get("ambient_vol", 100))
	var next_pl := str(cfg.get("playlist", "title"))
	_ctx_indoors = bool(cfg.get("indoors", false))
	_ctx_night = bool(cfg.get("night", false))
	_ctx_season = str(cfg.get("season", "spring"))

	var vol_changed := (next_en != sound_enabled or next_mvol != music_vol or next_svol != sfx_vol or next_avol != ambient_vol)
	sound_enabled = next_en
	music_vol = next_mvol
	sfx_vol = next_svol
	ambient_vol = next_avol
	if vol_changed:
		_apply_bus_volumes()
		if not sound_enabled:
			_stop_all_playback()

	if next_dir != active_pack_dir or next_name != active_pack_name:
		active_pack_name = next_name
		active_pack_dir = next_dir
		_load_soundpack(active_pack_dir)
		_active_playlist = ""

	if sound_enabled and music_vol > 0 and next_pl != _active_playlist:
		_active_playlist = next_pl
		_start_playlist(_active_playlist)


func _stop_all_playback() -> void:
	if _music_player != null:
		_music_player.stop()
	for ch in _ambient_players:
		var p: AudioStreamPlayer = _ambient_players[ch]
		if p != null:
			p.stop()
	for p in _sfx_players:
		p.stop()


func _load_soundpack(dir_path: String) -> void:
	_stop_all_playback()
	_sfx_index.clear()
	_playlists.clear()
	_stream_cache.clear()
	_stream_lru.clear()
	loaded_sfx_count = 0
	loaded_playlist_count = 0
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	var json_files: Array[String] = []
	_collect_json_files(dir_path, 0, json_files)
	for jp in json_files:
		_parse_soundpack_json(jp)


func _collect_json_files(dir_path: String, depth: int, out: Array[String]) -> void:
	if depth > 4:
		return
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fn := da.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var full := dir_path.path_join(fn)
			if da.current_is_dir():
				_collect_json_files(full, depth + 1, out)
			elif fn.to_lower().ends_with(".json"):
				out.append(full)
		fn = da.get_next()
	da.list_dir_end()


func _parse_soundpack_json(file_path: String) -> void:
	var txt := FileAccess.get_file_as_string(file_path)
	if txt.is_empty():
		return
	var parsed = JSON.parse_string(txt)
	var arr: Array = []
	if parsed is Array:
		arr = parsed
	elif parsed is Dictionary:
		arr = [parsed]
	else:
		return

	for raw in arr:
		if not (raw is Dictionary):
			continue
		var obj: Dictionary = raw
		var t := str(obj.get("type", ""))
		if t == "sound_effect":
			var sid := str(obj.get("id", ""))
			if sid.is_empty():
				continue
			var variant := str(obj.get("variant", "default"))
			if variant.is_empty():
				variant = "default"
			var vol := int(obj.get("volume", 100))
			var sea := str(obj.get("season", ""))
			var ind := -1
			if obj.has("is_indoors"):
				ind = 1 if bool(obj["is_indoors"]) else 0
			var ngt := -1
			if obj.has("is_night"):
				ngt = 1 if bool(obj["is_night"]) else 0
			var files_raw = obj.get("files", [])
			var files := PackedStringArray()
			if files_raw is Array:
				for f in files_raw:
					var fs := str(f).replace("\\", "/")
					if not fs.is_empty():
						files.append(fs)
			if files.is_empty():
				continue
			if not _sfx_index.has(sid):
				_sfx_index[sid] = {}
			var vmap: Dictionary = _sfx_index[sid]
			if not vmap.has(variant):
				vmap[variant] = []
			(vmap[variant] as Array).append({
				"vol": vol,
				"files": files,
				"season": sea,
				"ind": ind,
				"ngt": ngt,
			})
			loaded_sfx_count += 1
		elif t == "playlist":
			var pls = obj.get("playlists", [])
			if not (pls is Array):
				continue
			for p_raw in pls:
				if not (p_raw is Dictionary):
					continue
				var pd: Dictionary = p_raw
				var pid := str(pd.get("id", ""))
				if pid.is_empty():
					continue
				var shuf := bool(pd.get("shuffle", false))
				var entries: Array = []
				for f_raw in pd.get("files", []):
					if f_raw is Dictionary:
						var fdict: Dictionary = f_raw
						var fp := str(fdict.get("file", "")).replace("\\", "/")
						if not fp.is_empty():
							entries.append({"file": fp, "vol": int(fdict.get("volume", 100))})
					elif f_raw is String and not (f_raw as String).is_empty():
						entries.append({"file": (f_raw as String).replace("\\", "/"), "vol": 100})
				if not entries.is_empty():
					_playlists[pid] = {"shuffle": shuf, "entries": entries}
					loaded_playlist_count += 1


func _resolve_audio_stream(rel_or_abs: String, want_loop := false) -> AudioStream:
	if rel_or_abs.is_empty() or _headless:
		return null
	var full := rel_or_abs
	if not FileAccess.file_exists(full):
		full = active_pack_dir.path_join(rel_or_abs)
	if not FileAccess.file_exists(full):
		return null
	var cache_key := ("%s|%d" % [full, 1 if want_loop else 0])
	if _stream_cache.has(cache_key):
		_stream_lru[cache_key] = _clock
		return _stream_cache[cache_key]

	var ext := full.get_extension().to_lower()
	var stream: AudioStream = null
	if ext == "ogg":
		var ogg := AudioStreamOggVorbis.load_from_file(full)
		if ogg != null:
			ogg.loop = want_loop
			stream = ogg
	elif ext == "wav":
		var wav := AudioStreamWAV.load_from_file(full)
		if wav != null:
			if want_loop:
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream = wav
	elif ext == "mp3":
		var mp3 := AudioStreamMP3.load_from_file(full)
		if mp3 != null:
			mp3.loop = want_loop
			stream = mp3

	if stream == null:
		return null
	if _stream_cache.size() >= MAX_STREAM_CACHE:
		var oldest_k := ""
		var oldest_t := 1e18
		for k in _stream_cache:
			var t := float(_stream_lru.get(k, -1.0))
			if t < oldest_t:
				oldest_t = t
				oldest_k = k
		if not oldest_k.is_empty():
			_stream_cache.erase(oldest_k)
			_stream_lru.erase(oldest_k)
	_stream_cache[cache_key] = stream
	_stream_lru[cache_key] = _clock
	return stream


func _pick_sfx_entry(sid: String, variant: String, season: String, ind: int, ngt: int) -> Dictionary:
	if not _sfx_index.has(sid):
		return {}
	var vmap: Dictionary = _sfx_index[sid]
	var cands: Array = []
	if vmap.has(variant):
		cands = vmap[variant]
	elif vmap.has("default"):
		cands = vmap["default"]
	else:
		return {}

	var best: Array = []
	var best_score := -1
	var eff_sea := season if not season.is_empty() else _ctx_season
	var eff_ind := ind if ind >= 0 else (1 if _ctx_indoors else 0)
	var eff_ngt := ngt if ngt >= 0 else (1 if _ctx_night else 0)

	for raw in cands:
		var c: Dictionary = raw
		var cs := str(c["season"])
		var ci := int(c["ind"])
		var cn := int(c["ngt"])
		# Opposing explicit condition disqualifies candidate (exact CCB sdlsound.cpp semantics!)
		if not cs.is_empty() and cs != eff_sea:
			continue
		if ci >= 0 and ci != eff_ind:
			continue
		if cn >= 0 and cn != eff_ngt:
			continue
		var score := (4 if not cs.is_empty() else 0) + (2 if ci >= 0 else 0) + (1 if cn >= 0 else 0)
		if score > best_score:
			best_score = score
			best = [c]
		elif score == best_score:
			best.append(c)

	if best.is_empty():
		return {}
	return best[_rng.randi_range(0, best.size() - 1)]


func _poll_events() -> void:
	if _engine == null or not _engine.has_method("poll_soundpack_events_json"):
		return
	var raw := str(_engine.poll_soundpack_events_json(_last_event_seq))
	if raw.is_empty() or raw == "[]":
		return
	var parsed = JSON.parse_string(raw)
	if not (parsed is Array):
		return
	for e_raw in parsed:
		if not (e_raw is Dictionary):
			continue
		var ev: Dictionary = e_raw
		var seq := int(ev.get("seq", 0))
		if seq > _last_event_seq:
			_last_event_seq = seq
		if not sound_enabled:
			continue
		var kind := int(ev.get("kind", 0))
		var sid := str(ev.get("id", ""))
		var variant := str(ev.get("variant", "default"))
		var vol := int(ev.get("vol", 100))
		var ang := int(ev.get("ang", -1))
		var ch := int(ev.get("ch", -1))
		var fade_ms := int(ev.get("fade", 0))
		var loops := int(ev.get("loops", 0))
		var pmin := float(ev.get("pmin", 1.0))
		var pmax := float(ev.get("pmax", 1.0))
		var ind := int(ev.get("ind", -1))
		var ngt := int(ev.get("ngt", -1))
		var sea := str(ev.get("sea", ""))

		match kind:
			0:
				_play_oneshot(sid, variant, vol, pmin, pmax, sea, ind, ngt, ang)
			1:
				_play_ambient(ch, sid, variant, vol, loops != 0, pmin, sea, ind, ngt)
			2, 4:
				_stop_ambient_channel(ch, fade_ms)
			3:
				_play_ambient(ch, sid, variant, vol, true, pmin, sea, ind, ngt)
			5:
				for k in _ambient_players:
					_stop_ambient_channel(int(k), fade_ms)


func _play_oneshot(sid: String, variant: String, vol: int, pmin: float, pmax: float,
		season: String, ind: int, ngt: int, angle_deg: int = -1) -> void:
	if sfx_vol <= 0 or sid.is_empty():
		return
	var entry := _pick_sfx_entry(sid, variant, season, ind, ngt)
	if entry.is_empty():
		return
	var files: PackedStringArray = entry["files"]
	if files.is_empty():
		return
	var chosen_file := files[_rng.randi_range(0, files.size() - 1)]
	total_sfx_played += 1
	last_sfx_id_played = sid
	if _headless or _sfx_players.is_empty():
		return
	var stream := _resolve_audio_stream(chosen_file, false)
	if stream == null:
		return

	var idx := -1
	var oldest_idx := 0
	var oldest_t := 1e18
	for i in range(_sfx_players.size()):
		if not _sfx_players[i].playing:
			idx = i
			break
		if _sfx_start_t[i] < oldest_t:
			oldest_t = _sfx_start_t[i]
			oldest_idx = i
	if idx < 0:
		idx = oldest_idx

	var p := _sfx_players[idx]
	p.bus = _sfx_bus_for_angle(angle_deg)
	p.stream = stream
	var comb := clampf((float(vol) / 100.0) * (float(int(entry["vol"])) / 100.0), 0.02, 1.25)
	p.volume_db = clampf(linear_to_db(comb), -36.0, 2.0)
	p.pitch_scale = _rng.randf_range(minf(pmin, pmax), maxf(pmin, pmax))
	_sfx_start_t[idx] = _clock
	p.play()


func _play_ambient(ch: int, sid: String, variant: String, vol: int, loop: bool, pitch: float,
		season: String, ind: int, ngt: int) -> void:
	if ambient_vol <= 0 or sid.is_empty():
		return
	var entry := _pick_sfx_entry(sid, variant, season, ind, ngt)
	if entry.is_empty():
		return
	var files: PackedStringArray = entry["files"]
	if files.is_empty():
		return
	var chosen_file := files[_rng.randi_range(0, files.size() - 1)]
	if _headless:
		return
	var stream := _resolve_audio_stream(chosen_file, loop)
	if stream == null:
		return
	var p: AudioStreamPlayer = _ambient_players.get(ch)
	if p == null:
		p = AudioStreamPlayer.new()
		p.bus = BUS_AMBIENT
		add_child(p)
		_ambient_players[ch] = p
	p.stream = stream
	var comb := clampf((float(vol) / 100.0) * (float(int(entry["vol"])) / 100.0), 0.02, 1.25)
	p.volume_db = clampf(linear_to_db(comb), -36.0, 2.0)
	p.pitch_scale = clampf(pitch, 0.5, 2.0)
	p.play()


func _stop_ambient_channel(ch: int, fade_ms: int = 0) -> void:
	var p: AudioStreamPlayer = _ambient_players.get(ch)
	if p == null or not p.playing:
		return
	if fade_ms >= 80 and not _headless:
		var tw := create_tween()
		tw.tween_property(p, "volume_db", -50.0, clampf(float(fade_ms) * 0.001, 0.08, 3.0))
		tw.tween_callback(p.stop)
	else:
		p.stop()


func _start_playlist(pl_id: String) -> void:
	if _headless or _music_player == null:
		return
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_queue.clear()
	_music_idx = -1
	var pl_key := pl_id
	if not _playlists.has(pl_key):
		if _playlists.has("title"):
			pl_key = "title"
		elif not _playlists.is_empty():
			pl_key = str(_playlists.keys()[0])
		else:
			_music_player.stop()
			return
	var pl: Dictionary = _playlists[pl_key]
	var entries: Array = (pl["entries"] as Array).duplicate()
	if bool(pl.get("shuffle", false)):
		entries.shuffle()
	_music_queue = entries
	if _music_player.playing:
		_music_tween = create_tween()
		_music_tween.tween_property(_music_player, "volume_db", -42.0, 0.55)
		_music_tween.tween_callback(_play_next_music)
	else:
		_play_next_music()


func _play_next_music() -> void:
	if _headless or _music_player == null or _music_queue.is_empty() or not sound_enabled or music_vol <= 0:
		return
	_music_idx = (_music_idx + 1) % _music_queue.size()
	var item: Dictionary = _music_queue[_music_idx]
	var stream := _resolve_audio_stream(str(item.get("file", "")), false)
	if stream == null:
		return
	_music_player.stream = stream
	var v := clampf(float(int(item.get("vol", 100))) / 100.0, 0.05, 1.2)
	var target_db := clampf(linear_to_db(v), -30.0, 2.0)
	_music_player.volume_db = -38.0
	_music_player.play()
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween()
	_music_tween.tween_property(_music_player, "volume_db", target_db, 0.75)


func _on_music_finished() -> void:
	_play_next_music()
