local ccb = require("ccb")
local safe = require("lua.safe_api")
local config = require("lua.config")
local fluid = require("lua.fluid_exposure")
local fsm = require("lua.infection_fsm")

local psy = {}

-- 单人高拟真心理系统（肾上腺素飙升 / 应激跌落 / 孤立恐慌与风声鹤唳幻听）
-- + 单人 NPC 同伴人性危机（隐瞒暴露、主动坦白、S4 反戈）

function psy.get_panic()
    return safe.char_get("crossed_panic", 10.0)
end

function psy.adjust_panic(delta)
    local scale = config.current().panic_scale or 1.0
    local cur = psy.get_panic()
    local applied = delta > 0 and (delta * scale) or delta
    local nxt = math.max(0.0, math.min(100.0, cur + applied))
    safe.char_set("crossed_panic", nxt)
    return nxt
end

-- 生死一线触发战斗肾上腺素，120 秒后转入急性应激跌落 (ASD Crash)
function psy.trigger_combat_adrenaline(character, now_turn)
    local turn = now_turn or safe.turn()
    local cd = safe.char_get("crossed_adrenaline_cd", 0)
    if turn < cd then
        return false
    end
    safe.char_set("crossed_adrenaline_cd", turn + 300)
    safe.char_set("crossed_adrenaline_crash_at", turn + 90)
    safe.add_effect(character, "eff_crossed_adrenaline", 90, { intensity = 1 })
    psy.adjust_panic(8.0)
    return true
end

