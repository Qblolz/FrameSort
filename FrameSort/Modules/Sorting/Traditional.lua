---@type string, Addon
local _, addon = ...
local wow = addon.WoW.Api
local fsCompare = addon.Modules.Sorting.Comparer
local fsFrame = addon.WoW.Frame
local fsLog = addon.Logging.Log
---@class TraditionalSorter
local M = {}
addon.Modules.Sorting.Traditional = M

-- On this hybrid 5.4.8 client Blizzard's CompactPartyFrame and
-- CompactRaidFrameContainer are protected. The traditional sorter installs an
-- insecure flow sort function with SetFlowSortFunction(); when Blizzard later
-- calls RefreshMembers() during combat (GROUP_ROSTER_UPDATE / UNIT_PET), it
-- invokes that insecure closure and the protected SetSize() that follows is
-- blocked (ADDON_ACTION_BLOCKED for FrameSort). Suppress those container events
-- while in combat so the tainted path is never executed under combat lockdown.
local function SetFlowSort(container, sortFunction)
    if not container or fsFrame:IsForbidden(container) then
        return false
    end
    if not container:IsVisible() or not container.SetFlowSortFunction then
        return false
    end
    container._fsTraditionalSortFunc = sortFunction
    container:SetFlowSortFunction(sortFunction)
    return true
end

local combatEvents = {
    {
        getFrame = function() return wow.CompactPartyFrame end,
        events = { "GROUP_ROSTER_UPDATE" },
    },
    {
        getFrame = function() return wow.CompactRaidFrameContainer end,
        events = { "GROUP_ROSTER_UPDATE", "UNIT_PET" },
    },
}

local function SuppressCombatEvents()
    local suppressed = {}
    for _, entry in ipairs(combatEvents) do
        local frame = entry.getFrame()
        if frame and not fsFrame:IsForbidden(frame)
            and frame.flowSortFunc and frame.flowSortFunc == frame._fsTraditionalSortFunc
        then
            for _, event in ipairs(entry.events) do
                frame:UnregisterEvent(event)
                suppressed[#suppressed + 1] = { frame = frame, event = event }
            end
        end
    end
    M.suppressedEvents = suppressed
end

local function RestoreCombatEvents()
    local suppressed = M.suppressedEvents
    M.suppressedEvents = nil
    if not suppressed or #suppressed == 0 then
        return
    end
    for _, entry in ipairs(suppressed) do
        pcall(entry.frame.RegisterEvent, entry.frame, entry.event)
    end
    if wow.InCombatLockdown() then
        return
    end
    -- Catch up on any roster/pet update missed during combat. Calling
    -- SetFlowSortFunction() again triggers TryUpdate()/RefreshMembers() now
    -- that protected updates are allowed.
    for _, entry in ipairs(combatEvents) do
        local frame = entry.getFrame()
        if frame and not fsFrame:IsForbidden(frame) and frame._fsTraditionalSortFunc
            and frame.flowSortFunc == frame._fsTraditionalSortFunc and frame.SetFlowSortFunction
        then
            pcall(frame.SetFlowSortFunction, frame, frame._fsTraditionalSortFunc)
        end
    end
end

local combatFrame = wow.CreateFrame("Frame")
combatFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
combatFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        SuppressCombatEvents()
    elseif event == "PLAYER_REGEN_ENABLED" then
        RestoreCombatEvents()
    end
end)

---Attempts to sort Blizzard party frames.
---@return boolean sorted true if sorted, otherwise false.
function M:TrySort()
    local friendlyEnabled, _, _, _ = fsCompare:FriendlySortMode()

    if not friendlyEnabled then
        return false
    end

    local start = wow.GetTimePreciseSec()
    local sorted = false
    local sortFunction = fsCompare:SortFunction()

    if sortFunction == nil then
        return false
    end

    if not wow.InCombatLockdown() then
        if SetFlowSort(wow.CompactRaidFrameContainer, sortFunction) then
            sorted = true
        end

        if SetFlowSort(wow.CompactPartyFrame, sortFunction) then
            sorted = true
        end
    end

    local stop = wow.GetTimePreciseSec()
    fsLog:Debug("Traditional sort took %fms, result: %s.", (stop - start) * 1000, sorted and "sorted" or "not sorted")

    return sorted
end
