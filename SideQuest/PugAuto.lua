-- Automation belongs to the current PUG, not the character's next group.
local SQ = SideQuest
local PugAuto = {}
SQ.PugAuto = PugAuto
local actions = { pass = 0, need = 1, greed = 2 }
local processingLoot = false

local function doProcessLoot()
    local getMethod = C_PartyInfo.GetLootMethod or GetLootMethod
    local method = getMethod and SQ.Unsecret(getMethod())
    if not method or method == "master" or method == 2 then return 0 end
    local looted = 0
    -- high to low: looting a slot can shift the slots after it down, never the ones before it
    for slot = GetNumLootItems(), 1, -1 do
        local slotType = GetLootSlotType(slot)
        if slotType == LOOT_SLOT_MONEY or slotType == LOOT_SLOT_CURRENCY then
            LootSlot(slot)
            looted = looted + 1
        elseif slotType == LOOT_SLOT_ITEM then
            local link = SQ.Unsecret(GetLootSlotLink(slot))
            if link then
                local _, _, quality, _, _, _, _, _, equipLoc, _, _, _, _, bindType = SQ.GetItemInfo(link)
                if quality and quality <= 1 and equipLoc == "" and bindType == 0 then
                    LootSlot(slot)
                    looted = looted + 1
                end
            end
        end
    end
    return looted
end

function PugAuto.ProcessLoot()
    local run = SQ.PugLoot.Run()
    if processingLoot or not run or not run.autoLoot then return 0 end
    processingLoot = true
    local ok, count = pcall(doProcessLoot)
    processingLoot = false
    if not ok then error(count) end
    return count
end
SQ.On("LOOT_OPENED", PugAuto.ProcessLoot)

-- Roll IDs can repeat across runs. Ignore re-entry, and forget a roll when
-- the server closes it. Don't put client roll IDs in SavedVariables.
local current, handled
function PugAuto.HandleLootRoll(rollID)
    local run = SQ.PugLoot.Run()
    if not run or not next(run.rolls) then return true end
    if current ~= run then current, handled = run, {} end
    if handled[rollID] then return true end
    local link = SQ.Unsecret(GetLootRollItemLink(rollID))
    if not link then return false end
    local choice = run.rolls[tonumber(link:match("item:(%d+)"))]
    local action = actions[choice]
    if not action then return true end

    local _, name, _, _, binds, need, greed = GetLootRollItemInfo(rollID)
    if not SQ.Unsecret(name) then return false end
    handled[rollID] = true
    if choice ~= "pass" and SQ.Unsecret(binds) ~= false then
        SQ.Print(name .. ": check binding manually. Pickup binds are never auto-confirmed.")
    elseif (choice == "need" and not SQ.Unsecret(need)) or (choice == "greed" and not SQ.Unsecret(greed)) then
        SQ.Print(name .. ": " .. choice .. " unavailable. Respond manually.")
    else
        RollOnLoot(rollID, action)
    end
    return true
end

SQ.On("START_LOOT_ROLL", function(id)
    if PugAuto.HandleLootRoll(id) then return end
    local initial = current
    C_Timer.After(0.5, function()
        if initial == SQ.PugLoot.Run() then PugAuto.HandleLootRoll(id) end
    end)
end)
SQ.On("CANCEL_LOOT_ROLL", function(id)
    if handled then handled[id] = nil end
end)
SQ.On("SQ_PUG_CHANGED", function()
    if current and current ~= SQ.PugLoot.Run() then current, handled = nil, nil end
end)
SQ.RegisterGameEvent("START_LOOT_ROLL")
SQ.RegisterGameEvent("CANCEL_LOOT_ROLL")
