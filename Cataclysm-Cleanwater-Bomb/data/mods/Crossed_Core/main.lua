-- 《血十字 · Crossed Core》独立全面改动模组总入口 (CCB Lua Platform v1)
-- 零引擎耦合：可直接将 Crossed_Core 文件夹复制到任意 CCB / CECP2.0 的 mods 目录即插即用！

local ccb = require("ccb")
local safe = require("lua.safe_api")
local config = require("lua.config")
local fluid = require("lua.fluid_exposure")
local fsm = require("lua.infection_fsm")
local wash = require("lua.wash_and_ppe")
local director = require("lua.ai_director")
local blackboard = require("lua.ai_blackboard")
local tactics = require("lua.ai_tactics")
local deception = require("lua.ai_deception")
local intel = require("lua.intel_and_tools")
local psy = require("lua.psychology_and_companions")
local timeline = require("lua.world_timeline")
local content_items = require("lua.content_items")
local ui_codex = require("lua.ui_codex")

local M = {}

local function is_currently_night()
    if ccb.services and ccb.services.gameplay and ccb.services.gameplay.environment and ccb.services.gameplay.environment.is_night then
        local v, ok = safe.call(ccb.services.gameplay.environment.is_night)
        if ok then
            return v == true
        end
    end
    return false
end

local function count_nearby_crossed()
    local cnt = 0
    if ccb.services and ccb.services.creatures and ccb.services.creatures.visible_monsters then
        local mons, ok = safe.call(ccb.services.creatures.visible_monsters)
        if ok and type(mons) == "table" then
            local has_sp = ccb.services.creatures.has_species
            for _, mon in ipairs(mons) do
                if has_sp then
                    local v, hok = safe.call(has_sp, mon, "CROSSED")
                    if hok and v == true then
                        cnt = cnt + 1
                    end
                elseif safe.is_crossed_creature(mon) then
                    cnt = cnt + 1
                end
            end
        end
    end
    return cnt
end

-- 世界就绪：初始化突发日时间线并挂载幂等周期心跳
function M.on_world_ready(event)
    local now = safe.turn()
    if not safe.world_get("crossed_world_init", false) then
        safe.world_set("crossed_world_init", true)
        safe.world_set("crossed_start_turn", now)
        safe.world_set("crossed_preset", "outbreak")
        if ccb.tasks and ccb.tasks.after then
            pcall(ccb.tasks.after, 10, "crossed_heartbeat_10t", {}, 1, "world")
        end
    end
    if event and event.new_game then
        safe.msg("【《血十字 · Crossed Core》已激活】当前档位：" .. config.current().name .. "。", "warning")
        safe.msg("生存铁律：佩戴护目镜/面屏与防水手套，优先使用长柄防暴叉或远程武器，沾染体液后 30 秒内立刻洗消！", "info")
        timeline.tick(now)
    end
end

-- 每 10 回合世界心跳（幂等自重调度，亚毫秒预算）
function M.on_heartbeat_10t(_task)
    local now = safe.turn()
    local av = safe.avatar()
    local nearby_hostiles = count_nearby_crossed()
    local in_combat = nearby_hostiles > 0
    local night = is_currently_night()

    if av ~= nil then
        -- 1. 感染五阶段 FSM 推进
        fsm.tick(av, now)
        -- 2. 密闭防化服热应激
        fluid.tick_ppe_heat(av, in_combat)
        -- 3. 单人心理应激、恐慌与同伴危机（每 20 回合执行一次）
        if (now % 20) < 10 then
            psy.tick_psychology(av, in_combat, night, now)
            psy.tick_companions(now)
        end
        -- 4. 突发日时间线与张力导演
        timeline.tick(now)
        director.tick_pacing(now, in_combat)

        -- 5. 活跃小队黑板刷新 + 痕迹扫描 / 夜间熬鹰
        local ppos = safe.pos_of(av)
        if ppos ~= nil then
            local sq_id = "sq_" .. director.region_key(ppos)
            local sq = blackboard.get_or_create_squad(sq_id, ppos)
            if in_combat then
                blackboard.update_target_profile(sq, av, ppos, now)
                psy.trigger_combat_adrenaline(av, now)
            elseif night and director.get_tension() >= 55 and safe.rand_chance(0.04) then
                tactics.night_sleep_harassment(sq, ppos, true)
            end
        end
    end

    if ccb.tasks and ccb.tasks.after then
        pcall(ccb.tasks.after, 10, "crossed_heartbeat_10t", {}, 1, "world")
    end
