local ccb = require("ccb")
local safe = require("lua.safe_api")
local config = require("lua.config")

local fsm = {}

fsm.STAGES = {
    S0_CLEAN = 0,
    S1_SURFACE = 1,
    S2_INCUBATING = 2,
    S3_PRODROME = 3,
    S4_RASH_ONSET = 4,
    S5_TURNED = 5,
}

fsm.STAGE_NAMES = {
    [0] = "洁净 (S0)",
    [1] = "表皮暴露 · 黄金洗消期 (S1)",
    [2] = "不可逆潜伏期 (S2)",
    [3] = "高热前驱期 (S3)",
    [4] = "额鼻血十字疹浮现 (S4)",
    [5] = "彻底沦丧 (S5)",
}

function fsm.get_stage()
    return safe.char_get("crossed_inf_stage", fsm.STAGES.S0_CLEAN)
end

function fsm.get_deadline()
    return safe.char_get("crossed_inf_deadline", 0)
end

function fsm.get_stage_name(stage)
    return fsm.STAGE_NAMES[stage or fsm.get_stage()] or "未知"
end

function fsm.apply_exposure_outcome(character, outcome, net_load, now_turn)
    local cur = fsm.get_stage()
    local turn = now_turn or safe.turn()
    local cfg = config.current()

    if outcome == "mucosa_breach" then
        if cur < fsm.STAGES.S2_INCUBATING then
            local s2_dur = safe.rand_int(30, 120)
            safe.char_set("crossed_inf_stage", fsm.STAGES.S2_INCUBATING)
            safe.char_set("crossed_inf_deadline", turn + s2_dur)
            safe.remove_effect(character, "eff_crossed_s1_surface")
            safe.add_effect(character, "eff_crossed_s2_incubating", s2_dur + 30, { intensity = 1 })
            safe.msg("【致命暴露】高危体液直接突破眼口黏膜/开放伤口！感染已进入不可逆潜伏期……", "bad")
        end
        return fsm.get_stage()
    end

    if outcome == "surface" then
        if cur == fsm.STAGES.S0_CLEAN then
            local window = cfg.wash_window_turns or 30
            safe.char_set("crossed_inf_stage", fsm.STAGES.S1_SURFACE)
            safe.char_set("crossed_inf_deadline", turn + window)
            safe.char_set("crossed_inf_surface_load", net_load or 15.0)
            safe.add_effect(character, "eff_crossed_s1_surface", window + 10, { intensity = 1 })
            safe.msg(
                string.format("【紧急表皮暴露】感染体液溅到了皮肤/面周！你有 %d 秒黄金窗口使用洗消套件/清水冲洗！", window),
                "bad"
            )
        elseif cur == fsm.STAGES.S1_SURFACE then
            local prev_load = safe.char_get("crossed_inf_surface_load", 10.0)
            safe.char_set("crossed_inf_surface_load", prev_load + (net_load or 10.0))
            safe.msg("【二次溅射】未洗净的表皮再次沾染感染体液，渗入风险急剧上升！", "bad")
        end
    end

    return fsm.get_stage()
end

-- 黄金窗口内洗消 S1
function fsm.wash_surface(character)
    local cur = fsm.get_stage()
    if cur == fsm.STAGES.S1_SURFACE then
        safe.char_set("crossed_inf_stage", fsm.STAGES.S0_CLEAN)
        safe.char_set("crossed_inf_deadline", 0)
        safe.char_set("crossed_inf_surface_load", 0.0)
        safe.remove_effect(character, "eff_crossed_s1_surface")
        safe.msg("【洗消成功】你用清水与消毒液彻底冲净了表皮残留的感染体液，惊险避过一劫！", "good")
        return true, "cleaned"
    elseif cur >= fsm.STAGES.S2_INCUBATING then
        safe.msg("【为时已晚】表皮的血冲干净了，但体内的灼热感仍在蔓延……洗消已无法逆转潜伏期。", "bad")
        return false, "too_late"
    end
    return false, "already_clean"
end

