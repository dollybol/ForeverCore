-- CollectionPoints: shows the account's boss first-kill point progress from the CollectionPoints server module.
-- Communication: hidden add-on messages under the "CPS" prefix.

local ADDON, ns = ...

local PREFIX = "CPS"
local isCN = (GetLocale and GetLocale() == "zhCN")
local L = isCN and {
    title = "首领击杀积分",
    balance = "积分余额：%s",
    earned = "已通过首领获得：%s",
    refresh = "刷新",
    close = "关闭",
    disabled = "积分系统当前未开启。",
    timeout = "查询超时，请稍后重试。",
    dungeon = "5人副本",
    raid = "团队副本",
    clear = "全通奖励 +%d：%s",
    earnedMark = "已领取",
    notEarnedMark = "未领取",
    bossLine = "  %s  +%d 积分  [%s]",
    header = "%s：%s（%d/%d）",
    noData = "暂无数据",
    grouped = "组队",
    seqFail = "无法发送查询请求。",
} or {
    title = "Boss Kill Points",
    balance = "Shop points: %s",
    earned = "Earned from bosses: %s",
    refresh = "Refresh",
    close = "Close",
    disabled = "Collection points are disabled on this server.",
    timeout = "Query timed out, try again.",
    dungeon = "Dungeon",
    raid = "Raid",
    clear = "Clear bonus +%d: %s",
    earnedMark = "Earned",
    notEarnedMark = "Not earned",
    bossLine = "  %s  +%d pts  [%s]",
    header = "%s: %s (%d/%d)",
    noData = "No data",
    grouped = "Grouped",
    seqFail = "Could not send the query.",
}

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
elseif RegisterAddonMessagePrefix then
    pcall(RegisterAddonMessagePrefix, PREFIX)
end

local pending = nil      -- { seq, expires, instances, order, total }
local panel

local function Out(text)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99CollectionPoints|r: " .. tostring(text)) end
end

local function Sanitize(field)
    field = tostring(field or "")
    return (field:gsub("|", "/"))
end

local function SelfChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if (IsInGroup and IsInGroup()) or (GetNumPartyMembers and GetNumPartyMembers() > 0) then return "PARTY" end
    return "WHISPER", UnitName and UnitName("player") or nil
end

local function SendQuery()
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
    if not send then
        Out(L.seqFail)
        return
    end
    local seq = string.format("%x%04x", math.floor(GetTime and GetTime() or 0) % 0xffffff, math.random(0, 0xffff))
    pending = { seq = seq, expires = (GetTime and GetTime() or 0) + 8, instances = {}, order = {}, total = { balance = "?", earned = "?" }, clearByKey = {} }
    local channel, me = SelfChannel()
    local ok, res = pcall(send, PREFIX, "Q|" .. seq, channel, me)
    if not ok then
        pending = nil
        Out(L.seqFail)
        return
    end
    if panel and panel:IsShown() then
        if panel.status then panel.status:SetText("...") end
    end
end

