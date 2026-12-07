local ccb = require("ccb")
local safe = require("lua.safe_api")
local config = require("lua.config")
local director = require("lua.ai_director")
local blackboard = require("lua.ai_blackboard")

local tactics = {}

-- 支柱 1：活人生理审时度势（重伤动脉出血后撤止血 + 换弹撤掩体 + 夜视光影限制）
function tactics.evaluate_living_physiology(member, squad, now_turn)
    local psy = blackboard.compute_psychology(member, squad, now_turn)
    if psy.frenzied then
        return { action = "FRENZY_CHARGE", note = "狂笑失控冲锋" }
    end

    -- 冷静度 >= 50 且重伤/大出血 -> 战术撤退止血，不盲目送死
    if psy.eff_discipline >= 50 and ((member.hp_pct or 100) <= 35 or member.bleeding) then
        return {
            action = "RETREAT_BANDAGE",
            callout = "「啧，流血了……掩护我退去巷尾包扎一下，等会儿再剥了他的皮！」",
        }
    end

    -- 持枪者弹匣打空 -> 退掩体换弹（发出咔哒声作为玩家反扑窗口）或切近战
    if member.has_gun and (member.mag_ammo or 0) <= 0 then
        if (member.reserve_ammo or 0) > 0 then
            return {
                action = "RELOAD_IN_COVER",
                sound_cue = "（掩体后传来金属弹匣脱扣与上膛的咔哒声！）",
            }
        else
            return {
                action = "SWITCH_MELEE",
                callout = "「子弹打光了！拔刀——老子要亲手割开他的面罩！」",
            }
        end
    end

    return { action = "ENGAGE_TACTICAL", policy = blackboard.choose_attack_policy(squad) }
end

-- 支柱 2：真实痕迹学侦察（血迹 / 撬门 / 丢弃物 / 余火 / 夜间手电漏光）-> ROOM_CLEAR 逐屋清剿
function tactics.scan_forensic_traces(squad, observer_pos, trace_samples)
    local cfg = config.current()
    if not cfg.room_clear_enabled or not squad then
        return false, nil
    end

    local found = nil
    -- 支持测试注入或真实 CCB 环境扫描
    if type(trace_samples) == "table" and #trace_samples > 0 then
        found = trace_samples[1]
    elseif observer_pos and ccb.services and ccb.services.world then
        if ccb.services.world.field_strength then
            local bstr, ok = safe.call(ccb.services.world.field_strength, observer_pos, "fd_blood")
            if ok and type(bstr) == "number" and bstr > 0 then
                found = { kind = "fresh_blood", pos = observer_pos, desc = "新鲜血脚印" }
            end
        end
        if not found and ccb.services.world.light_level then
            local ll, ok = safe.call(ccb.services.world.light_level, observer_pos)
            if ok and type(ll) == "number" and ll >= 12 then
                found = { kind = "light_leak", pos = observer_pos, desc = "门窗缝隙透出的手电/炉火微光" }
            end
        end
    end

    if found then
        squad.trace_pos = found.pos or observer_pos
        if squad.state == blackboard.STATES.PATROL then
            squad.state = blackboard.STATES.INVESTIGATE_TRACE
            blackboard.push_callout(
                squad,
                string.format("「慢着！地上有%s……里面藏着活人，别惊动他，摸过去！」", found.desc or "新鲜痕迹"),
                true
            )
            return true, blackboard.STATES.INVESTIGATE_TRACE
        elseif squad.state == blackboard.STATES.INVESTIGATE_TRACE then
            squad.state = blackboard.STATES.ROOM_CLEAR
            blackboard.assign_roles(squad)
            blackboard.push_callout(
                squad,
                "「锁被撬过了，人就在这栋楼里！1 个守后门，剩下两个逐屋推门清查！」",
                true
            )
            safe.msg("门外传来压低嗓音的窃笑与分头包抄的脚步声——血十字发现了你的痕迹，正在逐屋清剿！", "bad")
            return true, blackboard.STATES.ROOM_CLEAR
        end
    end
    return false, squad.state
end

