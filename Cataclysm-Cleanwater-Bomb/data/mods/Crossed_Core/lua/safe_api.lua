local ccb = require("ccb")

local safe = {}

function safe.unwrap(res, fallback)
    if type(res) == "table" and res.ok ~= nil then
        if res.ok then
            return res.value
        end
        return fallback
    end
    if res ~= nil then
        return res
    end
    return fallback
end

function safe.call(fn, ...)
    if type(fn) ~= "function" then
        return nil, false
    end
    local ok, res = pcall(fn, ...)
    if not ok then
        return nil, false
    end
    if type(res) == "table" and res.ok ~= nil then
        if res.ok then
            return res.value, true
        end
        return nil, false
    end
    return res, true
end

function safe.turn()
    if ccb.services and ccb.services.turn then
        local v, ok = safe.call(ccb.services.turn)
        if ok and type(v) == "number" then
            return v
        end
    end
    return 0
end

function safe.msg(text, kind)
    if not text or text == "" then
        return
    end
    if ccb.services and ccb.services.message then
        pcall(ccb.services.message, text, kind or "info")
    end
end

function safe.avatar()
    if ccb.services and ccb.services.characters and ccb.services.characters.avatar then
        local v, ok = safe.call(ccb.services.characters.avatar)
        if ok and v ~= nil then
            return v
        end
    end
    if ccb.services and ccb.services.creatures and ccb.services.creatures.avatar then
        local v, ok = safe.call(ccb.services.creatures.avatar)
        if ok and v ~= nil then
            return v
        end
    end
    return nil
end

function safe.effect_id(id)
    if ccb.services and ccb.services.types and ccb.services.types.id then
        local v, ok = safe.call(ccb.services.types.id, "effect", id)
        if ok and v ~= nil then
            return v
        end
    end
    return id
end

function safe.duration(amount, unit)
    if ccb.services and ccb.services.time and ccb.services.time.duration then
        local v, ok = safe.call(ccb.services.time.duration, amount, unit or "turn")
        if ok and v ~= nil then
            return v
        end
    end
    return amount
end

function safe.add_effect(target, eff_id, turns, opts)
    if target == nil or not (ccb.services and ccb.services.effects and ccb.services.effects.add) then
        return false
    end
    local _, ok = safe.call(
        ccb.services.effects.add,
        target,
        safe.effect_id(eff_id),
        safe.duration(turns or 10, "turn"),
        opts
    )
    return ok
end

function safe.remove_effect(target, eff_id)
    if target == nil or not (ccb.services and ccb.services.effects and ccb.services.effects.remove) then
        return false
    end
    local _, ok = safe.call(ccb.services.effects.remove, target, safe.effect_id(eff_id))
    return ok
end

function safe.has_effect(target, eff_id)
    if target == nil or not (ccb.services and ccb.services.effects and ccb.services.effects.has) then
        return false
    end
    local v, ok = safe.call(ccb.services.effects.has, target, safe.effect_id(eff_id))
    return ok and v == true
end

function safe.get_effect(target, eff_id)
    if target == nil or not (ccb.services and ccb.services.effects and ccb.services.effects.get) then
        return nil
    end
    local v, ok = safe.call(ccb.services.effects.get, target, safe.effect_id(eff_id))
    if ok then
        return v
    end
    return nil
end

function safe.char_get(key, fallback)
    if ccb.state and ccb.state.character and ccb.state.character.get then
        local v, ok = safe.call(ccb.state.character.get, key, fallback)
        if ok and v ~= nil then
            return v
        end
    end
    return fallback
end

function safe.char_set(key, val)
    if ccb.state and ccb.state.character and ccb.state.character.set then
        pcall(ccb.state.character.set, key, val)
    end
end

function safe.world_get(key, fallback)
    if ccb.state and ccb.state.world and ccb.state.world.get then
        local v, ok = safe.call(ccb.state.world.get, key, fallback)
        if ok and v ~= nil then
            return v
        end
    end
    return fallback
end

function safe.world_set(key, val)
    if ccb.state and ccb.state.world and ccb.state.world.set then
        pcall(ccb.state.world.set, key, val)
    end
end

function safe.rand_int(lo, hi)
    if ccb.services and ccb.services.random and ccb.services.random.int then
        local v, ok = safe.call(ccb.services.random.int, lo, hi)
        if ok and type(v) == "number" then
            return v
        end
    end
    return math.random(lo, hi)
end

function safe.rand_chance(prob)
    if prob <= 0 then return false end
    if prob >= 1 then return true end
    return safe.rand_int(1, 10000) <= math.floor(prob * 10000)
end

