local ccb = require("ccb")
local safe = require("lua.safe_api")
local config = require("lua.config")

local fluid = {}

-- 纯函数核心公式：E_raw = B_source * M_weapon * M_dist * M_wound
function fluid.compute_raw_exposure(source_key, weapon_key, dist, bleeding, is_kill)
    local base = config.EXPOSURE_SOURCE[source_key] or 22.0
    if is_kill and source_key == "melee_splash" then
        base = base + config.EXPOSURE_SOURCE.melee_kill_bonus
    end
    local m_weapon = config.WEAPON_SPLASH_MULT[weapon_key] or 1.0
    local m_dist = 1.0
    if dist >= 3 then
        m_dist = 0.0
    elseif dist == 2 then
        m_dist = 0.30
    end
    local m_wound = bleeding and 1.60 or 1.0
    local scale = config.current().exposure_scale or 1.0
    return base * m_weapon * m_dist * m_wound * scale
end

-- 分层 PPE 阻断公式：R_p = 1 - prod(1 - cov_i * seal_i * cond_i)
-- layers: { { cov = 0.9, seal = 0.88, cond = 1.0, disposable = false, soaked = false }, ... }
function fluid.compute_layer_block(layers)
    if type(layers) ~= "table" or #layers == 0 then
        return 0.0
    end
    local pass_through = 1.0
    for _, item in ipairs(layers) do
        local cov = math.max(0.0, math.min(1.0, item.cov or 0.0))
        local seal = math.max(0.0, math.min(1.0, item.seal or 0.5))
        local cond = math.max(0.0, math.min(1.0, item.cond or 1.0))
        if item.disposable and item.soaked then
            seal = math.min(seal, 0.15)
        end
        local eff = cov * seal * cond
        pass_through = pass_through * (1.0 - eff)
    end
    return math.max(0.0, math.min(0.995, 1.0 - pass_through))
end

-- 读取角色当前穿戴的 PPE 画像（兼容真实 CCB 句柄与单元测试表）
function fluid.profile_character_ppe(character)
    local profile = {
        eye_layers = {},
        mouth_layers = {},
        torso_layers = {},
        has_visor = false,
        has_airtight = false,
        has_waterproof_gloves = false,
        has_disposable_mask = false,
        total_heat = 0.0,
        eye_block = 0.0,
        mouth_block = 0.0,
        torso_block = 0.0,
    }

    local worn_ids = {}
    if type(character) == "table" and type(character.worn_items) == "table" then
        worn_ids = character.worn_items
    elseif character ~= nil and ccb.services and ccb.services.inventory and ccb.services.inventory.is_wearing then
        for item_id, _ in pairs(config.PPE_CATALOG) do
            local wearing, ok = safe.call(ccb.services.inventory.is_wearing, character, item_id)
            if ok and wearing == true then
                table.insert(worn_ids, { id = item_id, cond = 1.0 })
            end
        end
    end

    local mask_soaked = safe.char_get("crossed_mask_soaked", false)

    for _, entry in ipairs(worn_ids) do
        local iid = type(entry) == "table" and entry.id or tostring(entry)
        local cond = type(entry) == "table" and (entry.cond or 1.0) or 1.0
        local spec = config.PPE_CATALOG[iid]
        if spec then
            local layer = {
                id = iid,
                cov = spec.cov,
                seal = spec.seal,
                cond = cond,
                disposable = spec.disposable == true,
                soaked = (spec.disposable == true) and mask_soaked,
            }
            profile.total_heat = profile.total_heat + (spec.heat or 0.0)
            if spec.visor then profile.has_visor = true end
            if spec.airtight then profile.has_airtight = true end
            if spec.waterproof_glove then profile.has_waterproof_gloves = true end
            if spec.disposable then profile.has_disposable_mask = true end

            if spec.slot == "eyes" then
                table.insert(profile.eye_layers, layer)
            elseif spec.slot == "mouth" then
                table.insert(profile.mouth_layers, layer)
            elseif spec.slot == "face" then
                table.insert(profile.eye_layers, layer)
                table.insert(profile.mouth_layers, layer)
            elseif spec.slot == "torso" then
                table.insert(profile.torso_layers, layer)
            elseif spec.slot == "full" then
                table.insert(profile.eye_layers, { cov = spec.cov * 0.9, seal = spec.seal * 0.9, cond = cond })
                table.insert(profile.mouth_layers, { cov = spec.cov * 0.9, seal = spec.seal * 0.9, cond = cond })
                table.insert(profile.torso_layers, layer)
            end
        end
    end

    -- 同时融合 CCB 原生护具覆盖率兜底（防止穿戴原版其他面罩/护目镜被漏算）
    if character ~= nil and type(character) ~= "table" and ccb.services and ccb.services.characters and ccb.services.characters.coverage then
        local ec, ok1 = safe.call(ccb.services.characters.coverage, character, "eyes")
        if ok1 and type(ec) == "number" and ec > 0 and #profile.eye_layers == 0 then
            table.insert(profile.eye_layers, { cov = math.min(1.0, ec / 100.0), seal = 0.65, cond = 1.0 })
        end
        local mc, ok2 = safe.call(ccb.services.characters.coverage, character, "mouth")
        if ok2 and type(mc) == "number" and mc > 0 and #profile.mouth_layers == 0 then
            table.insert(profile.mouth_layers, { cov = math.min(1.0, mc / 100.0), seal = 0.60, cond = 1.0 })
        end
    end

    profile.eye_block = fluid.compute_layer_block(profile.eye_layers)
    profile.mouth_block = fluid.compute_layer_block(profile.mouth_layers)
    profile.torso_block = fluid.compute_layer_block(profile.torso_layers)
    return profile
