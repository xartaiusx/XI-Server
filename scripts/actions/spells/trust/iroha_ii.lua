-----------------------------------
-- Trust: Iroha II
-----------------------------------
require('scripts/globals/spells/damage_spell')
require('scripts/globals/spells/healing_spell')

---@type TSpellTrust
local spellObject = {}

spellObject.onMagicCastingCheck = function(caster, target, spell)
    return xi.trust.canCast(caster, spell, xi.magic.spell.IROHA)
end

spellObject.onSpellCast = function(caster, target, spell)
    return xi.trust.spawn(caster, spell)
end

spellObject.onSpellPrecast = function(caster, spell)
    if caster:isDevelopedTrust() then
        xi.spells.damage.prepareIrohaMiseryBanish(caster, spell)
    end
end

local cleanses =
{
    { xi.effect.DOOM,        xi.magic.spell.CURSNA    },
    { xi.effect.PETRIFICATION, xi.magic.spell.STONA  },
    { xi.effect.SILENCE,     xi.magic.spell.SILENA   },
    { xi.effect.PARALYSIS,   xi.magic.spell.PARALYNA },
    { xi.effect.CURSE_I,     xi.magic.spell.CURSNA   },
    { xi.effect.CURSE_II,    xi.magic.spell.CURSNA   },
    { xi.effect.BANE,        xi.magic.spell.CURSNA   },
    { xi.effect.PLAGUE,      xi.magic.spell.VIRUNA   },
    { xi.effect.DISEASE,     xi.magic.spell.VIRUNA   },
    { xi.effect.BLINDNESS,   xi.magic.spell.BLINDNA  },
    { xi.effect.POISON,      xi.magic.spell.POISONA  },
}