end

-- 近战受击与反向溅血核心钩子
function M.on_melee_attacked(payload)
    if type(payload) ~= "table" then
        return
    end
    local attacker = payload.attacker
    local target = payload.target
    local weapon = payload.weapon
    local now = safe.turn()

    local atk_is_crossed = safe.is_crossed_creature(attacker)
    local tgt_is_crossed = safe.is_crossed_creature(target)
    local atk_is_avatar = safe.is_avatar(attacker)
    local tgt_is_avatar = safe.is_avatar(target)

    -- 情况 A：血十字攻击吃瓜群众/巡警 -> 标记感染，倒下后原地转化成新血十字（链式突发日爆发！）
    if atk_is_crossed and (not tgt_is_avatar) and safe.is_day0_civilian(target) then
        safe.add_effect(target, "eff_crossed_civ_infected", 600)
        local tpos = safe.pos_of(target)
        local av = safe.avatar()
        local ppos = av and safe.pos_of(av) or nil
        if tpos then
            safe.emit_field(tpos, "fd_crossed_blood", 1)
        end
        if ppos and tpos and safe.dist(ppos, tpos) <= 28 and safe.rand_chance(0.45) then
            safe.msg("【街区混乱】惨叫声刺破街道——一名逃散市民被血十字扑中面部，随时可能原地异变！趁乱抓紧搜刮防化物资！", "warning")
        end
        return
    end

    -- 情况 B：血十字攻击玩家（抓挠 / 深咬 / 涂血刃 / 吐血）
    if atk_is_crossed and tgt_is_avatar then
        local src = "scratch"
        local roll = safe.rand_int(1, 100)
        if roll <= 16 then
            src = "bite"
        elseif roll <= 42 then
            src = "blood_blade"
        end
        local res = fluid.resolve_exposure(target, {
            source = src,
            weapon_kind = "cut",
            dist = 1,
            zone = (roll <= 55) and "face" or "torso",
        })
        fsm.apply_exposure_outcome(target, res.outcome, res.net, now)
        psy.trigger_combat_adrenaline(target, now)
        return
    end

    -- 情况 B：玩家近战攻击血十字 -> 真实反向溅血（长柄防暴叉 0.35x vs 刀斧 1.25x vs 电锯 1.8x）！
    if atk_is_avatar and tgt_is_crossed then
        local wkind = fluid.classify_weapon(weapon)
        local ppos = safe.pos_of(attacker)
        local tpos = safe.pos_of(target)
        local dist = (ppos and tpos) and safe.dist(ppos, tpos) or 1
        local res = fluid.resolve_exposure(attacker, {
            source = "melee_splash",
            weapon_kind = wkind,
            dist = dist,
            zone = "face",
        })
        if res.outcome ~= "blocked" and res.outcome ~= "none" then
            fsm.apply_exposure_outcome(attacker, res.outcome, res.net, now)
        end
        -- 在血十字脚下溅落高危感染血迹
        if tpos then
            safe.emit_field(tpos, "fd_crossed_blood", 1)
        end
    end
end

