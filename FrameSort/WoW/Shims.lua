-- luacheck: ignore 113
---@diagnostic disable: undefined-global
---@type string, Addon
local _, addon = ...
local wow = addon.WoW.Api

-- shims for older clients
local version = GetBuildInfo and GetBuildInfo()
local nextFrameId = 1
local isWotlkPrivate = version == "3.3.5"
local isMoP = version ~= nil and version:match("^5%.") ~= nil

local function FrameShims(frame)
    -- classic
    if not frame.Text and frame.text then
        frame.Text = frame.text
    end

    -- wotlk private
    if not frame.Text then
        local name = frame.GetName and frame:GetName()
        local textFrame = name and _G[name .. "Text"]

        if textFrame then
            frame.Text = {
                SetFontObject = function(_, fontName)
                    return textFrame:SetFontObject(fontName)
                end,
                SetText = function(_, text)
                    textFrame:SetText(text)
                end,
            }
        end

        local originalCreateFontString = frame.CreateFontString
        frame.CreateFontString = function(...)
            local fontString = originalCreateFontString(...)
            FrameShims(fontString)
            return fontString
        end
    end

    -- wotlk private
    frame.SetShown = frame.SetShown or function(self, show)
        if show then
            self:Show()
        else
            self:Hide()
        end
    end

    -- wotlk private
    frame.SetAttributeNoHandler = frame.SetAttributeNoHandler or function(self, ...)
        self:SetAttribute(...)
    end

    -- wotlk private
    frame.SetObeyStepOnDrag = frame.SetObeyStepOnDrag or function() end
end

local createFrame = wow.CreateFrame -- luaconv: captures the original before the shim below replaces it

wow.CreateFrame = function(frameType, name, parent, template, id)
    if not name and (isWotlkPrivate or (isMoP and template)) then
        -- wotlk private requires name to not be nil
        name = "FSDummyName" .. nextFrameId
        nextFrameId = nextFrameId + 1
    end

    -- wotlk private doesn't have this
    if template == "BackdropTemplate" and not BackdropTemplateMixin then
        template = nil
    end

    local frame = createFrame(frameType, name, parent, template, id)
    FrameShims(frame)
    return frame
end

wow.RegisterAttributeDriver = wow.RegisterAttributeDriver
    or function(frame, attribute, conditional)
        local attributeWithoutState = string.gsub(attribute, "state%-", "")
        wow.RegisterStateDriver(frame, attributeWithoutState, conditional)
    end

wow.UnregisterAttributeDriver = wow.UnregisterAttributeDriver
    or function(frame, attribute)
        local attributeWithoutState = string.gsub(attribute, "state%-", "")
        wow.UnregisterStateDriver(frame, attributeWithoutState)
    end

-- for unit tests
wow.CopyTable = wow.CopyTable
    or function(t)
        if type(t) ~= "table" then
            return t
        end

        local out = {}
        for k, v in pairs(t) do
            out[k] = wow.CopyTable(v)
        end

        return out
    end

wow.wipe = wow.wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end

wow.IsInGroup = wow.IsInGroup
    or function()
        if GetNumGroupMembers then
            return GetNumGroupMembers() > 0
        end

        if GetNumRaidMembers and GetNumRaidMembers() > 0 then
            return true
        end

        if GetNumPartyMembers and GetNumPartyMembers() > 0 then
            return true
        end

        return false
    end

wow.IsInRaid = wow.IsInRaid or function()
    if GetNumRaidMembers and GetNumRaidMembers() > 0 then
        return true
    end

    return false
end

wow.GetTimePreciseSec = wow.GetTimePreciseSec or function()
    return debugprofilestop() / 1000
end

wow.issecretvalue = wow.issecretvalue or function()
    return false
end

wow.GetAddOnEnableState = function(name, character)
    -- This client keeps the classic GetAddOnInfo(name) API; C_AddOns only has
    -- four helper functions and the global GetAddOnEnableState expects a
    -- character name plus a numeric addon index (not an addon name).
    local getAddonInfo = C_AddOns and C_AddOns.GetAddOnInfo or _G.GetAddOnInfo
    if not getAddonInfo then
        return 0
    end
    local ok, _, _, _, enabled, loadable = pcall(getAddonInfo, name)
    if not ok then
        return 0
    end
    if enabled ~= nil and enabled ~= false and enabled ~= 0 and loadable ~= false then
        return 2
    end
    return 0
end
