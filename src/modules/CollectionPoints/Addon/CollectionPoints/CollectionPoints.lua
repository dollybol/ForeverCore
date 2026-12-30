-- CollectionPoints: card panel for the account's boss first-kill point progress (server module CollectionPoints).
-- Communication: hidden add-on messages under the "CPS" prefix.

local ADDON, ns = ...

local PREFIX = "CPS"
local isCN = (GetLocale and GetLocale() == "zhCN")
local L = isCN and {
    title = "首领击杀积分",
    balance = "积分余额：%s",
    earned = "已通过首领获得：%s",
    refresh = "刷新",
    disabled = "积分系统当前未开启。",
    timeout = "查询超时，请稍后重试。",
    dungeon = "5人副本",
    raid = "团队副本",
    clear = "全通 +%d",
    earnedMark = "已领取",
    notEarnedMark = "未领取",
    pts = "+%d 积分",
    noData = "暂无数据",
    seqFail = "无法发送查询请求。",
} or {
    title = "Boss Kill Points",
    balance = "Shop points: %s",
    earned = "Earned from bosses: %s",
    refresh = "Refresh",
    disabled = "Collection points are disabled on this server.",
    timeout = "Query timed out, try again.",
    dungeon = "Dungeon",
    raid = "Raid",
    clear = "Clear +%d",
    earnedMark = "Earned",
    notEarnedMark = "Not earned",
    pts = "+%d pts",
    noData = "No data",
    seqFail = "Could not send the query.",
}

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
elseif RegisterAddonMessagePrefix then
    pcall(RegisterAddonMessagePrefix, PREFIX)
end