local function InstanceData(key)
    if not pending then return nil end
    local inst = pending.instances[key]
    if not inst then
        inst = { key = key, name = key, kind = 0, clearPoints = 0, clearEarned = false, bosses = {} }
        pending.instances[key] = inst
        pending.order[#pending.order + 1] = key
    end
    return inst
end

local function OnLine(text)
    local tag, seq, a, b, c, d, e, f = strsplit("|", text)
    if not seq or not pending or seq ~= pending.seq then return end
    if tag == "T" then
        pending.total.balance = a or "?"
        pending.total.earned = b or "?"
    elseif tag == "I" then
        local inst = InstanceData(a)
        if inst then
            inst.name = Sanitize(b)
            inst.kind = tonumber(c) or 0
            inst.clearPoints = tonumber(d) or 0
            inst.clearEarned = (e == "1")
            pending.clearByKey[a] = (e == "1")
        end
    elseif tag == "B" then
        local inst = InstanceData(a)
        if inst then
            inst.bosses[#inst.bosses + 1] = { name = Sanitize(b), entry = c, points = tonumber(d) or 0, earned = (e == "1") }
        end
    elseif tag == "E" then
        pending.done = true
        pending.expires = 0
        if panel and panel:IsShown() then panel:Render() end
    elseif tag == "X" then
        pending.disabled = true
        pending.done = true
        pending.expires = 0
        if panel and panel:IsShown() then panel:Render() end
    end
end

local function OnAddonEvent(_, event, prefix, text)
    if event ~= "CHAT_MSG_ADDON" or prefix ~= PREFIX then return end
    if text and text:sub(1, 2) ~= "Q|" then
        local ok, err = pcall(OnLine, text or "")
        if not ok then Out("parse error: " .. tostring(err)) end
    end
end

local function EnsurePanel()
    if panel then return panel end
    local f = CreateFrame("Frame", "CollectionPointsFrame", UIParent, "BackdropTemplate")
    if not f.SetBackdrop then
        f = CreateFrame("Frame", "CollectionPointsFrame", UIParent)
    end
    f:SetSize(560, 460)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 8, right = 8, top = 8, bottom = 8 },
        })
    end
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 20, -18)
    title:SetText(L.title)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -8, -8)

    local refresh = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    refresh:SetSize(80, 24)
    refresh:SetPoint("TOPLEFT", 20, -46)
    refresh:SetText(L.refresh)
    refresh:SetScript("OnClick", function() SendQuery() end)

    local status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("TOPLEFT", 112, -52)
    status:SetWidth(420)
    status:SetJustifyH("LEFT")
    f.status = status

    local scroll = CreateFrame("ScrollFrame", "CollectionPointsScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -78)
    scroll:SetPoint("BOTTOMRIGHT", -34, 18)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(480, 10)
    scroll:SetScrollChild(content)
    f.scroll = scroll
    f.content = content
    f.lines = {}

    function f:Clear()
        for _, line in ipairs(self.lines) do line:Hide() end
        self.lines = {}
        self.content:SetHeight(10)
    end

    function f:AddLine(text, color, indent)
        local idx = #self.lines + 1
        local line = self.content._pool and self.content._pool[idx]
        if not line then
            line = self.content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            line:SetJustifyH("LEFT")
            line:SetWidth(460)
            self.content._pool = self.content._pool or {}
            self.content._pool[idx] = line
        end
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 6 + (indent or 0), -((idx - 1) * 18))
        line:SetText(text)
        if color then line:SetTextColor(color[1], color[2], color[3]) else line:SetTextColor(1, 1, 1) end
        line:Show()
        self.lines[idx] = line
        self.content:SetHeight(math.max(10, idx * 18 + 8))
    end

    function f:Render()
        self:Clear()
        local now = GetTime and GetTime() or 0
        if not pending then
            self.status:SetText(L.noData)
            return
        end
        if pending.disabled then
            self.status:SetText(L.disabled)
            return
        end
        if not pending.done then
            if pending.expires > 0 and now > pending.expires then
                pending = nil
                self.status:SetText(L.timeout)
                return
            end
            self.status:SetText("...")
            return
        end
        self.status:SetText(string.format(L.balance, pending.total.balance) .. "  |  " .. string.format(L.earned, pending.total.earned))
        for _, key in ipairs(pending.order) do
            local inst = pending.instances[key]
            local tag = (inst.kind == 1) and L.raid or L.dungeon
            local done, total = 0, #inst.bosses
            for _, b in ipairs(inst.bosses) do if b.earned then done = done + 1 end end
            self:AddLine(string.format(L.header, tag, inst.name, done, total), { 1, 0.82, 0.2 })
            if inst.clearPoints > 0 then
                self:AddLine("  " .. string.format(L.clear, inst.clearPoints, inst.clearEarned and L.earnedMark or L.notEarnedMark),
                    inst.clearEarned and { 0.3, 1, 0.3 } or { 0.65, 0.65, 0.65 }, 8)
            end
            for _, b in ipairs(inst.bosses) do
                self:AddLine(string.format(L.bossLine, b.name, b.points, b.earned and L.earnedMark or L.notEarnedMark),
                    b.earned and { 0.3, 1, 0.3 } or { 0.65, 0.65, 0.65 }, 14)
            end
            self:AddLine(" ", nil)
        end
    end

    f:SetScript("OnShow", function(self)
        if not pending or pending.done or (pending.expires > 0 and (GetTime and GetTime() or 0) > pending.expires) then
            SendQuery()
        else
            self:Render()
        end
    end)

    local ev = CreateFrame("Frame")
    ev:RegisterEvent("CHAT_MSG_ADDON")
    ev:SetScript("OnEvent", OnAddonEvent)
    f.eventFrame = ev
    local tick = CreateFrame("Frame")
    tick:SetScript("OnUpdate", function()
        if pending and not pending.done and pending.expires > 0 and (GetTime and GetTime() or 0) > pending.expires then
            pending = nil
            if panel and panel:IsShown() then panel:Render() end
        end
    end)

    panel = f
    return f
end

SLASH_COLLECTIONPOINTS1 = "/cps"
SLASH_COLLECTIONPOINTS2 = "/collectionpoints"
SlashCmdList["COLLECTIONPOINTS"] = function(msg)
    local f = EnsurePanel()
    if f:IsShown() then f:Hide() else f:Show() end
end