-- 周期更新心理状态（每 20 回合调用一次）
function psy.tick_psychology(character, in_combat, is_night, now_turn)
    local turn = now_turn or safe.turn()

    -- 检查肾上腺素退潮 -> 触发 ASD 应激跌落
    local crash_at = safe.char_get("crossed_adrenaline_crash_at", 0)
    if crash_at > 0 and turn >= crash_at and not in_combat then
        safe.char_set("crossed_adrenaline_crash_at", 0)
        safe.remove_effect(character, "eff_crossed_adrenaline")
        safe.add_effect(character, "eff_crossed_asd_crash", 120, { intensity = 1 })
    end

    -- 恐慌曲线：交战 / 沾染 / 疑似暴露 / 夜间独处推高恐慌；安全洁净环境缓慢回落
    local delta = -1.5
    if in_combat then
        delta = 4.0
    elseif fsm.get_stage() >= fsm.STAGES.S1_SURFACE then
        delta = 6.5
    elseif safe.char_get("crossed_gear_taint", 0) > 0 then
        delta = 2.0
    elseif is_night then
        delta = 0.8
    end

    local panic = psy.adjust_panic(delta)
    if panic >= 65.0 then
        safe.add_effect(character, "eff_crossed_panic", 60, { intensity = 3 })
        -- 风声鹤唳幻听（黑暗中偶发虚假刮擦声或窃笑，真假难辨！）
        if not in_combat and safe.rand_chance(is_night and 0.18 or 0.08) then
            local phantoms = {
                "【风声鹤唳】你猛地屏住呼吸——黑暗中的窗外似乎传来指甲刮擦玻璃的细响……但再听又一片死寂。",
                "【风声鹤唳】远处隐约飘来一阵扭曲的嗤笑，你握紧武器盯紧门缝，分不清那是血十字还是紧绷的神经。",
                "【风声鹤唳】楼上好像响起了一声轻脚步……你的后背瞬间被冷汗浸透。",
            }
            safe.msg(phantoms[safe.rand_int(1, #phantoms)], "warning")
        end
    elseif panic >= 40.0 then
        safe.add_effect(character, "eff_crossed_panic", 60, { intensity = 2 })
    elseif panic >= 20.0 then
        safe.add_effect(character, "eff_crossed_panic", 60, { intensity = 1 })
    else
        safe.remove_effect(character, "eff_crossed_panic")
    end

    return panic
end

-- 精神锚点：安全屋内热食/听音乐/阅读/与可信同伴交谈可显著平复恐慌
function psy.apply_mental_anchor(character, label, relief)
    local nxt = psy.adjust_panic(-(relief or 18.0))
    safe.msg(string.format("【精神锚点 · %s】紧绷的神经稍稍缓和，恐慌指数降至 %.0f%%。", label or "片刻安宁", nxt), "good")
    if nxt < 20.0 then
        safe.remove_effect(character, "eff_crossed_panic")
    end
    return nxt
end

-- ============================================================================
-- 单人 NPC 同伴防化与人性戏剧（隐瞒暴露 vs 主动坦白 vs S4 转化反戈）
-- ============================================================================

function psy.get_companion_records()
    local rec = safe.world_get("crossed_companions", nil)
    if type(rec) ~= "table" then
        rec = {}
    end
    return rec
end

function psy.save_companion_records(rec)
    safe.world_set("crossed_companions", rec)
end

-- 同伴在战斗中遭遇体液溅射：高信任/诚实性格会主动坦白；低信任/胆小性格会隐瞒暴露！
function psy.record_companion_exposure(comp_id, comp_name, trust_score, net_load, now_turn)
    local rec = psy.get_companion_records()
    local entry = rec[comp_id] or {
        id = comp_id,
        name = comp_name or "同行幸存者",
        trust = trust_score or 50,
        stage = 0,
        hidden = false,
        deadline = 0,
    }
    entry.trust = trust_score or entry.trust
    local turn = now_turn or safe.turn()

    if net_load >= 15.0 and entry.stage < 2 then
        entry.stage = 2 -- 进入潜伏
        entry.deadline = turn + safe.rand_int(180, 420)
        if entry.trust >= 60 then
            entry.hidden = false
            safe.msg(
                string.format("【同伴坦白】%s 颤抖着扶住墙：「刚才血溅进我眼睛了……趁我还清醒，帮我洗一洗，或者给我留一发子弹。」", entry.name),
                "bad"
            )
        else
            entry.hidden = true -- 恐惧导致隐瞒！玩家只能靠「检视同伴/试纸排查」发现异常发热！
        end
    end

    rec[comp_id] = entry
    psy.save_companion_records(rec)
    return entry
end

-- 玩家在自检终端或对话中排查同伴健康：揭穿隐瞒暴露！
function psy.screen_companions()
    local rec = psy.get_companion_records()
    local findings = {}
    for cid, entry in pairs(rec) do
        if entry.stage >= 2 then
            entry.hidden = false
            table.insert(findings, {
                id = cid,
                name = entry.name,
                stage = entry.stage,
                alert = string.format("【高危检出！】%s 体温异常偏高、眼白充血并隐瞒了体液暴露（当前阶段 S%d）！", entry.name, entry.stage),
            })
        else
            table.insert(findings, {
                id = cid,
                name = entry.name,
                stage = 0,
                alert = string.format("%s 体征平稳，护具与皮肤未见明显感染血迹。", entry.name),
            })
        end
    end
    psy.save_companion_records(rec)
    return findings
end

-- 推进同伴 S2 -> S4 转化危机
function psy.tick_companions(now_turn)
    local turn = now_turn or safe.turn()
    local rec = psy.get_companion_records()
    local changed = false
    local turned_ids = {}

    for cid, entry in pairs(rec) do
        if entry.stage >= 2 and entry.stage < 4 and entry.deadline > 0 and turn >= entry.deadline then
            entry.stage = 4
            entry.hidden = false
            changed = true
            table.insert(turned_ids, cid)
            safe.msg(
                string.format("【人性危机 · S4 爆发！】%s 的额头与鼻梁骤然浮现暗红十字疹！对方呼吸变得粗重扭曲——立刻隔离或先发制人！", entry.name),
                "bad"
            )
        end
    end
    if changed then
        psy.save_companion_records(rec)
    end
    return turned_ids
end

return psy
