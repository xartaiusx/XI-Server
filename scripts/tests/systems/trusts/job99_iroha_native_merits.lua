-----------------------------------
-- Iroha II: native Store TP, Overwhelm and Cure cast-time consumers
-----------------------------------
describe('Iroha II native merit consumers', function()
    local targets

    before_each(function()
        targets = {}
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
        xi.test.world:setSetting('main.ENABLE_TRUST_ALTER_EGO_POINT_BONUSES', false)
        xi.test.world:setSetting('main.ENABLE_TRUST_UNITY_RANK_STAT_PARITY', false)
    end)

    after_each(function()
        for _, id in ipairs(targets) do
            if GetEntityByID(id, nil, true) then
                DespawnMob(id)
            end
        end

        for _ = 1, 10 do
            xi.test.world:tick()
        end

        for _, id in ipairs(targets) do
            assert(not GetEntityByID(id, nil, true), 'retire the exact disposable merit fixture')
        end
    end)

    local function spawn(job)
        local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = job or xi.job.PLD, level = 99 })
        local iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        assert(iroha:isDevelopedTrust() and iroha:getMainJob() == xi.job.SAM and iroha:getSubJob() == xi.job.WHM)
        iroha:removeAllGambits()
        iroha:setAutoAttackEnabled(false)
        iroha:setMobAbilityEnabled(false)
        iroha:setPos(owner:getXPos(), owner:getYPos(), owner:getZPos())
        return owner, iroha
    end

    local function legSweep(owner, iroha, front, spentTP)
        spentTP = spentTP or 1000
        local mob = assert(owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = 'Iroha_Merit_Polearm',
            groupId              = 5,
            groupZoneId          = 154,
            minLevel             = 99,
            maxLevel             = 99,
            respawn              = 0,
            releaseIdOnDisappear = true,
        }))
        local id = mob:getID()
        targets[#targets + 1] = id
        SpawnMob(id)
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
        iroha:setPos(x, y, z)
        mob:setPos(x, y, z + 2)
        iroha:lookAt(x, y, z + 2)
        mob:lookAt(x, y, front and z or z + 4)
        assert(iroha:isInfront(mob) == front)

        local hp = mob:getHP()
        local result
        iroha:addListener('WEAPONSKILL_USE', 'IROHA_MERIT_WS', function(actor, recipient, skill, spent, _, damage)
            assert(not result and actor:getID() == iroha:getID() and recipient:getID() == id)
            assert(skill:getID() == xi.weaponskill.LEG_SWEEP and spent == spentTP and damage > 0)
            assert(actor:isInfront(recipient) == front, 'the native action must retain the selected facing')
            result = { damage = damage, tp = actor:getTP() }
        end)

        xi.test.world:setSeed(123456)
        iroha:setTP(spentTP)
        assert(owner.actions:useTrustWeaponskill(iroha, mob, xi.weaponskill.LEG_SWEEP))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(3)
        xi.test.world:skipTime(3)
        iroha:removeListener('IROHA_MERIT_WS')
        assert(result and mob:getHP() == hp - result.damage and iroha:getTP() == result.tp,
            'native landed damage and TP must match the exact action')

        DespawnMob(id)
        for _ = 1, 10 do
            xi.test.world:tick()
            if not GetEntityByID(id, nil, true) then
                break
            end
        end

        assert(not GetEntityByID(id, nil, true), 'retire this sample before the next native action')
        return result
    end

    it('applies Store TP to landed TP return and Overwhelm only to frontal polearm damage', function()
        local owner, iroha = spawn()
        assert(iroha:getWeaponSkillType(xi.slot.MAIN) == xi.skill.POLEARM)
        assert(iroha:getMerit(xi.merit.STORE_TP_EFFECT) == 10 and iroha:getMerit(xi.merit.OVERWHELM) == 5)
        -- Hold the weapon-skill input to a single landed hit. Keep the actual
        -- native damage, facing and TP consumers and final resource changes.
        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.calculateMeleePDIF', 3)
        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)
        for _, mod in ipairs({
            xi.mod.DOUBLE_ATTACK, xi.mod.TRIPLE_ATTACK, xi.mod.QUAD_ATTACK, xi.mod.MYTHIC_OCC_ATT_TWICE,
            xi.mod.MYTHIC_OCC_ATT_THRICE, xi.mod.SAVETP, xi.mod.REGAIN,
        }) do
            iroha:setMod(mod, 0)
        end

        local store = iroha:getMod(xi.mod.STORETP)
        local delay = xi.combat.tp.getModifiedDelayAndCanZanshin(iroha, iroha:getBaseDelay()).modifiedDelay
        local baseTP = xi.combat.tp.calculateTPReturn(iroha, delay)
        local rear = legSweep(owner, iroha, false)
        local front = legSweep(owner, iroha, true)
        assert(rear.damage >= 100 and math.abs(front.damage - math.floor(rear.damage + rear.damage * 0.19)) <= 1,
            'front-facing native damage must gain the rank-five bonus within integer rounding')
        assert(rear.tp == math.floor(baseTP * (1 + (store + 10) / 100)) and front.tp == rear.tp)

        -- Cancel only the fixture's known +10 merit contribution using the
        -- native modifier input. The same actor still has the selected merit.
        iroha:setMod(xi.mod.STORETP, store - 10)
        local neutral = legSweep(owner, iroha, false)
        assert(iroha:getMerit(xi.merit.STORE_TP_EFFECT) == 10 and neutral.damage == rear.damage)
        assert(neutral.tp == math.floor(baseTP * (1 + store / 100)) and neutral.tp < rear.tp)
    end)

    local function banishTarget(owner, offset)
        local mob = assert(owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = 'Iroha_Misery_Banish',
            groupId              = 5,
            groupZoneId          = 154,
            minLevel             = 99,
            maxLevel             = 99,
            respawn              = 0,
            releaseIdOnDisappear = true,
        }))
        local targetId = mob:getID()
        targets[#targets + 1] = targetId
        SpawnMob(targetId)
        mob:setAggressive(false)
        mob:setAutoAttackEnabled(false)
        mob:setRangedAttackEnabled(false)
        mob:setMagicCastingEnabled(false)
        mob:setMobAbilityEnabled(false)
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setMobMod(xi.mobMod.NO_REST, 1)
        mob:setDropID(0)
        mob:setMaxHP(1000000)
        mob:setHP(1000000)
        mob:setUnkillable(true)
        mob:setPos(owner:getXPos() + offset, owner:getYPos(), owner:getZPos() + 2)
        return mob
    end

    local function banishContext(owner, iroha, spellId)
        local id = spellId or xi.magic.spell.BANISH
        local mob = banishTarget(owner, 0)
        local targetId = mob:getID()
        local secondary
        if id == xi.magic.spell.BANISHGA then
            secondary = banishTarget(owner, 1)
            secondary:updateEnmity(owner)
        end

        iroha:setMobMod(xi.mobMod.NO_MOVE, 1)
        iroha:setMod(xi.mod.REFRESH, 0)
        iroha:setMod(xi.mod.MAGIC_CRITHITRATE, 0)
        assert(iroha:addStatusEffect(xi.effect.DECOY_SHOT, {
            duration = 120,
            flag     = xi.effectFlag.NO_REST,
            origin   = iroha,
            silent   = true,
        }))
        assert(iroha:hasStatusEffectByFlag(xi.effectFlag.NO_REST))

        -- The hostile cast guard requires this real native battle target throughout both samples.
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        owner.actions:engage(mob)
        owner:lookAt(2 * x - mob:getXPos(), y, 2 * z - mob:getZPos())
        mob:updateEnmity(owner)
        iroha:engage(mob:getTargID())

        -- Hold damage multipliers constant while retaining native spell completion and resources.
        stub('xi.combat.magicHitRate.calculateResistRate', 0.5)
        stub('xi.spells.damage.calculateDayAndWeather', 1)
        stub('xi.spells.damage.calculateMagicCriticalMultiplier', 1)
        local mpCost = GetSpell(id):getMPCost()
        local function cast(duringCast)
            local ownerTarget, trustTarget = owner:getTarget(), iroha:getTarget()
            assert(owner:isEngaged() and ownerTarget and ownerTarget:getID() == targetId and not owner:isFacing(mob),
                'owner must retain the native battle target without swinging at the fixture')
            assert(iroha:isEngaged() and trustTarget and trustTarget:getID() == targetId,
                'Iroha must retain the exact native hostile casting target')

            local completion
            local hp, mp = mob:getHP(), iroha:getMP()
            local secondaryHP = secondary and secondary:getHP() or 0
            iroha:addListener('MAGIC_USE', 'IROHA_MISERY_BANISH', function(actor, recipient, spell, action)
                assert(not completion and actor:getID() == iroha:getID() and recipient:getID() == targetId and spell:getID() == id)
                assert(action:getCategory() == xi.action.category.MAGIC_FINISH)
                completion =
                {
                    damage          = action:getParam(targetId),
                    secondaryDamage = secondary and action:getParam(secondary:getID()) or 0,
                    hp              = recipient:getHP(),
                    mp              = actor:getMP(),
                    recast          = actor:hasRecast(xi.recast.MAGIC, id),
                }
            end)

            assert(owner.actions:useTrustSpell(iroha, mob, id))
            xi.test.world:tickEntity(iroha)
            if duringCast then
                assert(not completion)
                duringCast()
            end

            xi.test.world:skipTime(4)
            iroha:removeListener('IROHA_MISERY_BANISH')
            local result = assert(completion, 'native Banish must complete')
            assert(result.damage > 0 and result.hp == hp - result.damage)
            assert(result.mp == mp - mpCost and result.recast)
            if secondary then
                local splashDamage = assert(result.secondaryDamage)
                assert(splashDamage > 0 and secondary:getHP() == secondaryHP - splashDamage)
            end

            return result.damage, result.secondaryDamage
        end

        return cast, id
    end

    it('adds Afflatus Misery job points only to developed Iroha II Banish magic damage', function()
        local owner, iroha = spawn(xi.job.WHM)
        owner:masterJob()
        assert(owner:getJobPointLevel(xi.jp.AFFLATUS_MISERY_EFFECT) == 20)
        local other = assert(owner:spawnTrust(xi.magic.spell.KUPIPI))
        other:removeAllGambits()
        other:setAutoAttackEnabled(false)
        assert(not owner:isDevelopedTrust() and not other:isDevelopedTrust())
        assert(iroha:getJobPointLevel(xi.jp.AFFLATUS_MISERY_EFFECT) == 20)

        local family =
        {
            xi.magic.spell.BANISH,
            xi.magic.spell.BANISH_II,
            xi.magic.spell.BANISH_III,
            xi.magic.spell.BANISHGA,
            xi.magic.spell.BANISHGA_II,
        }

        local function baseDamage(actor, id)
            return xi.spells.damage.calculateBaseDamage(actor, owner, id, xi.magic.spellGroup.WHITE, xi.skill.DIVINE_MAGIC, xi.mod.MND)
        end

        local before = {}
        for _, id in ipairs(family) do
            assert(owner.actions:hasTrustSpell(iroha, id))
            before[id] = baseDamage(iroha, id)
        end

        local holyBefore = baseDamage(iroha, xi.magic.spell.HOLY)
        local excludedBefore = baseDamage(iroha, xi.magic.spell.BANISH_IV)
        assert(not owner.actions:hasTrustSpell(iroha, xi.magic.spell.BANISH_IV))
        for _, control in ipairs({ owner, other }) do
            local damageBefore = baseDamage(control, xi.magic.spell.BANISH)
            assert(control:addStatusEffect(xi.effect.AFFLATUS_MISERY, { duration = 60, origin = control }))
            assert(baseDamage(control, xi.magic.spell.BANISH) == damageBefore)
        end

        local cast, id = banishContext(owner, iroha)
        assert(not iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))
        local normal = cast()
        xi.test.world:skipTime(17)
        assert(not iroha:hasRecast(xi.recast.MAGIC, id))
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.AFFLATUS_MISERY))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 0, 'isolate job points from stored damage')
        for _, spellId in ipairs(family) do
            assert(baseDamage(iroha, spellId) == before[spellId] + 40)
        end

        assert(baseDamage(iroha, xi.magic.spell.HOLY) == holyBefore)
        assert(baseDamage(iroha, xi.magic.spell.BANISH_IV) == excludedBefore)
        assert(cast() > normal)
        iroha:delStatusEffect(xi.effect.AFFLATUS_MISERY)
        assert(baseDamage(iroha, id) == before[id])
    end)

    it('uses the latest received hit once for native Iroha Banish during Afflatus Misery', function()
        local owner, iroha = spawn(xi.job.WHM)
        local cast, id = banishContext(owner, iroha)
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.AFFLATUS_MISERY))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 0)
        local uncharged = cast()

        -- Supply an already-finalized synthetic hit to the native Misery recorder.
        -- Banish itself must still complete through normal native admission and damage.
        iroha:handleAfflatusMiseryDamage(180)
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 180)
        iroha:handleAfflatusMiseryDamage(60)
        local stored = iroha:getMod(xi.mod.AFFLATUS_MISERY)
        assert(stored == 60, 'the latest positive hit must replace the previous hit')
        iroha:handleAfflatusMiseryDamage(0)
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == stored, 'zero damage must not replace the last positive hit')

        local mob = assert(iroha:getTarget())
        local mp, hp = iroha:getMP(), mob:getHP()
        assert(iroha:hasRecast(xi.recast.MAGIC, id))
        assert(not owner.actions:useTrustSpell(iroha, mob, id))
        assert(iroha:getMP() == mp and mob:getHP() == hp and iroha:getMod(xi.mod.AFFLATUS_MISERY) == stored,
            'a rejected recast must leave the stored hit available')

        xi.test.world:skipTime(17)
        assert(not iroha:hasRecast(xi.recast.MAGIC, id))
        iroha:handleAfflatusMiseryDamage(180)
        local charged = cast(function()
            iroha:handleAfflatusMiseryDamage(60)
            assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == stored)
        end)

        local remaining = iroha:getMod(xi.mod.AFFLATUS_MISERY)
        xi.test.world:skipTime(17)
        assert(not iroha:hasRecast(xi.recast.MAGIC, id))
        local repeated = cast()

        assert(charged - uncharged >= 6 and charged - uncharged <= 7 and remaining == 0 and repeated == uncharged,
            string.format('successful Banish must use and clear one stored hit (uncharged=%d charged=%d remaining=%d repeated=%d)',
                uncharged, charged, remaining, repeated))
    end)

    it('preserves Iroha Misery and MP when native Banish is interrupted', function()
        local owner, iroha = spawn(xi.job.WHM)
        local cast, id = banishContext(owner, iroha)
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.AFFLATUS_MISERY))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(2)
        local normal = cast()
        xi.test.world:skipTime(17)
        local mob = assert(iroha:getTarget())
        local interrupted = 0
        iroha:addListener('MAGIC_INTERRUPTED', 'IROHA_BANISH_MISERY_STUN', function(actor, target, spell)
            assert(actor:getID() == iroha:getID() and target:getID() == mob:getID() and spell:getID() == id)
            interrupted = interrupted + 1
        end)

        local mp, hp = iroha:getMP(), mob:getHP()
        iroha:handleAfflatusMiseryDamage(90)
        assert(owner.actions:useTrustSpell(iroha, mob, id))
        xi.test.world:tickEntity(iroha)
        assert(iroha:addStatusEffect(xi.effect.STUN, { power = 1, duration = 10, origin = owner }))
        xi.test.world:skipTime(4)
        iroha:removeListener('IROHA_BANISH_MISERY_STUN')
        assert(interrupted == 1 and iroha:getMP() == mp and mob:getHP() == hp)
        assert(not iroha:hasRecast(xi.recast.MAGIC, id) and iroha:getMod(xi.mod.AFFLATUS_MISERY) == 90)

        iroha:delStatusEffect(xi.effect.STUN)
        xi.test.world:skipTime(3)
        assert(cast() - normal == 10 and iroha:getMod(xi.mod.AFFLATUS_MISERY) == 0)
    end)

    it('keeps native Iroha Banish unchanged by received damage during Afflatus Solace', function()
        local owner, iroha = spawn(xi.job.WHM)
        local cast, id = banishContext(owner, iroha)
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.AFFLATUS_SOLACE))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_SOLACE) and not iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))
        local uncharged = cast()

        xi.test.world:skipTime(17)
        assert(not iroha:hasRecast(xi.recast.MAGIC, id))
        iroha:handleAfflatusMiseryDamage(100)
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 0)
        assert(cast() == uncharged, 'Solace does not grant a received-damage bonus to Banish')
    end)

    it('shares one capped Iroha Misery bonus across both native Banishga targets', function()
        local owner, iroha = spawn(xi.job.WHM)
        local cast, id = banishContext(owner, iroha, xi.magic.spell.BANISHGA)
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.AFFLATUS_MISERY))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))

        local normal, normalSplash = cast()
        xi.test.world:skipTime(17)
        assert(not iroha:hasRecast(xi.recast.MAGIC, id))
        iroha:handleAfflatusMiseryDamage(195)
        local charged, chargedSplash = cast()
        assert(charged > normal and chargedSplash > normalSplash)
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 0)

        xi.test.world:skipTime(17)
        iroha:handleAfflatusMiseryDamage(400)
        local capped, cappedSplash = cast()
        assert(capped == charged and cappedSplash == chargedSplash)
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 0)

        xi.test.world:skipTime(17)
        local repeated, repeatedSplash = cast()
        assert(repeated == normal and repeatedSplash == normalSplash)
    end)

    it('applies the native Iroha II Banish III divine bonus against undead', function()
        local owner, iroha = spawn(xi.job.WHM)
        local spellId = xi.magic.spell.BANISH_III
        assert(owner.actions:hasTrustSpell(iroha, spellId))
        assert(not iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 0)
        iroha:setBaseSpeed(0)
        iroha:setMod(xi.mod.REFRESH, 0)
        iroha:setMod(xi.mod.CONSERVE_MP, 0)
        iroha:setMod(xi.mod.MP_COST_REDUCTION, 0)
        assert(iroha:getMP() >= 192 and xi.spells.damage.calculateSpellActionTypeMultiplier(iroha) == 1)
        assert(iroha:addStatusEffect(xi.effect.DECOY_SHOT, {
            duration = 120,
            flag     = xi.effectFlag.NO_REST,
            origin   = iroha,
            silent   = true,
        }))

        stub('xi.combat.magicHitRate.calculateResistRate', 1)
        stub('xi.spells.damage.calculateAdditionalResistTier', 1)
        stub('xi.spells.damage.calculateDayAndWeather', 1)
        stub('xi.spells.damage.calculateMagicCriticalMultiplier', 1)

        local observedTargetId
        local preWardDamage
        local originalPhalanx = utils.handlePhalanx
        stub('utils.handlePhalanx', function(target, damage)
            if target:getID() == observedTargetId then
                assert(preWardDamage == nil)
                preWardDamage = damage
            end

            return originalPhalanx(target, damage)
        end)

        local function cast(undead)
            local mob = assert(owner:getZone():insertDynamicEntity({
                objtype              = xi.objType.MOB,
                name                 = undead and 'Iroha_Banish_III_Undead' or 'Iroha_Banish_III_Control',
                groupId              = undead and 26 or 7,
                groupZoneId          = 55,
                minLevel             = 99,
                maxLevel             = 99,
                respawn              = 0,
                releaseIdOnDisappear = true,
            }))
            local id = mob:getID()
            targets[#targets + 1] = id
            SpawnMob(id)
            assert(mob:isUndead() == undead and not mob:isNM())
            mob:setAggressive(false)
            mob:setAutoAttackEnabled(false)
            mob:setRangedAttackEnabled(false)
            mob:setMagicCastingEnabled(false)
            mob:setMobAbilityEnabled(false)
            mob:setMobMod(xi.mobMod.NO_MOVE, 1)
            mob:setMobMod(xi.mobMod.NO_REST, 1)
            mob:setMobMod(xi.mobMod.NO_DESPAWN, 1)
            mob:setDropID(0)
            mob:setMaxHP(1000000)
            mob:setHP(1000000)
            mob:setUnkillable(true)
            for _, name in ipairs({ 'MDEF', 'DMG', 'DMGMAGIC', 'DMGMAGIC_II', 'UDMGMAGIC', 'LIGHT_SDT', 'PHALANX' }) do
                local mod = assert(xi.mod[name], 'unknown Banish fixture modifier ' .. name)
                mob:setMod(mod, 0)
                assert(mob:getMod(mod) == 0, 'failed to normalize Banish fixture modifier ' .. name)
            end

            assert(mob:getMod(xi.mod.RECEIVED_DAMAGE_CAP) == 0)
            assert(not mob:hasStatusEffect(xi.effect.ONE_FOR_ALL) and not mob:hasStatusEffect(xi.effect.STONESKIN))

            local mnd = iroha:getStat(xi.mod.MND)
            mob:setMod(xi.mod.MND, mob:getMod(xi.mod.MND) + mnd - mob:getStat(xi.mod.MND))
            assert(mob:getStat(xi.mod.MND) == mnd)
            assert(xi.combat.damage.ecosystemMultiplier(iroha, mob, 0) == 1)
            local base = xi.spells.damage.calculateBaseDamage(iroha, mob, spellId, xi.magic.spellGroup.WHITE, xi.skill.DIVINE_MAGIC, xi.mod.MND)

            local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
            mob:setPos(x, y, z + 2)
            owner.actions:engage(mob)
            owner:lookAt(2 * x - mob:getXPos(), y, 2 * z - mob:getZPos())
            mob:updateEnmity(owner)
            iroha:engage(mob:getTargID())
            assert(owner:isEngaged() and owner:getTarget():getID() == id and not owner:isFacing(mob))
            assert(iroha:isEngaged() and iroha:getTarget():getID() == id and iroha:canSee(mob, false))
            assert(not mob:hasStatusEffect(xi.effect.SKILLCHAIN) and not iroha:hasRecast(xi.recast.MAGIC, spellId))

            local hp, mp = mob:getHP(), iroha:getMP()
            local outcome
            observedTargetId = id
            preWardDamage = nil
            iroha:addListener('MAGIC_USE', 'IROHA_BANISH_III_UNDEAD', function(actor, target, spell, action)
                assert(not outcome and actor:getID() == iroha:getID() and target:getID() == id and spell:getID() == spellId)
                assert(action:getCategory() == xi.action.category.MAGIC_FINISH)
                local skill = spell:getSkillType()
                local element = spell:getElement()
                outcome =
                {
                    damage     = action:getParam(id),
                    recast     = action:getRecast(),
                    preWard    = preWardDamage,
                    bonus      = xi.spells.damage.calculateUndeadDivinePenalty(target, skill),
                    mdef       = target:getMod(xi.mod.MDEF),
                    mabToMdef  = xi.spells.damage.calculateMagicBonusDiff(actor, target, spellId, skill, element, 0),
                    magicTaken = xi.combat.damage.calculateDamageAdjustment(target, false, true, false, false),
                    lightSdt   = xi.combat.damage.magicalElementSDT(target, element),
                }

                assert(skill == xi.skill.DIVINE_MAGIC and element == xi.element.LIGHT)
            end)

            assert(owner.actions:useTrustSpell(iroha, mob, spellId))
            xi.test.world:tickEntity(iroha)
            xi.test.world:skipTime(5)
            iroha:removeListener('IROHA_BANISH_III_UNDEAD')
            local completion = assert(outcome, 'native Banish III must complete')
            assert(completion.damage > 0 and completion.damage == hp - mob:getHP())
            assert(iroha:getMP() == mp - 96 and iroha:hasRecast(xi.recast.MAGIC, spellId))
            assert(completion.recast > 0 and not iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))
            owner:disengage()
            return base, completion
        end

        local controlBase, control = cast(false)
        xi.test.world:skipTime(46)
        assert(not owner:isEngaged() and not iroha:hasRecast(xi.recast.MAGIC, spellId))
        local undeadBase, undead = cast(true)
        print(string.format('IROHA_BANISH_III|base=%d|control=%d|undead=%d|mp=96|recast=%d',
            controlBase, control.damage, undead.damage, undead.recast))
        for _, result in ipairs({ control, undead }) do
            print(string.format('IROHA_BANISH_III_PHASE|base=%d|bonus=%g|mdef=%d|mabToMdef=%g|magicTaken=%g|lightSdt=%g|preWard=%s|packet=%d',
                result == control and controlBase or undeadBase, result.bonus, result.mdef, result.mabToMdef,
                result.magicTaken, result.lightSdt, tostring(result.preWard), result.damage))
        end

        assert(controlBase > 0 and undeadBase == controlBase and undead.recast == control.recast)
        assert(control.bonus == 1 and undead.bonus == 1.5)
        assert(control.mdef == 0 and undead.mdef == 0 and control.mabToMdef == undead.mabToMdef)
        assert(control.magicTaken == 1 and undead.magicTaken == 1 and control.lightSdt == 1 and undead.lightSdt == 1)
        assert(control.preWard == control.damage and undead.preWard == undead.damage)
        assert(undead.damage == math.floor(control.damage * 1.5), 'the same native input must receive exactly one undead multiplier')
    end)

    it('adds Yaegasumi job-point TP only to effective native weapon-skill TP while active', function()
        local owner, iroha = spawn()
        assert(iroha:getJobPointLevel(xi.jp.YAEGASUMI_EFFECT) == 20)
        iroha:setMod(xi.mod.TP_BONUS, 0)
        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.calculateMeleePDIF', 3)
        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)

        local effectiveTP = {}
        local physical = xi.weaponskills.doPhysicalWeaponskill
        stub('xi.weaponskills.doPhysicalWeaponskill', function(actor, target, skill, params, tp, action, primary, taChar)
            if
                actor:getID() == iroha:getID() and
                skill == xi.weaponskill.LEG_SWEEP and
                primary
            then
                table.insert(effectiveTP, tp)
            end

            return physical(actor, target, skill, params, tp, action, primary, taChar)
        end)

        legSweep(owner, iroha, false)

        iroha:setTP(1000)
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.YAEGASUMI))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(1)
        assert(iroha:hasStatusEffect(xi.effect.YAEGASUMI))
        assert(iroha:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL2))
        assert(iroha:getTP() == 1000 and iroha:getMod(xi.mod.TP_BONUS) == 600)
        legSweep(owner, iroha, false)
        legSweep(owner, iroha, false, 2700)

        xi.test.world:skipTime(45)
        assert(not iroha:hasStatusEffect(xi.effect.YAEGASUMI))
        assert(iroha:getMod(xi.mod.TP_BONUS) == 0)
        legSweep(owner, iroha, false)

        assert(#effectiveTP == 4)
        assert(effectiveTP[1] == 1000 and effectiveTP[2] == 1600 and effectiveTP[3] == 3000 and effectiveTP[4] == 1000)
    end)

    local function tranquilHeartCure(withSeal, enmity)
        xi.test.world:setSetting('map.ALTER_EGO_SKILL_MULTIPLIER', 1)
        local owner, iroha = spawn(xi.job.WHM)
        owner:setSkillLevel(xi.skill.HEALING_MAGIC, 3990)
        assert(owner:getSkillLevel(xi.skill.HEALING_MAGIC) == 399 and owner:hasTrait(xi.trait.TRANQUIL_HEART))
        assert(iroha:getSkillLevel(xi.skill.HEALING_MAGIC) == 424 and iroha:hasTrait(xi.trait.TRANQUIL_HEART))
        local control = assert(owner:spawnTrust(xi.magic.spell.KUPIPI))
        assert(not control:isDevelopedTrust())
        control:removeAllGambits()
        control:setAutoAttackEnabled(false)
        control:setMobAbilityEnabled(false)

        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        local mob = assert(owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = 'Iroha_Tranquil_Heart',
            groupId              = 5,
            groupZoneId          = 154,
            minLevel             = 99,
            maxLevel             = 99,
            respawn              = 0,
            releaseIdOnDisappear = true,
        }))
        local id = mob:getID()
        targets[#targets + 1] = id
        SpawnMob(id)
        mob:setAggressive(false)
        mob:setAutoAttackEnabled(false)
        mob:setRangedAttackEnabled(false)
        mob:setMagicCastingEnabled(false)
        mob:setMobAbilityEnabled(false)
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setDropID(0)
        mob:setPos(x, y, z + 2)
        mob:updateEnmityFromDamage(owner, 1)
        mob:setCE(owner, 0)
        mob:setVE(owner, 0)

        for _, member in ipairs({ owner, iroha, control }) do
            member:setMod(xi.mod.ENMITY, 0)
            member:setPos(x, y, z)
        end

        if withSeal then
            for _, controlCaster in ipairs({ owner, control }) do
                assert(controlCaster:addStatusEffect(xi.effect.DIVINE_SEAL, { duration = 60, origin = controlCaster }))
            end
        end

        -- The control samples use the same native CE/VE consumer as Cure V.
        owner:updateEnmityFromCure(owner, 100, 300, 600)
        -- At skill 399, the exact pre-truncation results are 240.15 and 480.30.
        assert(mob:getCE(owner) == 240 and mob:getVE(owner) == 480)
        assert(control:hasTrait(xi.trait.TRANQUIL_HEART))
        control:updateEnmityFromCure(owner, 100, 300, 600)
        assert(mob:getCE(control) == 300 and mob:getVE(control) == 600)

        iroha:setMobMod(xi.mobMod.NO_MOVE, 1)
        iroha:setMod(xi.mod.REFRESH, 0)
        iroha:setMod(xi.mod.CURE2MP_PERCENT, 0)
        owner:setMod(xi.mod.REGEN, 0)
        for _, member in ipairs({ owner, iroha }) do
            assert(member:addStatusEffect(xi.effect.DECOY_SHOT, {
                duration = 10,
                flag     = xi.effectFlag.NO_REST,
                origin   = member,
                silent   = true,
            }))
            assert(member:hasStatusEffectByFlag(xi.effectFlag.NO_REST))
        end

        if withSeal then
            assert(iroha:getJobPointLevel(xi.jp.DIVINE_SEAL_EFFECT) == 20)
            assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.DIVINE_SEAL))
            xi.test.world:tickEntity(iroha)
            xi.test.world:skipTime(2)
            assert(iroha:hasStatusEffect(xi.effect.DIVINE_SEAL))
            mob:setCE(iroha, 0)
            mob:setVE(iroha, 0)
        end

        -- Non-spell healing keeps its native enmity even while the Seal is present.
        iroha:updateEnmityFromCure(owner, 100, 300, 600)
        assert(mob:getCE(iroha) == 300 and mob:getVE(iroha) == 600)
        mob:setCE(iroha, 0)
        mob:setVE(iroha, 0)
        iroha:setMod(xi.mod.ENMITY, enmity)

        owner:setHP(owner:getMaxHP() - 400)
        local hp, mp = owner:getHP(), iroha:getMP()
        local spellId = xi.magic.spell.CURE_V
        local cure
        iroha:addListener('MAGIC_USE', 'IROHA_TRANQUIL_HEART_CURE', function(actor, recipient, spell, action)
            assert(not cure and actor:getID() == iroha:getID() and recipient:getID() == owner:getID() and spell:getID() == spellId)
            assert(action:getCategory() == xi.action.category.MAGIC_FINISH)
            cure =
            {
                healed = action:getParam(recipient:getID()),
                hp     = recipient:getHP(),
                mp     = actor:getMP(),
                ce     = mob:getCE(actor),
                ve     = mob:getVE(actor),
                recast = actor:hasRecast(xi.recast.MAGIC, spellId),
            }
        end)

        assert(owner.actions:useTrustSpell(iroha, owner, spellId))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(4)
        iroha:removeListener('IROHA_TRANQUIL_HEART_CURE')
        local completion = assert(cure, 'native Cure V must complete')
        assert(completion.healed > 0 and completion.hp == hp + completion.healed)
        assert(completion.mp == mp - 135 and completion.recast)
        assert(not iroha:hasStatusEffect(xi.effect.DIVINE_SEAL), 'the native cast must consume the Seal')
        return completion
    end

    it('applies Tranquil Heart to Cure V enmity on developed Iroha II', function()
        local completion = tranquilHeartCure(false, 0)
        -- At skill 424, the exact pre-truncation results are 236.40 and 472.80.
        assert(completion.ce == 236 and completion.ve == 472)
    end)

    it('applies developed Iroha II Divine Seal job points to native Cure V enmity', function()
        local completion = tranquilHeartCure(true, 0)
        assert(completion.ce == 94 and completion.ve == 189)
    end)

    it('stacks Divine Seal after the ordinary native Cure V enmity cap', function()
        local completion = tranquilHeartCure(true, -60)
        assert(completion.ce == 47 and completion.ve == 94)
    end)

    it('adds Afflatus Solace job points to Iroha II single-target cures and their emergency estimates', function()
        xi.test.world:setSetting('main.CURE_POWER', 1)
        xi.test.world:setSetting('main.USE_OLD_CURE_FORMULA', false)
        local owner, iroha = spawn(xi.job.WHM)
        owner:masterJob()
        assert(owner:getJobPointLevel(xi.jp.AFFLATUS_SOLACE_EFFECT) == 20)
        assert(iroha:getJobPointLevel(xi.jp.AFFLATUS_SOLACE_EFFECT) == 20)
        local other = assert(owner:spawnTrust(xi.magic.spell.KUPIPI))
        other:removeAllGambits()
        other:setAutoAttackEnabled(false)
        other:setMobAbilityEnabled(false)

        local healing = require('scripts/globals/spells/healing_spell')
        for _, control in ipairs({ owner, other }) do
            assert(not control:isDevelopedTrust())
            local base, minimum = healing.getBaseCure(control, 3, false)
            assert(control:addStatusEffect(xi.effect.AFFLATUS_SOLACE, { duration = 60, origin = control }))
            local activeBase, activeMinimum = healing.getBaseCure(control, 3, false)
            assert(activeBase == base and activeMinimum == minimum)
            control:delStatusEffect(xi.effect.AFFLATUS_SOLACE)
        end

        stub('xi.spells.damage.calculateDayAndWeather', 1)
        stub('xi.spells.damage.getDayAndWeatherRange', function()
            return 1, 1
        end)

        owner:setMod(xi.mod.REGEN, 0)
        owner:setMod(xi.mod.CURE_POTENCY_RCVD, 0)
        iroha:setMod(xi.mod.REFRESH, 0)
        iroha:setMod(xi.mod.CURE2MP_PERCENT, 0)
        iroha:setMod(xi.mod.CURE_POTENCY, 50)
        iroha:setMod(xi.mod.CURE_POTENCY_II, 0)
        for _, member in ipairs({ owner, iroha }) do
            assert(member:addStatusEffect(xi.effect.DECOY_SHOT, {
                duration = 60,
                flag     = xi.effectFlag.NO_REST,
                origin   = member,
                silent   = true,
            }))
            assert(member:hasStatusEffectByFlag(xi.effectFlag.NO_REST))
        end

        local spellId = xi.magic.spell.CURE_III
        local function cast()
            owner:setHP(1)
            local hp, mp = owner:getHP(), iroha:getMP()
            local cure
            iroha:addListener('MAGIC_USE', 'IROHA_SOLACE_CURE', function(actor, recipient, spell, action)
                assert(not cure and actor:getID() == iroha:getID() and recipient:getID() == owner:getID() and spell:getID() == spellId)
                assert(action:getCategory() == xi.action.category.MAGIC_FINISH)
                cure =
                {
                    healed = action:getParam(recipient:getID()),
                    hp     = recipient:getHP(),
                    mp     = actor:getMP(),
                    recast = actor:hasRecast(xi.recast.MAGIC, spellId),
                }
            end)

            assert(owner.actions:useTrustSpell(iroha, owner, spellId))
            xi.test.world:tickEntity(iroha)
            xi.test.world:skipTime(4)
            iroha:removeListener('IROHA_SOLACE_CURE')
            local completion = assert(cure, 'native Cure III must complete')
            assert(completion.healed > 0 and completion.hp == hp + completion.healed)
            assert(completion.hp < owner:getMaxHP(), 'target HP must leave room for the entire restored amount')
            assert(completion.mp == mp - 46 and completion.recast)
            return completion.healed
        end

        assert(not iroha:hasStatusEffect(xi.effect.AFFLATUS_SOLACE))
        local normal = cast()
        xi.test.world:skipTime(7)
        assert(not iroha:hasRecast(xi.recast.MAGIC, spellId))

        local base, minimum = healing.getBaseCure(iroha, 1, false)
        local plain = xi.magic.getWhiteCureFinalRange(iroha, base, minimum, 1, 1)
        owner:setHP(math.ceil(owner:getMaxHP() * 0.30) - plain - 1)
        assert(owner:getHP() > 0 and healing.selectIrohaEmergencyCure(iroha, owner, 1) == 0)

        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.AFFLATUS_SOLACE))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_SOLACE))
        assert(healing.selectIrohaEmergencyCure(iroha, owner, 1) == xi.magic.spell.CURE)
        assert(cast() == normal + 60, '40 base HP must receive the same 50 percent potency as the rest of the cure')

        iroha:delStatusEffect(xi.effect.AFFLATUS_SOLACE)
        local afterBase, afterMinimum = healing.getBaseCure(iroha, 1, false)
        assert(afterBase == base and afterMinimum == minimum)
    end)

    for _, withMerit in ipairs({ true, false }) do
        it(withMerit and 'finishes Curaga V in the native merit timing window' or 'finishes later when the native merit contribution is neutralized', function()
            local owner, iroha = spawn()
            local spellId = xi.magic.spell.CURAGA_V
            assert(GetSpell(spellId):getCastTime() == 5500 and iroha:getMerit(xi.merit.CURE_CAST_TIME) == 20)
            assert(iroha:getMod(xi.mod.FASTCAST) == 0 and iroha:getMod(xi.mod.UFASTCAST) == 0)
            iroha:setMod(xi.mod.REFRESH, 0)
            iroha:setMod(xi.mod.CURE2MP_PERCENT, 0)
            iroha:setMod(xi.mod.CURE_CAST_TIME, withMerit and 0 or -20)
            owner:setHP(owner:getMaxHP() - 500)
            local hp = owner:getHP()
            local mp = iroha:getMP()
            local started, finished
            iroha:addListener('MAGIC_START', 'IROHA_MERIT_CURE_START', function(actor, recipient, spell)
                assert(not started and actor:getID() == iroha:getID() and recipient:getID() == owner:getID() and spell:getID() == spellId)
                started = xi.test.world:getSteadyTime()
            end)

            iroha:addListener('MAGIC_USE', 'IROHA_MERIT_CURE_FINISH', function(actor, recipient, spell, action)
                assert(not finished and actor:getID() == iroha:getID() and recipient:getID() == owner:getID() and spell:getID() == spellId)
                assert(action:getCategory() == xi.action.category.MAGIC_FINISH)
                finished =
                {
                    time = xi.test.world:getSteadyTime(),
                    restored = action:getParam(recipient:getID()),
                    recast = action:getRecast(),
                }
            end)

            local function assertPending(checkpoint)
                assert(not finished, checkpoint .. ': Curaga V completed too soon')
                assert(owner:getHP() == hp, checkpoint .. ': recipient HP changed before completion')
                assert(iroha:getMP() == mp, checkpoint .. ': caster MP changed before completion')
            end

            assert(owner.actions:useTrustSpell(iroha, owner, spellId))
            xi.test.world:tickEntity(iroha)
            assert(started)

            -- skipTime also ticks the zone, advancing the simulated clock by
            -- another 400ms. Observe near 3.4s, 4.8s and, for the control, 6.2s.
            xi.test.world:skipTime(3)
            local early = xi.test.world:getSteadyTime() - started
            assert(early >= 3.4 and early < 4.4, string.format('early checkpoint outside cast window: %.3fs', early))
            assertPending('early checkpoint')

            xi.test.world:skipTime(1)
            local middle = xi.test.world:getSteadyTime() - started
            assert(middle > 4.4 and middle < 5.5, string.format('middle checkpoint outside cast window: %.3fs', middle))
            if withMerit then
                assert(finished, 'Curaga V with the merit must finish at the middle checkpoint')
            else
                assertPending('middle checkpoint without the merit effect')
                xi.test.world:skipTime(1)
            end

            iroha:removeListener('IROHA_MERIT_CURE_START')
            iroha:removeListener('IROHA_MERIT_CURE_FINISH')
            local completion = assert(finished, 'native Curaga V must complete')
            local elapsed = completion.time - started
            local lower = withMerit and 4.4 or 5.5
            local upper = withMerit and 5.5 or 7.0
            assert(elapsed > lower and elapsed < upper, string.format('completion outside cast window: %.3fs', elapsed))
            assert(completion.restored > 0 and owner:getHP() - hp == completion.restored, 'the primary recipient HP must match the native action')
            assert(iroha:getMP() == mp - 380, 'Curaga V must spend exactly 380 MP')
            assert(completion.recast == 11 and iroha:hasRecast(xi.recast.MAGIC, spellId), 'Curaga V must record and start its 11s recast')
        end)
    end
end)
