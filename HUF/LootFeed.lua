-- HUF: Loot Feed and Faster Looting (General > Loot Feed).
-- Loot Feed: a short stack of rows for what you gain (items, money,
-- reputation, currencies, skill ups). Each row fades out after a few seconds;
-- the same thing again adds to its row instead of opening another. The game's
-- own chat lines are read with its localized format strings, so every client
-- language works.
-- Faster Looting: every slot is taken the moment the loot window opens;
-- Shift held while looting shows the normal window.

local _, ns = ...
local UI = ns.UI

local LF = {}
ns.LootFeed = LF

local FADE_IN, FADE_OUT = 0.2, 0.6
local MONEY_ICON = "Interface\\Icons\\INV_Misc_Coin_02"
local REP_ICON = "Interface\\Icons\\INV_Misc_Note_02"
local SKILL_ICON = "Interface\\Icons\\INV_Misc_Book_08"
local CURRENCY_ICON = "Interface\\Icons\\INV_Misc_Token_ArgentDawn"
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- accent colours of rows without an item quality
local COLORS = {
    money = { 1.00, 0.82, 0.00 },
    rep = { 0.30, 0.85, 0.30 },
    skill = { 0.35, 0.65, 1.00 },
    currency = { 1.00, 1.00, 1.00 },
}

local function Cfg() return ns.db.lootFeed end

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo

local function QualityColor(q)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function Money(copper)
    if ns.Bags and ns.Bags.Money then return ns.Bags.Money(copper) end
    return GetCoinTextureString and GetCoinTextureString(copper) or tostring(copper)
end

-- Auctionator's price of its last scan (nil: not installed, never seen)
local function AuctionPrice(link)
    local api = type(Auctionator) == "table" and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemLink) then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemLink, "HUF", link)
    if ok and type(price) == "number" and price > 0 then return price end
end
LF.HasAuctionator = function()
    return type(Auctionator) == "table" and Auctionator.API and Auctionator.API.v1 and true or false
end

---------------------------------------------------------------------------
-- Chat line matching: a Blizzard format string as a Lua pattern
---------------------------------------------------------------------------
local compiled = {}
local function Compile(fmt, anchored)
    local parts, i, first = {}, 1, nil
    while true do
        local s, e, pos, kind = fmt:find("%%(%d?)%$?([sd])", i)
        parts[#parts + 1] = (fmt:sub(i, s and s - 1):gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0"))
        if not s then break end
        first = first or tonumber(pos)
        parts[#parts + 1] = kind == "d" and "(%d+)" or "(.-)"
        i = e + 1
    end
    local p = table.concat(parts)
    return { pat = anchored and ("^" .. p .. "$") or p, swap = first == 2 }
end
local function Match(key, text, loose)
    local c = compiled[key]
    if c == nil then
        local fmt = _G[key]
        c = type(fmt) == "string" and fmt ~= "" and Compile(fmt, not loose) or false
        compiled[key] = c
    end
    if not c then return end
    local a, b = text:match(c.pat)
    if c.swap then return b, a end
    return a, b
end

---------------------------------------------------------------------------
-- The feed frame and its rows
---------------------------------------------------------------------------
local anchor
local active, pool = {}, {}

local function Accent(r, g, b)
    local c = Cfg()
    if c.accentQuality then return r, g, b end
    local a = c.accentColor or { r = 1, g = 1, b = 1 }
    return a.r, a.g, a.b
end

local function StyleRow(row)
    local c = Cfg()
    local w, h = c.width, c.height
    row:SetSize(w, h)
    row.bg:SetColorTexture(0.05, 0.05, 0.06, c.bgAlpha or 0.6)
    local size, pos = math.max(1, c.accentSize or 3), c.accentPos or "LEFT"
    local bar = row.bar
    bar:ClearAllPoints()
    local padL, padR = 0, 0
    if pos == "RIGHT" then
        bar:SetPoint("TOPRIGHT") bar:SetPoint("BOTTOMRIGHT") bar:SetWidth(size)
        padR = size
    elseif pos == "TOP" then
        bar:SetPoint("TOPLEFT") bar:SetPoint("TOPRIGHT") bar:SetHeight(size)
    elseif pos == "BOTTOM" then
        bar:SetPoint("BOTTOMLEFT") bar:SetPoint("BOTTOMRIGHT") bar:SetHeight(size)
    else
        bar:SetPoint("TOPLEFT") bar:SetPoint("BOTTOMLEFT") bar:SetWidth(size)
        padL = size
    end
    local isz = math.max(8, h - 8)
    row.icon:SetSize(isz, isz)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT", padL + 4, 0)
    ns.ApplyFont(row.text, c.font, c.fontSize, c.outline)
    ns.ApplyFont(row.value, c.font, math.max(6, c.fontSize - 1), c.outline)
    ns.ApplyFont(row.text2, c.font, c.fontSize, c.outline)
    ns.ApplyFont(row.value2, c.font, math.max(6, c.fontSize - 1), c.outline)
    row.value:ClearAllPoints()
    row.text:ClearAllPoints()
    row.value2:ClearAllPoints()
    row.text2:ClearAllPoints()
    if row.two then
        -- items: two lines - recipient | price of one, name x count | total
        row.text:SetPoint("BOTTOMLEFT", row.icon, "RIGHT", 6, 1)
        row.value:SetPoint("BOTTOMRIGHT", row, "RIGHT", -(padR + 6), 1)
        row.text2:SetPoint("TOPLEFT", row.icon, "RIGHT", 6, -1)
        row.value2:SetPoint("TOPRIGHT", row, "RIGHT", -(padR + 6), -1)
        row.text:SetPoint("RIGHT", row.value, "LEFT", -6, 0)
        row.text2:SetPoint("RIGHT", row.value2, "LEFT", -6, 0)
        row.text2:Show() row.value2:Show()
    else
        row.value:SetPoint("RIGHT", -(padR + 6), 0)
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetPoint("RIGHT", row.value, "LEFT", -6, 0)
        row.text2:Hide() row.value2:Hide()
    end
    local r, g, b = Accent(row.r or 1, row.g or 1, row.b or 1)
    bar:SetColorTexture(r, g, b, 1)
    -- option qualityBorder: OFF | ICON | ROW, in the quality colour (money gold, ...)
    local mode, t = c.qualityBorder or "OFF", math.max(0.1, tonumber(c.qualityBorderSize) or 1)
    -- the game draws nothing under about half a screen pixel: thinner than
    -- one pixel becomes one pixel, fainter by as much
    local px = 1
    if PixelUtil and PixelUtil.GetPixelToUIUnitFactor then
        local ok, f = pcall(PixelUtil.GetPixelToUIUnitFactor)
        local s = row:GetEffectiveScale()
        if ok and f and s and s > 0 then px = f / s end
    end
    local alpha = 1
    if t < px then alpha, t = t / px, px end
    local e = row.edges
    for _, tex in ipairs(e) do tex:ClearAllPoints() tex:SetShown(mode ~= "OFF") end
    if mode ~= "OFF" then
        local target = mode == "ICON" and row.icon or row
        local o = mode == "ICON" and t or 0       -- the icon's border sits outside it, the row's inside
        e[1]:SetPoint("TOPLEFT", target, "TOPLEFT", -o, o) e[1]:SetPoint("TOPRIGHT", target, "TOPRIGHT", o, o) e[1]:SetHeight(t)
        e[2]:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT", -o, -o) e[2]:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", o, -o) e[2]:SetHeight(t)
        e[3]:SetPoint("TOPLEFT", e[1], "BOTTOMLEFT") e[3]:SetPoint("BOTTOMLEFT", e[2], "TOPLEFT") e[3]:SetWidth(t)
        e[4]:SetPoint("TOPRIGHT", e[1], "BOTTOMRIGHT") e[4]:SetPoint("BOTTOMRIGHT", e[2], "TOPRIGHT") e[4]:SetWidth(t)
        local qr, qg, qb = row.r or 1, row.g or 1, row.b or 1
        for _, tex in ipairs(e) do tex:SetColorTexture(qr, qg, qb, alpha) end
    end
end

local function NewRow()
    local row = table.remove(pool)
    if row then return row end
    row = CreateFrame("Frame", nil, anchor)
    row:EnableMouse(false)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.edges = {}
    for k = 1, 4 do
        row.edges[k] = row:CreateTexture(nil, "OVERLAY", nil, 7)
        row.edges[k]:Hide()
    end
    row.text = row:CreateFontString(nil, "OVERLAY")
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.value = row:CreateFontString(nil, "OVERLAY")
    row.value:SetJustifyH("RIGHT")
    row.value:SetSpacing(1)
    row.text2 = row:CreateFontString(nil, "OVERLAY")
    row.text2:SetJustifyH("LEFT")
    row.text2:SetWordWrap(false)
    row.value2 = row:CreateFontString(nil, "OVERLAY")
    row.value2:SetJustifyH("RIGHT")
    -- option tooltips; items / currencies (data.link): their tooltip on hover; a click pins
    -- it (as a chat link click does), shift-click links it in chat,
    -- ctrl-click the dressing room; a row under the mouse doesn't fade
    row:SetScript("OnEnter", function(self)
        local link = self.data and self.data.link
        if not link then return end
        self.hover = true
        self:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        pcall(GameTooltip.SetHyperlink, GameTooltip, link)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
        self.hover = nil
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    row:SetScript("OnMouseUp", function(self, button)
        local link = self.data and self.data.link
        if not link then return end
        local full = link
        if link:find("^item:") and GetItemInfo then
            local _, l = GetItemInfo(link)
            full = l or full
        elseif link:find("^currency:") and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyLink then
            local ok, l = pcall(C_CurrencyInfo.GetCurrencyLink, tonumber(link:match("%d+")), 1)
            full = ok and l or full
        end
        local handled = false
        if IsModifiedClick() and HandleModifiedItemClick then
            local ok, r = pcall(HandleModifiedItemClick, full)
            handled = ok and r
        end
        if not handled and SetItemRef then
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            pcall(SetItemRef, link, full, button or "LeftButton")
        end
    end)
    return row
end

local function Layout()
    local c = Cfg()
    local gap = c.spacing or 2
    for i, row in ipairs(active) do
        row:ClearAllPoints()
        local off = (i - 1) * (c.height + gap)
        if c.grow == "DOWN" then
            row:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -off)
        else
            row:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 0, off)
        end
    end
