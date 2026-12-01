-----------------------------------
-- Approved Valaineral development: native controller/state integration.
-- These fixtures require the isolated native test engine and active module SQL.
-- They never use castSpell(), which deletes a mob/Trust spell's recast.
-----------------------------------
describe('Valaineral developed jobs', function()
    local dummyId
    local stanceCleanup

    local function spawn(level, keepSpawnGambits)
        local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = level or 99 })
        assert(owner:getID() > 0 and owner:getZoneID() == xi.zone.WEST_RONFAURE, 'initial fixture wrapper must have its native character')
        local val = owner:spawnTrust(xi.magic.spell.VALAINERAL)
        assert(val, 'fixture Valaineral must spawn')
        if not keepSpawnGambits then
            val:removeAllGambits()
        end

        val:setAutoAttackEnabled(false)
        val:setMobAbilityEnabled(false) -- Disable autonomous TP selection, not controller admission.
        return owner, val
    end

    local function target(owner)
        local mob = owner:getZone():insertDynamicEntity({
            objtype              = xi.objType.MOB,
            name                 = 'Job99_Action',
            groupId              = 5,
            groupZoneId          = 154,
            minLevel             = 1,
            maxLevel             = 1,
            respawn              = 0,
            releaseIdOnDisappear = true,
        })
        assert(mob, 'disposable action target must exist')
        dummyId = mob:getID()
        SpawnMob(dummyId)
        mob:setPos(owner:getXPos() + 1, owner:getYPos(), owner:getZPos())
        mob:setMaxHP(1000000)
        mob:setHP(1000000)
        mob:setUnkillable(true)
        mob:setAutoAttackEnabled(false)
        mob:setMagicCastingEnabled(false)
        mob:setMobAbilityEnabled(false)
        mob:setDropID(0)
        return mob
    end

    local function finish(actor, seconds)
        xi.test.world:tickEntity(actor)
        xi.test.world:skipTime(seconds or 10)
        xi.test.world:skipTime(3)
    end

    local function engageWithoutOwnerSwings(owner, val, mob)
        owner.actions:engage(mob)
        local x, y, z = owner:getXPos(), owner:getYPos(), owner:getZPos()
        -- Native owner engagement keeps the Trust target valid; facing away
        -- prevents PC swings from contaminating the spell HP measurements.
        owner:lookAt(2 * x - mob:getXPos(), y, 2 * z - mob:getZPos())
        local ownerTarget = owner:getTarget()
        assert(owner:isEngaged() and ownerTarget and ownerTarget:getID() == mob:getID())
        assert(not owner:isFacing(mob), 'the engaged fixture owner must face away from the target')
        val:engage(mob:getTargID())
        local trustTarget = val:getTarget()
        assert(trustTarget and trustTarget:getID() == mob:getID(), 'Valaineral must retain the actual native cast target')
    end

    before_each(function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        xi.test.world:setSetting('main.ENABLE_TRUST_ALTER_EGO_POINT_BONUSES', false)
        xi.test.world:setSetting('main.ENABLE_TRUST_UNITY_RANK_STAT_PARITY', false)
        xi.test.world:setSetting('map.ALTER_EGO_SKILL_MULTIPLIER', 1)
    end)

    after_each(function()
        if stanceCleanup then
            stanceCleanup()
            stanceCleanup = nil
        end

        if dummyId and GetEntityByID(dummyId, nil, true) then
            DespawnMob(dummyId)
            for _ = 1, 10 do
                xi.test.world:tick()
                if GetEntityByID(dummyId, nil, true) == nil then
                    break
                end
            end

            assert(GetEntityByID(dummyId, nil, true) == nil, 'disposable action target must be destroyed')
        end

        dummyId = nil
    end)

    it('has literal99/99, both main privileges, legal native merits and exact JP categories', function()
        local owner, val = spawn(50)
        assert(val:getMainLvl() == 99 and val:getSubLvl() == 99)
        assert(val:getMainJob() == xi.job.PLD and val:getSubJob() == xi.job.WAR)
        assert(val:isDevelopedTrust())
        assert(val:hasMainJobAccess(xi.job.PLD) and val:hasMainJobAccess(xi.job.WAR))
        assert(not val:hasMainJobAccess(xi.job.BLM))
        assert(val:getLocalVar('MochiTrustJob99StatLevel') == 50, 'regular stat input must remain the summon snapshot')
        assert(val:getMerit(xi.merit.GUARDIAN) == 95)
        assert(val:getMerit(xi.merit.IRON_WILL) == 57)
        assert(val:getMerit(xi.merit.SAVAGERY) == 500)
        assert(val:getMerit(xi.merit.REQUIESCAT) == 15)
        assert(val:getMerit(xi.merit.AGGRESSIVE_AIM) == 0)
        assert(val:getJobPointLevel(xi.jp.SENTINEL_EFFECT) == 20)
        assert(val:getJobPointLevel(xi.jp.DEFENDER_EFFECT) == 20)
        assert(val:getJobPointLevel(xi.jp.BENEDICTION_EFFECT) == 0)
        assert(val:getMod(xi.mod.ONE_HOUR_RECAST) == 15, 'shared SP gift must be applied once')

        local pld = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        local war = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.WAR, level = 99 })
        pld:capAllSkills()
        war:capAllSkills()
        assert(val:getSkillLevel(xi.skill.SWORD) == math.max(pld:getSkillLevel(xi.skill.SWORD), war:getSkillLevel(xi.skill.SWORD)))
        assert(val:getSkillLevel(xi.skill.GREAT_AXE) == war:getSkillLevel(xi.skill.GREAT_AXE))
        assert(val:getSkillLevel(xi.skill.DIVINE_MAGIC) == pld:getSkillLevel(xi.skill.DIVINE_MAGIC))
        assert(val:hasTrait(xi.trait.DEFENSE_BONUS) and val:hasTrait(xi.trait.FENCER))
        assert(not owner.actions:useTrustAbility(val, val, xi.jobAbility.BENEDICTION), 'unassigned job must not acquire its actions')
        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.AGGRESSOR), 'Aggressor must remain available through native WAR ability admission')
        finish(val, 1)
        assert(val:hasStatusEffect(xi.effect.AGGRESSOR))
    end)

    it('keeps unapproved variants and evidence lanes native', function()
        local owner, val = spawn(50)
        local other = owner:spawnTrust(xi.magic.spell.SHANTOTTO)
        assert(other and not other:isDevelopedTrust())
        assert(other:getMainLvl() == 50 and other:getSubLvl() == 25)
        assert(val:getMainLvl() == 99 and val:getSubLvl() == 99)
        xi.test.world:setSetting('main.ENABLE_MOCHIRII_TWILLS_FULL_ALLIANCE', true)
        xi.test.world:setSetting('main.MOCHIRII_TWILLS_FULL_ALLIANCE_MAX_PARTIES', 3)
        for _, mode in ipairs({ 1, 2 }) do
            -- The name override is in memory; the engine owns a generated DB identity.
            local control = xi.test.world:spawnPlayer({ name = 'Twills', zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 50 })
            control:setGMLevel(5)
            control:setVisibleGMLevel(0)
            control:setCharVar('MochiriiTrustAllianceAccess', 1)
            assert(control:canUseTwillsFullAlliance())
            assert(control:setTwillsFullAllianceState(1))
            control:setLocalVar('MochiriiTrustEvidenceMode', mode)
            local native = control:spawnTrust(xi.magic.spell.VALAINERAL)
            assert(native and not native:isDevelopedTrust())
            assert(native:getMainLvl() == 50 and native:getSubLvl() == 25)
        end
    end)

    it('preserves native scaling multipliers and half-level support stats', function()
        xi.test.world:setSetting('map.ALTER_EGO_HP_MULTIPLIER', 1.25)
        xi.test.world:setSetting('map.ALTER_EGO_MP_MULTIPLIER', 1.25)
        xi.test.world:setSetting('map.ALTER_EGO_STAT_MULTIPLIER', 1.25)
        xi.test.world:setSetting('map.ALTER_EGO_SKILL_MULTIPLIER', 1.25)
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', false)
        local _, native = spawn()
        local hp, mp, strength = native:getMaxHP(), native:getMaxMP(), native:getStat(xi.mod.STR)
        local nativeHpTrait, nativeHpp = native:getMod(xi.mod.BASE_HP), native:getMod(xi.mod.HPP)
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        local _, developed = spawn()
        assert(developed:getMainLvl() == 99 and developed:getSubLvl() == 99)
        -- WAR99 legitimately upgrades Max HP Boost beyond PLD99/WAR49. Its
        -- flat trait is separate from the unchanged half-level stat formula.
        assert(nativeHpTrait == 60 and developed:getMod(xi.mod.BASE_HP) == 180,
            string.format('native/developed Max HP Boost must be 60/180, got %d/%d', nativeHpTrait, developed:getMod(xi.mod.BASE_HP)))
        assert(developed:getMod(xi.mod.HPP) == nativeHpp, 'the developed trait must not add a percentage gift-stat package')
        local traitHp = math.floor((180 - 60) * (100 + nativeHpp) / 100)
        assert(developed:getMaxHP() == hp + traitHp and developed:getMaxMP() == mp,
            string.format('base/multiplier parity plus %d trait HP: HP %d/%d MP %d/%d', traitHp, developed:getMaxHP(), hp + traitHp, developed:getMaxMP(), mp))
        assert(developed:getStat(xi.mod.STR) == strength, 'literal support99 must not double the native support stat contribution')
        local pld = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        pld:capAllSkills()
        assert(developed:getSkillLevel(xi.skill.DIVINE_MAGIC) == math.floor(pld:getSkillLevel(xi.skill.DIVINE_MAGIC) * 1.25))
    end)

    it('refreshes once per equipment batch without healing, TP reset or modifier accumulation', function()
        xi.test.world:setSetting('main.ENABLE_TRUST_UNITY_RANK_STAT_PARITY', true)
        local owner, val = spawn()
        local ident = val:getID()
        val:addMod(xi.mod.STR, 7)
        val:addStatusEffect(xi.effect.PROTECT, { power = 80, duration = 600, origin = val })
        local baseHP, baseMP, baseSTR = val:getMaxHP(), val:getMaxMP(), val:getStat(xi.mod.STR)
        local protectDEF = val:getMod(xi.mod.DEF)
        val:setHP(1)
        val:setMP(1)
        val:setTP(1234)
        owner:addItem(xi.item.NAEGLING)
        owner:addItem(xi.item.SULEVIAS_PLATEMAIL_P2)
        local weaponIndex = owner:getItemInvSlot(xi.item.NAEGLING, 1)
        local armorIndex = owner:getItemInvSlot(xi.item.SULEVIAS_PLATEMAIL_P2, 1)
        assert(weaponIndex and armorIndex, 'the disposable fixture must own both equipment items')
        owner.actions:equipSet({
            { index = weaponIndex, kind = xi.slot.MAIN, container = xi.inv.INVENTORY },
            { index = armorIndex, kind = xi.slot.BODY, container = xi.inv.INVENTORY },
        })
        assert(val:getLocalVar('MochiTrustJob99StatLevel') == 99, 'per-item work must defer the Trust refresh until batch closure')
        owner.actions:flushEquipmentBatch()
        assert(val:getLocalVar('MochiTrustJob99StatLevel') == owner:getAverageItemLevel())
        assert(val:getLocalVar('MochiTrustJob99StatLevel') == 111)
        assert(val:getID() == ident and val:getMainLvl() == 99 and val:getSubLvl() == 99)
        assert(val:getMaxHP() > baseHP and val:getStat(xi.mod.STR) > baseSTR)
        assert(val:getHP() == 1 and val:getMP() == 1 and val:getTP() == 1234)
        assert(val:getStatusEffect(xi.effect.PROTECT):getPower() == 80)
        local scaledProtectedDEF = val:getMod(xi.mod.DEF)
        val:delStatusEffect(xi.effect.PROTECT)
        assert(val:getMod(xi.mod.DEF) == scaledProtectedDEF - 80, 'refresh must preserve exactly one effect-owned Protect contribution')
        val:addStatusEffect(xi.effect.PROTECT, { power = 80, duration = 600, origin = val })
        assert(val:getMod(xi.mod.DEF) == scaledProtectedDEF)
        local scaledHP, scaledSTR = val:getMaxHP(), val:getStat(xi.mod.STR)
        owner.actions:flushEquipmentBatch()
        assert(val:getMaxHP() == scaledHP and val:getStat(xi.mod.STR) == scaledSTR)

        owner.actions:equipSet({
            { index = 0, kind = xi.slot.MAIN, container = xi.inv.INVENTORY },
            { index = 0, kind = xi.slot.BODY, container = xi.inv.INVENTORY },
        })
        owner.actions:flushEquipmentBatch()
        assert(val:getLocalVar('MochiTrustJob99StatLevel') == 99)
        assert(val:getMaxHP() == baseHP and val:getMaxMP() == baseMP and val:getStat(xi.mod.STR) == baseSTR)
        assert(val:getHP() == 1 and val:getMP() == 1 and val:getTP() == 1234)
        assert(val:getMod(xi.mod.DEF) == protectDEF and val:getMod(xi.mod.ONE_HOUR_RECAST) == 15)
    end)

    it('casts Crusade and EnlightII with MP and native spell recasts, without duplicate JP accuracy', function()
        local owner, val = spawn()
        local before = val:getMP()
        assert(owner.actions:useTrustSpell(val, val, xi.magic.spell.CRUSADE))
        finish(val)
        assert(val:hasStatusEffect(xi.effect.ENMITY_BOOST))
        assert(val:getMP() < before)
        assert(val:hasRecast(xi.recast.MAGIC, xi.magic.spell.CRUSADE))
        assert(not owner.actions:useTrustSpell(val, val, xi.magic.spell.CRUSADE), 'controller must keep the native spell recast')

        local acc = val:getMod(xi.mod.ACC)
        assert(owner.actions:useTrustSpell(val, val, xi.magic.spell.ENLIGHT_II))
        finish(val)
        local effect = val:getStatusEffect(xi.effect.ENLIGHT)
        assert(effect and effect:getTier() == 2)
        assert(val:getMod(xi.mod.ENSPELL_DMG) == effect:getPower(), 'JP must be included exactly once')
        assert(val:getMod(xi.mod.ACC) == acc, 'EnlightII accuracy follows its native decaying damage term')
    end)

    it('casts missing HolyII and rejects unassigned spells and insufficient MP', function()
        local owner, val = spawn()
        local mob = target(owner)
        val:engage(mob:getTargID())
        local before = mob:getHP()
        assert(owner.actions:useTrustSpell(val, mob, xi.magic.spell.HOLY_II))
        finish(val)
        assert(mob:getHP() < before)
        assert(val:hasRecast(xi.recast.MAGIC, xi.magic.spell.HOLY_II))
        assert(not owner.actions:useTrustSpell(val, mob, xi.magic.spell.METEOR))
        val:setMP(0)
        assert(not owner.actions:useTrustSpell(val, val, xi.magic.spell.CRUSADE), 'provided supplies must not remove MP cost')
    end)

    it('learns and casts Banish I and II but rejects unqualified developed Banish III', function()
        local owner, val = spawn()
        assert(owner.actions:hasTrustSpell(val, xi.magic.spell.BANISH))
        assert(owner.actions:hasTrustSpell(val, xi.magic.spell.BANISH_II))
        assert(not owner.actions:hasTrustSpell(val, xi.magic.spell.BANISH_III), 'developed learning must exclude the unqualified legacy exception')
        local mob = target(owner)
        engageWithoutOwnerSwings(owner, val, mob)
        local hp, mp = mob:getHP(), val:getMP()
        assert(not owner.actions:useTrustSpell(val, mob, xi.magic.spell.BANISH_III), 'native controller/state admission must also reject Banish III')
        xi.test.world:tickEntity(val)
        xi.test.world:skipTime(1)
        assert(mob:getHP() == hp and val:getMP() == mp, 'rejected Banish III must spend no MP or target HP')
        assert(not val:hasRecast(xi.recast.MAGIC, xi.magic.spell.BANISH_III))

        for _, spellId in ipairs({ xi.magic.spell.BANISH, xi.magic.spell.BANISH_II }) do
            hp, mp = mob:getHP(), val:getMP()
            assert(owner.actions:useTrustSpell(val, mob, spellId), string.format('native Banish admission failed for spell %d', spellId))
            finish(val)
            assert(mob:getHP() < hp and val:getMP() < mp,
                string.format('spell %d must damage and spend MP: HP %d/%d MP %d/%d', spellId, mob:getHP(), hp, val:getMP(), mp))
            assert(val:hasRecast(xi.recast.MAGIC, spellId), string.format('spell %d must retain its native recast', spellId))
        end
    end)

    it('preserves legacy Valaineral Banish III learning and native execution', function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', false)
        local owner, val = spawn()
        assert(not val:isDevelopedTrust())
        assert(owner.actions:hasTrustSpell(val, xi.magic.spell.BANISH_III), 'unchanged legacy SQL list must still supply Banish III')
        local mob = target(owner)
        engageWithoutOwnerSwings(owner, val, mob)
        local hp, mp = mob:getHP(), val:getMP()
        assert(owner.actions:useTrustSpell(val, mob, xi.magic.spell.BANISH_III))
        finish(val)
        assert(mob:getHP() < hp and val:getMP() < mp,
            string.format('legacy Banish III must damage and spend MP: HP %d/%d MP %d/%d', mob:getHP(), hp, val:getMP(), mp))
        assert(val:hasRecast(xi.recast.MAGIC, xi.magic.spell.BANISH_III))
    end)

    it('restricts learned-membership reads to current owned fixture Trusts', function()
        local owner, val = spawn()
        local foreignOwner, foreignVal = spawn()
        assert(owner.actions:hasTrustSpell(val, xi.magic.spell.BANISH_II))
        assert(not owner.actions:hasTrustSpell(owner, xi.magic.spell.BANISH_II), 'PC actor must be rejected')
        assert(not owner.actions:hasTrustSpell(foreignVal, xi.magic.spell.BANISH_II), 'another fixture owner must be rejected')
        assert(foreignOwner.actions:hasTrustSpell(foreignVal, xi.magic.spell.BANISH_II))
        foreignOwner:clearTrusts()
        -- No tick or expired userdata: native ClearTrusts removes the roster
        -- synchronously, while the existing three-second despawn still owns it.
        assert(#foreignOwner:getPartyWithTrusts() == 1)
        assert(not foreignOwner.actions:hasTrustSpell(foreignVal, xi.magic.spell.BANISH_II), 'removed roster membership must be rejected')
    end)

    it('offers native Raise while ownerKO and keeps PC acceptance manual', function()
        local owner, val = spawn()
        owner:die({ expLoss = false })
        xi.test.world:tickEntity(owner)
        assert(owner:isDead())
        assert(owner.actions:useTrustSpell(val, owner, xi.magic.spell.RAISE))
        finish(val)
        assert(owner:isDead() and owner:hasRaiseTractorMenu())
        owner.actions:acceptRaise()
        xi.test.world:skipTime(3)
        xi.test.world:skipTime(3)
        assert(not owner:isDead())
    end)

    it('uses selected Sentinel recast and party Rampart IronWill once with no expiration leak', function()
        local owner, val = spawn()
        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.SENTINEL))
        xi.test.world:tickEntity(val)
        xi.test.world:skipTime(1)
        local effect = val:getStatusEffect(xi.effect.SENTINEL)
        assert(effect and effect:getSubPower() == 95, 'Guardian loss reduction must remain separate from Sentinel action points')
        assert(val:hasRecast(xi.recast.ABILITY, 75))
        xi.test.world:skipTime(248)
        assert(val:hasRecast(xi.recast.ABILITY, 75), 'Sentinel must still be on its selected250-second recast')
        xi.test.world:skipTime(2)
        assert(not val:hasRecast(xi.recast.ABILITY, 75))

        local valBase, pcBase = val:getMod(xi.mod.SPELLINTERRUPT), owner:getMod(xi.mod.SPELLINTERRUPT)
        assert(not owner:hasTrait(xi.trait.IRON_WILL), 'recipient fixture must not supply its own IronWill contribution')
        val:setPos(owner:getXPos() + 1, owner:getYPos(), owner:getZPos())
        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.RAMPART))
        finish(val, 1)
        assert(val:getMod(xi.mod.SPELLINTERRUPT) == valBase + 57)
        assert(owner:getMod(xi.mod.SPELLINTERRUPT) == pcBase + 57, 'party recipients use caster IronWill, without duplication')
        xi.test.world:skipTime(35)
        assert(val:getMod(xi.mod.SPELLINTERRUPT) == valBase and owner:getMod(xi.mod.SPELLINTERRUPT) == pcBase)
    end)

    it('shares both assigned firstSPs on the native2700-second recast without repeated Lua reductions', function()
        local owner, val = spawn()
        local recasts = {}
        val:addListener('ABILITY_USE', 'JOB99_SP_RECAST', function(_actor, _target, ability, action)
            if ability:getID() == xi.jobAbility.MIGHTY_STRIKES then
                table.insert(recasts, { ability = ability:getRecast(), action = action:getRecast() })
            end
        end)

        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.MIGHTY_STRIKES))
        xi.test.world:tickEntity(val)
        xi.test.world:skipTime(1) -- Execute, then measure recast elapsed from this native dispatch.
        xi.test.world:skipTime(3)
        assert(val:hasStatusEffect(xi.effect.MIGHTY_STRIKES))
        assert(#recasts == 1, 'the native SP must complete exactly once')
        local recast = assert(recasts[1])
        assert(recast.ability == 2700 and recast.action == 2700,
            string.format('SP native ability/action recasts must be 2700, got %d/%d', recast.ability, recast.action))
        assert(not owner.actions:useTrustAbility(val, val, xi.jobAbility.INVINCIBLE))
        -- skipTime also adds a 400ms zone tick. Keep a safe pre-expiry margin;
        -- exact duration is asserted from both native completion values above.
        xi.test.world:skipTime(2685)
        assert(val:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL), 'two Lua checks must not shorten2700to1800')
        assert(not owner.actions:useTrustAbility(val, val, xi.jobAbility.INVINCIBLE))
        xi.test.world:skipTime(11)
        assert(not val:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL))
        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.INVINCIBLE))
    end)

    it('executes only learned current-weapon playerWS and spends native TP', function()
        local owner, val = spawn()
        local mob = target(owner)
        assert(val:getWeaponSkillType(xi.slot.MAIN) == xi.skill.SWORD)
        val:setTP(3000)
        assert(not owner.actions:useTrustWeaponskill(val, mob, xi.weaponskill.RESOLUTION), 'GreatSword WS requires the correct weapon')
        assert(not owner.actions:useTrustWeaponskill(val, mob, xi.weaponskill.KNIGHTS_OF_ROUND), 'equipment-only WS must not become a job unlock')
        assert(val:getTP() == 3000)
        assert(owner.actions:useTrustWeaponskill(val, mob, xi.weaponskill.REQUIESCAT))
        finish(val, 3)
        assert(val:getTP() < 1000, 'real playerWS completion must spend native TP')
    end)

    it('shares secondSPs and provides Tomahawk without player ammunition', function()
        local owner, val = spawn()
        local mob = target(owner)
        assert(owner:getEquipID(xi.slot.AMMO) == 0)
        assert(owner.actions:useTrustAbility(val, mob, xi.jobAbility.TOMAHAWK))
        finish(val, 1)
        assert(mob:hasStatusEffect(xi.effect.TOMAHAWK))
        assert(owner:getEquipID(xi.slot.AMMO) == 0, 'Trust-provided consumables must not debit or refill player inventory')
        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.BRAZEN_RUSH))
        xi.test.world:tickEntity(val)
        xi.test.world:skipTime(1)
        xi.test.world:skipTime(3)
        assert(val:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL2))
        assert(not owner.actions:useTrustAbility(val, mob, xi.jobAbility.INTERVENE))
        assert(not val:hasRecast(xi.recast.ABILITY, xi.recastID.SPECIAL), 'first and second native SP keys remain separate')
    end)

    it('uses developed Fencer in a real modeled Sword critical weapon skill', function()
        xi.test.world:setSeed(123456)
        local owner, val = spawn()
        local mob = target(owner)
        assert(val:getWeaponSkillType(xi.slot.MAIN) == xi.skill.SWORD)
        assert(val:hasDevelopedTrustFencerWeapon())
        assert(val:getMod(xi.mod.FENCER_CRITHITRATE) == 10)
        local original = xi.combat.physical.criticalRateFromFencer
        local observed = {}
        stub('xi.combat.physical.criticalRateFromFencer', function(actor)
            local bonus = original(actor)
            if actor:getID() == val:getID() then
                table.insert(observed, bonus)
            end

            return bonus
        end)

        val:setTP(3000)
        local beforeHP = mob:getHP()
        assert(owner.actions:useTrustWeaponskill(val, mob, xi.weaponskill.VORPAL_BLADE))
        finish(val, 3)
        assert(#observed > 0, 'the actual critical WS path must consume Fencer')
        for _, bonus in ipairs(observed) do
            assert(bonus == 0.10, 'native Fencer V contributes ten percentage points once')
        end

        assert(mob:getHP() < beforeHP, 'the real weapon skill must apply native HP damage')
        assert(val:getTP() < 1000, 'the real weapon skill must spend native TP')
    end)

    it('does not extend the Fencer Lua consumer to legacy Valaineral', function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', false)
        local _, val = spawn()
        val:addMod(xi.mod.FENCER_CRITHITRATE, 10)
        assert(not val:isDevelopedTrust() and not val:hasDevelopedTrustFencerWeapon())
        assert(xi.combat.physical.criticalRateFromFencer(val) == 0)
    end)

    it('does not grant developed Fencer to an unapproved Trust with a critical-rate modifier', function()
        local owner = spawn()
        local other = assert(owner:spawnTrust(xi.magic.spell.KUPIPI))
        other:addMod(xi.mod.FENCER_CRITHITRATE, 10)
        assert(not other:isDevelopedTrust() and not other:hasDevelopedTrustFencerWeapon())
        assert(xi.combat.physical.criticalRateFromFencer(other) == 0)
    end)

    it('preserves the PC Fencer path with real one-handed and two-handed equipment', function()
        local owner = spawn()
        owner:setMod(xi.mod.FENCER_CRITHITRATE, 10)
        assert(not owner:hasDevelopedTrustFencerWeapon())
        local function equipMain(itemId)
            owner:addItem(itemId)
            local index = assert(owner:getItemInvSlot(itemId, 1))
            owner.actions:equipSet({ { index = index, kind = xi.slot.MAIN, container = xi.inv.INVENTORY } })
            owner.actions:flushEquipmentBatch()
            assert(owner:getEquipID(xi.slot.MAIN) == itemId)
        end

        equipMain(xi.item.NAEGLING)
        assert(not owner:isWeaponTwoHanded())
        assert(xi.combat.physical.criticalRateFromFencer(owner) == 0.10)
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', false)
        assert(xi.combat.physical.criticalRateFromFencer(owner) == 0.10)
        equipMain(xi.item.CLAYMORE)
        assert(owner:isWeaponTwoHanded())
        assert(xi.combat.physical.criticalRateFromFencer(owner) == 0)
    end)

    -- These disposable fixtures use real equipment batches and native casts.
    -- Refresh is disabled only to isolate the exact native MP charge.
    local function shieldContext(stat119)
        local owner, val = spawn()
        val:setMod(xi.mod.REFRESH, 0)
        local equipment = {}
        if stat119 then
            local items = {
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
            assert(owner:getAverageItemLevel() == 119)
            assert(val:getLocalVar('MochiTrustJob99StatLevel') == 119)
        end

        return owner, val, equipment
    end

    local function completeProtect(owner, caster)
        local completed, params = 0, {}
        caster:addListener('MAGIC_USE', 'JOB99_SHIELD_BARRIER_CAST', function(_, _, spell, action)
            if spell:getID() == xi.magic.spell.PROTECT_V then
                completed = completed + 1
                params[caster:getID()] = action:getParam(caster:getID())
                params[owner:getID()] = action:getParam(owner:getID())
            end
        end)

        -- Isolate native cost from the Trust controller's idle5% MP recovery.
        if caster:getID() ~= owner:getID() then
            local mob = target(owner)
            engageWithoutOwnerSwings(owner, caster, mob)
        end

        local beforeMP = caster:getMP()
        if caster:getID() == owner:getID() then
            owner.actions:useSpell(caster, xi.magic.spell.PROTECT_V)
        else
            assert(owner.actions:useTrustSpell(caster, caster, xi.magic.spell.PROTECT_V))
        end

        for _ = 1, 12 do
            xi.test.world:tickEntity(caster)
            xi.test.world:skipTime(1)
            if completed > 0 then
                break
            end
        end

        caster:removeListener('JOB99_SHIELD_BARRIER_CAST')
        assert(completed == 1, 'one native Protect V cast must complete exactly once')
        assert(caster:getMP() == beforeMP - 84, 'native Protect V must charge its actual MP cost')
        assert(caster:hasRecast(xi.recast.MAGIC, xi.magic.spell.PROTECT_V))
        assert(params[caster:getID()] == xi.effect.PROTECT, 'native action params identify Protect, not its DEF power')
        return params
    end

    it('applies the approved119 shield model once through real Majesty ProtectV AoE', function()
        local owner, val = shieldContext(true)
        assert(val:getMobMod(xi.mobMod.CAN_SHIELD_BLOCK) > 0 and val:getMod(xi.mod.SHIELD_BARRIER) > 0)
        assert(val:getShieldDefense() == 130)
        assert(owner:getMod(xi.mod.ENHANCES_PROT_SHELL_RCVD) == 0 and val:getMod(xi.mod.ENHANCES_PROT_SHELL_RCVD) == 0)
        assert(not owner:hasStatusEffect(xi.effect.PROTECT) and not val:hasStatusEffect(xi.effect.PROTECT))
        local ownerDEF, valDEF = owner:getMod(xi.mod.DEF), val:getMod(xi.mod.DEF)
        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.MAJESTY))
        finish(val, 1)
        assert(val:hasStatusEffect(xi.effect.MAJESTY))
        local params = completeProtect(owner, val)
        assert(params[owner:getID()] == xi.effect.PROTECT, 'Majesty must include the real owner recipient')
        assert(owner:getStatusEffect(xi.effect.PROTECT):getPower() == 350)
        assert(val:getStatusEffect(xi.effect.PROTECT):getPower() == 350)
        assert(owner:getMod(xi.mod.DEF) == ownerDEF + 350 and val:getMod(xi.mod.DEF) == valDEF + 350)
    end)

    it('retains the prior ProtectV power below stat119', function()
        local owner, val = shieldContext(false)
        assert(val:getLocalVar('MochiTrustJob99StatLevel') == 99)
        assert(val:getShieldDefense() == 0)
        completeProtect(owner, val)
        assert(val:getStatusEffect(xi.effect.PROTECT):getPower() == 220)
    end)

    it('requires the native modeledshield presence flag despite the default shield size', function()
        local owner, val = shieldContext(true)
        val:setMobMod(xi.mobMod.CAN_SHIELD_BLOCK, 0)
        assert(val:getShieldSize() == 3 and val:getShieldDefense() == 0)
        completeProtect(owner, val)
        assert(val:getStatusEffect(xi.effect.PROTECT):getPower() == 220)
    end)

    it('does not grant the119 shield model after developed approval is disabled', function()
        local owner, val = shieldContext(true)
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', false)
        assert(val:getLocalVar('MochiTrustJob99StatLevel') == 119)
        assert(not val:isDevelopedTrust() and val:getShieldDefense() == 0)
        completeProtect(owner, val)
        assert(val:getStatusEffect(xi.effect.PROTECT):getPower() == 220)
    end)

    it('rejects an otherwiseeligible unapproved Trust from the shield model getter', function()
        local owner = spawn()
        local other = assert(owner:spawnTrust(xi.magic.spell.TRION))
        -- Deliberately isolate the profile gate in this disposable fixture.
        other:setLocalVar('MochiTrustJob99StatLevel', 119)
        other:setMobMod(xi.mobMod.CAN_SHIELD_BLOCK, 1)
        assert(not other:isDevelopedTrust() and other:getShieldDefense() == 0)
    end)

    it('keeps the modeled shield value separate from the ShieldBarrier trait condition', function()
        local owner, val = shieldContext(true)
        val:setMod(xi.mod.SHIELD_BARRIER, 0)
        assert(val:getShieldDefense() == 130)
        completeProtect(owner, val)
        assert(val:getStatusEffect(xi.effect.PROTECT):getPower() == 220)
    end)

    it('preserves PC ShieldBarrier with a real inventory shield and featureoff', function()
        local owner = spawn()
        owner:setMod(xi.mod.REFRESH, 0)
        owner:addSpell(xi.magic.spell.PROTECT_V)
        owner:addItem(xi.item.PRIWEN)
        local index = assert(owner:getItemInvSlot(xi.item.PRIWEN, 1))
        owner.actions:equipSet({ { index = index, kind = xi.slot.SUB, container = xi.inv.INVENTORY } })
        owner.actions:flushEquipmentBatch()
        assert(owner:getEquipID(xi.slot.SUB) == xi.item.PRIWEN, 'the native PLD fixture must equip its legal shield')
        local shieldDEF = owner:getShieldDefense()
        assert(shieldDEF > 0 and owner:getMod(xi.mod.SHIELD_BARRIER) > 0)
        assert(owner:getMod(xi.mod.ENHANCES_PROT_SHELL_RCVD) == 0)
        local beforeDEF = owner:getMod(xi.mod.DEF)
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', false)
        completeProtect(owner, owner)
        assert(owner:getStatusEffect(xi.effect.PROTECT):getPower() == 220 + shieldDEF)
        assert(owner:getMod(xi.mod.DEF) == beforeDEF + 220 + shieldDEF)
        owner.actions:equipSet({ { index = 0, kind = xi.slot.SUB, container = xi.inv.INVENTORY } })
        owner.actions:flushEquipmentBatch()
        assert(owner:getShieldDefense() == 0)
    end)

    it('refreshes119 shield eligibility without stacking or changing landedProtect resources or recasts', function()
        local owner, val, equipment = shieldContext(true)
        assert(owner.actions:useTrustAbility(val, val, xi.jobAbility.MAJESTY))
        finish(val, 1)
        completeProtect(owner, val)
        local effect = assert(val:getStatusEffect(xi.effect.PROTECT))
        local start = assert(xi.test.world:getStatusEffectStartTime(val, xi.effect.PROTECT), 'active Protect must have an exact native start')
        local duration, protectedDEF = effect:getDuration(), val:getMod(xi.mod.DEF)
        val:setHP(1)
        val:setMP(1)
        val:setTP(1234)
        local clear = {}
        for _, item in ipairs(equipment) do
            table.insert(clear, { index = 0, kind = item.kind, container = xi.inv.INVENTORY })
        end

        for _ = 1, 2 do
            owner.actions:equipSet(clear)
            owner.actions:flushEquipmentBatch()
            assert(val:getLocalVar('MochiTrustJob99StatLevel') == 99 and val:getShieldDefense() == 0)
            assert(val:getStatusEffect(xi.effect.PROTECT):getPower() == 350, 'landed Protect remains a cast-time snapshot')
            assert(val:getHP() == 1 and val:getMP() == 1 and val:getTP() == 1234)
            assert(val:hasRecast(xi.recast.MAGIC, xi.magic.spell.PROTECT_V))
            owner.actions:equipSet(equipment)
            owner.actions:flushEquipmentBatch()
            assert(val:getLocalVar('MochiTrustJob99StatLevel') == 119 and val:getShieldDefense() == 130)
            assert(val:getStatusEffect(xi.effect.PROTECT):getPower() == 350 and val:getMod(xi.mod.DEF) == protectedDEF)
            assert(val:getStatusEffect(xi.effect.PROTECT):getDuration() == duration)
            assert(xi.test.world:getStatusEffectStartTime(val, xi.effect.PROTECT) == start)
            assert(val:getHP() == 1 and val:getMP() == 1 and val:getTP() == 1234)
            assert(val:hasRecast(xi.recast.MAGIC, xi.magic.spell.PROTECT_V))
        end
    end)

    -- These cases exercise the actual registered spawn gambits, not copied
    -- stance condition tables or the direct test-only JA adapter.
    local function stanceContext(role, hpPercent)
        xi.test.world:setSeed(123456)
        local owner, val = spawn(99, true)
        local mob = target(owner)
        val:setMobMod(xi.mobMod.NO_MOVE, 1)
        mob:setMobMod(xi.mobMod.NO_MOVE, 1)
        val:setHP(math.ceil(val:getMaxHP() * (hpPercent or 100) / 100))
        local state = { owner = owner, val = val, mob = mob, role = role, events = {} }
        local effects = {
            [xi.jobAbility.SENTINEL] = xi.effect.SENTINEL,
            [xi.jobAbility.DEFENDER] = xi.effect.DEFENDER,
            [xi.jobAbility.BERSERK] = xi.effect.BERSERK,
        }

        local function pinRole()
            if state.role == 'unknown' then
                mob:clearEnmityForEntity(owner)
                mob:clearEnmityForEntity(val)
                assert(#mob:getEnmityList() == 0, 'unknown-hate fixture must have no candidate highest entity')
                -- Keep hostile spells from creating a different role between
                -- AI decisions. This is an isolated fixture resource condition.
                val:setMP(0)
            else
                mob:addBaseEnmity(owner)
                mob:addBaseEnmity(val)
                mob:setEnmityActive(owner, true)
                mob:setEnmityActive(val, true)
                mob:setCE(owner, state.role == 'other' and 30000 or 0)
                mob:setVE(owner, state.role == 'other' and 30000 or 0)
                mob:setCE(val, state.role == 'tank' and 30000 or 0)
                mob:setVE(val, state.role == 'tank' and 30000 or 0)
            end
        end

        val:addListener('ABILITY_USE', 'JOB99_STANCE_ACTIONS', function(_actor, _target, ability, action)
            local id = ability:getID()
            state.events[id] = state.events[id] or {}
            local effect = effects[id] and val:getStatusEffect(effects[id])
            table.insert(state.events[id], {
                recast = action:getRecast(),
                start = effect and assert(xi.test.world:getStatusEffectStartTime(val, effects[id]), 'active native effect must have an exact start'),
                duration = effect and effect:getDuration(),
            })
            pinRole()
        end)

        val:addListener('COMBAT_TICK', 'JOB99_STANCE_ROLE', pinRole)
        stanceCleanup = function()
            val:removeListener('JOB99_STANCE_ACTIONS')
            val:removeListener('JOB99_STANCE_ROLE')
        end

        pinRole()
        engageWithoutOwnerSwings(owner, val, mob)
        pinRole()
        assert(not val:hasStatusEffect(xi.effect.DEFENDER) and not val:hasStatusEffect(xi.effect.BERSERK),
            'stance setup must not preapply either action')
        assert(
            xi.test.world:getStatusEffectStartTime(nil, xi.effect.DEFENDER) == nil and
            xi.test.world:getStatusEffectStartTime(val, xi.effect.DEFENDER) == nil and
            xi.test.world:getStatusEffectStartTime(val, xi.effect.BERSERK) == nil,
            'timing reads must reject a missing actor or effect without creating one'
        )

        function state.count(id)
            return #(state.events[id] or {})
        end

        function state.step(seconds)
            pinRole()
            xi.test.world:tickEntity(val)
            xi.test.world:skipTime(seconds or 3)
        end

        function state.waitForAbility(id, count)
            for _ = 1, 80 do
                if state.count(id) >= (count or 1) then
                    return
                end

                state.step()
            end

            assert(false, string.format('actual spawn gambits did not complete action %d in the bounded fixture', id))
        end

        return state
    end

    it('chooses Defender while tanking and retains native150/180/250 timing with spawn gambits intact', function()
        local state = stanceContext('tank')
        state.waitForAbility(xi.jobAbility.DEFENDER)
        assert(state.events[xi.jobAbility.SENTINEL][1].recast == 250)
        assert(state.events[xi.jobAbility.DEFENDER][1].recast == 150)
        assert(state.events[xi.jobAbility.DEFENDER][1].duration == 180000)
        assert(state.count(xi.jobAbility.BERSERK) == 0)
        -- Native time/expiry only: no status deletion or recast reset. The
        -- existing focused recast case above checks the250-second boundary.
        for _ = 1, 85 do
            state.step()
        end

        assert(state.count(xi.jobAbility.SENTINEL) >= 2, 'native Sentinel recast must eventually return')
        assert(state.count(xi.jobAbility.DEFENDER) >= 2, 'native Defender upkeep must remain available')
        assert(state.events[xi.jobAbility.DEFENDER][2].start > state.events[xi.jobAbility.DEFENDER][1].start,
            'a later native Defender application must have a new monotonic start')
        assert(state.count(xi.jobAbility.BERSERK) == 0, 'known tank must not select offensive Berserk')
        assert(state.count(xi.jobAbility.AGGRESSOR) == 0 and not state.val:hasStatusEffect(xi.effect.AGGRESSOR),
            'known tank must not select offensive Aggressor')
    end)

    it('chooses healthy off-tank Berserk and preserves it when native Defender is later needed', function()
        local state = stanceContext('other')
        state.waitForAbility(xi.jobAbility.BERSERK)
        assert(state.count(xi.jobAbility.DEFENDER) == 0)
        local first = state.events[xi.jobAbility.BERSERK][1]
        assert(first.recast == 300 and first.duration == 180000)
        state.role = 'tank'
        state.waitForAbility(xi.jobAbility.DEFENDER)
        local remaining = assert(state.val:getStatusEffect(xi.effect.BERSERK), 'role change must not cancel Berserk')
        assert(xi.test.world:getStatusEffectStartTime(state.val, xi.effect.BERSERK) == first.start and remaining:getDuration() == first.duration,
            'adding native Defender must not refresh or replace existing Berserk')
        assert(state.val:hasStatusEffect(xi.effect.DEFENDER), 'native effects may coexist without custom cancellation')
    end)

    it('rejects stance and Aggressor choices with unknown highest enmity while normal spawn gambits still execute', function()
        local state = stanceContext('unknown')
        state.waitForAbility(xi.jobAbility.WARRIORS_CHARGE)
        assert(state.val:hasStatusEffect(xi.effect.WARRIORS_CHARGE))
        assert(state.val:hasRecast(xi.recast.ABILITY, 75), 'actual Sentinel cooldown must make the old Defender guard otherwise eligible')
        -- Let the controller reach the lower-priority Aggressor gambit.
        for _ = 1, 15 do
            state.step()
        end

        assert(state.val:getHPP() == 100 and not state.val:hasStatusEffect(xi.effect.DEFENDER))
        assert(state.count(xi.jobAbility.DEFENDER) == 0 and state.count(xi.jobAbility.BERSERK) == 0,
            'neither known-role predicate may treat missing hate as off-tanking')
        assert(state.count(xi.jobAbility.AGGRESSOR) == 0 and not state.val:hasStatusEffect(xi.effect.AGGRESSOR),
            'missing hate must not satisfy the Aggressor gate')
        assert(#state.mob:getEnmityList() == 0)
    end)

    it('honors the healthy off-tank Berserk boundary without suppressing other normal actions', function()
        local state = stanceContext('other', 89)
        state.waitForAbility(xi.jobAbility.AGGRESSOR)
        assert(state.val:hasStatusEffect(xi.effect.AGGRESSOR), 'healthy known off-tank must apply native Aggressor')
        assert(state.val:getHPP() == 89 and state.count(xi.jobAbility.BERSERK) == 0)
        assert(state.count(xi.jobAbility.DEFENDER) == 0)
        state.val:setHP(math.ceil(state.val:getMaxHP() * 0.90))
        assert(state.val:getHPP() == 90)
        state.waitForAbility(xi.jobAbility.BERSERK)
        assert(state.count(xi.jobAbility.DEFENDER) == 0)
    end)

    it('waits for existing Defender to expire after losing hate instead of refreshing or cancelling it', function()
        local state = stanceContext('tank')
        state.waitForAbility(xi.jobAbility.DEFENDER)
        local first = state.events[xi.jobAbility.DEFENDER][1]
        state.role = 'other'
        state.step(151)
        assert(not state.val:hasRecast(xi.recast.ABILITY, 3), 'native150-second Defender recast must be ready')
        local remaining = assert(state.val:getStatusEffect(xi.effect.DEFENDER), 'native180-second effect must not be cancelled on role loss')
        assert(xi.test.world:getStatusEffectStartTime(state.val, xi.effect.DEFENDER) == first.start and remaining:getDuration() == 180000)
        assert(state.count(xi.jobAbility.DEFENDER) == 1 and state.count(xi.jobAbility.BERSERK) == 0)
        state.step(31)
        state.waitForAbility(xi.jobAbility.BERSERK)
        assert(not state.val:hasStatusEffect(xi.effect.DEFENDER))
        assert(state.count(xi.jobAbility.DEFENDER) == 1, 'off-tank must not refresh Defender ahead of Berserk')
    end)

    it('preserves legacy Defender choice when the developed profile is disabled', function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', false)
        local state = stanceContext('other')
        assert(not state.val:isDevelopedTrust())
        state.waitForAbility(xi.jobAbility.DEFENDER)
        assert(state.val:getStatusEffect(xi.effect.DEFENDER):getPower() == 25)
        assert(state.count(xi.jobAbility.BERSERK) == 0)
    end)

    local wakeCases =
    {
        { name = 'wakes a full-HP party member from Sleep I', effect = xi.effect.SLEEP_I, wakes = true },
        { name = 'wakes a full-HP party member from Sleep II', effect = xi.effect.SLEEP_II, wakes = true },
        { name = 'wakes a full-HP party member from Lullaby', effect = xi.effect.LULLABY, wakes = true },
        { name = 'does not cast Cure for an awake full-HP party member' },
        { name = 'preserves legacy Cure for Sleep I', effect = xi.effect.SLEEP_I, wakes = true, legacy = true },
        { name = 'preserves the legacy Sleep II choice', effect = xi.effect.SLEEP_II, legacy = true },
        { name = 'preserves the legacy Lullaby choice', effect = xi.effect.LULLABY, legacy = true },
    }

    for _, test in ipairs(wakeCases) do
        it(test.name, function()
            local developed = not test.legacy
            xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', developed)
            xi.test.world:setSeed(123456)
            local owner, val = spawn(99, true)
            assert(val:isDevelopedTrust() == developed)
            local mob = target(owner)
            local spellId = xi.magic.spell.CURE
            local cureCost = GetSpell(spellId):getMPCost()

            val:setMobMod(xi.mobMod.NO_MOVE, 1)
            mob:setMobMod(xi.mobMod.NO_MOVE, 1)
            val:setPos(owner:getXPos() + 0.5, owner:getYPos(), owner:getZPos())
            owner:setHP(owner:getMaxHP())
            val:setHP(val:getMaxHP())

            -- Satisfy the earlier defensive buffs and leave enough MP for Cure only.
            for _, effect in ipairs({ xi.effect.SENTINEL, xi.effect.MAJESTY, xi.effect.PALISADE }) do
                assert(val:addStatusEffect(effect, { duration = 120, origin = val }))
            end

            assert(mob:addStatusEffect(xi.effect.FLASH, { duration = 120, origin = owner }))
            for _, mod in ipairs({ xi.mod.REFRESH, xi.mod.CONSERVE_MP, xi.mod.MP_COST_REDUCTION, xi.mod.NO_SPELL_MP_DEPLETION }) do
                val:setMod(mod, 0)
            end

            val:setMP(cureCost)
            val:setTP(0)
            assert(cureCost == 8 and val:getMP() == cureCost and not val:hasRecast(xi.recast.MAGIC, spellId))

            local starts = 0
            local finishes = 0
            val:addListener('MAGIC_START', 'JOB99_VAL_WAKE_START', function(caster, recipient, spell)
                if spell:getID() == spellId then
                    assert(caster:getID() == val:getID() and recipient:getID() == owner:getID())
                    assert(owner:getHP() == owner:getMaxHP() and val:getMP() == cureCost)
                    starts = starts + 1
                end
            end)

            val:addListener('MAGIC_USE', 'JOB99_VAL_WAKE_FINISH', function(caster, recipient, spell)
                if spell:getID() == spellId then
                    assert(caster:getID() == val:getID() and recipient:getID() == owner:getID())
                    assert(spell:getMPCost() == cureCost and val:getMP() == 0)
                    finishes = finishes + 1
                end
            end)

            engageWithoutOwnerSwings(owner, val, mob)
            if test.effect then
                assert(owner:addStatusEffect(test.effect, { power = 1, duration = 60, origin = mob }))
            end

            for _ = 1, 15 do
                xi.test.world:skipTime(1)
                if finishes > 0 then
                    break
                end
            end

            val:removeListener('JOB99_VAL_WAKE_START')
            val:removeListener('JOB99_VAL_WAKE_FINISH')
            assert(owner:getHP() == owner:getMaxHP())
            if test.wakes then
                assert(starts == 1 and finishes == 1 and not owner:hasStatusEffect(test.effect),
                    'the actual gambit must complete one native Cure and remove the specific sleep effect')
                assert(val:getMP() == 0 and val:hasRecast(xi.recast.MAGIC, spellId))
            else
                assert(starts == 0 and finishes == 0 and val:getMP() == cureCost)
                assert(not val:hasRecast(xi.recast.MAGIC, spellId))
                assert(not test.effect or owner:hasStatusEffect(test.effect))
            end
        end)
    end

    it('rejects another fixture owner using the test-only action adapter', function()
        local owner, val = spawn()
        local stranger = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 99 })
        assert(not stranger.actions:useTrustSpell(val, val, xi.magic.spell.CRUSADE))
        assert(not stranger.actions:useTrustAbility(val, val, xi.jobAbility.SENTINEL))
        assert(not stranger.actions:useTrustWeaponskill(val, owner, xi.weaponskill.REQUIESCAT))

        local ident = stranger:getID()
        stranger:setLocalVar('Job99ZoneRebind', 1)
        stranger:gotoZone(xi.zone.EAST_RONFAURE)
        assert(stranger:getID() == ident and stranger:getZoneID() == xi.zone.EAST_RONFAURE)
        assert(stranger:getLocalVar('Job99ZoneRebind') == 0, 'zoning must rebind the wrapper to the newly loaded native entity')
        stranger:setLocalVar('Job99ZoneRebind', 2)
        stranger:gotoZone(xi.zone.WEST_RONFAURE)
        assert(stranger:getID() == ident and stranger:getZoneID() == xi.zone.WEST_RONFAURE)
        assert(stranger:getLocalVar('Job99ZoneRebind') == 0, 'subsequent zone entries must retain the default reload mode')
    end)
end)
