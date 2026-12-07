local safe = require("lua.safe_api")
local config = require("lua.config")
local director = require("lua.ai_director")
local fluid = require("lua.fluid_exposure")

local blackboard = {}

-- 30 格分帧缓存小队战术黑板 (SquadBlackboard) + 7 角色分工 + 门口止损 + 克制/癫狂双态心理

blackboard.ROLES = {
    "BAIT",      -- 正面牵制
    "FLANKER",   -- 视线盲区绕后
    "TRAPPER",   -- 后门/窄道布雷
    "ARSONIST",  -- 窗外纵火逼出
    "OVERWATCH", -- 暗处架枪封锁
    "SABOTEUR",  -- 毁车/断水电/夜间熬鹰
    "LURE",      -- 伪装求救诱饵
}

blackboard.STATES = {
    PATROL = "PATROL",
    INVESTIGATE_TRACE = "INVESTIGATE_TRACE",
    ROOM_CLEAR = "ROOM_CLEAR",
    AMBUSH = "AMBUSH",
    ENCIRCLE = "ENCIRCLE",
    SIEGE = "SIEGE",
    HARASS = "HARASS",
    REGROUP = "REGROUP",
}

-- 内存态活跃小队黑板表（按 5 回合刷新，避免持久化膨胀）
local squads = {}
local last_radio_lines = {}

function blackboard.reset()
    squads = {}
    last_radio_lines = {}
end

function blackboard.get_recent_radio_lines()
    return last_radio_lines
end

function blackboard.push_callout(squad, line, is_radio)
    if not line or line == "" then
        return
    end
    local entry = {
        turn = safe.turn(),
        squad_id = squad and squad.id or "alpha",
        text = line,
        pos = squad and squad.anchor or nil,
        radio = is_radio == true,
    }
    table.insert(last_radio_lines, entry)
    while #last_radio_lines > 16 do
        table.remove(last_radio_lines, 1)
    end
end

function blackboard.get_or_create_squad(squad_id, anchor_pos)
    local sq = squads[squad_id]
    if sq then
        return sq
    end
    sq = {
        id = squad_id,
        anchor = anchor_pos or { x = 0, y = 0, z = 0 },
        state = blackboard.STATES.PATROL,
        last_refresh_turn = -999,
        members = {},         -- { id -> { role, hp_pct, discipline, frenzy, ammo, pos, tier } }
        choke_deaths = {},    -- "cx_cy" -> count
        target_pos = nil,
        target_ppe = { eye_block = 0.0, mouth_block = 0.0, bleeding = false, airtight = false },
        shelter_exits = {},
        trace_pos = nil,
        alpha_present = false,
        siege_step = 0,
        last_callout_turn = -999,
    }
    squads[squad_id] = sq
    return sq
end

function blackboard.get_squad(squad_id)
    return squads[squad_id]
end

-- 双态心理计算：eff_disc >= frenzy (冷静战术) vs frenzy > eff_disc (狂笑失控内讧)
function blackboard.compute_psychology(member, squad, now_turn)
    local cfg = config.current()
    local base_disc = (member.discipline or 45) + (cfg.discipline_bonus or 0)
    local frenzy = member.frenzy or 35

    -- T4 头领 25 格镇压光环：+40 discipline
    if squad and squad.alpha_present then
        base_disc = base_disc + 40
    end
    -- 若区域正处于头领被斩首后的崩盘期：discipline -45, frenzy +55
    if squad and director.is_region_in_collapse(squad.anchor, now_turn) then
        base_disc = base_disc - 45
        frenzy = frenzy + 55
    end

    local is_frenzied = frenzy > base_disc
    return {
        eff_discipline = base_disc,
        frenzy = frenzy,
        frenzied = is_frenzied,
        mode = is_frenzied and "FRENZY" or "CALM",
    }
end

