describe('Impact equipment requirement', function()
    local spellId = xi.magic.spell.IMPACT
    local hareId = 17186876 -- West Ronfaure Forest Hare.
    ---@type CTestEntity?
    local resetTarget

    after_each(function()
        if resetTarget then
            resetTarget:respawn()
            resetTarget = nil
        end
    end)

    local function prepareCaster()
        xi.test.world:setSetting('map.SUBJOB_RATIO', 3)
        local player = xi.test.world:spawnPlayer({ job = xi.job.RDM, level = 99, zone = xi.zone.WEST_RONFAURE })
        player:changesJob(xi.job.SCH)
        player:setsLevel(59)
        assert(player:getMainLvl() == 99 and player:getSubLvl() == 59)

        local rabbit = assert(player.entities:get(hareId))
        resetTarget = rabbit
        rabbit:respawn()
        assert(player.entities:moveTo(hareId))
        assert(rabbit:isAlive())

        local trace = { starts = 0, finishes = 0 }
        player:addListener('MAGIC_START', 'IMPACT_EQUIPMENT_START', function(_, _, spell)
            if spell:getID() == spellId then
                trace.starts = trace.starts + 1
            end
        end)

        player:addListener('MAGIC_USE', 'IMPACT_EQUIPMENT_USE', function(_, _, spell)
            if spell:getID() == spellId then
                trace.finishes = trace.finishes + 1
            end
        end)

        return player, rabbit, trace
    end

    local function fillMP(player)
        player:setMaxMP(1000)
        player:setMP(player:getMaxMP())
        local mp = player:getMP()
        assert(mp >= GetSpell(spellId):getMPCost(), 'Impact requires enough actual MP to reach admission')
        return mp
    end

    local function equipBody(player, itemId)
        player:addItem(itemId)
        player:equipItem(itemId, nil, xi.slot.BODY)
        assert(player:getEquipID(xi.slot.BODY) == itemId)
        assert(player:getEquipID(xi.slot.HEAD) == 0)
    end

    it('rejects a learned Impact without a qualifying cloak before charging resources', function()
        local player, rabbit, trace = prepareCaster()
        equipBody(player, xi.item.MALIGNANCE_TABARD)
        player:addSpell(spellId, { saveToDB = false })
        assert(player:hasSpell(spellId))
        local mp = fillMP(player)
        player.packets:clear()

        player.actions:useSpell(rabbit, spellId)
        xi.test.world:skipTime(20)

        assert(trace.starts == 0 and trace.finishes == 0 and player:getMP() == mp,
            string.format('native starts=%d finishes=%d MP=%d->%d', trace.starts, trace.finishes, mp, player:getMP()))
        assert(not player:hasRecast(xi.recast.MAGIC, spellId))
        local message
        for _, packet in ipairs(player.packets:getIncoming()) do
            if packet.type == 0x029 and packet.size >= 0x1C then
                message = packet.data[0x18] + 256 * packet.data[0x19]
                if message == xi.msg.basic.MAGIC_CANNOT_CAST then
                    break
                end
            end
        end

        assert(message == xi.msg.basic.MAGIC_CANNOT_CAST, 'expected native spell rejection')
    end)

    it('temporarily grants and natively casts Impact with Twilight Cloak', function()
        local player, rabbit, trace = prepareCaster()
        assert(not player:hasSpell(spellId))
        equipBody(player, xi.item.TWILIGHT_CLOAK)
        assert(player:hasSpell(spellId), 'equipping the cloak must grant the runtime spell')
        local mp = fillMP(player)

        player.actions:useSpell(rabbit, spellId)
        xi.test.world:skipTime(20)

        assert(trace.starts == 1 and trace.finishes == 1)
        assert(player:getMP() < mp)
        assert(player:hasRecast(xi.recast.MAGIC, spellId))

        player:unequipItem(xi.slot.BODY)
        assert(not player:hasSpell(spellId))
    end)

    it('interrupts Impact when its cloak is removed despite a retained spell entry', function()
        local player, rabbit, trace = prepareCaster()
        equipBody(player, xi.item.TWILIGHT_CLOAK)
        fillMP(player)

        player.actions:useSpell(rabbit, spellId)
        assert(trace.starts == 1 and trace.finishes == 0)
        player:unequipItem(xi.slot.BODY)
        assert(player:getEquipID(xi.slot.BODY) == 0)
        player:addSpell(spellId, { saveToDB = false })
        assert(player:hasSpell(spellId))
        local mpAfterGearChange = player:getMP()
        xi.test.world:skipTime(20)

        assert(trace.finishes == 0 and player:getMP() == mpAfterGearChange)
        assert(not player:hasRecast(xi.recast.MAGIC, spellId))
    end)
end)
