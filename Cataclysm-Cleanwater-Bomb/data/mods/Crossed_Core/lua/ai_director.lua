local safe = require("lua.safe_api")
local config = require("lua.config")

local director = {}

-- 单机张力导演 + 玩家习惯学习库 (Nemesis Adaptation) + 区域 T4 头领生命周期与斩首重置

function director.region_key(pos)
    if not pos then
        return "region_0_0"
    end
    local rx = math.floor((pos.x or 0) / 180)
    local ry = math.floor((pos.y or 0) / 180)
    return string.format("region_%d_%d", rx, ry)
end

function director.get_tension()
    return safe.world_get("crossed_tension", 25)
end

function director.adjust_tension(delta)
    local cur = director.get_tension()
    local nxt = math.max(0, math.min(100, cur + delta))
    safe.world_set("crossed_tension", nxt)
    return nxt
end

-- 呼吸节拍：高压追猎(>=75) -> 喘息洗消窗口 -> 暗流潜伏
function director.tick_pacing(now_turn, in_combat)
    local t = director.get_tension()
    local phase = safe.world_get("crossed_pacing_phase", "prowl")
    if in_combat then
        t = director.adjust_tension(6)
        if t >= 82 then
            safe.world_set("crossed_pacing_phase", "climax")
        end
    else
        if phase == "climax" and t >= 70 then
            safe.world_set("crossed_pacing_phase", "breather")
            safe.world_set("crossed_breather_until", (now_turn or safe.turn()) + 360) -- ~6 分钟到游戏数小时呼吸窗口
        elseif phase == "breather" then
            t = director.adjust_tension(-4)
            local until_t = safe.world_get("crossed_breather_until", 0)
            if (now_turn or safe.turn()) >= until_t or t <= 25 then
                safe.world_set("crossed_pacing_phase", "prowl")
            end
        else
            t = director.adjust_tension(t < 30 and 1 or -1)
        end
    end
    return t, safe.world_get("crossed_pacing_phase", "prowl")
end

-- 读取某区域的习惯适应统计
function director.get_adaptation(reg_id)
    local key = "crossed_adapt_" .. tostring(reg_id)
    local tbl = safe.world_get(key, nil)
    if type(tbl) ~= "table" then
        tbl = {
            door_camp = 0,
            night_stealth = 0,
            sniper = 0,
            vehicle_ram = 0,
            trap_spam = 0,
            alpha_alive = true,
            alpha_kills_total = 0,
        }
    end
    return tbl
end

function director.save_adaptation(reg_id, tbl)
    local key = "crossed_adapt_" .. tostring(reg_id)
    safe.world_set(key, tbl)
end

-- 记录玩家惯用致胜套路（仅在区域 T4 头领存活时生效积累！）
function director.record_player_habit(pos, habit_key, amount)
    local reg = director.region_key(pos)
    local tbl = director.get_adaptation(reg)
    if not tbl.alpha_alive then
        return tbl
    end
    local rate = config.current().adaptation_rate or 1.0
    local cur = tbl[habit_key] or 0
    tbl[habit_key] = math.min(100, cur + math.floor((amount or 15) * rate))
    director.save_adaptation(reg, tbl)
    return tbl
end

-- 获取区域当前激活的反制策略列表
function director.active_countermeasures(pos)
    local tbl = director.get_adaptation(director.region_key(pos))
    local out = {}
    if not tbl.alpha_alive then
        return out
    end
    if (tbl.door_camp or 0) >= 30 then out.anti_door_camp = true end
    if (tbl.night_stealth or 0) >= 30 then out.anti_night_stealth = true end
    if (tbl.sniper or 0) >= 30 then out.anti_sniper = true end
    if (tbl.vehicle_ram or 0) >= 30 then out.anti_vehicle = true end
    if (tbl.trap_spam or 0) >= 30 then out.anti_trap = true end
    return out
end

-- 斩首区域 T4 头领：周边下属瞬间克制崩盘 (discipline -45, frenzy +55) 并清零区域学习度！
function director.on_alpha_killed(pos)
    local reg = director.region_key(pos)
    local tbl = director.get_adaptation(reg)
    tbl.door_camp = 0
    tbl.night_stealth = 0
    tbl.sniper = 0
    tbl.vehicle_ram = 0
    tbl.trap_spam = 0
    tbl.alpha_alive = false
    tbl.alpha_kills_total = (tbl.alpha_kills_total or 0) + 1
    director.save_adaptation(reg, tbl)

    local total_alphas = safe.world_get("crossed_alphas_decapitated", 0) + 1
    safe.world_set("crossed_alphas_decapitated", total_alphas)
    safe.world_set("crossed_collapse_until_" .. reg, safe.turn() + 180)
    director.adjust_tension(-35)

    safe.msg(
        string.format(
            "【斩首成功！】该区域的 T4 血十字头领已毙命（累计斩首 %d 名）！周边血十字失去指挥镇压，陷入狂笑失控与内讧，该区战术学习度已清零！",
            total_alphas
        ),
        "good"
    )
    return {
        region = reg,
        discipline_delta = -45,
        frenzy_delta = 55,
        total_decapitated = total_alphas,
    }
end

function director.is_region_in_collapse(pos, now_turn)
    local reg = director.region_key(pos)
    local until_t = safe.world_get("crossed_collapse_until_" .. reg, 0)
    return (now_turn or safe.turn()) < until_t
end

return director
