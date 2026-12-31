-- FastTravel: click discovered flight points on the world map to teleport for the exact NPC fare.
-- Communication: hidden add-on messages under the "FTP" prefix.

local ADDON, ns = ...

local PREFIX = "FTP"
local isCN = (GetLocale and GetLocale() == "zhCN")
local L = isCN and {
    title = "飞行点传送",
    confirm = "确认传送",
    cancel = "取消",
    cost = "费用：%s",
    costFree = "费用：免费",
    body = "起点：%s\n终点：%s\n%s",
    clickHint = "点击传送",
    notDiscovered = "该飞行点尚未解锁。",
    disabled = "传送功能当前未开启。",
    timeout = "查询超时，请重新打开地图。",
    noRoute = "没有可用的飞行航线。",
    busy = "当前状态无法传送。",
    noGold = "金币不足。",
    cooldown = "传送冷却中，请稍候。",
    failed = "传送失败：%s",
    done = "已传送至 %s",
    noLocalFlightPoints = "当前大陆没有飞行点，可切换到其他大陆地图查看传送点（固定 %s）。",
} or {
    title = "Fast Travel",
    confirm = "Teleport",
    cancel = "Cancel",
    cost = "Cost: %s",
    costFree = "Cost: Free",
    body = "From: %s\nTo: %s\n%s",
    clickHint = "Click to teleport",
    notDiscovered = "Flight point not discovered.",
    disabled = "Fast travel is disabled on this server.",
    timeout = "Query timed out, reopen the map.",
    noRoute = "No flight route available.",
    busy = "You cannot fast travel right now.",
    noGold = "Not enough gold.",
    cooldown = "Please wait before travelling again.",
    failed = "Teleport failed: %s",
    done = "Travelled to %s",
    noLocalFlightPoints = "There are no flight points on this continent. Switch to another continent's map to view destinations (flat %s).",
}

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
elseif RegisterAddonMessagePrefix then
    pcall(RegisterAddonMessagePrefix, PREFIX)
end

local pending = nil
local lastQuery = 0
local lastMapID = nil
local altVisible = false
local lastAltCheck = 0
local pins = {}
local pinsByNode = {}
local selected = nil
local dialog = nil
local positionedCount = 0
local hintShownForMap = nil

local function FirstNodeCost()
    if not pending then return 0 end
    for _, node in pairs(pending.nodes) do
        return node.cost or 0
    end
    return 0
end

local function Out(text)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99FastTravel|r: " .. tostring(text)) end
end

local function Sanitize(field)
    return tostring(field or ""):gsub("|", "/")
end

local function SelfChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if (IsInGroup and IsInGroup()) or (GetNumPartyMembers and GetNumPartyMembers() > 0) then return "PARTY" end
    return "WHISPER", UnitName and UnitName("player") or nil
end

