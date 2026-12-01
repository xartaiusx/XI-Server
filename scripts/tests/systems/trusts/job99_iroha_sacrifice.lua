-----------------------------------
-- Iroha II's native Sacrifice effects
-----------------------------------
describe('Iroha II Sacrifice', function()
    local function spawn()
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
        local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        local iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        iroha:removeAllGambits()
        iroha:setAutoAttackEnabled(false)
        return owner, iroha
    end

    local function useSolace(owner, iroha)
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.AFFLATUS_SOLACE))
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_SOLACE))
    end

    it('transfers one ordinary ailment and leaves Erase-only effects outside Solace', function()
        local owner, iroha = spawn()
        assert(owner:addStatusEffect(xi.effect.BLINDNESS, { power = 10, duration = 50, origin = owner }))
        assert(owner:addStatusEffect(xi.effect.PARALYSIS, { power = 10, duration = 50, origin = owner }))
        assert(owner:addStatusEffect(xi.effect.WEIGHT, { power = 20, duration = 50, origin = owner }))

        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.SACRIFICE))
        xi.test.world:skipTime(2)
        assert(not owner:hasStatusEffect(xi.effect.BLINDNESS))
        assert(iroha:hasStatusEffect(xi.effect.BLINDNESS))
        assert(owner:hasStatusEffect(xi.effect.PARALYSIS) and not iroha:hasStatusEffect(xi.effect.PARALYSIS))
        assert(owner:hasStatusEffect(xi.effect.WEIGHT) and not iroha:hasStatusEffect(xi.effect.WEIGHT))
    end)

    it('uses Solace to transfer ordinary and Erase-only ailments with native provenance', function()
        local owner, iroha = spawn()
        useSolace(owner, iroha)
        assert(owner:addStatusEffect(xi.effect.BLINDNESS, { power = 10, duration = 50, origin = owner }))
        assert(owner:addStatusEffect(xi.effect.WEIGHT, { power = 20, duration = 45, origin = owner }))
        assert(owner:addStatusEffect(xi.effect.DOOM, { power = 10, duration = 50, origin = owner }))
        assert(owner:addStatusEffect(xi.effect.ELEGY, { power = 10, duration = 50, origin = owner }))
        assert(owner:addStatusEffect(xi.effect.STUN, { power = 1, duration = 50, origin = owner }))
        local before = assert(owner:getStatusEffect(xi.effect.WEIGHT)):getTimeRemaining()

        xi.test.world:skipTime(4)
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.SACRIFICE))
        xi.test.world:skipTime(2)
        assert(not owner:hasStatusEffect(xi.effect.BLINDNESS) and iroha:hasStatusEffect(xi.effect.BLINDNESS))
        assert(not owner:hasStatusEffect(xi.effect.WEIGHT))
        local moved = assert(iroha:getStatusEffect(xi.effect.WEIGHT))
        assert(moved:getOriginID() == owner:getID() and moved:getPower() == 20)
        assert(moved:getTimeRemaining() < before and moved:getTimeRemaining() >= before - 8000)
        assert(owner:hasStatusEffect(xi.effect.DOOM) and not iroha:hasStatusEffect(xi.effect.DOOM))
        assert(owner:hasStatusEffect(xi.effect.ELEGY) and not iroha:hasStatusEffect(xi.effect.ELEGY))
        assert(owner:hasStatusEffect(xi.effect.STUN) and not iroha:hasStatusEffect(xi.effect.STUN))
        assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.SACRIFICE))
    end)

    it('cleanses a duplicate without overwriting the caster ailment', function()
        local owner, iroha = spawn()
        useSolace(owner, iroha)
        assert(owner:addStatusEffect(xi.effect.BLINDNESS, { power = 20, duration = 50, origin = owner }))
        assert(iroha:addStatusEffect(xi.effect.BLINDNESS, { power = 10, duration = 45, origin = iroha }))

        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.SACRIFICE))
        xi.test.world:skipTime(2)
        local existing = assert(iroha:getStatusEffect(xi.effect.BLINDNESS))
        assert(not owner:hasStatusEffect(xi.effect.BLINDNESS))
        assert(existing:getPower() == 10 and existing:getOriginID() == iroha:getID())
    end)

    it('ignores ailments removed during the same tick', function()
        local owner, iroha = spawn()
        useSolace(owner, iroha)
        assert(owner:addStatusEffect(xi.effect.BLINDNESS, { power = 10, duration = 50, origin = owner }))
        assert(owner:delStatusEffect(xi.effect.BLINDNESS))
        local message
        local spell = {
            setMsg = function(_, value)
                message = value
            end,
        }

        local effectCount = require('scripts/actions/spells/white/sacrifice').onSpellCast(iroha, owner, spell, {})
        assert(effectCount == 0 and message == xi.msg.basic.MAGIC_NO_EFFECT)
        assert(not iroha:hasStatusEffect(xi.effect.BLINDNESS))
    end)

    it('rejects self-targeting before spending MP or recast', function()
        local owner, iroha = spawn()
        assert(iroha:addStatusEffect(xi.effect.BLINDNESS, { power = 10, duration = 50, origin = iroha }))
        local availableMP = iroha:getMaxMP()
        iroha:setMP(availableMP)
        assert(not owner.actions:useTrustSpell(iroha, iroha, xi.magic.spell.SACRIFICE))
        assert(iroha:getMP() == availableMP)
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.BLINDNESS))
        assert(iroha:getMP() == availableMP and not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.SACRIFICE))
    end)
end)