function safe.pos_of(entity)
    if entity == nil then
        return nil
    end
    if type(entity) == "table" and entity.x ~= nil and entity.y ~= nil then
        return { x = entity.x, y = entity.y, z = entity.z or 0 }
    end
    if ccb.services and ccb.services.creatures and ccb.services.creatures.snapshot then
        local snap, ok = safe.call(ccb.services.creatures.snapshot, entity)
        if ok and type(snap) == "table" then
            local p = snap.position or snap.pos
            if type(p) == "table" and p.x ~= nil then
                return { x = p.x, y = p.y, z = p.z or 0 }
            end
        end
    end
    return nil
end

function safe.dist(a, b)
    if not a or not b then
        return 999
    end
    local dx = (a.x or 0) - (b.x or 0)
    local dy = (a.y or 0) - (b.y or 0)
    return math.max(math.abs(dx), math.abs(dy))
end

function safe.emit_sound(pos, volume, desc)
    if not pos then
        return false
    end
    if ccb.services and ccb.services.sound and ccb.services.sound.emit then
        local _, ok = safe.call(ccb.services.sound.emit, pos, volume or 20, desc or "诡异的喧哗声")
        return ok
    end
    return false
end

function safe.emit_field(pos, field_id, intensity)
    if not pos then
        return false
    end
    if ccb.services and ccb.services.world and ccb.services.world.emit then
        local _, ok = safe.call(ccb.services.world.emit, pos, field_id, intensity or 1)
        return ok
    end
    if ccb.services and ccb.services.gameplay and ccb.services.gameplay.environment and ccb.services.gameplay.environment.add_field_area then
        local _, ok = safe.call(ccb.services.gameplay.environment.add_field_area, pos, 0, field_id, intensity or 1)
        return ok
    end
    return false
end

function safe.set_trap(pos, trap_id)
    if not pos then
        return false
    end
    if ccb.services and ccb.services.map and ccb.services.map.trap_set then
        local _, ok = safe.call(ccb.services.map.trap_set, pos, trap_id)
        return ok
    end
    return false
end

function safe.broadcast_horde(pos, radius, strength)
    if not pos then
        return false
    end
    if ccb.services and ccb.services.hordes and ccb.services.hordes.broadcast_signal then
        local _, ok = safe.call(ccb.services.hordes.broadcast_signal, pos, radius or 35, strength or 25)
        return ok
    end
    return false
end

local HUMAN_NON_CROSSED_TAGS = {
    "civilian",
    "shopper",
    "medic_flee",
    "militia",
    "cop_patrol",
    "swat",
    "guard_rifle",
    "guard_mg",
    "guard_sniper",
}

local function matches_human_non_crossed(tid)
    if not tid or tid == "" then
        return false
    end
    for _, tag in ipairs(HUMAN_NON_CROSSED_TAGS) do
        if tid:find(tag, 1, true) ~= nil then
            return true
        end
    end
    return false
end

function safe.is_crossed_creature(creature)
    if creature == nil then
        return false
    end
    if type(creature) == "table" then
        if creature.is_crossed then return true end
        if type(creature.species) == "table" then
            for _, sp in ipairs(creature.species) do
                if sp == "CROSSED" then return true end
            end
        end
        local id = tostring(creature.type_id or creature.id or "")
        if id:find("crossed", 1, true) and not matches_human_non_crossed(id) then
            return true
        end
    end
    if ccb.services and ccb.services.creatures then
        if ccb.services.creatures.has_species then
            local v, ok = safe.call(ccb.services.creatures.has_species, creature, "CROSSED")
            if ok and v == true then
                return true
            end
        end
        if ccb.services.creatures.snapshot then
            local snap, ok = safe.call(ccb.services.creatures.snapshot, creature)
            if ok and type(snap) == "table" then
                local tid = tostring(snap.type_id or snap.id or snap.faction or "")
                if tid:find("crossed", 1, true) and not matches_human_non_crossed(tid) then
                    return true
                end
            end
        end
    end
    return false
end

function safe.is_day0_civilian(creature)
    if creature == nil then
        return false
    end
    local tid = ""
    if type(creature) == "table" then
        tid = tostring(creature.type_id or creature.id or "")
    elseif ccb.services and ccb.services.creatures and ccb.services.creatures.snapshot then
        local snap, ok = safe.call(ccb.services.creatures.snapshot, creature)
        if ok and type(snap) == "table" then
            tid = tostring(snap.type_id or snap.id or "")
        end
    end
    return matches_human_non_crossed(tid)
end

function safe.is_avatar(creature)
    if creature == nil then
        return false
    end
    if type(creature) == "table" and creature.is_avatar ~= nil then
        return creature.is_avatar == true
    end
    local av = safe.avatar()
    if av == nil then
        return false
    end
    if creature == av then
        return true
    end
    if ccb.services and ccb.services.creatures and ccb.services.creatures.snapshot then
        local s1, ok1 = safe.call(ccb.services.creatures.snapshot, creature)
        local s2, ok2 = safe.call(ccb.services.creatures.snapshot, av)
        if ok1 and ok2 and s1 and s2 and s1.id ~= nil and s1.id == s2.id then
            return true
        end
    end
    return false
end

return safe