-- Recommended level of each instance (same ranges the client's Group Finder uses), to sort low -> high.
local INSTANCE_LEVEL = {
    ragefire_chasm = 13, hall_of_thanes = 13,
    wailing_caverns = 15, ruins_of_lordaeron = 15,
    deadmines = 17,
    shadowfang_keep = 20,
    blackfathom_deeps = 24, the_stockade = 24,
    excavation_site_wetlands = 26, city_of_dalaran = 28,
    gnomeregan = 29, razorfen_kraul = 29,
    scarlet_monastery = 30,
    the_drowned_city = 35, razorfen_downs = 37,
    kroldok_stronghold = 40, uldaman = 41,
    zulfarrak = 44, maraudon = 46, alcaz_prison = 48, sunken_temple = 50,
    blackrock_depths = 52, dire_maul = 54,
    blackrock_spire = 55, blackmaw_hold = 55,
    scholomance = 58, stratholme = 58, shapers_terrace = 58,
    onyxia = 60, mc = 60, bwl = 60, zulgurub = 60, aq20 = 60, aq40 = 60, naxx = 60, hyjal = 60, barrow = 60,
}

-- A portrait icon per instance (built-in classic icons); claimed bosses show it in colour, others greyed out.
local INSTANCE_ICON = {
    deadmines = "INV_Misc_Bandana_03",
    the_stockade = "INV_Misc_Key_03",
    shadowfang_keep = "Ability_Rogue_Ambush",
    wailing_caverns = "Spell_Nature_Regeneration",
    blackfathom_deeps = "Spell_Shadow_ShadowBolt",
    gnomeregan = "INV_Misc_Gear_01",
    ragefire_chasm = "Spell_Fire_Fireball02",
    razorfen_kraul = "INV_Misc_Bone_01",
    razorfen_downs = "INV_Misc_Bone_02",
    scarlet_monastery = "Spell_Holy_HolyBolt",
    zulfarrak = "INV_Misc_Bone_03",
    maraudon = "Spell_Nature_HealingTouch",
    sunken_temple = "Spell_Shadow_DeathCoil",
    uldaman = "INV_Misc_Gem_01",
    blackrock_depths = "Ability_Warrior_Charge",
    dire_maul = "Spell_Nature_Regeneration",
    scholomance = "Spell_Shadow_ShadowBolt",
    stratholme = "Spell_Frost_Frostbolt02",
    blackrock_spire = "Ability_Warrior_Charge",
    city_of_dalaran = "Spell_Arcane_Blink",
    the_drowned_city = "Spell_Frost_Frostbolt02",
    blackmaw_hold = "Ability_Warrior_BattleShout",
    alcaz_prison = "INV_Misc_Key_03",
    excavation_site_wetlands = "INV_Misc_Gem_01",
    ruins_of_lordaeron = "Spell_Shadow_ShadowBolt",
    shapers_terrace = "Spell_Nature_HealingTouch",
    kroldok_stronghold = "Ability_Warrior_Charge",
    hall_of_thanes = "INV_Misc_Bone_01",
    onyxia = "INV_Misc_Head_Dragon_01",
    mc = "Spell_Fire_Fireball02",
    bwl = "INV_Misc_Head_Dragon_01",
    zulgurub = "INV_Misc_Bone_01",
    aq20 = "INV_Misc_Gem_01",
    aq40 = "INV_Misc_Gem_01",
    naxx = "Spell_Shadow_DeathCoil",
    hyjal = "Spell_Fire_Fireball02",
    barrow = "INV_Misc_Bone_02",
}
local DEFAULT_DUNGEON_ICON = "INV_Misc_QuestionMark"
local DEFAULT_RAID_ICON = "INV_Misc_Head_Dragon_01"

local PANEL_W, PANEL_H = 680, 560
local CONTENT_W = 620
local CARD_W, CARD_H = 116, 128
local CARD_GAP = 10
local CARDS_PER_ROW = 5
local HEADER_H = 26

local pending = nil      -- { seq, expires, instances, order, total, clearByKey }
local panel

local function Out(text)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99CollectionPoints|r: " .. tostring(text)) end
end

local function Sanitize(field)
    field = tostring(field or "")
    return (field:gsub("|", "/"))
end

local function Solid(tex)
    if tex.SetColorTexture then
        tex:SetColorTexture(1, 1, 1, 1)
    else
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
    end
    return tex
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
        if panel.scroll then panel.scroll:SetVerticalScroll(0) end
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

local function LevelOf(e)
    local lv = INSTANCE_LEVEL[e.key]
    if lv then return lv end
    return (e.inst.kind == 1) and 60 or 59.5
end

local function EnsureBar(f)
    f.barIdx = f.barIdx + 1
    local i = f.barIdx
    local bar = f.bars[i]
    if not bar then
        bar = CreateFrame("Frame", nil, f.content)
        bar:SetSize(CONTENT_W, HEADER_H)
        local bg = Solid(bar:CreateTexture(nil, "BACKGROUND"))
        bg:SetAllPoints(bar)
        bg:SetVertexColor(0.13, 0.14, 0.19, 0.95)
        local acc = Solid(bar:CreateTexture(nil, "BORDER"))
        acc:SetSize(4, HEADER_H)
        acc:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
        bar.accent = acc
        local name = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        name:SetPoint("LEFT", 12, 0)
        name:SetJustifyH("LEFT")
        bar.name = name
        local right = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        right:SetPoint("RIGHT", -10, 0)
        right:SetJustifyH("RIGHT")
        bar.right = right
        f.bars[i] = bar
    end
    bar:Show()
    return bar
end

local function EnsureCard(f)
    f.cardIdx = f.cardIdx + 1
    local i = f.cardIdx
    local c = f.cards[i]
    if not c then
        c = CreateFrame("Frame", nil, f.content, "BackdropTemplate")
        if not c.SetBackdrop then
            c = CreateFrame("Frame", nil, f.content)
        end
        c:SetSize(CARD_W, CARD_H)
        if c.SetBackdrop then
            c:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                tile = false, edgeSize = 1,
            })
        end
        c:SetBackdropColor(0.09, 0.09, 0.11, 0.92)
        c:SetBackdropBorderColor(0.26, 0.26, 0.30, 1)
        local ring = Solid(c:CreateTexture(nil, "BACKGROUND"))
        ring:SetSize(46, 46)
        ring:SetPoint("TOP", c, "TOP", 0, -6)
        c.ring = ring
        local icon = c:CreateTexture(nil, "ARTWORK")
        icon:SetSize(42, 42)
        icon:SetPoint("CENTER", ring, "CENTER", 0, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        c.icon = icon
        local name = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        name:SetPoint("TOP", c, "TOP", 0, -55)
        name:SetSize(CARD_W - 8, 26)
        name:SetJustifyH("CENTER")
        name:SetJustifyV("TOP")
        c.name = name
        local pts = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        pts:SetPoint("TOP", c, "TOP", 0, -82)
        pts:SetWidth(CARD_W - 8)
        pts:SetJustifyH("CENTER")
        c.points = pts
        local status = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        status:SetPoint("TOP", c, "TOP", 0, -100)
        status:SetWidth(CARD_W - 8)
        status:SetJustifyH("CENTER")
        c.status = status
        f.cards[i] = c
    end
    c:Show()
    return c
end

local function EnsurePanel()
    if panel then return panel end
    local f = CreateFrame("Frame", "CollectionPointsFrame", UIParent, "BackdropTemplate")
    if not f.SetBackdrop then
        f = CreateFrame("Frame", "CollectionPointsFrame", UIParent)
    end
    f:SetSize(PANEL_W, PANEL_H)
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
    title:SetPoint("TOPLEFT", 20, -16)
    title:SetText(L.title)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -8, -8)

    local refresh = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    refresh:SetSize(76, 22)
    refresh:SetPoint("TOPRIGHT", -40, -36)
    refresh:SetText(L.refresh)
    refresh:SetScript("OnClick", function() SendQuery() end)

    local status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("TOPLEFT", 20, -42)
    status:SetWidth(CONTENT_W - 110)
    status:SetJustifyH("LEFT")
    f.status = status

    -- dark backdrop behind the scrolling area
    local bg = Solid(f:CreateTexture(nil, "BACKGROUND"))
    bg:SetPoint("TOPLEFT", 14, -66)
    bg:SetPoint("BOTTOMRIGHT", -24, 12)
    bg:SetVertexColor(0.03, 0.03, 0.04, 0.75)
    f.scrollBg = bg

    local scroll = CreateFrame("ScrollFrame", "CollectionPointsScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 20, -70)
    scroll:SetPoint("BOTTOMRIGHT", -32, 16)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 20)
    scroll:SetScrollChild(content)
    f.scroll = scroll
    f.content = content
    f.cards = {}
    f.bars = {}
    f.cardIdx = 0
    f.barIdx = 0

    local function ScrollBy(delta)
        local max = scroll:GetVerticalScrollRange() or 0
        local v = (scroll:GetVerticalScroll() or 0) - delta * 72
        if v < 0 then v = 0 end
        if v > max then v = max end
        scroll:SetVerticalScroll(v)
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
    content:EnableMouseWheel(true)
    content:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)

    function f:Clear()
        for i = 1, #self.cards do self.cards[i]:Hide() end
        for i = 1, #self.bars do self.bars[i]:Hide() end
        self.cardIdx = 0
        self.barIdx = 0
        self.content:SetHeight(20)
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
        self.status:SetText(string.format(L.balance, pending.total.balance) .. "    |    " .. string.format(L.earned, pending.total.earned))

        -- sort by instance level low -> high (raids after dungeons, server order kept among equal levels)
        local list = {}
        for idx, key in ipairs(pending.order) do
            local inst = pending.instances[key]
            if inst then list[#list + 1] = { key = key, inst = inst, idx = idx } end
        end
        table.sort(list, function(a, b)
            local la, lb = LevelOf(a), LevelOf(b)
            if la ~= lb then return la < lb end
            if a.inst.kind ~= b.inst.kind then return a.inst.kind < b.inst.kind end
            return a.idx < b.idx
        end)

        local cur = 0
        for _, e in ipairs(list) do
            local inst = e.inst
            local isRaid = (inst.kind == 1)
            local tag = isRaid and L.raid or L.dungeon
            local done = 0
            for _, b in ipairs(inst.bosses) do if b.earned then done = done + 1 end end

            local bar = EnsureBar(self)
            bar:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -cur)
            bar.name:SetText(inst.name)
            bar.accent:SetVertexColor(isRaid and 1 or 0.42, isRaid and 0.5 or 0.72, isRaid and 0.2 or 1, 1)
            local right = tag .. "  " .. string.format("%d/%d", done, #inst.bosses)
            local clearGreen = false
            if inst.clearPoints > 0 then
                clearGreen = inst.clearEarned
                right = right .. "   " .. string.format(L.clear, inst.clearPoints) .. " " .. (clearGreen and L.earnedMark or L.notEarnedMark)
                bar.right:SetTextColor(clearGreen and 0.45 or 0.68, clearGreen and 1 or 0.68, clearGreen and 0.5 or 0.72)
            else
                bar.right:SetTextColor(0.68, 0.68, 0.72)
            end
            bar.right:SetText(right)
            cur = cur + HEADER_H + 6

            local iconName = INSTANCE_ICON[e.key] or (isRaid and DEFAULT_RAID_ICON or DEFAULT_DUNGEON_ICON)
            local iconTex = "Interface\\Icons\\" .. iconName
            for bi, boss in ipairs(inst.bosses) do
                local col = (bi - 1) % CARDS_PER_ROW
                local row = math.floor((bi - 1) / CARDS_PER_ROW)
                local card = EnsureCard(self)
                card:SetPoint("TOPLEFT", self.content, "TOPLEFT", col * (CARD_W + CARD_GAP), -(cur + row * (CARD_H + CARD_GAP)))
                card.icon:SetTexture(iconTex)
                card.icon:SetDesaturated(not boss.earned)
                card.ring:SetVertexColor(0.32, boss.earned and 0.9 or 0.32, boss.earned and 0.42 or 0.36, 1)
                card.name:SetText(boss.name)
                card.points:SetText(string.format(L.pts, boss.points))
                card.points:SetTextColor(1, 0.82, 0.2)
                card.status:SetText(boss.earned and L.earnedMark or L.notEarnedMark)
                if boss.earned then
                    card.name:SetTextColor(1, 1, 1)
                    card.status:SetTextColor(0.42, 1, 0.48)
                    if card.SetBackdropBorderColor then card:SetBackdropBorderColor(0.26, 0.72, 0.36, 1) end
                    if card.SetBackdropColor then card:SetBackdropColor(0.07, 0.13, 0.09, 0.92) end
                else
                    card.name:SetTextColor(0.78, 0.78, 0.82)
                    card.status:SetTextColor(0.6, 0.6, 0.65)
                    if card.SetBackdropBorderColor then card:SetBackdropBorderColor(0.26, 0.26, 0.30, 1) end
                    if card.SetBackdropColor then card:SetBackdropColor(0.09, 0.09, 0.11, 0.92) end
                end
            end
            local rows = math.ceil(#inst.bosses / CARDS_PER_ROW)
            cur = cur + rows * (CARD_H + CARD_GAP) + 6
        end
        self.content:SetHeight(math.max(cur + 4, 20))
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