local function FormatMoney(copper)
    copper = tonumber(copper) or 0
    if copper <= 0 then return "0" end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local bronze = copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "|cffffd700g|r" end
    if silver > 0 then parts[#parts + 1] = silver .. "|cffc7c7cfs|r" end
    if bronze > 0 or #parts == 0 then parts[#parts + 1] = bronze .. "|cffeda55fc|r" end
    return table.concat(parts, " ")
end

local function SendQuery(force)
    local now = GetTime and GetTime() or 0
    if not force and now - lastQuery < 0.6 then return end
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
    if not send then return end
    local seq = string.format("%x%04x", math.floor(now * 1000) % 0xffffff, math.random(0, 0xffff))
    pending = { seq = seq, expires = now + 8, originId = 0, originName = "?", nodes = {} }
    lastQuery = now
    local channel, me = SelfChannel()
    local ok = pcall(send, PREFIX, "Q|" .. seq, channel, me)
    if not ok then pending = nil end
end

local function OnLine(text)
    local tag, a, b, c, d, e, f, g, h = strsplit("|", text)
    if tag == "R" then
        local code = tonumber(a) or 0
        local msg = b or ""
        if code == 0 then
            if dialog then dialog:Hide() end
            if WorldMapFrame and WorldMapFrame:IsShown() then WorldMapFrame:Hide() end
            RefreshPins()
            Out(string.format(L.done, Sanitize(msg)))
        elseif code == 5 then
            Out(L.noGold .. " " .. Sanitize(msg))
        elseif code == 6 then
            Out(L.cooldown)
        else
            Out(string.format(L.failed, Sanitize(msg)))
        end
        return
    end
    if not pending or a ~= pending.seq then return end
    if tag == "H" then
        pending.originId = tonumber(b) or 0
        pending.originName = Sanitize(c)
    elseif tag == "U" then
        local nodeId = tonumber(b)
        if nodeId then
            pending.nodes[nodeId] = {
                id = nodeId,
                cost = tonumber(c) or 0,
                name = Sanitize(d),
                mapId = tonumber(e) or 0,
            }
        end
    elseif tag == "E" then
        pending.done = true
        pending.expires = 0
        RefreshPins()
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:SetScript("OnEvent", function(_, event, prefix, text)
    if event ~= "CHAT_MSG_ADDON" or prefix ~= PREFIX or not text then return end
    local ok, err = pcall(OnLine, text)
    if not ok then Out("parse error: " .. tostring(err)) end
end)
ev:SetScript("OnUpdate", function()
    local now = GetTime and GetTime() or 0
    if pending and not pending.done and pending.expires > 0 and now > pending.expires then
        pending = nil
        Out(L.timeout)
    end
    if now - lastAltCheck >= 0.05 then
        lastAltCheck = now
        local shown = (WorldMapFrame and WorldMapFrame:IsShown() and IsAltKeyDown and IsAltKeyDown()) or false
        if shown ~= altVisible then
            altVisible = shown
            RefreshPins()
        end
        if WorldMapFrame and WorldMapFrame:IsShown() then
            local mapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID() or nil
            if mapId ~= lastMapID then
                lastMapID = mapId
                SendQuery(true)
                RefreshPins()
            elseif altVisible then
                PositionPins()
            end
        end
        if altVisible and WorldMapFrame and WorldMapFrame:IsShown() then
            local mapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID() or nil
            if pending and pending.done and positionedCount == 0 and next(pending.nodes) ~= nil then
                if hintShownForMap ~= mapId then
                    hintShownForMap = mapId
                    Out(string.format(L.noLocalFlightPoints, FormatMoney(FirstNodeCost())))
                end
            elseif positionedCount > 0 then
                hintShownForMap = nil
            end
        end
    end
end)

-- Resolve a flight point's normalized position on the currently displayed UI map
-- using the client's own taxi node data (C_TaxiMap.GetAllTaxiNodes / GetTaxiNodesForMap).
local function TaxiNodeList(mapId)
    if not C_TaxiMap or not mapId then return nil end
    if C_TaxiMap.GetAllTaxiNodes then
        local ok, list = pcall(C_TaxiMap.GetAllTaxiNodes, mapId)
        if ok and type(list) == "table" and #list > 0 then return list end
    end
    if C_TaxiMap.GetTaxiNodesForMap then
        local ok, list = pcall(C_TaxiMap.GetTaxiNodesForMap, mapId)
        if ok and type(list) == "table" then return list end
    end
    return nil
end

local function NodePositionFromList(list, nodeId)
    if not list then return nil end
    for _, n in ipairs(list) do
        if type(n) == "table" then
            local id = n.nodeID or n.nodeId or n.NodeID or n.id or n.taxiNodeID
            if id == nodeId then
                local p = n.position or n.pos or n.Position or (n.x and n)
                if type(p) == "table" and p.x and p.y then return p.x, p.y end
            end
        end
    end
    return nil
end

local function NodePosition(node, mapId)
    return NodePositionFromList(TaxiNodeList(mapId), node.id)
end

-- Alt-only overlay pins, parented to WorldMapFrame (which does NOT zoom-scale) and positioned
-- from the map canvas' real screen rect so each icon lands exactly on its flight point and keeps
-- a constant 12px size at any map zoom.
local function EnsurePin(nodeId)
    local pin = pinsByNode[nodeId]
    if pin then return pin end
    if not WorldMapFrame then return nil end
    pin = CreateFrame("Button", nil, WorldMapFrame, "BackdropTemplate")
    pin:SetSize(17, 17)
    pin:SetFrameStrata("TOOLTIP")
    pin:SetFrameLevel(1000)
    pin:EnableMouse(true)
    pin:RegisterForClicks("AnyUp")
    pin:SetAlpha(1)
    if pin.SetBackdrop then
        pin:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        pin:SetBackdropColor(0.05, 0.04, 0.03, 0.75)
        pin:SetBackdropBorderColor(0.92, 0.74, 0.28, 0.95)
    end
    local icon = pin:CreateTexture(nil, "ARTWORK")
    icon:SetSize(13, 13)
    icon:SetPoint("CENTER", 0, 0)
    local _, faction = UnitFactionGroup and UnitFactionGroup("player")
    icon:SetTexture(faction == "Horde" and "Interface\\Icons\\Ability_Mount_Wyvern_01"
        or "Interface\\Icons\\Ability_Mount_Gryphon_01")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pin.icon = icon
    pin:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(1, 0.9, 0.45, 1) end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(self.nodeName or "", 1, 0.82, 0.2)
        GameTooltip:AddLine(L.clickHint, 1, 1, 1)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function(self)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.92, 0.74, 0.28, 0.95) end
        GameTooltip:Hide()
    end)
    pin:SetScript("OnClick", function(self)
        GameTooltip:Hide()
        ShowConfirm(self.nodeId, self.nodeName, self.nodeCost)
    end)
    pinsByNode[nodeId] = pin
    pins[#pins + 1] = pin
    return pin
end

local lastGeom = nil

-- Repositions visible pins only; never hides/shows them, so an in-progress Alt+click is not cancelled.
function PositionPins()
    if not WorldMapFrame or not WorldMapFrame:IsShown() or not altVisible then return end
    if not pending or not pending.done then positionedCount = 0; return end
    local mapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID() or nil
    local canvas = WorldMapFrame.ScrollContainer and (WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer)
    if not mapId or not canvas then return end
    local wmScale = WorldMapFrame:GetEffectiveScale() or 1
    local cScale = canvas:GetEffectiveScale() or 1
    -- GetLeft/GetTop are in each frame's own effective-scale units; normalize to screen pixels first.
    local cLeftScreen = (canvas:GetLeft() or 0) * cScale
    local cTopScreen = (canvas:GetTop() or 0) * cScale
    local wmLeftScreen = (WorldMapFrame:GetLeft() or 0) * wmScale
    local wmTopScreen = (WorldMapFrame:GetTop() or 0) * wmScale
    local cWidthScreen = (canvas:GetWidth() or 0) * cScale
    local cHeightScreen = (canvas:GetHeight() or 0) * cScale
    if cWidthScreen <= 0 or cHeightScreen <= 0 then return end
    local geom = string.format("%s|%.2f|%.2f|%.2f|%.2f|%.2f|%.2f", tostring(mapId),
        wmScale, cScale, cLeftScreen, cTopScreen, cWidthScreen, cHeightScreen)
    if geom == lastGeom then return end
    lastGeom = geom
    positionedCount = 0
    for id, node in pairs(pending.nodes) do
        local px, py = NodePosition(node, mapId)
        if px and py then
            local pin = EnsurePin(id)
            if pin then
                local dx = (cLeftScreen + px * cWidthScreen - wmLeftScreen) / wmScale
                local dy = (cTopScreen - py * cHeightScreen - wmTopScreen) / wmScale
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", WorldMapFrame, "TOPLEFT", dx, dy)
                pin.nodeId = id
                pin.nodeName = node.name
                pin.nodeCost = node.cost
                pin:Show()
                positionedCount = positionedCount + 1
            end
        end
    end
end

function RefreshPins()
    lastGeom = nil
    for _, pin in ipairs(pins) do pin:Hide() end
    PositionPins()
end

local function EnsureDialog()
    if dialog then return dialog end
    local f = CreateFrame("Frame", "FastTravelConfirmFrame", UIParent, "BackdropTemplate")
    f:Hide()
    f:SetSize(340, 190)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 8, right = 8, top = 8, bottom = 8 },
        })
    end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -16)
    title:SetText(L.title)
    local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    body:SetPoint("TOPLEFT", 24, -48)
    body:SetPoint("BOTTOMRIGHT", -24, 56)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    f.body = body
    local okBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    okBtn:SetSize(110, 26)
    okBtn:SetPoint("BOTTOM", -64, 20)
    okBtn:SetText(L.confirm)
    okBtn:SetScript("OnClick", function()
        if selected then
            local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
            local channel, me = SelfChannel()
            pcall(send, PREFIX, "T|" .. tostring(selected.id), channel, me)
        end
        f:Hide()
    end)
    local cancelBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cancelBtn:SetSize(90, 26)
    cancelBtn:SetPoint("BOTTOM", 66, 20)
    cancelBtn:SetText(L.cancel)
    cancelBtn:SetScript("OnClick", function() f:Hide() end)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    dialog = f
    return f
end

function ShowConfirm(nodeId, nodeName, cost)
    selected = { id = nodeId, name = nodeName, cost = cost or 0 }
    local f = EnsureDialog()
    local origin = (pending and pending.originName) or "?"
    local costText = selected.cost > 0 and string.format(L.cost, FormatMoney(selected.cost)) or L.costFree
    f.body:SetText(string.format(L.body, origin, nodeName or "", costText))
    f:Show()
end

if WorldMapFrame then
    WorldMapFrame:HookScript("OnShow", function()
        SendQuery(true)
        RefreshPins()
    end)
    WorldMapFrame:HookScript("OnHide", function()
        RefreshPins()
        if dialog then dialog:Hide() end
    end)
    if WorldMapFrame.RefreshAllData then
        hooksecurefunc(WorldMapFrame, "RefreshAllData", function()
            RefreshPins()
        end)
    end
end
