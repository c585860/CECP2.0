local safe = require("lua.safe_api")

local config = {}

config.PRESETS = {
    narrative = {
        id = "narrative",
        name = "生存叙事档（宽松）",
        wash_window_turns = 60,
        exposure_scale = 0.72,
        visor_blood_enabled = true,
        ppe_heat_enabled = false,
        room_clear_enabled = true,
        night_harass_enabled = false,
        vehicle_sabotage_enabled = false,
        adaptation_rate = 0.5,
        discipline_bonus = -10,
        panic_scale = 0.65,
    },
    outbreak = {
        id = "outbreak",
        name = "突发日拟真档（默认推荐）",
        wash_window_turns = 30,
        exposure_scale = 1.0,
        visor_blood_enabled = true,
        ppe_heat_enabled = true,
        room_clear_enabled = true,
        night_harass_enabled = true,
        vehicle_sabotage_enabled = true,
        adaptation_rate = 1.0,
        discipline_bonus = 0,
        panic_scale = 1.0,
    },
    nightmare = {
        id = "nightmare",
        name = "绝境炼狱档（极限）",
        wash_window_turns = 15,
        exposure_scale = 1.28,
        visor_blood_enabled = true,
        ppe_heat_enabled = true,
        room_clear_enabled = true,
        night_harass_enabled = true,
        vehicle_sabotage_enabled = true,
        adaptation_rate = 1.5,
        discipline_bonus = 18,
        panic_scale = 1.3,
    },
}

-- 临床级体液来源基础负荷 B_source
config.EXPOSURE_SOURCE = {
    melee_splash = 22.0,
    melee_kill_bonus = 18.0,
    scratch = 30.0,
    bite = 85.0,
    spit = 65.0,
    blood_blade = 75.0,
    blood_vial = 55.0,
    tainted_contact = 18.0,
}

-- 武器类型飞溅倍率 M_weapon
config.WEAPON_SPLASH_MULT = {
    reach_fork = 0.35,   -- 防暴叉 / 加长刺矛
    blunt = 0.85,        -- 钝器
    cut = 1.25,          -- 斩击刀斧
    powered = 1.80,      -- 电锯 / 动力切割
    unarmed = 1.15,      -- 徒手贴身
}

-- PPE 密封等级与热负荷表（供精准分层阻断与热应激判定）
config.PPE_CATALOG = {
    -- T0 应急防溅
    goggles_swim              = { slot = "eyes",  cov = 0.90, seal = 0.88, heat = 0.1, visor = true },
    glasses_safety            = { slot = "eyes",  cov = 0.72, seal = 0.68, heat = 0.0, visor = true },
    poncho                    = { slot = "torso", cov = 0.75, seal = 0.62, heat = 0.4 },
    mask_dust                 = { slot = "mouth", cov = 0.82, seal = 0.78, heat = 0.1, disposable = true },
    -- T1 工业防液
    crossed_face_shield       = { slot = "face",  cov = 0.94, seal = 0.88, heat = 0.2, visor = true },
    apron_plastic             = { slot = "torso", cov = 0.85, seal = 0.84, heat = 0.4 },
    coat_rain                 = { slot = "torso", cov = 0.88, seal = 0.82, heat = 0.5 },
    gloves_rubber             = { slot = "hands", cov = 0.98, seal = 0.95, heat = 0.2, waterproof_glove = true },
    gloves_medical            = { slot = "hands", cov = 0.95, seal = 0.90, heat = 0.1, waterproof_glove = true },
    boots_rubber              = { slot = "feet",  cov = 0.96, seal = 0.92, heat = 0.2 },
    -- T2 专业防化
    mask_gas                  = { slot = "face",  cov = 0.98, seal = 0.96, heat = 0.6, visor = true },
    crossed_respirator_pro    = { slot = "face",  cov = 0.99, seal = 0.98, heat = 0.5, visor = true },
    hazmat_suit               = { slot = "full",  cov = 0.99, seal = 0.98, heat = 1.5, airtight = true },
    crossed_cdc_hazmat        = { slot = "full",  cov = 0.99, seal = 0.99, heat = 1.35, airtight = true },
    -- T3 战术防化甲
    crossed_kevlar_hazmat     = { slot = "full",  cov = 0.99, seal = 0.98, heat = 1.05, airtight = true },
    helmet_riot               = { slot = "face",  cov = 0.92, seal = 0.84, heat = 0.4, visor = true },
}

-- 性能预算约束（保障大城亚毫秒开销）
config.PERF = {
    blackboard_refresh_turns = 5,
    active_range_tiles = 48,
    squad_radius_tiles = 30,
    max_active_squads_per_tick = 6,
    trace_scan_interval_turns = 10,
    radio_intercept_radius = 45,
}

function config.get_preset_id()
    return safe.world_get("crossed_preset", "outbreak")
end

function config.set_preset_id(id)
    if config.PRESETS[id] then
        safe.world_set("crossed_preset", id)
        return true
    end
    return false
end

function config.current()
    local pid = config.get_preset_id()
    return config.PRESETS[pid] or config.PRESETS.outbreak
end

return config
