local ccb = require("ccb")
local safe = require("lua.safe_api")
local config = require("lua.config")
local blackboard = require("lua.ai_blackboard")
local fsm = require("lua.infection_fsm")

local intel = {}

-- 1. 便携频率扫描仪 / 窃听对讲机：实时窃听 45 格内血十字战术指令 & 甄别假求救信号！
function intel.use_radio_scanner(context)
    local character = (context and context.character) or safe.avatar()
    local pos = safe.pos_of(character)
    local lines = blackboard.get_recent_radio_lines()
    local radius = config.PERF.radio_intercept_radius or 45

    local heard = {}
    for i = #lines, 1, -1 do
        local entry = lines[i]
        local d = (pos and entry.pos) and safe.dist(pos, entry.pos) or 10
        if d <= radius then
            table.insert(heard, string.format("[距约 %d 格 · 小队 %s] %s", d, tostring(entry.squad_id), entry.text))
            if #heard >= 5 then
                break
            end
        end
    end

    if #heard == 0 then
        safe.msg("【频率扫描仪】沙沙……附近 45 格内暂无血十字战术通联，仅截获到一段循环的 CDC 紧急防液广播。", "info")
    else
        local report = "=== 截获血十字加密对讲频段 ===\n" .. table.concat(heard, "\n")
        if ccb.presentation and ccb.presentation.notice then
            pcall(ccb.presentation.notice, report)
        else
            safe.msg(report, "warning")
        end
    end
    return 0
end

-- 2. 定时声波诱饵：调虎离山 / 引开逐屋清剿小队
function intel.use_sonic_decoy(context)
    local character = (context and context.character) or safe.avatar()
    local pos = safe.pos_of(character)
    safe.msg("你拨动定时声波诱饵的 8 秒倒计时，将其抛向街角——刺耳的警笛声即将引开周边血十字！", "good")
    if ccb.tasks and ccb.tasks.after then
        pcall(ccb.tasks.after, 8, "crossed_task_sonic_decoy_fire", {
            x = pos and pos.x or 0,
            y = pos and pos.y or 0,
            z = pos and pos.z or 0,
        }, 1, "world")
    else
        intel.fire_sonic_decoy(pos)
    end
    return 1
end

function intel.fire_sonic_decoy(pos)
    if not pos then return end
    safe.emit_sound(pos, 75, "定时声波诱饵爆发出刺耳的防空警报与录音呼救！")
    safe.broadcast_horde(pos, 55, 45)
    safe.msg("【声波诱饵触发】远处爆发出尖锐警报，附近的血十字猎手被吸引转向声源！", "good")
end

-- 3. 辣椒防狼喷雾：强行将冷静高克制血十字逼入癫狂致盲态，打断围攻协作！
function intel.use_pepper_spray(context)
    local character = (context and context.character) or safe.avatar()
    local pos = safe.pos_of(character)
    local affected = 0

    if ccb.services and ccb.services.creatures and ccb.services.creatures.visible_monsters then
        local mons, ok = safe.call(ccb.services.creatures.visible_monsters)
        if ok and type(mons) == "table" then
            for _, mon in ipairs(mons) do
                if safe.is_crossed_creature(mon) then
                    local mp = safe.pos_of(mon)
                    if not pos or not mp or safe.dist(pos, mp) <= 4 then
                        safe.add_effect(mon, "eff_crossed_pepper_blind", 18, { intensity = 1 })
                        safe.add_effect(mon, "eff_crossed_frenzy", 35, { intensity = 1 })
                        affected = affected + 1
                    end
                end
            end
        end
    end

    if affected > 0 then
        safe.msg(
            string.format("【辣椒喷雾命中！】浓烈辣椒雾直扑 %d 名血十字面门！他们惨叫着捂眼陷入癫狂失控，战术协作彻底瓦解！", affected),
            "good"
        )
    else
        safe.msg("你喷出一团刺鼻的辣椒雾（4 格内暂无血十字目标）。", "info")
    end
    return 1
end

-- 4. 临床体液暴露检测试纸：精准读取自身与同伴潜伏状态（防止同伴隐瞒暴露！）
function intel.use_test_strip(context)
    local stage = fsm.get_stage()
    local line = string.format("【体液快速检测试纸】自身状态：%s", fsm.get_stage_name(stage))
    if stage == fsm.STAGES.S0_CLEAN then
        line = line .. "\n判定：阴性（安全）。"
    elseif stage == fsm.STAGES.S1_SURFACE then
        line = line .. "\n判定：表皮高危残留！请立刻在黄金窗口内洗消！"
    else
        line = line .. "\n判定：强阳性（体内已感染）……"
    end
    if ccb.presentation and ccb.presentation.notice then
        pcall(ccb.presentation.notice, line)
    else
        safe.msg(line, stage == 0 and "good" or "bad")
    end
    return 1
end

return intel