-- 刷新小队目标画像（精准读取玩家 PPE 阻断、伤口出血与防化服状态）
function blackboard.update_target_profile(squad, target_char, target_pos, now_turn)
    local turn = now_turn or safe.turn()
    if turn - squad.last_refresh_turn < config.PERF.blackboard_refresh_turns and squad.target_pos ~= nil then
        return squad.target_ppe
    end
    squad.last_refresh_turn = turn
    squad.target_pos = target_pos or safe.pos_of(target_char)

    if target_char ~= nil then
        local ppe = fluid.profile_character_ppe(target_char)
        local bleeding = fluid.is_character_bleeding(target_char)
        squad.target_ppe = {
            eye_block = ppe.eye_block,
            mouth_block = ppe.mouth_block,
            airtight = ppe.has_airtight,
            bleeding = bleeding,
            -- 目标防化度极高 -> 禁止浪费吐血，转火攻热应激/护具破甲/腿部陷阱！
            high_seal = (ppe.eye_block >= 0.85 and ppe.mouth_block >= 0.85),
        }
    end
    return squad.target_ppe
end

-- 支柱 4：目标 PPE 自适应反制决策
function blackboard.choose_attack_policy(squad)
    local prof = squad.target_ppe or {}
    if prof.high_seal then
        return {
            allow_spit = false,
            preferred = prof.airtight and "HEAT_AND_TRAP" or "ARMOR_SHRED_AND_TRAP",
            callout = "「那家伙戴着全面防毒面具！别浪费吐血——放火烤熟他，往腿下扔铁蒺藜！」",
        }
    end
    if prof.bleeding then
        return {
            allow_spit = true,
            preferred = "BLOOD_BLADE_AND_SPIT",
            callout = "「他在流血！贴上去把血抹进他的伤口里，嘿嘿嘿！」",
        }
    end
    return {
        allow_spit = true,
        preferred = "FACE_SPIT_AND_FLANK",
        callout = "「他没戴护目镜！往眼睛里吐血，侧面包抄！」",
    }
end

-- 支柱 3：葫芦娃止损机制 —— 同一 3x3 狭口连死 >= 2 人，立即脱离正面近战切换 SIEGE！
function blackboard.record_member_death(squad, death_pos, killer_pos)
    if not squad or not death_pos then
        return false
    end
    local cx = math.floor((death_pos.x or 0) / 3)
    local cy = math.floor((death_pos.y or 0) / 3)
    local key = string.format("%d_%d", cx, cy)
    squad.choke_deaths[key] = (squad.choke_deaths[key] or 0) + 1

    if squad.choke_deaths[key] >= 2 then
        squad.state = blackboard.STATES.SIEGE
        squad.siege_step = math.max(1, squad.siege_step)
        director.record_player_habit(death_pos, "door_camp", 25)
        blackboard.push_callout(
            squad,
            "【战术口哨】「蠢货们别再往门口送死了！全体退后——封住后门埋铁蒺藜，绕去外窗点火逼他出来！」",
            true
        )
        safe.msg("你听见门外传来一阵急促而冰冷的哨声——血十字停止了无脑冲门，开始向四周散开围困！", "warning")
        blackboard.assign_roles(squad)
        return true
    end
    return false
end

-- 按小队当前状态与区域反制动态分配 7 角色
function blackboard.assign_roles(squad)
    local list = {}
    for mid, m in pairs(squad.members) do
        table.insert(list, { id = mid, data = m })
    end
    table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end)

    local cm = director.active_countermeasures(squad.anchor)
    local template
    if squad.state == blackboard.STATES.SIEGE or cm.anti_door_camp then
        template = { "TRAPPER", "ARSONIST", "OVERWATCH", "FLANKER", "SABOTEUR", "BAIT" }
    elseif squad.state == blackboard.STATES.ROOM_CLEAR then
        template = { "OVERWATCH", "BAIT", "FLANKER", "TRAPPER", "ARSONIST" }
    elseif cm.anti_sniper then
        template = { "FLANKER", "OVERWATCH", "ARSONIST", "BAIT", "TRAPPER" }
    else
        template = { "BAIT", "FLANKER", "OVERWATCH", "TRAPPER", "ARSONIST", "SABOTEUR" }
    end

    for i, item in ipairs(list) do
        local role = template[((i - 1) % #template) + 1]
        if item.data.is_lure then
            role = "LURE"
        end
        item.data.role = role
    end
    return list
end

return blackboard