end

function fluid.classify_weapon(weapon)
    if weapon == nil then
        return "unarmed"
    end
    local wid = ""
    if type(weapon) == "table" then
        wid = tostring(weapon.id or weapon.type_id or "")
    elseif ccb.services and ccb.services.items and ccb.services.items.snapshot then
        local snap, ok = safe.call(ccb.services.items.snapshot, weapon)
        if ok and type(snap) == "table" then
            wid = tostring(snap.type_id or snap.id or "")
        end
    end
    wid = wid:lower()
    if wid:find("fork", 1, true) or wid:find("spear", 1, true) or wid:find("pike", 1, true) or wid:find("halberd", 1, true) then
        return "reach_fork"
    elseif wid:find("chainsaw", 1, true) or wid:find("circular", 1, true) then
        return "powered"
    elseif wid:find("axe", 1, true) or wid:find("knife", 1, true) or wid:find("sword", 1, true) or wid:find("machete", 1, true) then
        return "cut"
    elseif wid:find("bat", 1, true) or wid:find("pipe", 1, true) or wid:find("crowbar", 1, true) or wid:find("hammer", 1, true) then
        return "blunt"
    end
    return "cut"
end

function fluid.is_character_bleeding(character)
    if character == nil then
        return false
    end
    if type(character) == "table" and character.bleeding ~= nil then
        return character.bleeding == true
    end
    if safe.has_effect(character, "bleed") then
        return true
    end
    if ccb.services and ccb.services.wounds and ccb.services.wounds.snapshot then
        local ws, ok = safe.call(ccb.services.wounds.snapshot, character)
        if ok and type(ws) == "table" and ws.bleeding == true then
            return true
        end
    end
    return false
end

