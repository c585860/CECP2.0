local safe = require("lua.safe_api")

local timeline = {}

-- 突发日文明逐小时崩塌时间线（Day 0 -> Day 1-3 停电停水 -> Day 4-14 血色猎场与假信号 -> Day 15+ 严冬冬营）

timeline.PHASES = {
    {
        id = "day0_outbreak",
        min_hours = 0,
        title = "第 0 日 · 突发崩盘（0–12 小时）",
        broadcast = "【应急频道 162.55MHz · CDC 紧急通报】全城爆发高传染性体液狂化疫情！严禁徒手接触任何额鼻出现十字皮疹的伤者！立刻佩戴护目镜、面罩与防溅外衣，远离主干道堵车区！",
    },
    {
        id = "day1_blackout",
        min_hours = 12,
        title = "第 1–3 日 · 电网跳闸与水压归零",
        broadcast = "【自动循环录音】市政变电站无人值守陆续跳闸，自来水管网压力归零。所有仍在收听的市民请立即蓄水、封堵底楼门窗，不要轻信未经验证的街头求救声……（刺啦——信号中断）",
    },
    {
        id = "day4_hunt",
        min_hours = 72,
        title = "第 4–14 日 · 血色猎场与钓鱼信号",
        broadcast = "【杂音夹杂的民用波段】「……救命，我们在街角药房二楼……物资很多，快来帮帮我们……」（背景深处隐约传来一声压抑不住的诡异嗤笑）",
    },
    {
        id = "day15_winter_camps",
        min_hours = 336,
        title = "第 15 日+ · 幸存猎手与血十字冬营",
        broadcast = "【CDC 残部加密电文】无组织散兵已在严寒与饥饿中大幅减员，但活下来的全是极端狡猾的 T3/T4 猎手——他们正占据超市、医院与加油站建立供暖囤粮的「血十字冬营」。",
    },
}

function timeline.elapsed_hours(now_turn)
    local start_turn = safe.world_get("crossed_start_turn", 0)
    local t = now_turn or safe.turn()
    if t < start_turn then
        return 0
    end
    return math.floor((t - start_turn) / 3600)
end

function timeline.current_phase(now_turn)
    local hrs = timeline.elapsed_hours(now_turn)
    local best = timeline.PHASES[1]
    for _, ph in ipairs(timeline.PHASES) do
        if hrs >= ph.min_hours then
            best = ph
        end
    end
    return best, hrs
end

function timeline.tick(now_turn)
    local ph, hrs = timeline.current_phase(now_turn)
    local last_id = safe.world_get("crossed_timeline_phase_id", "")
    if last_id ~= ph.id then
        safe.world_set("crossed_timeline_phase_id", ph.id)
        safe.msg("【突发日演进 · " .. ph.title .. "】", "warning")
        safe.msg(ph.broadcast, "info")
        return true, ph, hrs
    end
    return false, ph, hrs
end

return timeline