end

local function Release(i)
    local row = table.remove(active, i)
    row:Hide()
    if row.hover and GameTooltip:IsOwned(row) then GameTooltip:Hide() end
    row.key, row.data, row.hover = nil, nil, nil
    row:EnableMouse(false)
    pool[#pool + 1] = row
end

local function Draw(row)
    local d = row.data
    row.icon:SetTexture(d.icon or UNKNOWN_ICON)
    if d.two then
        local n = d.count or 1
        -- option splitPrices, both prices known: line 1 recipient | vendor price of what
        -- was looted; line 2 name x looted | Auctionator's price of it
        if Cfg().splitPrices and d.vendor and d.ah then
            local v, a = d.vendor(), d.ah()
            if v and a then
                row.text:SetText(d.who or "")
                row.value:SetText(Money(v * n))
                -- how many you now have, when more than was looted (your own loot)
                local have = d.total and d.total(n) or n
                local totalText = (have > n) and (" |cffaaaaaa(Total %d)|r"):format(have) or ""
                row.text2:SetText(d.text .. " |cffffffffx" .. n .. "|r" .. totalText)
                row.value2:SetText("|cff9d9d9dAH|r " .. Money(a * n))
                return
            end
        end
        -- line 1: recipient | price of one; line 2: name x looted | Total (in your bags): price of all
        local each = d.price and d.price()
        local total = d.total and d.total(n) or n
        row.text:SetText(d.who or "")
        row.value:SetText(each and Money(each) or "")
        row.text2:SetText(d.text .. " |cffffffffx" .. n .. "|r")
        row.value2:SetText(each and ("|cffaaaaaaTotal (%d):|r %s"):format(total, Money(each * total)) or "")
        return
    end
    row.value2:SetText("") row.text2:SetText("")
    local text = d.text
    if (d.count or 1) > 1 then text = d.count .. "x " .. text end
    row.text:SetText(text)
    row.value:SetText(d.value and d.value(d.count or 1) or "")
end

local browsing, browse, lastOver = false, 0, 0
local EndBrowse      -- below (history)
local function OnUpdate()
    local now, removed = GetTime(), false
    -- history: back to the live feed 2 s after the mouse left the feed
    if browsing then
        if anchor:IsMouseOver() then lastOver = now
        elseif now - lastOver > 2 then EndBrowse() return end
    end
    for i = #active, 1, -1 do
        local row = active[i]
        -- hovered, or an example row while frames are unlocked: it stays
        if row.hover or (ns.unlocked and row.key and row.key:find("^sample:")) then
            row.expire = math.max(row.expire, now + 1)
        end
        local left = row.expire - now
        if row.hover or (ns.unlocked and row.key and row.key:find("^sample:")) then
            row:SetAlpha(1)
        elseif left <= 0 then
            local a = 1 + left / FADE_OUT
            if a <= 0 then Release(i) removed = true else row:SetAlpha(a) end
        else
            row:SetAlpha(math.min(1, (now - row.born) / FADE_IN))
        end
    end
    if #active == 0 then anchor:SetScript("OnUpdate", nil) elseif removed then Layout() end
end

-- a gain: key groups repeats, data = { icon, text, r, g, b, count, value(count) }
-- History (option history): the last HISTORY gains, newest last. An entry is the row's own
-- data table, so a merge (more of the same) shows in the history too.
local HISTORY = 100
local history = {}
local function Remember(key, data)
    if key:find("^sample:") then return end
    for i = #history, 1, -1 do
        if history[i].data == data then table.remove(history, i) break end
    end
    history[#history + 1] = { key = key, data = data }
    if #history > HISTORY then table.remove(history, 1) end
end

local function Push(key, data)
    local c = Cfg()
    if not (c.enabled and anchor) then return end
    if browsing then EndBrowse() end      -- new loot: the live feed again
    local now = GetTime()
    for i, row in ipairs(active) do
        if row.key == key then
            Remember(key, row.data)
            row.data.count = (row.data.count or 1) + (data.count or 1)
            table.remove(active, i)
            table.insert(active, 1, row)
            row.expire = now + c.duration
            row:SetAlpha(1)
            Draw(row)
            Layout()
            return
        end
    end
    while #active >= math.max(1, c.maxRows) do Release(#active) end
    Remember(key, data)
    local row = NewRow()
    row.key, row.data = key, data
    row:EnableMouse(data.link and Cfg().tooltips and true or false)
    row.r, row.g, row.b = data.r, data.g, data.b
    row.two = data.two
    StyleRow(row)
    Draw(row)
    row.born, row.expire = now, now + c.duration
    row:SetAlpha(0)
    row:Show()
    table.insert(active, 1, row)
    Layout()
    anchor:SetScript("OnUpdate", OnUpdate)
end

-- the history view: maxRows gains, `browse` back from the newest, kept (no fading)
local hint
local function ShowHistory()
    local c = Cfg()
    for i = #active, 1, -1 do Release(i) end
    local n = math.max(1, c.maxRows)
    local newest = #history - browse
    for k = 0, n - 1 do
        local h = history[newest - k]
        if not h then break end
        local row = NewRow()
        row.key, row.data = h.key, h.data
        row:EnableMouse(h.data.link and c.tooltips and true or false)
        row.r, row.g, row.b = h.data.r, h.data.g, h.data.b
        row.two = h.data.two
        StyleRow(row)
        Draw(row)
        row.born, row.expire = 0, math.huge
        row:SetAlpha(1)
        row:Show()
        active[#active + 1] = row
    end
    Layout()
    if not hint then
        hint = anchor:CreateFontString(nil, "OVERLAY")
        hint:SetTextColor(0.65, 0.65, 0.65)
    end
    ns.ApplyFont(hint, c.font, 10, c.outline)
    hint:ClearAllPoints()
    if c.grow == "DOWN" then hint:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    else hint:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 2) end
    local first = math.max(1, newest - n + 1)
    hint:SetText(("History %d-%d of %d%s"):format(#history - newest + 1, #history - first + 1, #history,
        browse > 0 and "  |cff808080scroll down for the newest|r" or ""))
    hint:Show()
    anchor:SetScript("OnUpdate", OnUpdate)
end
EndBrowse = function()
    browsing, browse = false, 0
    for i = #active, 1, -1 do Release(i) end
    if hint then hint:Hide() end
end
-- the wheel either way over the idle feed: the latest gains; then up = older, down = newer
-- (down at the newest: the live feed again)
local function OnWheel(_, delta)
    local n = math.max(1, Cfg().maxRows)
    if not browsing then
        if #history == 0 then return end
        browsing, browse = true, 0
        lastOver = GetTime()
        ShowHistory()
    elseif delta > 0 then
        browse = math.min(browse + 1, math.max(0, #history - n))
        lastOver = GetTime()
        ShowHistory()
    else
        if browse > 0 then browse = browse - 1 lastOver = GetTime() ShowHistory() else EndBrowse() end
    end
end

---------------------------------------------------------------------------
-- Valuable loot alert (options alertAH / alertVendor): an item whose looted count is worth at
-- least alertAHMin gold at the auction house (Auctionator's price) or alertVendorMin gold at a
-- vendor also shows as a row of its own - at the top of the screen, under the raid warnings or
-- where it was moved (alertWhere RAID | TOP | CUSTOM) - with a border (alertBorder: QUALITY, the default, | COLOR in
-- alertColor | OFF) of alertBorderSize px.
---------------------------------------------------------------------------
local ALERT_ROWS, ALERT_EXTRA = 3, 3   -- rows at once, s longer than the feed's
local function AlertEdge() return math.max(1, tonumber(Cfg().alertBorderSize) or 2) end
local alert
local alertActive = {}

function LF.AlertFrame() return alert end

function LF.PlaceAlert()
    if not alert then return end
    local c = Cfg()
    alert:ClearAllPoints()
    local where = c.alertWhere or "RAID"
    if where == "RAID" and RaidWarningFrame then
        alert:SetPoint("TOP", RaidWarningFrame, "BOTTOM", 0, -4)
    elseif where == "CUSTOM" and c.alertPoint then
        local p = c.alertPoint
        alert:SetPoint(p[1], UIParent, p[2], p[3] or 0, p[4] or 0)
    else
        alert:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
    alert:SetSize(c.width, ALERT_ROWS * c.height + (ALERT_ROWS - 1) * (c.spacing or 2))
end

local function AlertLayout()
    local c = Cfg()
    -- room for the border (and the glow) between two alerts
    local pad = AlertEdge()
    if (c.alertStyle or "LINE") ~= "LINE" then pad = math.max(pad, tonumber(c.alertGlowSize) or 10) end
    for i, row in ipairs(alertActive) do
        row:ClearAllPoints()
        row:SetPoint("TOP", alert, "TOP", 0, -(i - 1) * (c.height + (c.spacing or 2) + 2 * pad))
    end
end

local function AlertRelease(i)
    local row = table.remove(alertActive, i)
    row:Hide()
    if row.alertFx then row.alertFx.pulse:Stop() row.alertFx:Hide() end   -- (the row goes back to the feed)
    if row.hover and GameTooltip:IsOwned(row) then GameTooltip:Hide() end
    row.key, row.data, row.hover = nil, nil, nil
    row:EnableMouse(false)
    row:SetParent(anchor)
    pool[#pool + 1] = row
end

local function AlertUpdate()
    local now = GetTime()
    for i = #alertActive, 1, -1 do
        local row = alertActive[i]
        if row.hover then row.expire = math.max(row.expire, now + 1) end
        local left = row.expire - now
        if row.hover then
            row:SetAlpha(1)
        elseif left <= 0 then
            local a = 1 + left / FADE_OUT
            if a <= 0 then AlertRelease(i) AlertLayout() else row:SetAlpha(a) end
        else
            row:SetAlpha(math.min(1, (now - row.born) / FADE_IN))
        end
    end
    if #alertActive == 0 then alert:SetScript("OnUpdate", nil) end
end

-- the alert's border effects, on a frame of their own over the row (so they pulse together):
-- a line (alertBorderSize px) and / or a soft glow fading outward (alertGlowSize px),
-- alertStyle LINE | GLOW | BOTH, pulsing with alertPulse
local WHITE = "Interface\\Buttons\\WHITE8X8"

local function Gradient(tex, orient, r, g, b, a1, a2)
    tex:SetTexture(WHITE)
    tex:SetBlendMode("ADD")
    if CreateColor and tex.SetGradient then
        local ok = pcall(tex.SetGradient, tex, orient, CreateColor(r, g, b, a1), CreateColor(r, g, b, a2))
        if ok then return end
    end
    if tex.SetGradientAlpha then pcall(tex.SetGradientAlpha, tex, orient, r, g, b, a1, r, g, b, a2) return end
    tex:SetVertexColor(r, g, b, (a1 + a2) / 2)
end

local function AlertFx(row)
    local fx = row.alertFx
    if fx then return fx end
    fx = CreateFrame("Frame", nil, row)
    fx:SetAllPoints(row)
    fx:SetFrameLevel(row:GetFrameLevel() + 2)
    fx.line, fx.glow = {}, {}
    for k = 1, 4 do
        fx.line[k] = fx:CreateTexture(nil, "OVERLAY", nil, 7)
        fx.glow[k] = fx:CreateTexture(nil, "BACKGROUND")
    end
    local ag = fx:CreateAnimationGroup()
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1) a:SetToAlpha(0.25)
    a:SetDuration(0.55)
    if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
    ag:SetLooping("BOUNCE")
    fx.pulse = ag
    row.alertFx = fx
    return fx
end

local function AlertBorder(row)
    local c = Cfg()
    local mode = c.alertBorder or "QUALITY"
    for _, tex in ipairs(row.edges) do tex:Hide() end      -- (the feed's quality border: not on an alert)
    local fx = AlertFx(row)
    if mode == "OFF" then fx.pulse:Stop() fx:Hide() return end
    local r, g, b
    if mode == "QUALITY" then
        r, g, b = row.r or 1, row.g or 1, row.b or 1
    else
        local col = c.alertColor or { r = 0.25, g = 0.55, b = 1 }
        r, g, b = col.r, col.g, col.b
    end
    local style = c.alertStyle or "LINE"
    -- the line, outside the row
    local e, t = fx.line, AlertEdge()
    for _, tex in ipairs(e) do tex:ClearAllPoints() tex:SetShown(style ~= "GLOW") tex:SetColorTexture(r, g, b, 1) end
    e[1]:SetPoint("TOPLEFT", row, "TOPLEFT", -t, t) e[1]:SetPoint("TOPRIGHT", row, "TOPRIGHT", t, t) e[1]:SetHeight(t)
    e[2]:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", -t, -t) e[2]:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", t, -t) e[2]:SetHeight(t)
    e[3]:SetPoint("TOPLEFT", e[1], "BOTTOMLEFT") e[3]:SetPoint("BOTTOMLEFT", e[2], "TOPLEFT") e[3]:SetWidth(t)
    e[4]:SetPoint("TOPRIGHT", e[1], "BOTTOMRIGHT") e[4]:SetPoint("BOTTOMRIGHT", e[2], "TOPRIGHT") e[4]:SetWidth(t)
    -- the glow: strong at the row's edge, gone G px out (the top / bottom ones reach over the corners)
    local G = math.max(2, tonumber(c.alertGlowSize) or 10)
    local gl = fx.glow
    for _, tex in ipairs(gl) do tex:ClearAllPoints() tex:SetShown(style ~= "LINE") end
    if style ~= "LINE" then
        gl[1]:SetPoint("BOTTOMLEFT", row, "TOPLEFT", -G, 0) gl[1]:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT", G, 0) gl[1]:SetHeight(G)
        Gradient(gl[1], "VERTICAL", r, g, b, 0.9, 0)
        gl[2]:SetPoint("TOPLEFT", row, "BOTTOMLEFT", -G, 0) gl[2]:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", G, 0) gl[2]:SetHeight(G)
        Gradient(gl[2], "VERTICAL", r, g, b, 0, 0.9)
        gl[3]:SetPoint("TOPRIGHT", row, "TOPLEFT", 0, 0) gl[3]:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", 0, 0) gl[3]:SetWidth(G)
        Gradient(gl[3], "HORIZONTAL", r, g, b, 0, 0.9)
        gl[4]:SetPoint("TOPLEFT", row, "TOPRIGHT", 0, 0) gl[4]:SetPoint("BOTTOMLEFT", row, "BOTTOMRIGHT", 0, 0) gl[4]:SetWidth(G)
        Gradient(gl[4], "HORIZONTAL", r, g, b, 0.9, 0)
    end
    fx:SetAlpha(1)
    fx:Show()
    if c.alertPulse ~= false then
        if not fx.pulse:IsPlaying() then fx.pulse:Play() end
    else
        fx.pulse:Stop()
    end
end

function LF.ShowAlert(key, data)
    local c = Cfg()
    if not anchor then return end
    if not alert then
        alert = CreateFrame("Frame", "HUF_LootAlert", UIParent)
        alert:SetFrameStrata("HIGH")
        alert:EnableMouse(false)
        LF.PlaceAlert()
    end
    alert:Show()
    local now = GetTime()
    for i, row in ipairs(alertActive) do
        if row.key == key then          -- more of the same: one row
            row.data.count = (row.data.count or 1) + (data.count or 1)
            row.expire = now + c.duration + ALERT_EXTRA
            row:SetAlpha(1)
            Draw(row)
            return
        end
    end
    while #alertActive >= ALERT_ROWS do AlertRelease(#alertActive) end
    local row = NewRow()
    row:SetParent(alert)
    row.key, row.data = key, data
    row:EnableMouse(data.link and c.tooltips and true or false)
    row.r, row.g, row.b = data.r, data.g, data.b
    row.two = data.two
    StyleRow(row)
    AlertBorder(row)
    Draw(row)
    row.born, row.expire = now, now + c.duration + ALERT_EXTRA
    row:SetAlpha(0)
    row:Show()
    table.insert(alertActive, 1, row)
    AlertLayout()
    alert:SetScript("OnUpdate", AlertUpdate)
    if c.alertSound and PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.UI_EPICLOOT_TOAST or 31578, "Master") end
end

-- worth an alert? the price of one that triggered it (nil: no alert)
function LF.AlertPrice(link, quality, sellPrice, count)
    local c = Cfg()
    count = math.max(1, count or 1)
    if c.alertAH and (quality or 0) > 0 and link then
        local ah = AuctionPrice(link)
        if ah and ah * count >= (tonumber(c.alertAHMin) or 0) * 10000 then return ah end
    end
    if c.alertVendor and (sellPrice or 0) > 0 and sellPrice * count >= (tonumber(c.alertVendorMin) or 0) * 10000 then
        return sellPrice
    end
    return nil
end

---------------------------------------------------------------------------
-- Sources
---------------------------------------------------------------------------
-- who: the looter's shown name for someone else's loot (nil: your own);
-- class: their class (the name in its colour, option classColors)
local function ShowItem(link, count, retried, who, class)
    if not GetItemInfo then return end
    local name, _, quality, _, _, _, _, _, _, icon, sellPrice = GetItemInfo(link)
    if not name then
        -- not cached yet: once more when the client has it
        if not retried and Item and Item.CreateFromItemLink then
            Item:CreateFromItemLink(link):ContinueOnItemLoad(function() ShowItem(link, count, true, who, class) end)
        end
        return
    end
    local c = Cfg()
    if (quality or 0) < (c.minQuality or 0) then return end
    local r, g, b = QualityColor(quality)
    local hex = ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
    local text = hex .. name .. "|r"
    local key = "item:" .. name .. (who and ("@" .. who) or "")
    local data = {
        icon = icon, text = text, r = r, g = g, b = b, count = count, link = link, two = true,
        who = LF.Recipient(who, class),
        -- the price of one: Auctionator's (option on, a price known; never for grey
        -- items), else the vendor's (option on)
        price = function() return LF.Price(link, quality, sellPrice) end,
        -- each on its own (option splitPrices): the vendor's, Auctionator's (never grey)
        vendor = function()
            if Cfg().vendorPrice and (sellPrice or 0) > 0 then return sellPrice end
        end,
        ah = function()
            if Cfg().auctionPrice and (quality or 0) > 0 and link then return AuctionPrice(link) end
        end,
        -- the total: how many you now have (bags), at least what was looted; someone
        -- else's loot: what they looted
        total = function(n)
            if who then return n end
            local have = C_Item and C_Item.GetItemCount and select(2, pcall(C_Item.GetItemCount, link)) or nil
            return math.max(n, tonumber(have) or 0)
        end,
    }
    -- worth an alert: the same row there too, with the feed's value lines (a copy: each
    -- counts on its own)
    if LF.AlertPrice(link, quality, sellPrice, count) then
        local copy = {}
        for k, v in pairs(data) do copy[k] = v end
        LF.ShowAlert(key, copy)
    end
    Push(key, data)
end

-- the recipient as shown: privacy name (yours too), class colour (option classColors)
function LF.Recipient(who, class)
    local c = Cfg()
    if not who then
        who = ns.NameText and ns.NameText("player") or UnitName("player")
        class = select(2, UnitClass("player"))
    end
    local cc = c.classColors ~= false and class and ns.ClassColor(class)
    local nameHex = cc and ("|cff%02x%02x%02x"):format(cc.r * 255, cc.g * 255, cc.b * 255) or "|cffaaaaaa"
    return nameHex .. tostring(who) .. "|r"
end

function LF.Price(link, quality, sellPrice)
    local c = Cfg()
    if c.auctionPrice and (quality or 0) > 0 and link then
        local ah = AuctionPrice(link)
        if ah then return ah end
    end
    if c.vendorPrice and (sellPrice or 0) > 0 then return sellPrice end
    return nil
end

-- own loot only; the multiple formats (link and count) first: the single
-- ones match their lines too
local ITEM_KEYS = {
    "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF",
    "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF",
    "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE", "LOOT_ITEM_BONUS_ROLL_SELF",
    "LOOT_ITEM_CREATED_SELF_MULTIPLE", "LOOT_ITEM_CREATED_SELF",
}
---------------------------------------------------------------------------
-- Other people's loot (option "Show loot of": SELF / TEAM / TEAM_GROUP / AUTO / GROUP;
-- TEAM_GROUP: the MMT team members who are in your group, nobody else;
-- AUTO: TEAM_GROUP while every online team member is in your group, else TEAM)
-- Their chat lines ("Name receives loot: ...") are read outside instances
-- (inside, the game makes them secret); for the MMT team MMT also passes
-- each client's own loot on (MMT.OnTeamLoot), which works in instances too.
-- The same item from both ways within a few seconds shows once.
---------------------------------------------------------------------------
local OTHER_KEYS = {
    "LOOT_ITEM_MULTIPLE", "LOOT_ITEM",
    "LOOT_ITEM_PUSHED_MULTIPLE", "LOOT_ITEM_PUSHED",
    "LOOT_ITEM_BONUS_ROLL_MULTIPLE", "LOOT_ITEM_BONUS_ROLL",
}
-- every capture of a format, in the format's argument order (%1$s, %2$s ...)
local allCompiled = {}
local function MatchAll(key, text)
    local c = allCompiled[key]
    if c == nil then
        local fmt = _G[key]
        if type(fmt) == "string" and fmt ~= "" then
            local parts, order, i, n = {}, {}, 1, 0
            while true do
                local s, e, pos, kind = fmt:find("%%(%d?)%$?([sd])", i)
                parts[#parts + 1] = (fmt:sub(i, s and s - 1):gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0"))
                if not s then break end
                n = n + 1
                order[n] = tonumber(pos) or n
                parts[#parts + 1] = kind == "d" and "(%d+)" or "(.-)"
                i = e + 1
            end
            c = { pat = "^" .. table.concat(parts) .. "$", order = order }
        else
            c = false
        end
        allCompiled[key] = c
    end
    if not c then return nil end
    local caps = { text:match(c.pat) }
    if #caps == 0 then return nil end
    local out = {}
    for k, at in ipairs(c.order) do out[at] = caps[k] end
    return out
end
local InGroup     -- below: is this team key in my group

-- the looter as shown (MMT's privacy name for a team member), or nil when
-- the setting leaves this person out
local function Looter(name)
    local who = LF.Who()
    if who == "SELF" or type(name) ~= "string" or name == "" or ns.IsSecret(name) then return nil end
    local M = _G.MMT
    local key = type(M) == "table" and type(M.Resolve) == "function" and M.Resolve(name) or nil
    if who == "TEAM" and not key then return nil end
    if who == "TEAM_GROUP" and not InGroup(key) then return nil end
    if key and type(M.ShownName) == "function" then
        local ok, shown = pcall(M.ShownName, key)
        if ok and type(shown) == "string" and shown ~= "" then return shown end
    end
    return (name:gsub("%-.*$", ""))
end
local recent = {}

-- where others' loot went (/huf debug report): counts and the last few lines
local stats = { secret = 0, other = 0, nomatch = 0, dropped = 0, chat = 0, chatDup = 0,
                comm = 0, commDup = 0, commOut = 0, last = {} }
LF.stats = stats
local function Note(fmt, ...)
    local line = ("%s " .. fmt):format(date("%H:%M:%S"), ...)
    table.insert(stats.last, line)
    if #stats.last > 8 then table.remove(stats.last, 1) end
end
LF.Note = Note

-- the MMT team members in your group, by team key. Rebuilt when the group
-- changes; a name the game keeps secret (instances) keeps the last list.
local teamInGroup = {}
local myKey                 -- my own team key (MMT), from the last rebuild
local function RebuildTeamInGroup()
    local M = _G.MMT
    if not (type(M) == "table" and type(M.Resolve) == "function") then return end
    if not IsInGroup() then teamInGroup = {} return end
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    else
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    local found = {}
    for _, unit in ipairs(units) do
        local okE, exists = pcall(UnitExists, unit)
        if okE and exists and not ns.IsSecret(exists) then
            local ok, n, realm = pcall(UnitName, unit)
            if not ok or ns.IsSecret(n) or ns.IsSecret(realm) then return end   -- keep the last list
            if type(n) == "string" and n ~= "" then
                local full = (type(realm) == "string" and realm ~= "") and (n .. "-" .. realm) or n
                local okR, key = pcall(M.Resolve, full)
                if not (okR and key) then okR, key = pcall(M.Resolve, n) end
                if okR and key then found[key] = true end
            end
        end
    end
    teamInGroup = found
    local okP, pn, pr = pcall(UnitName, "player")
    if okP and type(pn) == "string" and not ns.IsSecret(pn) then
        local okR, k = pcall(M.Resolve, (type(pr) == "string" and pr ~= "") and (pn .. "-" .. pr) or pn)
        if not (okR and k) then okR, k = pcall(M.Resolve, pn) end
        myKey = okR and k or myKey
    end
end
-- every ONLINE team member (MMT's online state: its heartbeat and the guild
-- roster) is in my group, and at least one is; an offline member doesn't
-- count. Asked for each loot row, so people logging in or out count at once.
local function WholeTeamInGroup()
    local M = _G.MMT
    if not (type(M) == "table" and type(M.db) == "table" and type(M.db.team) == "table") then return false end
    if not IsInGroup() or next(teamInGroup) == nil then return false end
    for key in pairs(M.db.team) do
        if key ~= myKey and not teamInGroup[key] then
            local self = type(M.IsSelf) == "function" and select(2, pcall(M.IsSelf, key)) == true
            local okO, online = true, false
            if type(M.IsOnline) == "function" then okO, online = pcall(M.IsOnline, key) end
            if not self and okO and online then return false end
        end
    end
    return true
end
LF.WholeTeamInGroup = WholeTeamInGroup
LF.RebuildTeamInGroup = RebuildTeamInGroup
for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do
    ns.On(ev, function() pcall(RebuildTeamInGroup) end)
end
ns.OnLogin(function() pcall(RebuildTeamInGroup) end)
InGroup = function(key) return key ~= nil and teamInGroup[key] == true end

-- a looter's class: MMT's team list (key), else the group member of that name
local function ClassOf(name, key)
    local M = _G.MMT
    if key and type(M) == "table" and type(M.db) == "table" and type(M.db.team) == "table" then
        local m = M.db.team[key]
        if type(m) == "table" and type(m.class) == "string" and m.class ~= "" then return m.class end
    end
    local want = type(name) == "string" and name:gsub("%-.*$", "") or nil
    if not want then return nil end
    local units = { "player", "party1", "party2", "party3", "party4" }
    if IsInRaid() then for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end end
    for _, unit in ipairs(units) do
        local ok, n = pcall(UnitName, unit)
        if ok and type(n) == "string" and not ns.IsSecret(n) and n == want then
            local okC, _, class = pcall(UnitClass, unit)
            if okC and type(class) == "string" and not ns.IsSecret(class) then return class end
        end
    end
    return nil
end

-- whose loot: the setting; not set: the MMT team when MMT is loaded, else
-- only you; "team" without MMT: only you
function LF.HasMMT()
    local M = _G.MMT
    return type(M) == "table" and type(M.Resolve) == "function"
end
function LF.Who()
    local w = Cfg().who
    if w == nil then w = LF.HasMMT() and "TEAM" or "SELF" end
    if (w == "TEAM" or w == "TEAM_GROUP" or w == "AUTO") and not LF.HasMMT() then w = "SELF" end
    if w == "AUTO" then w = WholeTeamInGroup() and "TEAM_GROUP" or "TEAM" end
    return w
end
local function Fresh(who, link)
    local id = who .. "|" .. (link:match("item:(%d+)") or link)
    local now = GetTime()
    if recent[id] and now - recent[id] < 4 then return false end
    recent[id] = now
    return true
end
local function OnOtherLoot(text, sender)
    stats.other = stats.other + 1
    for _, key in ipairs(OTHER_KEYS) do
        local caps = MatchAll(key, text)
        if caps then
            local name, item, count = caps[1], caps[2], caps[3]
            if type(sender) == "string" and sender ~= "" and not ns.IsSecret(sender) then name = sender end
            local who = Looter(name)
            local M = _G.MMT
            local key = type(M) == "table" and type(M.Resolve) == "function" and M.Resolve(name) or nil
            if not who then
                stats.dropped = stats.dropped + 1
                Note("chat line dropped: looter '%s' (team key %s, in group %s, show %s)", tostring(name),
                    tostring(key), tostring(InGroup(key)), LF.Who())
                return
            end
            local link = type(item) == "string" and item:match("|H(item:[^|]+)|h")
            if link and Fresh(who, link) then
                stats.chat = stats.chat + 1
                ShowItem(link, tonumber(count) or 1, nil, who, ClassOf(name, key))
            elseif link then
                stats.chatDup = stats.chatDup + 1
            end
            return
        end
    end
    -- someone else's line no format matched (your own lines never get here)
    stats.nomatch = stats.nomatch + 1
    Note("no match: %s", (text:gsub("|", "||"):sub(1, 90)))
end
-- MMT: a team member's own loot, sent by their client
function LF.TeamLoot(key, link, count)
    local c = Cfg()
    local w = LF.Who()
    if not (c.enabled and (w == "TEAM" or w == "GROUP" or w == "TEAM_GROUP")) then return end
    if w == "TEAM_GROUP" and not InGroup(key) then
        stats.commOut = stats.commOut + 1
        return
    end
    local M = _G.MMT
    local who
    if type(M) == "table" and type(M.ShownName) == "function" then
        local ok, shown = pcall(M.ShownName, key)
        who = ok and shown or nil
    end
    who = type(who) == "string" and who ~= "" and who or tostring(key):gsub("%-.*$", "")
    if type(link) == "string" and Fresh(who, link) then
        stats.comm = stats.comm + 1
        Note("row from MMT (no chat line first): %s", tostring(key))
        ShowItem(link, tonumber(count) or 1, nil, who, ClassOf(tostring(key), key))
    elseif type(link) == "string" then
        stats.commDup = stats.commDup + 1
    end
end

function LF.Report(add)
    local s = stats
    local inG = {}
    for k in pairs(teamInGroup) do inG[#inG + 1] = tostring(k) end
    table.sort(inG)
    add(("loot feed: show=%s (setting %s) whole online team grouped=%s team in group=[%s]"):format(
        LF.Who(), tostring(Cfg().who), tostring(WholeTeamInGroup()), table.concat(inG, ", ")))
    add(("  others' chat lines: read=%d secret (skipped)=%d no match=%d dropped=%d -> rows %d (repeats %d)"):format(
        s.other, s.secret, s.nomatch, s.dropped, s.chat, s.chatDup))
    add(("  MMT team loot: rows %d (already shown from chat %d, not in group %d)"):format(s.comm, s.commDup, s.commOut))
    for _, l in ipairs(s.last) do add("  " .. l) end
end
ns.OnLogin(function()
    local M = _G.MMT
    if type(M) == "table" and type(M.OnTeamLoot) == "function" then
        pcall(M.OnTeamLoot, function(key, link, count) pcall(LF.TeamLoot, key, link, count) end)
    end
end)

local function OnLoot(text, sender)
    for _, key in ipairs(ITEM_KEYS) do
        local item, count = Match(key, text)
        if item then
            local link = item:match("|H(item:[^|]+)|h")
            if not link then
                -- some lines (fishing, crafting) carry a plain [Name]
                local nm = item:match("^%[(.-)%]$")
                local id = nm and C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(nm)
                link = id and ("item:" .. id)
            end
            if link then ShowItem(link, tonumber(count) or 1) end
            return
        end
    end
    if LF.Who() ~= "SELF" then OnOtherLoot(text, sender) end
end

local COIN_KEYS = { GOLD_AMOUNT = 10000, SILVER_AMOUNT = 100, COPPER_AMOUNT = 1 }
local function ShowMoney(copper)
    local col = COLORS.money
    Push("money", {
        icon = MONEY_ICON, text = MONEY or "Money", r = col[1], g = col[2], b = col[3], count = 1, amount = copper,
        value = function() return "" end,
    })
    -- money adds up its copper, not a count
    for _, row in ipairs(active) do
        if row.key == "money" then
            local d = row.data
            d.total = (d.total or 0) + copper
            d.count = 1
            local total = d.total
            d.value = function() return Money(total) end
            Draw(row)
        end
    end
end
local function OnMoney(text)
    local copper = 0
    for key, mult in pairs(COIN_KEYS) do
        local n = Match(key, text, true)
        if n then copper = copper + tonumber(n) * mult end
    end
    if copper > 0 then ShowMoney(copper) end
end

local function ShowReputation(faction, delta)
    local col = COLORS.rep
    local key = "rep:" .. faction
    local total = delta
    for _, row in ipairs(active) do
        if row.key == key then total = (row.data.total or 0) + delta end
    end
    Push(key, { icon = REP_ICON, text = faction, r = col[1], g = col[2], b = col[3], count = 1, value = function() return "" end })
    for _, row in ipairs(active) do
        if row.key == key then
            row.data.total, row.data.count = total, 1
            row.data.value = function()
                return (total >= 0 and "|cff40ff40+" or "|cffff4040") .. total .. "|r"
            end
            Draw(row)
        end
    end
end
local REP_UP = { "FACTION_STANDING_INCREASED_DOUBLE_BONUS", "FACTION_STANDING_INCREASED_BONUS",
                 "FACTION_STANDING_INCREASED_ACH_BONUS", "FACTION_STANDING_INCREASED" }
local function OnFaction(text)
    for _, key in ipairs(REP_UP) do
        local faction, amount = Match(key, text, true)
        if faction and tonumber(amount) then return ShowReputation(faction, tonumber(amount)) end
    end
    local faction, amount = Match("FACTION_STANDING_DECREASED", text, true)
    if faction and tonumber(amount) then ShowReputation(faction, -tonumber(amount)) end
end

local function OnCurrency(text)
    for _, key in ipairs({ "CURRENCY_GAINED_MULTIPLE_BONUS", "CURRENCY_GAINED_MULTIPLE", "CURRENCY_GAINED" }) do
        local cur, count = Match(key, text)
        if cur then
            local id = tonumber(cur:match("currency:(%d+)"))
            local name, icon, quality = cur:match("%[(.-)%]"), CURRENCY_ICON, nil
            local info = id and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(id)
            if type(info) == "table" then
                name = info.name or name
                icon = info.iconFileID or icon
                quality = info.quality
            end
            if not name then return end
            local r, g, b = 1, 1, 1
            if quality then r, g, b = QualityColor(quality) end
            Push("cur:" .. name, { icon = icon, text = name, r = r, g = g, b = b, count = tonumber(count) or 1,
                link = id and ("currency:" .. id) or nil })
            return
        end
    end
end

local function OnSkill(text)
    local skill, rank = Match("ERR_SKILL_UP_SI", text)
    if not skill then return end
    local col = COLORS.skill
    Push("skill:" .. skill, {
        icon = SKILL_ICON, text = skill, r = col[1], g = col[2], b = col[3], count = 1,
        value = function() return "|cffffffff" .. tostring(rank) .. "|r" end,
    })
    for _, row in ipairs(active) do
        if row.key == "skill:" .. skill then
            row.data.count = 1
            row.data.value = function() return "|cffffffff" .. tostring(rank) .. "|r" end
            Draw(row)
        end
    end
end

local CHAT = {
    CHAT_MSG_LOOT = { "items", OnLoot },
    CHAT_MSG_MONEY = { "money", OnMoney },
    CHAT_MSG_COMBAT_FACTION_CHANGE = { "reputation", OnFaction },
    CHAT_MSG_CURRENCY = { "currency", OnCurrency },
    CHAT_MSG_SKILL = { "skills", OnSkill },
}

---------------------------------------------------------------------------
-- Faster Looting
---------------------------------------------------------------------------
local lastLoot = 0
-- master loot: is it on (any looter); taking such a slot as the master looter
-- opens the game's assign / roll menu, so those slots stay in the window
local function MasterLoot()
    local m
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        local ok, v = pcall(C_PartyInfo.GetLootMethod)
        if ok then m = v end
        if Enum and Enum.LootMethod and m ~= nil then
            return m == (Enum.LootMethod.Masterlooter or Enum.LootMethod.MasterLooter)
        end
    end
    if GetLootMethod then
        local ok, v = pcall(GetLootMethod)
        if ok then return v == "master" end
    end
    return false
end

local function FastLoot()
    if IsShiftKeyDown() then return end
    local now = GetTime()
    if now - lastLoot < 0.3 then return end
    lastLoot = now
    local master = MasterLoot()
    local threshold = master and GetLootThreshold and GetLootThreshold() or nil
    local n = GetNumLootItems() or 0
    for i = n, 1, -1 do
        local _, _, _, _, quality, locked = GetLootSlotInfo(i)
        -- under master loot, items at or above the threshold wait for the
        -- master looter's choice (unknown quality counts as "wait")
        local held = master and (type(quality) ~= "number" or not threshold or quality >= threshold)
        local coin = GetLootSlotType and Enum and Enum.LootSlotType and GetLootSlotType(i) == Enum.LootSlotType.Money
        if not locked and (coin or not held) then LootSlot(i) end
    end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, text, sender)
    if event == "LOOT_READY" then
        FastLoot()
        return
    end
    if event == "BAG_UPDATE_DELAYED" then
        for _, row in ipairs(active) do if row.data and row.data.two then Draw(row) end end
        return
    end
    local h = CHAT[event]
    if event == "CHAT_MSG_LOOT" and ns.IsSecret(text) then stats.secret = stats.secret + 1 end
    if h and type(text) == "string" and not ns.IsSecret(text) then
        local ok, err = pcall(h[2], text, sender)
        if not ok then ns.LogError("lootfeed", err) end
    end
end)

function LF.Frame() return anchor end

function LF.Place()
    if not anchor then return end
    local c = Cfg()
    local p = c.point
    anchor:ClearAllPoints()
    anchor:SetPoint(p[1], UIParent, p[2], p[3] or 0, p[4] or 0)
    local rows = math.max(1, c.maxRows)
    anchor:SetSize(c.width, rows * c.height + (rows - 1) * (c.spacing or 2))
end

function LF.Apply()
    if not ns.db then return end
    local c = Cfg()
    -- the alert border's default became the rarity colour: once, a saved blue (the old default) follows
    -- (alertBorderV is not in the defaults, so it is only set here)
    if c.alertBorderV ~= 2 then
        if c.alertBorder == "COLOR" then c.alertBorder = "QUALITY" end
        c.alertBorderV = 2
    end
    events:UnregisterAllEvents()
    if c.fastLoot then events:RegisterEvent("LOOT_READY") end
    if c.enabled then
        if not anchor then
            anchor = CreateFrame("Frame", "HUF_LootFeed", UIParent)
            anchor:SetFrameStrata("MEDIUM")
            anchor:EnableMouse(false)
        end
        LF.Place()
        anchor:Show()
        -- history: the mouse wheel over the feed (then not the camera's while the mouse is there)
        anchor:EnableMouseWheel(c.history and true or false)
        anchor:SetScript("OnMouseWheel", c.history and OnWheel or nil)
        if not c.history and browsing then EndBrowse() end
        local src = c.sources or {}
        events:RegisterEvent("BAG_UPDATE_DELAYED")
        for ev, h in pairs(CHAT) do
            if src[h[1]] ~= false then events:RegisterEvent(ev) end
        end
        for _, row in ipairs(active) do StyleRow(row) end
        while #active > math.max(1, c.maxRows) do Release(#active) end
        Layout()
        if alert then
            LF.PlaceAlert()
            for _, row in ipairs(alertActive) do StyleRow(row) AlertBorder(row) end
            AlertLayout()
        end
    elseif anchor then
        for i = #active, 1, -1 do Release(i) end
        for i = #alertActive, 1, -1 do AlertRelease(i) end
        anchor:Hide()
    end
end

-- a few made-up rows to look at the style
local SAMPLES = {
    { key = "item", icon = "Interface\\Icons\\INV_Fabric_Linen_01", name = "Linen Cloth", q = 1, count = 4, sell = 13, ah = 180 },
    { key = "money", copper = 23456 },
    { key = "item", icon = "Interface\\Icons\\INV_Sword_04", name = "Sample Blade", q = 2, count = 1, sell = 1675, ah = 9800 },
    { key = "rep", name = "Sample Faction", amount = 25 },
    { key = "item", icon = "Interface\\Icons\\INV_Jewelry_Ring_03", name = "Sample Ring", q = 3, count = 1, sell = 4210 },
    { key = "skill", name = "Mining", rank = 87 },
    { key = "cur", icon = "Interface\\Icons\\INV_Misc_Token_ArgentDawn", name = "Sample Token", count = 2 },
    { key = "item", icon = "Interface\\Icons\\INV_Misc_Gem_Pearl_04", name = "Sample Pearl", q = 0, count = 1, sell = 5 },
}
function LF.ShowExamples()
    local c = Cfg()
    if not c.enabled then return end
    if c.alertAH or c.alertVendor then
        local r, g, b = QualityColor(4)
        C_Timer.After(0.5, function()
            LF.ShowAlert("sample:alert", { icon = "Interface\\Icons\\INV_Jewelry_Necklace_07",
                text = ("|cff%02x%02x%02xSample Pendant|r"):format(r * 255, g * 255, b * 255), r = r, g = g, b = b, count = 1,
                two = true, who = LF.Recipient(),
                price = function() return (c.auctionPrice and 1234500) or (c.vendorPrice and 12345) or nil end,
                vendor = function() return c.vendorPrice and 12345 or nil end,
                ah = function() return c.auctionPrice and 1234500 or nil end,
                total = function(n) return n + 1 end })
        end)
    end
    for i, s in ipairs(SAMPLES) do
        C_Timer.After((i - 1) * 0.25, function()
            if s.key == "item" then
                if s.q < (c.minQuality or 0) then return end
                local r, g, b = QualityColor(s.q)
                local hex = ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
                Push("sample:" .. s.name, { icon = s.icon, text = hex .. s.name .. "|r", r = r, g = g, b = b, count = s.count,
                    two = true, who = LF.Recipient(),
                    price = function()
                        if c.auctionPrice and s.ah and s.q > 0 then return s.ah end
                        if c.vendorPrice and s.sell then return s.sell end
                    end,
                    total = function(n) return n + 4 end })     -- as if 4 more were in the bags
            elseif s.key == "money" then
                ShowMoney(s.copper)
            elseif s.key == "rep" then
                ShowReputation(s.name, s.amount)
            elseif s.key == "skill" then
                local col = COLORS.skill
                Push("sample:" .. s.name, { icon = SKILL_ICON, text = s.name, r = col[1], g = col[2], b = col[3], count = 1,
                    value = function() return "|cffffffff" .. s.rank .. "|r" end })
            elseif s.key == "cur" then
                Push("sample:" .. s.name, { icon = s.icon, text = s.name, r = 1, g = 1, b = 1, count = s.count })
            end
        end)
    end
end

ns.OnLogin(function() LF.Apply() end)
ns.OnRefresh(function() LF.Apply() end)
