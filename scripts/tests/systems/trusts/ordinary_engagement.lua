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

    local function checkOrdinaryIrohaHaste(mp, highest, existing, shouldCast)
        local mob = fixtureMob('Ordinary_Iroha_Haste', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        setHighestEnmity(mob, highest == 'iroha' and iroha or val)

        for _, member in ipairs({ owner, val, iroha }) do
            assert(member:getHPP() == 100 and not member:hasStatusEffect(xi.effect.HASTE))
            assert(member:addStatusEffect(xi.effect.PROTECT, { power = 175, duration = 240, origin = member }))
            assert(member:addStatusEffect(xi.effect.SHELL, { power = 125, duration = 240, origin = member }))
        end

        for _, effect in ipairs({ xi.effect.AFFLATUS_SOLACE, xi.effect.RERAISE, xi.effect.AUSPICE, xi.effect.HASSO }) do
            assert(iroha:addStatusEffect(effect, { power = 1, duration = 240, origin = iroha }))
        end

        if highest == 'iroha' then
            assert(iroha:addStatusEffect(xi.effect.SEIGAN, { power = 1, duration = 240, origin = iroha }))
            assert(iroha:addStatusEffect(xi.effect.THIRD_EYE, { power = 1, duration = 240, origin = iroha }))
        end

        assert(iroha:addStatusEffect(xi.effect.HASTE, { power = 1465, duration = 180, origin = owner, tier = 5 }))
        if existing == xi.effect.HASTE then
            assert(val:addStatusEffect(existing, { power = 2998, duration = 15, origin = owner, tier = 6 }))
        elseif existing == xi.effect.FLURRY_II then
            assert(val:addStatusEffect(existing, { power = 30, duration = 180, origin = owner, tier = 2 }))
        end

        iroha:setMaxMP(200)
        iroha:setMP(mp)
        iroha:setTP(1500)
        for _, mod in ipairs({ xi.mod.REFRESH, xi.mod.CONSERVE_MP, xi.mod.MP_COST_REDUCTION, xi.mod.NO_SPELL_MP_DEPLETION }) do
            iroha:setMod(mod, 0)
        end

        local spellId = xi.magic.spell.HASTE
        assert(owner.actions:hasTrustSpell(iroha, spellId) and not owner.actions:hasTrustSpell(iroha, xi.magic.spell.HASTE_II))
        assert(iroha:getMPP() == mp / 2 and GetSpell(spellId):getMPCost() == 40)
        local starts = 0
        local finishes = 0
        local haste = val:getMod(xi.mod.HASTE_MAGIC)
        iroha:addListener('MAGIC_START', 'ORDINARY_IROHA_HASTE_START', function(caster, recipient, spell)
            if spell:getID() == spellId then
                assert(caster:getID() == iroha:getID() and recipient:getID() == val:getID())
                assert(caster:getMP() == mp and onTarget(caster, mob))
                starts = starts + 1
            end
        end)

        iroha:addListener('MAGIC_USE', 'ORDINARY_IROHA_HASTE_FINISH', function(caster, recipient, spell)
            if spell:getID() == spellId then
                assert(caster:getID() == iroha:getID() and recipient:getID() == val:getID())
                assert(caster:getMP() == mp - 40)
                finishes = finishes + 1
            end
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 10 do
            xi.test.world:skipTime(1)
            if finishes > 0 then
                break
            end
        end

        iroha:removeListener('ORDINARY_IROHA_HASTE_START')
        iroha:removeListener('ORDINARY_IROHA_HASTE_FINISH')
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        assert(not owner:hasStatusEffect(xi.effect.HASTE), 'the caster-role owner is not a melee buff target')

        if shouldCast then
            assert(starts == 1 and finishes == 1, 'ordinary Iroha must select Haste for melee while off-tank with reserve')
            local effect = assert(val:getStatusEffect(xi.effect.HASTE))
            assert(effect:getPower() == 1465 and effect:getDuration() == 180000 and effect:getOriginID() == iroha:getID())
            assert(val:getMod(xi.mod.HASTE_MAGIC) == haste + effect:getPower())
            assert(iroha:hasRecast(xi.recast.MAGIC, spellId))
        else
            assert(starts == 0 and finishes == 0 and iroha:getMP() == mp)
            assert(not iroha:hasRecast(xi.recast.MAGIC, spellId))
            if existing then
                local effect = assert(val:getStatusEffect(existing))
                assert(effect:getOriginID() == owner:getID())
                assert(effect:getPower() == (existing == xi.effect.HASTE and 2998 or 30))
            else
                assert(not val:hasStatusEffect(xi.effect.HASTE))
            end
        end
    end

    it('chooses ordinary Iroha Haste at the off-tank melee reserve', function()
        checkOrdinaryIrohaHaste(130, 'val', nil, true)
    end)

    it('keeps ordinary Iroha Haste out of the emergency MP reserve', function()
        checkOrdinaryIrohaHaste(128, 'val', nil, false)
    end)

    it('keeps ordinary Iroha Haste off her tanking turns', function()
        checkOrdinaryIrohaHaste(130, 'iroha', nil, false)
    end)

    it('keeps ordinary Iroha Haste from replacing expiring Haste II', function()
        checkOrdinaryIrohaHaste(130, 'val', xi.effect.HASTE, false)
    end)

    it('keeps ordinary Iroha Haste from removing active Flurry', function()
        checkOrdinaryIrohaHaste(130, 'val', xi.effect.FLURRY_II, false)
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

    local function observeIrohaCasterResponse(spellId, alreadyStunned, urgentHeal, mp, addleOptions)
        local mob = fixtureMob('Ordinary_Iroha_Blade_Bash', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        if mob:hasStatusEffect(xi.effect.PARALYSIS) then
            assert(mob:delStatusEffect(xi.effect.PARALYSIS))
        end

        assert(iroha:isWeaponTwoHanded() and iroha:getWeaponSkillType(xi.slot.MAIN) == xi.skill.POLEARM)
        assert(owner.actions:hasTrustAbility(iroha, xi.jobAbility.BLADE_BASH))
        assert(not iroha:hasRecast(xi.recast.ABILITY, 137))
        assert(owner:getHPP() == 100 and val:getHPP() == 100 and iroha:getHPP() == 100)
        mob:setMaxMP(1000)
        mob:setMP(1000)
        mob:setMod(xi.mod.FASTCAST, 0)
        mob:setMod(xi.mod.QUICK_MAGIC, 0)
        mob:setMod(xi.mod.STATUSRES, 0)
        mob:setMod(xi.mod.STUNRES, 0)

        if mp then
            setHighestEnmity(mob, val)
            for _, effect in ipairs({ xi.effect.HASSO, xi.effect.AFFLATUS_SOLACE, xi.effect.RERAISE, xi.effect.AUSPICE }) do
                assert(iroha:addStatusEffect(effect, { power = 1, duration = 60, origin = iroha }))
            end

            for _, mod in ipairs({
                xi.mod.REFRESH, xi.mod.CONSERVE_MP, xi.mod.MP_COST_REDUCTION, xi.mod.NO_SPELL_MP_DEPLETION,
                xi.mod.FASTCAST, xi.mod.QUICK_MAGIC, xi.mod.INSPIRATION_FAST_CAST,
                xi.mod.HASTE_MAGIC, xi.mod.HASTE_GEAR, xi.mod.ENFEEBLING_MAGIC_RECAST, xi.mod.WHITE_MAGIC_RECAST,
            }) do
                iroha:setMod(mod, 0)
            end

            iroha:setMaxMP(200)
            iroha:setMP(mp)
            iroha:setTP(1500)
            assert(iroha:getMPP() == mp / 2 and owner.actions:hasTrustSpell(iroha, xi.magic.spell.SILENCE))
            assert(GetSpell(xi.magic.spell.SILENCE):getMPCost() == 16)
        end

        if addleOptions then
            iroha:addRecast(xi.recast.MAGIC, xi.magic.spell.SILENCE, 60)
            assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.SILENCE))
            if addleOptions.activeAddle then
                assert(mob:addStatusEffect(xi.effect.ADDLE, { power = 10, duration = 60, origin = owner }))
            end

            if addleOptions.skillchain then
                assert(mob:addStatusEffect(xi.effect.SKILLCHAIN, {
                    icon     = 0,
                    power    = xi.skillchainType.INDURATION,
                    tier     = 0,
                    duration = 30,
                    origin   = owner,
                }))
            end
        end

        -- Use native effect operations with the same full-hit resistance control as the effect fixture.
        stub('xi.combat.magicHitRate.calculateResistRate', 1)

        local observed =
        {
            starts = 0,
            finishes = 0,
            interruptions = 0,
            bashes = 0,
            silenceStarts = 0,
            silenceFinishes = 0,
            addleStarts = 0,
            addleFinishes = 0,
            decisions = {},
        }
        if spellId then
            mob:addListener('MAGIC_START', 'IROHA_BASH_ENEMY_START', function(caster, target, spell)
                if spell:getID() == spellId then
                    assert(caster:getID() == mob:getID() and target:getID() == owner:getID())
                    observed.starts = observed.starts + 1
                end
            end)

            mob:addListener('MAGIC_USE', 'IROHA_BASH_ENEMY_FINISH', function(_, _, spell)
                if spell:getID() == spellId then
                    observed.finishes = observed.finishes + 1
                end
            end)

            mob:addListener('MAGIC_INTERRUPTED', 'IROHA_BASH_ENEMY_INTERRUPT', function(_, _, spell)
                if spell:getID() == spellId then
                    observed.interruptions = observed.interruptions + 1
                end
            end)
        end

        iroha:addListener('ABILITY_USE', 'IROHA_REACTIVE_BASH', function(actor, victim, ability, action)
            if ability:getID() == xi.jobAbility.BLADE_BASH then
                assert(actor:getID() == iroha:getID() and victim:getID() == mob:getID())
                assert(onTarget(iroha, mob) and mob:getCurrentAction() == 30)
                assert(action:getAnimation(mob:getID()) == 203 and action:getRecast() == 180)
                local stun = assert(mob:getStatusEffect(xi.effect.STUN))
                local plague = assert(mob:getStatusEffect(xi.effect.PLAGUE))
                assert(stun:getOriginID() == iroha:getID() and stun:getDuration() == 6000)
                assert(plague:getOriginID() == iroha:getID() and plague:getDuration() == 30000)
                observed.bashes = observed.bashes + 1
                observed.decisions[#observed.decisions + 1] = 'bash'
            end
        end)

        iroha:addListener('MAGIC_START', 'IROHA_CASTER_RESPONSE_START', function(actor, target, spell)
            if spell:getID() == xi.magic.spell.SILENCE then
                assert(actor:getID() == iroha:getID() and target:getID() == mob:getID() and onTarget(iroha, mob))
                observed.silenceStarts = observed.silenceStarts + 1
                observed.decisions[#observed.decisions + 1] = 'silence'
                observed.silenceStartedDuringCast = mob:getCurrentAction() == 30 and observed.finishes == 0
            elseif spell:getID() == xi.magic.spell.ADDLE then
                assert(actor:getID() == iroha:getID() and target:getID() == mob:getID() and onTarget(iroha, mob))
                observed.addleStarts = observed.addleStarts + 1
                observed.decisions[#observed.decisions + 1] = 'addle'
                observed.addleStartedDuringCast = mob:getCurrentAction() == 30 and observed.finishes == 0
            elseif
                spell:getID() == xi.magic.spell.CURE_IV and
                target:getID() == owner:getID()
            then
                assert(actor:getID() == iroha:getID())
                observed.decisions[#observed.decisions + 1] = 'cure'
            end
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_CASTER_RESPONSE_FINISH', function(actor, target, spell, action)
            if spell:getID() == xi.magic.spell.SILENCE then
                assert(actor:getID() == iroha:getID() and target:getID() == mob:getID())
                observed.silenceFinishes = observed.silenceFinishes + 1
                observed.silenceMp = actor:getMP()
                observed.silenceRecast = action:getRecast()
            elseif spell:getID() == xi.magic.spell.ADDLE then
                assert(actor:getID() == iroha:getID() and target:getID() == mob:getID())
                observed.addleFinishes = observed.addleFinishes + 1
                observed.addleMp = actor:getMP()
                observed.addleRecast = action:getRecast()
            end
        end)

        if spellId then
            mob:setMagicCastingEnabled(true)
            mob:castSpell(spellId, owner)
            xi.test.world:tickEntity(mob)
            assert(observed.starts == 1 and mob:getCurrentAction() == 30, 'the hostile native cast must be active before Iroha acts')
            mob:setMagicCastingEnabled(false)

            if alreadyStunned then
                assert(mob:addStatusEffect(xi.effect.STUN, { power = 1, duration = 10, origin = owner }))
            end
        end

        if urgentHeal then
            owner:setHP(math.floor(owner:getMaxHP() * 0.35))
            assert(owner:getHPP() >= 30 and owner:getHPP() < 40)
            assert(owner:getMaxHP() - owner:getHP() >= 250)
        end

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 15 do
            xi.test.world:skipTime(1)
        end

        iroha:removeListener('IROHA_REACTIVE_BASH')
        iroha:removeListener('IROHA_CASTER_RESPONSE_START')
        iroha:removeListener('IROHA_CASTER_RESPONSE_FINISH')
        if spellId then
            mob:removeListener('IROHA_BASH_ENEMY_START')
            mob:removeListener('IROHA_BASH_ENEMY_FINISH')
            mob:removeListener('IROHA_BASH_ENEMY_INTERRUPT')
        end

        assert(onTarget(iroha, mob) and not owner:isEngaged())
        observed.recast = iroha:hasRecast(xi.recast.ABILITY, 137)
        return observed, mob
    end

    it('tests ordinary Iroha Blade Bash interrupts active elemental area magic', function()
        local observed = observeIrohaCasterResponse(xi.magic.spell.FIRAGA_III, false, false, 110)
        assert(observed.starts == 1 and observed.bashes == 1 and observed.recast, 'ordinary Iroha must select Blade Bash')
        assert(observed.decisions[1] == 'bash' and observed.interruptions == 1 and observed.finishes == 0)
    end)

    it('tests ordinary Iroha Blade Bash holds against noncasting and single-target magic', function()
        local idle = observeIrohaCasterResponse(nil, false, false, 110)
        assert(idle.starts == 0 and idle.bashes == 0 and not idle.recast and idle.silenceStarts == 0)
    end)

    it('tests ordinary Iroha Blade Bash holds against an active single-target nuke', function()
        local observed = observeIrohaCasterResponse(xi.magic.spell.FIRE_V, false, false, 108)
        assert(observed.starts == 1 and observed.finishes == 1 and observed.interruptions == 0)
        assert(observed.bashes == 0 and not observed.recast and observed.silenceStarts == 0)
    end)

    it('tests ordinary Iroha Blade Bash holds if the area caster is already stunned', function()
        local observed = observeIrohaCasterResponse(xi.magic.spell.FIRAGA_III, true, false)
        assert(observed.starts == 1 and observed.interruptions == 1 and observed.finishes == 0)
        assert(observed.bashes == 0 and not observed.recast)
    end)

    it('tests ordinary Iroha Blade Bash preserves urgent healing before the interrupt', function()
        local observed = observeIrohaCasterResponse(xi.magic.spell.FIRAGA_III, false, true)
        assert(observed.starts == 1 and observed.decisions[1] == 'cure')
    end)

    it('applies Iroha Addle through a native cast and slows the enemy next elemental spell', function()
        local addle = xi.magic.spell.ADDLE
        local fire = xi.magic.spell.FIRE_VI
        assert(owner.actions:hasTrustSpell(iroha, addle))
        assert(GetSpell(addle):getMPCost() == 36 and GetSpell(fire):getCastTime() == 10500)

        local function prepare(name)
            local mob = fixtureMob(name, 0)
            playerSpell(mob, xi.magic.spell.DIA)
            assert(onTarget(iroha, mob) and not owner:isEngaged())
            setHighestEnmity(mob, owner)
            mob:setMaxMP(1000)
            mob:setMP(1000)

            for _, mod in ipairs({
                xi.mod.QUICK_MAGIC, xi.mod.FASTCAST, xi.mod.BLACK_MAGIC_CAST, xi.mod.ELEMENTAL_CELERITY,
                xi.mod.UFASTCAST, xi.mod.INSPIRATION_FAST_CAST,
            }) do
                mob:setMod(assert(mod), 0)
            end

            local targetMnd = iroha:getStat(xi.mod.MND)
            mob:setMod(xi.mod.MND, mob:getMod(xi.mod.MND) + targetMnd - mob:getStat(xi.mod.MND))
            assert(mob:getStat(xi.mod.MND) == targetMnd)
            return mob
        end

        local function enemyCast(mob)
            local started = 0
            local finished = 0
            mob:addListener('MAGIC_START', 'ORDINARY_ADDLE_MOB_START', function(actor, target, spell)
                assert(actor:getID() == mob:getID() and target:getID() == owner:getID() and spell:getID() == fire)
                started = started + 1
            end)

            mob:addListener('MAGIC_USE', 'ORDINARY_ADDLE_MOB_FINISH', function(actor, target, spell)
                assert(actor:getID() == mob:getID() and target:getID() == owner:getID() and spell:getID() == fire)
                finished = finished + 1
            end)

            mob:setMagicCastingEnabled(true)
            mob:castSpell(fire, owner)
            xi.test.world:tickEntity(mob)
            assert(started == 1 and mob:getCurrentAction() == 30,
                string.format('native Fire VI start count %d action %d MP %d', started, mob:getCurrentAction(), mob:getMP()))
            mob:setMagicCastingEnabled(false)

            -- skipTime advances the clock and adds one 400ms zone tick.
            -- Probe a common boundary between the 10.5s and 12.6s casts.
            xi.test.world:skipTime(11)
            local finishedAtBoundary = finished == 1
            if not finishedAtBoundary then
                assert(finished == 0 and mob:getCurrentAction() == 30)
                xi.test.world:skipTime(2)
            end

            mob:removeListener('ORDINARY_ADDLE_MOB_START')
            mob:removeListener('ORDINARY_ADDLE_MOB_FINISH')
            assert(finished == 1, 'the native offensive cast must complete')
            return finishedAtBoundary
        end

        stub('xi.combat.magicHitRate.calculateResistRate', 1)
        local control = prepare('Ordinary_Iroha_Addle_Control')
        assert(not control:hasStatusEffect(xi.effect.ADDLE))
        local controlFinished = enemyCast(control)
        local mob = prepare('Ordinary_Iroha_Addle_Active')
        assert(not mob:hasStatusEffect(xi.effect.ADDLE))
        local macc = mob:getMod(xi.mod.MACC)
        iroha:setMod(xi.mod.REFRESH, 0)
        iroha:setMod(xi.mod.CONSERVE_MP, 0)
        iroha:setMod(xi.mod.MP_COST_REDUCTION, 0)
        local beforeMp = iroha:getMP()
        local completed = false
        iroha:addListener('MAGIC_USE', 'ORDINARY_ADDLE_IROHA_FINISH', function(actor, target, spell)
            assert(actor:getID() == iroha:getID() and target:getID() == mob:getID() and spell:getID() == addle)
            completed = true
        end)

        assert(owner.actions:useTrustSpell(iroha, mob, addle))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(5)
        iroha:removeListener('ORDINARY_ADDLE_IROHA_FINISH')
        assert(completed and iroha:getMP() == beforeMp - 36 and iroha:hasRecast(xi.recast.MAGIC, addle))
        local effect = assert(mob:getStatusEffect(xi.effect.ADDLE))
        assert(effect:getOriginID() == iroha:getID() and effect:getPower() == 20 and effect:getSubPower() == 20)
        assert(mob:getMod(xi.mod.MACC) == macc - 20 and mob:getMod(xi.mod.FASTCAST) == -20)
        local slowedFinished = enemyCast(mob)
        assert(controlFinished and not slowedFinished, 'only the unmodified native cast should finish by 11.4 seconds')
    end)

    it('uses ordinary Iroha Silence on a long single-target elemental cast at 55 percent MP', function()
        local observed, mob = observeIrohaCasterResponse(xi.magic.spell.FIRE_VI, false, false, 110)
        assert(observed.starts == 1 and observed.finishes == 0 and mob:getCurrentAction() ~= 30)
        assert(observed.bashes == 0 and observed.decisions[1] == 'silence')
        assert(observed.silenceStartedDuringCast and observed.silenceStarts == 1 and observed.silenceFinishes == 1)
        assert(observed.silenceMp == 94 and observed.silenceRecast == 15)
        assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.SILENCE))
        local effect = assert(mob:getStatusEffect(xi.effect.SILENCE))
        assert(effect:getOriginID() == iroha:getID() and effect:getDuration() > 0)
    end)

    it('holds ordinary Iroha Silence at 54 percent MP during the same elemental cast', function()
        local observed, mob = observeIrohaCasterResponse(xi.magic.spell.FIRE_VI, false, false, 108)
        assert(observed.starts == 1 and observed.finishes == 1 and observed.bashes == 0)
        assert(observed.silenceStarts == 0 and observed.silenceFinishes == 0)
        assert(not mob:hasStatusEffect(xi.effect.SILENCE) and not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.SILENCE))
    end)

    it('prefers ready Iroha Silence when ordinary Addle is also eligible', function()
        local observed, mob = observeIrohaCasterResponse(xi.magic.spell.FIRE_VI, false, false, 130)
        assert(observed.starts == 1 and observed.decisions[1] == 'silence' and observed.addleStarts == 0)
        assert(observed.silenceFinishes == 1 and observed.silenceMp == 114)
        assert(mob:hasStatusEffect(xi.effect.SILENCE) and not mob:hasStatusEffect(xi.effect.ADDLE))
    end)

    it('prefers Iroha Blade Bash to either eligible debuff against elemental area magic', function()
        local observed = observeIrohaCasterResponse(xi.magic.spell.FIRAGA_III, false, false, 130)
        assert(observed.starts == 1 and observed.decisions[1] == 'bash')
        assert(observed.bashes == 1 and observed.silenceStarts == 0 and observed.addleStarts == 0)
    end)

    it('uses ordinary Iroha Addle against elemental casting with Silence on recast', function()
        local observed, mob = observeIrohaCasterResponse(xi.magic.spell.FIRE_VI, false, false, 130, {})
        assert(observed.starts == 1 and observed.finishes == 1 and observed.interruptions == 0)
        assert(observed.decisions[1] == 'addle' and observed.addleStartedDuringCast)
        assert(observed.addleStarts == 1 and observed.addleFinishes == 1 and observed.silenceStarts == 0)
        assert(observed.addleMp == 94 and observed.addleRecast > 0)
        assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ADDLE))
        local effect = assert(mob:getStatusEffect(xi.effect.ADDLE))
        assert(effect:getOriginID() == iroha:getID() and effect:getPower() > 0)
    end)

    it('holds ordinary Iroha Addle below 65 percent MP', function()
        local observed, mob = observeIrohaCasterResponse(xi.magic.spell.FIRE_VI, false, false, 128, {})
        assert(observed.starts == 1 and observed.finishes == 1 and observed.addleStarts == 0)
        assert(not mob:hasStatusEffect(xi.effect.ADDLE) and not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ADDLE))
    end)

    it('holds ordinary Iroha Addle during a skillchain window', function()
        local observed = observeIrohaCasterResponse(xi.magic.spell.FIRE_VI, false, false, 130, { skillchain = true })
        assert(observed.starts == 1 and observed.addleStarts == 0)
    end)

    it('preserves existing ally Addle during hostile casting', function()
        local observed, mob = observeIrohaCasterResponse(xi.magic.spell.FIRE_VI, false, false, 130, { activeAddle = true })
        assert(observed.starts == 1 and observed.addleStarts == 0 and observed.silenceStarts == 0)
        local effect = assert(mob:getStatusEffect(xi.effect.ADDLE))
        assert(effect:getOriginID() == owner:getID() and effect:getPower() == 10)
    end)

    it('prioritizes an urgent cure over ordinary Iroha Addle', function()
        local observed = observeIrohaCasterResponse(xi.magic.spell.FIRE_VI, false, true, 130, {})
        assert(observed.starts == 1 and observed.decisions[1] == 'cure')
    end)

    it('holds ordinary Iroha Addle against an idle enemy', function()
        local observed = observeIrohaCasterResponse(nil, false, false, 130, {})
        assert(observed.addleStarts == 0 and not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ADDLE))
    end)

    local function prepareOrdinaryIrohaAquaveil(options)
        local spellId = xi.magic.spell.AQUAVEIL
        local mob = fixtureMob('Ordinary_Iroha_Aquaveil', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        if mob:hasStatusEffect(xi.effect.PARALYSIS) then
            assert(mob:delStatusEffect(xi.effect.PARALYSIS))
        end

        local tank = options.otherTank and val or iroha
        setHighestEnmity(mob, tank)
        iroha:setHP(math.floor(iroha:getMaxHP() * 0.89))
        local function nextNativeHit()
            local hp = iroha:getHP()
            mob:setAutoAttackEnabled(true)
            xi.test.world:tickEntity(mob)
            for _ = 1, 2 do
                if iroha:getHP() < hp then
                    break
                end

                xi.test.world:skipTime(1)
            end

            mob:setAutoAttackEnabled(false)
            assert(iroha:getHP() < hp, 'a real melee hit must damage Iroha')
        end

        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)
        stub('xi.combat.physical.calculateMeleePDIF', 1)
        mob:setRangedAttackEnabled(false)
        mob:setMobMod(xi.mobMod.SPECIAL_SKILL, 0)
        mob:setDamage(20, xi.slot.MAIN)
        for _, mod in ipairs({ xi.mod.DOUBLE_ATTACK, xi.mod.TRIPLE_ATTACK, xi.mod.QUAD_ATTACK }) do
            mob:setMod(mod, 0)
        end

        if not options.otherTank then
            mob:updateEnmity(iroha)
            xi.test.world:skipTime(10)
            nextNativeHit()
            setHighestEnmity(mob, iroha)
        end

        assert(iroha:getHPP() >= 85 and iroha:getHPP() < 90 and onTarget(iroha, mob))
        for _, member in ipairs({ owner, val, iroha }) do
            assert(member:addStatusEffect(xi.effect.HASTE, { power = 1465, duration = 180, origin = owner, tier = 5 }))
        end

        local stance = options.otherTank and xi.effect.HASSO or xi.effect.SEIGAN
        for _, effect in ipairs({ stance, xi.effect.AFFLATUS_SOLACE, xi.effect.AUSPICE }) do
            assert(iroha:addStatusEffect(effect, { power = 1, duration = 120, origin = iroha }))
        end

        for _, ability in ipairs({ xi.jobAbility.THIRD_EYE, xi.jobAbility.MEDITATE }) do
            iroha:addRecast(xi.recast.ABILITY, GetAbility(ability):getRecastID(), 60)
        end

        for _, mod in ipairs({
            xi.mod.REFRESH, xi.mod.CONSERVE_MP, xi.mod.MP_COST_REDUCTION,
            xi.mod.NO_SPELL_MP_DEPLETION, xi.mod.FASTCAST, xi.mod.QUICK_MAGIC,
        }) do
            iroha:setMod(mod, 0)
        end

        -- Every hit interrupts without an active ward in this equal-level fixture.
        iroha:setMod(xi.mod.SPELLINTERRUPT, -1000)
        local mp = options.lowMP and 128 or 130
        iroha:setMaxMP(200)
        iroha:setMP(mp)
        iroha:setTP(options.wsReady and 1000 or 0)
        assert(iroha:getMPP() == mp / 2 and not iroha:hasRecast(xi.recast.MAGIC, spellId))
        assert(owner.actions:hasTrustSpell(iroha, spellId) and GetSpell(spellId):getMPCost() == 12)
        if options.hasWard then
            assert(iroha:addStatusEffect(xi.effect.AQUAVEIL, { power = 3, duration = 180, origin = iroha }))
        end

        return mob, mp, nextNativeHit
    end

    local function ordinaryIrohaAquaveil(options)
        local spellId = xi.magic.spell.AQUAVEIL
        local cureId = xi.magic.spell.CURE_IV
        local mob, mp, nextNativeHit = prepareOrdinaryIrohaAquaveil(options)
        local started = {}
        local finished = {}
        local interrupted = {}
        local recipients = { [spellId] = iroha:getID(), [cureId] = owner:getID() }
        local function record(bucket, actor, target, spell)
            local id = spell:getID()
            if recipients[id] then
                assert(actor:getID() == iroha:getID() and target:getID() == recipients[id])
                table.insert(bucket, id)
            end
        end

        iroha:addListener('MAGIC_START', 'IROHA_AQUAVEIL_START', function(...)
            record(started, ...)
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_AQUAVEIL_FINISH', function(...)
            record(finished, ...)
        end)

        iroha:addListener('MAGIC_INTERRUPTED', 'IROHA_AQUAVEIL_INTERRUPTED', function(...)
            record(interrupted, ...)
        end)

        local function advanceUntil(outcomes, count, seconds)
            for _ = 1, seconds do
                if #outcomes >= count then
                    return true
                end

                xi.test.world:skipTime(1)
            end

            return #outcomes >= count
        end

        local function woundOwner()
            owner:setHP(math.floor(owner:getMaxHP() * 0.35))
            assert(owner:getHPP() >= 30 and owner:getHPP() < 40)
            assert(owner:getMaxHP() - owner:getHP() >= 250)
            return owner:getHP()
        end

        if options.urgent then
            woundOwner()
        end

        local function verifyProtectedCure()
            assert(advanceUntil(finished, 1, 18), 'ordinary Iroha must finish self-only Aquaveil under tank pressure')
            assert(#started == 1 and started[1] == spellId and #finished == 1 and finished[1] == spellId)
            local ward = assert(iroha:getStatusEffect(xi.effect.AQUAVEIL))
            local skill = iroha:getSkillLevel(xi.skill.ENHANCING_MAGIC)
            local charges = (skill > 500 and 3 or skill > 300 and 2 or 1) + iroha:getMod(xi.mod.AQUAVEIL_COUNT)
            assert(ward:getPower() == charges and ward:getOriginID() == iroha:getID())
            assert(iroha:getMP() == mp - 12 and iroha:hasRecast(xi.recast.MAGIC, spellId))
            assert(not owner:hasStatusEffect(xi.effect.AQUAVEIL) and not val:hasStatusEffect(xi.effect.AQUAVEIL))

            local hp = woundOwner()
            assert(advanceUntil(started, 2, 8) and started[2] == cureId and iroha:getCurrentAction() == 30)
            nextNativeHit()
            local remaining = iroha:getStatusEffect(xi.effect.AQUAVEIL)
            assert((remaining and remaining:getPower() or 0) == charges - 1, 'one native hit must consume one Aquaveil charge')
            assert(#finished == 1 and #interrupted == 0 and owner:getHP() == hp)
            assert(advanceUntil(finished, 2, 9) and finished[2] == cureId and #interrupted == 0)
            assert(owner:getHP() > hp and iroha:getMP() == mp - 12 - 88)
        end

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        if options.protectCure then
            verifyProtectedCure()
        elseif options.urgent then
            assert(advanceUntil(started, 1, 8) and started[1] == cureId and iroha:getCurrentAction() == 30)
            local hp = owner:getHP()
            nextNativeHit()
            assert(advanceUntil(interrupted, 1, 9) and interrupted[1] == cureId)
            assert(#started == 1 and #finished == 0 and iroha:getMP() == mp and owner:getHP() == hp)
            assert(not iroha:hasStatusEffect(xi.effect.AQUAVEIL) and not iroha:hasRecast(xi.recast.MAGIC, spellId))
        else
            assert(not advanceUntil(started, 1, 15))
            assert(#finished == 0 and #interrupted == 0 and iroha:getMP() == mp)
            assert(not iroha:hasRecast(xi.recast.MAGIC, spellId))
            local ward = iroha:getStatusEffect(xi.effect.AQUAVEIL)
            if options.hasWard then
                assert(ward and ward:getPower() == 3 and ward:getOriginID() == iroha:getID())
            else
                assert(not ward)
            end
        end

        for _, phase in ipairs({ 'START', 'FINISH', 'INTERRUPTED' }) do
            iroha:removeListener('IROHA_AQUAVEIL_' .. phase)
        end

        assert(onTarget(iroha, mob) and not owner:isEngaged())
    end

    it('uses ordinary Iroha Aquaveil under tank pressure and prevents interruption of the next Cure IV', function()
        ordinaryIrohaAquaveil({ protectCure = true })
    end)

    it('holds ordinary Iroha Aquaveil while Valaineral has top enmity', function()
        ordinaryIrohaAquaveil({ otherTank = true })
    end)

    it('holds ordinary Iroha Aquaveil when her TP reaches a weapon skill threshold', function()
        ordinaryIrohaAquaveil({ wsReady = true })
    end)

    it('holds ordinary Iroha Aquaveil below 65 percent MP', function()
        ordinaryIrohaAquaveil({ lowMP = true })
    end)

    it('preserves ordinary Iroha Aquaveil charges already active', function()
        ordinaryIrohaAquaveil({ hasWard = true })
    end)

    it('puts ordinary Iroha Cure IV before Aquaveil and observes unprotected interruption under the same pressure', function()
        ordinaryIrohaAquaveil({ urgent = true })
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
        -- Keep the synthetic target alive until fixture cleanup even when off the navmesh.
        mob:setMobMod(xi.mobMod.NO_DESPAWN, 1)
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

    local function verifyIrohaReraiseOutcome(tier, keepExisting, existingStart, beginningTime, nearExpiry, reraiseSpells)
        local effect = iroha:getStatusEffect(xi.effect.RERAISE)
        if tier then
            assert(effect and effect:getPower() == tier and effect:getOriginID() == iroha:getID())
            assert(effect:getDuration() == 3600000)
        elseif keepExisting then
            assert(effect and effect:getPower() == 4 and effect:getOriginID() == owner:getID())
            assert(xi.test.world:getStatusEffectStartTime(iroha, xi.effect.RERAISE) == existingStart)
            assert(effect:getDuration() == 3600000 and effect:getTimeRemaining() > 0 and effect:getTimeRemaining() < beginningTime)
        else
            assert(not effect)
        end

        if not tier then
            for rank, spell in ipairs(reraiseSpells) do
                assert(iroha:hasRecast(xi.recast.MAGIC, spell) == (nearExpiry == true and rank == 4))
            end
        end
    end

    local function checkIrohaReraise(tier, mp, keepExisting, nearExpiry)
        local existingStart
        if keepExisting then
            assert(iroha:addStatusEffect(xi.effect.RERAISE, { power = 4, duration = 3600, origin = owner }))
            existingStart = xi.test.world:getStatusEffectStartTime(iroha, xi.effect.RERAISE)
            if nearExpiry then
                -- Put the real IV effect into the native 60-second refresh window.
                xi.test.world:skipTime(3550)
            end
        end

        local mob = fixtureMob('Ordinary_Iroha_Reraise', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        setHighestEnmity(mob, val)

        local reraiseSpells = { xi.magic.spell.RERAISE, xi.magic.spell.RERAISE_II, xi.magic.spell.RERAISE_III, xi.magic.spell.RERAISE_IV }
        local expected = tier and reraiseSpells[tier] or xi.magic.spell.AUSPICE
        local cost = tier and 150 or 48
        assert(GetSpell(expected):getMPCost() == cost)
        for rank, spell in ipairs(reraiseSpells) do
            assert(owner.actions:hasTrustSpell(iroha, spell) and GetSpell(spell):getMPCost() == 150)
            local onRecast = (tier and rank > tier) or (nearExpiry and rank == 4)
            if onRecast then
                iroha:addRecast(xi.recast.MAGIC, spell, 60)
                assert(iroha:hasRecast(xi.recast.MAGIC, spell))
            else
                assert(not iroha:hasRecast(xi.recast.MAGIC, spell))
            end
        end

        for _, member in ipairs({ owner, val, iroha }) do
            member:setHP(member:getMaxHP())
            for _, effect in ipairs({ xi.effect.PROTECT, xi.effect.SHELL }) do
                if not member:hasStatusEffect(effect) then
                    assert(member:addStatusEffect(effect, { power = 1, duration = 300, origin = owner }))
                end
            end
        end

        for _, mod in ipairs({
            xi.mod.REFRESH, xi.mod.CONSERVE_MP, xi.mod.MP_COST_REDUCTION, xi.mod.NO_SPELL_MP_DEPLETION,
            xi.mod.FASTCAST, xi.mod.INSPIRATION_FAST_CAST, xi.mod.HASTE_MAGIC, xi.mod.HASTE_GEAR,
            xi.mod.HEALING_MAGIC_RECAST, xi.mod.WHITE_MAGIC_RECAST,
        }) do
            iroha:setMod(mod, 0)
        end

        iroha:setMaxMP(200)
        iroha:setMP(mp)
        iroha:setTP(1500)
        assert(iroha:getMPP() == mp / 2 and mp >= 150)
        assert(iroha:addStatusEffect(xi.effect.HASSO, { power = 1, duration = 60, origin = iroha }))
        assert(iroha:addStatusEffect(xi.effect.AFFLATUS_SOLACE, { power = 1, duration = 60, origin = iroha }))
        assert(not iroha:hasStatusEffect(xi.effect.AUSPICE))
        local beginningEffect = iroha:getStatusEffect(xi.effect.RERAISE)
        local beginningTime
        if keepExisting then
            beginningTime = assert(beginningEffect):getTimeRemaining()
            if nearExpiry then
                assert(beginningTime > 15000 and beginningTime <= 60000)
            else
                assert(beginningTime > 60000)
            end
        else
            assert(not beginningEffect)
        end

        local starts, finishes = 0, 0
        iroha:addListener('MAGIC_START', 'ORDINARY_IROHA_RERAISE_START', function(actor, target, spell)
            assert(onTarget(actor, mob) and actor:getID() == iroha:getID() and target:getID() == iroha:getID())
            assert(spell:getID() == expected,
                string.format('expected first spell %d, got %d (%d%% MP)', expected, spell:getID(), actor:getMPP()))
            assert(actor:getMP() == mp)
            if tier then
                for rank = tier + 1, #reraiseSpells do
                    assert(actor:hasRecast(xi.recast.MAGIC, reraiseSpells[rank]), 'higher-tier recast must actually be active')
                end
            end

            starts = starts + 1
        end)

        iroha:addListener('MAGIC_USE', 'ORDINARY_IROHA_RERAISE_FINISH', function(actor, target, spell, action)
            assert(actor:getID() == iroha:getID() and target:getID() == iroha:getID() and spell:getID() == expected)
            assert(actor:getMP() == mp - cost)
            if tier then
                -- Hasso applies its normal 50 percent white-magic recast penalty.
                assert(action:getRecast() == 90 and action:getParam(iroha:getID()) == xi.effect.RERAISE)
            end

            finishes = finishes + 1
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 18 do
            xi.test.world:skipTime(1)
            if finishes > 0 then
                break
            end
        end

        iroha:removeListener('ORDINARY_IROHA_RERAISE_START')
        iroha:removeListener('ORDINARY_IROHA_RERAISE_FINISH')
        assert(starts == 1 and finishes == 1, 'expected one native start and completion of the selected spell')
        assert(iroha:hasRecast(xi.recast.MAGIC, expected) and onTarget(iroha, mob) and not owner:isEngaged())

        verifyIrohaReraiseOutcome(tier, keepExisting, existingStart, beginningTime, nearExpiry, reraiseSpells)
    end

    it('uses ordinary Iroha Reraise IV first at the native 85 percent MP reserve', function()
        checkIrohaReraise(4, 170, false)
    end)

    it('uses ordinary Iroha Reraise III when Reraise IV is on recast', function()
        checkIrohaReraise(3, 170, false)
    end)

    it('uses ordinary Iroha Reraise II when both higher tiers are on recast', function()
        checkIrohaReraise(2, 170, false)
    end)

    it('uses ordinary Iroha Reraise I when all higher tiers are on recast', function()
        checkIrohaReraise(1, 170, false)
    end)

    it('uses ordinary Iroha Auspice while a fresh higher-tier Reraise remains active', function()
        checkIrohaReraise(nil, 200, true)
    end)

    it('uses ordinary Iroha Auspice below the Reraise MP reserve despite affording Reraise', function()
        checkIrohaReraise(nil, 168, false)
    end)

    it('keeps an expiring Reraise IV when its recast blocks refresh and uses ordinary Iroha Auspice', function()
        checkIrohaReraise(nil, 200, true, true)
    end)

    local function curagaTargets(trustPrimary, secondaryX, secondaryY)
        local outsider = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        local outsiderTrust = assert(outsider:spawnTrust(xi.magic.spell.KUPIPI))
        outsiderTrust:removeAllGambits()
        -- Use a real hostile spell to enter combat before measuring owned
        -- Trust HP. Native idle recovery is separate from Curaga.
        local mob = fixtureMob('Ordinary_Curaga_Focus', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        assert(onTarget(iroha, mob) and onTarget(val, mob))
        local primary = trustPrimary and val or owner
        local secondary = trustPrimary and owner or val
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        iroha:setMod(xi.mod.REFRESH, 0)
        iroha:setMod(xi.mod.CURE2MP_PERCENT, 0)
        for _, trust in ipairs({ iroha, val, outsiderTrust }) do
            trust:setMobMod(xi.mobMod.NO_MOVE, 1)
            trust:setBaseSpeed(0)
        end

        local positions =
        {
            { primary, 0, 0, 0 },
            { secondary, secondaryX, secondaryY, 0 },
            { iroha, 0, 0, 2 },
            { outsider, 0, 0, 1 },
            { outsiderTrust, 1, 0, 1 },
        }
        for _, position in ipairs(positions) do
            local member = position[1]
            member:setPos(x + position[2], y + position[3], z + position[4])
            member:setMod(xi.mod.REGEN, 0)
        end

        -- Start the unrelated Trust's idle recovery interval without
        -- changing native targeting or the cast's measured HP.
        outsiderTrust:setHP(outsiderTrust:getMaxHP() - 500)
        xi.test.world:tickEntity(outsiderTrust)

        local before = {}
        for _, position in ipairs(positions) do
            local member = position[1]
            member:setHP(member:getMaxHP() - 500)
            assert(member:getHP() > 0)
            before[member:getID()] = member:getHP()
        end

        assert(iroha:isDevelopedTrust() and val:isDevelopedTrust())
        assert(#owner:getPartyWithTrusts() == 3 and #outsider:getPartyWithTrusts() == 2)
        return primary, secondary, outsider, outsiderTrust, before, mob
    end

    local function checkCuraga(trustPrimary, secondaryX, secondaryY, expectSecondary)
        local primary, secondary, outsider, outsiderTrust, before = curagaTargets(trustPrimary, secondaryX, secondaryY)
        local spellId = xi.magic.spell.CURAGA_V
        assert(GetSpell(spellId):getRadius() == 10)
        assert(owner.actions:hasTrustSpell(iroha, spellId))
        local mp = iroha:getMP()
        local starts, finishes = 0, 0
        iroha:addListener('MAGIC_START', 'NATIVE_CURAGA_START', function(actor, target, spell)
            assert(actor:getID() == iroha:getID() and target:getID() == primary:getID() and spell:getID() == spellId)
            starts = starts + 1
        end)

        iroha:addListener('MAGIC_USE', 'NATIVE_CURAGA_FINISH', function(actor, target, spell, action)
            assert(actor:getID() == iroha:getID() and target:getID() == primary:getID() and spell:getID() == spellId)
            assert(action:getCategory() == xi.action.category.MAGIC_FINISH and action:getRecast() == 11)
            assert(math.abs(secondary:getXPos() - primary:getXPos() - secondaryX) < 0.01 and
                math.abs(secondary:getYPos() - primary:getYPos() - secondaryY) < 0.01 and
                math.abs(secondary:getZPos() - primary:getZPos()) < 0.01,
                'settled cast must keep the intended three-dimensional party geometry')

            local function verifyRecipient(member, included)
                local id = member:getID()
                local hpGain = member:getHP() - before[id]
                local param = action:getParam(id)
                local message = action:getMsg(id)
                local result = string.format('%s ID %d, HP gain %d, packet heal %d, message %s',
                    member:getName(), id, hpGain, param, tostring(message))
                if included then
                    assert(hpGain == 500 and message and param == hpGain, 'included recipient: ' .. result)
                else
                    assert(hpGain == 0 and not message and param == 0, 'excluded recipient: ' .. result)
                end
            end

            verifyRecipient(primary, true)
            verifyRecipient(secondary, expectSecondary)
            verifyRecipient(iroha, true)
            verifyRecipient(outsider, false)
            verifyRecipient(outsiderTrust, false)
            assert(actor:getMP() == mp - 380)
            finishes = finishes + 1
        end)

        assert(owner.actions:useTrustSpell(iroha, primary, spellId))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(3)
        assert(starts == 1 and finishes == 0)
        for _, member in ipairs({ primary, secondary, iroha, outsider, outsiderTrust }) do
            assert(member:getHP() == before[member:getID()], 'no passive regeneration during the cast for ' .. member:getName())
        end

        xi.test.world:skipTime(3)
        iroha:removeListener('NATIVE_CURAGA_START')
        iroha:removeListener('NATIVE_CURAGA_FINISH')
        assert(starts == 1 and finishes == 1)
        assert(iroha:getMP() == mp - 380 and iroha:hasRecast(xi.recast.MAGIC, spellId))
    end

    it('proves signed Iroha Curaga heals a nearby Trust with a player primary but excludes outsiders', function()
        checkCuraga(false, 9.75, 0, true)
    end)

    it('proves signed Iroha Curaga heals the owner with a Trust primary but excludes outsiders', function()
        checkCuraga(true, 9.75, 0, true)
    end)

    it('proves signed Iroha Curaga excludes an eligible party member beyond the primary radius', function()
        checkCuraga(true, 10.25, 0, false)
    end)

    it('proves signed Iroha Curaga excludes a vertical loser inside the spherical radius', function()
        checkCuraga(false, 0.25, 8.25, false)
    end)

    local function curagaSnapshot(actor, target, spell, action, recipients)
        local result =
        {
            actor = actor:getID(),
            target = target:getID(),
            spell = spell:getID(),
            mpCost = spell:getMPCost(),
            mp = actor:getMP(),
            engaged = actor:isEngaged(),
        }
        if action then
            result.recast = action:getRecast()
            result.recipients = {}
            for _, member in ipairs(recipients) do
                local id = member:getID()
                result.recipients[id] =
                {
                    hp = member:getHP(),
                    message = action:getMsg(id),
                    amount = action:getParam(id),
                }
            end
        end

        return result
    end

    local function setCuragaWound(member, amount)
        local maxHp = member:getMaxHP()
        local floor = math.floor((maxHp * 65 + 99) / 100)
        member:setHP(floor - amount)
        assert(floor - member:getHP() == amount and maxHp - member:getHP() >= 150 and member:getHPP() < 65)
    end

    local function ordinaryCuraga(config)
        local primary, secondary, outsider, outsiderTrust, _, mob = curagaTargets(false, config.split and 10.25 or 9.75, 0)
        iroha:setPos(primary:getXPos() - (config.split and 4 or 6), primary:getYPos(), primary:getZPos())
        primary:setMaxHP(config.ownerMaxHP or 1000)
        secondary:setMaxHP(1000)
        if config.ownerPercent then
            primary:setHP(math.floor(primary:getMaxHP() * config.ownerPercent / 100))
        else
            setCuragaWound(primary, config.ownerNeed or 50)
        end

        if config.valHealthy then
            secondary:setHP(secondary:getMaxHP())
        else
            setCuragaWound(secondary, 50)
        end

        iroha:setHP(iroha:getMaxHP())
        iroha:setMP(config.mp or iroha:getMaxMP())
        if config.recast then
            iroha:addRecast(xi.recast.MAGIC, config.recast, 60)
            assert(iroha:hasRecast(xi.recast.MAGIC, config.recast))
        end

        local ownerHp, valHp = primary:getHP(), secondary:getHP()
        local starts, finishes = {}, {}
        local beforeMp = iroha:getMP()
        local recipients = { primary, secondary, outsider, outsiderTrust }

        iroha:addListener('MAGIC_START', 'ORDINARY_CURAGA_START', function(actor, target, spell)
            starts[#starts + 1] = curagaSnapshot(actor, target, spell)
        end)

        iroha:addListener('MAGIC_USE', 'ORDINARY_CURAGA_FINISH', function(actor, target, spell, action)
            finishes[#finishes + 1] = curagaSnapshot(actor, target, spell, action, recipients)
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 14 do
            xi.test.world:skipTime(1)
            if #finishes > 0 then
                break
            end
        end

        iroha:removeListener('ORDINARY_CURAGA_START')
        iroha:removeListener('ORDINARY_CURAGA_FINISH')
        assert(#starts == 1 and #finishes == 1, 'expected one complete native heal')
        local start, finish = starts[1], finishes[1]
        assert(start.engaged and start.actor == iroha:getID() and start.target == primary:getID() and start.spell == config.spell)
        assert(finish.actor == iroha:getID() and finish.target == primary:getID() and finish.spell == config.spell)
        local primaryResult = finish.recipients[primary:getID()]
        local secondaryResult = finish.recipients[secondary:getID()]
        assert(primaryResult.hp > ownerHp and primaryResult.hp - ownerHp == primaryResult.amount)
        if config.group then
            assert(secondaryResult.hp > valHp and secondaryResult.hp - valHp == secondaryResult.amount)
        else
            assert(secondaryResult.hp == valHp and not secondaryResult.message)
        end

        assert(not finish.recipients[outsider:getID()].message and not finish.recipients[outsiderTrust:getID()].message)
        assert(finish.mp == beforeMp - finish.mpCost and finish.recast > 0)
        assert(iroha:hasRecast(xi.recast.MAGIC, config.spell))
        assert(onTarget(iroha, mob), 'WHM group recovery must retain the exact SAM combat target')
    end

    it('chooses affordable ordinary Iroha Curaga centered beyond the caster to heal two wounded party members', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURAGA, group = true })
    end)

    it('chooses ordinary Iroha Curaga II when the sufficient cheaper tier is on recast', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURAGA_II, group = true, recast = xi.magic.spell.CURAGA })
    end)

    it('uses enough ordinary Iroha Curaga healing for the largest covered wound', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURAGA_II, group = true, ownerNeed = 100 })
    end)

    it('uses the available lower Curaga tier when Iroha has MP for only that group recovery', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURAGA, group = true, ownerNeed = 100, mp = 100 })
    end)

    it('chooses and completes ordinary Iroha Curaga III for larger shared wounds', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURAGA_III, group = true, ownerMaxHP = 1400, ownerNeed = 210 })
    end)

    it('chooses and completes ordinary Iroha Curaga IV when a third tier is insufficient', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURAGA_IV, group = true, ownerMaxHP = 2400, ownerNeed = 360 })
    end)

    it('chooses and completes ordinary Iroha Curaga V for the largest shared recovery', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURAGA_V, group = true, ownerMaxHP = 3600, ownerNeed = 540 })
    end)

    it('uses ordinary Iroha Cure III when two wounded allies have no common spell splash', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURE_III, split = true })
    end)

    it('uses ordinary Iroha Cure III for one wounded party member despite unrelated wounds nearby', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURE_III, valHealthy = true })
    end)

    it('uses ordinary Iroha Cure II when MP is too low for any Curaga', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURE_II, ownerPercent = 50, mp = 45 })
    end)

    it('uses urgent ordinary Iroha Cure IV ahead of available group recovery', function()
        ordinaryCuraga({ spell = xi.magic.spell.CURE_IV, ownerPercent = 35 })
    end)

    local function verifyPriorCuragaCure(priorStarts, priorFinishes, healer, primary)
        assert(#priorStarts == 1, 'the native single-target reservation must be started')
        local prior = priorStarts[1]
        assert(prior.actor == healer:getID() and prior.target == primary:getID() and prior.spell == xi.magic.spell.CURE_IV)
        if #priorFinishes > 0 then
            local priorFinish = priorFinishes[1]
            assert(#priorFinishes == 1 and priorFinish.actor == healer:getID() and priorFinish.target == primary:getID() and
                priorFinish.spell == xi.magic.spell.CURE_IV)
        end
    end

    local function positionReservedCuraga(alternateCenter, primary, secondary, mob)
        local x, y, z = primary:getXPos(), primary:getYPos(), primary:getZPos()
        if alternateCenter then
            iroha:setPos(x + 6, y, z)
        else
            -- Keep the caster beside the active enemy and move only the two
            -- potential recipients so the owner is outside cast-center range.
            primary:setPos(x + 17, y, z)
            secondary:setPos(x + 7.75, y, z)
            assert(iroha:checkDistance(primary) > 15)
            assert(secondary:checkDistance(primary) < GetSpell(xi.magic.spell.CURAGA):getRadius())
        end

        assert(iroha:checkDistance(secondary) <= 15 and iroha:canSee(secondary, false))
        assert(onTarget(iroha, mob) and iroha:canSee(mob, false), 'fixture must retain a visible combat target')
    end

    local function ordinaryCuragaWithPendingCure(alternateCenter)
        local primary, secondary, outsider, outsiderTrust, _, mob = curagaTargets(false, 9.75, 0)
        positionReservedCuraga(alternateCenter, primary, secondary, mob)
        for _, member in ipairs({ primary, secondary, iroha }) do
            member:setMaxHP(1000)
            setCuragaWound(member, 50)
        end

        if not alternateCenter then
            iroha:setHP(iroha:getMaxHP())
        end

        local secondaryBefore = secondary:getHP()
        local irohaBefore = iroha:getHP()
        local healer = assert(owner:spawnTrust(xi.magic.spell.KUPIPI))
        healer:removeAllGambits()
        healer:setAutoAttackEnabled(false)
        healer:setMobAbilityEnabled(false)
        healer:setMobMod(xi.mobMod.NO_MOVE, 1)
        healer:setBaseSpeed(0)
        healer:setPos(primary:getXPos(), primary:getYPos(), primary:getZPos() + 1)
        -- Keep the native single-target reservation active when Iroha chooses.
        healer:setMod(xi.mod.FASTCAST, -100)
        healer:setMod(xi.mod.CURE_CAST_TIME, 0)
        healer:setMod(xi.mod.UFASTCAST, 0)
        healer:setMod(xi.mod.QUICK_MAGIC, 0)
        assert(owner.actions:hasTrustSpell(healer, xi.magic.spell.CURE_IV))

        local expected = alternateCenter and xi.magic.spell.CURAGA or xi.magic.spell.CURE_III
        local pending = false
        local priorStarts, priorFinishes, starts, finishes = {}, {}, {}, {}
        local recipients = { primary, secondary, iroha, outsider, outsiderTrust }

        healer:addListener('MAGIC_START', 'RESERVED_CURAGA_PRIOR_START', function(actor, target, spell)
            pending = true
            priorStarts[#priorStarts + 1] = curagaSnapshot(actor, target, spell)
        end)

        healer:addListener('MAGIC_USE', 'RESERVED_CURAGA_PRIOR_FINISH', function(actor, target, spell)
            priorFinishes[#priorFinishes + 1] = curagaSnapshot(actor, target, spell)
            pending = false
        end)

        iroha:addListener('MAGIC_START', 'RESERVED_CURAGA_START', function(actor, target, spell)
            local start = curagaSnapshot(actor, target, spell)
            start.pending = pending
            start.focused = onTarget(iroha, mob)
            start.enemyVisible = iroha:canSee(mob, false)
            starts[#starts + 1] = start
        end)

        iroha:addListener('MAGIC_USE', 'RESERVED_CURAGA_FINISH', function(actor, target, spell, action)
            finishes[#finishes + 1] = curagaSnapshot(actor, target, spell, action, recipients)
        end)

        assert(#owner:getPartyWithTrusts() == 4 and onTarget(iroha, mob) and iroha:canSee(mob, false))
        assert(owner.actions:useTrustSpell(healer, primary, xi.magic.spell.CURE_IV))
        xi.test.world:tickEntity(healer)
        assert(pending)
        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 13 do
            xi.test.world:skipTime(1)
            if #finishes > 0 then
                break
            end
        end

        iroha:removeListener('RESERVED_CURAGA_START')
        iroha:removeListener('RESERVED_CURAGA_FINISH')
        healer:removeListener('RESERVED_CURAGA_PRIOR_START')
        healer:removeListener('RESERVED_CURAGA_PRIOR_FINISH')
        verifyPriorCuragaCure(priorStarts, priorFinishes, healer, primary)

        assert(#starts == 1 and #finishes == 1, 'expected one complete native Iroha heal')
        local start, finish = starts[1], finishes[1]
        assert(start.pending and start.focused and start.enemyVisible, 'Iroha must choose during the reservation while retaining focus')
        assert(start.actor == iroha:getID() and start.target == secondary:getID() and start.spell == expected)
        assert(finish.actor == iroha:getID() and finish.target == secondary:getID() and finish.spell == expected)
        local secondaryResult = finish.recipients[secondary:getID()]
        assert(secondaryResult.hp > secondaryBefore and secondaryResult.amount == secondaryResult.hp - secondaryBefore)
        assert(not finish.recipients[outsider:getID()].message and not finish.recipients[outsiderTrust:getID()].message)
        if alternateCenter then
            local irohaResult = finish.recipients[iroha:getID()]
            assert(irohaResult.hp > irohaBefore and irohaResult.amount == irohaResult.hp - irohaBefore)
            assert(finish.recipients[primary:getID()].message, 'the reserved owner remains a native AoE recipient')
        else
            assert(not finish.recipients[primary:getID()].message and not finish.recipients[iroha:getID()].message)
        end

        assert(onTarget(iroha, mob))
        assert(iroha:hasRecast(xi.recast.MAGIC, expected))
    end

    it('uses a single cure when an in-flight Trust Cure reserves the only Curaga collateral wound', function()
        ordinaryCuragaWithPendingCure(false)
    end)

    it('uses an alternate native Curaga primary for two unreserved recipients', function()
        ordinaryCuragaWithPendingCure(true)
    end)

    it('keeps ordinary Iroha on her SAM stance when the party is healthy', function()
        local primary, secondary, _, _, _, mob = curagaTargets(false, 5, 0)
        for _, member in ipairs({ primary, secondary, iroha }) do
            member:setHP(member:getMaxHP())
        end

        setHighestEnmity(mob, val)
        local firstAbility
        local curagaStarts = 0
        iroha:addListener('MAGIC_START', 'HEALTHY_IROHA_MAGIC', function(_, _, spell)
            local id = spell:getID()
            if id >= xi.magic.spell.CURAGA and id <= xi.magic.spell.CURAGA_V then
                curagaStarts = curagaStarts + 1
            end
        end)

        iroha:addListener('ABILITY_USE', 'HEALTHY_IROHA_ROLE', function(actor, target, ability)
            assert(actor:getID() == iroha:getID() and target:getID() == iroha:getID())
            firstAbility = firstAbility or ability:getID()
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 8 do
            xi.test.world:skipTime(1)
            if firstAbility then
                break
            end
        end

        iroha:removeListener('HEALTHY_IROHA_MAGIC')
        iroha:removeListener('HEALTHY_IROHA_ROLE')
        assert(firstAbility == xi.jobAbility.HASSO and iroha:hasStatusEffect(xi.effect.HASSO))
        assert(curagaStarts == 0 and onTarget(iroha, mob))
    end)

    local function checkIrohaCuraReportedHP(spellId, cost)
        local _, _, outsider, outsiderTrust, _, mob = curagaTargets(false, 4, 0)
        owner:setMaxHP(1000)
        setCuragaWound(owner, 70)
        val:setHP(val:getMaxHP() - 1)
        iroha:setHP(iroha:getMaxHP())
        iroha:setMP(70)
        for _, mod in ipairs({
            xi.mod.CONSERVE_MP, xi.mod.NO_SPELL_MP_DEPLETION, xi.mod.MP_COST_REDUCTION, xi.mod.WHITE_MAGIC_COST,
        }) do
            iroha:setMod(mod, 0)
        end

        local spell = assert(GetSpell(spellId), 'Cura fixture spell must exist')
        assert(iroha:isDevelopedTrust() and iroha:getMP() == 70 and spell:getMPCost() == cost)
        assert(not iroha:hasRecast(xi.recast.MAGIC, spellId))
        assert(iroha:checkDistance(owner) < spell:getRadius() and iroha:checkDistance(val) < spell:getRadius())

        local members = { owner, val, iroha, outsider, outsiderTrust }
        local before = {}
        for _, member in ipairs(members) do
            before[member:getID()] = member:getHP()
        end

        local starts, finishes = {}, {}
        iroha:addListener('MAGIC_START', 'IROHA_CURA_PACKET_START', function(actor, recipient, actionSpell)
            starts[#starts + 1] = curagaSnapshot(actor, recipient, actionSpell)
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_CURA_PACKET_FINISH', function(actor, recipient, actionSpell, action)
            finishes[#finishes + 1] = curagaSnapshot(actor, recipient, actionSpell, action, members)
        end)

        assert(owner.actions:hasTrustSpell(iroha, spellId) and owner.actions:useTrustSpell(iroha, iroha, spellId))
        xi.test.world:tickEntity(iroha)
        for _ = 1, 12 do
            xi.test.world:skipTime(1)
            if #finishes > 0 then
                break
            end
        end

        iroha:removeListener('IROHA_CURA_PACKET_START')
        iroha:removeListener('IROHA_CURA_PACKET_FINISH')

        local id = iroha:getID()
        assert(#starts == 1 and #finishes == 1, 'expected one native Cura start and completion')
        local start, finish = starts[1], finishes[1]
        assert(start.actor == id and start.target == id and start.spell == spellId and start.engaged and start.mp == 70)
        assert(finish.actor == id and finish.target == id and finish.spell == spellId)
        assert(finish.mpCost == cost and finish.mp == 70 - cost and finish.recast > 0)
        assert(iroha:getMP() == 70 - cost and iroha:hasRecast(xi.recast.MAGIC, spellId))

        local healthy = finish.recipients[id]
        assert(healthy.hp == before[id] and healthy.message == xi.msg.basic.MAGIC_RECOVERS_HP)
        assert(healthy.amount == 0, 'a full-HP caster must report zero recovered HP')
        local wounded, clipped = finish.recipients[owner:getID()], finish.recipients[val:getID()]
        local ownerGain = wounded.hp - before[owner:getID()]
        assert(ownerGain > 0 and wounded.amount == ownerGain and wounded.message ~= nil)
        assert(clipped.hp - before[val:getID()] == 1 and clipped.amount == 1 and clipped.message ~= nil)
        for _, member in ipairs({ outsider, outsiderTrust }) do
            local recipientId = member:getID()
            local result = finish.recipients[recipientId]
            assert(result.hp == before[recipientId] and result.amount == 0 and result.message == nil)
        end

        assert(onTarget(iroha, mob) and not owner:isEngaged())
    end

    it('reports actual Iroha Cura I recovery for healthy and wounded recipients', function()
        checkIrohaCuraReportedHP(xi.magic.spell.CURA, 30)
    end)

    it('reports actual Iroha Cura II recovery for healthy and wounded recipients', function()
        checkIrohaCuraReportedHP(xi.magic.spell.CURA_II, 45)
    end)

    local function banishgaEnemy(name, x, y)
        local mob = fixtureMob(name, x, 26, 55)
        assert(mob:isUndead())
        mob:setAggressive(false)
        mob:setMobMod(xi.mobMod.NO_DESPAWN, 1)
        mob:setBaseSpeed(0)
        local ox, oy, oz = owner:getXPos(), owner:getYPos(), owner:getZPos()
        mob:setPos(ox + x, oy + (y or 0), oz + 2)
        return mob
    end

    local function banishgaThreat(mob, member)
        mob:addBaseEnmity(member)
        mob:setEnmityActive(member, true)
        mob:setCE(member, 1000)
        local active = false
        for _, entry in ipairs(mob:getEnmityList()) do
            if entry.entity:getID() == member:getID() then
                active = entry.active and entry.ce > 0
            end
        end

        assert(active, 'the native mob must have active enmity on the party')
    end

    local function banishgaForeignClaim(mob, claimType)
        local outsider = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        outsider:setPos(mob:getXPos(), mob:getYPos(), mob:getZPos() - 1)
        mob:setMobMod(xi.mobMod.CLAIM_TYPE, claimType)
        mob:updateClaim(outsider)
        assert(mob:getMobMod(xi.mobMod.CLAIM_TYPE) == claimType)
        assert(outsider:hasClaim(mob) and not owner:hasClaim(mob))
        return outsider
    end

    local function circleBladePacketHits(skillId)
        local packets, packetHits = 0, {}
        for _, packet in ipairs(owner.packets:actionPackets()) do
            if
                packet.m_uID == val:getID() and
                packet.cmd_no == xi.action.category.WEAPONSKILL_FINISH and
                packet.cmd_arg == skillId
            then
                packets = packets + 1
                for _, target in ipairs(packet.target) do
                    assert(#target.result == 1 and not packetHits[target.m_uID])
                    packetHits[target.m_uID] = target.result[1].value
                end
            end
        end

        assert(packets == 1)
        return packetHits
    end

    it('lands modeled Valaineral Circle Blade on eligible collateral while preserving Sleep and foreign claim', function()
        local primary = fixtureMob('Ordinary_Circle_Blade_Primary', 0)
        local awake = fixtureMob('Ordinary_Circle_Blade_Awake', 3.75)
        local sleeping = fixtureMob('Ordinary_Circle_Blade_Sleep', 2)
        local foreign = fixtureMob('Ordinary_Circle_Blade_Foreign', -2)
        local outside = fixtureMob('Ordinary_Circle_Blade_Outside', 4.25)
        local mobs = { primary, awake, sleeping, foreign, outside }
        for _, mob in ipairs(mobs) do
            mob:setMobMod(xi.mobMod.NO_REST, 1)
        end

        owner:addSpell(xi.magic.spell.BLIND)
        owner:addSpell(xi.magic.spell.SLOW)
        playerSpell(awake, xi.magic.spell.STONE)
        assert(owner:hasClaim(awake), 'initial Stone must claim the awake collateral')
        playerSpell(outside, xi.magic.spell.BLIND)
        playerSpell(sleeping, xi.magic.spell.PARALYZE)
        assert(sleeping:addStatusEffect(xi.effect.SLEEP_I, { power = 1, duration = 120, origin = owner }))
        local outsider = banishgaForeignClaim(foreign, xi.claimType.EXCLUSIVE)
        playerSpell(primary, xi.magic.spell.SLOW)

        assert(onTarget(val, primary) and not owner:isEngaged() and val:canSee(primary, false))
        assert(owner:hasClaim(primary), 'final native pull must retain the primary claim')
        -- The later hostile pulls naturally release the owner's original claim.
        -- Native player-side area targeting still admits an unclaimed mob.
        assert(not owner:hasClaim(awake), 'earlier claim must expire after the native pull changes targets')
        assert(not outsider:hasClaim(awake), 'awake collateral must not belong to the outsider')
        banishgaThreat(awake, owner)
        assert(not owner:hasClaim(awake), 'active party enmity alone must not impose a claim')
        assert(foreign:getMobMod(xi.mobMod.CLAIM_TYPE) == xi.claimType.EXCLUSIVE, 'foreign control must remain exclusive')
        assert(outsider:hasClaim(foreign), 'outsider must retain the exclusive foreign claim')
        assert(not owner:hasClaim(foreign), 'party must have no claim on the exclusive foreign control')
        assert(primary:checkDistance(awake) < 4 and primary:checkDistance(sleeping) < 4)
        assert(primary:checkDistance(foreign) < 4 and primary:checkDistance(outside) > 4)
        assert(val:isDevelopedTrust() and val:getWeaponSkillType(xi.slot.MAIN) == xi.skill.SWORD)
        assert(val:getSkillLevel(xi.skill.SWORD) >= 150 and val:hasDevelopedTrustFencerWeapon())

        -- Keep native damage and TP return while making each contact deterministic.
        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)
        val:setMod(xi.mod.CONSERVE_TP, 0)
        val:setMod(xi.mod.WS_NO_DEPLETE, 0)
        local spent = 1000
        local effective = spent + val:getMod(xi.mod.TP_BONUS) + val:getMod(xi.mod.FENCER_TP_BONUS)
        assert(effective >= 1000 and effective < 2334, 'exercise the documented four-yalm TP band')

        local before = {}
        for _, mob in ipairs(mobs) do
            before[mob:getID()] = mob:getHP()
        end

        local primaryId, awakeId = primary:getID(), awake:getID()
        local skillId = xi.weaponskill.CIRCLE_BLADE
        local finish
        val:addListener('WEAPONSKILL_USE', 'ORDINARY_CIRCLE_BLADE_FINISH', function(actor, target, skill, tp, action)
            assert(not finish and actor:getID() == val:getID() and target:getID() == primaryId)
            assert(skill:getID() == skillId and tp == spent and action:getCategory() == xi.action.category.WEAPONSKILL_FINISH)
            local effects = {}
            for _, mob in ipairs(mobs) do
                local id = mob:getID()
                effects[id] = { damage = action:getParam(id), message = action:getMsg(id) }
            end

            finish = { effects = effects, tp = actor:getTP() }
        end)

        owner.packets:clear()
        val:setTP(spent)
        assert(owner.actions:useTrustWeaponskill(val, primary, skillId))
        for _ = 1, 8 do
            xi.test.world:skipTime(1)
            if finish then
                break
            end
        end

        val:removeListener('ORDINARY_CIRCLE_BLADE_FINISH')
        assert(finish and finish.tp > 0 and finish.tp < spent and val:getTP() == finish.tp)
        local packetHits = circleBladePacketHits(skillId)
        assert(packetHits[primaryId] and packetHits[awakeId])
        for _, mob in ipairs(mobs) do
            local id = mob:getID()
            local delta, effect = before[id] - mob:getHP(), finish.effects[id]
            if id == primaryId or id == awakeId then
                assert(delta > 0 and delta == effect.damage and delta == packetHits[id])
            else
                assert(delta == 0 and not effect.message and not packetHits[id])
            end
        end

        assert(sleeping:hasStatusEffect(xi.effect.SLEEP_I))
        assert(outsider:hasClaim(foreign), 'Circle Blade must not disturb the outsider claim')
        assert(not owner:hasClaim(foreign), 'Circle Blade must not take the exclusive claim for the party')
        assert(onTarget(val, primary) and not owner:isEngaged())
    end)

    it('chooses Circle Blade from Valaineral ordinary opening after his partner reaches 2000 TP', function()
        owner:clearTrusts()
        val = assert(owner:spawnTrust(xi.magic.spell.VALAINERAL))
        iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        assert(#owner:getPartyWithTrusts() == 3 and val:isDevelopedTrust())
        assert(val:getWeaponSkillType(xi.slot.MAIN) == xi.skill.SWORD and val:getSkillLevel(xi.skill.SWORD) >= 150)

        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        for index, trust in ipairs({ val, iroha }) do
            trust:setAutoAttackEnabled(false)
            trust:setBaseSpeed(0)
            trust:setPos(x + index * 0.5, y, z)
            trust:setMod(xi.mod.REGAIN, 0)
        end

        -- Observe Valaineral's complete native spawn setup. Iroha stays in the
        -- party as an inactive partner so no independent action can supply TP or resonance.
        iroha:removeAllGambits()
        iroha:setMobAbilityEnabled(false)
        iroha:setTP(0)
        val:setMod(xi.mod.CONSERVE_TP, 0)
        val:setMod(xi.mod.WS_NO_DEPLETE, 0)
        val:setMod(xi.mod.SAVETP, 0)
        owner:setMod(xi.mod.REGAIN, 0)

        local primary = fixtureMob('Ordinary_Circle_Blade_Opener', 0)
        primary:setAggressive(false)
        primary:setMobMod(xi.mobMod.NO_REST, 1)
        primary:setMobMod(xi.mobMod.NO_DESPAWN, 1)
        setHighestEnmity(primary, val)
        playerSpell(primary, xi.magic.spell.PARALYZE)
        assert(onTarget(val, primary) and val:canSee(primary, false) and not owner:isEngaged())
        assert(owner:hasClaim(primary) and not primary:isUndead())

        -- Let the full opening tank gambits settle with no weapon skill eligible.
        val:setTP(0)
        owner:setTP(1999)
        for _ = 1, 45 do
            xi.test.world:skipTime(1)
        end

        stub('xi.combat.physicalHitRate.getPhysicalHitRate', 1)
        stub('xi.combat.physical.isParried', false)
        stub('xi.combat.physical.isGuarded', false)
        stub('xi.combat.physical.isBlocked', false)
        local spent = 1000
        local primaryId = primary:getID()
        local skillId = xi.weaponskill.CIRCLE_BLADE
        local finish
        val:addListener('WEAPONSKILL_USE', 'ORDINARY_CIRCLE_BLADE_OPENER', function(actor, target, skill, tp, action)
            assert(actor:getID() == val:getID() and not finish)
            finish = {
                skillId    = skill:getID(),
                targetId   = target:getID(),
                category   = action:getCategory(),
                damage     = action:getParam(primaryId),
                tpSpent    = tp,
                tpLeft     = actor:getTP(),
                partnerTP  = owner:getTP(),
                resolvedId = actor:getLocalVar('MochiTrustGambitResolvedId'),
            }
        end)

        local function verifyCircleBladeOpening(hp)
            local packetHits = circleBladePacketHits(skillId)
            local damage = hp - primary:getHP()
            assert(finish.resolvedId == skillId and finish.targetId == primaryId)
            assert(finish.category == xi.action.category.WEAPONSKILL_FINISH and finish.partnerTP == 2000)
            assert(finish.tpSpent == spent and finish.tpLeft > 0 and finish.tpLeft < spent and val:getTP() == finish.tpLeft)
            assert(damage > 0 and damage == finish.damage and damage == packetHits[primaryId])
            assert(onTarget(val, primary) and not owner:isEngaged() and owner:hasClaim(primary))
            return damage
        end

        val:setMP(val:getMaxMP())
        val:setTP(spent)
        local holdHP = primary:getHP()
        for _ = 1, 12 do
            xi.test.world:skipTime(1)
        end

        assert(not finish and val:getTP() == spent and primary:getHP() == holdHP)
        assert(owner:getTP() == 1999 and iroha:getTP() == 0 and onTarget(val, primary))

        owner:setTP(2000)
        local outcomes = {}
        for attempt = 1, 64 do
            local seed = 123456 + attempt * 7919
            primary:delStatusEffect(xi.effect.SKILLCHAIN)
            assert(not primary:hasStatusEffect(xi.effect.SKILLCHAIN) and not primary:hasStatusEffect(xi.effect.CHAINBOUND))
            assert(onTarget(val, primary) and not owner:isEngaged() and owner:getTP() == 2000 and iroha:getTP() == 0)
            finish = nil
            owner.packets:clear()
            local hp = primary:getHP()
            val:setMP(val:getMaxMP())
            val:setTP(spent)
            xi.test.world:setSeed(seed)
            for _ = 1, 18 do
                xi.test.world:skipTime(1)
                if finish then
                    break
                end
            end

            outcomes[#outcomes + 1] = string.format('%d=%d', seed, finish and finish.skillId or 0)
            if finish and finish.skillId == skillId then
                local damage = verifyCircleBladeOpening(hp)
                val:removeListener('ORDINARY_CIRCLE_BLADE_OPENER')
                print(string.format('VAL_CIRCLE_OPENER|seed=%d|choices=%s|target=%d|damage=%d|tp=%d->%d|hold=1999|partner=2000',
                    seed, table.concat(outcomes, ','), primaryId, damage, spent, finish.tpLeft))
                return
            end

            assert(finish or val:getTP() == spent, 'incomplete non-Circle choice spent TP')
            val:setTP(0)
            for _ = 1, 4 do
                xi.test.world:skipTime(1)
            end
        end

        val:removeListener('ORDINARY_CIRCLE_BLADE_OPENER')
        error('no ordinary Circle Blade finish in bounded seed bank: ' .. table.concat(outcomes, ','))
    end)

    local function beginBanishga(config, primary)
        require('scripts/actions/spells/trust/valaineral').onMobSpawn(val)
        val:setMobMod(xi.mobMod.NO_MOVE, 1)
        val:setBaseSpeed(0)
        val:setMod(xi.mod.REFRESH, 0)
        val:setMod(xi.mod.MP_COST_REDUCTION, 0)
        val:setMod(xi.mod.CONSERVE_MP, 0)
        val:setTP(0)
        val:setMP(config.mp or val:getMaxMP())
        assert(val:isDevelopedTrust() and owner.actions:hasTrustSpell(val, xi.magic.spell.BANISHGA))
        assert(not owner.actions:hasTrustSpell(val, xi.magic.spell.BANISHGA_II))
        assert(onTarget(val, primary) and val:canSee(primary, false) and not owner:isEngaged())

        local function keepEffect(member, effect)
            if not member:hasStatusEffect(effect) then
                assert(member:addStatusEffect(effect, { power = 1, duration = 600, origin = owner }))
            end
        end

        -- Keep live native priorities in place without letting routine upkeep
        -- obscure the first eligible offensive choice in this fixture.
        for _, effect in ipairs({
            xi.effect.SENTINEL, xi.effect.MAJESTY, xi.effect.PALISADE, xi.effect.PROTECT,
            xi.effect.SHELL, xi.effect.REPRISAL, xi.effect.ENLIGHT, xi.effect.PHALANX,
        }) do
            keepEffect(val, effect)
        end

        keepEffect(primary, xi.effect.FLASH)
        for _, ability in ipairs({ xi.jobAbility.HOLY_CIRCLE, xi.jobAbility.PROVOKE }) do
            val:addRecast(xi.recast.ABILITY, GetAbility(ability):getRecastID(), 60)
        end

        -- Uriel's throttle uses the real clock. Leave its gambit installed.
        val:setLocalVar('[Gambit]LastUrielTime', GetSystemTime())
        if config.recast then
            val:addRecast(xi.recast.MAGIC, xi.magic.spell.BANISHGA, 60)
            assert(val:hasRecast(xi.recast.MAGIC, xi.magic.spell.BANISHGA))
        end

        if config.emergency then
            owner:setHP(math.floor(owner:getMaxHP() * 0.25))
        end

        if config.mpReserve then
            val:setMP(math.ceil(val:getMaxMP() * 0.74))
            assert(val:getMPP() < 75 and val:getMP() >= GetSpell(xi.magic.spell.BANISHGA):getMPCost())
        end

        if config.insufficientCost then
            val:setMod(xi.mod.MPP, 0)
            val:setMaxMP(50)
            val:setMP(40)
            assert(val:getMPP() >= 75 and val:getMP() < GetSpell(xi.magic.spell.BANISHGA):getMPCost())
        end

        return { focus = primary:getID(), hp = owner:getHP(), mp = val:getMP() }
    end

    local function addBanishgaObservation(primary, secondary, extra, opts)
        local types = { start = 'MAGIC_START', finish = 'MAGIC_USE', interrupt = 'MAGIC_INTERRUPTED' }
        local seen = { start = {}, finish = {}, interrupt = {} }
        for label, event in pairs(types) do
            val:addListener(event, 'ORDINARY_VAL_BANISHGA_' .. event, function(actor, target, spell, action)
                local row = { spell = spell:getID(), actor = actor:getID(), target = target:getID(), mp = actor:getMP() }
                if spell:getID() == xi.magic.spell.BANISHGA then
                    row.primaryHP = primary:getHP()
                    row.secondaryHP = secondary:getHP()
                    if label == 'finish' then
                        row.primaryDamage = action:getParam(primary:getID())
                        row.secondaryDamage = action:getParam(secondary:getID())
                        row.recast = action:getRecast()
                        if extra then
                            row.extraHit = action:getMsg(extra:getID()) ~= nil
                        end
                    end
                end

                table.insert(seen[label], row)
                if opts.trace then
                    print(string.format(
                        'VAL_BANISHGA_EVENT|phase=%s|spell=%d|actor=%d|target=%d|MP=%d|category=%d|primaryParam=%d|secondaryParam=%d',
                        label, row.spell, row.actor, row.target, row.mp, action:getCategory(),
                        action:getParam(primary:getID()), action:getParam(secondary:getID())
                    ))
                end

                if label == 'start' and row.spell == xi.magic.spell.BANISHGA then
                    if opts.enterDuringCast then
                        extra:setPos(primary:getXPos() + 5, primary:getYPos(), primary:getZPos())
                    elseif opts.leaveDuringCast then
                        secondary:setPos(primary:getXPos() + 11, primary:getYPos(), primary:getZPos())
                    end
                end
            end)
        end

        return seen, function()
            for _, event in pairs(types) do
                val:removeListener('ORDINARY_VAL_BANISHGA_' .. event)
            end
        end
    end

    local function prepareBanishgaEnemies(config)
        local primary = banishgaEnemy('Ordinary_Banishga_Primary', 0)
        local secondary = banishgaEnemy('Ordinary_Banishga_Secondary', config.secondaryX or 7, config.secondaryY)
        local extra
        if
            config.bystander or
            config.sleep or
            config.enterDuringCast or
            config.foreignBystander
        then
            extra = banishgaEnemy('Ordinary_Banishga_Extra', config.enterDuringCast and 13 or 5)
        end

        local outsider, outsiderExtra
        if config.secondaryClaim then
            outsider = banishgaForeignClaim(secondary, config.secondaryClaim)
        end

        if config.oneThreat then
            assert(#secondary:getEnmityList() == 0 and not owner:hasClaim(secondary))
        else
            banishgaThreat(secondary, val)
            assert(not owner:hasClaim(secondary), 'having active enmity alone does not impose a party claim')
        end

        if config.foreignBystander then
            outsiderExtra = banishgaForeignClaim(extra, xi.claimType.EXCLUSIVE)
        elseif config.bystander then
            assert(#extra:getEnmityList() == 0 and not owner:hasClaim(extra))
        end

        playerSpell(primary, xi.magic.spell.STONE)
        banishgaThreat(primary, owner)
        assert(owner:hasClaim(primary))
        if config.sleep then
            banishgaThreat(extra, owner)
            assert(extra:addStatusEffect(config.sleep, { power = 1, duration = 60, origin = owner }))
        end

        return primary, secondary, extra, outsider, outsiderExtra
    end

    local function traceBanishgaTick(tick, primary, secondary)
        local focus = val:getTarget()
        print(string.format(
            'VAL_BANISHGA_TICK|tick=%d|state=%s|focus=%d|primary=%d|MP=%d|MPP=%d|visible=%s|recast=%s|primaryHP=%d|secondaryHP=%d',
            tick, tostring(val:getCurrentAction()), focus and focus:getID() or 0, primary:getID(),
            val:getMP(), val:getMPP(), tostring(val:canSee(primary, false)),
            tostring(val:hasRecast(xi.recast.MAGIC, xi.magic.spell.BANISHGA)),
            primary:getHP(), secondary:getHP()
        ))
    end

    local function observeOrdinaryValBanishga(config)
        local primary, secondary, extra, outsider, outsiderExtra = prepareBanishgaEnemies(config)
        local setup = beginBanishga(config, primary)
        local secondaryHP = secondary:getHP()
        local extraHP = extra and extra:getHP()
        local observations, cleanup = addBanishgaObservation(primary, secondary, extra, config)
        if config.trace then
            traceBanishgaTick(0, primary, secondary)
        end

        for tick = 1, 10 do
            xi.test.world:skipTime(1)
            if config.trace then
                traceBanishgaTick(tick, primary, secondary)
            end

            if #observations.finish > 0 or #observations.interrupt > 0 then
                break
            end
        end

        cleanup()
        assert(onTarget(val, primary) and not owner:isEngaged())
        if config.oneThreat then
            assert(secondary:getHP() == secondaryHP and #secondary:getEnmityList() == 0 and not owner:hasClaim(secondary))
        elseif config.secondaryClaim == xi.claimType.EXCLUSIVE then
            assert(secondary:getHP() == secondaryHP and outsider:hasClaim(secondary) and not owner:hasClaim(secondary))
        end

        if extra then
            assert(extra:getHP() == extraHP and not owner:hasClaim(extra))
            if outsiderExtra then
                assert(outsiderExtra:hasClaim(extra))
            elseif config.bystander then
                assert(#extra:getEnmityList() == 0)
            end

            if config.sleep then
                assert(extra:hasStatusEffect(config.sleep))
            end
        end

        return observations, setup
    end

    local function verifyAutonomousBanishgaHit(observations, setup)
        assert(#observations.start == 1 and #observations.finish == 1 and #observations.interrupt == 0)
        local start, finish = observations.start[1], observations.finish[1]
        assert(start.spell == xi.magic.spell.BANISHGA and finish.spell == xi.magic.spell.BANISHGA)
        assert(start.actor == val:getID() and finish.actor == val:getID())
        assert(start.target == setup.focus and finish.target == setup.focus)
        assert(finish.primaryDamage > 0 and start.primaryHP - finish.primaryHP == finish.primaryDamage)
        assert(finish.secondaryDamage > 0 and start.secondaryHP - finish.secondaryHP == finish.secondaryDamage)
        assert(finish.mp == start.mp - 41 and finish.recast > 0 and not finish.extraHit)
        assert(val:hasRecast(xi.recast.MAGIC, xi.magic.spell.BANISHGA))
    end

    local function assertNoBanishga(observations)
        for _, rows in pairs(observations) do
            for _, row in ipairs(rows) do
                assert(row.spell ~= xi.magic.spell.BANISHGA)
            end
        end
    end

    local function verifyNoBanishga(observations, expected)
        assertNoBanishga(observations)
        assert(#observations.finish == 1 and observations.finish[1].spell == (expected or xi.magic.spell.BANISH_II),
            'prove active fallback instead of treating an idle fixture as a rejection')
    end

    local function verifyBanishgaInterrupted(observations)
        assert(#observations.start == 1 and observations.start[1].spell == xi.magic.spell.BANISHGA)
        assert(#observations.interrupt == 1 and observations.interrupt[1].spell == xi.magic.spell.BANISHGA)
        assert(#observations.finish == 0)
        assert(observations.start[1].primaryHP == observations.interrupt[1].primaryHP and
            observations.start[1].secondaryHP == observations.interrupt[1].secondaryHP and
            observations.start[1].mp == observations.interrupt[1].mp)
        assert(not val:hasRecast(xi.recast.MAGIC, xi.magic.spell.BANISHGA))
    end

    it('uses ordinary Valaineral Banishga on two awake native undead threats', function()
        local observations, setup = observeOrdinaryValBanishga({ secondaryX = 9.75, trace = true })
        verifyAutonomousBanishgaHit(observations, setup)
    end)

    it('holds ordinary Valaineral Banishga when the only nearby undead is idle', function()
        local observations = observeOrdinaryValBanishga({ oneThreat = true })
        verifyNoBanishga(observations)
    end)

    it('holds ordinary Valaineral Banishga around an awake unclaimed bystander', function()
        local observations = observeOrdinaryValBanishga({ bystander = true })
        verifyNoBanishga(observations)
    end)

    it('excludes an outsider exclusive mob as the second ordinary Valaineral Banishga threat', function()
        local observations = observeOrdinaryValBanishga({ secondaryClaim = xi.claimType.EXCLUSIVE })
        verifyNoBanishga(observations)
    end)

    it('leaves an outsider exclusive bystander untouched while ordinary Valaineral hits both threats', function()
        local observations, setup = observeOrdinaryValBanishga({ foreignBystander = true })
        verifyAutonomousBanishgaHit(observations, setup)
    end)

    it('allows ordinary Valaineral Banishga against a nonexclusive mob actively threatening the party', function()
        local observations, setup = observeOrdinaryValBanishga({ secondaryClaim = xi.claimType.NON_EXCLUSIVE })
        verifyAutonomousBanishgaHit(observations, setup)
    end)

    it('keeps Sleep I recipients out of ordinary Valaineral Banishga', function()
        local observations, setup = observeOrdinaryValBanishga({ sleep = xi.effect.SLEEP_I })
        verifyAutonomousBanishgaHit(observations, setup)
    end)

    it('keeps Sleep II recipients out of ordinary Valaineral Banishga', function()
        local observations, setup = observeOrdinaryValBanishga({ sleep = xi.effect.SLEEP_II })
        verifyAutonomousBanishgaHit(observations, setup)
    end)

    it('keeps Lullaby recipients out of ordinary Valaineral Banishga', function()
        local observations, setup = observeOrdinaryValBanishga({ sleep = xi.effect.LULLABY })
        verifyAutonomousBanishgaHit(observations, setup)
    end)

    it('holds ordinary Valaineral Banishga when a threat is outside the native splash radius', function()
        local observations = observeOrdinaryValBanishga({ secondaryX = 10.25 })
        verifyNoBanishga(observations)
    end)

    it('holds ordinary Valaineral Banishga outside the native splash height', function()
        local observations = observeOrdinaryValBanishga({ secondaryX = 0.25, secondaryY = 8.25 })
        verifyNoBanishga(observations)
    end)

    it('holds ordinary Valaineral Banishga when the reserve passes but native MP is insufficient', function()
        local observations, setup = observeOrdinaryValBanishga({ insufficientCost = true })
        assertNoBanishga(observations)
        assert(setup.mp == 40 and not val:hasRecast(xi.recast.MAGIC, xi.magic.spell.BANISHGA))
        local finish = observations.finish[1]
        if finish then
            local cost = GetSpell(finish.spell):getMPCost()
            assert(#observations.finish == 1 and finish.mp == val:getMP())
            assert(cost <= setup.mp and setup.mp - finish.mp == cost)
        else
            assert(val:getMP() == setup.mp)
        end
    end)

    it('holds ordinary Valaineral Banishga below its MP reserve', function()
        local observations = observeOrdinaryValBanishga({ mpReserve = true })
        verifyNoBanishga(observations)
    end)

    it('holds ordinary Valaineral Banishga during its active native recast', function()
        local observations = observeOrdinaryValBanishga({ recast = true })
        verifyNoBanishga(observations)
    end)

    it('chooses an urgent ordinary Valaineral Cure before Banishga', function()
        local observations, setup = observeOrdinaryValBanishga({ emergency = true })
        verifyNoBanishga(observations, xi.magic.spell.CURE_IV)
        assert(owner:getHP() > setup.hp)
    end)

    it('interrupts ordinary Valaineral Banishga when a bystander moves into its splash', function()
        local observations = observeOrdinaryValBanishga({ enterDuringCast = true })
        verifyBanishgaInterrupted(observations)
    end)

    it('interrupts ordinary Valaineral Banishga when its second threat leaves the splash', function()
        local observations = observeOrdinaryValBanishga({ leaveDuringCast = true })
        verifyBanishgaInterrupted(observations)
    end)

    local function placeDefenseRecipient(distance)
        local x, y, z = iroha:getXPos(), iroha:getYPos(), iroha:getZPos()
        for _, direction in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
            local scale = distance / math.sqrt(direction[1] ^ 2 + direction[2] ^ 2)
            owner:setPos(x + direction[1] * scale, y, z + direction[2] * scale)
            if iroha:canSee(owner, false) then
                assert(math.abs(iroha:checkDistance(owner) - distance) < 0.01)
                return
            end
        end

        error(string.format('fixture needs an unobstructed %d-yalm recipient', distance))
    end

    local function partyDefenseSetup(distance)
        local mob = fixtureMob('Ordinary_Iroha_Party_Defense', 0)
        playerSpell(mob, xi.magic.spell.PARALYZE)
        setHighestEnmity(mob, val)

        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        iroha:setPos(x, y, z + 1)
        val:setPos(x + 2, y, z + 1)
        placeDefenseRecipient(distance)
        for _, trust in ipairs({ iroha, val }) do
            trust:setMobMod(xi.mobMod.NO_MOVE, 1)
            trust:setBaseSpeed(0)
        end

        assert(iroha:isDevelopedTrust() and val:isDevelopedTrust() and #owner:getPartyWithTrusts() == 3)
        assert(iroha:canSee(mob, false) and onTarget(iroha, mob) and not owner:isEngaged())
        assert(GetSpell(xi.magic.spell.PROTECTRA_V):getRadius() == 10 and GetSpell(xi.magic.spell.SHELLRA_V):getRadius() == 10)

        for _, mod in ipairs({
            xi.mod.REFRESH, xi.mod.CONSERVE_MP, xi.mod.MP_COST_REDUCTION, xi.mod.NO_SPELL_MP_DEPLETION,
            xi.mod.FASTCAST, xi.mod.INSPIRATION_FAST_CAST, xi.mod.HASTE_MAGIC, xi.mod.HASTE_GEAR,
        }) do
            iroha:setMod(mod, 0)
        end

        iroha:setMaxMP(200)
        iroha:setMP(140)
        iroha:setTP(1500)
        assert(iroha:getMPP() == 70)
        for _, effect in ipairs({ xi.effect.HASSO, xi.effect.AFFLATUS_SOLACE, xi.effect.RERAISE, xi.effect.AUSPICE }) do
            assert(iroha:addStatusEffect(effect, { power = 1, duration = 300, origin = iroha }))
        end

        for _, member in ipairs({ owner, val, iroha }) do
            member:setHP(member:getMaxHP())
            assert(member:addStatusEffect(xi.effect.HASTE, { power = 1500, duration = 300, origin = owner }))
            assert(member:addStatusEffect(xi.effect.SHELL, { power = 2930, duration = 300, tier = 5, origin = owner }))
        end

        assert(iroha:addStatusEffect(xi.effect.PROTECT, { power = 220, duration = 300, tier = 5, origin = owner }))
        return mob
    end

    local function observePartyDefenseCasts(mob, seconds)
        local starts, finishes = {}, {}
        iroha:addListener('MAGIC_START', 'IROHA_PARTY_DEFENSE_START', function(actor, target, spell)
            table.insert(starts, { actor = actor:getID(), target = target:getID(), spell = spell:getID(), mp = actor:getMP() })
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_PARTY_DEFENSE_FINISH', function(actor, target, spell, action)
            table.insert(finishes, {
                actor = actor:getID(),
                target = target:getID(),
                spell = spell:getID(),
                mp = actor:getMP(),
                recast = action:getRecast(),
                ownerEffect = action:getParam(owner:getID()),
                valEffect = action:getParam(val:getID()),
                valMessage = action:getMsg(val:getID()),
            })
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, seconds do
            xi.test.world:skipTime(1)
            if #finishes > 0 then
                break
            end
        end

        iroha:removeListener('IROHA_PARTY_DEFENSE_START')
        iroha:removeListener('IROHA_PARTY_DEFENSE_FINISH')
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        return starts, finishes
    end

    local function applyNativeShieldBarrier()
        local equipment = {}
        local items =
        {
            { xi.item.NAEGLING, xi.slot.MAIN },
            { xi.item.ATROPHY_CHAPEAU_P3, xi.slot.HEAD },
            { xi.item.ATROPHY_TABARD_P3, xi.slot.BODY },
            { xi.item.ATROPHY_GLOVES_P3, xi.slot.HANDS },
            { xi.item.ATROPHY_TIGHTS_P3, xi.slot.LEGS },
            { xi.item.ATROPHY_BOOTS_P3, xi.slot.FEET },
        }
        for _, item in ipairs(items) do
            owner:addItem(item[1])
            table.insert(equipment, { index = assert(owner:getItemInvSlot(item[1], 1)), kind = item[2], container = xi.inv.INVENTORY })
        end

        owner.actions:equipSet(equipment)
        owner.actions:flushEquipmentBatch()
        for _, item in ipairs(items) do
            assert(owner:getEquipID(item[2]) == item[1], 'the RDM must legally equip every level 119 fixture piece')
        end

        assert(owner:getAverageItemLevel() == 119 and val:getLocalVar('MochiTrustJob99StatLevel') == 119)
        assert(val:getShieldDefense() == 130 and val:getMod(xi.mod.SHIELD_BARRIER) > 0)
        for _, member in ipairs({ owner, val, iroha }) do
            member:setHP(member:getMaxHP())
        end

        iroha:setMaxMP(200)
        iroha:setMP(140)
        assert(iroha:getMPP() == 70)
        val:setMP(val:getMaxMP())
        assert(owner.actions:useTrustSpell(val, val, xi.magic.spell.PROTECT_V))
        xi.test.world:tickEntity(val)
        xi.test.world:skipTime(5)
        local effect = assert(val:getStatusEffect(xi.effect.PROTECT))
        assert(effect:getTier() == 5 and effect:getPower() == 350 and effect:getOriginID() == val:getID())
        assert(not owner:hasStatusEffect(xi.effect.PROTECT))
    end

    local function defenseFamily(kind)
        if kind == xi.effect.PROTECT then
            return {
                xi.magic.spell.PROTECT, xi.magic.spell.PROTECT_II, xi.magic.spell.PROTECT_III,
                xi.magic.spell.PROTECT_IV, xi.magic.spell.PROTECT_V,
            }, { 20, 50, 90, 140, 220 }, xi.mod.DEF
        end

        return {
            xi.magic.spell.SHELL, xi.magic.spell.SHELL_II, xi.magic.spell.SHELL_III,
            xi.magic.spell.SHELL_IV, xi.magic.spell.SHELL_V,
        }, { 1055, 1641, 2188, 2617, 2930 }, xi.mod.DMGMAGIC
    end

    local function singlePartyDefenseSetup(kind, distance)
        local mob = partyDefenseSetup(distance)
        assert(val:addStatusEffect(xi.effect.PROTECT, { power = 220, duration = 300, tier = 5, origin = val }))
        if kind == xi.effect.SHELL then
            owner:delStatusEffect(xi.effect.SHELL)
            assert(owner:addStatusEffect(xi.effect.PROTECT, { power = 220, duration = 300, tier = 5, origin = val }))
        end

        return mob
    end

    local function verifyPartyDefenseCast(starts, finishes, spell, target, initialMP)
        assert(#starts == 1 and #finishes == 1, 'expected one native spell start and finish')
        local start, finish = starts[1], finishes[1]
        assert(start.actor == iroha:getID() and start.target == target:getID() and start.spell == spell)
        assert(finish.actor == iroha:getID() and finish.target == target:getID() and finish.spell == spell)
        assert(start.mp == initialMP and finish.mp == initialMP - GetSpell(spell):getMPCost())
        assert(finish.recast > 0 and iroha:hasRecast(xi.recast.MAGIC, spell))
        return finish
    end

    local function verifyDefenseEffect(target, kind, power, tier, source, duration)
        local effect = assert(target:getStatusEffect(kind), 'expected the native defensive status')
        assert(effect:getPower() == power and effect:getTier() == tier and effect:getOriginID() == source:getID())
        local expectedDuration = duration or 1800000
        assert(effect:getDuration() == expectedDuration and effect:getTimeRemaining() > 0,
            string.format('expected %dms of active defense, observed %dms', expectedDuration, effect:getDuration()))
    end

    local function checkSinglePartyDefense(kind, tier)
        local mob = singlePartyDefenseSetup(kind, 12)
        local spells, powers, modifier = defenseFamily(kind)
        for rank, spell in ipairs(spells) do
            assert(owner.actions:hasTrustSpell(iroha, spell) and not iroha:hasRecast(xi.recast.MAGIC, spell))
            if rank > tier then
                iroha:addRecast(xi.recast.MAGIC, spell, 60)
                assert(iroha:hasRecast(xi.recast.MAGIC, spell))
            end
        end

        local previousModifier = owner:getMod(modifier)
        local starts, finishes = observePartyDefenseCasts(mob, 8)
        local finish = verifyPartyDefenseCast(starts, finishes, spells[tier], owner, 140)
        assert(finish.ownerEffect == kind and finish.valEffect == 0 and finish.valMessage == nil,
            string.format('single-target packet owner param %s, collateral param %s, collateral message %s',
                tostring(finish.ownerEffect), tostring(finish.valEffect), tostring(finish.valMessage)))
        verifyDefenseEffect(owner, kind, powers[tier], tier, iroha)
        local delta = kind == xi.effect.PROTECT and powers[tier] or -powers[tier]
        assert(owner:getMod(modifier) == previousModifier + delta)
    end

    for tier = 1, 5 do
        it(string.format('proves Iroha party defense selects single Protect tier %d in combat', tier), function()
            checkSinglePartyDefense(xi.effect.PROTECT, tier)
        end)

        it(string.format('proves Iroha party defense selects single Shell tier %d in combat', tier), function()
            checkSinglePartyDefense(xi.effect.SHELL, tier)
        end)
    end

    it('proves Iroha party defense reserves MP below seventy percent', function()
        local mob = singlePartyDefenseSetup(xi.effect.PROTECT, 12)
        owner:delStatusEffect(xi.effect.SHELL)
        iroha:setMP(138)
        assert(iroha:getMPP() == 69 and GetSpell(xi.magic.spell.SHELL_V):getMPCost() < 138 and
            GetSpell(xi.magic.spell.PROTECT_V):getMPCost() < 138)
        local starts, finishes = observePartyDefenseCasts(mob, 8)
        assert(#starts == 0 and #finishes == 0 and iroha:getMP() == 138)
        assert(not owner:hasStatusEffect(xi.effect.PROTECT) and not owner:hasStatusEffect(xi.effect.SHELL))
    end)

    it('proves Iroha party defense yields to a needed combat Cure', function()
        local mob = singlePartyDefenseSetup(xi.effect.PROTECT, 12)
        owner:setHP(math.floor(owner:getMaxHP() * 0.35))
        local before = owner:getHP()
        assert(owner:getHPP() >= 30 and owner:getHPP() < 40 and owner:getMaxHP() - before >= 250)
        local starts, finishes = observePartyDefenseCasts(mob, 8)
        verifyPartyDefenseCast(starts, finishes, xi.magic.spell.CURE_IV, owner, 140)
        assert(owner:getHP() > before and not owner:hasStatusEffect(xi.effect.PROTECT))
    end)

    local function applyPartyDefense(target, kind)
        local power = kind == xi.effect.PROTECT and 220 or 2930
        assert(target:addStatusEffect(kind, { power = power, duration = 300, tier = 5, origin = target }))
    end

    it('proves Iroha party defense does not target a nearby unrelated player or retained KO', function()
        local mob = singlePartyDefenseSetup(xi.effect.PROTECT, 3)
        applyPartyDefense(owner, xi.effect.PROTECT)
        local outsider = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        outsider:setPos(owner:getXPos(), owner:getYPos(), owner:getZPos())
        assert(iroha:canSee(outsider, false) and iroha:checkDistance(outsider) < 10 and #owner:getPartyWithTrusts() == 3)
        for _, spell in ipairs({ xi.magic.spell.RAISE, xi.magic.spell.RAISE_II, xi.magic.spell.RAISE_III, xi.magic.spell.ARISE }) do
            iroha:addRecast(xi.recast.MAGIC, spell, 60)
        end

        val:setHP(0)
        xi.test.world:tickEntity(val)
        assert(val:isDead() and val:canReceiveTrustRaise() and #owner:getPartyWithTrusts() == 3)
        local starts, finishes = observePartyDefenseCasts(mob, 8)
        assert(#starts == 0 and #finishes == 0 and iroha:getMP() == 140)
        assert(not outsider:hasStatusEffect(xi.effect.PROTECT) and not outsider:hasStatusEffect(xi.effect.SHELL))
        assert(not val:hasStatusEffect(xi.effect.PROTECT) and not val:hasStatusEffect(xi.effect.SHELL))
    end)

    local function observeDefensePreservation(mob, kind, cast, expectedPower, heldPower, source, modifier)
        local start = xi.test.world:getStatusEffectStartTime(val, kind)
        local valMod = val:getMod(modifier)
        local remaining = assert(val:getStatusEffect(kind)):getTimeRemaining()
        local starts, finishes = observePartyDefenseCasts(mob, 10)
        local finish = verifyPartyDefenseCast(starts, finishes, cast, iroha, 140)
        assert(finish.ownerEffect == kind and finish.valEffect == 0 and finish.valMessage == xi.msg.basic.MAGIC_NO_EFFECT,
            string.format('group packet owner param %s, collateral param %s, collateral message %s',
                tostring(finish.ownerEffect), tostring(finish.valEffect), tostring(finish.valMessage)))
        verifyDefenseEffect(owner, kind, expectedPower, 5, iroha)
        verifyDefenseEffect(val, kind, heldPower, 5, source)
        assert(xi.test.world:getStatusEffectStartTime(val, kind) == start and val:getMod(modifier) == valMod)
        assert(assert(val:getStatusEffect(kind)):getTimeRemaining() < remaining)
    end

    it('proves Iroha party defense preserves the native 350 Protect while granting 220 to another recipient', function()
        local mob = partyDefenseSetup(3)
        applyNativeShieldBarrier()
        observeDefensePreservation(mob, xi.effect.PROTECT, xi.magic.spell.PROTECTRA_V, 220, 350, val, xi.mod.DEF)
    end)

    it('proves Iroha party defense preserves stronger player Shell while granting normal Shell to another recipient', function()
        local mob = singlePartyDefenseSetup(xi.effect.SHELL, 3)
        val:delStatusEffect(xi.effect.SHELL)
        val:addMod(xi.mod.ENHANCES_PROT_SHELL_RCVD, 1)
        owner:addSpell(xi.magic.spell.SHELL_V)
        playerSpell(val, xi.magic.spell.SHELL_V)
        val:delMod(xi.mod.ENHANCES_PROT_SHELL_RCVD, 1)
        verifyDefenseEffect(val, xi.effect.SHELL, 3125, 5, owner)
        assert(not owner:hasStatusEffect(xi.effect.SHELL))
        observeDefensePreservation(mob, xi.effect.SHELL, xi.magic.spell.SHELLRA_V, 2930, 3125, owner, xi.mod.DMGMAGIC)
    end)

    it('proves Iroha party defense leaves ordinary player Protect overwrite behavior unchanged', function()
        partyDefenseSetup(3)
        applyNativeShieldBarrier()
        owner:addSpell(xi.magic.spell.PROTECT_V)
        assert(owner:getMod(xi.mod.ENH_MAGIC_DURATION) == 20, 'the RDM Atrophy gloves supply the expected duration bonus')
        playerSpell(val, xi.magic.spell.PROTECT_V)
        verifyDefenseEffect(val, xi.effect.PROTECT, 220, 5, owner, 2160000)
    end)

    it('proves Iroha party defense leaves Valaineral Protect overwrite behavior unchanged', function()
        partyDefenseSetup(3)
        assert(val:getShieldDefense() == 0)
        assert(val:addStatusEffect(xi.effect.PROTECT, { power = 350, duration = 300, tier = 5, origin = owner }))
        assert(owner.actions:useTrustSpell(val, val, xi.magic.spell.PROTECT_V))
        xi.test.world:tickEntity(val)
        xi.test.world:skipTime(5)
        verifyDefenseEffect(val, xi.effect.PROTECT, 220, 5, val)
    end)

    local function prepareIrohaHagakure()
        local mob = fixtureMob('Ordinary_Iroha_Hagakure', 0)
        playerSpell(mob, xi.magic.spell.STONE)
        assert(onTarget(iroha, mob) and not owner:isEngaged())
        assert(iroha:isDevelopedTrust() and iroha:isWeaponTwoHanded() and iroha:getWeaponSkillType(xi.slot.MAIN) == xi.skill.POLEARM)
        assert(iroha:getJobPointLevel(xi.jp.HAGAKURE_EFFECT) == 20)
        for _, mod in ipairs({ xi.mod.TP_BONUS, xi.mod.SAVETP, xi.mod.CONSERVE_TP, xi.mod.REGAIN, xi.mod.INHIBIT_TP }) do
            iroha:setMod(mod, 0)
        end

        stub('xi.combat.magicHitRate.calculateResistRate', 1)
        xi.test.world:setSetting('map.TRUST_TP_MULTIPLIER', 1.0)
        iroha:setMobAbilityEnabled(true)
        local ability = xi.jobAbility.HAGAKURE
        local recast = GetAbility(ability):getRecastID()
        assert(owner.actions:hasTrustAbility(iroha, ability) and not iroha:hasRecast(xi.recast.ABILITY, recast))
        assert(owner.actions:useTrustAbility(iroha, iroha, ability))
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(3)
        assert(iroha:hasStatusEffect(xi.effect.HAGAKURE) and iroha:hasRecast(xi.recast.ABILITY, recast))
        assert(iroha:getMod(xi.mod.SAVETP) == 400 and iroha:getMod(xi.mod.TP_BONUS) == 1200)
        assert(iroha:getTP() == 0)
        return mob, recast
    end

    local function observeIrohaKyori(mob, expectedTP, nullified)
        local kyori = 3733
        assert(not mob:hasStatusEffect(xi.effect.SKILLCHAIN) and not mob:hasStatusEffect(xi.effect.CHAINBOUND))
        local hp = mob:getHP()
        local count = 0
        local damageDealt
        iroha:addListener('WEAPONSKILL_USE', 'IROHA_KYORI_HAGAKURE', function(actor, target, skill, spentTP, action, damage)
            assert(actor:getID() == iroha:getID() and target:getID() == mob:getID() and onTarget(actor, mob))
            assert(skill:getID() == kyori and skill:getPrimaryTargetID() == mob:getID() and spentTP == 3000)
            assert(action:getCategory() == xi.action.category.MOBABILITY_FINISH)
            assert(actor:getTP() == expectedTP and not actor:hasStatusEffect(xi.effect.HAGAKURE))
            assert(actor:getMod(xi.mod.SAVETP) == 0 and actor:getMod(xi.mod.TP_BONUS) == 0)
            count = count + 1
            damageDealt = damage
        end)

        -- Use the normal 3000-TP HIGHEST opener, with no forced weapon skill.
        iroha:setTP(3000)
        for _ = 1, 8 do
            xi.test.world:skipTime(1)
        end

        iroha:removeListener('IROHA_KYORI_HAGAKURE')
        assert(count == 1 and iroha:getTP() == expectedTP and not iroha:hasStatusEffect(xi.effect.HAGAKURE))
        assert(hp - mob:getHP() == damageDealt)
        if nullified then
            assert(damageDealt == 0)
        else
            assert(damageDealt > 0)
        end
    end

    it('uses Hagakure once across two ordinary Iroha Kyori attacks', function()
        local mob, recast = prepareIrohaHagakure()
        observeIrohaKyori(mob, 400, false)
        xi.test.world:skipTime(11)
        assert(iroha:hasRecast(xi.recast.ABILITY, recast))
        local normalTP = xi.combat.tp.getSingleMeleeHitTPReturn(iroha, false)
        assert(normalTP > 0 and normalTP < 400)
        observeIrohaKyori(mob, normalTP, false)
        assert(onTarget(iroha, mob) and not owner:isEngaged())
    end)

    it('consumes Hagakure without refund when Iroha Kyori is nullified', function()
        local mob = prepareIrohaHagakure()
        mob:setMod(xi.mod.NULL_MAGICAL_DAMAGE, 100)
        observeIrohaKyori(mob, 0, true)
    end)

    it('preserves Hagakure through rejected and interrupted Kyori and Rise from Ashes', function()
        local mob, recast = prepareIrohaHagakure()
        local kyori = 3733
        local health = mob:getHP()
        local starts, interrupts, finishes = 0, 0, 0
        iroha:addListener('WEAPONSKILL_STATE_ENTER', 'IROHA_HAGAKURE_START', function(_, id)
            assert(id == kyori)
            starts = starts + 1
        end)

        iroha:addListener('WEAPONSKILL_STATE_EXIT', 'IROHA_HAGAKURE_EXIT', function(_, id, completed)
            assert(id == kyori and not completed)
            interrupts = interrupts + 1
        end)

        iroha:addListener('WEAPONSKILL_USE', 'IROHA_HAGAKURE_FINISH', function()
            finishes = finishes + 1
        end)

        iroha:setTP(1000)
        assert(iroha:addStatusEffect(xi.effect.AMNESIA, { duration = 10, origin = mob }))
        iroha:useMobAbility(kyori, mob, 3000)
        xi.test.world:tickEntity(iroha)
        assert(starts == 0 and finishes == 0 and iroha:getTP() == 1000)
        assert(iroha:delStatusEffect(xi.effect.AMNESIA))

        -- Give the native signature a test-only ready window so a real Stun can interrupt it.
        iroha:useMobAbility(kyori, mob, 3000)
        xi.test.world:tickEntity(iroha)
        assert(starts == 1 and finishes == 0)
        assert(iroha:addStatusEffect(xi.effect.STUN, { duration = 10, origin = mob }))
        xi.test.world:skipTime(4)
        assert(interrupts == 1 and finishes == 0 and mob:getHP() == health)
        assert(iroha:hasStatusEffect(xi.effect.HAGAKURE))
        assert(iroha:getMod(xi.mod.SAVETP) == 400 and iroha:getMod(xi.mod.TP_BONUS) == 1200)
        assert(iroha:delStatusEffect(xi.effect.STUN))
        iroha:removeListener('IROHA_HAGAKURE_START')
        iroha:removeListener('IROHA_HAGAKURE_EXIT')
        iroha:removeListener('IROHA_HAGAKURE_FINISH')

        assert(owner:addStatusEffect(xi.effect.SLEEP_I, { duration = 30, origin = mob }))
        iroha:setTP(1000)
        iroha:useMobAbility(3738, iroha)
        xi.test.world:tickEntity(iroha)
        xi.test.world:skipTime(3)
        assert(not owner:hasStatusEffect(xi.effect.SLEEP_I) and owner:hasStatusEffect(xi.effect.STONESKIN))
        assert(iroha:getTP() == 0 and iroha:hasStatusEffect(xi.effect.HAGAKURE))
        assert(iroha:getMod(xi.mod.SAVETP) == 400 and iroha:getMod(xi.mod.TP_BONUS) == 1200)
        assert(iroha:hasRecast(xi.recast.ABILITY, recast) and onTarget(iroha, mob))
    end)

    local function curaFallbackContext(offset, mp, recast)
        local primary, secondary, outsider, outsiderTrust, _, mob = curagaTargets(false, offset, 0)
        for _, member in ipairs({ primary, secondary }) do
            member:setMaxHP(1000)
            setCuragaWound(member, 70)
            assert(member:getHPP() >= 55 and member:getHPP() < 65)
        end

        iroha:setHP(iroha:getMaxHP())
        iroha:setMP(mp)
        iroha:setTP(0)
        for _, mod in ipairs({
            xi.mod.CONSERVE_MP, xi.mod.NO_SPELL_MP_DEPLETION, xi.mod.MP_COST_REDUCTION, xi.mod.WHITE_MAGIC_COST,
        }) do
            iroha:setMod(mod, 0)
        end

        assert(iroha:getMP() == mp and iroha:canSee(mob, false) and onTarget(iroha, mob))
        assert(iroha:checkDistance(primary) < 10 and iroha:checkDistance(secondary) < 15)
        if recast then
            iroha:addRecast(xi.recast.MAGIC, xi.magic.spell.CURAGA, 60)
            assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.CURAGA))
        end

        return mob, { primary, secondary, iroha, outsider, outsiderTrust }
    end

    local function observeCuraFallback(mob, members)
        local starts, finishes = {}, {}
        iroha:addListener('MAGIC_START', 'IROHA_CURA_FALLBACK_START', function(actor, recipient, spell)
            starts[#starts + 1] = curagaSnapshot(actor, recipient, spell)
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_CURA_FALLBACK_FINISH', function(actor, recipient, spell, action)
            finishes[#finishes + 1] = curagaSnapshot(actor, recipient, spell, action, members)
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)

        for _ = 1, 14 do
            xi.test.world:skipTime(1)
            if #finishes > 0 then
                break
            end
        end

        iroha:removeListener('IROHA_CURA_FALLBACK_START')
        iroha:removeListener('IROHA_CURA_FALLBACK_FINISH')
        assert(onTarget(iroha, mob) and not owner:isEngaged(), 'party recovery must retain the ordinary enemy focus')
        assert(#starts == 1 and #finishes == 1, 'expected one native Iroha spell start and finish')
        return starts[1], finishes[1]
    end

    local function verifyCuraFallbackCast(start, finish, spell, primary, mp)
        local casterId, primaryId = iroha:getID(), primary:getID()
        assert(start.actor == casterId and start.target == primaryId and start.spell == spell and start.engaged,
            string.format('expected spell %d on ID %d, got %d on %d', spell, primaryId, start.spell, start.target))
        assert(finish.actor == casterId and finish.target == primaryId and finish.spell == spell)
        assert(start.mp == mp and finish.mp == mp - finish.mpCost and finish.recast > 0)
        assert(iroha:hasRecast(xi.recast.MAGIC, spell))
    end

    local function curaFallbackHP(members)
        local hp = {}
        for _, member in ipairs(members) do
            hp[member:getID()] = member:getHP()
        end

        return hp
    end

    local function verifyCuraRecipient(finish, member, hp, healed)
        local id = member:getID()
        local result = assert(finish.recipients[id])
        local gain = result.hp - hp[id]
        if healed then
            assert(gain > 0 and result.amount == gain and result.message ~= nil)
        else
            assert(gain == 0 and result.amount == 0 and result.message == nil)
        end
    end

    it('uses ordinary Iroha Cura III for two clustered wounds when affordable Curaga is on recast', function()
        local mob, members = curaFallbackContext(4, 70, true)
        assert(iroha:checkDistance(val) < GetSpell(xi.magic.spell.CURA_III):getRadius())
        assert(GetSpell(xi.magic.spell.CURAGA):getMPCost() <= 70 and GetSpell(xi.magic.spell.CURAGA_II):getMPCost() > 70)
        local hp = curaFallbackHP(members)
        local start, finish = observeCuraFallback(mob, members)
        verifyCuraFallbackCast(start, finish, xi.magic.spell.CURA_III, iroha, 70)
        assert(finish.mpCost == 60 and finish.mp == 10 and iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.CURAGA))
        verifyCuraRecipient(finish, owner, hp, true)
        verifyCuraRecipient(finish, val, hp, true)
        assert(owner:getHPP() >= 65 and val:getHPP() >= 65)
        local selfResult = assert(finish.recipients[iroha:getID()])
        assert(selfResult.hp == hp[iroha:getID()] and selfResult.amount == 0)
        verifyCuraRecipient(finish, members[4], hp, false)
        verifyCuraRecipient(finish, members[5], hp, false)
    end)

    it('keeps ordinary Iroha Curaga ahead of the Cura III fallback', function()
        local mob, members = curaFallbackContext(4, 70, false)
        local hp = curaFallbackHP(members)
        local start, finish = observeCuraFallback(mob, members)
        verifyCuraFallbackCast(start, finish, xi.magic.spell.CURAGA, owner, 70)
        assert(finish.mpCost == 60 and finish.mp == 10)
        verifyCuraRecipient(finish, owner, hp, true)
        verifyCuraRecipient(finish, val, hp, true)
    end)

    local function checkCuraFallbackSingleTarget(offset, urgent)
        local mob, members = curaFallbackContext(offset, 70, true)
        if urgent then
            owner:setHP(math.floor(owner:getMaxHP() * 0.50))
            assert(owner:getHPP() == 50)
            setCuragaWound(iroha, 50)
            assert(iroha:getHPP() >= 55 and iroha:getHPP() < 65 and val:getHPP() >= 55 and val:getHPP() < 65)
            assert(iroha:checkDistance(val) < GetSpell(xi.magic.spell.CURA_III):getRadius())
            iroha:addRecast(xi.recast.MAGIC, xi.magic.spell.CURE_III, 60)
            assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.CURE_III))
        else
            assert(iroha:checkDistance(val) > GetSpell(xi.magic.spell.CURA_III):getRadius())
        end

        local hp = curaFallbackHP(members)
        local start, finish = observeCuraFallback(mob, members)
        local expected = urgent and xi.magic.spell.CURE_II or xi.magic.spell.CURE_III
        verifyCuraFallbackCast(start, finish, expected, owner, 70)
        verifyCuraRecipient(finish, owner, hp, true)
        verifyCuraRecipient(finish, val, hp, false)
        if urgent then
            verifyCuraRecipient(finish, iroha, hp, false)
        end
    end

    it('keeps ordinary Iroha Cure III when the second wound is outside Cura III radius', function()
        checkCuraFallbackSingleTarget(11, false)
    end)

    it('keeps ordinary Iroha urgent single-target Cure II ahead of Cura III', function()
        checkCuraFallbackSingleTarget(4, true)
    end)

    local function placeCuraReservationHealer(healer, radius)
        local x, y, z = iroha:getXPos(), iroha:getYPos(), iroha:getZPos()
        for _, direction in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
            local scale = (radius + 2) / math.sqrt(direction[1] ^ 2 + direction[2] ^ 2)
            healer:setPos(x + direction[1] * scale, y, z + direction[2] * scale)
            if healer:checkDistance(val) < 15 and healer:canSee(val, false) then
                return
            end
        end

        error('fixture needs a healer outside Cura radius with line of sight to Valaineral')
    end

    it('keeps ordinary Iroha Cura III off when the second wound has a pending native Cure', function()
        local mob, members = curaFallbackContext(4, 70, true)
        local healer = assert(owner:spawnTrust(xi.magic.spell.KUPIPI))
        healer:removeAllGambits()
        healer:setAutoAttackEnabled(false)
        healer:setMobAbilityEnabled(false)
        healer:setMobMod(xi.mobMod.NO_MOVE, 1)
        healer:setBaseSpeed(0)
        local radius = GetSpell(xi.magic.spell.CURA_III):getRadius()
        assert(radius == 10)
        placeCuraReservationHealer(healer, radius)
        setCuragaWound(healer, 50)
        healer:setMod(xi.mod.REGEN, 0)
        healer:setMod(xi.mod.FASTCAST, -100)
        healer:setMod(xi.mod.CURE_CAST_TIME, 0)
        healer:setMod(xi.mod.UFASTCAST, 0)
        healer:setMod(xi.mod.QUICK_MAGIC, 0)
        local pending, observedPending, observedOutsideWound = false, false, false
        healer:addListener('MAGIC_START', 'CURA_PENDING_START', function(_, target, spell)
            pending = target:getID() == val:getID() and spell:getID() == xi.magic.spell.CURE_IV
        end)

        healer:addListener('MAGIC_USE', 'CURA_PENDING_FINISH', function()
            pending = false
        end)

        iroha:addListener('MAGIC_START', 'CURA_PENDING_OBSERVE', function()
            observedPending = pending
            local healerDistance = iroha:checkDistance(healer)
            observedOutsideWound =
                healerDistance > radius and healerDistance < 15 and
                healer:getHPP() >= 55 and healer:getHPP() < 65 and healer:getMaxHP() - healer:getHP() >= 150
        end)

        assert(owner.actions:hasTrustSpell(healer, xi.magic.spell.CURE_IV))
        assert(owner.actions:useTrustSpell(healer, val, xi.magic.spell.CURE_IV))
        xi.test.world:tickEntity(healer)
        assert(pending and #owner:getPartyWithTrusts() == 4)
        assert(iroha:checkDistance(owner) < radius and iroha:checkDistance(val) < radius)
        assert(iroha:checkDistance(healer) > radius and iroha:checkDistance(healer) < 15)
        assert(iroha:getHP() == iroha:getMaxHP() and iroha:canSee(mob, false) and onTarget(iroha, mob))
        local hp = curaFallbackHP(members)
        local start, finish = observeCuraFallback(mob, members)
        iroha:removeListener('CURA_PENDING_OBSERVE')
        healer:removeListener('CURA_PENDING_START')
        healer:removeListener('CURA_PENDING_FINISH')
        assert(observedPending, 'Iroha must choose before the reserved cast completes')
        assert(observedOutsideWound, 'the second unreserved wound must remain outside the Cura radius')
        verifyCuraFallbackCast(start, finish, xi.magic.spell.CURE_III, owner, 70)
        verifyCuraRecipient(finish, owner, hp, true)
        assert(finish.recipients[val:getID()].message == nil and finish.recipients[val:getID()].amount == 0)
    end)

    local function esunaContext(offset, stance, mp)
        local _, _, outsider, outsiderTrust, _, mob = curagaTargets(false, offset, 0)
        local members = { owner, val, iroha, outsider, outsiderTrust }
        for _, member in ipairs(members) do
            member:setHP(member:getMaxHP())
        end

        iroha:setMP(mp)
        iroha:setTP(0)
        for _, mod in ipairs({
            xi.mod.CONSERVE_MP, xi.mod.NO_SPELL_MP_DEPLETION, xi.mod.MP_COST_REDUCTION, xi.mod.WHITE_MAGIC_COST,
        }) do
            iroha:setMod(mod, 0)
        end

        assert(iroha:addStatusEffect(stance, { duration = 120, origin = iroha }))
        local radius = GetSpell(xi.magic.spell.ESUNA):getRadius()
        assert(radius == 10 and iroha:checkDistance(owner) < radius)
        assert(iroha:checkDistance(outsider) < radius and iroha:checkDistance(outsiderTrust) < radius)
        assert(iroha:hasStatusEffect(stance) and iroha:getMP() == mp and onTarget(iroha, mob))
        assert(owner.actions:hasTrustSpell(iroha, xi.magic.spell.ESUNA))
        return mob, members, radius
    end

    local function esunaAilment(effect, members)
        for _, member in ipairs(members) do
            assert(member:addStatusEffect(effect, { power = 10, tick = 3, duration = 120, origin = owner }))
            assert(member:hasStatusEffect(effect))
        end
    end

    local function checkIrohaEsunaChoice(mob, members, spellId, eligibleTargets, mp)
        local starts, finishes = {}, {}
        iroha:addListener('MAGIC_START', 'IROHA_ESUNA_START', function(actor, target, spell)
            starts[#starts + 1] = curagaSnapshot(actor, target, spell)
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_ESUNA_FINISH', function(actor, target, spell, action)
            finishes[#finishes + 1] = curagaSnapshot(actor, target, spell, action, members)
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 14 do
            xi.test.world:skipTime(1)
            if #finishes > 0 then
                break
            end
        end

        iroha:removeListener('IROHA_ESUNA_START')
        iroha:removeListener('IROHA_ESUNA_FINISH')
        assert(#starts == 1 and #finishes == 1, 'expected one ordinary Iroha cleanse')
        local start, finish = starts[1], finishes[1]
        local matched = false
        for _, target in ipairs(eligibleTargets) do
            if start.target == target:getID() then
                matched = true
            end
        end

        assert(matched and start.target == finish.target)
        assert(start.spell == spellId and finish.spell == spellId,
            string.format('expected native cleanse %d, started %d and completed %d', spellId, start.spell, finish.spell))
        assert(start.actor == iroha:getID() and finish.actor == start.actor and start.engaged)
        assert(start.mp == mp and finish.mp == mp - finish.mpCost and finish.recast > 0)
        assert(iroha:hasRecast(xi.recast.MAGIC, spellId) and onTarget(iroha, mob) and not owner:isEngaged())
        if spellId == xi.magic.spell.ESUNA then
            assert(finish.mpCost == 24)
            for _, outsider in ipairs({ members[4], members[5] }) do
                local recipient = finish.recipients[outsider:getID()]
                assert(recipient.message == nil and recipient.amount == 0)
            end
        end

        return finish
    end

    it('uses ordinary Iroha Esuna for shared Poison under Solace and excludes outsiders', function()
        local mob, members, radius = esunaContext(4, xi.effect.AFFLATUS_SOLACE, 24)
        assert(iroha:checkDistance(val) < radius)
        esunaAilment(xi.effect.POISON, members)
        local finish = checkIrohaEsunaChoice(mob, members, xi.magic.spell.ESUNA, { iroha }, 24)
        for _, ally in ipairs({ owner, val, iroha }) do
            assert(not ally:hasStatusEffect(xi.effect.POISON))
            local recipient = finish.recipients[ally:getID()]
            assert(recipient.message ~= nil and recipient.amount == xi.effect.POISON)
        end

        assert(members[4]:hasStatusEffect(xi.effect.POISON) and members[5]:hasStatusEffect(xi.effect.POISON))
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_SOLACE) and not iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY))
    end)

    it('uses ordinary Iroha Esuna for two shared ailments under existing Misery', function()
        local mob, members, radius = esunaContext(4, xi.effect.AFFLATUS_MISERY, 70)
        assert(iroha:checkDistance(val) < radius)
        esunaAilment(xi.effect.POISON, members)
        esunaAilment(xi.effect.SLOW, members)
        checkIrohaEsunaChoice(mob, members, xi.magic.spell.ESUNA, { iroha }, 70)
        for _, ally in ipairs({ owner, val, iroha }) do
            assert(not ally:hasStatusEffect(xi.effect.POISON) and not ally:hasStatusEffect(xi.effect.SLOW))
        end

        assert(members[4]:hasStatusEffect(xi.effect.POISON) and members[5]:hasStatusEffect(xi.effect.SLOW))
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY) and not iroha:hasStatusEffect(xi.effect.AFFLATUS_SOLACE))
    end)

    it('keeps Iroha Erase instead of Esuna for a shared Slow under Solace', function()
        local mob, members = esunaContext(4, xi.effect.AFFLATUS_SOLACE, 70)
        esunaAilment(xi.effect.SLOW, { owner, iroha })
        checkIrohaEsunaChoice(mob, members, xi.magic.spell.ERASE, { owner }, 70)
        assert(not owner:hasStatusEffect(xi.effect.SLOW) and iroha:hasStatusEffect(xi.effect.SLOW))
        assert(not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ESUNA))
    end)

    it('keeps Iroha Poisona when the caster has no matching ailment', function()
        local mob, members = esunaContext(4, xi.effect.AFFLATUS_MISERY, 70)
        esunaAilment(xi.effect.POISON, { owner })
        checkIrohaEsunaChoice(mob, members, xi.magic.spell.POISONA, { owner }, 70)
        assert(not owner:hasStatusEffect(xi.effect.POISON) and not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ESUNA))
    end)

    it('keeps Iroha Poisona when a shared ailment is outside the native Esuna radius', function()
        local mob, members, radius = esunaContext(11, xi.effect.AFFLATUS_SOLACE, 70)
        local distance = iroha:checkDistance(val)
        assert(distance > radius and distance < 15)
        esunaAilment(xi.effect.POISON, { val, iroha, members[4], members[5] })
        local finish = checkIrohaEsunaChoice(mob, members, xi.magic.spell.POISONA, { val, iroha }, 70)
        local target = finish.target == val:getID() and val or iroha
        assert(not target:hasStatusEffect(xi.effect.POISON) and not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ESUNA))
        assert(members[4]:hasStatusEffect(xi.effect.POISON) and members[5]:hasStatusEffect(xi.effect.POISON))
    end)

    it('keeps Iroha Poisona if an Esuna roll could help only its caster', function()
        local mob, members = esunaContext(4, xi.effect.AFFLATUS_SOLACE, 70)
        esunaAilment(xi.effect.POISON, { owner, iroha })
        esunaAilment(xi.effect.FLASH, { iroha })
        checkIrohaEsunaChoice(mob, members, xi.magic.spell.POISONA, { owner }, 70)
        assert(not owner:hasStatusEffect(xi.effect.POISON) and iroha:hasStatusEffect(xi.effect.FLASH))
        assert(not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ESUNA))
    end)

    it('keeps Iroha Poisona when affordable Esuna is on recast', function()
        local mob, members = esunaContext(4, xi.effect.AFFLATUS_SOLACE, 70)
        esunaAilment(xi.effect.POISON, { owner, iroha })
        iroha:addRecast(xi.recast.MAGIC, xi.magic.spell.ESUNA, 60)
        assert(iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ESUNA))
        checkIrohaEsunaChoice(mob, members, xi.magic.spell.POISONA, { owner }, 70)
        assert(not owner:hasStatusEffect(xi.effect.POISON) and iroha:hasStatusEffect(xi.effect.POISON))
    end)

    it('keeps Iroha Poisona when Esuna is one MP out of reach', function()
        local mob, members = esunaContext(4, xi.effect.AFFLATUS_SOLACE, 23)
        esunaAilment(xi.effect.POISON, { owner, iroha })
        checkIrohaEsunaChoice(mob, members, xi.magic.spell.POISONA, { owner }, 23)
        assert(not owner:hasStatusEffect(xi.effect.POISON) and iroha:hasStatusEffect(xi.effect.POISON))
        assert(not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ESUNA))
    end)

    it('preserves Iroha single-target cleansing while a second Trust is removing the Esuna overlap', function()
        local mob, members = esunaContext(4, xi.effect.AFFLATUS_MISERY, 70)
        esunaAilment(xi.effect.SLOW, { val, iroha })
        esunaAilment(xi.effect.POISON, { owner })
        local healer = assert(owner:spawnTrust(xi.magic.spell.KUPIPI))
        healer:removeAllGambits()
        healer:setAutoAttackEnabled(false)
        healer:setMobAbilityEnabled(false)
        healer:setMobMod(xi.mobMod.NO_MOVE, 1)
        healer:setBaseSpeed(0)
        healer:setPos(val:getXPos(), val:getYPos(), val:getZPos() + 1)
        healer:setMod(xi.mod.FASTCAST, -100)
        healer:setMod(xi.mod.UFASTCAST, 0)
        healer:setMod(xi.mod.QUICK_MAGIC, 0)
        local pending, observedPending = false, false
        healer:addListener('MAGIC_START', 'ESUNA_PENDING_START', function(_, target, spell)
            pending = target:getID() == val:getID() and spell:getID() == xi.magic.spell.ERASE
        end)

        healer:addListener('MAGIC_USE', 'ESUNA_PENDING_FINISH', function()
            pending = false
        end)

        iroha:addListener('MAGIC_START', 'ESUNA_PENDING_OBSERVE', function()
            observedPending = pending and val:hasStatusEffect(xi.effect.SLOW)
        end)

        assert(owner.actions:hasTrustSpell(healer, xi.magic.spell.ERASE))
        assert(owner.actions:useTrustSpell(healer, val, xi.magic.spell.ERASE))
        xi.test.world:tickEntity(healer)
        assert(pending and iroha:checkDistance(val) < GetSpell(xi.magic.spell.ESUNA):getRadius())
        checkIrohaEsunaChoice(mob, members, xi.magic.spell.POISONA, { owner }, 70)
        assert(observedPending, 'the other native cleanse must still be pending at Iroha choice')
        assert(not owner:hasStatusEffect(xi.effect.POISON) and iroha:hasStatusEffect(xi.effect.SLOW))
        iroha:removeListener('ESUNA_PENDING_OBSERVE')
        healer:removeListener('ESUNA_PENDING_START')
        healer:removeListener('ESUNA_PENDING_FINISH')
    end)

    it('uses Iroha urgent Cure II before shared Esuna when both cost the last 24 MP', function()
        local mob, members = esunaContext(4, xi.effect.AFFLATUS_SOLACE, 24)
        owner:setMaxHP(1000)
        owner:setHP(390)
        assert(owner:getHPP() == 39 and owner:getMaxHP() - owner:getHP() >= 60)
        local before = owner:getHP()
        esunaAilment(xi.effect.POISON, { val, iroha })
        assert(iroha:checkDistance(val) < GetSpell(xi.magic.spell.ESUNA):getRadius())
        assert(GetSpell(xi.magic.spell.CURE_II):getMPCost() == 24 and GetSpell(xi.magic.spell.CURE_IV):getMPCost() > 24)
        local finish = checkIrohaEsunaChoice(mob, members, xi.magic.spell.CURE_II, { owner }, 24)
        local recovery = finish.recipients[owner:getID()]
        assert(owner:getHP() > before and recovery.amount == owner:getHP() - before and finish.mp == 0)
        assert(val:hasStatusEffect(xi.effect.POISON) and iroha:hasStatusEffect(xi.effect.POISON))
        assert(not iroha:hasRecast(xi.recast.MAGIC, xi.magic.spell.ESUNA))
    end)
end)
