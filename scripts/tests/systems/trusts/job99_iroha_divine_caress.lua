-----------------------------------
-- Developed Iroha II Divine Caress
-----------------------------------
describe('Iroha II Divine Caress', function()
    local mobId

    after_each(function()
        if mobId and GetEntityByID(mobId, nil, true) then
            DespawnMob(mobId)
            for _ = 1, 10 do
                xi.test.world:tick()
                if not GetEntityByID(mobId, nil, true) then
                    break
                end
            end

            assert(not GetEntityByID(mobId, nil, true))
        end

        mobId = nil
    end)

    local function setup()
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
        local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        local iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        assert(iroha:isDevelopedTrust() and iroha:getJobPointLevel(xi.jp.DIVINE_CARESS_DURATION) == 20)
        iroha:removeAllGambits()
        iroha:setAutoAttackEnabled(false)
        iroha:setMobMod(xi.mobMod.NO_MOVE, 1)
        iroha:setPos(owner:getXPos(), owner:getYPos(), owner:getZPos())
        return owner, iroha
    end

    local function spawnEnemy(owner)
        local mob = assert(owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = 'Iroha_Divine_Caress',
            groupId              = 5,
            groupZoneId          = 154,
            minLevel             = 99,
            maxLevel             = 99,
            respawn              = 0,
            releaseIdOnDisappear = true,
        }))
        mobId = mob:getID()
        SpawnMob(mobId)
        mob:setAutoAttackEnabled(false)
        mob:setRangedAttackEnabled(false)
        mob:setMagicCastingEnabled(false)
        mob:setMobAbilityEnabled(false)
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setPos(owner:getXPos(), owner:getYPos(), owner:getZPos() + 2)
        return mob
    end

    local function arm(owner, iroha)
        local poisonEvasion = iroha:getMod(xi.mod.POISON_MEVA)
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.DIVINE_CARESS))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(1)
        local readiness = assert(iroha:getStatusEffect(xi.effect.DIVINE_CARESS_I))
        assert(readiness:getDuration() == 60000 and readiness:getOriginID() == iroha:getID())
        assert(iroha:getMod(xi.mod.POISON_MEVA) == poisonEvasion)
    end

    it('gives one use to an AoE cleanse recipient when the primary target is healthy', function()
        local owner, iroha = setup()
        local valaineral = assert(owner:spawnTrust(xi.magic.spell.VALAINERAL))
        valaineral:removeAllGambits()
        valaineral:setAutoAttackEnabled(false)
        valaineral:setMobMod(xi.mobMod.NO_MOVE, 1)
        valaineral:setPos(owner:getXPos(), owner:getYPos(), owner:getZPos())

        arm(owner, iroha)
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.POISONA))
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.DIVINE_CARESS_I))
        assert(not owner:hasStatusEffect(xi.effect.DIVINE_CARESS_II))
        xi.test.world:skipTime(5)

        assert(iroha:hasTrait(xi.trait.DIVINE_VEIL))
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.DIVINE_SEAL))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(1)
        assert(iroha:hasStatusEffect(xi.effect.DIVINE_SEAL))

        assert(valaineral:addStatusEffect(xi.effect.POISON, { power = 1, duration = 60, origin = owner }))
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.POISONA))
        xi.test.world:skipTime(2)
        local protection = assert(valaineral:getStatusEffect(xi.effect.DIVINE_CARESS_II))
        assert(protection:getDuration() == 220000 and protection:getOriginID() == iroha:getID())
        assert(protection:getPower() == 1 and protection:getSubPower() == xi.effect.POISON)
        assert(not valaineral:hasStatusEffect(xi.effect.POISON))
        assert(not owner:hasStatusEffect(xi.effect.DIVINE_CARESS_II))
        assert(not iroha:hasStatusEffect(xi.effect.DIVINE_CARESS_II))
        assert(not iroha:hasStatusEffect(xi.effect.DIVINE_CARESS_I))

        local mob = spawnEnemy(owner)
        local incoming = { power = 1, duration = 60, origin = mob }

        assert(valaineral:canGainStatusEffect(xi.effect.POISON))
        assert(valaineral:addStatusEffect(xi.effect.BLINDNESS, incoming))
        -- Poison cannot overwrite an existing copy. This normal rejection must not spend Caress.
        assert(valaineral:addStatusEffect(xi.effect.POISON, { power = 10, duration = 60, origin = owner }))
        assert(not valaineral:canGainStatusEffect(xi.effect.POISON, incoming.power))
        assert(not valaineral:addStatusEffect(xi.effect.POISON, incoming))
        assert(valaineral:hasStatusEffect(xi.effect.DIVINE_CARESS_II))
        assert(valaineral:delStatusEffect(xi.effect.POISON))

        assert(not valaineral:addStatusEffect(xi.effect.POISON, incoming))
        assert(not valaineral:hasStatusEffect(xi.effect.POISON))
        assert(not valaineral:hasStatusEffect(xi.effect.DIVINE_CARESS_II))
        assert(valaineral:addStatusEffect(xi.effect.POISON, incoming))
    end)

    it('retains readiness on failed Cursna and gives expiring Doom protection on success', function()
        local owner, iroha = setup()
        arm(owner, iroha)
        assert(owner:addStatusEffect(xi.effect.DOOM, { duration = 60, origin = owner }))
        iroha:setMod(xi.mod.ENHANCES_CURSNA, -100)
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.CURSNA))
        xi.test.world:skipTime(2)
        assert(owner:hasStatusEffect(xi.effect.DOOM))
        assert(iroha:hasStatusEffect(xi.effect.DIVINE_CARESS_I))
        assert(not owner:hasStatusEffect(xi.effect.DIVINE_CARESS_II))

        xi.test.world:skipTime(10)
        iroha:setMod(xi.mod.ENHANCES_CURSNA, 1000)
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.CURSNA))
        xi.test.world:skipTime(2)
        local protection = assert(owner:getStatusEffect(xi.effect.DIVINE_CARESS_II))
        assert(protection:getDuration() == 220000 and protection:getSubPower() == xi.effect.DOOM)
        assert(protection:getOriginID() == iroha:getID())
        assert(not owner:hasStatusEffect(xi.effect.DOOM) and not iroha:hasStatusEffect(xi.effect.DIVINE_CARESS_I))

        xi.test.world:skipTime(221)
        assert(owner:isAlive() and not owner:hasStatusEffect(xi.effect.DIVINE_CARESS_II))
    end)

    it('reports no effect for a blocked Apocalyptic Ray and applies the second one', function()
        local owner, iroha = setup()
        arm(owner, iroha)
        assert(owner:addStatusEffect(xi.effect.DOOM, { duration = 60, origin = owner }))
        iroha:setMod(xi.mod.ENHANCES_CURSNA, 1000)
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.CURSNA))
        xi.test.world:skipTime(2)
        assert(not owner:hasStatusEffect(xi.effect.DOOM))
        assert(owner:hasStatusEffect(xi.effect.DIVINE_CARESS_II))

        local mob = spawnEnemy(owner)
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        assert(owner.entities:moveTo(mob)) -- Bind the mock client's native mob visibility.
        owner:setPos(x, y, z)
        mob:lookAt(x, y, z)
        local ability = xi.mobSkill.APOCALYPTIC_RAY
        stub('xi.combat.magicHitRate.calculateResistRate', 1)
        stub('xi.data.statusEffect.isTargetResistant', false)

        local function useApocalypticRay(expected)
            owner.packets:clear()
            mob:setTP(3000)
            mob:useMobAbility(ability, owner, 0)
            xi.test.world:tickEntity(mob)
            xi.test.world:skipTime(4)
            xi.test.world:tickEntity(mob)

            local count = 0
            for _, packet in ipairs(owner.packets:actionPackets()) do
                if
                    packet.m_uID == mobId and
                    packet.cmd_no == xi.action.category.MOBABILITY_FINISH and
                    packet.cmd_arg == ability
                then
                    for _, target in ipairs(packet.target) do
                        if target.m_uID == owner:getID() then
                            assert(#target.result == 1 and target.result[1].message == expected)
                            count = count + 1
                        end
                    end
                end
            end

            assert(count == 1, 'expected one resolved Apocalyptic Ray on the owner')
        end

        useApocalypticRay(xi.msg.basic.SKILL_NO_EFFECT)
        assert(not owner:hasStatusEffect(xi.effect.DOOM))
        assert(not owner:hasStatusEffect(xi.effect.DIVINE_CARESS_II))

        useApocalypticRay(xi.msg.basic.SKILL_ENFEEB_IS)
        local doom = assert(owner:getStatusEffect(xi.effect.DOOM))
        assert(doom:getOriginID() == mob:getID())
        assert(owner:delStatusEffect(xi.effect.DOOM))
    end)
end)