-- 支柱 5：建筑围困与「三步火攻逼出」（扫描全出口 -> 后门布雷 -> 外窗纵火放烟）
function tactics.execute_shelter_siege(squad, shelter_exits)
    if not squad then
        return { executed = false }
    end
    squad.state = blackboard.STATES.SIEGE
    if type(shelter_exits) == "table" and #shelter_exits > 0 then
        squad.shelter_exits = shelter_exits
    end
    local exits = squad.shelter_exits or {}
    local actions = {}

    -- Step 1: 枚举全出口并架枪封锁主门
    if squad.siege_step <= 1 then
        squad.siege_step = 2
        table.insert(actions, { step = 1, kind = "OVERWATCH_MAIN_EXIT", exits = #exits })
        blackboard.push_callout(squad, "「查清这屋子全部门窗了！架枪封住正门，别放跑他！」", true)
    end

    -- Step 2: TRAPPER 在侧门/后窗外 1 格埋涂血铁蒺藜/捕兽夹
    if squad.siege_step == 2 then
        squad.siege_step = 3
        for idx, ex in ipairs(exits) do
            if idx >= 2 or #exits == 1 then
                safe.set_trap(ex, "tr_caltrops")
                table.insert(actions, { step = 2, kind = "PLACE_REAR_TRAP", pos = ex, trap = "tr_caltrops" })
            end
        end
        blackboard.push_callout(squad, "「后门和侧窗外头埋好铁蒺藜了，敢跳窗就扎穿他的靴底！」", true)
    end

    -- Step 3: ARSONIST 在外窗/木墙纵火放烟逼出
    if squad.siege_step >= 3 then
        local fire_pos = exits[1] or squad.target_pos or squad.anchor
        safe.emit_field(fire_pos, "fd_fire", 2)
        safe.emit_field(fire_pos, "fd_smoke", 3)
        table.insert(actions, { step = 3, kind = "IGNITE_EXTERIOR", pos = fire_pos })
        blackboard.push_callout(squad, "「点着了！嘿嘿嘿，浓烟灌进去了——出来喘口气啊，小白鼠！」", true)
        safe.msg("【建筑围困】窗外骤然腾起刺鼻浓烟与橘红火光！血十字正在用火攻把你逼出安全屋！", "bad")
    end

    return { executed = true, actions = actions, siege_step = squad.siege_step }
end

-- 支柱 7：反载具战术与无人车破坏
function tactics.sabotage_unattended_vehicle(squad, vehicle_pos, vehicle_handle)
    local cfg = config.current()
    if not cfg.vehicle_sabotage_enabled then
        return nil
    end
    local roll = safe.rand_int(1, 3)
    if roll == 1 then
        safe.set_trap(vehicle_pos, "tr_beartrap")
        blackboard.push_callout(squad, "「发现一辆空车！在驾驶座门外埋个捕兽夹，等车主回来踩个正着！」", true)
        return "TRAP_DRIVER_DOOR"
    elseif roll == 2 then
        if vehicle_handle and ccb.services and ccb.services.vehicles and ccb.services.vehicles.set_part_enabled then
            safe.call(ccb.services.vehicles.set_part_enabled, vehicle_handle, "horn", true)
        end
        safe.emit_sound(vehicle_pos, 55, "刺耳的汽车防盗警报声！")
        safe.broadcast_horde(vehicle_pos, 45, 35)
        blackboard.push_callout(squad, "「把这辆车的警报拉响，把附近弟兄都喊来守株待兔！」", true)
        return "TRIGGER_ALARM"
    else
        safe.emit_field(vehicle_pos, "fd_fire", 1)
        blackboard.push_callout(squad, "「扎破轮胎断他后路，看他待会儿拿什么逃！」", true)
        return "DISABLE_VEHICLE"
    end
end

-- 支柱 9：夜间「熬鹰」心理战（打断睡眠并拉升恐慌）
function tactics.night_sleep_harassment(squad, target_pos, is_night)
    local cfg = config.current()
    if not cfg.night_harass_enabled or not is_night or not target_pos then
        return false
    end
    local offset_x = safe.rand_int(-7, 7)
    local offset_y = safe.rand_int(-7, 7)
    if math.abs(offset_x) < 4 and math.abs(offset_y) < 4 then
        offset_x = 6
    end
    local noise_pos = { x = target_pos.x + offset_x, y = target_pos.y + offset_y, z = target_pos.z or 0 }
    safe.emit_sound(noise_pos, 32, "屋外传来金属棒敲击铁皮与诡异的窃笑声！")
    safe.msg("【夜间熬鹰】黑暗中的窗外突然响起有节奏的铁皮敲击声与嘶哑嗤笑，随后脚步迅速远去……", "warning")
    blackboard.push_callout(squad, "「别让他睡踏实，半小时换个方向再砸他玻璃！」", true)
    return true
end

return tactics
