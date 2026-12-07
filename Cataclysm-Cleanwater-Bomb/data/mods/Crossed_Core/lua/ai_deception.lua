local ccb = require("ccb")
local safe = require("lua.safe_api")
local blackboard = require("lua.ai_blackboard")

local deception = {}

-- 支柱 6：假求救伏击网、高感知/望远镜公平破绽线索、物资钓鱼

local TELL_CLUES = {
    "你眯眼细看：那名「求救者」围巾遮得极严实，但眉骨边缘隐约露出一道暗红色肿胀皮疹！",
    "你的直觉拉响警报：他的靴尖紧绷朝向冲刺姿态，旁边暗窗后还有两道压低呼吸的黑影！",
    "仔细观察后你发现地面有刻意抹去的拖拽血痕——这是一个血十字假求救伏击网！",
}

-- 公平破绽检测：高感知 (PER >= 10) 或持望远镜在 10~14 格观察可提前识破伪装！
function deception.inspect_lure(player_per, has_binoculars, dist)
    local effective_per = (player_per or 8) + (has_binoculars and 4 or 0)
    if dist >= 7 and dist <= 16 and effective_per >= 10 then
        local idx = safe.rand_int(1, #TELL_CLUES)
        local clue = TELL_CLUES[idx]
        safe.msg("【识破伪装！】" .. clue, "good")
        return true, clue
    end
    return false, nil
end

-- 轻信靠近至 <= 6 格：诱饵扯下围巾瞬间翻脸 (npcs.become_hostile)，暗处伏兵合围！
function deception.evaluate_lure_trigger(lure_npc, lure_pos, player_pos, squad)
    local d = safe.dist(lure_pos, player_pos)
    if d > 6 then
        return false, d
    end
    if lure_npc ~= nil and type(lure_npc) ~= "table" and ccb.services and ccb.services.npcs and ccb.services.npcs.become_hostile then
        safe.call(ccb.services.npcs.become_hostile, lure_npc, "血十字假求救诱饵翻脸！")
    end
    if type(lure_npc) == "table" then
        lure_npc.hostile = true
    end
    if squad then
        squad.state = blackboard.STATES.AMBUSH
        blackboard.push_callout(squad, "「哈哈哈上钩了！扯围巾——四周暗角全出来围住他！」", true)
    end
    safe.emit_sound(lure_pos, 35, "撕裂般的癫狂大笑与破门声！")
    safe.msg("【伏击！】那名「伤员」猛地扯下围巾，露出额鼻鲜红的血十字皮疹！四周暗影里同时冲出伏兵！", "bad")
    return true, d
end

return deception