local function addGambits(mob)
    -- Recovery can take precedence over weapon skills without turning a
    -- healthy party's Samurai into a full-time healer.
    mob:addGambit(ai.t.PARTY, { { ai.c.HPP_LT, 20 }, { ai.c.CASTER_MPP_LT, 15 } }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.BENEDICTION })
    mob:addGambit(ai.t.SELF, { { ai.c.IROHA_RECOVERY, 0 }, { ai.c.TP_GTE, 1000 } }, { ai.r.MS, ai.s.SPECIFIC, 3738 })
    mob:addGambit(ai.t.PARTY, { { ai.c.HPP_LT, 15 }, { ai.c.HP_MISSING, 1200 } }, { ai.r.MA, ai.s.IROHA_CURE, 0 })
    mob:addGambit(ai.t.PARTY, { { ai.c.HPP_LT, 20 }, { ai.c.HP_MISSING, 850 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE_VI })
    mob:addGambit(ai.t.PARTY, { { ai.c.HPP_LT, 30 }, { ai.c.HP_MISSING, 600 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE_V })
    mob:addGambit(ai.t.PARTY, { { ai.c.HPP_LT, 40 }, { ai.c.HP_MISSING, 250 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE_IV })

    for _, status in ipairs({ xi.effect.SLEEP_I, xi.effect.SLEEP_II, xi.effect.LULLABY }) do
        mob:addGambit(ai.t.PARTY, { ai.c.STATUS, status }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE })
    end

    for _, cleanse in ipairs(cleanses) do
        if cleanse[1] == xi.effect.PARALYSIS then
            -- Preserve a last affordable urgent Cure ahead of group cleansing.
            mob:addGambit(ai.t.PARTY, { { ai.c.HPP_LT, 40 }, { ai.c.HP_MISSING, 60 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE_II })
            mob:addGambit(ai.t.SELF, { ai.c.ALWAYS, 0 }, { ai.r.MA, ai.s.IROHA_ESUNA, 0 })
        end

        -- Higher-priority heals and cleanses run before this optional setup.
        if cleanse[1] == xi.effect.BLINDNESS then
            mob:addGambit(ai.t.PARTY, {
                { ai.c.STATUS, xi.effect.BLINDNESS },
                { ai.c.NOT_STATUS, xi.effect.DIVINE_CARESS_II },
                { ai.c.HPP_GTE, 65 },
                { ai.c.CASTER_HPP_GTE, 65 },
                { ai.c.CASTER_MPP_GTE, 20 },
                { ai.c.CASTER_NOT_STATUS, xi.effect.DIVINE_CARESS_I },
                { ai.c.CASTER_NOT_STATUS, xi.effect.SILENCE },
                { ai.c.CASTER_NOT_STATUS, xi.effect.MUTE },
                { ai.c.CASTER_NOT_STATUS, xi.effect.OMERTA },
            }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.DIVINE_CARESS })
        end

        mob:addGambit(ai.t.PARTY, { ai.c.STATUS, cleanse[1] }, { ai.r.MA, ai.s.SPECIFIC, cleanse[2] })
    end

    mob:addGambit(ai.t.PARTY, { ai.c.STATUS_FLAG, xi.effectFlag.ERASABLE }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.ERASE })
    mob:addGambit(ai.t.SELF, { ai.c.ALWAYS, 0 }, { ai.r.MA, ai.s.IROHA_CURAGA, 0 })
    mob:addGambit(ai.t.PARTY, { { ai.c.HPP_LT, 65 }, { ai.c.HP_MISSING, 150 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE_III })
    mob:addGambit(ai.t.PARTY, { { ai.c.HPP_LT, 55 }, { ai.c.HP_MISSING, 60 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE_II })
    mob:addGambit(ai.t.PARTY, { ai.c.HPP_LT, 40 }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.CURE })

    mob:addGambit(ai.t.TARGET, {
        { ai.c.CASTING_ELE_MA_AOE, 0 },
        { ai.c.NOT_STATUS, xi.effect.STUN },
    }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.BLADE_BASH })

    mob:addGambit(ai.t.SELF, { { ai.c.HAS_TOP_ENMITY, 0 }, { ai.c.NOT_STATUS, xi.effect.SEIGAN } }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.SEIGAN })
    mob:addGambit(ai.t.SELF, { { ai.c.HAS_TOP_ENMITY, 0 }, { ai.c.NOT_STATUS, xi.effect.THIRD_EYE } }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.THIRD_EYE })
    mob:addGambit(ai.t.SELF, { { ai.c.NOT_HAS_TOP_ENMITY, 0 }, { ai.c.NOT_STATUS, xi.effect.HASSO } }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.HASSO })
    mob:addGambit(ai.t.SELF, { { ai.c.TP_LT, 1500 }, { ai.c.HPP_GTE, 50 } }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.MEDITATE })
    mob:addGambit(ai.t.TARGET, { { ai.c.MB_ELEMENT_AVAILABLE, xi.element.FIRE }, { ai.c.CASTER_MPP_GTE, 65 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.FLARE_II })

    mob:addGambit(ai.t.TARGET, {
        { ai.c.IS_ECOSYSTEM, xi.ecosystem.DEMON },
        { ai.c.CASTER_STATUS_MISSING_OR_EXPIRING, xi.effect.WARDING_CIRCLE },
    }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.WARDING_CIRCLE })
    mob:addGambit(ai.t.TARGET, {
        { ai.c.IS_ECOSYSTEM, xi.ecosystem.DEMON },
        { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.HAMANOHA },
    }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.HAMANOHA })

    -- Reserve Silence for targets showing elemental magic after urgent support and Samurai actions.
    mob:addGambit(ai.t.TARGET, {
        { ai.c.CASTING_ELEMENT_MA, 0 },
        { ai.c.NOT_STATUS, xi.effect.SILENCE },
        { ai.c.NOT_STATUS, xi.effect.STUN },
        { ai.c.CASTER_MPP_GTE, 55 },
    }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.SILENCE })

    -- Slow later casts when Silence is unavailable, while leaving skillchain windows clear.
    mob:addGambit(ai.t.TARGET, {
        { ai.c.CASTING_ELEMENT_MA, 0 },
        { ai.c.NOT_SC_AVAILABLE, 0 },
        { ai.c.NOT_STATUS, xi.effect.ADDLE },
        { ai.c.NOT_STATUS, xi.effect.SILENCE },
        { ai.c.NOT_STATUS, xi.effect.STUN },
        { ai.c.CASTER_MPP_GTE, 65 },
    }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.ADDLE })

    mob:addGambit(ai.t.SELF, { { ai.c.MPP_GTE, 40 }, { ai.c.NOT_STATUS, xi.effect.AFFLATUS_SOLACE }, { ai.c.NOT_STATUS, xi.effect.AFFLATUS_MISERY } }, { ai.r.JA, ai.s.SPECIFIC, xi.ja.AFFLATUS_SOLACE })
    mob:addGambit(ai.t.SELF, { { ai.c.PARTY_DEFENSE_MISSING, xi.effect.PROTECT }, { ai.c.CASTER_MPP_GTE, 70 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.PROTECTRA_V }, 15)
    mob:addGambit(ai.t.SELF, { { ai.c.PARTY_DEFENSE_MISSING, xi.effect.SHELL }, { ai.c.CASTER_MPP_GTE, 70 } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.SHELLRA_V }, 15)
    -- Cover allies whose missing defenses are outside the area cast.
    mob:addGambit(ai.t.PARTY, { { ai.c.NOT_STATUS, xi.effect.PROTECT }, { ai.c.CASTER_MPP_GTE, 70 } }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.PROTECT }, 15)
    mob:addGambit(ai.t.PARTY, { { ai.c.NOT_STATUS, xi.effect.SHELL }, { ai.c.CASTER_MPP_GTE, 70 } }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.SHELL }, 15)
    mob:addGambit(ai.t.SELF, { { ai.c.MPP_GTE, 85 }, { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.RERAISE } }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.RERAISE_IV })
    mob:addGambit(ai.t.SELF, { { ai.c.MPP_GTE, 85 }, { ai.c.NOT_STATUS, xi.effect.RERAISE } }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.RERAISE })
    -- Treat a stable party member's sustained damage without spending the emergency MP reserve.
    mob:addGambit(ai.t.PARTY, {
        { ai.c.HPP_GTE, 65 },
        { ai.c.HPP_LT, 85 },
        { ai.c.HP_MISSING, 120 },
        { ai.c.CASTER_MPP_GTE, 55 },
        { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.REGEN },
    }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.REGEN })
    -- Maintain melee support after higher-priority combat and recovery actions.
    mob:addGambit(ai.t.SELF, {
        { ai.c.MPP_GTE, 55 },
        { ai.c.STATUS_MISSING_OR_EXPIRING, xi.effect.AUSPICE },
    }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.AUSPICE })

    -- Haste I is optional melee support. Active Haste may be a stronger allied buff.
    mob:addGambit(ai.t.MELEE, {
        { ai.c.NOT_HAS_TOP_ENMITY, 0 },
        { ai.c.CASTER_HPP_GTE, 65 },
        { ai.c.CASTER_MPP_GTE, 65 },
        { ai.c.NOT_STATUS, xi.effect.HASTE },
        { ai.c.NOT_STATUS, xi.effect.FLURRY_II },
    }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.HASTE })

    -- Protect a subsequent cast when a healthy Samurai is taking tank pressure.
    mob:addGambit(ai.t.SELF, {
        { ai.c.HAS_TOP_ENMITY, 0 },
        { ai.c.HPP_GTE, 65 },
        { ai.c.HPP_LT, 90 },
        { ai.c.MPP_GTE, 65 },
        { ai.c.TP_LT, 1000 },
        { ai.c.NOT_STATUS, xi.effect.AQUAVEIL },
    }, { ai.r.MA, ai.s.SPECIFIC, xi.magic.spell.AQUAVEIL }, 120)

    -- Spend spare MP against vulnerable undead after recovery and Samurai actions.
    -- An available skillchain or enough TP for a weapon skill takes priority.
    mob:addGambit(ai.t.TARGET, {
        { ai.c.IS_ECOSYSTEM, xi.ecosystem.UNDEAD },
        { ai.c.CASTER_HPP_GTE, 65 },
        { ai.c.CASTER_MPP_GTE, 75 },
        { ai.c.CASTER_TP_LT, 1000 },
        { ai.c.NOT_SC_AVAILABLE, 0 },
        { ai.c.NOT_STATUS, xi.effect.SLEEP_I },
        { ai.c.NOT_STATUS, xi.effect.SLEEP_II },
        { ai.c.NOT_STATUS, xi.effect.LULLABY },
    }, { ai.r.MA, ai.s.HIGHEST, xi.magic.spellFamily.BANISH }, 15)

    mob:setTrustTPSkillSettings(ai.tp.CLOSER_UNTIL_TP, ai.s.HIGHEST, 3000)
end

spellObject.onMobSpawn = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.SPAWN)

    if mob:isDevelopedTrust() then
        addGambits(mob)
    end
end

spellObject.onMobDespawn = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.DESPAWN)
end

spellObject.onMobDeath = function(mob)
    xi.trust.message(mob, xi.trust.messageOffset.DEATH)
end

return spellObject