-- 怪物死亡钩子：门口连死止损 + T4 头领斩首崩盘 + 击杀飞溅
function M.on_mon_death(payload)
    if type(payload) ~= "table" then
        return
    end
    local mon = payload.monster
    local killer = payload.killer
    if safe.is_day0_civilian(mon) then
        if safe.is_crossed_creature(killer) or safe.has_effect(mon, "eff_crossed_civ_infected") then
            local turned = safe.world_get("crossed_civs_turned", 0) + 1
            safe.world_set("crossed_civs_turned", turned)
            local mpos = safe.pos_of(mon)
            local av = safe.avatar()
            local ppos = av and safe.pos_of(av) or nil
            if mpos then
                safe.emit_field(mpos, "fd_crossed_blood", 2)
            end
            if ppos and mpos and safe.dist(ppos, mpos) <= 32 then
                safe.msg("【链式爆发！】倒下的市民面部暴起暗红十字疹，狂笑着重新爬起扑向人群！（本世界累计转化：" .. turned .. " 人）", "bad")
            end
        end
        return
    end
    if not safe.is_crossed_creature(mon) then
        return
    end

    local mpos = safe.pos_of(mon)
    local kpos = safe.pos_of(killer)
    local now = safe.turn()

    -- 血泊溅落
    if mpos then
        safe.emit_field(mpos, "fd_crossed_blood", 2)
    end

    -- 检查是否为 T4 区域头领被斩首 或 武装皮卡被打爆！
    local is_alpha = false
    local is_technical = false
    if ccb.services and ccb.services.creatures and ccb.services.creatures.snapshot then
        local snap, ok = safe.call(ccb.services.creatures.snapshot, mon)
        if ok and type(snap) == "table" then
            local tid = tostring(snap.type_id or snap.id or "")
            if tid:find("alpha", 1, true) then
                is_alpha = true
            elseif tid:find("technical", 1, true) then
                is_technical = true
            end
        end
    end

    if is_technical then
        safe.msg("【武装皮卡爆破！】血十字改装皮卡燃起黑烟停下，车内步枪手与榴弹手正跳车反扑！", "warning")
        return
    end

    if is_alpha then
        director.on_alpha_killed(mpos or kpos)
        return
    end

    -- 通知小队黑板：检查是否触发 3x3 狭口连死 2 人止损切换 SIEGE！
    if mpos then
        local sq = blackboard.get_or_create_squad("sq_" .. director.region_key(mpos), mpos)
        blackboard.record_member_death(sq, mpos, kpos)
    end

    -- 近距离击杀飞溅（dist <= 1 且由玩家近战击杀）
    if killer ~= nil and safe.is_avatar(killer) and mpos and kpos and safe.dist(mpos, kpos) <= 1 then
        local res = fluid.resolve_exposure(killer, {
            source = "melee_splash",
            weapon_kind = "cut",
            dist = 1,
            is_kill = true,
            zone = "face",
        })
        fsm.apply_exposure_outcome(killer, res.outcome, res.net, now)
    end
end

-- 远程开枪钩子：记录狙击习惯 + 枪声吸引血十字包抄
function M.on_shoot(payload)
    if type(payload) ~= "table" then
        return
    end
    local ch = payload.character
    if ch ~= nil and safe.is_avatar(ch) then
        local pos = safe.pos_of(ch)
        if pos then
            director.record_player_habit(pos, "sniper", 8)
            if director.get_tension() >= 40 then
                safe.broadcast_horde(pos, 40, 20)
            end
        end
    end
end

-- 对话启动钩子：S4 血十字疹浮现时幸存者据点立刻拉响检疫警报！
function M.on_dialogue_start(payload)
    if fsm.get_stage() >= fsm.STAGES.S4_RASH_ONSET then
        safe.msg("【检疫警报！】对方惊恐地指着你的额头：「你脸上长出血十字了——别过来！离我们远点！」", "bad")
    end
end

function M.on_sonic_decoy_task(task)
    if task and task.payload then
        intel.fire_sonic_decoy(task.payload)
    end
end

-- ============================================================================
-- 注册全部处理器、事件、原生钩子与原生可交互工具
-- ============================================================================
ccb.runtime.handler("crossed_world_ready", M.on_world_ready, 1)
ccb.runtime.handler("crossed_heartbeat_10t", M.on_heartbeat_10t, 1)
ccb.runtime.handler("crossed_hook_melee", M.on_melee_attacked, 1)
ccb.runtime.handler("crossed_hook_mon_death", M.on_mon_death, 1)
ccb.runtime.handler("crossed_hook_shoot", M.on_shoot, 1)
ccb.runtime.handler("crossed_hook_dialogue", M.on_dialogue_start, 1)
ccb.runtime.handler("crossed_task_sonic_decoy_fire", M.on_sonic_decoy_task, 1)

ccb.runtime.handler("crossed_open_codex", ui_codex.open_terminal, 1)
ccb.runtime.handler("crossed_use_decon_kit", wash.use_decon_kit, 1)
ccb.runtime.handler("crossed_use_visor_cloth", wash.use_visor_cloth, 1)
ccb.runtime.handler("crossed_use_radio_scanner", intel.use_radio_scanner, 1)
ccb.runtime.handler("crossed_use_sonic_decoy", intel.use_sonic_decoy, 1)
ccb.runtime.handler("crossed_use_pepper_spray", intel.use_pepper_spray, 1)
ccb.runtime.handler("crossed_use_test_strip", intel.use_test_strip, 1)

ccb.runtime.on("world_ready", "crossed_world_ready")
ccb.runtime.hook("on_creature_melee_attacked", "crossed_hook_melee")
ccb.runtime.hook("on_mon_death", "crossed_hook_mon_death")
ccb.runtime.hook("on_shoot", "crossed_hook_shoot")
ccb.runtime.hook("on_dialogue_start", "crossed_hook_dialogue")

content_items.register(ccb)

return M
