-----------------------------------
-- Native Iroha II profile and action admission
-----------------------------------
describe('Iroha II developed jobs', function()
    local function spawn(level)
        local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = level or 99 })
        local iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        iroha:removeAllGambits()
        iroha:setAutoAttackEnabled(false)
        return owner, iroha
    end

    before_each(function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', false)
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
    end)

    it('uses both native main-job catalogs and a two-handed polearm', function()
        local owner, iroha = spawn(50)
        assert(iroha:isDevelopedTrust())
        assert(iroha:getMainJob() == xi.job.SAM and iroha:getSubJob() == xi.job.WHM)
        assert(iroha:getMainLvl() == 99 and iroha:getSubLvl() == 99)
        assert(iroha:getLocalVar('MochiTrustJob99StatLevel') == 50)
        assert(iroha:getMaxMP() == 365 and iroha:getMP() == 365)
        assert(iroha:getWeaponSkillType(xi.slot.MAIN) == xi.skill.POLEARM)
        assert(iroha:hasMainJobAccess(xi.job.SAM) and iroha:hasMainJobAccess(xi.job.WHM))
        assert(not iroha:hasMainJobAccess(xi.job.BLM))
        assert(owner.actions:hasTrustSpell(iroha, xi.magic.spell.RERAISE_IV))
        assert(owner.actions:hasTrustSpell(iroha, xi.magic.spell.FULL_CURE))
        assert(owner.actions:hasTrustSpell(iroha, xi.magic.spell.FLARE_II))
        assert(not owner.actions:hasTrustSpell(iroha, xi.magic.spell.FIRE_VI))
        assert(not owner.actions:hasTrustSpell(iroha, xi.magic.spell.VALAINERAL))
        assert(not owner.actions:hasTrustSpell(iroha, xi.magic.spell.IROHA_II))
        assert(owner.actions:hasTrustSpell(iroha, xi.magic.spell.SACRIFICE))
        assert(owner:addStatusEffect(xi.effect.BLINDNESS, { power = 1, duration = 60, origin = owner }))
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.SACRIFICE))
        xi.test.world:skipTime(2)
        assert(not owner:hasStatusEffect(xi.effect.BLINDNESS) and iroha:hasStatusEffect(xi.effect.BLINDNESS))
        iroha:delStatusEffect(xi.effect.BLINDNESS)
        xi.test.world:skipTime(2)
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.HASSO))
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.HASSO))
        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.SEIGAN))
        xi.test.world:skipTime(2)
        assert(iroha:hasStatusEffect(xi.effect.SEIGAN))
        assert(not iroha:hasStatusEffect(xi.effect.HASSO))
    end)

    it('does not activate when only Valaineral is enabled', function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', false)
        local owner, iroha = spawn(50)
        assert(not iroha:isDevelopedTrust())
        assert(iroha:getMainLvl() == 50 and iroha:getSubLvl() == 25)
        assert(not owner.actions:hasTrustSpell(iroha, xi.magic.spell.FULL_CURE))
        assert(not owner.actions:hasTrustSpell(iroha, xi.magic.spell.RERAISE_IV))
    end)

    it('rejects developed signatures for baseline Iroha II and another developed Trust', function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', false)
        local owner, iroha = spawn()
        local valaineral = assert(owner:spawnTrust(xi.magic.spell.VALAINERAL))
        valaineral:removeAllGambits()
        valaineral:setAutoAttackEnabled(false)
        assert(not iroha:isDevelopedTrust() and valaineral:isDevelopedTrust())

        local starts = 0
        for _, trust in ipairs({ iroha, valaineral }) do
            trust:addListener('WEAPONSKILL_STATE_ENTER', 'IROHA_SIGNATURE_REJECT', function(_, skillId)
                if skillId == 3738 then
                    starts = starts + 1
                end
            end)

            trust:setTP(1000)
            trust:useMobAbility(3738, trust)
            xi.test.world:tickEntity(trust)
            xi.test.world:skipTime(3)
            assert(trust:getTP() == 1000, 'a rejected signature cannot spend TP')
            trust:removeListener('IROHA_SIGNATURE_REJECT')
        end

        assert(starts == 0, 'only developed Iroha II may enter the signature state')
    end)

    it('scales White Mage MP from equipment without changing the Samurai role or refilling resources', function()
        local owner, iroha = spawn()
        local id = iroha:getID()
        assert(iroha:getLocalVar('MochiTrustJob99StatLevel') == 99 and iroha:getMaxMP() == 747)
        iroha:setHP(100)
        iroha:setMP(31)
        iroha:setTP(1234)

        local equipment = {}
        local items =
        {
            { xi.item.NAEGLING, xi.slot.MAIN },
            { xi.item.SULEVIAS_MASK_P2, xi.slot.HEAD },
            { xi.item.SULEVIAS_PLATEMAIL_P2, xi.slot.BODY },
            { xi.item.SULEVIAS_GAUNTLETS_P2, xi.slot.HANDS },
            { xi.item.SULEVIAS_CUISSES_P2, xi.slot.LEGS },
            { xi.item.SULEVIAS_LEGGINGS_P2, xi.slot.FEET },
        }
        for _, item in ipairs(items) do
            owner:addItem(item[1])
            table.insert(equipment, {
                index = assert(owner:getItemInvSlot(item[1], 1)),
                kind = item[2], container = xi.inv.INVENTORY,
            })
        end

        owner.actions:equipSet(equipment)
        owner.actions:flushEquipmentBatch()
        assert(owner:getAverageItemLevel() == 119 and iroha:getLocalVar('MochiTrustJob99StatLevel') == 119)
        assert(iroha:getID() == id and iroha:getMainJob() == xi.job.SAM and iroha:getSubJob() == xi.job.WHM)
        assert(iroha:getMaxMP() == 907 and iroha:getMP() == 31 and iroha:getHP() == 100 and iroha:getTP() == 1234)

        owner.actions:flushEquipmentBatch()
        assert(iroha:getMaxMP() == 907 and iroha:getMP() == 31)
        for _, slot in ipairs(equipment) do
            slot.index = 0
        end

        owner.actions:equipSet(equipment)
        owner.actions:flushEquipmentBatch()
        assert(iroha:getLocalVar('MochiTrustJob99StatLevel') == 99)
        assert(iroha:getMaxMP() == 747 and iroha:getMP() == 31 and iroha:getHP() == 100 and iroha:getTP() == 1234)
    end)

    local function observeFullCureSpend(iroha, capacity)
        iroha:setMod(xi.mod.REFRESH, 0)
        iroha:setMaxMP(capacity)
        assert(iroha:getMaxMP() == capacity)
        local spent
        iroha:addListener('MAGIC_USE', 'IROHA_TEST_FULL_CURE_SPEND', function(_, _, spell)
            if spell:getID() == xi.magic.spell.FULL_CURE then
                spent = spell:getMPCost()
            end
        end)

        return function()
            return spent
        end
    end

    it('restores Benediction job-point MP only to Iroha while healing the party', function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        local owner, iroha = spawn()
        local valaineral = assert(owner:spawnTrust(xi.magic.spell.VALAINERAL))
        valaineral:removeAllGambits()
        valaineral:setAutoAttackEnabled(false)

        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        for _, member in ipairs({ iroha, valaineral }) do
            member:setMobMod(xi.mobMod.NO_MOVE, 1)
            member:setPos(x, y, z)
        end

        local members = { owner, iroha, valaineral }
        local startingMP = { 13, 7, 11 }
        for i, member in ipairs(members) do
            -- Use the empty Decoy Shot status to exclude passive idle recovery from this action sample.
            assert(member:addStatusEffect(xi.effect.DECOY_SHOT, {
                duration = 10,
                flag     = xi.effectFlag.NO_REST,
                origin   = member,
                silent   = true,
            }))
            assert(member:hasStatusEffectByFlag(xi.effectFlag.NO_REST), 'fixture must block native resting')
            member:setMod(xi.mod.REFRESH, 0)
            member:setHP(1)
            member:setMP(startingMP[i])
            assert(member:getHP() == 1 and member:getMP() == startingMP[i], 'unexpected fixture HP or MP before Benediction')
        end

        local maxMP = iroha:getMaxMP()
        assert(iroha:getJobPointLevel(xi.jp.BENEDICTION_EFFECT) == 20)
        assert(maxMP == 747)
        local expectedMP = startingMP[2] + math.floor(maxMP * 20 / 100)

        local completions = 0
        iroha:addListener('ABILITY_USE', 'IROHA_TEST_BENEDICTION', function(actor, target, ability, action)
            if ability:getID() ~= xi.jobAbility.BENEDICTION then
                return
            end

            completions = completions + 1
            assert(actor:getID() == iroha:getID() and target:getID() == iroha:getID())
            assert(action:getCategory() == xi.action.category.JOBABILITY_FINISH)
            assert(ability:getRecast() == 2700 and action:getRecast() == 2700)
            assert(iroha:getMP() == expectedMP, string.format('Benediction restored Iroha to %d MP, expected %d', iroha:getMP(), expectedMP))
            assert(owner:getMP() == startingMP[1] and valaineral:getMP() == startingMP[3], 'Benediction must not restore party MP')
            for _, member in ipairs(members) do
                assert(action:getParam(member:getID()) == member:getMaxHP() - 1, 'Benediction must heal every fixture recipient from 1 HP')
                assert(member:getHP() == member:getMaxHP())
            end
        end)

        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.BENEDICTION))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(1)
        iroha:removeListener('IROHA_TEST_BENEDICTION')

        assert(completions == 1, 'expected one native Benediction completion')
        assert(iroha:getMP() == expectedMP, string.format('Iroha has %d MP after Benediction, expected %d', iroha:getMP(), expectedMP))
        assert(owner:getMP() == startingMP[1] and valaineral:getMP() == startingMP[3])
        for _, member in ipairs(members) do
            assert(member:getHP() == member:getMaxHP())
        end

        assert(iroha:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL))
        assert(not owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.BENEDICTION))
    end)

    it('applies Iroha II Asylum job points to nearby party members until expiry', function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        local owner, iroha = spawn()
        local valaineral = assert(owner:spawnTrust(xi.magic.spell.VALAINERAL))
        local outsider = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE })
        valaineral:removeAllGambits()
        valaineral:setAutoAttackEnabled(false)

        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        for _, member in ipairs({ iroha, valaineral }) do
            member:setMobMod(xi.mobMod.NO_MOVE, 1)
            member:setPos(x, y, z)
        end

        outsider:setPos(x, y, z)

        local party = { owner, iroha, valaineral }
        local magicEvasion = {}
        local sleepEvasion = {}
        for i, member in ipairs(party) do
            magicEvasion[i] = member:getMod(xi.mod.MEVA)
            sleepEvasion[i] = member:getMod(xi.mod.SLEEP_MEVA)
        end

        local outsiderMagicEvasion = outsider:getMod(xi.mod.MEVA)
        assert(iroha:getJobPointLevel(xi.jp.ASYLUM_EFFECT) == 20)
        assert(not owner.actions:useTrustAbility(iroha, owner, xi.jobAbility.ASYLUM))
        assert(not owner.actions:useTrustAbility(iroha, valaineral, xi.jobAbility.ASYLUM))
        assert(not iroha:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL2))

        assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.ASYLUM))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(1)

        for i, member in ipairs(party) do
            local effect = assert(member:getStatusEffect(xi.effect.ASYLUM))
            assert(effect:getDuration() == 30000 and effect:getOriginID() == iroha:getID())
            assert(effect:getPower() == 3 and effect:getSubPower() == 80)
            assert(member:getMod(xi.mod.MEVA) == magicEvasion[i] + 80)
            assert(member:getMod(xi.mod.SLEEP_MEVA) == sleepEvasion[i] + 98)
        end

        assert(not outsider:hasStatusEffect(xi.effect.ASYLUM) and outsider:getMod(xi.mod.MEVA) == outsiderMagicEvasion)
        assert(iroha:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL2))

        xi.test.world:skipTime(31)
        for i, member in ipairs(party) do
            assert(not member:hasStatusEffect(xi.effect.ASYLUM))
            assert(member:getMod(xi.mod.MEVA) == magicEvasion[i])
            assert(member:getMod(xi.mod.SLEEP_MEVA) == sleepEvasion[i])
        end
    end)

    it('lets a player White Mage use Asylum only on self and excludes distant party members', function()
        local whm = xi.test.world:spawnPlayer({ zone = xi.zone.GM_HOME, job = xi.job.WHM, level = 99 })
        local nearby = xi.test.world:spawnPlayer({ zone = xi.zone.GM_HOME })
        local distant = xi.test.world:spawnPlayer({ zone = xi.zone.GM_HOME })
        for _, member in ipairs({ nearby, distant }) do
            whm.actions:inviteToParty(member)
            member.actions:acceptPartyInvite()
        end

        local x, y, z = whm:getXPos(), whm:getYPos(), whm:getZPos()
        nearby:setPos(x, y, z)
        distant:setPos(x + 25, y, z)

        whm.actions:useAbility(nearby, xi.jobAbility.ASYLUM)
        xi.test.world:tickEntity(whm)
        assert(not whm:hasStatusEffect(xi.effect.ASYLUM))
        assert(not nearby:hasStatusEffect(xi.effect.ASYLUM))
        assert(not whm:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL2))

        local casterMagicEvasion = whm:getMod(xi.mod.MEVA)
        local nearbyMagicEvasion = nearby:getMod(xi.mod.MEVA)
        whm.actions:useAbility(whm, xi.jobAbility.ASYLUM)
        xi.test.world:tickEntity(whm)
        xi.test.world:skipTime(1)

        for _, member in ipairs({ whm, nearby }) do
            local effect = assert(member:getStatusEffect(xi.effect.ASYLUM))
            assert(effect:getDuration() == 30000 and effect:getOriginID() == whm:getID())
            assert(effect:getSubPower() == 0)
        end

        assert(whm:getMod(xi.mod.MEVA) == casterMagicEvasion)
        assert(nearby:getMod(xi.mod.MEVA) == nearbyMagicEvasion)

        assert(not distant:hasStatusEffect(xi.effect.ASYLUM))
        assert(whm:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL2))
    end)

    it('spends all MP on a completed Full Cure and retains native recast', function()
        local owner, iroha = spawn()
        local spent = observeFullCureSpend(iroha, 31)
        iroha:setMP(0)
        assert(not owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.FULL_CURE))

        iroha:setMP(31)
        owner:setHP(1)
        assert(owner:addStatusEffect(xi.effect.POISON, { power = 1, duration = 60, origin = owner }))
        assert(owner:addStatusEffect(xi.effect.BLINDNESS, { power = 1, duration = 60, origin = owner }))
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.FULL_CURE))
        xi.test.world:skipTime(2)
        assert(spent() == 31 and iroha:getMP() == 0)
        assert(owner:getHP() > 1)
        assert(not owner:hasStatusEffect(xi.effect.POISON) and not owner:hasStatusEffect(xi.effect.BLINDNESS))
        assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.FULL_CURE))
        iroha:setMP(31)
        assert(not owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.FULL_CURE))
    end)

    it('heals but leaves ordinary ailments below the Full Cure removal threshold', function()
        local owner, iroha = spawn()
        local spent = observeFullCureSpend(iroha, 30)
        iroha:setMP(30)
        owner:setHP(1)
        assert(owner:addStatusEffect(xi.effect.BLINDNESS, { power = 1, duration = 60, origin = owner }))
        assert(owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.FULL_CURE))
        xi.test.world:skipTime(2)
        assert(spent() == 30 and iroha:getMP() == 0 and owner:getHP() > 1)
        assert(owner:hasStatusEffect(xi.effect.BLINDNESS))
    end)

    it('casts and consumes Reraise IV through the same Iroha II entity', function()
        local owner, iroha = spawn()
        local id = iroha:getID()
        local index = iroha:getTargID()
        local mp = iroha:getMP()
        assert(mp == iroha:getMaxMP() and mp == 747)
        assert(owner.actions:useTrustSpell(iroha, iroha, xi.magic.spell.RERAISE_IV))
        for _ = 1, 10 do
            xi.test.world:skipTime(1)
            if iroha:hasStatusEffect(xi.effect.RERAISE) then
                break
            end
        end

        assert(iroha:getStatusEffect(xi.effect.RERAISE):getPower() == 4)
        assert(iroha:getMP() < mp)
        assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.RERAISE_IV))
        iroha:setHP(0)
        xi.test.world:tickEntity(iroha)
        assert(iroha:isDead())
        xi.test.world:skipTime(7)
        assert(iroha:isDead() and iroha:getHP() == 0)
        xi.test.world:skipTime(2)
        xi.test.world:skipTime(3)
        assert(not iroha:isDead())
        assert(iroha:getID() == id and iroha:getTargID() == index and #owner:getPartyWithTrusts() == 2)
        assert(iroha:getStatusEffect(xi.effect.WEAKNESS):getDuration() == 180000)
        assert(not iroha:hasStatusEffect(xi.effect.RERAISE))
    end)

    it('offers the owner a native Raise without accepting for the player', function()
        local owner, iroha = spawn()
        local id = iroha:getID()
        local raiseUses = 0
        iroha:addListener('MAGIC_USE', 'IROHA_TEST_OWNER_ARISE', function(_, target, spell)
            if spell:getID() == xi.magic.spell.ARISE then
                assert(target:getID() == owner:getID())
                raiseUses = raiseUses + 1
            end
        end)

        owner:die({ expLoss = false })
        xi.test.world:tickEntity(owner)
        assert(owner:isDead())
        for _ = 1, 30 do
            xi.test.world:skipTime(1)
            if owner:hasRaiseTractorMenu() then
                break
            end
        end

        assert(owner:isDead() and owner:hasRaiseTractorMenu() and raiseUses == 1)
        assert(iroha:getID() == id and #owner:getPartyWithTrusts() == 2)
        owner.actions:acceptRaise()
        xi.test.world:skipTime(3)
        xi.test.world:skipTime(3)
        assert(not owner:isDead())
    end)

    describe('Iroha II native combat', function()
        local owner
        local iroha
        local mob
        local mobId
        local spellId = xi.magic.spell.FLARE_II

        before_each(function()
            xi.test.world:setSeed(123456)
            owner, iroha = spawn()
            iroha:setMobAbilityEnabled(false)
            iroha:setMod(xi.mod.REFRESH, 0)

            mob = assert(owner:getZone():insertDynamicEntity({
                objtype              = xi.objType.MOB,
                name                 = 'Iroha_Flare_Burst',
                groupId              = 5,
                groupZoneId          = 154,
                minLevel             = 99,
                maxLevel             = 99,
                respawn              = 0,
                releaseIdOnDisappear = true,
                onMobDespawn         = function()
                    -- Native releaseIdOnDisappear owns retirement.
                end,
            }))
            mobId = mob:getID()
            SpawnMob(mobId)
            mob:setMaxHP(1000000)
            mob:setHP(1000000)
            mob:setUnkillable(true)
            mob:setAutoAttackEnabled(false)
            mob:setMagicCastingEnabled(false)
            mob:setMobAbilityEnabled(false)
            mob:setMobMod(xi.mobMod.NO_MOVE, 1)
            mob:setDropID(0)

            local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
            mob:setPos(x, y, z + 2)
            iroha:setPos(x, y, z + 1)
            assert(owner.entities:moveTo(mob))
            owner:setPos(x, y, z)
            owner.actions:engage(mob)
            owner:setPos(x, y, z)
            owner:lookAt(x, y, z - 2)
            mob:updateEnmity(owner)
            iroha:engage(mob:getTargID())
            xi.test.world:skipTime(1)
            assert(owner:isEngaged() and not owner:isFacing(mob))
            assert(iroha:isEngaged() and iroha:getTarget():getID() == mobId)
        end)

        after_each(function()
            if mobId and GetEntityByID(mobId, nil, true) then
                DespawnMob(mobId)
                for _ = 1, 10 do
                    xi.test.world:tick()
                    if not GetEntityByID(mobId, nil, true) then
                        break
                    end
                end

                assert(not GetEntityByID(mobId, nil, true), 'retire the exact burst fixture')
            end

            mobId = nil
        end)

        it('cleanses petrification before preparing Divine Caress for Blindna', function()
            local valaineral = assert(owner:spawnTrust(xi.magic.spell.VALAINERAL))
            valaineral:removeAllGambits()
            valaineral:setAutoAttackEnabled(false)
            valaineral:setMobMod(xi.mobMod.NO_MOVE, 1)
            valaineral:setPos(owner:getXPos(), owner:getYPos(), owner:getZPos())
            local actions = {}

            iroha:addListener('ABILITY_USE', 'IROHA_TEST_CARESS_AI', function(actor, target, ability)
                if ability:getID() == xi.jobAbility.DIVINE_CARESS then
                    assert(actor:getID() == iroha:getID() and target:getID() == iroha:getID())
                    assert(iroha:hasStatusEffect(xi.effect.DIVINE_CARESS_I))
                    table.insert(actions, 'caress')
                end
            end)

            iroha:addListener('MAGIC_USE', 'IROHA_TEST_CARESS_CLEANSE', function(actor, target, spell)
                local id = spell:getID()
                if id == xi.magic.spell.STONA then
                    assert(actor:getID() == iroha:getID() and target:getID() == owner:getID())
                    assert(not owner:hasStatusEffect(xi.effect.PETRIFICATION))
                    table.insert(actions, 'stona')
                elseif id == xi.magic.spell.BLINDNA then
                    assert(actor:getID() == iroha:getID() and target:getID() == valaineral:getID())
                    assert(not valaineral:hasStatusEffect(xi.effect.BLINDNESS))
                    table.insert(actions, 'blindna')
                end
            end)

            assert(owner:addStatusEffect(xi.effect.PETRIFICATION, { power = 1, duration = 60, origin = mob }))
            assert(valaineral:addStatusEffect(xi.effect.BLINDNESS, { power = 1, duration = 60, origin = mob }))
            require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)

            for _ = 1, 20 do
                xi.test.world:skipTime(1)
                if #actions >= 3 then
                    break
                end
            end

            assert(table.concat(actions, ',') == 'stona,caress,blindna')
            assert(not owner:hasStatusEffect(xi.effect.DIVINE_CARESS_II))
            local protection = assert(valaineral:getStatusEffect(xi.effect.DIVINE_CARESS_II))
            assert(protection:getSubPower() == xi.effect.BLINDNESS and protection:getOriginID() == iroha:getID())
            assert(protection:getDuration() == 220000 and not iroha:hasStatusEffect(xi.effect.DIVINE_CARESS_I))

            -- An unavailable Caress must not prevent the ordinary cleanse.
            xi.test.world:skipTime(11)
            assert(valaineral:delStatusEffect(xi.effect.DIVINE_CARESS_II))
            assert(valaineral:addStatusEffect(xi.effect.BLINDNESS, { power = 1, duration = 60, origin = mob }))
            for _ = 1, 15 do
                xi.test.world:skipTime(1)
                if #actions >= 4 then
                    break
                end
            end

            assert(table.concat(actions, ',') == 'stona,caress,blindna,blindna')
            assert(not valaineral:hasStatusEffect(xi.effect.DIVINE_CARESS_II))
            iroha:removeListener('IROHA_TEST_CARESS_AI')
            iroha:removeListener('IROHA_TEST_CARESS_CLEANSE')
        end)

        local function watchOffensiveSignature(expectedId)
            -- Use the real spawn gambits with a healthy party, and isolate TP from melee.
            xi.test.world:setSetting('map.TRUST_TP_MULTIPLIER', 1.0)
            iroha:setMobAbilityEnabled(true)
            iroha:setMP(0)
            assert(iroha:addStatusEffect(xi.effect.HASSO, { power = 1, duration = 60, origin = iroha }))
            require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
            local actions = {}
            iroha:addListener('WEAPONSKILL_USE', 'IROHA_TEST_OFFENSIVE_SIGNATURE', function(actor, target, skill, spentTp, action, damage)
                assert(actor:getID() == iroha:getID() and target:getID() == mobId)
                assert(skill:getID() == expectedId and action:getCategory() == xi.action.category.MOBABILITY_FINISH)
                -- The listener runs after a successful signature has returned its single-hit TP.
                local returnedTp = xi.combat.tp.getSingleMeleeHitTPReturn(actor, false)
                table.insert(actions, { spentTp = spentTp, remainingTp = actor:getTP(), returnedTp = returnedTp, damage = damage })
            end)

            iroha:setTP(3000)
            return actions
        end

        local function assertOffensiveSignature(actions, startingHp)
            iroha:removeListener('WEAPONSKILL_USE', 'IROHA_TEST_OFFENSIVE_SIGNATURE')
            assert(#actions == 1, 'Iroha must autonomously finish one offensive signature')
            local finish = actions[1]
            assert(finish.spentTp == 3000, string.format('expected 3000 TP spent, got %d', finish.spentTp))
            assert(finish.damage > 0 and mob:getHP() < startingHp, 'the signature must deal damage')
            assert(finish.returnedTp > 0 and finish.remainingTp == finish.returnedTp,
                string.format('expected %d TP returned after the hit, got %d', finish.returnedTp, finish.remainingTp))
        end

        it('uses Amatsu Kyori to open an autonomous skillchain at capped TP', function()
            local hp = mob:getHP()
            local actions = watchOffensiveSignature(3733)
            for _ = 1, 10 do
                xi.test.world:skipTime(1)
                if #actions > 0 then
                    break
                end
            end

            assertOffensiveSignature(actions, hp)
            local opening = assert(mob:getStatusEffect(xi.effect.SKILLCHAIN))
            assert(opening:getTier() == 0 and opening:getPower() == xi.skillchainType.INDURATION)
        end)

        it('holds capped TP for a fresh opening and closes Light in the native window', function()
            local hp = mob:getHP()
            local actions = watchOffensiveSignature(3737)
            assert(mob:addStatusEffect(xi.effect.SKILLCHAIN, {
                icon     = 0,
                power    = xi.skillchainType.FRAGMENTATION,
                tier     = 0,
                duration = 10,
                origin   = owner,
            }))

            for _ = 1, 6 do
                xi.test.world:skipTime(1)
                assert(#actions == 0 and iroha:getTP() == 3000 and mob:getHP() == hp)
                mob:getStatusEffect(xi.effect.SKILLCHAIN):resetStartTime()
            end

            for _ = 1, 8 do
                xi.test.world:skipTime(1)
                if #actions > 0 then
                    break
                end
            end

            assertOffensiveSignature(actions, hp)
            local chain = assert(mob:getStatusEffect(xi.effect.SKILLCHAIN))
            assert(chain:getTier() == 3 and chain:getPower() == xi.skillchainType.LIGHT)
        end)

        it('proves native Iroha Meditate grants five TP per developed job point per tick', function()
            local ability = xi.jobAbility.MEDITATE
            local recast = GetAbility(ability):getRecastID()
            assert(iroha:isDevelopedTrust() and iroha:getJobPointLevel(xi.jp.MEDITATE_EFFECT) == 20)
            xi.test.world:setSetting('map.TRUST_TP_MULTIPLIER', 1.0)
            iroha:setMod(xi.mod.REGAIN, 0)
            iroha:setTP(0)
            assert(owner.actions:useTrustAbility(iroha, iroha, ability))
            xi.test.world:tickEntity(iroha)
            for _ = 1, 6 do
                if iroha:hasStatusEffect(xi.effect.MEDITATE) then
                    break
                end

                xi.test.world:skipTime(1)
            end

            assert(iroha:hasStatusEffect(xi.effect.MEDITATE))
            assert(iroha:hasRecast(xi.recast.ABILITY, recast))
            local mod = iroha:getMod(xi.mod.REGAIN)
            local before = iroha:getTP()
            for _ = 1, 6 do
                xi.test.world:skipTime(1)
                if iroha:getTP() > before then
                    break
                end
            end

            local gained = iroha:getTP() - before
            assert(mod == 300 and gained == 300, string.format('expected 300 TP per tick, regain mod %d, observed gain %d', mod, gained))
            iroha:delStatusEffect(xi.effect.MEDITATE)
            assert(iroha:getMod(xi.mod.REGAIN) == 0)
            local after = iroha:getTP()
            xi.test.world:skipTime(3)
            assert(iroha:getTP() == after)
        end)

        local function preparePolearmAbility(ability, effect, tp)
            assert(iroha:isDevelopedTrust() and iroha:isWeaponTwoHanded())
            assert(iroha:getWeaponSkillType(xi.slot.MAIN) == xi.skill.POLEARM)
            iroha:setMod(xi.mod.TP_BONUS, 0)
            iroha:setMod(xi.mod.SAVETP, 0)
            iroha:setMod(xi.mod.CONSERVE_TP, 0)
            iroha:setMod(xi.mod.REGAIN, 0)
            iroha:setTP(tp)

            local recast = GetAbility(ability):getRecastID()
            assert(not iroha:hasRecast(xi.recast.ABILITY, recast))
            assert(owner.actions:useTrustAbility(iroha, iroha, ability))
            xi.test.world:tickEntity(iroha)
            xi.test.world:skipTime(3)
            assert(iroha:hasStatusEffect(effect))
            assert(iroha:hasRecast(xi.recast.ABILITY, recast))
            assert(iroha:getTP() == tp)
        end

        local function completePreparedPolearmSkill()
            stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
            stub('xi.combat.physical.calculateMeleePDIF', 3)
            stub('xi.combat.physical.isParried', false)
            stub('xi.combat.physical.isGuarded', false)
            stub('xi.combat.physical.isBlocked', false)
            local userId = iroha:getID()
            local targetId = mob:getID()
            local skillId = xi.weaponskill.LEG_SWEEP
            local invocation = spy('xi.weaponskills.doPhysicalWeaponskill')
            local finish
            iroha:addListener('WEAPONSKILL_USE', 'IROHA_PREPARED_POLEARM', function(actor, target, skill, spentTP, action, damage)
                assert(not finish and actor:getID() == userId and target:getID() == targetId)
                assert(skill:getID() == skillId and action:getCategory() == xi.action.category.WEAPONSKILL_FINISH)
                finish = { spent = spentTP, damage = damage }
            end)

            local hp = mob:getHP()
            assert(owner.actions:useTrustWeaponskill(iroha, mob, skillId))
            for _ = 1, 8 do
                xi.test.world:skipTime(1)
                if finish then
                    break
                end
            end

            iroha:removeListener('IROHA_PREPARED_POLEARM')
            assert(finish and finish.damage > 0 and hp - mob:getHP() == finish.damage)
            invocation:called(1)
            assert(invocation.calls[1].args[3] == skillId)
            finish.effective = invocation.calls[1].args[5]

            return finish
        end

        it('proves native Iroha Sekkanoki spends and scales one polearm skill at 1000 TP', function()
            preparePolearmAbility(xi.jobAbility.SEKKANOKI, xi.effect.SEKKANOKI, 2400)

            local finish = completePreparedPolearmSkill()
            assert(finish.spent == 1000 and finish.effective == 1000)
            local returnedTp = xi.combat.tp.getSingleMeleeHitTPReturn(iroha, false)
            assert(returnedTp > 0 and iroha:getTP() == 1400 + returnedTp)
            assert(not iroha:hasStatusEffect(xi.effect.SEKKANOKI))
        end)

        it('proves native Iroha Hagakure applies its rank 20 TP bonus and refund', function()
            assert(iroha:getJobPointLevel(xi.jp.HAGAKURE_EFFECT) == 20)
            preparePolearmAbility(xi.jobAbility.HAGAKURE, xi.effect.HAGAKURE, 1000)
            assert(iroha:getMod(xi.mod.TP_BONUS) == 1200 and iroha:getMod(xi.mod.SAVETP) == 400)

            local finish = completePreparedPolearmSkill()
            assert(finish.spent == 1000 and finish.effective == 2200)
            assert(iroha:getTP() == 400 and not iroha:hasStatusEffect(xi.effect.HAGAKURE))
            assert(iroha:getMod(xi.mod.TP_BONUS) == 0 and iroha:getMod(xi.mod.SAVETP) == 0)
        end)

        it('proves native Iroha Sengikori marks a landed polearm opener', function()
            assert(not mob:hasStatusEffect(xi.effect.SKILLCHAIN))
            assert(mob:getMod(xi.mod.SENGIKORI_SC_DMG_DEBUFF) == 0)
            preparePolearmAbility(xi.jobAbility.SENGIKORI, xi.effect.SENGIKORI, 1000)
            local power = 25 + iroha:getMod(xi.mod.SENGIKORI_BONUS)

            completePreparedPolearmSkill()
            assert(not iroha:hasStatusEffect(xi.effect.SENGIKORI))
            assert(mob:getMod(xi.mod.SENGIKORI_SC_DMG_DEBUFF) == power)
        end)

        it('proves native Iroha Konzen-ittai applies Chainbound and recast', function()
            local ability = xi.jobAbility.KONZEN_ITTAI
            local recast = GetAbility(ability):getRecastID()
            assert(not mob:hasStatusEffect(xi.effect.CHAINBOUND) and not mob:hasStatusEffect(xi.effect.SKILLCHAIN))
            assert(owner.actions:useTrustAbility(iroha, mob, ability))
            xi.test.world:tickEntity(iroha)
            xi.test.world:skipTime(3)

            local effect = assert(mob:getStatusEffect(xi.effect.CHAINBOUND))
            assert(effect:getPower() == 2 and effect:getSubPower() == 1 and effect:getDuration() == 10000)
            assert(iroha:hasRecast(xi.recast.ABILITY, recast))
            xi.test.world:skipTime(11)
            assert(not mob:hasStatusEffect(xi.effect.CHAINBOUND))
        end)

        it('proves native Iroha Shikikoyo shares only excess TP with the owner', function()
            local ability = xi.jobAbility.SHIKIKOYO
            local recast = GetAbility(ability):getRecastID()
            iroha:setMod(xi.mod.REGAIN, 0)
            owner:setMod(xi.mod.REGAIN, 0)
            iroha:setTP(900)
            owner:setTP(500)
            assert(iroha:getMerit(xi.merit.SHIKIKOYO) == 12)
            assert(not owner.actions:useTrustAbility(iroha, owner, ability))
            assert(not iroha:hasRecast(xi.recast.ABILITY, recast))
            assert(iroha:getTP() == 900 and owner:getTP() == 500)

            iroha:setTP(1900)
            assert(not owner.actions:useTrustAbility(iroha, iroha, ability))
            assert(not iroha:hasRecast(xi.recast.ABILITY, recast))
            assert(owner.actions:useTrustAbility(iroha, owner, ability))
            xi.test.world:tickEntity(iroha)
            xi.test.world:skipTime(3)
            assert(iroha:getTP() == 1000 and owner:getTP() == 1400)
            assert(iroha:hasRecast(xi.recast.ABILITY, recast))
        end)

        describe('Iroha II Meikyo Shisui TP spending', function()
            local function useMeikyo()
                assert(iroha:isDevelopedTrust() and iroha:getWeaponSkillType(xi.slot.MAIN) == xi.skill.POLEARM)
                iroha:setMod(xi.mod.TP_BONUS, 0)
                iroha:setMod(xi.mod.CONSERVE_TP, 0)
                iroha:setTP(0)
                assert(owner.actions:useTrustAbility(iroha, iroha, xi.jobAbility.MEIKYO_SHISUI))
                xi.test.world:tickEntity(iroha)
                xi.test.world:skipTime(2)
                assert(iroha:hasStatusEffect(xi.effect.MEIKYO_SHISUI) and iroha:getTP() == 3000)
                assert(iroha:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL))
            end

            local function finishSkill(listener, skillId, recipient, category, start)
                local finish
                iroha:addListener('WEAPONSKILL_USE', listener, function(actor, target, skill, effectiveTP, action, result)
                    if target:getID() == recipient:getID() then
                        assert(not finish and actor:getID() == iroha:getID() and skill:getID() == skillId)
                        assert(action:getCategory() == category)
                        finish = { effectiveTP = effectiveTP, remainingTP = actor:getTP(), result = result }
                    end
                end)

                start()
                for _ = 1, 8 do
                    xi.test.world:skipTime(1)
                    if finish then
                        break
                    end
                end

                iroha:removeListener(listener)
                assert(finish and finish.result > 0, 'the actual native action must finish on the expected recipient')
                assert(finish.remainingTP == iroha:getTP(), 'the final TP must match the native finish event')
                return finish
            end

            it('preserves ordinary polearm weapon-skill TP spending during Meikyo Shisui', function()
                stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
                stub('xi.combat.physical.calculateMeleePDIF', 3)
                stub('xi.combat.physical.isParried', false)
                stub('xi.combat.physical.isGuarded', false)
                stub('xi.combat.physical.isBlocked', false)

                useMeikyo()
                local skillId = xi.weaponskill.LEG_SWEEP
                for _, expectedTP in ipairs({ 3000, 2000, 1000 }) do
                    assert(iroha:getTP() == expectedTP)
                    local hp = mob:getHP()
                    local finish = finishSkill('IROHA_MEIKYO_POLEARM', skillId, mob, xi.action.category.WEAPONSKILL_FINISH, function()
                        assert(owner.actions:useTrustWeaponskill(iroha, mob, skillId))
                    end)

                    assert(mob:getHP() < hp and finish.effectiveTP == expectedTP and finish.remainingTP == expectedTP - 1000)
                    xi.test.world:skipTime(3)
                end
            end)

            it('preserves the recovery TP drain and actual healing of Rise from Ashes during Meikyo Shisui', function()
                useMeikyo()
                owner:setMod(xi.mod.REGEN, 0)
                owner:setHP(math.floor(owner:getMaxHP() / 2))
                local hp = owner:getHP()
                local skillId = 3738
                local finish = finishSkill('IROHA_MEIKYO_RISE', skillId, owner, xi.action.category.MOBABILITY_FINISH, function()
                    iroha:useMobAbility(skillId, iroha)
                end)

                assert(owner:getHP() == hp + finish.result)
                assert(finish.effectiveTP == 3000 and finish.remainingTP == 0)
            end)

            it('uses three offensive Amatsu signatures for 1000 TP each during Meikyo Shisui', function()
                useMeikyo()
                for index, skillId in ipairs({ 3733, 3734, 3736 }) do
                    local expectedTP = (4 - index) * 1000
                    local hp = mob:getHP()
                    assert(iroha:getTP() == expectedTP)
                    local finish = finishSkill('IROHA_MEIKYO_AMATSU', skillId, mob, xi.action.category.MOBABILITY_FINISH, function()
                        iroha:useMobAbility(skillId, mob)
                    end)

                    assert(mob:getHP() < hp and finish.effectiveTP == expectedTP and finish.remainingTP == expectedTP - 1000)
                    xi.test.world:skipTime(3)
                end
            end)

            it('preserves TP for a rejected Suien during Meikyo Shisui', function()
                useMeikyo()
                local hp = mob:getHP()
                local skillId = 3737
                local entered = false
                iroha:addListener('WEAPONSKILL_STATE_ENTER', 'IROHA_MEIKYO_REJECT', function(_, abilityId)
                    if abilityId == skillId then
                        entered = true
                    end
                end)

                assert(iroha:addStatusEffect(xi.effect.AMNESIA, { power = 1, duration = 30, origin = mob }))
                iroha:useMobAbility(skillId, mob)
                xi.test.world:skipTime(2)
                assert(not entered and iroha:getTP() == 3000 and mob:getHP() == hp)
                assert(iroha:delStatusEffect(xi.effect.AMNESIA))
                iroha:removeListener('IROHA_MEIKYO_REJECT')

                local finish = finishSkill('IROHA_MEIKYO_SUIEN', skillId, mob, xi.action.category.MOBABILITY_FINISH, function()
                    iroha:useMobAbility(skillId, mob)
                end)

                assert(mob:getHP() < hp and finish.effectiveTP == 3000 and finish.remainingTP == 2000)
            end)
        end)

        local function resonance(kind, seconds)
            assert(mob:addStatusEffect(xi.effect.SKILLCHAIN, {
                icon     = 0,
                power    = kind,
                subPower = 1,
                tier     = 2,
                duration = seconds,
                origin   = owner,
            }))
        end

        local function watchFlare()
            local actions = {}
            iroha:addListener('MAGIC_START', 'IROHA_TEST_FLARE_START', function(actor, target, spell)
                if spell:getID() == spellId then
                    assert(actor:getID() == iroha:getID() and target:getID() == mobId)
                    table.insert(actions, { phase = 'start', baseCast = spell:getCastTime() })
                end
            end)

            iroha:addListener('MAGIC_USE', 'IROHA_TEST_FLARE_FINISH', function(actor, target, spell, action)
                if spell:getID() == spellId then
                    assert(actor:getID() == iroha:getID() and target:getID() == mobId)
                    table.insert(actions, {
                        phase   = 'finish',
                        cost    = spell:getMPCost(),
                        recast  = action:getRecast(),
                        message = action:getMsg(mobId),
                        damage  = action:getParam(mobId),
                    })
                end
            end)

            -- Same two predicates and native action as the developed Iroha profile.
            iroha:addGambit(ai.t.TARGET, {
                { ai.c.MB_ELEMENT_AVAILABLE, xi.element.FIRE },
                { ai.c.CASTER_MPP_GTE, 65 },
            }, { ai.r.MA, ai.s.SPECIFIC, spellId })
            return actions
        end

        for _, stance in ipairs({
            { name = 'Hasso', ability = xi.jobAbility.HASSO, effect = xi.effect.HASSO },
            { name = 'Seigan', ability = xi.jobAbility.SEIGAN, effect = xi.effect.SEIGAN },
        }) do
            it('bursts on a Fire-compatible chain using native ' .. stance.name .. ' cast and recast timing', function()
                assert(GetSpell(spellId):getCastTime() == 7000)
                assert(owner.actions:useTrustAbility(iroha, iroha, stance.ability))
                xi.test.world:skipTime(2)
                assert(iroha:hasStatusEffect(stance.effect))

                local hp = mob:getHP()
                local mp = iroha:getMP()
                local actions = watchFlare()
                -- Seed the native resolved-chain status as a test prerequisite.
                -- Damage, spell completion, MP and recast still run through the actual engine.
                resonance(xi.skillchainType.FUSION, 9)
                for _ = 1, 4 do
                    xi.test.world:skipTime(1)
                    if #actions > 0 then
                        break
                    end
                end

                assert(#actions == 1 and actions[1].phase == 'start' and actions[1].baseCast == 1000)
                assert(iroha:getMP() == mp and mob:getHP() == hp)
                xi.test.world:skipTime(1)
                assert(#actions == 1, 'the stance penalty must keep the cast active past one second')
                xi.test.world:skipTime(1)

                assert(#actions == 2 and actions[2].phase == 'finish')
                local finish = actions[2]
                assert(finish.message == xi.msg.basic.MAGIC_BURST_DAMAGE and finish.damage > 0)
                assert(mob:getHP() == hp - finish.damage and finish.cost == 280 and iroha:getMP() == mp - finish.cost)
                assert(finish.recast == 90 and iroha:hasRecast(xi.recast.MAGIC, spellId))
                assert(iroha:hasStatusEffect(stance.effect))
                assert(GetSpell(spellId):getCastTime() == 7000, 'the player spell template must retain its ordinary cast time')
            end)
        end

        it('does not select Flare II for a wrong element or an expired Fire window', function()
            local mp = iroha:getMP()
            local hp = mob:getHP()
            local actions = watchFlare()
            resonance(xi.skillchainType.DISTORTION, 9)
            for _ = 1, 4 do
                xi.test.world:skipTime(1)
            end

            assert(mob:hasStatusEffect(xi.effect.SKILLCHAIN) and #actions == 0)
            mob:delStatusEffect(xi.effect.SKILLCHAIN)
            resonance(xi.skillchainType.FUSION, 1)
            for _ = 1, 4 do
                xi.test.world:skipTime(1)
            end

            assert(not mob:hasStatusEffect(xi.effect.SKILLCHAIN) and #actions == 0)
            assert(iroha:getMP() == mp and mob:getHP() == hp and not iroha:hasRecast(xi.recast.MAGIC, spellId))
        end)
    end)
end)
