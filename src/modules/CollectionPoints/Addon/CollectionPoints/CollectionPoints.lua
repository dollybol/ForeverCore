-- CollectionPoints: card panel for the account's boss first-kill point progress (server module CollectionPoints).
-- Communication: hidden add-on messages under the "CPS" prefix.

local ADDON, ns = ...

local PREFIX = "CPS"
local isCN = (GetLocale and GetLocale() == "zhCN")
local L = isCN and {
    windowTitle = "成就奖励",
    tabDungeonBoss = "五人副本",
    tabRaidBoss = "团队副本",
    tabFlightPoint = "飞行点",
    tabClassicStory = "经典剧情",
    tabProfession = "专业达人",
    tabBounty = "赏金猎人",
    bountyRareElite = "稀有精英",
    bountyLevelRange = "%d-%d级",
    professionProgress = "收集进度：%d/%d",
    professionClearBonus = "全部收集 +%d 积分",
    professionGather = "采集物",
    professionCraft = "制造物",
    professionCollected = "已领取",
    professionUncollected = "未领取",
    professionCollectible = "可收集",
    professionSubmitTip = "点击提交物品",
    professionNoItemTip = "背包中没有该物品。",
    collectConfirmTitle = "确认收集",
    collectConfirmText = "确定提交「%s」×1 吗？\n提交后物品将从背包中扣除",
    confirm = "确认",
    cancel = "取消",
    storyProgress = "已完成：%d/%d",
    storyFaction = { "联盟", "部落", "通用" },
    storyStatus = { "未领取", "进行中", "已领取" },
    storyLevel = "%d级",
    storyStart = "起始：%s",
    storyNpc = "NPC：%s",
    storyMap = "地图：%s",
    storySteps = "任务数：%d",
    storyReward = "+%d 积分",
    taxiProgress = "解锁进度：%d/%d",
    taxiReward = "+%s 积分",
    taxiLocked = "未领取",
    progress = "击杀进度：%d/%d",
    balance = "积分余额：%s",
    earned = "已通过首领获得：%s",
    pointsCaption = "商城积分：$%s",
    minimapTip = "成就奖励",
    minimapHint = "点击打开成就奖励，拖动可移动位置",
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
    windowTitle = "Achievement Rewards",
    tabDungeonBoss = "Dungeon",
    tabRaidBoss = "Raid",
    tabFlightPoint = "Flight Points",
    tabClassicStory = "Classic Story",
    tabProfession = "Profession Master",
    tabBounty = "Bounty Hunter",
    bountyRareElite = "Rare Elite",
    bountyLevelRange = "Level %d-%d",
    professionProgress = "Collected: %d/%d",
    professionClearBonus = "Full collection +%d pts",
    professionGather = "Gathering",
    professionCraft = "Crafting",
    professionCollected = "Earned",
    professionUncollected = "Not earned",
    professionCollectible = "Available",
    professionSubmitTip = "Click to submit item",
    professionNoItemTip = "You have none of this item in your bags.",
    collectConfirmTitle = "Confirm Collection",
    collectConfirmText = "Submit 1x \"%s\"?\nThe item will be removed from your bags.",
    confirm = "Confirm",
    cancel = "Cancel",
    storyProgress = "Completed: %d/%d",
    storyFaction = { "Alliance", "Horde", "Both" },
    storyStatus = { "Not earned", "In progress", "Earned" },
    storyLevel = "Level %d",
    storyStart = "Start: %s",
    storyNpc = "NPC: %s",
    storyMap = "Map: %s",
    storySteps = "Quests: %d",
    storyReward = "+%d pts",
    taxiProgress = "Unlocked: %d/%d",
    taxiReward = "+%s pt",
    taxiLocked = "Not earned",
    progress = "Killed: %d/%d",
    balance = "Shop points: %s",
    earned = "Earned from bosses: %s",
    pointsCaption = "Shop Points: $%s",
    minimapTip = "Achievement Rewards",
    minimapHint = "Click to open Achievement Rewards, drag to move",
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

-- Layout follows the in-game shop (Blizzard_Shared_StoreUI): portrait window,
-- left category sidebar (store-category-bg), right inset (StoreInsetFrameTemplate)
-- with 5 shop-style cards (store-card) per row and a gold three-slice button.
local PANEL_W, PANEL_H = 996, 620
local TAB_W, TAB_H, TAB_GAP = 172, 34, 6
local CONTENT_W = 750
local CARD_W, CARD_H = 146, 209
-- Flight point and classic story cards use the same store-card art at its native
-- ratio as the boss cards (146x209); no portrait area, text laid out in the middle.
local TAXI_CARD_H = CARD_W
local STORY_CARD_W, STORY_CARD_H = CARD_W, 178
local STORY_CARD_GAP = 7
local STORY_CARDS_PER_ROW = 5
local CARD_GAP = 5
local CARDS_PER_ROW = 5
local HEADER_H = 28
-- Profession master item cards: same square size as the flight point cards, 5 per row.
local ITEM_CARD_W, ITEM_CARD_H = CARD_W, CARD_W
local ITEM_CARD_GAP = CARD_GAP
local ITEM_CARDS_PER_ROW = 5
local PROF_BTN_H, PROF_BTN_GAP = 22, 4
local PROF_BTNS_PER_ROW = 6

local STORE_MAIN = "Interface\\Store\\Store-Main"
local STORE_TEX = {
    categoryBg           = { 0.00097656, 0.18261719, 0.46289063, 0.93652344 },
    category             = { 0.56542969, 0.73730469, 0.41992188, 0.45703125 },
    categorySelected     = { 0.73535156, 0.90332031, 0.46289063, 0.49609375 },
    categoryHover        = { 0.00097656, 0.16894531, 0.93847656, 0.97167969 },
    card                 = { 0.18457031, 0.32714844, 0.64550781, 0.84960938 },
    cardSelected         = { 0.37011719, 0.50683594, 0.74218750, 0.94042969 },
    cardHover            = { 0.37011719, 0.50683594, 0.54199219, 0.74023438 },
    itemIconBorder       = { 0.84375000, 0.92187500, 0.37207031, 0.45117188 },
    checkmark            = { 0.81347656, 0.83984375, 0.41992188, 0.44628906 },
    receiptLine          = { 0.50878906, 0.83007813, 0.62597656, 0.62890625 },
    storeIconSmall       = { 0.97460938, 0.99511719, 0.27148438, 0.29101563 },
    btnUpLeft            = { 0.30859375, 0.35937500, 0.85156250, 0.88281250 },
    btnUpMiddle          = { 0.73925781, 0.81152344, 0.41992188, 0.45117188 },
    btnUpRight           = { 0.98242188, 0.99902344, 0.15917969, 0.19042969 },
    btnDownLeft          = { 0.31738281, 0.36816406, 0.89160156, 0.92285156 },
    btnDownMiddle        = { 0.18457031, 0.25683594, 0.93164063, 0.96289063 },
    btnDownRight         = { 0.98046875, 0.99707031, 0.33300781, 0.36425781 },
    btnDisabledLeft      = { 0.26464844, 0.31542969, 0.89160156, 0.92285156 },
    btnDisabledMiddle    = { 0.18457031, 0.25683594, 0.96484375, 0.99609375 },
    btnDisabledRight     = { 0.98046875, 0.99707031, 0.29980469, 0.33105469 },
}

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

local function StoreTex(parent, layer, key, sublevel)
    local uv = STORE_TEX[key]
    local tex = parent:CreateTexture(nil, layer, nil, sublevel)
    tex:SetTexture(STORE_MAIN)
    tex:SetTexCoord(uv[1], uv[2], uv[3], uv[4])
    return tex
end


-- Nine-slice card background from the shop's 146x209 store-card art: corners keep their
-- native size, edges and centre stretch, so cards of any width/height keep the same look
-- without distorting the art.
local CARD_ART_W, CARD_ART_H = 146, 209
local CARD_CORNER = 18
local function CardBackground(c, layer)
    local uv = STORE_TEX.card
    local u1, u2, v1, v2 = uv[1], uv[2], uv[3], uv[4]
    local du, dv = u2 - u1, v2 - v1
    local cu = du * (CARD_CORNER / CARD_ART_W)
    local cv = dv * (CARD_CORNER / CARD_ART_H)
    local function part(x1, x2, y1, y2)
        local t = c:CreateTexture(nil, layer or "BACKGROUND")
        t:SetTexture(STORE_MAIN)
        t:SetTexCoord(x1, x2, y1, y2)
        return t
    end
    local tl = part(u1, u1 + cu, v1, v1 + cv)
    tl:SetSize(CARD_CORNER, CARD_CORNER); tl:SetPoint("TOPLEFT")
    local tr = part(u2 - cu, u2, v1, v1 + cv)
    tr:SetSize(CARD_CORNER, CARD_CORNER); tr:SetPoint("TOPRIGHT")
    local bl = part(u1, u1 + cu, v2 - cv, v2)
    bl:SetSize(CARD_CORNER, CARD_CORNER); bl:SetPoint("BOTTOMLEFT")
    local br = part(u2 - cu, u2, v2 - cv, v2)
    br:SetSize(CARD_CORNER, CARD_CORNER); br:SetPoint("BOTTOMRIGHT")
    local top = part(u1 + cu, u2 - cu, v1, v1 + cv)
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT"); top:SetPoint("TOPRIGHT", tr, "TOPLEFT"); top:SetHeight(CARD_CORNER)
    local bottom = part(u1 + cu, u2 - cu, v2 - cv, v2)
    bottom:SetPoint("BOTTOMLEFT", bl, "BOTTOMRIGHT"); bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT"); bottom:SetHeight(CARD_CORNER)
    local left = part(u1, u1 + cu, v1 + cv, v2 - cv)
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT"); left:SetPoint("BOTTOMLEFT", bl, "TOPLEFT"); left:SetWidth(CARD_CORNER)
    local right = part(u2 - cu, u2, v1 + cv, v2 - cv)
    right:SetPoint("TOPRIGHT", tr, "BOTTOMRIGHT"); right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT"); right:SetWidth(CARD_CORNER)
    local center = part(u1 + cu, u2 - cu, v1 + cv, v2 - cv)
    center:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT"); center:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
end

-- Some font objects used by Blizzard_StoreUI may not be initialized when this add-on builds its UI.
local function SafeFont(parent, preferred, fallback)
    local ok, fs = pcall(parent.CreateFontString, parent, nil, "OVERLAY", preferred)
    if not ok or not fs then
        fs = parent:CreateFontString(nil, "OVERLAY", fallback)
    end
    return fs
end

-- StoreInsetFrameTemplate lives in Blizzard_StoreUI; fall back to a plain dark inset if it is unavailable.
local function CreateStoreInset(parent)
    local ok, frame = pcall(CreateFrame, "Frame", nil, parent, "StoreInsetFrameTemplate")
    if not ok or not frame then
        frame = CreateFrame("Frame", nil, parent)
        local bg = Solid(frame:CreateTexture(nil, "BACKGROUND"))
        bg:SetAllPoints(frame)
        bg:SetVertexColor(0.07, 0.06, 0.05, 0.95)
    end
    return frame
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
    pending = { seq = seq, expires = (GetTime and GetTime() or 0) + 12, instances = {}, order = {}, total = { balance = "?", earned = "?" }, clearByKey = {}, taxiNodes = {}, stories = {}, storyOrder = {}, professions = {}, profOrder = {}, rares = {}, rareOrder = {} }
    local channel, me = SelfChannel()
    local ok, res = pcall(send, PREFIX, "Q|" .. seq, channel, me)
    if not ok then
        pending = nil
        Out(L.seqFail)
        return
    end
    local p = panel and panel.activePage
    if p then
        if p.scroll then p.scroll:SetVerticalScroll(0) end
        if p.status then p.status:SetText("...") end
    end
    if panel and panel.UpdatePoints then panel:UpdatePoints() end
end

local function SendCollect(itemId)
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
    if not send or not pending or not pending.seq or not itemId then
        return
    end
    local channel, me = SelfChannel()
    pcall(send, PREFIX, "C|" .. pending.seq .. "|" .. tostring(itemId), channel, me)
end

local function RemoveSpecialFrame(name)
    if not UISpecialFrames then return end
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == name then
            table.remove(UISpecialFrames, i)
        end
    end
end

local function AddSpecialFrame(name)
    if not UISpecialFrames then return end
    for _, existing in ipairs(UISpecialFrames) do
        if existing == name then return end
    end
    table.insert(UISpecialFrames, name)
end

local confirmDialog
local function EnsureConfirmDialog()
    if confirmDialog then return confirmDialog end
    local okDlg, dlg = pcall(CreateFrame, "Frame", "CollectionPointsCollectConfirm", UIParent, "BackdropTemplate")
    if not okDlg or not dlg then
        dlg = CreateFrame("Frame", "CollectionPointsCollectConfirm", UIParent)
    end
    dlg:SetSize(380, 180)
    dlg:SetPoint("CENTER")
    dlg:SetFrameStrata("FULLSCREEN_DIALOG")
    dlg:EnableMouse(true)
    if dlg.SetBackdrop then
        dlg:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 8, right = 8, top = 8, bottom = 8 },
        })
    else
        local bg = Solid(dlg:CreateTexture(nil, "BACKGROUND"))
        bg:SetAllPoints(dlg)
        bg:SetVertexColor(0.07, 0.06, 0.05, 0.95)
    end
    dlg:Hide()
    _G.CollectionPointsCollectConfirm = dlg

    local title = SafeFont(dlg, "GameFontNormalLarge", "GameFontNormal")
    title:SetPoint("TOP", dlg, "TOP", 0, -18)
    title:SetText(L.collectConfirmTitle)
    title:SetTextColor(1, 0.82, 0.2)
    dlg.title = title

    local text = SafeFont(dlg, "GameFontNormal", "GameFontNormal")
    text:SetPoint("TOP", dlg, "TOP", 0, -48)
    text:SetWidth(320)
    text:SetJustifyH("CENTER")
    text:SetJustifyV("TOP")
    text:SetTextColor(1, 0.94, 0.75)
    dlg.text = text

    local confirm = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
    confirm:SetSize(110, 26)
    confirm:SetPoint("BOTTOM", dlg, "BOTTOM", -62, 22)
    confirm:SetText(L.confirm)
    confirm:SetScript("OnClick", function()
        local itemId = dlg.itemId
        dlg:Hide()
        if itemId then SendCollect(itemId) end
    end)
    dlg.confirm = confirm

    local cancel = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
    cancel:SetSize(110, 26)
    cancel:SetPoint("BOTTOM", dlg, "BOTTOM", 62, 22)
    cancel:SetText(L.cancel)
    cancel:SetScript("OnClick", function() dlg:Hide() end)
    dlg.cancel = cancel

    -- ESC closes only the top-most dialog: while the confirm box is shown the main panel
    -- is taken out of UISpecialFrames (and restored when the box hides).
    dlg:SetScript("OnShow", function(self)
        RemoveSpecialFrame("CollectionPointsFrame")
        AddSpecialFrame("CollectionPointsCollectConfirm")
        -- 覆盖在成就面板之上：同一 strata 下按面板当前层级 +10 抬高弹框
        self:SetFrameStrata("FULLSCREEN_DIALOG")
        local base = (_G.CollectionPointsFrame and _G.CollectionPointsFrame.GetFrameLevel and _G.CollectionPointsFrame:GetFrameLevel()) or 0
        self:SetFrameLevel(base + 10)
        self:Raise()
        if self.text then self.text:Show() end
        if self.title then self.title:Show() end
    end)
    dlg:SetScript("OnHide", function()
        RemoveSpecialFrame("CollectionPointsCollectConfirm")
        AddSpecialFrame("CollectionPointsFrame")
    end)

    confirmDialog = dlg
    return dlg
