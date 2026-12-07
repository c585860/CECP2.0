local safe = require("lua.safe_api")
local fluid = require("lua.fluid_exposure")
local fsm = require("lua.infection_fsm")

local wash = {}

-- 便携洗消套件 / 清水冲洗：同步清除 S1 表皮暴露、外层沾染与镜片血污，并降温
function wash.use_decon_kit(context)
    local character = (context and context.character) or safe.avatar()
    local did_anything = false

    local cleaned_s1 = fsm.wash_surface(character)
    if cleaned_s1 then
        did_anything = true
    end

    local taint = safe.char_get("crossed_gear_taint", 0)
    if taint > 0 then
        safe.char_set("crossed_gear_taint", 0)
        safe.remove_effect(character, "eff_crossed_gear_tainted")
        safe.msg("【装备洗消】你用稀释次氯酸钠溶液喷淋并冲净了外层护具与衣物上的感染血污。", "good")
        did_anything = true
    end

    local visor = safe.char_get("crossed_visor_blood_lvl", 0)
    if visor > 0 then
        safe.char_set("crossed_visor_blood_lvl", 0)
        safe.remove_effect(character, "eff_crossed_visor_blood")
        safe.msg("【镜片冲洗】面屏与护目镜上的血迹一并冲净。", "good")
        did_anything = true
    end

    if safe.char_get("crossed_mask_soaked", false) then
        safe.char_set("crossed_mask_soaked", false)
        safe.msg("【滤材更换】你替换了已被血浆浸湿的防护口罩滤层。", "good")
        did_anything = true
    end

    local heat = safe.char_get("crossed_ppe_heat_score", 0.0)
    if heat > 10.0 then
        safe.char_set("crossed_ppe_heat_score", math.max(0.0, heat - 35.0))
        safe.remove_effect(character, "eff_crossed_ppe_heat")
        did_anything = true
    end

    if not did_anything then
        safe.msg("你检查了皮肤与外层装备，目前均处于洁净状态，无需消耗洗消套件。", "info")
        return 0
    end
    return 1
end

-- 镜片擦拭布：擦除护目镜/面屏血污；未戴防水手套徒手擦拭将触发真实二次沾染检定！
function wash.use_visor_cloth(context)
    local character = (context and context.character) or safe.avatar()
    local visor = safe.char_get("crossed_visor_blood_lvl", 0)
    if visor <= 0 then
        safe.msg("你的护目镜/面屏目前很干净，无需擦拭。", "info")
        return 0
    end

    local ppe = fluid.profile_character_ppe(character)
    safe.char_set("crossed_visor_blood_lvl", 0)
    safe.remove_effect(character, "eff_crossed_visor_blood")

    if not ppe.has_waterproof_gloves then
        safe.msg("你没戴防水手套直接擦拭满是感染血的镜片——湿透的布角蹭到了你的手指！", "bad")
        local res = fluid.resolve_exposure(character, {
            source = "tainted_contact",
            weapon_kind = "unarmed",
            dist = 0,
            zone = "hands",
            ppe = ppe,
        })
        fsm.apply_exposure_outcome(character, res.outcome, res.net)
    else
        safe.msg("你戴着防水手套利落地将镜片血污擦拭一空，视野瞬间恢复清晰！", "good")
    end
    return 1
end

-- 安全脱卸沾染外层或进食前检查（供终端和动作调用）
function wash.check_tainted_secondary_contact(character)
    local taint = safe.char_get("crossed_gear_taint", 0)
    if taint <= 0 then
        return false
    end
    local ppe = fluid.profile_character_ppe(character)
    if ppe.has_waterproof_gloves then
        return false
    end
    if safe.rand_chance(0.28 * taint) then
        safe.msg("【二次暴露风险】你在外层装备沾满感染血且未戴防护手套的情况下进行了操作，沾染体液蹭到了皮肤！", "bad")
        local res = fluid.resolve_exposure(character, {
            source = "tainted_contact",
            weapon_kind = "unarmed",
            dist = 0,
            zone = "hands",
            ppe = ppe,
        })
        fsm.apply_exposure_outcome(character, res.outcome, res.net)
        return true
    end
    return false
end

return wash
