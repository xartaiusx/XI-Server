-----------------------------------
-- Native Zanshin job points and Hasso/Seigan gifts for Iroha II.
-----------------------------------
describe('Iroha II native Zanshin job points', function()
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

    local function setup()
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
        xi.test.world:setSetting('main.ENABLE_TRUST_ALTER_EGO_POINT_BONUSES', false)
        xi.test.world:setSetting('main.ENABLE_TRUST_UNITY_RANK_STAT_PARITY', false)
        xi.test.world:setSetting('map.ENABLE_AUTO_ATTACK_LUA', false)
        xi.test.world:setSeed(123456)
        local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        local iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        assert(iroha:isDevelopedTrust() and iroha:getJobPointLevel(xi.jp.ZANSHIN_EFFECT) == 20)
        iroha:removeAllGambits()
        iroha:setAutoAttackEnabled(false)
        iroha:setMobAbilityEnabled(false)
        iroha:setMobMod(xi.mobMod.NO_MOVE, 1)
        for _, mod in ipairs({
            xi.mod.DOUBLE_ATTACK, xi.mod.TRIPLE_ATTACK, xi.mod.QUAD_ATTACK,
            xi.mod.MYTHIC_OCC_ATT_TWICE, xi.mod.MYTHIC_OCC_ATT_THRICE,
            xi.mod.HASSO_ZANSHIN_BONUS, xi.mod.ZANSHIN_DOUBLE_DAMAGE,
        }) do
            iroha:setMod(mod, 0)
        end

        assert(iroha:getMod(xi.mod.ZANSHIN) == 50, 'stance gifts must not change the modeled Zanshin trait')
        iroha:setMod(xi.mod.ZANSHIN, 100)
        iroha:setMod(xi.mod.CRITHITRATE, -1000)

        local mob = assert(owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = 'Iroha_Zanshin',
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
        mob:setAutoAttackEnabled(false)
        mob:setRangedAttackEnabled(false)
        mob:setMagicCastingEnabled(false)
        mob:setMobAbilityEnabled(false)
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setMobMod(xi.mobMod.NO_REST, 1)
        mob:setDropID(0)
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        mob:setPos(x, y, z)
        iroha:setPos(x, y, z + 1)
        assert(owner.entities:moveTo(mob):getID() == targetId)
        owner.actions:engage(mob)
        owner:setPos(x, y, z + 2.5)
        owner:lookAt(x, y, z + 5)
        assert(not owner:isFacing(mob))
        return owner, iroha, mob
    end

    it('adds 40 flat attack to a native Zanshin follow-up and preserves normal attack', function()
        local owner, iroha, mob = setup()
        local x, y, z = mob:getXPos(), mob:getYPos(), mob:getZPos()
        local missOpener = false
        local hitRate = xi.combat.physicalHitRate.getPhysicalHitRate
        stub('xi.combat.physicalHitRate.getPhysicalHitRate', function(actor, target, offset, ...)
            if actor:getID() == iroha:getID() and target:getID() == targetId then
                assert(offset == 0 or offset == 35)
                return missOpener and offset == 0 and 0 or 1
            end

            return hitRate(actor, target, offset, ...)
        end)

        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)

        -- Keep the native ratio calculation and damage. Suppress the early
        -- pDIF spike so the calculated ratio is observable on both swings.
        local randomInt = math.randomInt
        stub('math.randomInt', function(minimum, maximum)
            if minimum == 1 and maximum == 10000 then
                return 10000
            end

            return randomInt(minimum, maximum)
        end)

        local ratios = {}
        local capRatio = xi.combat.physical.wRatioCapOthers
        stub('xi.combat.physical.wRatioCapOthers', function(ratio, cap)
            ratios[#ratios + 1] = ratio
            return capRatio(ratio, cap)
        end)

        local function swing(followUp)
            missOpener = followUp
            owner.packets:clear()
            local hp = mob:getHP()
            local results
            iroha:setAutoAttackEnabled(true)
            iroha:engage(mob:getTargID())
            iroha:lookAt(x, y, z)
            local function readRound()
                for _, packet in ipairs(owner.packets:actionPackets()) do
                    if packet.cmd_no == xi.action.category.BASIC_ATTACK then
                        assert(packet.m_uID ~= owner:getID(), 'the facing-away owner must produce no melee action')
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
            local swings = assert(results, 'no native Iroha melee packet for the controlled target')
            assert(#swings == (followUp and 2 or 1))
            if followUp then
                assert(swings[1].miss == xi.action.resolution.MISS and swings[1].value == 0)
            end

            local landed = swings[#swings]
            assert(landed.miss == xi.action.resolution.HIT and landed.value > 0)
            assert(hp - mob:getHP() == landed.value)
        end

        assert(iroha:getMainLvl() == mob:getMainLvl(), 'hold native level correction equal')
        local attack = iroha:getStat(xi.mod.ATT, xi.slot.MAIN)
        local defense = math.max(1, mob:getStat(xi.mod.DEF))
        swing(false)
        assert(#ratios == 1)
        swing(true)
        assert(#ratios == 2)
        assert(math.abs(ratios[1] - math.max(1, attack) / defense) < 0.0001)
        assert(math.abs((ratios[2] - ratios[1]) * defense - 40) < 0.0001)
        assert(iroha:getStat(xi.mod.ATT, xi.slot.MAIN) == attack)
    end)

    local function seedForRoll(draw, expected)
        -- Sample the same native PRNG before replaying its seed at the combat boundary.
        for seed = 1, 1000 do
            xi.test.world:setSeed(seed)
            local roll
            for _ = 1, draw do
                roll = math.randomInt(0, 99)
            end

            if roll == expected then
                return seed
            end
        end

        error('no fixture seed found for the requested combat roll')
    end

    local function nativeRound(owner, actor, target)
        owner.packets:clear()
        actor:setAutoAttackEnabled(true)
        local swings
        for tick = 0, 12 do
            if tick == 0 then
                xi.test.world:tickEntity(actor)
            else
                xi.test.world:skipTime(1)
            end

            for _, packet in ipairs(owner.packets:actionPackets()) do
                if
                    packet.m_uID == actor:getID() and
                    packet.cmd_no == xi.action.category.BASIC_ATTACK
                then
                    assert(not swings and #packet.target == 1 and packet.target[1].m_uID == target:getID())
                    swings = packet.target[1].result
                end
            end

            if swings then
                break
            end
        end

        actor:setAutoAttackEnabled(false)
        return assert(swings, 'no native melee round for the exact fixture actor and recipient')
    end

    local function applyStance(owner, iroha, ability, effect, recastId)
        assert(iroha:isWeaponTwoHanded() and owner.actions:useTrustAbility(iroha, iroha, ability))
        xi.test.world:skipTime(3)
        assert(iroha:hasStatusEffect(effect) and iroha:hasRecast(xi.recast.ABILITY, recastId))
        assert(not owner.actions:useTrustAbility(iroha, iroha, ability), 'the native stance recast must remain active')
    end

    it('uses the Hasso gifts only for the developed landed-swing proc', function()
        local owner, iroha, mob = setup()
        local strength = iroha:getMod(xi.mod.TWOHAND_STR)
        local haste = iroha:getMod(xi.mod.TWOHAND_HASTE_ABILITY)
        local accuracy = iroha:getMod(xi.mod.TWOHAND_ACC)
        applyStance(owner, iroha, xi.jobAbility.HASSO, xi.effect.HASSO, 138)
        assert(iroha:getMod(xi.mod.TWOHAND_STR) == strength + math.floor(99 / 7) + 20)
        assert(iroha:getMod(xi.mod.TWOHAND_HASTE_ABILITY) == haste + 1000)
        assert(iroha:getMod(xi.mod.TWOHAND_ACC) == accuracy + 10)

        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)
        stub('xi.combat.physical.calculateMeleePDIF', 1)
        mob:setMod(xi.mod.SPIKES, 0)

        local seeded = false
        local seed
        local gainOnDamage = xi.combat.tp.calculateTPGainOnPhysicalDamage
        stub('xi.combat.tp.calculateTPGainOnPhysicalDamage', function(actor, target, damage, delay)
            local gain = gainOnDamage(actor, target, damage, delay)
            if
                not seeded and
                actor:getID() == iroha:getID() and
                target:getID() == targetId
            then
                -- With no enspell or spikes, the next draw is the Hasso roll.
                xi.test.world:setSeed(seed)
                seeded = true
            end

            return gain
        end)

        iroha:engage(mob:getTargID())
        iroha:lookAt(mob:getPos())
        local function swing(roll, expected)
            seed = seedForRoll(1, roll)
            seeded = false
            local hp = mob:getHP()
            local swings = nativeRound(owner, iroha, mob)
            assert(seeded and #swings == expected, 'the landed swing must use the exact seeded Hasso boundary')
            local damage = 0
            for _, result in ipairs(swings) do
                assert(result.miss == xi.action.resolution.HIT and result.value > 0)
                damage = damage + result.value
            end

            assert(hp - mob:getHP() == damage and iroha:getMod(xi.mod.ZANSHIN) == 100)
        end

        swing(34, 2)
        swing(35, 1)

        -- Keep the same actor and Hasso effect while disabling the developed gate.
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', false)
        assert(not iroha:isDevelopedTrust() and iroha:hasStatusEffect(xi.effect.HASSO))
        swing(25, 1)
        swing(24, 2)
    end)

    it('uses the Seigan gifts for a native counter without Third Eye', function()
        local owner, iroha, mob = setup()
        local defense = iroha:getMod(xi.mod.DEF)
        applyStance(owner, iroha, xi.jobAbility.SEIGAN, xi.effect.SEIGAN, 139)
        assert(iroha:getMod(xi.mod.DEF) == defense + 60)
        assert(not iroha:hasStatusEffect(xi.effect.THIRD_EYE))
        -- Force the Fafnir model to produce one incoming melee swing.
        mob:setMobMod(xi.mobMod.MULTI_HIT, 0)
        for _, mod in ipairs({ xi.mod.DOUBLE_ATTACK, xi.mod.TRIPLE_ATTACK, xi.mod.QUAD_ATTACK }) do
            mob:setMod(mod, 0)
        end

        for _, mod in ipairs({ xi.mod.COUNTER, xi.mod.UTSUSEMI, xi.mod.BLINK, xi.mod.SPIKES }) do
            iroha:setMod(mod, 0)
        end

        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)
        stub('xi.combat.physical.calculateMeleePDIF', 1)
        local seed
        local seeded = false
        stub('xi.combat.physical.isParried', function(defender, attacker)
            if
                not seeded and
                defender:getID() == iroha:getID() and
                attacker:getID() == targetId
            then
                assert(iroha:getMod(xi.mod.COUNTER) == 0 and iroha:getMod(xi.mod.ZANSHIN) == 100)
                assert(not iroha:hasStatusEffect(xi.effect.THIRD_EYE))
                assert(not iroha:hasStatusEffect(xi.effect.PERFECT_COUNTER))
                assert(not iroha:hasStatusEffect(xi.effect.RETALIATION))
                xi.test.world:setSeed(seed)
                seeded = true
            end

            return false
        end)

        iroha:engage(mob:getTargID())
        iroha:lookAt(mob:getPos())
        mob:addBaseEnmity(iroha)
        mob:setEnmityActive(iroha, true)
        mob:setCE(iroha, 30000)
        mob:engage(iroha:getTargID())
        mob:lookAt(iroha:getPos())
        assert(iroha:isEngaged() and iroha:isFacing(mob) and mob:isEngaged())

        local function swing(roll, countered)
            -- Draws two and three bracket the same threshold with either shadow path.
            seed = roll == 34 and 188651 or 550517
            xi.test.world:setSeed(seed)
            assert(math.randomInt(0, 99) >= 80)
            assert(math.randomInt(0, 99) == roll and math.randomInt(0, 99) == roll)
            for _ = 1, 3 do
                assert(math.randomInt(0, 99) >= 35)
            end

            seeded = false
            local hp = mob:getHP()
            local swings = nativeRound(owner, mob, iroha)
            assert(seeded and #swings == 1)
            local result = swings[1]
            assert((result.react_kind == xi.action.react.COUNTER) == countered, 'counter result must match the seeded Seigan boundary')
            if countered then
                assert(result.react_value > 0 and hp - mob:getHP() == result.react_value)
            else
                assert(mob:getHP() == hp)
            end

            assert(iroha:getMod(xi.mod.ZANSHIN) == 100)
        end

        swing(34, true)
        swing(35, false)
        assert(iroha:delStatusEffect(xi.effect.SEIGAN))
        swing(34, false)
    end)
end)
