-----------------------------------
-- Trust: Valaineral
-----------------------------------
---@type TSpellTrust
local spellObject = {}

spellObject.onMagicCastingCheck = function(caster, target, spell)
    return xi.trust.canCast(caster, spell)
end

spellObject.onSpellCast = function(caster, target, spell)
    -- Records of Eminence: Alter Ego: Valaineral
    if caster:getEminenceProgress(933) then
        xi.roe.onRecordTrigger(caster, 933)
    end

    return xi.trust.spawn(caster, spell)
end

spellObject.onMobSpawn = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.SPAWN)

    mob:setMobMod(xi.mobMod.CAN_SHIELD_BLOCK, 1)
    mob:setMobMod(xi.mobMod.CAN_PARRY, 3)

    local lvl = mob:getMainLvl()
    local developed = mob:isDevelopedTrust()
    local shieldMasteryPower = 0

    if lvl >= 96 then
        shieldMasteryPower = 40
    elseif lvl >= 75 then
        shieldMasteryPower = 30
    elseif lvl >= 50 then
        shieldMasteryPower = 20
    elseif lvl >= 25 then
        shieldMasteryPower = 10
    end

    mob:setMod(xi.mod.SHIELD_MASTERY_TP, shieldMasteryPower)
    mob:setMod(xi.mod.SHIELDBLOCKRATE, 35)
    mob:addMod(xi.mod.SPELLINTERRUPT, 30)
    mob:addMod(xi.mod.CURE_POTENCY, 50)
    mob:addMod(xi.mod.FASTCAST, 30)
    mob:addMod(xi.mod.REFRESH, 2)
    mob:addMod(xi.mod.ENMITY, 25)
    mob:addMod(xi.mod.DMG, -800) -- Damage Taken -8%
    mob:addMod(xi.mod.HPP, 10)
    mob:addMod(xi.mod.MPP, 20)

    if developed then
        -- Reserve the shared SP groups for the tank's survival decisions.
        mob:addGambit(ai.t.SELF, { ai.c.HPP_LT, 25 }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.INVINCIBLE })
        mob:addGambit(ai.t.TARGET, {
            { ai.c.READYING_MS, 0 },
            { ai.c.CASTER_HPP_LT, 35 },
        }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.INTERVENE })
        mob:addGambit(ai.t.PARTY, {
            { ai.c.HPP_LT, 50 },
            { ai.c.COVER_OPPORTUNITY, 0 },
        }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.COVER })
        mob:addGambit(ai.t.TARGET, { ai.l.OR(
            { ai.c.CASTING_MA, 0 },
            { ai.c.READYING_JA, 0 },
            { ai.c.READYING_MS, 0 },
            { ai.c.READYING_WS, 0 }) }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.SHIELD_BASH })
        mob:addGambit(ai.t.TARGET, { ai.c.CASTING_DEBUFF, 0 }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.FEALTY })
        mob:addGambit(ai.t.PARTY, { ai.c.HPP_LT, 35 }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.CURE })
    end

    if lvl >= 1 then
        mob:addGambit(ai.t.TARGET, { ai.c.VAL_URIEL_CHECK, 0 }, { ai.r.MS, ai.s.SPECIFIC, xi.mobSkill.URIEL_BLADE_1 })
    end

    if lvl >= 5 then
        mob:addGambit(ai.t.TARGET, { ai.c.IS_ECOSYSTEM, xi.ecosystem.UNDEAD }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.HOLY_CIRCLE })
        mob:addGambit(ai.t.SELF, { ai.c.ALWAYS, 0 }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.PROVOKE })
    end

    if not developed and lvl >= 15 then
        mob:addGambit(ai.t.TARGET, { ai.l.OR(
            { ai.c.CASTING_MA, 0 },
            { ai.c.READYING_JA, 0 },
            { ai.c.READYING_MS, 0 },
            { ai.c.READYING_WS, 0 }) }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.SHIELD_BASH })
    end

    if lvl >= 30 then
        mob:addGambit(ai.t.SELF, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.SENTINEL }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.SENTINEL })
    end

    if lvl >= 50 then
        mob:addGambit(ai.t.SELF, { { ai.c.MPP_LT,         50             }, { ai.c.TP_GTE,     1000               } }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.CHIVALRY })
        local defenderConditions = {
            { ai.c.JA_ON_COOLDOWN, xi.ja.SENTINEL },
            { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.DEFENDER },
        }
        if developed then
            table.insert(defenderConditions, { ai.c.HAS_TOP_ENMITY, 0 })
        end

        mob:addGambit(ai.t.SELF, defenderConditions, { ai.r.JA, ai.s.SPECIFIC, xi.ja.DEFENDER })
    end

    if lvl >= 62 then
        mob:addGambit(ai.t.TARGET, { ai.c.STATUS, xi.effect.MANAFONT    }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.RAMPART })
        mob:addGambit(ai.t.TARGET, { ai.c.STATUS, xi.effect.CHAINSPELL  }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.RAMPART })
        mob:addGambit(ai.t.TARGET, { ai.c.STATUS, xi.effect.ASTRAL_FLOW }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.RAMPART })
    end

    if lvl >= 70 then
        mob:addGambit(ai.t.SELF, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.MAJESTY }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.MAJESTY })
    end

    if lvl >= 75 then
        if not developed then
            mob:addGambit(ai.t.TARGET, { ai.c.CASTING_DEBUFF, 0 }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.FEALTY })
        end

        mob:addGambit(ai.t.TARGET, { { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.FLASH }, { ai.c.CASTER_STATUS_MISSING_OR_EXPIRING, xi.effect.DIVINE_EMBLEM } }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.DIVINE_EMBLEM })
    end

    if lvl >= 95 then
        mob:addGambit(ai.t.SELF, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.PALISADE }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.PALISADE })
    end

    mob:addGambit(ai.t.SELF,   { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.PROTECT  }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.PROTECT })
    mob:addGambit(ai.t.SELF,   { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.SHELL    }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.SHELL   })
    mob:addGambit(ai.t.TARGET, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.FLASH    }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.FLASH        })
    mob:addGambit(ai.t.SELF,   { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.REPRISAL }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.REPRISAL     })
    mob:addGambit(ai.t.PARTY,  { ai.c.HPP_LT,     50                 }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.CURE    })
    mob:addGambit(ai.t.SELF,   { ai.c.HPP_LT,     70                 }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.CURE    })
    local enlight = developed and { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.ENLIGHT } or { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.ENLIGHT }
    mob:addGambit(ai.t.SELF,   { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.ENLIGHT  }, enlight)
    mob:addGambit(ai.t.SELF,   { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.PHALANX  }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.PHALANX      })
    if developed then
        mob:addGambit(ai.t.PARTY, { ai.l.OR(
            { ai.c.STATUS, xi.effect.SLEEP_I },
            { ai.c.STATUS, xi.effect.SLEEP_II },
            { ai.c.STATUS, xi.effect.LULLABY }) }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE })
    else
        mob:addGambit(ai.t.PARTY, { ai.c.STATUS, xi.effect.SLEEP_I }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE })
    end

    if developed then
        mob:addGambit(ai.t.TARGET, {
            { ai.c.IS_ECOSYSTEM, xi.ecosystem.UNDEAD },
            { ai.c.CASTER_MPP_GTE, 75 },
        }, { ai.r.MA, ai.s.VAL_BANISHGA, 0 })
    end

    if lvl >= 65 then
        local banish = developed and { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.BANISH } or { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.BANISH_III }
        mob:addGambit(ai.t.TARGET, { ai.c.IS_ECOSYSTEM, xi.ecosystem.UNDEAD }, banish, 45)
    end

    if developed then
        mob:addGambit(ai.t.SELF, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.ENMITY_BOOST }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CRUSADE })
        mob:addGambit(ai.t.TARGET, {
            { ai.c.IS_ECOSYSTEM, xi.ecosystem.UNDEAD },
            { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.SEPULCHER },
        }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.SEPULCHER })
        mob:addGambit(ai.t.SELF, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.RETALIATION }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.RETALIATION })
        mob:addGambit(ai.t.SELF, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.RESTRAINT }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.RESTRAINT })
        mob:addGambit(ai.t.SELF, {
            { ai.c.NOT_STATUS, xi.effect.BLOOD_RAGE },
            { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.WARCRY },
        }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.WARCRY })
        mob:addGambit(ai.t.SELF, {
            { ai.c.NOT_STATUS, xi.effect.WARCRY },
            { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.BLOOD_RAGE },
        }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.BLOOD_RAGE })
        mob:addGambit(ai.t.SELF, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.WARRIORS_CHARGE }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.WARRIORS_CHARGE })
        mob:addGambit(ai.t.TARGET, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.TOMAHAWK }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.TOMAHAWK })
        mob:addGambit(ai.t.SELF, {
            { ai.c.HPP_GTE, 90 },
            { ai.c.NOT_HAS_TOP_ENMITY, 0 },
            { ai.c.NOT_STATUS, xi.effect.DEFENDER },
            { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.BERSERK },
        }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.BERSERK })
        mob:addGambit(ai.t.SELF, {
            { ai.c.HPP_GTE, 75 },
            { ai.c.NOT_HAS_TOP_ENMITY, 0 },
            { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.AGGRESSOR },
        }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.AGGRESSOR })
        mob:addGambit(ai.t.TARGET, {
            { ai.c.IS_ECOSYSTEM, xi.ecosystem.UNDEAD },
            { ai.c.CASTER_MPP_GTE, 75 },
        }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.HOLY }, 30)
    end

    mob:setLocalVar('TrustParityValaineral', 1)

    mob:setTrustTPSkillSettings(ai.tp.OPENER, ai.s.RANDOM, 2000)

    mob:addListener('WEAPONSKILL_USE', 'VALAINERAL_WEAPONSKILL_USE', function(mobArg, target, skill, tp, action, damage)
        if skill:getID() == xi.mobSkill.URIEL_BLADE_1 then -- Uriel Blade
            -- Let the Blade of the Conqueror once again bring glory to the Kingdom!
            if math.randomInt(1, 100) <= 33 then
                local primaryTargetId = nil

                if skill.getPrimaryTargetID ~= nil then
                    primaryTargetId = skill:getPrimaryTargetID()
                end

                if
                    primaryTargetId == nil or
                    primaryTargetId == 0 or
                    target:getID() == primaryTargetId
                then
                    xi.trust.message(mobArg, xi.trust.messageOffset.SPECIAL_MOVE_1)
                end
            end

            mobArg:setLocalVar('[Gambit]LastUrielTime', GetSystemTime())
        end
    end)
end

spellObject.onMobDespawn = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.DESPAWN)
end

spellObject.onMobDeath = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.DEATH)
end

return spellObject
