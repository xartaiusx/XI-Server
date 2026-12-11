-----------------------------------
-- Exercise ordinary Iroha II Banish choices without replacing her role gambits.
-----------------------------------
describe('Iroha II ordinary Banish AI', function()
    local owner
    local val
    local iroha
    local targets
    local banishSpells = { xi.magic.spell.BANISH, xi.magic.spell.BANISH_II, xi.magic.spell.BANISH_III }

    local function onTarget(actor, target)
        local current = actor:getTarget()
        return actor:isEngaged() and current and current:getID() == target:getID()
    end

    before_each(function()
        xi.test.world:setSetting('main.ENABLE_MOCHIRII_TWILLS_TRUST_GAMEPLAY', true)
        xi.test.world:setSetting('main.ENABLE_TRUST_SHARED_TARGETING', true)
        xi.test.world:setSetting('main.ENABLE_TRUST_DEFENSIVE_MODE', true)
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
        xi.test.world:setSeed(123456)
        targets = {}

        owner = xi.test.world:spawnPlayer({ name = 'Twills', zone = xi.zone.WEST_RONFAURE, job = xi.job.RDM, level = 99 })
        owner:setGMLevel(5)
        owner:setVisibleGMLevel(0)
        owner:setCharVar('MochiriiTrustAllianceAccess', 1)
        assert(owner.actions:prepareSoloTrustParty() and owner:canUseTwillsTrustGameplay())
        owner:setUnkillable(true)
        owner:addSpell(xi.magic.spell.STONE)
        val = assert(owner:spawnTrust(xi.magic.spell.VALAINERAL))
        iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        assert(#owner:getPartyWithTrusts() == 3 and iroha:isDevelopedTrust())
        assert(iroha:getMainJob() == xi.job.SAM and iroha:getSubJob() == xi.job.WHM)
        assert(iroha:getMainLvl() == 99 and iroha:getSubLvl() == 99)

        for index, trust in ipairs({ val, iroha }) do
            trust:removeAllGambits()
            trust:setAutoAttackEnabled(false)
            trust:setMobAbilityEnabled(false)
            trust:setMobMod(xi.mobMod.NO_MOVE, 1)
            trust:setBaseSpeed(0)
            trust:setPos(owner:getXPos() + index * 0.5, owner:getYPos(), owner:getZPos())
        end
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
            assert(not GetEntityByID(id, nil, true), 'retire the exact synthetic Banish target')
        end
    end)

    local function pullEnemy(undead)
        local mob = assert(owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = 'Iroha_Ordinary_Banish_Target',
            groupId              = undead and 26 or 5,
            groupZoneId          = undead and 55 or 154,
            minLevel             = 99,
            maxLevel             = 99,
            respawn              = 0,
            releaseIdOnDisappear = true,
        }))
        targets[#targets + 1] = mob:getID()
        SpawnMob(mob:getID())
        assert(mob:isUndead() == undead)
        mob:setMaxHP(1000000)
        mob:setHP(1000000)
        mob:setUnkillable(true)
        mob:setAggressive(false)
        mob:setAutoAttackEnabled(false)
        mob:setRangedAttackEnabled(false)
        mob:setMagicCastingEnabled(false)
        mob:setMobAbilityEnabled(false)
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setMobMod(xi.mobMod.NO_DESPAWN, 1)
        mob:setMobMod(xi.mobMod.NO_REST, 1)
        mob:setDropID(0)
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        mob:setPos(x, y, z + 2)
        assert(owner.entities:moveTo(mob))
        owner:setPos(x, y, z)

        -- Resolve a native owner pull before installing the ordinary Iroha priorities.
        stub('xi.combat.magicHitRate.calculateResistRate', 1)
        local pullFinished = false
        owner:addListener('MAGIC_USE', 'IROHA_BANISH_OWNER_PULL', function(actor, recipient, spell)
            pullFinished = actor:getID() == owner:getID() and recipient:getID() == mob:getID() and spell:getID() == xi.magic.spell.STONE
        end)

        owner.actions:useSpell(mob, xi.magic.spell.STONE)
        xi.test.world:tickEntity(owner)
        xi.test.world:skipTime(8)
        xi.test.world:skipTime(3)
        owner:removeListener('IROHA_BANISH_OWNER_PULL')
        assert(pullFinished, 'native Stone must resolve on the setup enemy')
        assert(onTarget(iroha, mob) and not owner:isEngaged(), 'the native pull must focus Iroha without owner melee')
        assert(owner:hasClaim(mob), 'the native Stone pull must claim the setup enemy')
        return mob
    end

    local function observe(options)
        options = options or {}
        local mob = pullEnemy(not options.nonUndead)

        -- Keep the tank and all maintenance priorities intact, but already satisfied.
        for _, member in ipairs({ owner, val, iroha }) do
            for _, effect in ipairs({ xi.effect.PROTECT, xi.effect.SHELL, xi.effect.HASTE, xi.effect.REGEN }) do
                assert(member:addStatusEffect(effect, { power = 1, duration = 600, origin = owner }))
            end

            mob:addBaseEnmity(member)
            mob:setEnmityActive(member, true)
            local hate = member:getID() == val:getID() and 30000 or 0
            mob:setCE(member, hate)
            mob:setVE(member, hate)
        end

        local stance = options.misery and xi.effect.AFFLATUS_MISERY or xi.effect.AFFLATUS_SOLACE
        for _, effect in ipairs({ xi.effect.HASSO, stance, xi.effect.RERAISE, xi.effect.AUSPICE }) do
            assert(iroha:addStatusEffect(effect, { power = 1, duration = 600, origin = iroha }))
        end

        if not options.meditateReady then
            local recast = GetAbility(xi.jobAbility.MEDITATE):getRecastID()
            iroha:addRecast(xi.recast.ABILITY, recast, 60)
            assert(iroha:hasRecast(xi.recast.ABILITY, recast))
        end

        for _, mod in ipairs({
            xi.mod.REFRESH, xi.mod.REGAIN, xi.mod.REGEN, xi.mod.CONSERVE_MP, xi.mod.MP_COST_REDUCTION,
            xi.mod.NO_SPELL_MP_DEPLETION, xi.mod.FASTCAST, xi.mod.QUICK_MAGIC, xi.mod.INSPIRATION_FAST_CAST,
            xi.mod.HASTE_MAGIC, xi.mod.HASTE_GEAR, xi.mod.WHITE_MAGIC_RECAST,
        }) do
            iroha:setMod(mod, 0)
        end

        iroha:setMaxMP(options.insufficientMP and 16 or 200)
        iroha:setMP(options.insufficientMP and 12 or options.mp or 150)
        iroha:setMaxHP(2000)
        iroha:setHP((options.hpp or 100) * 20)
        iroha:setTP(options.tp or 999)
        mob:setTP(options.enemyTP or 3000)
        for rank, spellId in ipairs(banishSpells) do
            assert(owner.actions:hasTrustSpell(iroha, spellId))
            if rank > (options.tier or 3) then
                iroha:addRecast(xi.recast.MAGIC, spellId, 60)
                assert(iroha:hasRecast(xi.recast.MAGIC, spellId))
            end
        end

        if options.skillchain then
            assert(mob:addStatusEffect(xi.effect.SKILLCHAIN, {
                icon     = 0,
                power    = xi.skillchainType.INDURATION,
                tier     = 0,
                duration = 60,
                origin   = owner,
            }))
        end

        if options.sleep then
            assert(mob:addStatusEffect(options.sleep, { power = 1, duration = 60, origin = owner }))
        end

        if options.urgent then
            owner:setMaxHP(2000)
            owner:setHP(700)
            assert(owner:getHPP() == 35)
        end

        if options.misery then
            iroha:handleAfflatusMiseryDamage(90)
            assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 90)
        end

        local seen = { starts = {}, finishes = {}, abilities = {}, banishStarts = 0, banishFinishes = 0 }
        local initial = { mp = iroha:getMP(), tp = iroha:getTP(), hpp = iroha:getHPP(), enemyHP = mob:getHP(), ownerHP = owner:getHP() }
        iroha:addListener('MAGIC_START', 'IROHA_BANISH_AI_START', function(actor, recipient, spell)
            assert(actor:getID() == iroha:getID())
            local id = spell:getID()
            seen.starts[#seen.starts + 1] = {
                spell = id, target = recipient:getID(), mp = actor:getMP(), tp = actor:getTP(),
                focused = onTarget(actor, mob), hpp = actor:getHPP(),
            }
            if id >= xi.magic.spell.BANISH and id <= xi.magic.spell.BANISH_III then
                seen.banishStarts = seen.banishStarts + 1
                if options.sleepAfterStart then
                    assert(recipient:addStatusEffect(xi.effect.SLEEP_II, { power = 1, duration = 60, origin = owner }))
                end
            end
        end)

        iroha:addListener('MAGIC_USE', 'IROHA_BANISH_AI_FINISH', function(actor, recipient, spell, action)
            assert(actor:getID() == iroha:getID())
            local id = spell:getID()
            seen.finishes[#seen.finishes + 1] = {
                spell = id, target = recipient:getID(), mp = actor:getMP(), hp = recipient:getHP(),
                amount = action:getParam(recipient:getID()), recast = action:getRecast(),
            }
            if id >= xi.magic.spell.BANISH and id <= xi.magic.spell.BANISH_III then
                seen.banishFinishes = seen.banishFinishes + 1
            end
        end)

        iroha:addListener('ABILITY_USE', 'IROHA_BANISH_AI_ABILITY', function(actor, _, ability)
            assert(actor:getID() == iroha:getID())
            seen.abilities[#seen.abilities + 1] = ability:getID()
        end)

        require('scripts/actions/spells/trust/iroha_ii').onMobSpawn(iroha)
        for _ = 1, 18 do
            xi.test.world:skipTime(1)
            if #seen.finishes > 0 or (options.meditateReady and #seen.abilities > 0) then
                break
            end
        end

        iroha:removeListener('IROHA_BANISH_AI_START')
        iroha:removeListener('IROHA_BANISH_AI_FINISH')
        iroha:removeListener('IROHA_BANISH_AI_ABILITY')
        return seen, initial, mob
    end

    local function expectBanish(options)
        local seen, initial, mob = observe(options)
        local spellId = banishSpells[options and options.tier or 3]
        local cost = GetSpell(spellId):getMPCost()
        assert(#seen.starts == 1 and #seen.finishes == 1 and #seen.abilities == 0,
            'expected exactly one ordinary Banish decision and completion')
        local start, finish = seen.starts[1], seen.finishes[1]
        assert(start.spell == spellId and finish.spell == spellId)
        assert(start.target == mob:getID() and finish.target == mob:getID() and start.focused)
        assert(start.mp == initial.mp and start.tp == initial.tp and start.hpp >= 65)
        assert(finish.mp == initial.mp - cost and iroha:getMP() == finish.mp)
        assert(finish.amount > 0 and initial.enemyHP - finish.hp == finish.amount)
        assert(finish.recast > 0 and iroha:hasRecast(xi.recast.MAGIC, spellId))
        assert(initial.tp < 1000 and not owner:isEngaged() and onTarget(iroha, mob))
        assert(iroha:hasStatusEffect(xi.effect.AFFLATUS_MISERY) == (options and options.misery == true or false))
        assert(iroha:getMod(xi.mod.AFFLATUS_MISERY) == 0)
    end

    local function expectHeld(options)
        local seen, initial = observe(options)
        assert(seen.banishStarts == 0 and seen.banishFinishes == 0, 'ordinary Banish must remain held')
        for rank, spellId in ipairs(banishSpells) do
            assert(iroha:hasRecast(xi.recast.MAGIC, spellId) == (rank > (options.tier or 3)))
        end

        return seen, initial
    end

    it('chooses ordinary Banish III at 75 percent MP despite the enemy having 3000 TP', function()
        expectBanish()
    end)

    it('chooses ordinary Banish II when Banish III is on native recast', function()
        expectBanish({ tier = 2 })
    end)

    it('chooses ordinary Banish I when both higher tiers are on native recast', function()
        expectBanish({ tier = 1 })
    end)

    it('holds ordinary Banish when every tier is on native recast', function()
        expectHeld({ tier = 0 })
    end)

    it('holds ordinary Banish below the 75 percent MP reserve', function()
        local seen, initial = expectHeld({ mp = 148 })
        assert(#seen.starts == 0 and iroha:getMP() == initial.mp)
    end)

    it('holds ordinary Banish when the percentage reserve cannot fund any tier', function()
        local seen, initial = expectHeld({ insufficientMP = true })
        assert(#seen.starts == 0 and initial.mp == 12 and iroha:getMPP() == 75 and iroha:getMP() == initial.mp)
    end)

    it('chooses ordinary Banish at the 65 percent caster HP boundary', function()
        expectBanish({ hpp = 65 })
    end)

    it('holds ordinary Banish below 65 percent caster HP', function()
        local _, initial = expectHeld({ hpp = 64 })
        assert(initial.hpp == 64)
    end)

    it('holds ordinary Banish at 1000 caster TP even when the enemy has no TP', function()
        expectHeld({ tp = 1000, enemyTP = 0 })
    end)

    it('holds ordinary Banish during a native skillchain window', function()
        expectHeld({ skillchain = true })
    end)

    it('holds ordinary Banish against a living non-undead enemy', function()
        expectHeld({ nonUndead = true })
    end)

    for _, effect in ipairs({ xi.effect.SLEEP_I, xi.effect.SLEEP_II, xi.effect.LULLABY }) do
        it('protects an owner-slept enemy from ordinary Banish with effect ' .. effect, function()
            local seen, initial, mob = observe({ sleep = effect })
            assert(seen.banishStarts == 0 and seen.banishFinishes == 0)
            assert(mob:hasStatusEffect(effect) and mob:getHP() == initial.enemyHP)
        end)
    end

    it('preserves Sleep applied after ordinary Banish has started', function()
        local seen, initial, mob = observe({ sleepAfterStart = true })
        assert(seen.banishStarts == 1 and seen.starts[1].target == mob:getID())
        assert(mob:hasStatusEffect(xi.effect.SLEEP_II) and mob:getHP() == initial.enemyHP)
    end)

    it('uses the stored hit when ordinary Banish resolves under existing Misery', function()
        expectBanish({ misery = true })
    end)

    it('keeps an urgent party Cure IV ahead of eligible ordinary Banish', function()
        local seen, initial = expectHeld({ urgent = true })
        assert(#seen.starts >= 1 and #seen.finishes >= 1)
        local start, finish = seen.starts[1], seen.finishes[1]
        assert(start.spell == xi.magic.spell.CURE_IV and finish.spell == xi.magic.spell.CURE_IV)
        assert(start.target == owner:getID() and finish.target == owner:getID())
        assert(finish.hp > initial.ownerHP and finish.mp == initial.mp - GetSpell(xi.magic.spell.CURE_IV):getMPCost())
    end)

    it('keeps a ready Samurai Meditate ahead of eligible ordinary Banish', function()
        local seen = expectHeld({ meditateReady = true })
        assert(seen.abilities[1] == xi.jobAbility.MEDITATE and #seen.starts == 0)
        assert(iroha:hasRecast(xi.recast.ABILITY, GetAbility(xi.jobAbility.MEDITATE):getRecastID()))
    end)
end)
