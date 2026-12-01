-----------------------------------
-- Verify exact developed Trust spell ownership against the approved catalog.
-----------------------------------
describe('Developed Trust learned spell catalogs', function()
    local profiles =
    {
        {
            name   = 'Valaineral',
            summon = xi.magic.spell.VALAINERAL,
            main   = xi.job.PLD,
            sub    = xi.job.WAR,
            ranges = '1-4 12 21-22 28-29 38 43-51 97 106 112 310 476 855',
        },
        {
            name   = 'Iroha II',
            summon = xi.magic.spell.IROHA_II,
            main   = xi.job.SAM,
            sub    = xi.job.WHM,
            ranges = '1-24 28-30 33 38-39 43-59 66-71 81-83 85-96 98 108 110-112 ' ..
                '120-143 205 286 474-475 477 479-485 494 848 893',
        },
    }

    local spellNames = {}
    for name, id in pairs(xi.magic.spell) do
        spellNames[id] = name
    end

    local function expandRanges(ranges)
        local expected = {}
        for range in ranges:gmatch('%S+') do
            local first, last = range:match('^(%d+)%-(%d+)$')
            first = assert(tonumber(first or range))
            last = tonumber(last) or first
            for id = first, last do
                expected[id] = true
            end
        end

        return expected
    end

    local function describeSpell(id, profile)
        local spell = GetSpell(id)
        if not spell then
            return string.format('%d (undefined)', id)
        end

        return string.format('%d (%s, main/support requirements %d/%d)',
            id, spellNames[id] or 'unnamed', spell:getLevel(profile.main), spell:getLevel(profile.sub))
    end

    for _, profile in ipairs(profiles) do
        it(profile.name .. ' learns exactly the approved spell catalog', function()
            xi.test.world:setSetting('main.TRUST_JOB99_VALAINERAL', true)
            xi.test.world:setSetting('main.TRUST_JOB99_IROHA_II', true)
            local owner = xi.test.world:spawnPlayer({ zone = xi.zone.WEST_RONFAURE, job = xi.job.PLD, level = 50 })
            local trust = assert(owner:spawnTrust(profile.summon))
            assert(trust:isDevelopedTrust() and trust:getMainJob() == profile.main and trust:getSubJob() == profile.sub)
            assert(trust:getMainLvl() == 99 and trust:getSubLvl() == 99)

            local expected = expandRanges(profile.ranges)
            local missing, unexpected = {}, {}
            -- Native IDs are bounded by MAX_SPELL_ID in src/map/spell.h.
            for id = 1, 1023 do
                local learned = owner.actions:hasTrustSpell(trust, id)
                if expected[id] and not learned then
                    missing[#missing + 1] = describeSpell(id, profile)
                elseif learned and not expected[id] then
                    unexpected[#unexpected + 1] = describeSpell(id, profile)
                end
            end

            assert(#missing == 0 and #unexpected == 0,
                string.format('missing [%s], unexpected [%s]', table.concat(missing, ', '), table.concat(unexpected, ', ')))
        end)
    end
end)
