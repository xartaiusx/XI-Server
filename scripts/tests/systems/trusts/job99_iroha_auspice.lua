-----------------------------------
-- Iroha II's Afflatus Misery job points affect the first Auspice proc.
-----------------------------------
describe('Iroha II native Auspice job points', function()
    local targetId

    after_each(function()
        if targetId and GetEntityByID(targetId, nil, true) then
            DespawnMob(targetId)
            for _ = 1, 10 do
                xi.test.world:tick()
                if not GetEntityByID(targetId, nil, true) then
                    break
                end
            end

            assert(not GetEntityByID(targetId, nil, true))
        end

        targetId = nil
    end)

    it('adds 20 to first-swing light damage before resistance and limits the effect to a landed opening swing', function()
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
        xi.test.world:setSetting('main.ENABLE_TRUST_ALTER_EGO_POINT_BONUSES', false)
        xi.test.world:setSetting('main.ENABLE_TRUST_UNITY_RANK_STAT_PARITY', false)
        xi.test.world:setSetting('map.ENABLE_AUTO_ATTACK_LUA', false)
        xi.test.world:setSeed(123456)
        xi.test.world:setVanaDay(xi.day.FIRESDAY)
        xi.test.world:setVanaTime(12, 0)

        local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        owner:setWeather(xi.weather.NONE)
        local iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        assert(iroha:isDevelopedTrust() and iroha:getJobPointLevel(xi.jp.AFFLATUS_MISERY_EFFECT) == 20)
        iroha:removeAllGambits()
        iroha:setAutoAttackEnabled(false)
        iroha:setMobAbilityEnabled(false)
        iroha:setMobMod(xi.mobMod.NO_MOVE, 1)
        for _, mod in ipairs({
            xi.mod.DOUBLE_ATTACK, xi.mod.TRIPLE_ATTACK, xi.mod.QUAD_ATTACK,
            xi.mod.MYTHIC_OCC_ATT_TWICE, xi.mod.MYTHIC_OCC_ATT_THRICE,
            xi.mod.ENSPELL_DMG_BONUS, xi.mod.ENSPELL_DMG_PCT,
        }) do
            iroha:setMod(mod, 0)
        end

        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        iroha:setPos(x, y, z + 1)
        iroha:setMP(iroha:getMaxMP())
        assert(owner.actions:useTrustSpell(iroha, iroha, xi.magic.spell.AUSPICE))
        xi.test.world:skipTime(4)
        assert(iroha:hasStatusEffect(xi.effect.AUSPICE))
        assert(not iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))

        local mob = assert(owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = 'Iroha_Auspice',
            groupId              = 5,
            groupZoneId          = 154,
            minLevel             = 99,
            maxLevel             = 99,
            respawn              = 0,
            releaseIdOnDisappear = true,
        }))
        targetId = mob:getID()
        SpawnMob(targetId)
        mob:setMaxHP(1000000)
        mob:setHP(1000000)
        mob:setUnkillable(true)
        mob:setAggressive(false)
        mob:setAutoAttackEnabled(false)
        mob:setRangedAttackEnabled(false)
        mob:setMagicCastingEnabled(false)
        mob:setMobAbilityEnabled(false)
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setMobMod(xi.mobMod.NO_REST, 1)
        mob:setDropID(0)
        for _, mod in ipairs({ xi.mod.REGEN, xi.mod.DMG, xi.mod.PHALANX, xi.mod.UDMGMAGIC, xi.mod.DMGMAGIC, xi.mod.DMGMAGIC_II }) do
            mob:setMod(mod, 0)
        end

        mob:setPos(x, y, z)
        assert(owner.entities:moveTo(mob):getID() == targetId)
        owner.actions:engage(mob)
        owner:setPos(x, y, z + 2.5)
        owner:lookAt(x, y, z + 5)
        assert(not owner:isFacing(mob))

        local offsets = {}
        local missOpener = false
        local hitRate = xi.combat.physicalHitRate.getPhysicalHitRate
        stub('xi.combat.physicalHitRate.getPhysicalHitRate', function(actor, target, offset, ...)
            if actor:getID() == iroha:getID() and target:getID() == targetId then
                assert(offset == 0 or offset == 35)
                offsets[#offsets + 1] = offset
                return missOpener and offset == 0 and 0 or 1
            end

            return hitRate(actor, target, offset, ...)
        end)

        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)

        local function swing()
            offsets = {}
            owner.packets:clear()
            local hp = mob:getHP()
            local results
            iroha:setAutoAttackEnabled(true)
            iroha:engage(mob:getTargID())
            iroha:lookAt(x, y, z)

            local function readRound()
                for _, packet in ipairs(owner.packets:actionPackets()) do
                    if packet.cmd_no == xi.action.category.BASIC_ATTACK then
                        for _, recipient in ipairs(packet.target) do
                            if recipient.m_uID == targetId then
                                assert(packet.m_uID == iroha:getID(), 'another actor attacked the fixture target')
                            end
                        end

                        if packet.m_uID == iroha:getID() then
                            assert(not results and #packet.target == 1 and packet.target[1].m_uID == targetId)
                            results = packet.target[1].result
                        end
                    end
                end

                return results ~= nil
            end

            xi.test.world:tickEntity(iroha)
            if not readRound() then
                for _ = 1, 12 do
                    xi.test.world:skipTime(1)
                    if readRound() then
                        break
                    end
                end
            end

            iroha:setAutoAttackEnabled(false)
            local swings = assert(results, 'expected one native Iroha melee round')
            local damage = 0
            for index, result in ipairs(swings) do
                if missOpener and index == 1 then
                    assert(result.miss == xi.action.resolution.MISS and result.value == 0 and not result.has_proc)
                else
                    assert(result.miss == xi.action.resolution.HIT and result.value > 0)
                end

                damage = damage + result.value + result.proc_value
            end

            assert(hp - mob:getHP() == damage)
            assert(#offsets == #swings and offsets[1] == 0)
            return swings
        end

        local noMisery = swing()
        assert(#noMisery == 1 and not noMisery[1].has_proc)

        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.AFFLATUS_MISERY))
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY) and iroha:hasStatusEffect(xi.effect.AUSPICE))

        -- At 100 light MEVA the native proc resists to 1/16 before the mob-type
        -- multiplier in [1, 1.1). These adjacent base powers distinguish rank
        -- 20 from either neighboring rank without depending on a random roll.
        mob:setMod(xi.mod.LIGHT_MEVA, 100)
        for _, sample in ipairs({ { 11, 1 }, { 12, 2 } }) do
            local base, expected = unpack(sample)
            iroha:setMod(xi.mod.ENSPELL_DMG, base)
            local swings = swing()
            assert(#swings == 1 and swings[1].has_proc)
            assert(swings[1].proc_kind == xi.subEffect.LIGHT_DAMAGE and swings[1].proc_value == expected)
            assert(iroha:getMod(xi.mod.ENSPELL_DMG) == base + 1, 'preserve the native base potency accumulator')
        end

        mob:setMod(xi.mod.LIGHT_MEVA, 0)
        iroha:setMod(xi.mod.ENSPELL_DMG, 12)
        iroha:setMod(xi.mod.DOUBLE_ATTACK, 100)
        local swings = swing()
        assert(#swings == 2 and offsets[2] == 0 and swings[1].has_proc and not swings[2].has_proc)
        assert(swings[1].proc_kind == xi.subEffect.LIGHT_DAMAGE and swings[1].proc_value >= 32 and swings[1].proc_value <= 35)
        assert(iroha:getMod(xi.mod.ENSPELL_DMG) == 13)

        -- A successful Zanshin follow-up cannot inherit a missed opener's proc.
        iroha:setMod(xi.mod.DOUBLE_ATTACK, 0)
        iroha:setMod(xi.mod.ZANSHIN, 100)
        iroha:setMod(xi.mod.HASSO_ZANSHIN_BONUS, 0)
        iroha:setMod(xi.mod.ENSPELL_DMG, 12)
        missOpener = true
        swings = swing()
        assert(#swings == 2 and offsets[2] == 35 and not swings[1].has_proc and not swings[2].has_proc)
        assert(iroha:getMod(xi.mod.ENSPELL_DMG) == 12)

        -- Hasso's distinct landed-opener branch is chance-based. Use the
        -- native seeded rolls and a bounded search, with all multiattack off.
        missOpener = false
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.HASSO))
        xi.test.world:skipTime(2)
        assert(iroha:getMod(xi.mod.HASSO_ZANSHIN_BONUS) > 0, 'native Hasso must grant its Zanshin bonus')
        local hasso = assert(iroha:getStatusEffect(xi.effect.HASSO))
        local misery = assert(iroha:getStatusEffect(xi.effect.AFFLATUS_MISERY))
        local auspice = assert(iroha:getStatusEffect(xi.effect.AUSPICE))
        for _ = 1, 60 do
            hasso:resetStartTime()
            misery:resetStartTime()
            auspice:resetStartTime()
            iroha:setMod(xi.mod.ENSPELL_DMG, 12)
            swings = swing()
            assert(swings[1].has_proc and swings[1].proc_kind == xi.subEffect.LIGHT_DAMAGE)
            assert(iroha:getMod(xi.mod.ENSPELL_DMG) == 13)
            if #swings == 2 then
                break
            end

            assert(#swings == 1)
        end

        assert(#swings == 2 and offsets[2] == 35 and not swings[2].has_proc, 'expected an unbuffed Hasso Zanshin follow-up')
    end)
end)