-- 核心暴露结算：返回 { raw, net, block, outcome = "blocked"|"surface"|"mucosa_breach", visor_smeared, mask_soaked_now }
function fluid.resolve_exposure(character, params)
    params = params or {}
    local source_key = params.source or "melee_splash"
    local weapon_key = params.weapon_kind or "cut"
    local dist = params.dist or 1
    local bleeding = params.bleeding
    if bleeding == nil then
        bleeding = fluid.is_character_bleeding(character)
    end
    local is_kill = params.is_kill == true
    local target_zone = params.zone or "face" -- "face" | "torso" | "hands"

    local ppe = params.ppe or fluid.profile_character_ppe(character)
    local raw = fluid.compute_raw_exposure(source_key, weapon_key, dist, bleeding, is_kill)
    if raw <= 0.1 then
        return { raw = 0, net = 0, block = 1.0, outcome = "none", visor_smeared = false, mask_soaked_now = false }
    end

    local block = ppe.torso_block
    if target_zone == "face" then
        block = math.min(ppe.eye_block, ppe.mouth_block)
    elseif target_zone == "hands" then
        block = ppe.has_waterproof_gloves and 0.94 or 0.0
    end

    local net = raw * (1.0 - block)
    local cfg = config.current()
    local visor_smeared = false
    local mask_soaked_now = false

    -- 1. 镜片血污遮蔽：护目镜/面屏/防毒面具挡下高负荷溅血时触发视野遮蔽！
    if cfg.visor_blood_enabled and target_zone == "face" and ppe.has_visor and raw >= 25.0 then
        visor_smeared = true
        local cur = safe.char_get("crossed_visor_blood_lvl", 0)
        local nxt = math.min(3, cur + (raw >= 50.0 and 2 or 1))
        safe.char_set("crossed_visor_blood_lvl", nxt)
        safe.add_effect(character, "eff_crossed_visor_blood", 1800, { intensity = nxt })
        safe.msg("【镜片血污】你的护目镜/面屏成功挡住了高危溅血，但镜片已被浓稠血迹糊花！请戴手套使用擦镜布清理。", "warning")
    end

    -- 2. 一次性口罩浸湿失效：挡住一次高负荷体液后防溅率暴跌至 0.15
    if target_zone == "face" and ppe.has_disposable_mask and raw >= 22.0 and not safe.char_get("crossed_mask_soaked", false) then
        mask_soaked_now = true
        safe.char_set("crossed_mask_soaked", true)
        safe.msg("【防化警告】你佩戴的一次性口罩已被感染血浆浸湿，防溅能力骤降！请尽快更换或改戴防毒面具。", "bad")
    end

    -- 3. 外层装备沾染标记（用于二次接触判定）
    if raw >= 18.0 and (ppe.torso_block > 0.3 or ppe.has_airtight or ppe.has_visor) then
        local taint = math.min(3, safe.char_get("crossed_gear_taint", 0) + 1)
        safe.char_set("crossed_gear_taint", taint)
        safe.add_effect(character, "eff_crossed_gear_tainted", 3600, { intensity = taint })
    end

    -- 4. 判定是否突破防线：黏膜直击/深咬入创直接 S2，表皮渗漏进入 S1 黄金洗消期
    local outcome = "blocked"
    if source_key == "bite" and net >= 18.0 then
        outcome = "mucosa_breach"
    elseif (target_zone == "face" or bleeding) and net >= 34.0 then
        outcome = "mucosa_breach"
    elseif net >= 8.0 then
        outcome = "surface"
    end

    return {
        raw = raw,
        net = net,
        block = block,
        outcome = outcome,
        visor_smeared = visor_smeared,
        mask_soaked_now = mask_soaked_now,
        ppe = ppe,
    }
end

-- 密闭防化服热应激周期结算（每 10 回合调用一次）
function fluid.tick_ppe_heat(character, in_combat)
    local cfg = config.current()
    if not cfg.ppe_heat_enabled or character == nil then
        return 0
    end
    local ppe = fluid.profile_character_ppe(character)
    local heat = safe.char_get("crossed_ppe_heat_score", 0.0)
    if ppe.has_airtight or ppe.total_heat >= 1.2 then
        local gain = (ppe.total_heat * 2.2) * (in_combat and 2.1 or 0.7)
        heat = math.min(100.0, heat + gain)
    else
        heat = math.max(0.0, heat - 6.5)
    end
    safe.char_set("crossed_ppe_heat_score", heat)

    if heat >= 75.0 then
        safe.add_effect(character, "eff_crossed_ppe_heat", 40, { intensity = 3 })
        safe.msg("【严重防化热应激】密闭防化服内如同蒸笼，你头晕目眩、体力透支！必须尽快脱卸散热补水！", "bad")
    elseif heat >= 45.0 then
        safe.add_effect(character, "eff_crossed_ppe_heat", 40, { intensity = 2 })
    elseif heat >= 22.0 then
        safe.add_effect(character, "eff_crossed_ppe_heat", 30, { intensity = 1 })
    else
        safe.remove_effect(character, "eff_crossed_ppe_heat")
    end
    return heat
end

return fluid