-- 幂等周期推进（支持存档重载后无缝续接，绝不重复触发或丢失倒计时）
function fsm.tick(character, now_turn)
    local cur = fsm.get_stage()
    if cur == fsm.STAGES.S0_CLEAN or cur >= fsm.STAGES.S5_TURNED then
        return cur
    end

    local turn = now_turn or safe.turn()
    local deadline = fsm.get_deadline()
    if deadline <= 0 then
        deadline = turn + 30
        safe.char_set("crossed_inf_deadline", deadline)
    end
    if turn < deadline then
        return cur
    end

    if cur == fsm.STAGES.S1_SURFACE then
        -- 超时未洗消：按残留负荷进行渗入检定
        local load = safe.char_get("crossed_inf_surface_load", 18.0)
        local breach_prob = math.min(0.95, 0.35 + (load / 45.0))
        safe.remove_effect(character, "eff_crossed_s1_surface")
        if safe.rand_chance(breach_prob) then
            local s2_dur = safe.rand_int(30, 120)
            safe.char_set("crossed_inf_stage", fsm.STAGES.S2_INCUBATING)
            safe.char_set("crossed_inf_deadline", turn + s2_dur)
            safe.add_effect(character, "eff_crossed_s2_incubating", s2_dur + 30, { intensity = 1 })
            safe.msg("【洗消超时】体液沿着微小擦伤/黏膜渗入体内！冰冷与高热同时袭来……", "bad")
            return fsm.STAGES.S2_INCUBATING
        else
            safe.char_set("crossed_inf_stage", fsm.STAGES.S0_CLEAN)
            safe.char_set("crossed_inf_deadline", 0)
            safe.char_set("crossed_inf_surface_load", 0.0)
            safe.msg("【侥幸未破防】体液在完整皮肤表面干涸，未找到微创口渗入，但你惊出一身冷汗。", "warning")
            return fsm.STAGES.S0_CLEAN
        end
    elseif cur == fsm.STAGES.S2_INCUBATING then
        local s3_dur = safe.rand_int(120, 480)
        safe.char_set("crossed_inf_stage", fsm.STAGES.S3_PRODROME)
        safe.char_set("crossed_inf_deadline", turn + s3_dur)
        safe.remove_effect(character, "eff_crossed_s2_incubating")
        safe.add_effect(character, "eff_crossed_s3_prodrome", s3_dur + 60, { intensity = 1 })
        safe.msg("【S3 前驱症状】剧烈发热与偏头痛骤然爆发，理智开始被扭曲的冲动撕扯……", "bad")
        return fsm.STAGES.S3_PRODROME
    elseif cur == fsm.STAGES.S3_PRODROME then
        local s4_dur = safe.rand_int(180, 600)
        safe.char_set("crossed_inf_stage", fsm.STAGES.S4_RASH_ONSET)
        safe.char_set("crossed_inf_deadline", turn + s4_dur)
        safe.remove_effect(character, "eff_crossed_s3_prodrome")
        safe.add_effect(character, "eff_crossed_s4_rash", s4_dur + 120, { intensity = 1 })
        safe.msg("【S4 血十字浮现】暗红色十字皮疹从鼻梁蔓延至眉骨！你在彻底失去人性前只剩最后几分钟！", "bad")
        return fsm.STAGES.S4_RASH_ONSET
    elseif cur == fsm.STAGES.S4_RASH_ONSET then
        safe.char_set("crossed_inf_stage", fsm.STAGES.S5_TURNED)
        safe.char_set("crossed_inf_deadline", 0)
        safe.msg("【终局 · 意识沦丧】最后一丝人性熄灭了。你的嘴角不受控制地咧开，成为了荒原上又一名血十字猎手。", "bad")
        if ccb.presentation and ccb.presentation.notice then
            pcall(ccb.presentation.notice,
                "【《血十字》单机悼词】\n\n" ..
                "高危体液突破了你的最后一道防线。\n" ..
                "暗红十字爬上你的眉骨，理智彻底崩塌——你不再是幸存者，而是这片焦土上新的猎手。\n\n" ..
                "谨记生物安全守则：护目镜、面屏、防暴叉与 30 秒黄金洗消。")
        end
        if character ~= nil and ccb.services and ccb.services.characters and ccb.services.characters.die then
            pcall(ccb.services.characters.die, character)
        end
        return fsm.STAGES.S5_TURNED
    end

    return cur
end

return fsm
