-----------------------------------
-- Exercise ordinary native action resolution with Twills and two owned Trusts.
-----------------------------------
describe('Ordinary Trust engagement', function()
    local owner
    local val
    local iroha
    local targets

    local function fixtureMob(name, dx, groupId, groupZoneId)
        local mob = owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = name,
            groupId              = groupId or 5,
            groupZoneId          = groupZoneId or 154,
            minLevel             = 99,
            maxLevel             = 99,
            respawn              = 0,
            releaseIdOnDisappear = true,
        })
        assert(mob)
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
        mob:setDropID(0)
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        mob:setPos(x + dx, y, z + 2)
        assert(owner.entities:moveTo(mob))
        owner:setPos(x, y, z)
        return mob
    end

    local function onTarget(trust, mob)
        local target = trust:getTarget()
        return trust:isEngaged() and target and target:getID() == mob:getID()
    end

    local function playerSpell(target, spell, rejected)
        local started = false
        local completed = false
        owner:addListener('MAGIC_START', 'ORDINARY_TRUST_CAST_START', function(_, recipient, actionSpell)
            started = recipient:getID() == target:getID() and actionSpell:getID() == spell
        end)

        owner:addListener('MAGIC_USE', 'ORDINARY_TRUST_CAST_FINISH', function(_, recipient, actionSpell)
            completed = recipient:getID() == target:getID() and actionSpell:getID() == spell
        end)

        owner.actions:useSpell(target, spell)
        xi.test.world:tickEntity(owner)
        xi.test.world:skipTime(8)
        -- Trusts tick before PCs. Give them the completed event and let the owner's 2.5-second action lock expire.
        xi.test.world:skipTime(3)

        owner:removeListener('ORDINARY_TRUST_CAST_START')
        owner:removeListener('ORDINARY_TRUST_CAST_FINISH')
        if rejected then
            assert(not started and not completed, 'the rejected spell cannot start or complete')
        else
            assert(started, 'the requested spell must start on its exact recipient')
            assert(completed, 'the requested spell must complete on its exact recipient')
        end
    end

    local function setHighestEnmity(mob, highest)
        for _, actor in ipairs({ owner, val, iroha }) do
            mob:addBaseEnmity(actor)
            mob:setEnmityActive(actor, true)
            local amount = actor:getID() == highest:getID() and 30000 or 0
            mob:setCE(actor, amount)
            mob:setVE(actor, amount)
        end

        local hate = {}
        for _, entry in ipairs(mob:getEnmityList()) do
            if entry.active then
                hate[entry.entity:getID()] = entry.ce + entry.ve
            end
        end

        local highestId = highest:getID()
        assert(hate[highestId] and hate[highestId] > 0)
        for _, actor in ipairs({ owner, val, iroha }) do
            local id = actor:getID()
            assert(hate[id] and (id == highestId or hate[id] < hate[highestId]), 'fixture must have a distinct native highest enmity')
        end
    end

    local function expectRoleStances(valAbility, valEffect)
        local actions = {}
        for _, trust in ipairs({ val, iroha }) do
            local id = trust:getID()
            actions[id] = {}
            trust:addListener('ABILITY_USE', 'ORDINARY_TRUST_ROLE_STANCE', function(actor, recipient, ability)
                assert(actor:getID() == id and recipient and recipient:getID() == id)
                table.insert(actions[id], ability:getID())
            end)
        end

        val:addGambit(ai.t.SELF, { ai.c.HAS_TOP_ENMITY, 0 }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.DEFENDER })
        val:addGambit(ai.t.SELF, { ai.c.NOT_HAS_TOP_ENMITY, 0 }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.AGGRESSOR })
        iroha:addGambit(ai.t.SELF, { ai.c.HAS_TOP_ENMITY, 0 }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.SEIGAN })
        iroha:addGambit(ai.t.SELF, { ai.c.NOT_HAS_TOP_ENMITY, 0 }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.HASSO })

        for _ = 1, 8 do
            xi.test.world:skipTime(2)
            if #actions[val:getID()] > 0 and #actions[iroha:getID()] > 0 then
                break
            end
        end

        val:removeListener('ORDINARY_TRUST_ROLE_STANCE')
        iroha:removeListener('ORDINARY_TRUST_ROLE_STANCE')
        local valActions = actions[val:getID()]
        local irohaActions = actions[iroha:getID()]
        assert(#valActions == 1 and valActions[1] == valAbility, 'Valaineral must select the correct role ability first')
        assert(#irohaActions == 1 and irohaActions[1] == xi.jobAbility.HASSO, 'Iroha must select Hasso before any other role action')
        assert(val:hasStatusEffect(valEffect) and iroha:hasStatusEffect(xi.effect.HASSO), 'the native role abilities must apply their effects')
    end

    before_each(function()
        xi.test.world:setSetting('main.ENABLE_MOCHIRII_TWILLS_TRUST_GAMEPLAY', true)
        xi.test.world:setSetting('main.ENABLE_MOCHIRII_TWILLS_FULL_ALLIANCE', true)
        xi.test.world:setSetting('main.MOCHIRII_TWILLS_FULL_ALLIANCE_MAX_PARTIES', 3)
        xi.test.world:setSetting('main.ENABLE_TRUST_SHARED_TARGETING', true)
        xi.test.world:setSetting('main.ENABLE_TRUST_DEFENSIVE_MODE', true)
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
        xi.test.world:setSeed(123456)

        owner = xi.test.world:spawnPlayer({ name = 'Twills', zone = xi.zone.WEST_RONFAURE, job = xi.job.RDM, level = 99 })
        owner:setGMLevel(5)
        owner:setVisibleGMLevel(0)
        owner:setCharVar('MochiriiTrustAllianceAccess', 1)
        assert(owner.actions:prepareSoloTrustParty())
        assert(owner:canUseTwillsTrustGameplay())
        owner:setUnkillable(true)
        for _, spell in ipairs({ xi.magic.spell.CURE, xi.magic.spell.DIA, xi.magic.spell.PARALYZE, xi.magic.spell.STONE }) do
            owner:addSpell(spell)
        end

        val = owner:spawnTrust(xi.magic.spell.VALAINERAL)
        iroha = owner:spawnTrust(xi.magic.spell.IROHA_II)
        assert(val and iroha and #owner:getPartyWithTrusts() == 3)
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        for index, trust in ipairs({ val, iroha }) do
            trust:removeAllGambits()
            trust:setAutoAttackEnabled(false)
            trust:setMobAbilityEnabled(false)
            trust:setPos(x + index * 0.5, y, z)
        end

        targets = {}
    end)

    after_each(function()
        for _, id in ipairs(targets or {}) do
            if GetEntityByID(id, nil, true) then
                DespawnMob(id)
            end
        end

        for _ = 1, 10 do
            xi.test.world:tick()
        end

        for _, id in ipairs(targets or {}) do
            assert(not GetEntityByID(id, nil, true), 'retire the exact synthetic attacker')
        end
    end)

    it('focuses on completed spells and switches without an owner melee swing', function()
        local first = fixtureMob('Ordinary_Trust_First', 0)
        local second = fixtureMob('Ordinary_Trust_Second', 2)
        local hp = owner:getMaxHP() - 100
        owner:setHP(hp)
        playerSpell(owner, xi.magic.spell.CURE)
        assert(owner:getHP() > hp, 'the friendly spell must actually resolve')
        assert(not val:isEngaged() and not iroha:isEngaged(), 'a friendly completion cannot pull')

        playerSpell(first, xi.magic.spell.PARALYZE)
        assert(not owner:isEngaged() and onTarget(val, first) and onTarget(iroha, first))

        assert(iroha:getMP() >= GetSpell(xi.magic.spell.IMPACT):getMPCost())
        for _, spell in ipairs({ xi.magic.spell.DIAGA_II, xi.magic.spell.DISPELGA, xi.magic.spell.IMPACT }) do
            assert(not owner.actions:hasTrustSpell(iroha, spell), string.format('spell %d is outside the job catalog', spell))
            assert(not owner.actions:useTrustSpell(iroha, first, spell), string.format('spell %d fails native admission', spell))
        end

        playerSpell(second, xi.magic.spell.DIA)
        assert(not owner:isEngaged() and onTarget(val, second) and onTarget(iroha, second))
    end)

    it('keeps focus and Sleep after a no-effect Cure on an opposing non-undead target', function()
        local first = fixtureMob('Ordinary_Cure_Focus', 0)
        local second = fixtureMob('Ordinary_Cure_No_Effect', 2)
        assert(not second:isUndead() and owner:getAllegiance() ~= second:getAllegiance())
        playerSpell(first, xi.magic.spell.PARALYZE)
        assert(onTarget(val, first) and onTarget(iroha, first))
        assert(second:addStatusEffect(xi.effect.SLEEP_I, { power = 1, duration = 60, origin = owner }))
        local hp = second:getHP()
        playerSpell(second, xi.magic.spell.CURE)
        assert(second:getHP() == hp and second:hasStatusEffect(xi.effect.SLEEP_I))
        assert(onTarget(val, first) and onTarget(iroha, first))
        playerSpell(second, xi.magic.spell.PARALYZE)
        assert(not onTarget(val, second) and not onTarget(iroha, second), 'Sleep remains protected')
    end)

    it('follows completed melee and spell actions without following stale melee intent', function()
        local first = fixtureMob('Ordinary_Trust_Melee', 0)
        local second = fixtureMob('Ordinary_Trust_Spell', 2)
        owner.actions:engage(first)
        for _ = 1, 8 do
            xi.test.world:skipTime(2)
            if onTarget(val, first) and onTarget(iroha, first) then
                break
            end
        end

        assert(onTarget(val, first) and onTarget(iroha, first), 'a resolved melee round selects its recipient')
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        owner:setPos(first:getXPos(), y, first:getZPos() - 8)
        owner:lookAt(second:getXPos(), second:getYPos(), second:getZPos())
        playerSpell(second, xi.magic.spell.DIA)
        assert(owner:isEngaged() and owner:getTarget():getID() == first:getID())
        assert(onTarget(val, second) and onTarget(iroha, second), 'old melee target cannot beat a later spell')

        playerSpell(first, xi.magic.spell.FIRE_VI, true)
        assert(onTarget(val, second) and onTarget(iroha, second), 'a rejected spell cannot change focus')

        owner:setPos(x, y, z)
        owner:lookAt(first:getXPos(), first:getYPos(), first:getZPos())
        for _ = 1, 8 do
            xi.test.world:skipTime(2)
            if onTarget(val, first) and onTarget(iroha, first) then
                break
            end
        end

        assert(onTarget(val, first) and onTarget(iroha, first), 'the next resolved melee round becomes latest')
    end)

    it('uses the focused enemy enmity for both roles despite the retained owner melee target', function()
        local first = fixtureMob('Ordinary_Trust_Role_Melee', 0)
        local second = fixtureMob('Ordinary_Trust_Role_Spell', 2)
        owner.actions:engage(first)
        for _ = 1, 8 do
            xi.test.world:skipTime(2)
            if onTarget(val, first) and onTarget(iroha, first) then
                break
            end
        end

        assert(onTarget(val, first) and onTarget(iroha, first))
        owner:setPos(first:getXPos(), owner:getYPos(), first:getZPos() - 8)
        owner:lookAt(second:getXPos(), second:getYPos(), second:getZPos())
        playerSpell(second, xi.magic.spell.DIA)
        assert(owner:isEngaged() and owner:getTarget():getID() == first:getID())
        assert(onTarget(val, second) and onTarget(iroha, second))

        setHighestEnmity(first, iroha)
        setHighestEnmity(second, val)
        expectRoleStances(xi.jobAbility.DEFENDER, xi.effect.DEFENDER)
        assert(owner:isEngaged() and owner:getTarget():getID() == first:getID())
        assert(onTarget(val, second) and onTarget(iroha, second))
    end)

    it('uses known focused enemy enmity after a spell pull with no owner battle target', function()
        local mob = fixtureMob('Ordinary_Trust_Role_Idle', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(not owner:isEngaged() and not owner:getTarget())
        assert(onTarget(val, mob) and onTarget(iroha, mob))

        setHighestEnmity(mob, owner)
        expectRoleStances(xi.jobAbility.AGGRESSOR, xi.effect.AGGRESSOR)
        assert(not owner:isEngaged() and not owner:getTarget())
        assert(onTarget(val, mob) and onTarget(iroha, mob))
    end)

    it('assists a Trust hostile action and preserves the owner focus after a later Trust action', function()
        xi.test.world:setSetting('main.ENABLE_TRUST_DEFENSIVE_MODE', false)
        local first = fixtureMob('Ordinary_Trust_Party_Provoke', 0)
        local second = fixtureMob('Ordinary_Trust_Owner_Paralyze', 2)

        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.DEFENDER))
        xi.test.world:skipTime(4)
        assert(val:hasStatusEffect(xi.effect.DEFENDER))
        assert(not val:isEngaged() and not iroha:isEngaged(), 'a friendly ability cannot pull')

        local provoked = false
        val:addListener('ABILITY_USE', 'ORDINARY_TRUST_PARTY_PROVOKE', function(actor, target, ability)
            provoked = actor:getID() == val:getID() and target and target:getID() == first:getID() and ability:getID() == xi.jobAbility.PROVOKE
        end)

        assert(owner.actions:useTrustAbility(val, first, xi.jobAbility.PROVOKE))
        xi.test.world:skipTime(5)
        val:removeListener('ORDINARY_TRUST_PARTY_PROVOKE')
        assert(provoked and first:getVE(val) > 0 and not owner:isEngaged())
        -- Controllers consume the completed ability on a subsequent world tick.
        xi.test.world:skipTime(1)
        assert(onTarget(val, first) and onTarget(iroha, first), 'the other Trust assists a resolved hostile ability')

        playerSpell(second, xi.magic.spell.PARALYZE)
        assert(onTarget(val, second) and onTarget(iroha, second))
        assert(owner.actions:useTrustAbility(val, first, xi.jobAbility.TOMAHAWK))
        xi.test.world:skipTime(5)
        assert(first:hasStatusEffect(xi.effect.TOMAHAWK), 'the later hostile action must resolve on the old target')
        assert(onTarget(val, second) and onTarget(iroha, second), 'the owner focus remains authoritative')
    end)

    it('does not assist a Trust hostile action when shared targeting is disabled', function()
        xi.test.world:setSetting('main.ENABLE_TRUST_SHARED_TARGETING', false)
        local mob = fixtureMob('Ordinary_Trust_Party_Sharing_Disabled', 0)
        local provoked = false
        val:addListener('ABILITY_USE', 'ORDINARY_TRUST_DISABLED_PROVOKE', function(_, target, ability)
            provoked = target and target:getID() == mob:getID() and ability:getID() == xi.jobAbility.PROVOKE
        end)

        assert(owner.actions:useTrustAbility(val, mob, xi.jobAbility.PROVOKE))
        xi.test.world:skipTime(5)
        val:removeListener('ORDINARY_TRUST_DISABLED_PROVOKE')
        assert(provoked and mob:getVE(val) > 0 and not owner:isEngaged())
        xi.test.world:skipTime(1)
        assert(not val:isEngaged() and not iroha:isEngaged())
    end)

    it('retaliates when a mob lands a native attack on Iroha with Twills idle', function()
        local mob = fixtureMob('Ordinary_Trust_Attacker', 1)
        local startingHp = iroha:getHP()
        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)
        mob:setDamage(20, xi.slot.MAIN)
        mob:setAutoAttackEnabled(true)
        mob:addBaseEnmity(iroha)
        mob:setCE(iroha, 10000)
        mob:updateEnmity(iroha)
        for _ = 1, 6 do
            xi.test.world:skipTime(2)
        end

        assert(iroha:getHP() < startingHp, 'a real mob swing must reach the Trust')
        assert(not owner:isEngaged() and onTarget(val, mob) and onTarget(iroha, mob))
    end)

    it('defends living Trusts against native attacks before and during the owner Raise prompt', function()
        local previousFocus = fixtureMob('Ordinary_KO_Previous_Focus', -3)
        local attacker = fixtureMob('Ordinary_KO_Native_Attacker', 1)
        previousFocus:setAggressive(false)
        attacker:setAggressive(false)
        playerSpell(previousFocus, xi.magic.spell.PARALYZE)
        assert(onTarget(val, previousFocus) and onTarget(iroha, previousFocus))

        local valId, irohaId = val:getID(), iroha:getID()
        local attackerId = attacker:getID()
        local previousFocusId = previousFocus:getID()
        local function nativeMeleeDamage(actorId, recipientId)
            local damage = 0
            for _, packet in ipairs(owner.packets:actionPackets()) do
                if
                    packet.m_uID == actorId and
                    packet.cmd_no == xi.action.category.BASIC_ATTACK
                then
                    for _, target in ipairs(packet.target) do
                        if target.m_uID == recipientId then
                            for _, result in ipairs(target.result) do
                                damage = damage + result.value
                            end
                        end
                    end
                end
            end

            return damage
        end

        local function raisePromptDelivered()
            for _, packet in ipairs(owner.packets:getIncoming()) do
                -- GP_SERV_COMMAND_RES type 1 is Raise, distinct from homepoint and Tractor.
                if
                    packet.type == 0x0F9 and
                    packet.data[10] == 1 and
                    packet.data[11] == 0
                then
                    return true
                end
            end

            return false
        end

        local function advanceUntil(predicate, seconds)
            for _ = 1, seconds do
                xi.test.world:skipTime(1)
                if predicate() then
                    return true
                end
            end

            return false
        end

        -- Leave Iroha to offer the native Raise while Valaineral defends the party.
        val:setMP(0)
        owner:setUnkillable(false)
        owner.packets:clear()
        owner:die({ expLoss = false })
        xi.test.world:tickEntity(owner)
        assert(owner:isDead() and #owner:getPartyWithTrusts() == 3)
        assert(not val:isEngaged() and not iroha:isEngaged())
        xi.test.world:skipTime(1)
        assert(not val:isEngaged() and not iroha:isEngaged(), 'the stale pre-KO owner focus cannot start a fight')

        local valHp = val:getHP()
        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)
        attacker:setDamage(20, xi.slot.MAIN)
        attacker:setAutoAttackEnabled(true)
        attacker:addBaseEnmity(val)
        attacker:setCE(val, 10000)
        attacker:updateEnmity(val)
        val:setAutoAttackEnabled(true)
        iroha:setAutoAttackEnabled(true)

        local function valDefended()
            return nativeMeleeDamage(valId, attackerId) > 0
        end

        assert(advanceUntil(valDefended, 15), 'Valaineral must land a native defensive hit')
        assert(nativeMeleeDamage(attackerId, valId) > 0 and val:getHP() < valHp, 'the real attacker must damage the living Trust')
        assert(not raisePromptDelivered(), 'defense must begin before the delayed Raise prompt')
        assert(nativeMeleeDamage(valId, previousFocusId) == 0 and nativeMeleeDamage(irohaId, previousFocusId) == 0)

        assert(advanceUntil(raisePromptDelivered, 40), 'the native Raise prompt must reach the owner')
        assert(owner:isDead() and owner:hasRaiseTractorMenu(), 'the player still chooses when to accept')
        owner.packets:clear()
        local function bothDefended()
            return
                nativeMeleeDamage(valId, attackerId) > 0 and
                nativeMeleeDamage(irohaId, attackerId) > 0 and
                nativeMeleeDamage(attackerId, valId) > 0
        end

        assert(advanceUntil(bothDefended, 15), 'both retained Trusts must land native attacks while Raise remains pending')
        assert(owner:isDead() and owner:hasRaiseTractorMenu())
        assert(onTarget(val, attacker) and onTarget(iroha, attacker))
        assert(nativeMeleeDamage(valId, previousFocusId) == 0 and nativeMeleeDamage(irohaId, previousFocusId) == 0)

        xi.test.world:setSetting('main.ENABLE_TRUST_DEFENSIVE_MODE', false)
        owner.packets:clear()
        xi.test.world:skipTime(2)
        xi.test.world:skipTime(2)
        assert(not val:isEngaged() and not iroha:isEngaged(), 'revoking defensive mode must stop KO combat')
        assert(nativeMeleeDamage(valId, attackerId) == 0 and nativeMeleeDamage(irohaId, attackerId) == 0)
        assert(owner:isDead() and owner:hasRaiseTractorMenu(), 'revoking defense must preserve the manual Raise offer')

        owner.actions:acceptRaise()
        xi.test.world:skipTime(3)
        xi.test.world:skipTime(3)
        assert(owner:isAlive() and #owner:getPartyWithTrusts() == 3)
        assert(val:getID() == valId and iroha:getID() == irohaId)
    end)

    local function collateralAttack(exclusiveClaim)
        local mob = fixtureMob('Ordinary_Trust_Collateral', 0)
        local outsider = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        outsider:setUnkillable(true)
        outsider:setPos(mob:getXPos(), mob:getYPos(), mob:getZPos() - 1)
        mob:setAggressive(false)
        mob:setMobMod(xi.mobMod.AOE_HIT_ALL, 1)
        if exclusiveClaim then
            mob:updateClaim(outsider)
            assert(outsider:hasClaim(mob) and not owner:hasClaim(mob))
        end

        stub('xi.mobskills.mobPhysicalMove',
            {
                damage     = 100,
                hitsLanded = 3,
                isCritical = false,
            })

        local hp = owner:getHP()
        local nidhoggSpikeFlail = 1040
        mob:setTP(3000)
        mob:useMobAbility(nidhoggSpikeFlail, outsider, 0)
        xi.test.world:tickEntity(mob)
        assert(owner:getHP() == hp - 100, 'the native AoE must hit Twills as a secondary recipient')
        assert(outsider:hasClaim(mob) == exclusiveClaim and not owner:hasClaim(mob), 'the forced result must preserve claim')
        local partyIds = { [owner:getID()] = true, [val:getID()] = true, [iroha:getID()] = true }
        for _, entry in ipairs(mob:getEnmityList()) do
            assert(not partyIds[entry.entity:getID()], 'no trio member may have an attacker enmity entry')
        end

        xi.test.world:skipTime(1)
        assert(not owner:isEngaged())
        return mob
    end

    it('retaliates against a recent claimable collateral attack without enmity', function()
        local mob = collateralAttack(false)
        assert(onTarget(val, mob) and onTarget(iroha, mob))
        xi.test.world:skipTime(4)
        assert(not val:isEngaged() and not iroha:isEngaged(), 'the unrenewed collateral fallback expires')
    end)

    it('does not retaliate against a collateral attacker under another party claim', function()
        local mob = collateralAttack(true)
        assert(not onTarget(val, mob) and not onTarget(iroha, mob))
    end)

    it('rejects a queued hostile effect when its target is put to sleep', function()
        local mob = fixtureMob('Ordinary_Trust_Queued', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(val, mob))
        local targetId = mob:getID()
        local spellId = xi.magic.spell.HOLY_II
        local started = false
        local completed = false
        local retired = false
        val:addListener('MAGIC_START', 'ORDINARY_TRUST_QUEUED_START', function(_, target, spell)
            started = target:getID() == targetId and spell:getID() == spellId
        end)

        val:addListener('MAGIC_USE', 'ORDINARY_TRUST_QUEUED_FINISH', function(_, target, spell)
            completed = target:getID() == targetId and spell:getID() == spellId
        end)

        val:addListener('MAGIC_STATE_EXIT', 'ORDINARY_TRUST_QUEUED_EXIT', function(_, spell)
            retired = spell:getID() == spellId
        end)

        local startingHp = mob:getHP()
        local startingMp = val:getMP()
        assert(owner.actions:useTrustSpell(val, mob, spellId))
        assert(started, 'Holy II must enter the native cast state before Sleep is applied')
        assert(mob:addStatusEffect(xi.effect.SLEEP_I, { power = 1, duration = 60, origin = owner }))
        xi.test.world:skipTime(8)
        xi.test.world:tickEntity(val)
        val:removeListener('ORDINARY_TRUST_QUEUED_START')
        val:removeListener('ORDINARY_TRUST_QUEUED_FINISH')
        val:removeListener('ORDINARY_TRUST_QUEUED_EXIT')

        assert(retired, 'the exact queued cast must leave its native state')
        assert(not completed and val:getMP() == startingMp, 'protected Sleep cancels the cast before completion or MP cost')
        assert(mob:getHP() == startingHp and mob:hasStatusEffect(xi.effect.SLEEP_I))
        assert(not owner.actions:useTrustSpell(val, mob, xi.magic.spell.FLASH), 'protected Sleep also blocks admission')
    end)

    it('keeps a sleeping collateral target out of Uriel Blade', function()
        local primary = fixtureMob('Ordinary_Trust_Aoe_Primary', 0)
        local sleeping = fixtureMob('Ordinary_Trust_Aoe_Collateral', 2)
        local awake = fixtureMob('Ordinary_Trust_Aoe_Awake', 2)
        for _, mob in ipairs({ primary, sleeping, awake }) do
            mob:setMobMod(xi.mobMod.NO_REST, 1)
        end

        owner:addSpell(xi.magic.spell.BLIND)
        owner:addSpell(xi.magic.spell.SLOW)
        playerSpell(sleeping, xi.magic.spell.PARALYZE)
        assert(sleeping:addStatusEffect(xi.effect.SLEEP_I, { power = 1, duration = 60, origin = owner }))
        playerSpell(awake, xi.magic.spell.BLIND)
        playerSpell(primary, xi.magic.spell.SLOW)
        assert(onTarget(val, primary))

        local actorId = val:getID()
        local primaryId = primary:getID()
        local awakeId = awake:getID()
        local sleepingId = sleeping:getID()
        local recipients = {}
        val:addListener('WEAPONSKILL_USE', 'ORDINARY_TRUST_URIEL_RECIPIENT', function(actor, recipient, skill, spentTp, _, amount)
            if
                actor:getID() == actorId and
                skill:getID() == xi.mobSkill.URIEL_BLADE_1 and
                spentTp == 3000
            then
                recipients[recipient:getID()] = { amount = amount, hp = recipient:getHP() }
            end
        end)

        local primaryHp = primary:getHP()
        local awakeHp = awake:getHP()
        local sleepingHp = sleeping:getHP()
        -- Exercise recipient selection and real damage without a random one-hit miss.
        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        owner.packets:clear()
        val:setMobAbilityEnabled(true)
        val:setTP(3000)
        val:addGambit(ai.t.TARGET, { ai.c.ALWAYS, 0 }, { ai.r.MS, ai.s.SPECIFIC, xi.mobSkill.URIEL_BLADE_1 })
        for _ = 1, 6 do
            xi.test.world:skipTime(2)
            if recipients[primaryId] then
                break
            end
        end

        val:removeListener('ORDINARY_TRUST_URIEL_RECIPIENT')
        val:removeAllGambits()
        local primaryHit = assert(recipients[primaryId], 'the selected focus must be a native recipient')
        local awakeHit = assert(recipients[awakeId], 'the awake collateral must be a native recipient')
        assert(primaryHit.amount > 0 and primaryHit.hp == primaryHp - primaryHit.amount and primary:getHP() == primaryHit.hp,
            string.format('primary script result=%d HP=%d/%d/%d', primaryHit.amount, primaryHp, primaryHit.hp, primary:getHP()))
        assert(awakeHit.amount > 0 and awakeHit.hp == awakeHp - awakeHit.amount and awake:getHP() == awakeHit.hp,
            string.format('awake script result=%d HP=%d/%d/%d', awakeHit.amount, awakeHp, awakeHit.hp, awake:getHP()))
        assert(not recipients[sleepingId] and sleeping:getHP() == sleepingHp and sleeping:hasStatusEffect(xi.effect.SLEEP_I),
            'the protected sleeper cannot be a recipient, take damage, or lose Sleep')

        local packetRecipients = {}
        local finishCount = 0
        for _, packet in ipairs(owner.packets:actionPackets()) do
            if
                packet.m_uID == actorId and
                packet.cmd_no == xi.action.category.WEAPONSKILL_FINISH and
                packet.cmd_arg == xi.mobSkill.URIEL_BLADE_1
            then
                finishCount = finishCount + 1
                for _, target in ipairs(packet.target) do
                    assert(#target.result == 1 and not packetRecipients[target.m_uID])
                    packetRecipients[target.m_uID] = target.result[1].value
                end
            end
        end

        assert(finishCount == 1, 'exactly one native Uriel finish packet')
        assert(packetRecipients[primaryId] == primaryHit.amount and packetRecipients[awakeId] == awakeHit.amount,
            'native packet damage must match the resolved primary and awake collateral amounts')
        assert(not packetRecipients[sleepingId], 'the protected sleeper cannot appear in the native finish packet')
    end)

    it('releases only the current Sleep application after a resisted damaging spell', function()
        local mob = fixtureMob('Ordinary_Trust_Sleep', 0)
        assert(mob:addStatusEffect(xi.effect.SLEEP_I, { power = 1, duration = 60, origin = owner }))
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(not val:isEngaged(), 'a non-damaging enfeeble cannot release Sleep')

        stub('xi.spells.damage.useDamageSpell', function(_, _, spell)
            spell:setMsg(xi.msg.basic.MAGIC_RESIST)
            return 0
        end)

        playerSpell(mob, xi.magic.spell.STONE)
        assert(mob:hasStatusEffect(xi.effect.SLEEP_I), 'the resisted owner attack cannot remove native Sleep')
        assert(onTarget(val, mob) and onTarget(iroha, mob), 'both Trusts may engage after a completed damaging attempt')

        mob:delStatusEffect(xi.effect.SLEEP_I)
        assert(mob:addStatusEffect(xi.effect.SLEEP_I, { power = 1, duration = 60, origin = owner }))
        assert(not owner.actions:useTrustSpell(val, mob, xi.magic.spell.FLASH), 'a fresh application must be protected')
    end)

    it('lets Iroha recover Valaineral through native Arise during an ongoing fight', function()
        local mob = fixtureMob('Ordinary_Trust_Recovery', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(val, mob) and onTarget(iroha, mob))
        local id = val:getID()
        local index = val:getTargID()
        local started
        local finished
        iroha:addListener('MAGIC_START', 'IROHA_ARISE_START', function(caster, target, spell)
            if spell:getID() == xi.magic.spell.ARISE then
                started = { target = target:getID(), engaged = caster:isEngaged(), mp = caster:getMP() }
            end
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_ARISE_USE', function(caster, target, spell)
            if spell:getID() == xi.magic.spell.ARISE then
                finished = { target = target:getID(), mp = caster:getMP() }
            end
        end)

        val:setHP(0)
        xi.test.world:tickEntity(val)
        assert(val:isDead() and val:canReceiveTrustRaise())
        assert(#owner:getPartyWithTrusts() == 3)
        for _ = 1, 38 do
            xi.test.world:skipTime(1)
            if not val:isDead() then
                break
            end
        end

        assert(started and started.engaged and started.target == id)
        assert(finished and finished.target == id and finished.mp < started.mp)
        assert(not val:isDead() and val:getID() == id and val:getTargID() == index)
        assert(val:getStatusEffect(xi.effect.WEAKNESS):getDuration() == 180000)
        assert(val:getStatusEffect(xi.effect.RERAISE):getPower() == 3)
        assert(#owner:getPartyWithTrusts() == 3)
    end)

    it('uses Rise from Ashes on sleeping party members and restores MP independently of HP', function()
        local mob = fixtureMob('Ordinary_Trust_Rise', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob))
        local outsider = xi.test.world:spawnPlayer({ name = 'RiseOutside', zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        local x, y, z = iroha:getXPos(), iroha:getYPos(), iroha:getZPos()
        owner:setPos(x, y, z)
        val:setPos(x + 1, y, z)
        outsider:setPos(x + 2, y, z)
        for _, member in ipairs({ owner, val, outsider }) do
            member:setHP(math.floor(member:getMaxHP() / 2))
            assert(member:addStatusEffect(xi.effect.SLEEP_I, { power = 1, duration = 60, origin = mob }))
        end

        owner:setHP(owner:getMaxHP())
        for _, entry in ipairs({ { owner, 1400, 100 }, { val, 250, 249 }, { outsider, 800, 50 }, { iroha, 0, 0 } }) do
            entry[1]:setMod(xi.mod.REFRESH, 0)
            entry[1]:setMaxMP(entry[2])
            entry[1]:setMP(entry[3])
        end

        local expectedOwnerMp = math.min(owner:getMaxMP(), 100 + math.floor(owner:getMaxHP() / 4))
        local valHp = val:getHP()
        local outsiderHp = outsider:getHP()
        iroha:setMobAbilityEnabled(true)
        iroha:setTP(1000)
        iroha:addGambit(ai.t.SELF, { { ai.c.IROHA_RECOVERY, 0 }, { ai.c.TP_GTE, 1000 } }, { ai.r.MS, ai.s.SPECIFIC, 3738 })
        for _ = 1, 10 do
            xi.test.world:skipTime(1)
            if not owner:hasStatusEffect(xi.effect.SLEEP_I) then
                break
            end
        end

        assert(iroha:getTP() == 0)
        assert(owner:getHP() == owner:getMaxHP() and not owner:hasStatusEffect(xi.effect.SLEEP_I))
        assert(owner:getMP() == expectedOwnerMp)
        assert(val:getHP() > valHp and not val:hasStatusEffect(xi.effect.SLEEP_I))
        assert(val:getMP() == val:getMaxMP() and iroha:getMP() == 0)
        assert(outsider:getHP() == outsiderHp and outsider:hasStatusEffect(xi.effect.SLEEP_I) and outsider:getMP() == 50)
    end)

    local function assertIrohaEmergencyCure(config)
        local mob = fixtureMob('Ordinary_Iroha_Emergency', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())

        xi.test.world:setSetting('main.CURE_POWER', 1)
        xi.test.world:setSetting('main.USE_OLD_CURE_FORMULA', false)
        local maxMP = config.maxMP or 3000
        iroha:setMaxMP(maxMP)
        iroha:setMP(config.mp or maxMP)
        iroha:setMod(xi.mod.NO_SPELL_MP_DEPLETION, 0)
        if config.mpCostReduction then
            iroha:setMod(xi.mod.MP_COST_REDUCTION, config.mpCostReduction)
            iroha:setMod(xi.mod.CONSERVE_MP, 0)
        end

        owner:setMaxHP(config.maxHP)
        owner:setHP(1)
        assert(iroha:getMaxMP() == maxMP and owner:getMaxHP() == config.maxHP)
        assert(iroha:getMP() == (config.mp or maxMP) and owner:getHP() == 1)
        assert(iroha:getMPP() == (config.mp and 79 or 100))
        if config.mpCostReduction then
            assert(iroha:getMP() < GetSpell(config.expected):getMPCost())
        else
            assert(iroha:getMP() >= GetSpell(xi.magic.spell.CURE_VI):getMPCost())
        end

        assert(not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.CURE_V))
        assert(not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.CURE_VI))
        for _, spell in ipairs(config.recasts or {}) do
            iroha:addRecast(xi.recast.MAGIC, spell, 60)
            assert(iroha:hasRecast(xi.recast.MAGIC, spell))
        end

        local start
        local finish
        iroha:addListener('MAGIC_START', 'IROHA_EMERGENCY_START', function(caster, target, spell)
            if target:getID() == owner:getID() and not start then
                start = { spell = spell:getID(), mp = caster:getMP(), engaged = caster:isEngaged() }
            end
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_EMERGENCY_USE', function(caster, target, spell)
            if target:getID() == owner:getID() and not finish then
                finish = { spell = spell:getID(), cost = spell:getMPCost(), mp = caster:getMP() }
            end
        end)

        -- Reapply the real production spawn gambits removed by shared setup.
        -- This fixture still disables melee and mob skills, leaving the WHM
        -- choice in the actual ongoing native Trust combat path.
        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 12 do
            xi.test.world:skipTime(1)
            if finish then
                break
            end
        end

        iroha:removeListener('IROHA_EMERGENCY_START')
        iroha:removeListener('IROHA_EMERGENCY_USE')
        assert(start and start.engaged and start.spell == config.expected)
        assert(finish and finish.spell == config.expected)
        assert(iroha:hasRecast(xi.recast.MAGIC, config.expected))
        local paid = config.expectedDebit or finish.cost
        assert(finish.mp == start.mp - paid)
        if config.expected == xi.magic.spell.FULL_CURE then
            assert(finish.cost == start.mp and finish.mp == 0)
        else
            assert(paid < start.mp and finish.mp > 0)
        end

        assert(owner:getHP() > 1)
        if config.sufficient then
            assert(owner:getHP() >= math.ceil(owner:getMaxHP() * 0.30))
        end
    end

    it('selects sufficient emergency Full Cure over legal but insufficient cheaper cures', function()
        assertIrohaEmergencyCure({
            maxHP = 6000,
            expected = xi.magic.spell.FULL_CURE,
            sufficient = true,
        })
    end)

    it('chooses a cheaper sufficient cure over a ready Full Cure and Cure VI', function()
        assertIrohaEmergencyCure({
            maxHP = 1350,
            expected = xi.magic.spell.CURE_V,
            sufficient = true,
            recasts = { xi.magic.spell.CURE, xi.magic.spell.CURE_II, xi.magic.spell.CURE_III, xi.magic.spell.CURE_IV },
        })
    end)

    it('uses an ordinary cure made affordable by native MP cost reduction', function()
        assertIrohaEmergencyCure({
            maxHP = 1350,
            maxMP = 100,
            mpCostReduction = 50,
            expected = xi.magic.spell.CURE_V,
            expectedDebit = 67,
            sufficient = true,
            recasts = { xi.magic.spell.CURE, xi.magic.spell.CURE_II, xi.magic.spell.CURE_III, xi.magic.spell.CURE_IV },
        })
    end)

    it('preserves the Full Cure reserve MP gate during combat', function()
        assertIrohaEmergencyCure({
            maxHP = 6000,
            mp = 2370,
            expected = xi.magic.spell.CURE_VI,
        })
    end)

    it('preserves Full Cure native recast and falls through to a legal ordinary cure', function()
        assertIrohaEmergencyCure({
            maxHP = 6000,
            expected = xi.magic.spell.CURE_VI,
            recasts = { xi.magic.spell.FULL_CURE },
        })
    end)

    local function assertIrohaOrdinaryStatusSpell(ailment, expectedSpell)
        local mob = fixtureMob('Ordinary_Iroha_Status_Spell', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())

        for _, member in ipairs({ owner, val, iroha }) do
            assert(member:getHPP() == 100 and not member:hasStatusEffect(ailment))
        end

        assert(owner:addStatusEffect(ailment, { power = 1, duration = 60, origin = mob }))
        assert(owner:hasStatusEffect(ailment) and owner:getHPP() >= 90)
        if ailment == xi.effect.DOOM then
            -- Make the native Doom-removal roll deterministic. Selection still uses the ordinary gambits.
            iroha:setMod(xi.mod.ENHANCES_CURSNA, 1000)
        end

        local cost = GetSpell(expectedSpell):getMPCost()
        assert(owner.actions:hasTrustSpell(iroha, expectedSpell))
        assert(iroha:getMP() >= cost and not iroha:hasRecast(xi.recast.MAGIC, expectedSpell))

        local ownerId = owner:getID()
        local irohaId = iroha:getID()
        local start
        local finish
        local castTick = 0
        iroha:addListener('MAGIC_START', 'IROHA_STATUS_SPELL_START', function(caster, recipient, spell)
            if
                not start and
                (recipient:getID() == ownerId or spell:getID() == expectedSpell)
            then
                start =
                {
                    actor     = caster:getID(),
                    target    = recipient:getID(),
                    spell     = spell:getID(),
                    mp        = caster:getMP(),
                    engaged   = onTarget(caster, mob),
                    afflicted = recipient:hasStatusEffect(ailment),
                    caress    = caster:hasStatusEffect(xi.effect.DIVINE_CARESS_I),
                    tick      = castTick,
                }
            end
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_STATUS_SPELL_USE', function(caster, recipient, spell)
            if
                not finish and
                (recipient:getID() == ownerId or spell:getID() == expectedSpell)
            then
                finish =
                {
                    actor     = caster:getID(),
                    target    = recipient:getID(),
                    spell     = spell:getID(),
                    mp        = caster:getMP(),
                    engaged   = onTarget(caster, mob),
                    afflicted = recipient:hasStatusEffect(ailment),
                    tick      = castTick,
                }
            end
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for timer = 1, 24 do
            castTick = timer
            xi.test.world:skipTime(1)
            if finish then
                break
            end
        end

        iroha:removeListener('IROHA_STATUS_SPELL_START')
        iroha:removeListener('IROHA_STATUS_SPELL_USE')
        if not start then
            print(string.format('Iroha status spell absent: status=%d expected=%d active=%s focused=%s mp=%d',
                ailment, expectedSpell, tostring(owner:hasStatusEffect(ailment)), tostring(onTarget(iroha, mob)), iroha:getMP()))
        end

        assert(start and start.actor == irohaId and start.target == ownerId and start.spell == expectedSpell,
            'ordinary Iroha must start the exact removal spell on the afflicted owner')
        assert(finish and finish.actor == irohaId and finish.target == ownerId and finish.spell == expectedSpell,
            'ordinary Iroha must finish the exact removal spell on the same owner')
        assert(start.engaged and finish.engaged and not owner:isEngaged())
        assert(start.afflicted and not finish.afflicted and not owner:hasStatusEffect(ailment))
        assert(start.mp - finish.mp == cost and iroha:hasRecast(xi.recast.MAGIC, expectedSpell))

        if ailment == xi.effect.BLINDNESS then
            local protection = assert(owner:getStatusEffect(xi.effect.DIVINE_CARESS_II))
            assert(start.caress and protection:getSubPower() == ailment and protection:getOriginID() == irohaId)
        end

        print(string.format('Iroha status spell passed: status=%d spell=%d actor=%d target=%d start=%d finish=%d cost=%d recast=true',
            ailment, expectedSpell, start.actor, start.target, start.tick, finish.tick, cost))
    end

    it('selects ordinary Iroha Stona for Petrification', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.PETRIFICATION, xi.magic.spell.STONA)
    end)

    it('selects ordinary Iroha Silena for Silence', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.SILENCE, xi.magic.spell.SILENA)
    end)

    it('selects ordinary Iroha Viruna for Disease', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.DISEASE, xi.magic.spell.VIRUNA)
    end)

    it('selects ordinary Iroha Viruna for Plague', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.PLAGUE, xi.magic.spell.VIRUNA)
    end)

    it('selects ordinary Iroha Divine Caress then Blindna for Blindness', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.BLINDNESS, xi.magic.spell.BLINDNA)
    end)

    it('selects ordinary Iroha Erase for Strength Down', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.STR_DOWN, xi.magic.spell.ERASE)
    end)

    it('selects ordinary Iroha Cursna for Curse II', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.CURSE_II, xi.magic.spell.CURSNA)
    end)

    it('selects ordinary Iroha Cursna for Doom', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.DOOM, xi.magic.spell.CURSNA)
    end)

    it('selects ordinary Iroha Cursna for Bane', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.BANE, xi.magic.spell.CURSNA)
    end)

    it('selects ordinary Iroha Paralyna for Paralysis', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.PARALYSIS, xi.magic.spell.PARALYNA)
    end)

    it('selects ordinary Iroha Poisona for Poison', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.POISON, xi.magic.spell.POISONA)
    end)

    it('selects ordinary Iroha Cursna for Curse I', function()
        assertIrohaOrdinaryStatusSpell(xi.effect.CURSE_I, xi.magic.spell.CURSNA)
    end)

    local function ordinaryIrohaRegenSetup(percentHP, percentMP)
        local mob = fixtureMob('Ordinary_Iroha_Regen', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and onTarget(val, mob) and not owner:isEngaged())

        -- Represent ordinary active defenses and self-maintenance so only the intended gap competes.
        for _, member in ipairs({ owner, val, iroha }) do
            assert(member:getHPP() == 100 and not member:hasStatusEffect(xi.effect.REGEN))
            assert(member:addStatusEffect(xi.effect.PROTECT, { power = 175, duration = 240, origin = member }))
            assert(member:addStatusEffect(xi.effect.SHELL, { power = 125, duration = 240, origin = member }))
        end

        for _, effect in ipairs({ xi.effect.AFFLATUS_SOLACE, xi.effect.RERAISE, xi.effect.AUSPICE }) do
            assert(iroha:addStatusEffect(effect, { power = 1, duration = 240, origin = iroha }))
        end

        val:setMod(xi.mod.REGEN, 0)
        iroha:setMod(xi.mod.REFRESH, 0)
        val:setHP(math.ceil(val:getMaxHP() * percentHP / 100))
        if val:getHPP() < percentHP then
            val:setHP(val:getHP() + 1)
        end

        iroha:setMP(math.ceil(iroha:getMaxMP() * percentMP / 100))
        assert(val:getHPP() == percentHP and iroha:getMPP() == percentMP)
        assert(val:getMaxHP() - val:getHP() >= 120)
        return mob
    end

    local function expectOrdinaryIrohaRegen(mob, expected, basePower, baseDuration)
        local start
        local finish
        local irohaId = iroha:getID()
        local valId = val:getID()
        local cost = GetSpell(expected):getMPCost()
        assert(owner.actions:hasTrustSpell(iroha, expected))
        assert(iroha:getMP() >= cost and not iroha:hasRecast(xi.recast.MAGIC, expected))

        iroha:addListener('MAGIC_START', 'IROHA_REGEN_START', function(caster, recipient, spell)
            if not start and (recipient:getID() == valId or spell:getID() == expected) then
                start =
                {
                    actor = caster:getID(),
                    target = recipient:getID(),
                    spell = spell:getID(),
                    mp = caster:getMP(),
                    mpp = caster:getMPP(),
                    engaged = onTarget(caster, mob),
                }
            end
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_REGEN_USE', function(caster, recipient, spell)
            if not finish and (recipient:getID() == valId or spell:getID() == expected) then
                finish =
                {
                    actor = caster:getID(),
                    target = recipient:getID(),
                    spell = spell:getID(),
                    mp = caster:getMP(),
                    engaged = onTarget(caster, mob),
                }
            end
        end)

        for _ = 1, 18 do
            xi.test.world:skipTime(1)
            if finish then
                break
            end
        end

        iroha:removeListener('IROHA_REGEN_START')
        iroha:removeListener('IROHA_REGEN_USE')
        assert(start and start.actor == irohaId and start.target == valId and start.spell == expected,
            'ordinary Iroha must select the strongest available Regen for the wounded tank')
        assert(finish and finish.actor == irohaId and finish.target == valId and finish.spell == expected)
        assert(start.engaged and finish.engaged and not owner:isEngaged())
        assert(start.mpp >= 55 and start.mp - finish.mp == cost and iroha:hasRecast(xi.recast.MAGIC, expected))

        local effect = assert(val:getStatusEffect(xi.effect.REGEN))
        local merit = iroha:getMerit(xi.merit.REGEN_EFFECT)
        local jobPoints = iroha:getJobPointLevel(xi.jp.REGEN_DURATION)
        assert(merit == 5 and jobPoints == 20)
        assert(effect:getOriginID() == irohaId and effect:getPower() == basePower + merit)
        assert(effect:getDuration() == (baseDuration + jobPoints * 3) * 1000)
        assert(not owner:hasStatusEffect(xi.effect.REGEN) and not iroha:hasStatusEffect(xi.effect.REGEN))
    end

    it('tests ordinary Iroha Regen at the legal reserve boundary', function()
        local mob = ordinaryIrohaRegenSetup(75, 55)
        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        expectOrdinaryIrohaRegen(mob, xi.magic.spell.REGEN_IV, 30, 60)

        local hp = val:getHP()
        xi.test.world:skipTime(4)
        assert(val:getHP() > hp and onTarget(iroha, mob))
    end)

    it('tests ordinary Iroha Regen fallback through genuine native recasts', function()
        local mob = ordinaryIrohaRegenSetup(75, 100)
        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        local ranks =
        {
            { xi.magic.spell.REGEN_IV,  30, 60 },
            { xi.magic.spell.REGEN_III, 20, 60 },
            { xi.magic.spell.REGEN_II,  12, 60 },
            { xi.magic.spell.REGEN,      5, 75 },
        }

        for index, rank in ipairs(ranks) do
            for higher = 1, index - 1 do
                assert(iroha:hasRecast(xi.recast.MAGIC, ranks[higher][1]))
            end

            expectOrdinaryIrohaRegen(mob, rank[1], rank[2], rank[3])
            if index < #ranks then
                -- Model a dispel while retaining every genuine spell recast.
                assert(val:delStatusEffect(xi.effect.REGEN))
                val:setHP(math.ceil(val:getMaxHP() * 0.75))
            end
        end
    end)

    it('tests ordinary Iroha Regen reserve suppression at 54 percent', function()
        local mob = ordinaryIrohaRegenSetup(75, 54)
        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 22 do
            xi.test.world:skipTime(1)
            assert(not val:hasStatusEffect(xi.effect.REGEN))
            assert(iroha:getMPP() < 55 and onTarget(iroha, mob))
        end

        assert(not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.REGEN_IV))
    end)

    it('tests ordinary Iroha Regen without overwriting a fresh allied Regen', function()
        local mob = ordinaryIrohaRegenSetup(65, 55)
        assert(val:addStatusEffect(xi.effect.REGEN, { power = 5, duration = 180, origin = owner }))
        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 22 do
            xi.test.world:skipTime(1)
            local effect = assert(val:getStatusEffect(xi.effect.REGEN))
            assert(effect:getOriginID() == owner:getID() and onTarget(iroha, mob))
        end

        assert(not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.REGEN_IV))
    end)

    local function checkIrohaAuspice(mp, alreadyActive)
        local mob = fixtureMob('Ordinary_Iroha_Auspice', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        setHighestEnmity(mob, val)

        local spellId = xi.magic.spell.AUSPICE
        local members = { owner, val, iroha }
        local subtleBlow = {}
        for _, member in ipairs(members) do
            member:setHP(member:getMaxHP())
            assert(not member:hasStatusEffect(xi.effect.AUSPICE))
            subtleBlow[member:getID()] = member:getMod(xi.mod.SUBTLE_BLOW)
        end

        iroha:setMaxMP(200)
        iroha:setMP(mp)
        iroha:setTP(1500)
        for _, mod in ipairs({ xi.mod.REFRESH, xi.mod.CONSERVE_MP, xi.mod.MP_COST_REDUCTION, xi.mod.NO_SPELL_MP_DEPLETION }) do
            iroha:setMod(mod, 0)
        end

        assert(iroha:getMaxMP() == 200 and iroha:getMPP() == mp / 2)
        assert(GetSpell(spellId):getMPCost() == 48 and mp >= 48)
        assert(not iroha:hasRecast(xi.recast.MAGIC, spellId))
        -- Keep the existing higher-priority stance and Meditate choices satisfied.
        assert(iroha:addStatusEffect(xi.effect.HASSO, { power = 1, duration = 60, origin = iroha }))
        assert(iroha:addStatusEffect(xi.effect.AFFLATUS_SOLACE, { power = 1, duration = 60, origin = iroha }))
        if alreadyActive then
            assert(iroha:addStatusEffect(xi.effect.AUSPICE, { power = 1, duration = 120, origin = owner }))
        end

        local starts = 0
        local finishes = 0
        iroha:addListener('MAGIC_START', 'ORDINARY_IROHA_AUSPICE_START', function(caster, target, spell)
            if spell:getID() == spellId then
                assert(caster:getID() == iroha:getID() and target:getID() == iroha:getID())
                assert(caster:getMP() == mp and onTarget(caster, mob))
                starts = starts + 1
            end
        end)

        iroha:addListener('MAGIC_USE', 'ORDINARY_IROHA_AUSPICE_FINISH', function(caster, target, spell)
            if spell:getID() == spellId then
                assert(caster:getID() == iroha:getID() and target:getID() == iroha:getID())
                assert(spell:getMPCost() == 48 and caster:getMP() == mp - 48)
                finishes = finishes + 1
            end
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 12 do
            xi.test.world:skipTime(1)
            if finishes > 0 then
                break
            end
        end

        iroha:removeListener('ORDINARY_IROHA_AUSPICE_START')
        iroha:removeListener('ORDINARY_IROHA_AUSPICE_FINISH')
        assert(onTarget(iroha, mob) and not owner:isEngaged())

        if mp == 110 and not alreadyActive then
            assert(starts == 1 and finishes == 1 and iroha:hasRecast(xi.recast.MAGIC, spellId))
            for _, member in ipairs(members) do
                local effect = assert(member:getStatusEffect(xi.effect.AUSPICE))
                local bonus = 10 + member:getMod(xi.mod.AUSPICE_EFFECT)
                assert(effect:getOriginID() == iroha:getID())
                assert(member:getMod(xi.mod.SUBTLE_BLOW) == subtleBlow[member:getID()] + bonus)
            end
        else
            assert(starts == 0 and finishes == 0 and iroha:getMP() == mp)
            assert(not iroha:hasRecast(xi.recast.MAGIC, spellId))
            assert(not owner:hasStatusEffect(xi.effect.AUSPICE) and not val:hasStatusEffect(xi.effect.AUSPICE))
            local existing = iroha:getStatusEffect(xi.effect.AUSPICE)
            if alreadyActive then
                assert(existing and existing:getOriginID() == owner:getID())
            else
                assert(not existing)
            end
        end
    end

    it('maintains Auspice at 55 percent MP during ordinary combat', function()
        checkIrohaAuspice(110, false)
    end)

    it('leaves affordable Auspice uncast below the support MP reserve', function()
        checkIrohaAuspice(108, false)
    end)

    it('leaves an active Auspice in place without spending MP or recast', function()
        checkIrohaAuspice(110, true)
    end)

    it('uses Rise from Ashes when three awake party members are wounded', function()
        local mob = fixtureMob('Ordinary_Trust_Rise_Distress', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob))
        local outsider = xi.test.world:spawnPlayer({ name = 'RiseDistressOutside', zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        local x, y, z = iroha:getXPos(), iroha:getYPos(), iroha:getZPos()
        owner:setPos(x, y, z)
        val:setPos(x + 1, y, z)
        outsider:setPos(x + 2, y, z)

        local party = { owner, val, iroha }
        local before = {}
        for _, member in ipairs({ owner, val, iroha, outsider }) do
            assert(member:isAlive())
            for _, effect in ipairs({ xi.effect.SLEEP_I, xi.effect.SLEEP_II, xi.effect.LULLABY, xi.effect.STONESKIN }) do
                assert(not member:hasStatusEffect(effect))
            end

            member:setMod(xi.mod.REGEN, 0)
            local maximum = member:getMaxHP()
            member:setHP(member == iroha and maximum or math.floor(maximum / 2))
            before[member:getID()] = member:getHP()
        end

        assert(#owner:getPartyWithTrusts() == 3 and iroha:getHPP() == 100)
        assert(val:addStatusEffect(xi.effect.STONESKIN, { power = 200, duration = 120, origin = owner }))
        local skinStart = assert(xi.test.world:getStatusEffectStartTime(val, xi.effect.STONESKIN))

        local skillId = 3738
        local starts = 0
        local count = 0
        local recipients = {}
        iroha:addListener('WEAPONSKILL_STATE_ENTER', 'IROHA_RISE_DISTRESS_START', function(actor, id)
            assert(actor:getID() == iroha:getID() and id == skillId and actor:getTP() == 1000 and onTarget(actor, mob))
            starts = starts + 1
        end)

        iroha:addListener('WEAPONSKILL_USE', 'IROHA_RISE_DISTRESS_RECIPIENT', function(actor, recipient, skill, tp, action, restored)
            local id = recipient:getID()
            assert(starts == 1 and actor:getID() == iroha:getID() and onTarget(actor, mob))
            assert(skill:getID() == skillId and skill:getPrimaryTargetID() == actor:getID())
            assert(action:getCategory() == xi.action.category.MOBABILITY_FINISH and skill:getMsg() == xi.msg.basic.SKILL_RECOVERS_HP)
            assert(tp == 1000 and actor:getTP() == 0 and recipients[id] == nil)
            recipients[id] = { index = recipient:getTargID(), restored = restored }
            count = count + 1
        end)

        iroha:setMobAbilityEnabled(true)
        iroha:setTP(1000)
        iroha:addGambit(ai.t.SELF, { { ai.c.IROHA_RECOVERY, 0 }, { ai.c.TP_GTE, 1000 } }, { ai.r.MS, ai.s.SPECIFIC, skillId })
        for _ = 1, 8 do
            xi.test.world:skipTime(1)
        end

        assert(starts == 0 and count == 0 and iroha:getTP() == 1000, 'two wounded party members and a wounded outsider must not qualify')
        for _, member in ipairs({ owner, val, iroha, outsider }) do
            assert(member:getHP() == before[member:getID()])
        end

        iroha:setHP(math.ceil(iroha:getMaxHP() * 0.75))
        assert(iroha:getHPP() == 75)
        before[iroha:getID()] = iroha:getHP()
        for _ = 1, 10 do
            xi.test.world:skipTime(1)
            if count > 0 then
                break
            end
        end

        iroha:removeListener('IROHA_RISE_DISTRESS_START')
        iroha:removeListener('IROHA_RISE_DISTRESS_RECIPIENT')
        assert(starts == 1 and count == 3 and iroha:getTP() == 0)
        for _, member in ipairs(party) do
            local prior = before[member:getID()]
            local maximum = member:getMaxHP()
            local expected = math.min(math.floor(maximum * 0.25), maximum - prior)
            local result = assert(recipients[member:getID()])
            assert(result.index == member:getTargID() and result.restored == expected and member:getHP() == prior + expected)
            local skin = assert(member:getStatusEffect(xi.effect.STONESKIN))
            if member == val then
                assert(skin:getPower() == 200 and skin:getDuration() == 120000 and skin:getOriginID() == owner:getID())
                assert(xi.test.world:getStatusEffectStartTime(val, xi.effect.STONESKIN) == skinStart)
            else
                assert(skin:getPower() == 500 and skin:getDuration() == 900000 and skin:getOriginID() == iroha:getID())
            end
        end

        assert(recipients[outsider:getID()] == nil and outsider:getHP() == before[outsider:getID()])
        assert(not outsider:hasStatusEffect(xi.effect.STONESKIN) and #owner:getPartyWithTrusts() == 3)
        assert(not owner:isEngaged() and onTarget(iroha, mob))
    end)

    it('reserves a recipient while a developed Trust is casting Cure or Raise', function()
        owner:setHP(1)
        assert(owner.actions:useTrustSpell(val, owner, xi.magic.spell.CURE_IV))
        assert(not owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.CURE_V))
        xi.test.world:skipTime(6)
        assert(owner:getHP() > 1)

        owner:setUnkillable(false)
        owner:die({ expLoss = false })
        xi.test.world:tickEntity(owner)
        assert(owner:isDead())
        assert(owner.actions:useTrustSpell(val, owner, xi.magic.spell.RAISE))
        assert(not owner.actions:useTrustSpell(iroha, owner, xi.magic.spell.ARISE))
    end)

    local hamanohaModifiers = { xi.mod.ACC, xi.mod.EVA, xi.mod.MACC, xi.mod.MEVA, xi.mod.STORETP }

    local function hamanohaTarget(demon)
        local mob
        if demon then
            mob = fixtureMob('Ordinary_Hamanoha_Demon', 0, 6870, 129)
            assert(mob:getEcosystem() == xi.ecosystem.DEMON, 'target fixture must be a native demon')
        else
            mob = fixtureMob('Ordinary_Hamanoha_Non_Demon', 0)
            assert(mob:getEcosystem() ~= xi.ecosystem.DEMON, 'target control must not be a demon')
        end

        mob:setAggressive(false)
        mob:setMobMod(xi.mobMod.NO_DESPAWN, 1)
        mob:setMobMod(xi.mobMod.NO_REST, 1)
        return mob
    end

    local function readHamanohaModifiers(mob)
        local values = {}
        for index, mod in ipairs(hamanohaModifiers) do
            values[index] = mob:getMod(mod)
        end

        return values
    end

    it('Hamanoha debuffs a demon with the caster job-point duration and expires cleanly', function()
        local mob = hamanohaTarget(true)
        local spellRank = iroha:getJobPointLevel(xi.jp.HAMANOHA_DURATION)
        assert(spellRank == 20 and mob:getJobPointLevel(xi.jp.HAMANOHA_DURATION) == 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob))
        local before = readHamanohaModifiers(mob)
        local abilityId = xi.jobAbility.HAMANOHA
        local recast = GetAbility(abilityId):getRecastID()
        assert(not iroha:hasRecast(xi.recast.ABILITY, recast))
        assert(owner.actions:useTrustAbility(iroha, mob, abilityId), 'native targeted ability did not start')
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(3)
        local state = assert(mob:getStatusEffect(xi.effect.HAMANOHA), 'native ability must apply its status')
        assert(state:getOriginID() == iroha:getID() and iroha:hasRecast(xi.recast.ABILITY, recast))
        local during = readHamanohaModifiers(mob)
        local duration = state:getDuration()
        print(string.format('HAMANOHA_NATIVE|duration=%d|mods=%d,%d,%d,%d,%d|rank=%d',
            duration, during[1] - before[1], during[2] - before[2], during[3] - before[3],
            during[4] - before[4], during[5] - before[5], spellRank))
        for index, delta in ipairs({ -20, -20, -20, -20, -20 }) do
            assert(during[index] == before[index] + delta, 'wrong native Hamanoha modifier delta')
        end

        assert(duration == 200000, 'native duration must use the SAM source')
        xi.test.world:skipTime(201)
        assert(not mob:hasStatusEffect(xi.effect.HAMANOHA))
        for index, mod in ipairs(hamanohaModifiers) do
            assert(mob:getMod(mod) == before[index], 'native expiration must restore each modifier')
        end
    end)

    it('Hamanoha rejects a native non-demon target without recast', function()
        local mob = hamanohaTarget(false)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob))
        local recast = GetAbility(xi.jobAbility.HAMANOHA):getRecastID()
        assert(not iroha:hasRecast(xi.recast.ABILITY, recast))
        assert(not owner.actions:useTrustAbility(iroha, mob, xi.jobAbility.HAMANOHA), 'non-demon passed native admission')
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(3)
        assert(not mob:hasStatusEffect(xi.effect.HAMANOHA) and not iroha:hasRecast(xi.recast.ABILITY, recast))
    end)

    local function expectDemonAbilitySelection(demon)
        owner:clearTrusts()
        iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        assert(iroha:isDevelopedTrust() and #owner:getPartyWithTrusts() == 2)
        iroha:setAutoAttackEnabled(false)
        iroha:setMobAbilityEnabled(false)
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        iroha:setPos(x + 0.5, y, z)
        iroha:setMP(0)

        local mob = hamanohaTarget(demon)
        local events = {}
        local mobId, irohaId = mob:getID(), iroha:getID()
        iroha:addListener('ABILITY_USE', 'IROHA_DEMON_ROLE_PROOF', function(actor, target, ability)
            local abilityId = ability:getID()
            if
                abilityId == xi.jobAbility.WARDING_CIRCLE or
                abilityId == xi.jobAbility.HAMANOHA
            then
                assert(actor:getID() == irohaId and onTarget(actor, mob))
                events[#events + 1] = { id = abilityId, target = target:getID() }
            end
        end)

        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        for _ = 1, 75 do
            xi.test.world:skipTime(1)
            assert(onTarget(iroha, mob) and not owner:isEngaged(), 'retain the exact native target')
            if #events >= 2 then
                break
            end
        end

        if demon then
            assert(#events == 2, 'ordinary Iroha must choose both demon abilities')
            assert(events[1].id == xi.jobAbility.WARDING_CIRCLE and events[1].target == irohaId)
            assert(events[2].id == xi.jobAbility.HAMANOHA and events[2].target == mobId)
            for _, member in ipairs({ iroha, owner }) do
                local state = assert(member:getStatusEffect(xi.effect.WARDING_CIRCLE))
                assert(state:getOriginID() == irohaId and state:getDuration() == 180000)
            end

            local hindered = assert(mob:getStatusEffect(xi.effect.HAMANOHA))
            assert(hindered:getOriginID() == irohaId and hindered:getDuration() == 200000)
            for _, ability in ipairs({ xi.jobAbility.WARDING_CIRCLE, xi.jobAbility.HAMANOHA }) do
                assert(iroha:hasRecast(xi.recast.ABILITY, GetAbility(ability):getRecastID()))
            end
        else
            assert(#events == 0, 'ordinary Iroha must skip demon abilities on another ecosystem')
            assert(not iroha:hasStatusEffect(xi.effect.WARDING_CIRCLE) and not mob:hasStatusEffect(xi.effect.HAMANOHA))
        end
    end

    it('Hamanoha and Warding Circle are chosen by ordinary Iroha on demons', function()
        expectDemonAbilitySelection(true)
    end)

    it('Hamanoha and Warding Circle are skipped by ordinary Iroha on non-demons', function()
        expectDemonAbilitySelection(false)
    end)

    it('Hamanoha lowers native demon damage TP gain without passive drain', function()
        xi.test.world:setSetting('map.MOB_TP_MULTIPLIER', 1)
        local mob = hamanohaTarget(true)
        for _, mod in ipairs({
            xi.mod.REGAIN, xi.mod.REGAIN_DOWN, xi.mod.STORETP, xi.mod.INHIBIT_TP,
            xi.mod.UDMGMAGIC, xi.mod.DMGMAGIC, xi.mod.DMGMAGIC_II, xi.mod.DMG, xi.mod.PHALANX,
        }) do
            mob:setMod(mod, 0)
        end

        local function stoneTP()
            local hp = mob:getHP()
            local tp = mob:getTP()
            playerSpell(mob, xi.magic.spell.STONE)
            assert(mob:getHP() < hp, 'the native magic hit must deal damage')
            return mob:getTP() - tp
        end

        local before = stoneTP()
        assert(before > 0 and onTarget(iroha, mob))
        assert(owner.actions:useTrustAbility(iroha, mob, xi.jobAbility.HAMANOHA))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(3)
        assert(mob:hasStatusEffect(xi.effect.HAMANOHA))

        mob:setTP(1000)
        xi.test.world:skipTime(12)
        local idleTP = mob:getTP()
        local during = stoneTP()
        assert(mob:hasStatusEffect(xi.effect.HAMANOHA))
        print(string.format('HAMANOHA_TP|before=%d|idle=%d|during=%d|store=%d|regain_down=%d',
            before, idleTP, during, mob:getMod(xi.mod.STORETP), mob:getMod(xi.mod.REGAIN_DOWN)))
        assert(idleTP == 1000, 'Hamanoha must not remove TP during idle ticks')
        assert(during > 0 and during < before, 'Hamanoha must reduce actual native damage TP gain')
        assert(mob:getMod(xi.mod.REGAIN_DOWN) == 0 and mob:getMod(xi.mod.INHIBIT_TP) == 0)
        assert(mob:getMod(xi.mod.STORETP) == -20)
    end)

    it('Hamanoha remains usable by a normal Samurai player on demons', function()
        local mob = hamanohaTarget(true)
        local sam = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.SAM, level = 99 })
        assert(sam:getMainJob() == xi.job.SAM and sam:getJobPointLevel(xi.jp.HAMANOHA_DURATION) == 0)
        assert(sam.entities:moveTo(mob))
        local recast = GetAbility(xi.jobAbility.HAMANOHA):getRecastID()
        local storeTP = mob:getMod(xi.mod.STORETP)
        sam.actions:useAbility(mob, xi.jobAbility.HAMANOHA)
        xi.test.world:tickEntity(sam)
        xi.test.world:skipTime(3)

        local state = assert(mob:getStatusEffect(xi.effect.HAMANOHA), 'native SAM entry must apply Hamanoha')
        assert(state:getDuration() == 180000 and state:getOriginID() == sam:getID())
        assert(sam:hasRecast(xi.recast.ABILITY, recast) and mob:getMod(xi.mod.STORETP) == storeTP - 20)
    end)

    local function checkValaineralLowTierMagic(expectedSpell, mp, undead, enlight)
        owner:clearTrusts()
        assert(#owner:getPartyWithTrusts() == 1)
        val = owner:spawnTrust(xi.magic.spell.VALAINERAL)
        assert(val and val:isDevelopedTrust() and #owner:getPartyWithTrusts() == 2)
        val:setAutoAttackEnabled(false)
        val:setMobAbilityEnabled(false)
        val:setMod(xi.mod.REFRESH, 0)
        val:setPos(owner:getXPos() + 0.5, owner:getYPos(), owner:getZPos())
        val:setMP(0)

        local mob = fixtureMob('Ordinary_Valaineral_Spell_Tiers', 0, undead and 26 or nil, undead and 55 or nil)
        assert(mob:isUndead() == undead)
        mob:setAggressive(false)
        mob:setMobMod(xi.mobMod.NO_REST, 1)
        for _, mod in ipairs({ xi.mod.UDMGMAGIC, xi.mod.DMGMAGIC, xi.mod.DMGMAGIC_II, xi.mod.DMG, xi.mod.PHALANX }) do
            mob:setMod(mod, 0)
        end

        local maintainedEffects = { xi.effect.PROTECT, xi.effect.SHELL, xi.effect.REPRISAL, xi.effect.PHALANX, xi.effect.ENMITY_BOOST }
        if not enlight then
            maintainedEffects[#maintainedEffects + 1] = xi.effect.ENLIGHT
        end

        for _, effect in ipairs(maintainedEffects) do
            assert(val:addStatusEffect(effect, { power = 1, duration = 180, origin = val }))
        end

        assert(mob:addStatusEffect(xi.effect.FLASH, { power = 1, duration = 180, origin = val }))
        assert(owner.actions:hasTrustSpell(val, xi.magic.spell.BANISH))
        assert(owner.actions:hasTrustSpell(val, xi.magic.spell.BANISH_II))
        assert(owner.actions:hasTrustSpell(val, xi.magic.spell.BANISHGA))
        assert(not owner.actions:hasTrustSpell(val, xi.magic.spell.BANISH_III))

        local casterId = val:getID()
        local target = enlight and val or mob
        local starts = {}
        local hpAtCastStart
        local completion
        val:addListener('MAGIC_START', 'VALAINERAL_ORDINARY_LOW_TIER_START', function(actor, recipient, spell)
            assert(actor:getID() == casterId)
            starts[#starts + 1] = spell:getID()
            if spell:getID() == expectedSpell then
                assert(onTarget(actor, mob) and not owner:isEngaged())
                assert(recipient:getID() == target:getID() and actor:getMP() == mp)
                hpAtCastStart = recipient:getHP()
            end
        end)

        val:addListener('MAGIC_USE', 'VALAINERAL_ORDINARY_LOW_TIER_USE', function(actor, recipient, spell, action)
            if spell:getID() == expectedSpell then
                assert(actor:getID() == casterId and recipient:getID() == target:getID())
                completion = { mp = actor:getMP(), hp = recipient:getHP(), packet = action:getParam(target:getID()) }
            end
        end)

        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(val, mob))
        val:setMP(mp)
        assert(val:getMP() == mp)
        for _ = 1, 65 do
            assert(onTarget(val, mob))
            if completion then
                break
            end

            xi.test.world:skipTime(1)
        end

        assert(not owner:isEngaged())
        if not expectedSpell then
            for _, spell in ipairs(starts) do
                assert(spell ~= xi.magic.spell.BANISH and spell ~= xi.magic.spell.BANISH_II and spell ~= xi.magic.spell.BANISHGA)
            end

            return
        end

        assert(completion, 'expected spell never completed through the ordinary gambit')
        assert(#starts == 1 and starts[1] == expectedSpell)
        assert(mp - completion.mp == GetSpell(expectedSpell):getMPCost())
        assert(val:hasRecast(xi.recast.MAGIC, expectedSpell))
        if enlight then
            local effect = val:getStatusEffect(xi.effect.ENLIGHT)
            assert(effect and effect:getPower() > 0)
        else
            assert(completion.packet > 0 and hpAtCastStart - completion.hp == completion.packet)
        end
    end

    it('chooses Banish II with ordinary Valaineral', function()
        checkValaineralLowTierMagic(xi.magic.spell.BANISH_II, 57, true, false)
    end)

    it('chooses Banish I with ordinary Valaineral', function()
        checkValaineralLowTierMagic(xi.magic.spell.BANISH, 15, true, false)
    end)

    it('chooses Enlight II with ordinary Valaineral', function()
        checkValaineralLowTierMagic(xi.magic.spell.ENLIGHT_II, 36, false, true)
    end)

    it('chooses Enlight I with ordinary Valaineral', function()
        checkValaineralLowTierMagic(xi.magic.spell.ENLIGHT, 24, false, true)
    end)

    it('keeps ordinary Valaineral Banish off non-undead', function()
        checkValaineralLowTierMagic(nil, 57, false, false)
    end)
end)
