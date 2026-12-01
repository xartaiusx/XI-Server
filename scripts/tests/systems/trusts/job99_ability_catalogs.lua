-----------------------------------
-- Verify the loaded native job-ability admission for the approved Trust profiles.
-----------------------------------
describe('Developed Trust job ability catalogs', function()
    local profiles =
    {
        {
            name   = 'Valaineral',
            summon = xi.magic.spell.VALAINERAL,
            main   = xi.job.PLD,
            sub    = xi.job.WAR,
            abilities =
            {
                xi.jobAbility.MIGHTY_STRIKES, xi.jobAbility.BERSERK, xi.jobAbility.WARCRY, xi.jobAbility.DEFENDER,
                xi.jobAbility.AGGRESSOR, xi.jobAbility.PROVOKE, xi.jobAbility.WARRIORS_CHARGE, xi.jobAbility.TOMAHAWK,
                xi.jobAbility.RETALIATION, xi.jobAbility.RESTRAINT, xi.jobAbility.BLOOD_RAGE, xi.jobAbility.BRAZEN_RUSH,
                xi.jobAbility.INVINCIBLE, xi.jobAbility.SHIELD_BASH, xi.jobAbility.HOLY_CIRCLE, xi.jobAbility.SENTINEL,
                xi.jobAbility.COVER, xi.jobAbility.RAMPART, xi.jobAbility.FEALTY, xi.jobAbility.CHIVALRY,
                xi.jobAbility.DIVINE_EMBLEM, xi.jobAbility.SEPULCHER, xi.jobAbility.PALISADE, xi.jobAbility.INTERVENE,
                xi.jobAbility.MAJESTY,
            },
        },
        {
            name   = 'Iroha II',
            summon = xi.magic.spell.IROHA_II,
            main   = xi.job.SAM,
            sub    = xi.job.WHM,
            abilities =
            {
                xi.jobAbility.MEIKYO_SHISUI, xi.jobAbility.THIRD_EYE, xi.jobAbility.MEDITATE, xi.jobAbility.WARDING_CIRCLE,
                xi.jobAbility.SHIKIKOYO, xi.jobAbility.BLADE_BASH, xi.jobAbility.HASSO, xi.jobAbility.SEIGAN,
                xi.jobAbility.SEKKANOKI, xi.jobAbility.SENGIKORI, xi.jobAbility.HAMANOHA, xi.jobAbility.HAGAKURE,
                xi.jobAbility.KONZEN_ITTAI, xi.jobAbility.YAEGASUMI, xi.jobAbility.BENEDICTION, xi.jobAbility.DIVINE_SEAL,
                xi.jobAbility.MARTYR, xi.jobAbility.DEVOTION, xi.jobAbility.AFFLATUS_SOLACE, xi.jobAbility.AFFLATUS_MISERY,
                xi.jobAbility.DIVINE_CARESS, xi.jobAbility.SACROSANCTITY, xi.jobAbility.ASYLUM,
            },
        },
    }

    before_each(function()
        xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
    end)

    local function spawnOwner()
        return xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 50 })
    end

    local abilityNames = {}
    for name, id in pairs(xi.jobAbility) do
        abilityNames[id] = name
    end

    for _, profile in ipairs(profiles) do
        it(profile.name .. ' admits exactly the approved loaded job abilities', function()
            local owner = spawnOwner()
            local trust = assert(owner:spawnTrust(profile.summon))
            assert(trust:isDevelopedTrust() and trust:getMainJob() == profile.main and trust:getSubJob() == profile.sub)
            assert(trust:getMainLvl() == 99 and trust:getSubLvl() == 99)
            assert(trust:hasMainJobAccess(profile.main) and trust:hasMainJobAccess(profile.sub))

            local expected = {}
            for _, abilityId in ipairs(profile.abilities) do
                assert(not expected[abilityId], 'approved list contains a duplicate ability')
                expected[abilityId] = true
            end

            local missing, unexpected = {}, {}
            -- The native loader admits IDs below MAX_ABILITY_ID in src/map/ability.h.
            for abilityId = 0, 970 do
                local admitted = owner.actions:hasTrustAbility(trust, abilityId)
                if expected[abilityId] and not admitted then
                    table.insert(missing, string.format('%s (%d)', abilityNames[abilityId] or 'undefined', abilityId))
                elseif admitted and not expected[abilityId] then
                    table.insert(unexpected, string.format('%s (%d)', abilityNames[abilityId] or 'unlisted', abilityId))
                end
            end

            assert(#missing == 0 and #unexpected == 0,
                string.format('missing [%s], unexpected [%s]', table.concat(missing, ', '), table.concat(unexpected, ', ')))
        end)
    end

    it('restricts the loaded ability check to an owned developed fixture Trust and valid IDs', function()
        local owner = spawnOwner()
        local stranger = spawnOwner()
        local iroha = assert(owner:spawnTrust(xi.magic.spell.IROHA_II))
        local abilityId = xi.jobAbility.DEVOTION

        -- Read only. This merit ability remains visible without spending resources or starting a recast.
        local hp, mp, tp = iroha:getHP(), iroha:getMP(), iroha:getTP()
        local recast = assert(GetAbility(abilityId)):getRecastID()
        assert(not iroha:hasRecast(xi.recast.ABILITY, recast))
        assert(owner.actions:hasTrustAbility(iroha, abilityId))
        assert(iroha:getHP() == hp and iroha:getMP() == mp and iroha:getTP() == tp)
        assert(not iroha:hasRecast(xi.recast.ABILITY, recast))
        assert(not stranger.actions:hasTrustAbility(iroha, abilityId))
        assert(not owner.actions:hasTrustAbility(owner, abilityId))
        assert(not owner.actions:hasTrustAbility(nil, abilityId))
        assert(not owner.actions:hasTrustAbility(iroha, xi.jobAbility.MANAFONT))
        assert(not owner.actions:hasTrustAbility(iroha, 971))
        assert(not owner.actions:hasTrustAbility(iroha, 65535))

        xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', false)
        local legacy = assert(stranger:spawnTrust(xi.magic.spell.IROHA_II))
        assert(not legacy:isDevelopedTrust())
        assert(not stranger.actions:hasTrustAbility(legacy, abilityId))
    end)
end)
