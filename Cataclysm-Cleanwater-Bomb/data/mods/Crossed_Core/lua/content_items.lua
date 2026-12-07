-- 通过 CCB Lua Platform v1 原生注册全部可交互防化/战术/心理工具
-- 保证 on_use 100% 绑定到命名 Lua 处理器，零 JSON hack、跨版本零报错！

local content = {}

function content.register(ccb)
    local text = ccb.content.text

    -- 1. 防化、心理与战术自检终端（开局随身携带）
    local term = ccb.content.Item {
        id = "crossed_field_terminal",
        name = text("防化与战术自检终端"),
        description = text("便携式生物安全与战术记录终端。可实时查看你的体液暴露阶段、眼口 PPE 密封率、镜片血污、防化热应激、恐慌值、区域血十字学习适应度、排查同伴隐瞒暴露，并热切三档拟真难度。"),
        symbol = ";",
        color = "light_cyan",
        mass_grams = 180,
        volume_ml = 220,
        price_cents = 1500,
    }
    term:material("plastic", 1)
    term:on_use("crossed_open_codex", text("打开防化、心理与战术自检终端"))
    ccb.content.add(term)

    -- 2. 便携次氯酸钠洗消套件（30秒黄金洗消窗口救命道具）
    local decon = ccb.content.Item {
        id = "crossed_decon_kit",
        name = text("便携生物洗消套件"),
        description = text("内含生理盐水洗眼瓶、稀释次氯酸钠喷雾与无菌敷料。可在表皮体液暴露的 30 秒黄金窗口内彻底冲净体液、清除外层装备沾染与镜片血污并快速降温。"),
        symbol = "!",
        color = "light_green",
        mass_grams = 320,
        volume_ml = 350,
        price_cents = 2200,
    }
    decon:material("plastic", 1)
    decon:on_use("crossed_use_decon_kit", text("执行紧急体液洗消与护具去污"))
    ccb.content.add(decon)

    -- 3. 无菌镜片擦拭布（战中清除护目镜/面屏血污）
    local cloth = ccb.content.Item {
        id = "crossed_visor_cloth",
        name = text("无菌防雾擦镜布"),
        description = text("浸润防雾液的高吸水无纺布。用于在交战间隙快速擦净护目镜或防溅面屏上的感染血污。注意：未戴防水手套徒手擦拭将引发二次接触暴露风险！"),
        symbol = ",",
        color = "white",
        mass_grams = 25,
        volume_ml = 40,
        price_cents = 300,
    }
    cloth:material("cotton", 1)
    cloth:on_use("crossed_use_visor_cloth", text("擦拭面屏/护目镜血污"))
    ccb.content.add(cloth)

    -- 4. 血十字频段窃听扫描仪
    local radio = ccb.content.Item {
        id = "crossed_radio_scanner",
        name = text("便携频率扫描仪"),
        description = text("经过改装的全波段民用对讲机扫描仪。启用后可实时窃听 45 格内血十字猎杀小队的战术通联（绕后、布雷、纵火逼出与假求救部署），助你先发制人。"),
        symbol = "*",
        color = "yellow",
        mass_grams = 260,
        volume_ml = 300,
        price_cents = 4500,
    }
    radio:material("plastic", 1)
    radio:on_use("crossed_use_radio_scanner", text("窃听周边 45 格血十字战术频道"))
    ccb.content.add(radio)

    -- 5. 定时声波诱饵（调虎离山）
    local decoy = ccb.content.Item {
        id = "crossed_sonic_decoy",
        name = text("定时声波诱饵"),
        description = text("装有高分贝防盗警笛与 8 秒延迟开关的简易诱饵装置。可在被逐屋清剿或围困时引开周边血十字小队。"),
        symbol = ";",
        color = "light_red",
        mass_grams = 220,
        volume_ml = 250,
        price_cents = 1800,
    }
    decoy:material("plastic", 1)
    decoy:on_use("crossed_use_sonic_decoy", text("启动 8 秒定时声波诱饵"))
    ccb.content.add(decoy)

    -- 6. 军用级浓缩辣椒喷雾（逼冷静猎手陷入癫狂失控）
    local spray = ccb.content.Item {
        id = "crossed_pepper_spray",
        name = text("浓缩辣椒防狼喷雾"),
        description = text("高压浓缩辣椒素喷雾。近距离喷射可使 4 格内的血十字瞬间致盲并强行打破其冷静战术克制，将其逼入狂笑失控状态，瓦解围攻！"),
        symbol = "!",
        color = "red",
        mass_grams = 160,
        volume_ml = 180,
        price_cents = 1600,
    }
    spray:material("steel", 1)
    spray:on_use("crossed_use_pepper_spray", text("喷射辣椒雾致盲并瓦解敌方冷静协作"))
    ccb.content.add(spray)

    -- 7. 体液暴露快速检测试纸
    local strip = ccb.content.Item {
        id = "crossed_test_strip",
        name = text("血十字体液检测试纸"),
        description = text("CDC 突发日紧急配发的免疫层析试纸，用于快速筛查自身与同行幸存者是否处于潜伏期。"),
        symbol = ",",
        color = "light_blue",
        mass_grams = 10,
        volume_ml = 15,
        price_cents = 800,
    }
    strip:material("paper", 1)
    strip:on_use("crossed_use_test_strip", text("执行快速体液暴露筛查"))
    ccb.content.add(strip)

    -- 注入医院/药房/警局/避难所/五金店原版刷物组（每个 group 仅注册一次，且 kind 严格匹配原版 subtype）
    local group_extensions = {
        {
            id = "hospital_lab",
            kind = "distribution",
            items = {
                { "crossed_decon_kit", 25 },
                { "crossed_test_strip", 35 },
                { "crossed_visor_cloth", 30 },
            },
        },
        {
            id = "drugs_pharmacy",
            kind = "distribution",
            items = {
                { "crossed_decon_kit", 18 },
                { "crossed_visor_cloth", 28 },
                { "crossed_test_strip", 20 },
            },
        },
        {
            id = "cop_gear",
            kind = "collection",
            items = {
                { "crossed_pepper_spray", 28 },
                { "crossed_radio_scanner", 16 },
                { "crossed_visor_cloth", 20 },
            },
        },
        {
            id = "hardware",
            kind = "distribution",
            items = {
                { "crossed_visor_cloth", 22 },
                { "crossed_sonic_decoy", 10 },
            },
        },
        {
            id = "shelter",
            kind = "distribution",
            items = {
                { "crossed_decon_kit", 22 },
                { "crossed_field_terminal", 12 },
            },
        },
    }
    for _, ge in ipairs(group_extensions) do
        local g = ccb.content.ItemGroup { id = ge.id, kind = ge.kind }
        for _, it in ipairs(ge.items) do
            g:item(it[1], it[2])
        end
        ccb.content.extend_item_group(g)
    end
end

return content
