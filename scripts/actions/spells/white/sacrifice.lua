-----------------------------------
-- Spell: Sacrifice
-----------------------------------
---@type TSpell
local spellObject = {}

local removables =
{
    xi.effect.FLASH,
    xi.effect.BLINDNESS,
    xi.effect.PARALYSIS,
    xi.effect.POISON,
    xi.effect.CURSE_I,
    xi.effect.CURSE_II,
    xi.effect.DISEASE,
    xi.effect.PLAGUE,
}

-- Erase can remove songs and Stun on this server. Sacrifice cannot transfer them.
local solaceExclusions =
{
    [xi.effect.REQUIEM] = true,
    [xi.effect.LULLABY] = true,
    [xi.effect.ELEGY] = true,
    [xi.effect.THRENODY] = true,
    [xi.effect.NOCTURNE] = true,
    [xi.effect.STUN] = true,
}

local function receiveAilment(caster, status, effect, subType)
    if caster:hasStatusEffect(effect) then
        return true
    end

    if not caster:copyStatusEffect(status) then
        return false
    end

    local copied = caster:getStatusEffect(effect, subType)
    if copied and copied:getDuration() == 0 then
        caster:delStatusEffect(effect, subType)
        return false
    end

    return copied ~= nil
end

local function transferSolaceAilments(caster, target)
    local transferred = 0
    for _, entry in ipairs(target:getStatusEffects()) do
        local effect = entry:getEffectType()
        local subType = entry:getSubType()
        local status = target:getStatusEffect(effect, subType)

        -- Native copies round down to whole seconds. Leave expiring effects alone
        -- so an effect with less than one second left cannot become permanent.
        if
            status and
            not solaceExclusions[effect] and
            (utils.contains(effect, removables) or bit.band(status:getEffectFlags(), xi.effectFlag.ERASABLE) ~= 0) and
            status:getTimeRemaining() >= 1000 and
            receiveAilment(caster, status, effect, subType) and
            target:delStatusEffect(effect, subType)
        then
            transferred = transferred + 1
        end
    end

    return transferred
end

local function isDevelopedIroha(caster)
    return caster:isDevelopedTrust() and caster:getTrustID() == xi.magic.spell.IROHA_II
end

spellObject.onMagicCastingCheck = function(caster, target, spell)
    if caster:getID() == target:getID() and isDevelopedIroha(caster) then
        return xi.msg.basic.MAGIC_CANNOT_BE_CAST
    end

    return 0
end

spellObject.onSpellCast = function(caster, target, spell)
    if isDevelopedIroha(caster) then
        if caster:getID() == target:getID() then
            spell:setMsg(xi.msg.basic.MAGIC_NO_EFFECT)
            return 0
        end

        if caster:hasStatusEffect(xi.effect.AFFLATUS_SOLACE) then
            local transferred = transferSolaceAilments(caster, target)
            spell:setMsg(transferred > 0 and xi.msg.basic.MAGIC_ABSORB_AILMENT or xi.msg.basic.MAGIC_NO_EFFECT)
            return transferred
        end
    end

    -- remove one effect and add it to me
    for i, effect in ipairs(removables) do
        local statusEffect = target:getStatusEffect(effect)
        if statusEffect then
            spell:setMsg(xi.msg.basic.MAGIC_ABSORB_AILMENT)

            -- only add it to me if I don't have it
            if not caster:hasStatusEffect(effect) then
                caster:copyStatusEffect(statusEffect)
            end

            target:delStatusEffect(effect)
            return 1
        end
    end

    spell:setMsg(xi.msg.basic.MAGIC_NO_EFFECT) -- no effect
    return 0
end

return spellObject