end

local function ShowCollectConfirm(itemId, itemName, points)
    local dlg = EnsureConfirmDialog()
    dlg.itemId = itemId
    dlg.text:SetText(string.format(L.collectConfirmText, itemName or tostring(itemId), points or 1))
    dlg:Show()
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
    local tag, seq, a, b, c, d, e, g, h, i, j, k, l, m = strsplit("|", text)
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
    elseif tag == "P" then
        local id = tonumber(a)
        if id and pending.taxiNodes then
            pending.taxiNodes[id] = { id = id, continent = tonumber(b) or 0, name = Sanitize(c), earned = (d == "1"), reward = tonumber(e) or 1 }
        end
    elseif tag == "S" then
        if a and pending.stories then
            pending.stories[a] = {
                key = a,
                name = Sanitize(b),
                startName = Sanitize(c),
                startNpc = Sanitize(d),
                startMap = Sanitize(e),
                minLevel = tonumber(g) or 1,
                maxLevel = tonumber(h) or 0,
                faction = tonumber(i) or 2,
                steps = tonumber(j) or 0,
                status = tonumber(k) or 0,
                rewardPoints = tonumber(l) or 0,
                claimed = (m == "1"),
            }
            pending.storyOrder[#pending.storyOrder + 1] = a
        end
    elseif tag == "J" then
        local key = a
        if key and pending.professions then
            if not pending.professions[key] then
                pending.professions[key] = {
                    key = key,
                    name = Sanitize(b),
                    ordering = tonumber(c) or 0,
                    points = tonumber(d) or 1,
                    clearBonus = tonumber(e) or 0,
                    clearEarned = (g == "1"),
                    items = {},
                    byItem = {},
                }
                pending.profOrder[#pending.profOrder + 1] = key
            else
                local p = pending.professions[key]
                p.name = Sanitize(b)
                p.ordering = tonumber(c) or p.ordering
                p.points = tonumber(d) or p.points
                p.clearBonus = tonumber(e) or p.clearBonus
                p.clearEarned = (g == "1")
            end
        end
    elseif tag == "W" then
        local prof = pending.professions and pending.professions[a]
        if prof then
            prof.clearEarned = true
            if panel and panel:IsShown() then
                panel:UpdatePoints()
                panel:RenderActive()
            end
        end
    elseif tag == "G" then
        local prof = pending.professions and pending.professions[a]
        if prof then
            local itemId = tonumber(c) or 0
            if itemId > 0 then
                local entry = {
                    item = itemId,
                    kind = tonumber(b) or 0,
                    level = tonumber(d) or 0,
                    earned = (e == "1"),
                    canCollect = (g == "1"),
                    name = Sanitize(h),
                }
                prof.items[#prof.items + 1] = entry
                prof.byItem[itemId] = entry
            end
        end
    elseif tag == "V" then
        local itemId = tonumber(a)
        if itemId and pending.professions then
            if b == "1" then
                for _, prof in pairs(pending.professions) do
                    local entry = prof.byItem[itemId]
                    if entry then
                        entry.earned = true
                        entry.canCollect = false
                    end
                end
                if c then pending.total.balance = c end
                if d then pending.total.earned = d end
            else
                for _, prof in pairs(pending.professions) do
                    local entry = prof.byItem[itemId]
                    if entry then entry.canCollect = false end
                end
            end
            if panel and panel:IsShown() then
                panel:UpdatePoints()
                panel:RenderActive()
            end
        end
    elseif tag == "R" then
        local entry = tonumber(c)
        if entry and entry > 0 and pending.rares then
            local rare = {
                mapId = tonumber(a) or 0,
                mapName = Sanitize(b),
                entry = entry,
                name = Sanitize(d),
                minLevel = tonumber(e) or 0,
                maxLevel = tonumber(g) or 0,
                points = tonumber(h) or 1,
                earned = (i == "1"),
                displayId = tonumber(j) or 0,
                classification = tonumber(k) or 0,
            }
            if not pending.rares[entry] then
                pending.rareOrder[#pending.rareOrder + 1] = entry
            end
            pending.rares[entry] = rare
        end
    elseif tag == "E" then
        pending.done = true
        pending.expires = 0
        if panel and panel:IsShown() then panel:RenderActive() end
    elseif tag == "X" then
        pending.disabled = true
        pending.done = true
        pending.expires = 0
        if panel and panel:IsShown() then panel:RenderActive() end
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
        bg:SetVertexColor(0.10, 0.08, 0.06, 0.65)
        local line = StoreTex(bar, "BORDER", "receiptLine", -1)
        line:SetHeight(3)
        line:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
        line:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
        local name = SafeFont(bar, "GameFontNormalMed2", "GameFontNormal")
        name:SetPoint("LEFT", 10, 0)
        name:SetJustifyH("LEFT")
        bar.name = name
        local right = SafeFont(bar, "GameFontHighlightSmall2", "GameFontHighlightSmall")
        right:SetPoint("RIGHT", -10, 0)
        right:SetJustifyH("RIGHT")
        bar.right = right
        f.bars[i] = bar
    end
    bar:Show()
    return bar
end

local SUBHEADER_H = 20
local function EnsureSubHeader(f)
    f.subIdx = (f.subIdx or 0) + 1
    local i = f.subIdx
    local row = f.subs and f.subs[i]
    if not row then
        row = CreateFrame("Frame", nil, f.content)
        row:SetSize(CONTENT_W, SUBHEADER_H)
        local line = StoreTex(row, "BORDER", "receiptLine", -1)
        line:SetHeight(3)
        line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        line:SetAlpha(0.5)
        local label = SafeFont(row, "GameFontHighlightSmall2", "GameFontNormalSmall")
        label:SetPoint("LEFT", 6, 1)
        label:SetJustifyH("LEFT")
        label:SetTextColor(0.80, 0.74, 0.58)
        row.label = label
        f.subs = f.subs or {}
        f.subs[i] = row
    end
    row:Show()
    return row
end

local function EnsureCard(f)
    f.cardIdx = f.cardIdx + 1
    local i = f.cardIdx
    local c = f.cards[i]
    if not c then
        c = CreateFrame("Frame", nil, f.content)
        c:SetSize(CARD_W, CARD_H)

        CardBackground(c)

        -- icon (flat by default), shared by the lazy 3D boss model; no circular border
        local icon = c:CreateTexture(nil, "ARTWORK")
        icon:SetSize(88, 88)
        icon:SetPoint("TOP", c, "TOP", 0, -14)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        c.icon = icon

        local selected = StoreTex(c, "ARTWORK", "cardSelected", 1)
        selected:SetAllPoints(c)
        selected:SetBlendMode("ADD")
        selected:Hide()
        c.selected = selected

        local hover = StoreTex(c, "ARTWORK", "cardHover", 2)
        hover:SetAllPoints(c)
        hover:SetBlendMode("ADD")
        hover:Hide()
        c.hover = hover

        local dark = Solid(c:CreateTexture(nil, "ARTWORK", nil, 2))
        dark:SetAllPoints(c)
        dark:SetVertexColor(0, 0, 0, 0.45)
        dark:Hide()
        c.dark = dark

        local name = SafeFont(c, "GameFontNormalMed3", "GameFontNormalSmall")
        name:SetPoint("TOP", c, "TOP", 0, -122)
        name:SetSize(CARD_W - 12, 30)
        name:SetJustifyH("CENTER")
        name:SetJustifyV("TOP")
        c.name = name
        local pts = SafeFont(c, "GameFontNormalMed2", "GameFontNormalSmall")
        pts:SetPoint("TOP", c, "TOP", 0, -158)
        pts:SetWidth(CARD_W - 12)
        pts:SetJustifyH("CENTER")
        c.points = pts
        local status = SafeFont(c, "GameFontNormalSmall2", "GameFontNormalSmall")
        status:SetPoint("TOP", c, "TOP", 0, -180)
        status:SetWidth(CARD_W - 12)
        status:SetJustifyH("CENTER")
        c.status = status

        c:SetScript("OnEnter", function(self) self.hover:Show() end)
        c:SetScript("OnLeave", function(self) self.hover:Hide() end)
        f.cards[i] = c
    end
    c:Show()
    return c
end

-- Compact card for flight point achievements: no portrait/model area, just name, reward and status.
local function EnsureTaxiCard(f)
    f.cardIdx = f.cardIdx + 1
    local i = f.cardIdx
    local c = f.cards[i]
    if not c then
        c = CreateFrame("Frame", nil, f.content)
        c:SetSize(CARD_W, TAXI_CARD_H)
        CardBackground(c)
        local selected = StoreTex(c, "ARTWORK", "cardSelected", 1)
        selected:SetAllPoints(c)
        selected:SetBlendMode("ADD")
        selected:Hide()
        c.selected = selected
        local dark = Solid(c:CreateTexture(nil, "ARTWORK", nil, 2))
        dark:SetAllPoints(c)
        dark:SetVertexColor(0, 0, 0, 0.45)
        dark:Hide()
        c.dark = dark
        local name = SafeFont(c, "GameFontNormalMed3", "GameFontNormalSmall")
        name:SetPoint("TOP", c, "TOP", 0, -18)
        name:SetWidth(CARD_W - 16)
        name:SetJustifyH("CENTER")
        name:SetJustifyV("TOP")
        c.name = name
        local pts = SafeFont(c, "GameFontNormalMed2", "GameFontNormalSmall")
        pts:SetPoint("BOTTOM", c, "BOTTOM", 0, 48)
        pts:SetWidth(CARD_W - 16)
        pts:SetJustifyH("CENTER")
        c.points = pts
        local status = SafeFont(c, "GameFontNormalSmall2", "GameFontNormalSmall")
        status:SetPoint("BOTTOM", c, "BOTTOM", 0, 26)
        status:SetWidth(CARD_W - 16)
        status:SetJustifyH("CENTER")
        c.status = status
        local hover = StoreTex(c, "ARTWORK", "cardHover", 2)
        hover:SetAllPoints(c)
        hover:SetBlendMode("ADD")
        hover:Hide()
        c.hover = hover
        c:SetScript("OnEnter", function(self) self.hover:Show() end)
        c:SetScript("OnLeave", function(self) self.hover:Hide() end)
        f.cards[i] = c
    end
    c:Show()
    return c
end

-- Compact card for classic story chains: name, level, faction, status, steps and reward.
local function EnsureStoryCard(f)
    f.cardIdx = f.cardIdx + 1
    local i = f.cardIdx
    local c = f.cards[i]
    if not c then
        c = CreateFrame("Frame", nil, f.content)
        c:SetSize(STORY_CARD_W, STORY_CARD_H)
        CardBackground(c)
        local selected = StoreTex(c, "ARTWORK", "cardSelected", 1)
        selected:SetAllPoints(c)
        selected:SetBlendMode("ADD")
        selected:Hide()
        c.selected = selected
        local dark = Solid(c:CreateTexture(nil, "ARTWORK", nil, 2))
        dark:SetAllPoints(c)
        dark:SetVertexColor(0, 0, 0, 0.45)
        dark:Hide()
        c.dark = dark
        local name = SafeFont(c, "GameFontNormalMed3", "GameFontNormalSmall")
        name:SetPoint("TOP", c, "TOP", 0, -16)
        name:SetWidth(STORY_CARD_W - 16)
        name:SetJustifyH("CENTER")
        name:SetJustifyV("TOP")
        c.name = name
        -- Fixed offsets leave room for a two-line title without overlapping the lines below.
        local levelFaction = SafeFont(c, "GameFontHighlightSmall", "GameFontNormalSmall")
        levelFaction:SetPoint("TOP", c, "TOP", 0, -70)
        levelFaction:SetWidth(STORY_CARD_W - 16)
        levelFaction:SetJustifyH("CENTER")
        c.levelFaction = levelFaction
        local steps = SafeFont(c, "GameFontHighlightSmall", "GameFontNormalSmall")
        steps:SetPoint("TOP", c, "TOP", 0, -90)
        steps:SetWidth(STORY_CARD_W - 16)
        steps:SetJustifyH("CENTER")
        c.steps = steps
        local reward = SafeFont(c, "GameFontNormalMed2", "GameFontNormalSmall")
        reward:SetPoint("BOTTOM", c, "BOTTOM", 0, 36)
        reward:SetWidth(STORY_CARD_W - 16)
        reward:SetJustifyH("CENTER")
        c.reward = reward
        local status = SafeFont(c, "GameFontNormalSmall2", "GameFontNormalSmall")
        status:SetPoint("BOTTOM", c, "BOTTOM", 0, 14)
        status:SetWidth(STORY_CARD_W - 16)
        status:SetJustifyH("CENTER")
        c.status = status
        local hover = StoreTex(c, "ARTWORK", "cardHover", 2)
        hover:SetAllPoints(c)
        hover:SetBlendMode("ADD")
        hover:Hide()
        c.hover = hover
        c:SetScript("OnEnter", function(self)
            self.hover:Show()
            local node = self.storyNode
            if not node then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(node.name or "", 1, 0.82, 0.2)
            if node.startMap and node.startMap ~= "" then
                GameTooltip:AddLine(string.format(L.storyMap, node.startMap), 1, 1, 1)
            end
            if node.startName and node.startName ~= "" then
                GameTooltip:AddLine(string.format(L.storyStart, node.startName), 1, 1, 1)
            end
            if node.startNpc and node.startNpc ~= "" then
                GameTooltip:AddLine(string.format(L.storyNpc, node.startNpc), 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function(self)
            self.hover:Hide()
            GameTooltip:Hide()
        end)
        f.cards[i] = c
    end
    c:Show()
    return c
end

local function ItemIconTexture(itemId)
    if C_Item and C_Item.GetItemIconByID then
        local ok, icon = pcall(C_Item.GetItemIconByID, itemId)
        if ok and icon then return icon end
    end
    if GetItemIcon then
        local ok, icon = pcall(GetItemIcon, itemId)
        if ok and icon then return icon end
    end
    if GetItemInfo then
        local ok, _, _, _, _, _, _, _, _, _, tex = pcall(GetItemInfo, itemId)
        if ok and tex then return tex end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Square profession master item card (same size as flight point cards): icon on top,
-- then item name, +points and collected state, all centred so text has room.
local function EnsureItemCard(f)
    f.cardIdx = f.cardIdx + 1
    local i = f.cardIdx
    local c = f.cards[i]
    if not c then
        c = CreateFrame("Button", nil, f.content)
        c:SetSize(ITEM_CARD_W, ITEM_CARD_H)
        if c.RegisterForClicks then
            pcall(c.RegisterForClicks, c, "LeftButtonUp")
        end
        CardBackground(c)
        local selected = StoreTex(c, "ARTWORK", "cardSelected", 1)
        selected:SetAllPoints(c)
        selected:SetBlendMode("ADD")
        selected:Hide()
        c.selected = selected
        local dark = Solid(c:CreateTexture(nil, "ARTWORK", nil, 2))
        dark:SetAllPoints(c)
        dark:SetVertexColor(0, 0, 0, 0.45)
        dark:Hide()
        c.dark = dark
        local icon = c:CreateTexture(nil, "ARTWORK")
        icon:SetSize(42, 42)
        icon:SetPoint("TOP", c, "TOP", 0, -10)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        c.icon = icon

        local name = SafeFont(c, "GameFontNormalSmall", "GameFontNormalSmall")
        name:SetPoint("TOP", c, "TOP", 0, -58)
        name:SetWidth(ITEM_CARD_W - 14)
        name:SetHeight(30)
        name:SetJustifyH("CENTER")
        name:SetJustifyV("TOP")
        c.name = name

        local pts = SafeFont(c, "GameFontNormalSmall", "GameFontNormalSmall")
        pts:SetPoint("BOTTOM", c, "BOTTOM", 0, 30)
        pts:SetWidth(ITEM_CARD_W - 14)
        pts:SetJustifyH("CENTER")
        c.points = pts

        local status = SafeFont(c, "GameFontNormalSmall", "GameFontNormalSmall")
        status:SetPoint("BOTTOM", c, "BOTTOM", 0, 10)
        status:SetWidth(ITEM_CARD_W - 14)
        status:SetJustifyH("CENTER")
        c.status = status

        local hover = StoreTex(c, "ARTWORK", "cardHover", 2)
        hover:SetAllPoints(c)
        hover:SetBlendMode("ADD")
        hover:Hide()
        c.hover = hover

        c:SetScript("OnEnter", function(self)
            self.hover:Show()
            if GameTooltip and self.itemId then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:ClearLines()
                GameTooltip:AddLine(self.itemName or tostring(self.itemId), 1, 1, 1)
                if not self.earned then
                    if self.canCollect then
                        GameTooltip:AddLine(L.professionSubmitTip, 1, 0.82, 0.2)
                    else
                        GameTooltip:AddLine(L.professionNoItemTip, 0.65, 0.60, 0.52)
                    end
                end
                GameTooltip:Show()
            end
        end)
        c:SetScript("OnLeave", function(self)
            self.hover:Hide()
            if GameTooltip then GameTooltip:Hide() end
        end)
        c:SetScript("OnClick", function(self, button)
            if button ~= "LeftButton" or self.earned or not self.itemId then
                return
            end
            if self.canCollect then
                local ok, err = pcall(ShowCollectConfirm, self.itemId, self.itemName, self.rewardPoints or 1)
                if not ok then Out("confirm error: " .. tostring(err)) end
            else
                Out(L.professionNoItemTip)
            end
        end)
        f.cards[i] = c
    end
    c:Show()
    return c
end

-- Explicit full-body framing for all 3D card models. SetCamera(0) is the facial/portrait
-- camera; SetCamera(1) alone can be reset when an M2 finishes loading asynchronously or
-- when the model is one of the HD-remastered NPC meshes, so also apply SetPortraitZoom(0).
local function ApplyFullBodyCamera(model)
    if not model then return end
    if model.SetCamera then pcall(model.SetCamera, model, 1) end
    if model.SetPortraitZoom then pcall(model.SetPortraitZoom, model, 0) end
    -- HD-remastered NPC meshes (FileDataID >= 1000000, e.g. VanCleef / Marisa du'Paige)
    -- carry a close-up default camera; pull back so the whole body fits the card.
    if model.SetCamDistanceScale then pcall(model.SetCamDistanceScale, model, 1.5) end
end

-- 3D boss model on a card, created only the first time the card is visible in the scroll view.
-- Loading a PlayerModel's creature model reads the client's M2/texture files, so doing it for all
-- 200+ cards at once made opening the panel very slow; off-screen cards keep the flat icon only.
local function EnsureCardModel(card)
    if card.model then return card.model end
    if card.modelFailed then return nil end
    local ok, model = pcall(CreateFrame, "PlayerModel", nil, card)
    if not ok or not model then
        card.modelFailed = true
        return nil
    end
    model:SetSize(100, 100)
    model:SetPoint("CENTER", card.icon, "CENTER", 0, 0)
    ApplyFullBodyCamera(model)
    -- Keep the flat icon visible until the model has actually loaded (a custom boss display may
    -- arrive as a hotfix push a moment after SetCreature); hide it only once the model fires.
    model:SetScript("OnModelLoaded", function()
        card.modelReady = true
        ApplyFullBodyCamera(model)
        if C_Timer and C_Timer.After then
            C_Timer.After(0.08, function()
                if card.model and model.modelShown then ApplyFullBodyCamera(model) end
            end)
        end
        if card.modelShown then card.icon:Hide() end
    end)
    card.model = model
    return model
end

local function EnsurePanel()
    if panel then return panel end
    -- Prefer the exact shop portrait window; fall back to a standard dialog frame if its template is unavailable.
    local okWin, f = pcall(CreateFrame, "Frame", nil, UIParent, "PortraitFrameTemplateNoCloseButton")
    if not okWin or not f then
        f = CreateFrame("Frame", "CollectionPointsFrame", UIParent, "BackdropTemplate")
        if f.SetBackdrop then
            f:SetBackdrop({
                bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile = true, tileSize = 32, edgeSize = 32,
                insets = { left = 8, right = 8, top = 8, bottom = 8 },
            })
        end
    end
    -- newly created frames are shown by default; start hidden so the first /cps opens the panel
    f:Hide()
    -- Register with Escape / "close all windows" like bags and other panels.
    _G.CollectionPointsFrame = f
    if UISpecialFrames then
        local registered = false
        for _, name in ipairs(UISpecialFrames) do
            if name == "CollectionPointsFrame" then registered = true; break end
        end
        if not registered then table.insert(UISpecialFrames, "CollectionPointsFrame") end
    end
    f:SetSize(PANEL_W, PANEL_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    -- PortraitFrameMixin in this client exposes SetTitle / SetPortraitToAsset;
    -- the title fontstring lives in TitleContainer.TitleText and the portrait in PortraitContainer.portrait.
    if f.SetTitle then
        f:SetTitle(L.windowTitle)
    elseif f.TitleContainer and f.TitleContainer.TitleText then
        f.TitleContainer.TitleText:SetText(L.windowTitle)
    elseif f.TitleText then
        f.TitleText:SetText(L.windowTitle)
    else
        local titleFrame = SafeFont(f, "GameFontNormalLarge", "GameFontNormal")
        titleFrame:SetPoint("TOP", 0, -12)
        titleFrame:SetText(L.windowTitle)
    end
    if f.SetPortraitToAsset then
        f:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Coin_02")
    elseif f.PortraitContainer and f.PortraitContainer.portrait then
        f.PortraitContainer.portrait:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
    elseif f.Portrait then
        f.Portrait:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
    end

    local okClose, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButtonNoScripts")
    if not okClose or not close then close = CreateFrame("Button", nil, f, "UIPanelCloseButton") end
    close:SetPoint("TOPRIGHT", 1, 0)
    close:SetScript("OnClick", function() f:Hide() end)

    -- left category sidebar (same insets and artwork as StoreFrame)
    local leftInset = CreateStoreInset(f)
    leftInset:SetSize(192, 496)
    leftInset:SetPoint("TOPLEFT", 4, -40)
    leftInset:SetPoint("BOTTOMLEFT", 4, 6)
    local leftDisplay = CreateFrame("Frame", nil, f)
    leftDisplay:SetPoint("TOPLEFT", leftInset, "TOPLEFT", 3, -3)
    leftDisplay:SetPoint("BOTTOMRIGHT", leftInset, "BOTTOMRIGHT", -3, 3)
    local leftBg = StoreTex(leftDisplay, "BACKGROUND", "categoryBg")
    leftBg:SetAllPoints(leftDisplay)

    -- account balance below the title bar on the left, inside leftDisplay so the inset does not cover it
    local points = SafeFont(leftDisplay, "GameFontNormalLarge2", "GameFontNormalLarge")
    points:SetPoint("TOPLEFT", leftDisplay, "TOPLEFT", 12, -22)
    points:SetJustifyH("LEFT")
    points:SetText(string.format(L.pointsCaption, "—"))
    f.pointsText = points


    function f:UpdatePoints()
        local balance = (pending and pending.total and pending.total.balance) or "?"
        self.pointsText:SetText(string.format(L.pointsCaption, balance))
    end

    local rightInset = CreateStoreInset(f)
    rightInset:SetPoint("TOPRIGHT", -6, -40)
    rightInset:SetPoint("BOTTOMLEFT", leftInset, "BOTTOMRIGHT", 2, 0)
    local rightDisplay = CreateFrame("Frame", nil, rightInset)
    rightDisplay:SetPoint("TOPLEFT", 3, -3)
    rightDisplay:SetPoint("BOTTOMRIGHT", -3, 3)

    local tabBar = CreateFrame("Frame", nil, leftDisplay)
    tabBar:SetPoint("TOPLEFT", leftBg, "TOPLEFT", 5, -58)
    tabBar:SetPoint("BOTTOMRIGHT", leftBg, "BOTTOMRIGHT", -5, 8)
    f.tabBar = tabBar
    f.tabs = {}
    f.activeTab = nil
    f.activePage = nil

    -- bottom red refresh button, same height as the top progress bar
    local refresh = CreateFrame("Button", nil, rightDisplay, "UIPanelButtonTemplate")
    refresh:SetSize(140, 28)
    refresh:SetPoint("BOTTOM", rightInset, "BOTTOM", 0, 8)
    refresh:SetText(L.refresh)
    refresh:SetScript("OnClick", function() SendQuery() end)
    f.refreshButton = refresh

    local pageArea = CreateFrame("Frame", nil, rightDisplay)
    pageArea:SetPoint("TOPLEFT", rightDisplay, "TOPLEFT", 0, 0)
    pageArea:SetPoint("BOTTOMRIGHT", rightDisplay, "BOTTOMRIGHT", 0, 44)
    f.pageArea = pageArea

    function f:AddPage(key, caption)
        local tab = CreateFrame("Button", nil, tabBar)
        tab:SetSize(TAB_W, TAB_H)
        tab:SetPoint("TOPLEFT", tabBar, "TOPLEFT", 0, -(#self.tabs) * (TAB_H + TAB_GAP))

        local bg = StoreTex(tab, "BACKGROUND", "category")
        bg:SetAllPoints(tab)
        tab.bg = bg

        local selected = StoreTex(tab, "ARTWORK", "categorySelected", 1)
        selected:SetAllPoints(tab)
        selected:SetBlendMode("ADD")
        selected:Hide()
        tab.selected = selected

        local hover = StoreTex(tab, "ARTWORK", "categoryHover", 2)
        hover:SetAllPoints(tab)
        hover:SetBlendMode("ADD")
        hover:Hide()
        tab.hover = hover

        local fs = SafeFont(tab, "GameFontNormalMed2", "GameFontNormal")
        fs:SetPoint("LEFT", 14, 0)
        fs:SetJustifyH("LEFT")
        fs:SetText(caption)
        tab.label = fs

        local page = CreateFrame("Frame", nil, pageArea)
        page:SetAllPoints(pageArea)
        page:Hide()
        self.tabs[#self.tabs + 1] = { key = key, button = tab, page = page }
        tab:SetScript("OnClick", function() f:SelectTab(key) end)
        tab:SetScript("OnEnter", function(t)
            if self.activeTab ~= key then t.hover:Show() end
        end)
        tab:SetScript("OnLeave", function(t) t.hover:Hide() end)
        return page
    end

    function f:SelectTab(key)
        local active = nil
        for _, t in ipairs(self.tabs) do
            local on = (t.key == key)
            t.page:SetShown(on)
            t.button.selected:SetShown(on)
            if not on then t.button.hover:Hide() end
            if on then
                t.button.label:SetTextColor(1, 1, 1)
                active = t
            else
                t.button.label:SetTextColor(0.82, 0.72, 0.50)
            end
        end
        self.activeTab = key
        self.activePage = active and active.page or nil
        self:RenderActive()
    end

    function f:RenderActive()
        local p = self.activePage
        if p and p.Render then p:Render() end
    end

    -- ----------------------------------------------------------------------------
    -- Boss pages: 5-player dungeon bosses (kind 0) and raid bosses (kind 1)
    -- ----------------------------------------------------------------------------
    local function CreateBossPage(key, caption, kind)
        local page = f:AddPage(key, caption)
        page.kind = kind

        local progress = SafeFont(page, "GameFontNormalMed2", "GameFontNormal")
        progress:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -6)
        progress:SetWidth(200)
        progress:SetJustifyH("LEFT")
        progress:SetTextColor(1, 0.82, 0.2)
        page.progress = progress

        local status = SafeFont(page, "GameFontHighlightSmall2", "GameFontNormalSmall")
        status:SetPoint("TOPLEFT", page, "TOPLEFT", 214, -7)
        status:SetWidth(CONTENT_W - 222)
        status:SetJustifyH("LEFT")
        page.status = status

        local headerLine = StoreTex(page, "ARTWORK", "receiptLine")
        headerLine:SetHeight(3)
        headerLine:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -28)
        headerLine:SetPoint("TOPRIGHT", page, "TOPRIGHT", -36, -28)

        local scroll = CreateFrame("ScrollFrame", "CollectionPointsScroll_" .. key, page, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -34)
        scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -22, 0)
        local scrollBar = scroll.ScrollBar or (scroll:GetName() and _G[scroll:GetName() .. "ScrollBar"])
        if scrollBar then
            -- keep the scrollbar inside the page, clear of the inset border
            scrollBar:ClearAllPoints()
            scrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 0, -16)
            scrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 0, 16)
        end
        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(CONTENT_W, 20)
        scroll:SetScrollChild(content)
        page.scroll = scroll
        page.content = content
        page.cards = {}
        page.bars = {}
        page.cardIdx = 0
        page.barIdx = 0

        local function ScrollBy(delta)
            if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
            local max = scroll:GetVerticalScrollRange() or 0
            local v = (scroll:GetVerticalScroll() or 0) - delta * 72
            if v < 0 then v = 0 end
            if v > max then v = max end
            scroll:SetVerticalScroll(v)
        end
        page:EnableMouseWheel(true)
        page:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        -- Preserve the template's OnVerticalScroll so the scrollbar thumb follows SetVerticalScroll.
        local prevOnVerticalScroll = scroll:GetScript("OnVerticalScroll")
        scroll:SetScript("OnVerticalScroll", function(self, offset)
            if prevOnVerticalScroll then
                prevOnVerticalScroll(self, offset)
            elseif self.ScrollBar and self.ScrollBar.SetValue then
                self.ScrollBar:SetValue(offset)
            end
            page:UpdateModels()
        end)
        content:EnableMouseWheel(true)
        content:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)

        function page:Clear()
            for i = 1, #self.cards do self.cards[i]:Hide() end
            for i = 1, #self.bars do self.bars[i]:Hide() end
            self.cardIdx = 0
            self.barIdx = 0
            self.content:SetHeight(20)
        end

        function page:Render()
            self:Clear()
            local now = GetTime and GetTime() or 0
            if not pending then
                panel:UpdatePoints()
                panel:UpdateProgress(self.kind)
                self.status:SetText(L.noData)
                return
            end
            panel:UpdatePoints()
            panel:UpdateProgress(self.kind)
            if pending.disabled then
                self.status:SetText(L.disabled)
                return
            end
            if not pending.done then
                if pending.expires > 0 and now > pending.expires then
                    pending = nil
                    panel:UpdatePoints()
                    panel:UpdateProgress(self.kind)
                    self.status:SetText(L.timeout)
                    return
                end
                self.status:SetText("...")
                return
            end
            self.status:SetText("")

            -- sort by instance level low -> high (server order kept among equal levels)
            local list = {}
            for idx, key in ipairs(pending.order) do
                local inst = pending.instances[key]
                if inst and inst.kind == self.kind then
                    list[#list + 1] = { key = key, inst = inst, idx = idx }
                end
            end
            table.sort(list, function(a, b)
                local la, lb = LevelOf(a), LevelOf(b)
                if la ~= lb then return la < lb end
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
                bar.name:SetTextColor(isRaid and 1 or 0.92, isRaid and 0.72 or 0.80, isRaid and 0.30 or 0.48)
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
                    card.topOffset = cur + row * (CARD_H + CARD_GAP)
                    card:SetPoint("TOPLEFT", self.content, "TOPLEFT", col * (CARD_W + CARD_GAP), -card.topOffset)
                    card.bossEntry = tonumber(boss.entry) or 0
                    card.earned = boss.earned
                    card.iconTex = iconTex
                    card.icon:SetTexture(iconTex)
                    card.icon:SetDesaturated(not boss.earned)
                    card.icon:Show()
                    card.selected:SetShown(boss.earned)
                    card.dark:SetShown(not boss.earned)
                    if card.model then
                        card.model:Hide()
                    end
                    card.modelShown = false
                    card.name:SetText(boss.name)
                    card.points:SetText(string.format(L.pts, boss.points))
                    card.points:SetTextColor(1, 0.82, 0.2)
                    card.status:SetText(boss.earned and L.earnedMark or L.notEarnedMark)
                    if boss.earned then
                        card.name:SetTextColor(1, 1, 1)
                        card.status:SetTextColor(0.42, 1, 0.48)
                    else
                        card.name:SetTextColor(0.78, 0.72, 0.62)
                        card.status:SetTextColor(0.65, 0.60, 0.52)
                    end
                end
                local rows = math.ceil(#inst.bosses / CARDS_PER_ROW)
                cur = cur + rows * (CARD_H + CARD_GAP) + 6
            end
            self.content:SetHeight(math.max(cur + 4, 20))
            if self.scroll.UpdateScrollChildRect then self.scroll:UpdateScrollChildRect() end
            self:UpdateModels()
        end

        -- only cards inside the visible scroll window (+ a small buffer) get a 3D model loaded
        function page:UpdateModels()
            if not self.scroll or not self.cards then return end
            local viewH = self.scroll:GetHeight() or 400
            local top = self.scroll:GetVerticalScroll() or 0
            local buf = 300
            local lo = top - buf
            local hi = top + viewH + buf
            for i = 1, self.cardIdx do
                local card = self.cards[i]
                local ctop = card.topOffset or -1
                local visible = ctop >= lo and (ctop + CARD_H) <= hi
                if visible then
                    local model = EnsureCardModel(card)
                    if model then
                        if card.modelEntry ~= card.bossEntry then
                            card.modelEntry = card.bossEntry
                            card.modelReady = false
                            local entry = card.bossEntry
                            pcall(model.SetCreature, model, entry)
                            ApplyFullBodyCamera(model)
                            -- Custom Forever bosses' display rows can be pushed as hotfixes the client
                            -- applies a moment later; re-issue the lookup so the model box fills in.
                            if C_Timer and C_Timer.After then
                                for _, delay in ipairs({ 0.3, 1.0, 2.0 }) do
                                    C_Timer.After(delay, function()
                                        if card.modelEntry ~= entry or not card.modelShown or card.modelReady then return end
                                        if not card.model then return end
                                        pcall(card.model.SetCreature, card.model, entry)
                                        ApplyFullBodyCamera(card.model)
                                        pcall(card.model.SetAlpha, card.model, card.earned and 1 or 0.45)
                                    end)
                                end
                            end
                        end
                        pcall(model.SetAlpha, model, card.earned and 1 or 0.45)
                        if not card.modelShown then
                            model:Show()
                            card.modelShown = true
                        end
                        if card.modelReady then
                            card.icon:Hide()
                        else
                            card.icon:Show()
                        end
                    end
                elseif card.modelShown and card.model then
                    card.model:Hide()
                    card.modelShown = false
                    card.icon:Show()
                end
            end
        end

        return page
    end

    -- ----------------------------------------------------------------------------
    -- Flight point achievement page: per-character, grouped by continent
    -- ----------------------------------------------------------------------------
    -- Flight point names are usually "<place>, <zone>" (localized comma); the suffix after the
    -- comma groups points of the same sub-map. A few names have no suffix and stand alone.
    local function TaxiSuffix(name)
        name = name or ""
        -- Plain (non-pattern) search: a Lua [..] class matches single bytes and would split
        -- multi-byte Chinese text, so test each separator as a whole character.
        local pos = name:find("，", 1, true)
        local sepLen = 3
        if not pos then
            pos = name:find(",", 1, true)
            sepLen = 1
        end
        if pos and pos + sepLen - 1 < #name then
            local suffix = name:sub(pos + sepLen):gsub("^%s+", ""):gsub("%s+$", "")
            local prefix = name:sub(1, pos - 1):gsub("^%s+", ""):gsub("%s+$", "")
            return suffix, prefix
        end
        return name, nil
    end

    local function CreateTaxiPage(key, caption, kind)
        local page = f:AddPage(key, caption)
        page.kind = kind

        local progress = SafeFont(page, "GameFontNormalMed2", "GameFontNormal")
        progress:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -6)
        progress:SetWidth(200)
        progress:SetJustifyH("LEFT")
        progress:SetTextColor(1, 0.82, 0.2)
        page.progress = progress

        local status = SafeFont(page, "GameFontHighlightSmall2", "GameFontNormalSmall")
        status:SetPoint("TOPLEFT", page, "TOPLEFT", 214, -7)
        status:SetWidth(CONTENT_W - 222)
        status:SetJustifyH("LEFT")
        page.status = status

        local headerLine = StoreTex(page, "ARTWORK", "receiptLine")
        headerLine:SetHeight(3)
        headerLine:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -28)
        headerLine:SetPoint("TOPRIGHT", page, "TOPRIGHT", -36, -28)

        local scroll = CreateFrame("ScrollFrame", "CollectionPointsScroll_" .. key, page, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -34)
        scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -22, 0)
        local scrollBar = scroll.ScrollBar or (scroll:GetName() and _G[scroll:GetName() .. "ScrollBar"])
        if scrollBar then
            -- keep the scrollbar inside the page, clear of the inset border
            scrollBar:ClearAllPoints()
            scrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 0, -16)
            scrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 0, 16)
        end
        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(CONTENT_W, 20)
        scroll:SetScrollChild(content)
        page.scroll = scroll
        page.content = content
        page.cards = {}
        page.bars = {}
        page.subs = {}
        page.cardIdx = 0
        page.barIdx = 0
        page.subIdx = 0
        page.UpdateModels = function() end

        local function ScrollBy(delta)
            if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
            local max = scroll:GetVerticalScrollRange() or 0
            local v = (scroll:GetVerticalScroll() or 0) - delta * 72
            if v < 0 then v = 0 end
            if v > max then v = max end
            scroll:SetVerticalScroll(v)
        end
        page:EnableMouseWheel(true)
        page:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        content:EnableMouseWheel(true)
        content:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)

        local function Clear()
            for i = 1, #page.cards do page.cards[i]:Hide() end
            for i = 1, #page.bars do page.bars[i]:Hide() end
            for i = 1, #(page.subs or {}) do page.subs[i]:Hide() end
            page.cardIdx = 0
            page.barIdx = 0
            page.subIdx = 0
            content:SetHeight(20)
        end

        function page:Render()
            Clear()
            panel:UpdatePoints()
            panel:UpdateProgress(self.kind)
            if not pending then
                self.status:SetText(L.noData)
                return
            end
            if pending.disabled then
                self.status:SetText(L.disabled)
                return
            end
            if not pending.done then
                if pending.expires > 0 and (GetTime and GetTime() or 0) > pending.expires then
                    pending = nil
                    panel:UpdateProgress(self.kind)
                    self.status:SetText(L.timeout)
                    return
                end
                self.status:SetText("...")
                return
            end
            self.status:SetText("")

            local groups = {}
            for _, node in pairs(pending.taxiNodes or {}) do
                local cid = node.continent or 0
                if not groups[cid] then groups[cid] = {} end
                groups[cid][#groups[cid] + 1] = node
            end
            local continents = {}
            for cid in pairs(groups) do continents[#continents + 1] = cid end
            table.sort(continents, function(x, y) return x < y end)

            local cur = 0
            for _, cid in ipairs(continents) do
                local nodes = groups[cid]
                for _, n in ipairs(nodes) do
                    local suffix, prefix = TaxiSuffix(n.name)
                    n.suffix = suffix
                    n.prefix = prefix or n.name
                end
                table.sort(nodes, function(a, b)
                    if a.suffix ~= b.suffix then return a.suffix < b.suffix end
                    return a.name < b.name
                end)
                cur = cur + 6

                local lastSuffix = nil
                local idxInGroup = 0
                for bi, node in ipairs(nodes) do
                    if node.suffix ~= lastSuffix then
                        if lastSuffix ~= nil then
                            cur = cur + math.ceil(idxInGroup / CARDS_PER_ROW) * (TAXI_CARD_H + CARD_GAP) + 4
                        end
                        lastSuffix = node.suffix
                        idxInGroup = 0
                        local sub = EnsureSubHeader(self)
                        sub:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -cur)
                        sub.label:SetText(node.suffix)
                        cur = cur + SUBHEADER_H + 2
                    end
                    idxInGroup = idxInGroup + 1
                    local col = (idxInGroup - 1) % CARDS_PER_ROW
                    local row = math.floor((idxInGroup - 1) / CARDS_PER_ROW)
                    local card = EnsureTaxiCard(self)
                    card:SetPoint("TOPLEFT", content, "TOPLEFT", col * (CARD_W + CARD_GAP), -(cur + row * (TAXI_CARD_H + CARD_GAP)))
                    card.name:SetText(node.prefix)
                    card.points:SetText(string.format(L.taxiReward, tostring(node.reward or 1)))
                    card.points:SetTextColor(1, 0.82, 0.2)
                    card.status:SetText(node.earned and L.earnedMark or L.notEarnedMark)
                    if node.earned then
                        card.name:SetTextColor(1, 1, 1)
                        card.status:SetTextColor(0.42, 1, 0.48)
                        card.selected:Show()
                        card.dark:Hide()
                    else
                        card.name:SetTextColor(0.78, 0.72, 0.62)
                        card.status:SetTextColor(0.65, 0.60, 0.52)
                        card.selected:Hide()
                        card.dark:Show()
                    end
                end
                if lastSuffix ~= nil then
                    cur = cur + math.ceil(idxInGroup / CARDS_PER_ROW) * (TAXI_CARD_H + CARD_GAP) + 6
                end
            end
            content:SetHeight(math.max(cur + 4, 20))
            if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
        end
        return page
    end

    local function CreateStoryPage(key, caption, kind)
        local page = f:AddPage(key, caption)
        page.kind = kind

        local progress = SafeFont(page, "GameFontNormalMed2", "GameFontNormal")
        progress:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -6)
        progress:SetWidth(200)
        progress:SetJustifyH("LEFT")
        progress:SetTextColor(1, 0.82, 0.2)
        page.progress = progress

        local status = SafeFont(page, "GameFontHighlightSmall2", "GameFontNormalSmall")
        status:SetPoint("TOPLEFT", page, "TOPLEFT", 214, -7)
        status:SetWidth(CONTENT_W - 222)
        status:SetJustifyH("LEFT")
        page.status = status

        local headerLine = StoreTex(page, "ARTWORK", "receiptLine")
        headerLine:SetHeight(3)
        headerLine:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -28)
        headerLine:SetPoint("TOPRIGHT", page, "TOPRIGHT", -36, -28)

        local scroll = CreateFrame("ScrollFrame", "CollectionPointsScroll_" .. key, page, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -34)
        scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -22, 0)
        local scrollBar = scroll.ScrollBar or (scroll:GetName() and _G[scroll:GetName() .. "ScrollBar"])
        if scrollBar then
            -- keep the scrollbar inside the page, clear of the inset border
            scrollBar:ClearAllPoints()
            scrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 0, -16)
            scrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 0, 16)
        end
        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(CONTENT_W, 20)
        scroll:SetScrollChild(content)
        page.scroll = scroll
        page.content = content
        page.cards = {}
        page.bars = {}
        page.subs = {}
        page.cardIdx = 0
        page.barIdx = 0
        page.subIdx = 0
        page.UpdateModels = function() end

        local function ScrollBy(delta)
            if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
            local max = scroll:GetVerticalScrollRange() or 0
            local v = (scroll:GetVerticalScroll() or 0) - delta * 72
            if v < 0 then v = 0 end
            if v > max then v = max end
            scroll:SetVerticalScroll(v)
        end
        page:EnableMouseWheel(true)
        page:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        content:EnableMouseWheel(true)
        content:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)

        local function Clear()
            for i = 1, #page.cards do page.cards[i]:Hide() end
            page.cardIdx = 0
            content:SetHeight(20)
        end

        function page:Render()
            Clear()
            panel:UpdatePoints()
            panel:UpdateProgress(self.kind)
            if not pending then
                self.status:SetText(L.noData)
                return
            end
            if pending.disabled then
                self.status:SetText(L.disabled)
                return
            end
            if not pending.done then
                if pending.expires > 0 and (GetTime and GetTime() or 0) > pending.expires then
                    pending = nil
                    panel:UpdateProgress(self.kind)
                    self.status:SetText(L.timeout)
                    return
                end
                self.status:SetText("...")
                return
            end
            self.status:SetText("")

            local idx = 0
            for _, skey in ipairs(pending.storyOrder or {}) do
                local node = pending.stories[skey]
                if node then
                    local col = idx % STORY_CARDS_PER_ROW
                    local row = math.floor(idx / STORY_CARDS_PER_ROW)
                    local card = EnsureStoryCard(self)
                    card:SetPoint("TOPLEFT", content, "TOPLEFT",
                        col * (STORY_CARD_W + STORY_CARD_GAP), -row * (STORY_CARD_H + STORY_CARD_GAP))
                    card.name:SetText(node.name)
                    local factionName = L.storyFaction[node.faction + 1] or L.storyFaction[3]
                    card.storyNode = node
                    card.levelFaction:SetText(string.format(L.storyLevel, node.minLevel) .. "  " .. factionName)
                    card.status:SetText(L.storyStatus[node.status + 1] or L.notEarnedMark)
                    if node.status == 2 then
                        card.status:SetTextColor(0.42, 1, 0.48)
                        card.name:SetTextColor(1, 1, 1)
                        card.selected:Show()
                        card.dark:Hide()
                    elseif node.status == 1 then
                        card.status:SetTextColor(1, 0.82, 0.2)
                        card.name:SetTextColor(1, 0.94, 0.75)
                        card.selected:Hide()
                        card.dark:Hide()
                    else
                        card.status:SetTextColor(0.65, 0.60, 0.52)
                        card.name:SetTextColor(0.78, 0.72, 0.62)
                        card.selected:Hide()
                        card.dark:Show()
                    end
                    card.steps:SetText(string.format(L.storySteps, node.steps))
                    card.steps:SetTextColor(0.72, 0.72, 0.78)
                    card.reward:SetText(string.format(L.storyReward, node.rewardPoints))
                    card.reward:SetTextColor(1, 0.82, 0.2)
                    idx = idx + 1
                end
            end
            local rows = math.ceil(idx / STORY_CARDS_PER_ROW)
            content:SetHeight(math.max(rows * (STORY_CARD_H + STORY_CARD_GAP) + 4, 20))
            if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
        end
        return page
    end

    local function CreateProfessionPage(key, caption)
        local page = f:AddPage(key, caption)
        page.kind = 4
        page.selectedProfession = nil
        page.profButtons = {}

        local progress = SafeFont(page, "GameFontNormalMed2", "GameFontNormal")
        progress:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -6)
        progress:SetWidth(200)
        progress:SetJustifyH("LEFT")
        progress:SetTextColor(1, 0.82, 0.2)
        page.progress = progress

        local status = SafeFont(page, "GameFontHighlightSmall2", "GameFontNormalSmall")
        status:SetPoint("TOPLEFT", page, "TOPLEFT", 214, -7)
        status:SetWidth(CONTENT_W - 222)
        status:SetJustifyH("RIGHT")
        page.status = status

        local profBar = CreateFrame("Frame", nil, page)
        profBar:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -32)
        profBar:SetSize(CONTENT_W, PROF_BTN_H * 2 + PROF_BTN_GAP)
        page.profBar = profBar

        local scroll = CreateFrame("ScrollFrame", "CollectionPointsScroll_" .. key, page, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(32 + PROF_BTN_H * 2 + PROF_BTN_GAP + 8))
        scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -22, 0)
        local scrollBar = scroll.ScrollBar or (scroll:GetName() and _G[scroll:GetName() .. "ScrollBar"])
        if scrollBar then
            scrollBar:ClearAllPoints()
            scrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 0, -16)
            scrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 0, 16)
        end
        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(CONTENT_W, 20)
        scroll:SetScrollChild(content)
        page.scroll = scroll
        page.content = content
        page.cards = {}
        page.subs = {}
        page.cardIdx = 0
        page.subIdx = 0
        page.UpdateModels = function() end

        local function ScrollBy(delta)
            if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
            local max = scroll:GetVerticalScrollRange() or 0
            local v = (scroll:GetVerticalScroll() or 0) - delta * 72
            if v < 0 then v = 0 end
            if v > max then v = max end
            scroll:SetVerticalScroll(v)
        end
        page:EnableMouseWheel(true)
        page:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        content:EnableMouseWheel(true)
        content:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)

        local function EnsureProfButton(index)
            local b = page.profButtons[index]
            if not b then
                b = CreateFrame("Button", nil, profBar)
                local cols = PROF_BTNS_PER_ROW
                local gap = 4
                local w = math.floor((CONTENT_W - gap * (cols - 1)) / cols)
                b:SetSize(w, PROF_BTN_H)
                local bg = Solid(b:CreateTexture(nil, "BACKGROUND"))
                bg:SetAllPoints(b)
                bg:SetVertexColor(0.10, 0.08, 0.06, 0.75)
                b.bg = bg
                -- thin default border (4 edges) so each profession button reads as its own category tile
                local edge = b:CreateTexture(nil, "BORDER")
                edge:SetColorTexture(1, 1, 1, 1)
                b.edge = edge
                local edges = {}
                for i = 1, 4 do
                    local t = b:CreateTexture(nil, "BORDER")
                    if t.SetColorTexture then t:SetColorTexture(1, 1, 1, 1) else t:SetTexture("Interface\\Buttons\\WHITE8X8") end
                    if i == 1 then t:SetPoint("TOPLEFT"); t:SetPoint("TOPRIGHT"); t:SetHeight(1)
                    elseif i == 2 then t:SetPoint("BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT"); t:SetHeight(1)
                    elseif i == 3 then t:SetPoint("TOPLEFT"); t:SetPoint("BOTTOMLEFT"); t:SetWidth(1)
                    else t:SetPoint("TOPRIGHT"); t:SetPoint("BOTTOMRIGHT"); t:SetWidth(1) end
                    t:SetVertexColor(0.45, 0.36, 0.22, 0.9)
                    edges[i] = t
                end
                b.edges = edges
                edge:Hide()
                local label = SafeFont(b, "GameFontNormalSmall", "GameFontNormalSmall")
                label:SetPoint("CENTER", 0, 0)
                label:SetJustifyH("CENTER")
                b.label = label
                -- red dot shown when this profession has at least one item in "collectible" state
                local dot = b:CreateTexture(nil, "OVERLAY")
                if dot.SetColorTexture then dot:SetColorTexture(1, 0.15, 0.15, 1) else dot:SetTexture("Interface\\Buttons\\WHITE8X8") end
                dot:SetSize(8, 8)
                dot:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, -4)
                dot:Hide()
                b.dot = dot
                b:SetScript("OnClick", function()
                    if b.profKey then page:SelectProfession(b.profKey) end
                end)
                b:SetScript("OnEnter", function(self)
                    if self.profKey ~= page.selectedProfession then
                        self.bg:SetVertexColor(0.16, 0.13, 0.09, 0.85)
                        for _, t in ipairs(self.edges or {}) do t:SetVertexColor(0.62, 0.50, 0.30, 1) end
                    end
                end)
                b:SetScript("OnLeave", function(self)
                    if self.profKey ~= page.selectedProfession then
                        self.bg:SetVertexColor(0.10, 0.08, 0.06, 0.75)
                        for _, t in ipairs(self.edges or {}) do t:SetVertexColor(0.45, 0.36, 0.22, 0.9) end
                    end
                end)
                page.profButtons[index] = b
            end
            return b
        end

        function page:SelectProfession(profKey)
            if self.selectedProfession == profKey then return end
            self.selectedProfession = profKey
            if self.scroll then self.scroll:SetVerticalScroll(0) end
            self:Render()
        end

        local function Clear()
            for i = 1, #page.cards do page.cards[i]:Hide() end
            for i = 1, #(page.subs or {}) do page.subs[i]:Hide() end
            page.cardIdx = 0
            page.subIdx = 0
            content:SetHeight(20)
        end

        function page:Render()
            Clear()
            panel:UpdatePoints()
            panel:UpdateProgress(self.kind)
            if not pending then
                self.status:SetText(L.noData)
                return
            end
            if pending.disabled then
                self.status:SetText(L.disabled)
                return
            end
            if not pending.done then
                if pending.expires > 0 and (GetTime and GetTime() or 0) > pending.expires then
                    pending = nil
                    panel:UpdatePoints()
                    panel:UpdateProgress(self.kind)
                    self.status:SetText(L.timeout)
                    return
                end
                self.status:SetText("...")
                return
            end
            self.status:SetText("")

            local keys = {}
            for _, k in ipairs(pending.profOrder or {}) do
                if pending.professions[k] then keys[#keys + 1] = k end
            end
            table.sort(keys, function(x, y)
                local ox = pending.professions[x].ordering or 0
                local oy = pending.professions[y].ordering or 0
                if ox ~= oy then return ox < oy end
                return x < y
            end)
            if #keys == 0 then
                self.status:SetText(L.noData)
                return
            end

            if not self.selectedProfession or not pending.professions[self.selectedProfession] then
                self.selectedProfession = keys[1]
            end

            for idx, k in ipairs(keys) do
                local prof = pending.professions[k]
                local b = EnsureProfButton(idx)
                local col = (idx - 1) % PROF_BTNS_PER_ROW
                local row = math.floor((idx - 1) / PROF_BTNS_PER_ROW)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", profBar, "TOPLEFT", col * (b:GetWidth() + 4), -row * (PROF_BTN_H + PROF_BTN_GAP))
                b.profKey = k
                b.label:SetText(prof.name)
                local hasCollectible = false
                for _, it in ipairs(prof.items or {}) do
                    if it.canCollect then hasCollectible = true; break end
                end
                b.dot:SetShown(hasCollectible)
                if k == self.selectedProfession then
                    b.bg:SetVertexColor(0.30, 0.22, 0.08, 0.95)
                    b.label:SetTextColor(1, 0.82, 0.2)
                    for _, t in ipairs(b.edges or {}) do t:SetVertexColor(1, 0.82, 0.2, 1) end
                else
                    b.bg:SetVertexColor(0.10, 0.08, 0.06, 0.75)
                    b.label:SetTextColor(0.78, 0.72, 0.62)
                    for _, t in ipairs(b.edges or {}) do t:SetVertexColor(0.45, 0.36, 0.22, 0.9) end
                end
                b:Show()
            end
            for idx = #keys + 1, #self.profButtons do
                self.profButtons[idx]:Hide()
            end

            local prof = pending.professions[self.selectedProfession]
            if prof.clearBonus and prof.clearBonus > 0 then
                self.status:SetText(string.format(L.professionClearBonus, prof.clearBonus) .. "  "
                    .. (prof.clearEarned and L.earnedMark or L.notEarnedMark))
                if prof.clearEarned then
                    self.status:SetTextColor(0.45, 1, 0.5)
                else
                    self.status:SetTextColor(0.68, 0.68, 0.72)
                end
            else
                self.status:SetText("")
            end
            local cur = 0
            local function countEarned(list)
                local done = 0
                for _, it in ipairs(list) do if it.earned then done = done + 1 end end
                return done
            end
            for _, kindInfo in ipairs({ { kind = 0, label = L.professionGather }, { kind = 1, label = L.professionCraft } }) do
                local list = {}
                for _, it in ipairs(prof.items or {}) do
                    if it.kind == kindInfo.kind then list[#list + 1] = it end
                end
                if #list > 0 then
                    local sub = EnsureSubHeader(self)
                    sub:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -cur)
                    sub.label:SetText(string.format("%s   %s", kindInfo.label,
                        string.format(L.professionProgress, countEarned(list), #list)))
                    cur = cur + SUBHEADER_H + 4
                    for idx, it in ipairs(list) do
                        local col = (idx - 1) % ITEM_CARDS_PER_ROW
                        local row = math.floor((idx - 1) / ITEM_CARDS_PER_ROW)
                        local card = EnsureItemCard(self)
                        card:SetPoint("TOPLEFT", content, "TOPLEFT",
                            col * (ITEM_CARD_W + ITEM_CARD_GAP), -(cur + row * (ITEM_CARD_H + ITEM_CARD_GAP)))
                        card.itemId = it.item
                        card.itemName = it.name
                        card.rewardPoints = prof.points or 1
                        card.earned = it.earned
                        card.canCollect = it.canCollect and not it.earned
                        local iconTex = ItemIconTexture(it.item)
                        if not iconTex and C_Item and C_Item.RequestLoadItemDataByID then
                            pcall(C_Item.RequestLoadItemDataByID, it.item)
                        end
                        card.icon:SetTexture(iconTex or "Interface\\Icons\\INV_Misc_QuestionMark")
                        card.icon:SetDesaturated(not it.earned and not card.canCollect)
                        card.icon:SetAlpha(it.earned and 1 or (card.canCollect and 1 or 0.8))
                        card.name:SetText(it.name)
                        card.points:SetText(string.format(L.pts, card.rewardPoints))
                        card.points:SetTextColor(1, 0.82, 0.2)
                        if it.earned then
                            card.status:SetText(L.earnedMark)
                            card.name:SetTextColor(1, 1, 1)
                            card.status:SetTextColor(0.42, 1, 0.48)
                            card.selected:Show()
                            card.dark:Hide()
                        elseif card.canCollect then
                            card.status:SetText(L.professionCollectible)
                            card.name:SetTextColor(1, 0.94, 0.75)
                            card.status:SetTextColor(0.85, 0.75, 0.45)
                            card.selected:Hide()
                            card.dark:Hide()
                        else
                            card.status:SetText(L.notEarnedMark)
                            card.name:SetTextColor(0.78, 0.72, 0.62)
                            card.status:SetTextColor(0.65, 0.60, 0.52)
                            card.selected:Hide()
                            card.dark:Show()
                        end
                    end
                    cur = cur + math.ceil(#list / ITEM_CARDS_PER_ROW) * (ITEM_CARD_H + ITEM_CARD_GAP) + 6
                end
            end
            content:SetHeight(math.max(cur + 4, 20))
            if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
        end

        return page
    end

    -- ----------------------------------------------------------------------------
    -- Bounty Hunter: wild rare / rare-elite creatures, grouped by continent x 10-level band.
    -- Cards use the same 3D model look as dungeon bosses, but models come from a small
    -- fixed pool so opening and scrolling 374+ cards never creates a PlayerModel per card.
    -- ----------------------------------------------------------------------------
    local BOUNTY_MODEL_POOL = 35
    local BOUNTY_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

    local function EnsureBountyPoolModel(page, idx)
        local model = page.modelPool[idx]
        if model then return model end
        local ok, m = pcall(CreateFrame, "PlayerModel", nil, page.content)
        if not ok or not m then return nil end
        m:SetSize(100, 100)
        ApplyFullBodyCamera(m)
        m:SetScript("OnModelLoaded", function(self)
            local card = self.ownerCard
            if card then card.modelReady = true end
            ApplyFullBodyCamera(self)
            if C_Timer and C_Timer.After then
                C_Timer.After(0.08, function()
                    if self.modelShown then ApplyFullBodyCamera(self) end
                end)
            end
            if self.modelShown and card and card.icon then
                card.icon:Hide()
            end
        end)
        m:Hide()
        page.modelPool[idx] = m
        return m
    end

    local function CreateBountyPage(key, caption, kind)
        local page = f:AddPage(key, caption)
        page.kind = kind
        page.modelPool = {}

        local progress = SafeFont(page, "GameFontNormalMed2", "GameFontNormal")
        progress:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -6)
        progress:SetWidth(200)
        progress:SetJustifyH("LEFT")
        progress:SetTextColor(1, 0.82, 0.2)
        page.progress = progress

        local status = SafeFont(page, "GameFontHighlightSmall2", "GameFontNormalSmall")
        status:SetPoint("TOPLEFT", page, "TOPLEFT", 214, -7)
        status:SetWidth(CONTENT_W - 222)
        status:SetJustifyH("LEFT")
        page.status = status

        local headerLine = StoreTex(page, "ARTWORK", "receiptLine")
        headerLine:SetHeight(3)
        headerLine:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -28)
        headerLine:SetPoint("TOPRIGHT", page, "TOPRIGHT", -36, -28)

        local scroll = CreateFrame("ScrollFrame", "CollectionPointsScroll_" .. key, page, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -34)
        scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -22, 0)
        local scrollBar = scroll.ScrollBar or (scroll:GetName() and _G[scroll:GetName() .. "ScrollBar"])
        if scrollBar then
            scrollBar:ClearAllPoints()
            scrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 0, -16)
            scrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 0, 16)
        end
        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(CONTENT_W, 20)
        scroll:SetScrollChild(content)
        page.scroll = scroll
        page.content = content
        page.cards = {}
        page.bars = {}
        page.cardIdx = 0
        page.barIdx = 0

        local function ScrollBy(delta)
            if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
            local max = scroll:GetVerticalScrollRange() or 0
            local v = (scroll:GetVerticalScroll() or 0) - delta * 72
            if v < 0 then v = 0 end
            if v > max then v = max end
            scroll:SetVerticalScroll(v)
        end
        page:EnableMouseWheel(true)
        page:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)
        local prevOnVerticalScroll = scroll:GetScript("OnVerticalScroll")
        scroll:SetScript("OnVerticalScroll", function(self, offset)
            if prevOnVerticalScroll then
                prevOnVerticalScroll(self, offset)
            elseif self.ScrollBar and self.ScrollBar.SetValue then
                self.ScrollBar:SetValue(offset)
            end
            page:UpdateModels()
        end)
        content:EnableMouseWheel(true)
        content:SetScript("OnMouseWheel", function(_, delta) ScrollBy(delta) end)

        function page:Clear()
            for i = 1, #self.cards do self.cards[i]:Hide() end
            for i = 1, #self.bars do self.bars[i]:Hide() end
            for i = 1, #self.modelPool do self.modelPool[i]:Hide() end
            self.cardIdx = 0
            self.barIdx = 0
            self.content:SetHeight(20)
        end

        function page:UpdateModels()
            if not self.scroll then return end
            local viewH = self.scroll:GetHeight() or 400
            local top = self.scroll:GetVerticalScroll() or 0
            local buf = 240
            local lo = top - buf
            local hi = top + viewH + buf
            local used = 0
            for i = 1, self.cardIdx do
                local card = self.cards[i]
                local ctop = card.topOffset or -1
                if ctop >= lo and (ctop + CARD_H) <= hi then
                    used = used + 1
                    if used <= BOUNTY_MODEL_POOL then
                        local model = EnsureBountyPoolModel(self, used)
                        if model then
                            local key = (card.displayId and card.displayId > 0)
                                and ("D" .. card.displayId) or ("C" .. card.entry)
                            model.ownerCard = card
                            if model.lastKey ~= key then
                                model.lastKey = key
                                card.modelReady = false
                                local okDisplay = false
                                if card.displayId and card.displayId > 0 and model.SetDisplayInfo then
                                    okDisplay = pcall(model.SetDisplayInfo, model, card.displayId)
                                end
                                if not okDisplay then
                                    pcall(model.SetCreature, model, card.entry)
                                end
                                ApplyFullBodyCamera(model)
                                if C_Timer and C_Timer.After then
                                    for _, delay in ipairs({ 0.3, 1.0, 2.0 }) do
                                        C_Timer.After(delay, function()
                                            if model.lastKey ~= key or not model.modelShown or card.modelReady then return end
                                            local okRetry = false
                                            if card.displayId and card.displayId > 0 and model.SetDisplayInfo then
                                                okRetry = pcall(model.SetDisplayInfo, model, card.displayId)
                                            end
                                            if not okRetry then
                                                pcall(model.SetCreature, model, card.entry)
                                            end
                                            ApplyFullBodyCamera(model)
                                            pcall(model.SetAlpha, model, card.earned and 1 or 0.45)
                                        end)
                                    end
                                end
                            end
                            pcall(model.SetAlpha, model, card.earned and 1 or 0.45)
                            model:SetPoint("CENTER", self.content, "TOPLEFT",
                                (card.poolX or 0) + CARD_W / 2, -((card.poolY or 0) + 58))
                            model.modelShown = true
                            model:Show()
                            if card.modelReady then
                                card.icon:Hide()
                            else
                                card.icon:Show()
                            end
                        end
                    end
                end
            end
            for idx = used + 1, #self.modelPool do
                local m = self.modelPool[idx]
                if m.modelShown then
                    m.modelShown = false
                    m:Hide()
                end
            end
        end

        function page:Render()
            self:Clear()
            local now = GetTime and GetTime() or 0
            if not pending then
                panel:UpdatePoints()
                panel:UpdateProgress(self.kind)
                self.status:SetText(L.noData)
                return
            end
            panel:UpdatePoints()
            panel:UpdateProgress(self.kind)
            if pending.disabled then
                self.status:SetText(L.disabled)
                return
            end
            if not pending.done then
                if pending.expires > 0 and now > pending.expires then
                    pending = nil
                    panel:UpdatePoints()
                    panel:UpdateProgress(self.kind)
                    self.status:SetText(L.timeout)
                    return
                end
                self.status:SetText("...")
                return
            end
            self.status:SetText("")

            local groupByKey, groups = {}, {}
            if pending.rares then
                for _, entry in ipairs(pending.rareOrder or {}) do
                    local r = pending.rares[entry]
                    if r then
                        local band = math.floor(math.max(0, r.minLevel or 1) / 10)
                        local gkey = (r.mapId or 0) .. ":" .. band
                        local grp = groupByKey[gkey]
                        if not grp then
                            grp = { mapId = r.mapId or 0, mapName = r.mapName or "", band = band, items = {}, done = 0 }
                            groupByKey[gkey] = grp
                            groups[#groups + 1] = grp
                        end
                        grp.items[#grp.items + 1] = r
                        if r.earned then grp.done = grp.done + 1 end
                    end
                end
            end
            table.sort(groups, function(x, y)
                if x.mapId ~= y.mapId then return x.mapId < y.mapId end
                return x.band < y.band
            end)

            local cur = 0
            for _, grp in ipairs(groups) do
                table.sort(grp.items, function(x, y)
                    if x.minLevel ~= y.minLevel then return x.minLevel < y.minLevel end
                    return x.name < y.name
                end)
                local bar = EnsureBar(self)
                bar:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -cur)
                bar.name:SetText(grp.band >= 6
                    and string.format("%s · 60+级", grp.mapName)
                    or string.format("%s · %d-%d级", grp.mapName, grp.band * 10, grp.band * 10 + 9))
                bar.name:SetTextColor(0.92, 0.80, 0.48)
                bar.right:SetText(string.format("%d/%d", grp.done, #grp.items))
                bar.right:SetTextColor(0.68, 0.68, 0.72)
                cur = cur + HEADER_H + 6

                for idx, r in ipairs(grp.items) do
                    local col = (idx - 1) % CARDS_PER_ROW
                    local row = math.floor((idx - 1) / CARDS_PER_ROW)
                    local px = col * (CARD_W + CARD_GAP)
                    local py = cur + row * (CARD_H + CARD_GAP)
                    local card = EnsureCard(self)
                    card.topOffset = py
                    card.poolX = px
                    card.poolY = py
                    card:SetPoint("TOPLEFT", self.content, "TOPLEFT", px, -py)
                    card.entry = r.entry
                    card.displayId = r.displayId or 0
                    card.earned = r.earned
                    card.iconTex = BOUNTY_ICON
                    card.icon:SetTexture(BOUNTY_ICON)
                    card.icon:SetDesaturated(not r.earned)
                    card.icon:Show()
                    card.modelReady = false
                    card.selected:SetShown(r.earned)
                    card.dark:SetShown(not r.earned)
                    local lv = (r.maxLevel and r.maxLevel > r.minLevel)
                        and string.format(L.bountyLevelRange, r.minLevel, r.maxLevel)
                        or string.format(L.storyLevel, r.minLevel)
                    local tag = (r.classification == 2) and (" " .. L.bountyRareElite) or ""
                    card.name:SetText(r.name .. tag)
                    card.points:SetText(lv .. "  " .. string.format(L.pts, r.points))
                    card.points:SetTextColor(1, 0.82, 0.2)
                    card.status:SetText(r.earned and L.earnedMark or L.notEarnedMark)
                    if r.earned then
                        card.name:SetTextColor(1, 1, 1)
                        card.status:SetTextColor(0.42, 1, 0.48)
                    else
                        card.name:SetTextColor(0.78, 0.72, 0.62)
                        card.status:SetTextColor(0.65, 0.60, 0.52)
                    end
                end
                local rows = math.ceil(#grp.items / CARDS_PER_ROW)
                cur = cur + rows * (CARD_H + CARD_GAP) + 6
            end
            self.content:SetHeight(math.max(cur + 4, 20))
            if self.scroll.UpdateScrollChildRect then self.scroll:UpdateScrollChildRect() end
            self:UpdateModels()
        end

        return page
    end

    -- progress for the given kind: killed / total bosses (raids follow the current reset period)
    function f:UpdateProgress(kind)
        if kind == 5 then
            local done, total = 0, 0
            if pending and pending.done and pending.rares then
                for _, entry in ipairs(pending.rareOrder or {}) do
                    local r = pending.rares[entry]
                    if r then
                        total = total + 1
                        if r.earned then done = done + 1 end
                    end
                end
            end
            for _, t in ipairs(self.tabs) do
                if t.page.kind == kind and t.page.progress then
                    t.page.progress:SetText(string.format(L.progress, done, total))
                end
            end
            return
        end
        if kind == 4 then
            local done, total = 0, 0
            if pending and pending.done and pending.professions then
                for _, key in ipairs(pending.profOrder or {}) do
                    local prof = pending.professions[key]
                    if prof then
                        for _, it in ipairs(prof.items or {}) do
                            total = total + 1
                            if it.earned then done = done + 1 end
                        end
                    end
                end
            end
            for _, t in ipairs(self.tabs) do
                if t.page.kind == kind and t.page.progress then
                    t.page.progress:SetText(string.format(L.professionProgress, done, total))
                end
            end
            return
        end
        if kind == 3 then
            local done, total = 0, 0
            if pending and pending.done and pending.storyOrder then
                for _, key in ipairs(pending.storyOrder) do
                    local node = pending.stories[key]
                    if node then
                        total = total + 1
                        if node.status == 2 then done = done + 1 end
                    end
                end
            end
            for _, t in ipairs(self.tabs) do
                if t.page.kind == kind and t.page.progress then
                    t.page.progress:SetText(string.format(L.storyProgress, done, total))
                end
            end
            return
        end
        local done, total = 0, 0
        if pending and pending.done then
            if kind == 2 then
                for _, node in pairs(pending.taxiNodes or {}) do
                    total = total + 1
                    if node.earned then done = done + 1 end
                end
            else
            for _, key in ipairs(pending.order) do
                local inst = pending.instances[key]
                if inst and inst.kind == kind then
                    for _, b in ipairs(inst.bosses) do
                        total = total + 1
                        if b.earned then done = done + 1 end
                    end
                end
            end
            end
        end
        for _, t in ipairs(self.tabs) do
            if t.page.kind == kind and t.page.progress then
                t.page.progress:SetText(string.format(kind == 2 and L.taxiProgress or L.progress, done, total))
            end
        end
    end

    f.taxiPage = CreateTaxiPage("flightpoint", L.tabFlightPoint, 2)
    f.storyPage = CreateStoryPage("classicstory", L.tabClassicStory, 3)
    f.dungeonPage = CreateBossPage("dungeonboss", L.tabDungeonBoss, 0)
    f.raidPage = CreateBossPage("raidboss", L.tabRaidBoss, 1)
    f.professionPage = CreateProfessionPage("profession", L.tabProfession)
    f.bountyPage = CreateBountyPage("bountyhunter", L.tabBounty, 5)

    f:SetScript("OnShow", function(self)
        self:SelectTab(self.activeTab or "flightpoint")
        if not pending or pending.done or (pending.expires > 0 and (GetTime and GetTime() or 0) > pending.expires) then
            SendQuery()
        else
            self:RenderActive()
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
            if panel and panel:IsShown() then panel:RenderActive() end
        end
    end)

    panel = f
    return f
end

-- ----------------------------------------------------------------------------
-- Minimap button: a round icon on the minimap ring like LibDBIcon / BigFoot's own icon.
-- It is parented to UIParent (not Minimap) on purpose: BigFoot's MBB ("大脚" button bag) scans the
-- children of Minimap and would otherwise collect this button into its panel.
-- Default position: bottom-left (south-west). Click toggles the panel, drag moves it around the ring.
-- ----------------------------------------------------------------------------
local minimapButton = nil
local MINIMAP_BUTTON_SIZE = 31
local MINIMAP_BUTTON_RADIUS = 5       -- same radius LibDBIcon uses, so it lines up with BigFoot's icon
local MINIMAP_BUTTON_ICON = "Interface\\Icons\\INV_Misc_Coin_02"
local MINIMAP_BUTTON_DEFAULT_POS = 225   -- degrees, 0 = east, counter-clockwise; 225 = south-west

local MINIMAP_SHAPES = {
    ["ROUND"] = { true, true, true, true },
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function TogglePanel()
    local ok, f = pcall(EnsurePanel)
    if not ok then
        Out("panel error: " .. tostring(f))
        return
    end
    if f:IsShown() then f:Hide() else f:Show() end
end

local function GetMinimapButtonPos()
    return CollectionPointsDB and CollectionPointsDB.minimapPos or MINIMAP_BUTTON_DEFAULT_POS
end

local function UpdateMinimapButtonPosition(button, position)
    local angle = math.rad(position or MINIMAP_BUTTON_DEFAULT_POS)
    local x, y, q = math.cos(angle), math.sin(angle), 1
    if x < 0 then q = q + 1 end
    if y > 0 then q = q + 2 end
    local shape = (GetMinimapShape and GetMinimapShape()) or "ROUND"
    local quad = MINIMAP_SHAPES[shape] or MINIMAP_SHAPES["ROUND"]
    local w = (Minimap:GetWidth() / 2) + MINIMAP_BUTTON_RADIUS
    local h = (Minimap:GetHeight() / 2) + MINIMAP_BUTTON_RADIUS
    if quad[q] then
        x, y = x * w, y * h
    else
        local diagW, diagH = math.sqrt(2 * w * w) - 10, math.sqrt(2 * h * h) - 10
        x = math.max(-w, math.min(x * diagW, w))
        y = math.max(-h, math.min(y * diagH, h))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function EnsureMinimapButton()
    if minimapButton then return minimapButton end
    if not Minimap then return nil end

    -- parent is UIParent so BigFoot's MBB button bag (which scans Minimap's children) leaves it alone
    local btn = CreateFrame("Button", "CollectionPointsMinimapButton", UIParent)
    btn:SetSize(MINIMAP_BUTTON_SIZE, MINIMAP_BUTTON_SIZE)
    btn:SetFrameStrata("MEDIUM")
    local mmLevel = Minimap:GetFrameLevel() or 0
    btn:SetFrameLevel(math.max(mmLevel, (UIParent:GetFrameLevel() or 0)) + 8)
    btn:SetClampedToScreen(true)

    -- round border, dark background and icon placement copied from LibDBIcon-1.0 (BigFoot's icon look)
    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", 0, 0)
    btn.border = border

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    btn.bg = bg

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MINIMAP_BUTTON_ICON)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.icon = icon

    btn:SetMovable(true)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    local function DragUpdate()
        local mx, my = Minimap:GetCenter()
        local px, py = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        px, py = px / scale, py / scale
        local pos = math.deg(math.atan2(py - my, px - mx)) % 360
        CollectionPointsDB = CollectionPointsDB or {}
        CollectionPointsDB.minimapPos = pos
        UpdateMinimapButtonPosition(btn, pos)
    end
    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", DragUpdate)
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        UpdateMinimapButtonPosition(self, GetMinimapButtonPos())
    end)
    btn:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            TogglePanel()
        end
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(L.minimapTip, 1, 0.82, 0.2)
        GameTooltip:AddLine(L.minimapHint, 1, 1, 1)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    UpdateMinimapButtonPosition(btn, GetMinimapButtonPos())
    minimapButton = btn
    return btn
end

-- test /cpscp <degrees>: move the minimap button, /cpscp reset: back to the south-west default
SLASH_COLLECTIONPOINTSCP1 = "/cpscp"
SlashCmdList["COLLECTIONPOINTSCP"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    local btn = EnsureMinimapButton()
    if not btn then return end
    if msg == "reset" then
        CollectionPointsDB = CollectionPointsDB or {}
        CollectionPointsDB.minimapPos = MINIMAP_BUTTON_DEFAULT_POS
    else
        local v = tonumber(msg)
        if not v then
            print("CollectionPoints: /cpscp <0-359> or /cpscp reset")
            return
        end
        CollectionPointsDB = CollectionPointsDB or {}
        CollectionPointsDB.minimapPos = v % 360
    end
    UpdateMinimapButtonPosition(btn, GetMinimapButtonPos())
end

SLASH_COLLECTIONPOINTS1 = "/cps"
SLASH_COLLECTIONPOINTS2 = "/collectionpoints"
SlashCmdList["COLLECTIONPOINTS"] = function(msg)
    TogglePanel()
end

-- create the button when the add-on loads (Minimap must exist; it does by PLAYER_LOGIN)
if Minimap then
    EnsureMinimapButton()
else
    local init = CreateFrame("Frame")
    init:RegisterEvent("PLAYER_LOGIN")
    init:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_LOGIN")
        EnsureMinimapButton()
    end)
end
