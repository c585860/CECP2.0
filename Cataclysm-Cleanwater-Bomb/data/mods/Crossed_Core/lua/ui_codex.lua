local ccb = require("ccb")
local safe = require("lua.safe_api")
local config = require("lua.config")
local fluid = require("lua.fluid_exposure")
local fsm = require("lua.infection_fsm")
local director = require("lua.ai_director")
local blackboard = require("lua.ai_blackboard")
local psy = require("lua.psychology_and_companions")
local timeline = require("lua.world_timeline")

local ui = {}

function ui.open_terminal(context)
    local character = (context and context.character) or safe.avatar()
    while true do
        local cfg = config.current()
        local choice = ccb.presentation.choose("=== 《血十字》防化、心理与战术自检终端 ===", {
            {
                id = "bio_status",
                label = "1. 生物安全与 PPE 密封体检",
                description = "查看当前感染阶段、眼口阻断率、镜片血污、防化热应激与外层沾染",
            },
            {
                id = "tactical_intel",
                label = "2. 区域血十字情报与习惯适应度",
                description = "查看当前突发日阶段、张力值、T4 头领存活状态与敌方反制倾向",
            },
            {
                id = "companion_check",
                label = "3. 单人同伴防化与隐瞒暴露排查",
                description = "检查同行幸存者的体温、眼白充血与疑似隐瞒体液暴露情况",
            },
            {
                id = "mental_anchor",
                label = "4. 心理稳定与精神锚点记录",
                description = "整理生存日记并做深呼吸校准，缓解孤立恐慌与风声鹤唳",
            },
            {
                id = "preset_switch",
                label = "5. 切换拟真难度档位（当前：" .. cfg.name .. "）",
                description = "热切 生存叙事档 / 突发日拟真档 / 绝境炼狱档",
            },
            {
                id = "exit",
                label = "6. 关闭终端",
                description = "返回生存世界",
            },
        })

        if not choice or choice == "exit" then
            break
        elseif choice == "bio_status" then
            local ppe = fluid.profile_character_ppe(character)
            local stage = fsm.get_stage()
            local rem = math.max(0, fsm.get_deadline() - safe.turn())
            local visor = safe.char_get("crossed_visor_blood_lvl", 0)
            local heat = safe.char_get("crossed_ppe_heat_score", 0.0)
            local taint = safe.char_get("crossed_gear_taint", 0)
            local soaked = safe.char_get("crossed_mask_soaked", false)
            local txt = string.format(
                "【生物安全体检报告】\n" ..
                "• 感染状态：%s%s\n" ..
                "• 眼部防溅密封率：%.0f%%   口鼻防溅密封率：%.0f%%\n" ..
                "• 躯干防液阻断率：%.0f%%   防水手套：%s\n" ..
                "• 镜片血污等级：%d/3   一次性口罩浸湿：%s\n" ..
                "• 防化服热应激：%.0f/100   外层装备沾染等级：%d/3\n" ..
                "• 当前心理恐慌指数：%.0f/100",
                fsm.get_stage_name(stage),
                stage > 0 and string.format("（距阶段演进约 %d 秒）", rem) or "",
                ppe.eye_block * 100.0,
                ppe.mouth_block * 100.0,
                ppe.torso_block * 100.0,
                ppe.has_waterproof_gloves and "已佩戴" or "未佩戴（擦镜/脱衣有二次暴露风险！）",
                visor,
                soaked and "已浸湿失效！" or "干燥正常",
                heat,
                taint,
                psy.get_panic()
            )
            ccb.presentation.notice(txt)
        elseif choice == "tactical_intel" then
            local pos = safe.pos_of(character)
            local reg = director.region_key(pos)
            local adapt = director.get_adaptation(reg)
            local ph, hrs = timeline.current_phase()
            local tension = director.get_tension()
            local radio_cnt = #blackboard.get_recent_radio_lines()
            local txt = string.format(
                "【突发日战区情报】\n" ..
                "• 文明崩塌阶段：%s（已过去 %d 小时）\n" ..
                "• 区域张力值：%d/100   本区 T4 头领：%s\n" ..
                "• 突发日街头累计感染转化：%d 名市民   斩首头领：%d 名   缓存窃听：%d 条\n\n" ..
                "【本区血十字对你的习惯学习度（>=30 激活针对反制）】\n" ..
                "• 卡门近战：%d   暗夜潜行：%d   远程狙击：%d\n" ..
                "• 载具碾压：%d   家门雷区：%d\n" ..
                "提示：狙杀本区 T4 头领可瞬间清空学习度并引发周边血十字失控内讧！",
                ph.title, hrs,
                tension, adapt.alpha_alive and "存活（正在指挥反制）" or "已斩首（指挥网瘫痪）",
                safe.world_get("crossed_civs_turned", 0), safe.world_get("crossed_alphas_decapitated", 0), radio_cnt,
                adapt.door_camp or 0, adapt.night_stealth or 0, adapt.sniper or 0,
                adapt.vehicle_ram or 0, adapt.trap_spam or 0
            )
            ccb.presentation.notice(txt)
        elseif choice == "companion_check" then
            local findings = psy.screen_companions()
            if #findings == 0 then
                ccb.presentation.notice("当前尚无已登记的同行 NPC 同伴体液暴露记录。\n与活人幸存者同行作战时，终端将自动追踪其防化暴露风险。")
            else
                local lines = { "【同伴生物安全排查结果】" }
                for _, f in ipairs(findings) do
                    table.insert(lines, "• " .. f.alert)
                end
                ccb.presentation.notice(table.concat(lines, "\n"))
            end
        elseif choice == "mental_anchor" then
            local cd = safe.char_get("crossed_diary_cd", 0)
            local now = safe.turn()
            if now < cd then
                ccb.presentation.notice("你刚刚整理过生存笔记，需要再过一会儿才能再次静下心来。")
            else
                safe.char_set("crossed_diary_cd", now + 1800)
                psy.apply_mental_anchor(character, "整理生存日记与深呼吸", 22.0)
                ccb.presentation.notice("你在终端写下今日的生物安全备忘，长舒一口气，焦虑与恐慌显著缓解。")
            end
        elseif choice == "preset_switch" then
            local picked = ccb.presentation.choose("选择《血十字》高拟真难度档位：", {
                { id = "narrative", label = "生存叙事档（宽松）", description = "60秒洗消窗口、关闭热应激/夜间熬鹰/无人车破坏" },
                { id = "outbreak",  label = "突发日拟真档（默认推荐）", description = "完整十维高智商 AI、30秒洗消、镜片血污、热应激与逐屋清剿" },
                { id = "nightmare", label = "绝境炼狱档（极限）", description = "15秒洗消、高克制高学习率、全套熬鹰与载具破坏" },
            })
            if picked and config.set_preset_id(picked) then
                ccb.presentation.notice("已实时切换为：" .. config.current().name)
            end
        end
    end
    return 0
end

return ui
