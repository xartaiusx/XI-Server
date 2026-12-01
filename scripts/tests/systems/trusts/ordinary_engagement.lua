-----------------------------------
-- Exercise ordinary native action resolution with Twills and two owned Trusts.
-----------------------------------
describe('Ordinary Trust engagement', function()
    local owner
    local val
    local iroha
    local targets

    local function fixtureMob(name, dx)
        local mob = owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = name,
            groupId              = 5,
            groupZoneId          = 154,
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
end)
