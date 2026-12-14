-- HUF: one unit frame. A secure button with
--   * a health bar and a power bar (mana / energy / rage), each with its own
--     texture, colour mode, background picture and thin border
--   * 9 text anchors per bar (top / middle / bottom x left / center / right),
--     each with its own template, font, size, outline, colour and offsets
--   * an optional portrait (3D, 2D or class icon; off by default)
--   * an optional frame background
-- The same code draws the previews of unlock mode (without the secure part).
--
-- Secure parts (size, attributes) only change outside combat; everything
-- drawn inside the button may change any time.

local _, ns = ...
local IsSecret, Bool = ns.IsSecret, ns.Bool

local Frame = {}
ns.Frame = Frame
ns.allFrames = {}

local BARS = { "health", "power" }
local FLAT = "Interface\\Buttons\\WHITE8X8"
local RAMP = ns.MEDIA .. "Bars\\Ramp"
Frame.BARS = BARS

local UNIT_EVENTS = {
    "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_HEALTH_FREQUENT",
    "UNIT_POWER_UPDATE", "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_CONNECTION", "UNIT_FACTION", "UNIT_FLAGS",
    "UNIT_CLASSIFICATION_CHANGED", "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED",
    "UNIT_HEAL_PREDICTION", "UNIT_IN_RANGE_UPDATE",
}
local HEALTH_EVENTS = { UNIT_HEALTH = true, UNIT_MAXHEALTH = true, UNIT_HEALTH_FREQUENT = true }
local POWER_EVENTS = { UNIT_POWER_UPDATE = true, UNIT_POWER_FREQUENT = true, UNIT_MAXPOWER = true, UNIT_DISPLAYPOWER = true }
local PORTRAIT_EVENTS = { UNIT_PORTRAIT_UPDATE = true, UNIT_MODEL_CHANGED = true }

---------------------------------------------------------------------------
-- Unit state helpers (secret-safe)
---------------------------------------------------------------------------
local function Exists(unit)
    if not unit then return false end
    local ok, v = pcall(UnitExists, unit)
    return ok and Bool(v, true)
end

local function IsOffline(unit)
    local okP, isPlayer = pcall(UnitIsPlayer, unit)
    if not (okP and Bool(isPlayer)) then return false end
    local ok, c = pcall(UnitIsConnected, unit)
    return ok and not IsSecret(c) and c == false
end
Frame.IsOffline = IsOffline

local OFFLINE_GREY = { r = 0.74, g = 0.74, b = 0.76 }   -- light: clearly not a class colour
local DEAD_GREY = { r = 0.45, g = 0.45, b = 0.45 }

local function IsGray(unit)
    local okD, dead = pcall(UnitIsDeadOrGhost, unit)
    if okD and Bool(dead) then return true end
    local okP, isPlayer = pcall(UnitIsPlayer, unit)
    if okP and Bool(isPlayer) then
        local ok, c = pcall(UnitIsConnected, unit)
        if ok and not IsSecret(c) and c == false then return true end
    elseif UnitIsTapDenied then
        local ok, t = pcall(UnitIsTapDenied, unit)
        if ok and Bool(t) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- a border of 4 lines around `target`, drawn outside it (size may be 0.5)
local function MakeBorder(parent)
    local b = { lines = {} }
    for i = 1, 4 do
        local t = parent:CreateTexture(nil, "OVERLAY", nil, 7)
        t:SetColorTexture(0, 0, 0, 1)
        b.lines[i] = t
    end
    return b
end

local function LayoutBorder(b, target, size, c, alpha)
    local l = b.lines
    for _, t in ipairs(l) do
        t:ClearAllPoints()
        t:SetShown(size > 0)
        t:SetColorTexture(c.r, c.g, c.b, alpha or 1)
    end
    if size <= 0 then return end
    l[1]:SetPoint("BOTTOMLEFT", target, "TOPLEFT", -size, 0)
    l[1]:SetPoint("BOTTOMRIGHT", target, "TOPRIGHT", size, 0)
    l[1]:SetHeight(size)
    l[2]:SetPoint("TOPLEFT", target, "BOTTOMLEFT", -size, 0)
    l[2]:SetPoint("TOPRIGHT", target, "BOTTOMRIGHT", size, 0)
    l[2]:SetHeight(size)
    l[3]:SetPoint("TOPRIGHT", target, "TOPLEFT", 0, 0)
    l[3]:SetPoint("BOTTOMRIGHT", target, "BOTTOMLEFT", 0, 0)
    l[3]:SetWidth(size)
    l[4]:SetPoint("TOPLEFT", target, "TOPRIGHT", 0, 0)
    l[4]:SetPoint("BOTTOMLEFT", target, "BOTTOMRIGHT", 0, 0)
    l[4]:SetWidth(size)
end
Frame.MakeBorder, Frame.LayoutBorder = MakeBorder, LayoutBorder

-- a background picture (None / Plain / tiled or stretched texture)
local function SetBackground(tex, name, color, alpha)
    local e = ns.Background(name)
    if not e or e.name == "None" then tex:Hide() return end
    tex:Show()
    if not e.path then
        tex:SetColorTexture(color.r, color.g, color.b, alpha)
        return
    end
    if e.tile then
        tex:SetTexture(e.path, "REPEAT", "REPEAT")
        tex:SetHorizTile(true)
        tex:SetVertTile(true)
    else
        tex:SetTexture(e.path)
        tex:SetHorizTile(false)
        tex:SetVertTile(false)
    end
    tex:SetVertexColor(color.r, color.g, color.b, alpha)
end
Frame.SetBackground = SetBackground

local function NewFont(parent)
    -- a font right away: SetText on a font string without one is an error
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ns.ApplyFont(fs, "GLOBAL", 12, "OUTLINE")
    fs:SetWordWrap(false)
    return fs
end

local function OnEnter(self)
    if not (self.s and self.s.tooltip) then return end
    if self.fake then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("HUF: " .. (self.previewTitle or "Preview"))
        GameTooltip:AddLine(ns.unlocked and "Drag to move. Right-click: settings of this frame." or "Preview", 1, 1, 1, true)
        GameTooltip:Show()
    elseif self.hunit and Exists(self.hunit) then
        if GameTooltip_SetDefaultAnchor then GameTooltip_SetDefaultAnchor(GameTooltip, self)
        else GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
        pcall(GameTooltip.SetUnit, GameTooltip, self.hunit)
        GameTooltip:Show()
    end
end
local function OnLeave() GameTooltip:Hide() end

local CAST_EVENT = {}
for _, e in ipairs(ns.Cast.EVENTS) do CAST_EVENT[e] = true end

-- a cast bar limited to some classes (raid frames): this member's class in it?
local function CastAllowed(f)
    local cb = f.s.castBar
    if not (cb and cb.enabled) then return false end
    if type(cb.classes) ~= "table" then return true end
    local class
    if f.fake then class = f.fake.class
    elseif f.hunit then
        local ok, _, token = pcall(UnitClass, f.hunit)
        if ok and not IsSecret(token) then class = token end
    end
    return class ~= nil and cb.classes[class] == true
end
Frame.CastAllowed = CastAllowed

local function OnUnitEvent(ev, event, _, castGUID, spellID, interruptedBy)
    local f = ev.owner
    if not f.hunit or f.fake then return end
    if CAST_EVENT[event] then
        local cb = f.s.castBar
        if CastAllowed(f) then
            ns.Cast.OnEvent(f.cast, f.hunit, event, castGUID, spellID, interruptedBy, cb.interruptTime)
        end
    elseif event == "UNIT_HEAL_PREDICTION" then
        Frame.UpdateHealPred(f)
    elseif event == "UNIT_IN_RANGE_UPDATE" then
        Frame.UpdateRange(f)
    elseif HEALTH_EVENTS[event] then
        Frame.UpdateHealth(f)
        Frame.UpdateTexts(f)
    elseif POWER_EVENTS[event] then
        Frame.UpdatePower(f)
        Frame.UpdateTexts(f)
    elseif PORTRAIT_EVENTS[event] then
        Frame.UpdatePortrait(f)
    else
        Frame.Update(f)
    end
end

local function BuildBar(f, which)
    local bar = CreateFrame("StatusBar", nil, f)
    bar.which = which
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    -- gradient layers (GRADIENT mode): the bar itself in the left colour, a
    -- copy with a transparent-to-opaque ramp in the right colour, and a copy
    -- with the bar texture multiplied over both for its shading. All three
    -- share the value; the game clips each texture to the filled part, so
    -- the colour at any point depends on its place in the whole bar, also
    -- while the value itself is secret.
    bar.grad = CreateFrame("StatusBar", nil, f)
    bar.shade = CreateFrame("StatusBar", nil, f)
    bar.edge = CreateFrame("Frame", nil, f)       -- border, above the bar
    bar.border = MakeBorder(bar.edge)
    bar.texts = {}
    for _, a in ipairs(ns.ANCHORS) do bar.texts[a] = NewFont(f.textLayer) end
    return bar
end

-- raid target marker (skull, cross ...). Returns true when shown.
local RAID_ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local RAID_SHEET = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"   -- 4 x 4, the 8 markers in rows 1-2
-- a readable number: cut from the game's marker sheet; a secret one (this client
-- can keep it secret): the game's own helper, the sheet's cell, the single file -
-- the first the texture takes. What happened is logged once per change.
local function DrawSecret(tex, idx)
    -- the game's helper only picks the sheet's part (its own icons have the sheet
    -- loaded already): the sheet first
    tex:SetTexture(RAID_SHEET)
    if SetRaidTargetIconTexture and pcall(SetRaidTargetIconTexture, tex, idx) then return "game helper" end
    if tex.SetSpriteSheetCell then
        tex:SetTexture(RAID_SHEET)
        if pcall(tex.SetSpriteSheetCell, tex, idx, 4, 4) then return "sheet cell" end
    end
    tex:SetTexCoord(0, 1, 0, 1)
    if pcall(function() tex:SetTexture(RAID_ICON .. idx) end) then return "file" end
    return nil
end
function ns.SetRaidIcon(tex, unit, fakeIndex)
    local idx = fakeIndex
    local okCall = true
    if idx == nil and unit then
        local ok, v = pcall(GetRaidTargetIndex, unit)
        okCall = ok
        if ok then idx = v end
    end
    local secret = idx ~= nil and ns.IsSecret(idx)
    local how
    if idx == nil then
        how = nil
    elseif not secret and type(idx) == "number" and idx >= 1 and idx <= 8 then
        local i = idx - 1
        local l, t = (i % 4) * 0.25, math.floor(i / 4) * 0.25
        tex:SetTexture(RAID_SHEET)
        tex:SetTexCoord(l, l + 0.25, t, t + 0.25)
        how = "sheet"
    elseif secret then
        how = DrawSecret(tex, idx)
    end
    tex:SetShown(how ~= nil)
    if unit and ns.LogChanged then
        ns.LogChanged("raidicon:" .. tostring(unit), "frames", "raid marker %s: call %s, index %s -> %s",
            tostring(unit), okCall and "ok" or "failed",
            idx == nil and "none" or (secret and "secret" or tostring(idx)), how or "hidden")
    end
    return how ~= nil
end

-- where the marker sits on a frame: on the top edge (TOP), in the middle,
-- outside left / right, or on a top corner
function ns.PlaceRaidIcon(tex, anchor, pos, size, x, y)
    tex:ClearAllPoints()
    tex:SetSize(size, size)
    x, y = x or 0, y or 0
    if pos == "HEALTHLEFT" then
        -- inside the health bar at its left end (unit frames; else the frame's left)
        local bar = anchor.health or anchor
        tex:SetPoint("LEFT", bar, "LEFT", x + 2, y)
    elseif pos == "CENTER" then tex:SetPoint("CENTER", anchor, "CENTER", x, y)
    elseif pos == "LEFT" then tex:SetPoint("RIGHT", anchor, "LEFT", x - 2, y)
    elseif pos == "RIGHT" then tex:SetPoint("LEFT", anchor, "RIGHT", x + 2, y)
    elseif pos == "TOPLEFT" then tex:SetPoint("CENTER", anchor, "TOPLEFT", x, y)
    elseif pos == "TOPRIGHT" then tex:SetPoint("CENTER", anchor, "TOPRIGHT", x, y)
    elseif pos == "ABOVE" then tex:SetPoint("BOTTOM", anchor, "TOP", x, y + 2)
    else tex:SetPoint("CENTER", anchor, "TOP", x, y) end
end

function Frame.UpdateRaidIcon(f)
    local r = f.s and f.s.raidIcon
    if not f.raidIcon then return end
    if not (r and r.enabled) then f.raidIcon:Hide() return end
    ns.PlaceRaidIcon(f.raidIcon, f, r.pos, r.size or 16, r.x, r.y)
    if f.fake then
        ns.SetRaidIcon(f.raidIcon, nil, f.key == "target" and 8 or nil)    -- skull on the target preview
    else
        ns.SetRaidIcon(f.raidIcon, f.hunit)
    end
end

-- someone is casting a resurrection on this (dead) unit: the game's rez icon
-- in the middle of the frame. The answer may be secret: then it only sets the alpha.
function Frame.UpdateRes(f)
    local r = f.s and f.s.resIcon
    local t = f.resIcon
    if not t then return end
    if not (r and r.enabled) or not f.hunit or f.fake then t:Hide() return end
    t:ClearAllPoints()
    t:SetSize(r.size or 20, r.size or 20)
    t:SetPoint("CENTER", f, "CENTER", 0, 0)
    local ok, v = pcall(UnitHasIncomingResurrection, f.hunit)
    if not ok then t:Hide() return end
    if IsSecret(v) then
        t:Show()
        if t.SetAlphaFromBoolean then t:SetAlphaFromBoolean(v, 1, 0) else t:Hide() end
    else
        t:SetAlpha(1)
        t:SetShown(v == true)
    end
end

function Frame.Build(f, key, secure)
    f.key = key
    f.s = ns.UnitSettings(key)
    f.secure = secure

    f.bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)

    f.textLayer = CreateFrame("Frame", nil, f)    -- every text, above both bars
    f.textLayer:SetAllPoints()
    f.raidLayer = CreateFrame("Frame", nil, f)    -- the raid marker, above texts and cast bar
    f.raidLayer:SetAllPoints()
    f.raidLayer:SetFrameLevel(f:GetFrameLevel() + 9)
    f.raidIcon = f.raidLayer:CreateTexture(nil, "OVERLAY")
    f.raidIcon:Hide()
    f.resIcon = f.raidLayer:CreateTexture(nil, "OVERLAY", nil, 1)
    f.resIcon:SetTexture("Interface\\RaidFrame\\Raid-Icon-Rez")
    f.resIcon:Hide()
    if key == "pet" then
        f.happyIcon = f.textLayer:CreateTexture(nil, "OVERLAY")
        f.happyIcon:Hide()
        f.happyText = f.textLayer:CreateFontString(nil, "OVERLAY")
        ns.ApplyFont(f.happyText, "GLOBAL", 12, "OUTLINE")
        f.happyText:Hide()
        -- hover area for the tooltip: mouse motion only, clicks reach the unit button
        local hv = CreateFrame("Frame", nil, f.textLayer)
        if hv.EnableMouseMotion then
            hv:EnableMouseMotion(true)
            if hv.EnableMouseClicks then pcall(hv.EnableMouseClicks, hv, false) end
        else
            hv:EnableMouse(true)
            if hv.SetPropagateMouseClicks then pcall(hv.SetPropagateMouseClicks, hv, true) end
        end
        hv:SetScript("OnEnter", function(self) Frame.HappinessTooltip(self) end)
        hv:SetScript("OnLeave", function() GameTooltip:Hide() end)
        hv:Hide()
        f.happyHover = hv
    end

    f.bars = {}
    for _, which in ipairs(BARS) do f.bars[which] = BuildBar(f, which) end

    -- incoming heals: two bars (mine, others) that start where the health
    -- fill ends and are as long as the whole bar, inside a clip frame that
    -- reaches past the bar's end by the allowed overheal
    local hp = { clip = CreateFrame("Frame", nil, f) }
    hp.clip:SetClipsChildren(true)
    hp.mine = CreateFrame("StatusBar", nil, hp.clip)
    hp.other = CreateFrame("StatusBar", nil, hp.clip)
    for _, b in ipairs({ hp.mine, hp.other }) do
        b:SetStatusBarTexture(FLAT)
        b:SetMinMaxValues(0, 1)
        b:SetValue(0)
    end
    hp.clip:Hide()
    f.healPred = hp
    f.health, f.power = f.bars.health, f.bars.power

    -- cast bar (on the line between health and power), icon as its child so
    -- both hide together; the icon may reach above and below the bar
    local c = CreateFrame("StatusBar", nil, f)
    c:SetMinMaxValues(0, 1)
    c.bg = c:CreateTexture(nil, "BACKGROUND")
    c.bg:SetAllPoints()
    c.edge = CreateFrame("Frame", nil, c)
    c.edge:SetAllPoints()
    c.border = MakeBorder(c.edge)
    c.iconFrame = CreateFrame("Frame", nil, c)
    c.icon = c.iconFrame:CreateTexture(nil, "ARTWORK")
    c.icon:SetAllPoints()
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.iconBorder = MakeBorder(c.iconFrame)
    c.text = c.edge:CreateFontString(nil, "OVERLAY")
    ns.Cast.Decorate(c)
    c:Hide()
    f.cast = c

    -- portrait (off by default)
    local p = CreateFrame("Frame", nil, f)
    p.bg = p:CreateTexture(nil, "BACKGROUND")
    p.bg:SetAllPoints()
    p.bg:SetColorTexture(0.03, 0.03, 0.04, 1)
    p.tex = p:CreateTexture(nil, "ARTWORK")
    p.tex:SetAllPoints()
    p.model = CreateFrame("PlayerModel", nil, p)
    p.model:SetAllPoints()
    p.edge = CreateFrame("Frame", nil, f)
    p.border = MakeBorder(p.edge)
    f.portrait = p

    f:HookScript("OnEnter", OnEnter)
    f:HookScript("OnLeave", OnLeave)

    f.ev = CreateFrame("Frame")
    f.ev.owner = f
    f.ev:SetScript("OnEvent", OnUnitEvent)

    -- buff / debuff icons
    f.auraRows = {
        debuffs = ns.Auras.NewRow(f, key .. " debuffs"),
        buffs = ns.Auras.NewRow(f, key .. " buffs"),
        edge = ns.Auras.NewRow(f, key .. " debuff edge"),
    }
    if key == "party" then        -- group frames: important buffs from anyone
        f.auraRows.important = ns.Auras.NewRow(f, key .. " important buffs")
    end

    Frame.LayoutInner(f)

    if secure then
        Frame.SetupSecure(f)
        ns.allFrames[#ns.allFrames + 1] = f
    end
    return f
end

function Frame.CreateSingle(key, unit, name)
    local f = CreateFrame("Button", name, UIParent, "SecureUnitButtonTemplate")
    f.hufLabel = key
    f:SetAttribute("unit", unit)
    Frame.Build(f, key, true)
    Frame.SetUnit(f, unit)
    f:HookScript("OnShow", function(self) Frame.Update(self) end)
    return f
end

---------------------------------------------------------------------------
-- Clicks: left = target, right = unit menu
---------------------------------------------------------------------------
local proxyCount = 0
-- 12.x gates the plain "togglemenu" on unit buttons; a hidden secure action
-- button opens the menu instead (the unit button runs "/click <proxy>").
local function MenuProxy(f)
    if f.menuProxy then return f.menuProxy end
    proxyCount = proxyCount + 1
    local name = "HUFMenuProxy" .. proxyCount
    local p = CreateFrame("Button", name, f, "SecureActionButtonTemplate")
    p:SetSize(1, 1)
    p:SetAlpha(0)
    p:EnableMouse(false)
    p:RegisterForClicks("AnyUp", "AnyDown")
    p:SetAttribute("type", "togglemenu")
    for i = 1, 5 do p:SetAttribute("type" .. i, "togglemenu") end
    p:SetAttribute("useparent-unit", true)
    p:SetAttribute("useOnKeyDown", false)
    p.macro = "/click " .. name
    f.menuProxy = p
    return p
end

function Frame.ApplyMenu(f)
    if not f.secure or InCombatLockdown() then return end
    if false then           -- the right-click menu is always the secure proxy (the "Direct" way was removed)
        f:SetAttribute("*macrotext2", nil)
        f:SetAttribute("*type2", "togglemenu")
    else
        local p = MenuProxy(f)
        -- a click-cast binding on plain right-click keeps "type2"
        if not (f.hufCCSet and f.hufCCSet.type2) then f:SetAttribute("type2", nil) end
        f:SetAttribute("*type2", "macro")
        f:SetAttribute("*macrotext2", p.macro)
    end
end

function Frame.SecureClicks(f)
    f:RegisterForClicks("AnyUp")
    f:SetAttribute("useOnKeyDown", false)      -- clicks and click-cast keys act on release
    f:SetAttribute("*type1", "target")
    Frame.ApplyMenu(f)
    if ns.db.global.clickCast then
        if type(ClickCastFrames) ~= "table" then ClickCastFrames = {} end
        ClickCastFrames[f] = true
    end
end

function Frame.Label(f) return f.hufLabel or f.key or "?" end

function Frame.SetupSecure(f)
    ns.RunOOC("clicks:" .. tostring(f), function() Frame.SecureClicks(f) end)
    f:HookScript("OnAttributeChanged", function(self, name, value)
        if name == "unit" then Frame.SetUnit(self, value) end
    end)
    f:HookScript("PreClick", function(self, button)
        ns.Log("click", "%s %s on unit %s (type=%s, menu=%s)", Frame.Label(self), button, self:GetAttribute("unit"),
            self:GetAttribute(button == "RightButton" and "*type2" or "*type1"), ns.db.global.menuMode)
    end)
    f:HookScript("OnShow", function(self) ns.LogBatch("units", "%s shown", Frame.Label(self)) end)
    f:HookScript("OnHide", function(self) ns.LogBatch("units", "%s hidden", Frame.Label(self)) end)
end

---------------------------------------------------------------------------
-- Unit and events
---------------------------------------------------------------------------
local function Poll(ev, elapsed)
    ev.t = (ev.t or 0) + elapsed
    if ev.t < 0.2 then return end
    ev.t = 0
    local f = ev.owner
    if f:IsVisible() then
        Frame.Update(f)
        ev.a = (ev.a or 0) + 1
        if ev.a >= 3 then ev.a = 0 Frame.RefreshAuras(f) end   -- auras ~ every 0.6 s
    end
end

function Frame.SetUnit(f, unit)
    if IsSecret(unit) then unit = nil end
    if f.hunit == unit and f.evUnit == unit then
        if unit then Frame.Update(f) end
        return
    end
    ns.LogBatch("units", "%s %s -> %s", Frame.Label(f), f.hunit, unit)
    f.hunit = unit
    f.evUnit = unit
    local ev = f.ev
    ev:UnregisterAllEvents()
    ev:SetScript("OnUpdate", nil)
    if not unit then Frame.SetAuraUnit(f, nil) ns.Cast.Stop(f.cast, true) return end
    for _, e in ipairs(UNIT_EVENTS) do pcall(ev.RegisterUnitEvent, ev, e, unit) end
    for _, e in ipairs(ns.Cast.EVENTS) do pcall(ev.RegisterUnitEvent, ev, e, unit) end
    Frame.SetAuraUnit(f, unit)
    -- target of target sends no unit events of its own: looked at 5x a second
    local info = ns.UNIT_BY_KEY[f.key]
    if info and info.polled then ev:SetScript("OnUpdate", Poll) end
    Frame.Update(f)
end

---------------------------------------------------------------------------
-- Layout (allowed in combat: nothing secure)
---------------------------------------------------------------------------
local JUSTIFY = { LEFT = "LEFT", RIGHT = "RIGHT" }
local function Justify(point)
    if point:find("LEFT") then return "LEFT" end
    if point:find("RIGHT") then return "RIGHT" end
    return "CENTER"
end

local function LayoutTexts(f, which)
    local bar = f.bars[which]
    local set = f.s.texts[which]
    local w = f.barWidth or f.s.width
    for _, a in ipairs(ns.ANCHORS) do
        local t = set[a]
        local fs = bar.texts[a]
        ns.ApplyFont(fs, t.font, t.size, t.outline)
        fs:ClearAllPoints()
        local inset = (a:find("LEFT") and 2) or (a:find("RIGHT") and -2) or 0
        fs:SetPoint(a, bar, a, inset + t.x, t.y)
        fs:SetJustifyH(Justify(a))
        -- a left text sharing its row with a right text is cut short ("Burnin...")
        -- instead of running into it
        local right = ns.db.global.shortenTexts and a:find("LEFT") and set[(a:gsub("LEFT", "RIGHT"))]
        if right and right.text ~= nil and right.text ~= "" then
            fs:SetWordWrap(false)
            fs:SetWidth(math.max(10, w * 0.6 - math.abs(t.x)))
        else
            fs:SetWidth(0)
        end
        -- a bar that is off (power bar off, a unit without power) shows no texts either
        fs:SetShown(t.text ~= nil and t.text ~= "" and bar:IsShown())
    end
end

function Frame.LayoutInner(f)
    local s = f.s
    local W, H = s.width, s.height
    local p = s.portrait
    local pw = 0

    -- frame background
    SetBackground(f.bg, s.frameBg, s.frameBgColor, s.frameBgAlpha)
    f.bg:ClearAllPoints()
    f.bg:SetPoint("TOPLEFT", -s.framePad, s.framePad)
    f.bg:SetPoint("BOTTOMRIGHT", s.framePad, -s.framePad)

    -- portrait: a square of the frame's height at one side
    local por = f.portrait
    por:ClearAllPoints()
    if p.enabled then
        pw = H
        por:SetSize(H, H)
        if p.side == "RIGHT" then por:SetPoint("TOPRIGHT") else por:SetPoint("TOPLEFT") end
        LayoutBorder(por.border, por, p.borderSize, p.borderColor, 1)
        por:Show()
        por.edge:Show()
    else
        por:Hide()
        por.edge:Hide()
    end
    local left = (p.enabled and p.side ~= "RIGHT") and (pw + p.gap) or 0
    local right = (p.enabled and p.side == "RIGHT") and (pw + p.gap) or 0
    f.barWidth = W - left - right

    -- bars: health on top, power (8 px) below
    local pb = s.power
    local showPower = pb.enabled and f.hasPower ~= false
    local h, pwr = f.health, f.power
    h:ClearAllPoints()
    pwr:ClearAllPoints()
    h:SetPoint("TOPLEFT", left, 0)
    h:SetPoint("TOPRIGHT", -right, 0)
    if showPower then
        h:SetHeight(math.max(1, H - pb.size - pb.gap))
        pwr:SetPoint("BOTTOMLEFT", left, 0)
        pwr:SetPoint("BOTTOMRIGHT", -right, 0)
        pwr:SetHeight(pb.size)
    else
        h:SetHeight(H)
    end
    pwr:SetShown(showPower)
    pwr.edge:SetShown(showPower)

    for _, which in ipairs(BARS) do
        local b = s[which]
        local bar = f.bars[which]
        local gradient = b.colorMode == "GRADIENT"
        bar:SetStatusBarTexture(gradient and FLAT or ns.TexturePath(b.texture))
        bar.grad:SetStatusBarTexture(RAMP)
        bar.shade:SetStatusBarTexture(ns.TexturePath(b.texture))
        local st = bar.shade:GetStatusBarTexture()
        if st and st.SetBlendMode then st:SetBlendMode("MOD") end
        bar.shade:SetStatusBarColor(1, 1, 1)
        for _, layer in ipairs({ bar, bar.grad, bar.shade }) do
            layer:SetOrientation("HORIZONTAL")
            layer:SetReverseFill(b.reverse)
            local t = layer:GetStatusBarTexture()
            if t then t:SetHorizTile(false) t:SetVertTile(false) end
        end
        for i, layer in ipairs({ bar.grad, bar.shade }) do
            layer:ClearAllPoints()
            layer:SetAllPoints(bar)
            layer:SetFrameLevel(bar:GetFrameLevel() + i)
            layer:SetShown(gradient and bar:IsShown())
        end
        SetBackground(bar.bg, b.bgTexture, b.bgColor, b.bgAlpha)
        bar.edge:SetAllPoints(bar)
        bar.edge:SetFrameLevel(bar:GetFrameLevel() + 3)
        LayoutBorder(bar.border, bar, b.borderSize, b.borderColor, b.borderAlpha)
        LayoutTexts(f, which)
    end
    Frame.LayoutHealPred(f)
    -- power bar right under the health bar, "line between" off: no line
    -- between them, one border around both (as EllesmereUI draws it)
    if showPower and pb.gap <= 0 and pb.divider == false then
        f.bars.health.border.lines[2]:Hide()
        f.bars.power.border.lines[1]:Hide()
    end
    local base = math.max(h:GetFrameLevel(), pwr:GetFrameLevel())
    Frame.LayoutCast(f, base + 4)
    f.textLayer:SetFrameLevel(base + 7)
    por.edge:SetFrameLevel(por:GetFrameLevel() + 2)
    Frame.LayoutAuras(f)
end

---------------------------------------------------------------------------
-- Cast bar (Cast.lua drives it)
---------------------------------------------------------------------------
function Frame.LayoutCast(f, level)
    local c, cb = f.cast, f.s.castBar
    if not c then return end
    if not (cb and cb.enabled) then ns.Cast.Stop(c, true) return end
    local h = f.health
    c:ClearAllPoints()
    c:SetFrameLevel(level or (h:GetFrameLevel() + 4))
    c:SetHeight(math.max(1, cb.height))
    local bs = cb.borderSize or 1
    local ix = 0
    if cb.icon then
        local ic = c.iconFrame
        ic:ClearAllPoints()
        ic:SetSize(cb.iconSize, cb.iconSize)
        -- at the left inner edge, centred on the line between the bars
        ic:SetPoint("LEFT", h, "BOTTOMLEFT", cb.x, cb.y)
        ic:SetFrameLevel(c:GetFrameLevel() + 2)
        LayoutBorder(c.iconBorder, ic, bs, f.s.health.borderColor, 1)
        ic:Show()
        ix = cb.iconSize + 1
    else
        c.iconFrame:Hide()
    end
    c:SetPoint("LEFT", h, "BOTTOMLEFT", cb.x + ix, cb.y)
    c:SetPoint("RIGHT", h, "BOTTOMRIGHT", 0, cb.y)
    c:SetStatusBarTexture(ns.TexturePath(cb.texture))
    c.bg:SetColorTexture(0.04, 0.04, 0.05, cb.bgAlpha or 0.85)
    c.edge:SetFrameLevel(c:GetFrameLevel() + 1)
    LayoutBorder(c.border, c, bs, f.s.health.borderColor, 1)
    ns.ApplyFont(c.text, cb.font, cb.fontSize, cb.outline)
    c.text:ClearAllPoints()
    local al = cb.textAlign or "CENTER"
    c.text:SetPoint(al, c, al, al == "LEFT" and 2 or (al == "RIGHT" and -2 or 0), 0)
    c.text:SetJustifyH(al)
    c.color = cb.color
    c.showText = cb.text
    c.showInterrupt = cb.interrupt
    c.interruptColor = cb.interruptColor
    if f.fake then return end
    if f.hunit and CastAllowed(f) then ns.Cast.Start(c, f.hunit) end
end

-- a made-up cast for the unlock preview
function Frame.FakeCast(f, icon, name)
    local c, cb = f.cast, f.s.castBar
    if not (c and cb and cb.enabled) then return end
    ns.Cast.Stop(c, true)
    c:SetStatusBarColor(cb.color.r, cb.color.g, cb.color.b)
    c:SetValue(0.6)
    c.icon:SetTexture(icon)
    c.text:SetText(name)
    c.text:SetShown(cb.text)
    c:Show()
end

---------------------------------------------------------------------------
-- Buffs and debuffs (Auras.lua does the work)
---------------------------------------------------------------------------
-- where a row sits: point on the row, point on the frame, the corner the
-- first icon takes, growth, offset sign (x, y). The row is as big as its
-- icons, so a row pinned by an edge's middle stays centred there. INSIDE_*
-- rows sit on the frame, "distance" keeps them off its edge.
local AURA_POS = {
    BELOW_LEFT   = { "TOPLEFT", "BOTTOMLEFT", "TOPLEFT", "RIGHT", "DOWN", 0, -1 },
    BELOW_CENTER = { "TOP", "BOTTOM", "TOPLEFT", "RIGHT", "DOWN", 0, -1 },
    BELOW_RIGHT  = { "TOPRIGHT", "BOTTOMRIGHT", "TOPRIGHT", "LEFT", "DOWN", 0, -1 },
    ABOVE_LEFT   = { "BOTTOMLEFT", "TOPLEFT", "BOTTOMLEFT", "RIGHT", "UP", 0, 1 },
    ABOVE_CENTER = { "BOTTOM", "TOP", "BOTTOMLEFT", "RIGHT", "UP", 0, 1 },
    ABOVE_RIGHT  = { "BOTTOMRIGHT", "TOPRIGHT", "BOTTOMRIGHT", "LEFT", "UP", 0, 1 },
    LEFT         = { "TOPRIGHT", "TOPLEFT", "TOPRIGHT", "LEFT", "DOWN", -1, 0 },
    RIGHT        = { "TOPLEFT", "TOPRIGHT", "TOPLEFT", "RIGHT", "DOWN", 1, 0 },
    INSIDE_TOPLEFT     = { "TOPLEFT", "TOPLEFT", "TOPLEFT", "RIGHT", "DOWN", 1, -1 },
    INSIDE_TOP         = { "TOP", "TOP", "TOPLEFT", "RIGHT", "DOWN", 0, -1 },
    INSIDE_TOPRIGHT    = { "TOPRIGHT", "TOPRIGHT", "TOPRIGHT", "LEFT", "DOWN", -1, -1 },
    INSIDE_LEFT        = { "LEFT", "LEFT", "TOPLEFT", "RIGHT", "DOWN", 1, 0 },
    INSIDE_CENTER      = { "CENTER", "CENTER", "TOPLEFT", "RIGHT", "DOWN", 0, 0 },
    INSIDE_RIGHT       = { "RIGHT", "RIGHT", "TOPRIGHT", "LEFT", "DOWN", -1, 0 },
    INSIDE_BOTTOMLEFT  = { "BOTTOMLEFT", "BOTTOMLEFT", "BOTTOMLEFT", "RIGHT", "UP", 1, 1 },
    INSIDE_BOTTOM      = { "BOTTOM", "BOTTOM", "BOTTOMLEFT", "RIGHT", "UP", 0, 1 },
    INSIDE_BOTTOMRIGHT = { "BOTTOMRIGHT", "BOTTOMRIGHT", "BOTTOMRIGHT", "LEFT", "UP", -1, 1 },
}
Frame.AURA_POS = AURA_POS

-- buff rows whose purge filter or type mark only means something on enemies
local PURGE_FILTERS = { PURGE = true, TEAM_PURGE = true, IMPORTANT_PURGE = true, AUTO_PURGE = true, MINE_PURGE = true }
local function EnemyOnly(a)
    return a and (PURGE_FILTERS[a.filter] or a.mark == "EDGE" or a.mark == "GLOW") and true or false
end
-- can you attack the frame's unit? (no unit / can't tell: yes, the setting as it is)
local function Hostile(f)
    local u = f.hunit
    if not u or not ns.Safe(UnitExists, u) then return true end
    local ok, can = pcall(UnitCanAttack, "player", u)
    if not ok or can == nil or (issecretvalue and issecretvalue(can)) then return true end
    return can and true or false
end
Frame.EnemyOnly, Frame.Hostile = EnemyOnly, Hostile

local IMPORTANT_CAND = { includeSpellIDs = ns.IMPORTANT_BUFFS }
local function AuraCfg(f, which)
    local a = f.s[which]
    -- buffs on someone you can't attack: a purge filter would show the buffs an
    -- enemy could dispel from them (with the golden glow): all buffs, no marks
    local friendly = false
    if which == "buffs" and EnemyOnly(a) then
        f.auraHostile = Hostile(f)
        friendly = not f.auraHostile
    end
    if not a then return { enabled = false, kind = "HELPFUL", size = 1, gap = 0, perRow = 1, rows = 1,
        countSize = 9, borderSize = 0, anchor = "TOPLEFT", growH = "RIGHT", growV = "DOWN", point = { "CENTER", f, "CENTER", 0, 0 } } end
    local filter = (friendly and PURGE_FILTERS[a.filter]) and "ALL" or a.filter
    if which == "important" then filter = "ALL" end
    local pos = AURA_POS[a.position] or AURA_POS.BELOW_LEFT
    local flow, growH = pos[3], pos[4]
    -- growth picked by hand: the first icon moves to the other side
    if (a.grow == "LEFT" or a.grow == "RIGHT") and a.grow ~= growH then
        growH = a.grow
        flow = (flow:find("^TOP") and "TOP" or "BOTTOM") .. (growH == "LEFT" and "RIGHT" or "LEFT")
    end
    return {
        enabled = a.enabled and f.s.enabled,
        kind = which == "debuffs" and "HARMFUL" or "HELPFUL",
        mine = which ~= "important" and a.mine or false, size = a.size, gap = a.gap, perRow = a.perRow, rows = a.rows,
        countSize = a.countSize, timer = a.timer, timerText = a.timerText, timerSize = a.timerSize,
        filter = filter, ccFirst = a.ccFirst, hideSated = a.hideSated,
        borderSize = a.borderSize,
        dispelBorder = which == "debuffs" and a.dispelBorder
                       or ((not friendly and (a.mark == "EDGE" or a.mark == "GLOW")) and a.mark or false),
        -- debuffs: the dispel filters show only removable ones (the glow); buffs: the purge filters
        glowAll = which == "debuffs" and a.glow and true or nil,
        purge = (which == "debuffs" and (a.filter == "DISPELLABLE" or a.filter == "TEAM" or a.filter == "AUTO_TEAM"))
                or which ~= "debuffs" and (filter == "PURGE" or filter == "TEAM_PURGE" or filter == "IMPORTANT_PURGE"
                                         or filter == "AUTO_PURGE"),
        purgeSize = a.purgeSize, glowSize = a.glowSize,
        anchor = flow, growH = growH, growV = pos[5],
        point = { pos[1], f, pos[2], a.x + pos[6] * a.offset, a.y + pos[7] * a.offset },
        level = f.textLayer and (f.textLayer:GetFrameLevel() + 2) or nil,
        -- important buffs: only these spells, from anyone
        spellIDs = which == "important" and ns.IMPORTANT_BUFFS or nil,
        spellCand = which == "important" and IMPORTANT_CAND or nil,
        stackSame = which == "important" or nil,    -- one icon per buff, the number of casters on it
    }
end

-- an edge round the whole frame in the colour of a debuff's type (magic
-- blue, curse purple, ...) while the unit has one that can be removed: one
-- invisible aura button the size of the frame plus the edge, whose four
-- sides the game shows and tints (works while auras are hidden)
local function EdgeCfg(f)
    local a = f.s.debuffs
    local mode = a.debuffEdge or "OFF"
    local e = math.max(1, a.dispelEdgeSize or 2)
    local w, h = f.s.width + 2 * e, f.s.height + 2 * e
    return {
        enabled = mode ~= "OFF" and f.s.enabled, highlight = true,
        kind = "HARMFUL", mine = false,
        filter = (mode == "MINE" and "DISPELLABLE") or (mode == "TEAM" and "TEAM") or "AUTO_TEAM",
        size = w, width = w, height = h, edge = e, gap = 0, perRow = 1, rows = 1,
        countSize = 9, timer = false, timerText = false, timerSize = 0,
        borderSize = 0, dispelBorder = true,
        anchor = "CENTER", growH = "RIGHT", growV = "DOWN",
        point = { "CENTER", f, "CENTER", 0, 0 },
        level = f.textLayer and (f.textLayer:GetFrameLevel() + 1) or nil,
    }
end

function Frame.LayoutAuras(f)
    if not f.auraRows then return end
    for which, row in pairs(f.auraRows) do
        local cfg = which == "edge" and EdgeCfg(f) or AuraCfg(f, which)
        if f.secure then
            row:Configure(cfg)
        else
            row:Preview(cfg, (which == "edge" and 0) or (which == "debuffs" and 3) or (which == "important" and 2) or 4)     -- unlock mode
        end
    end
end

function Frame.SetAuraUnit(f, unit)
    if not f.auraRows or not f.secure then return end
    for _, row in pairs(f.auraRows) do row:SetUnit(unit) end
end

function Frame.RefreshAuras(f)
    if not f.auraRows or not f.secure then return end
    for _, row in pairs(f.auraRows) do row:Refresh() end
end

function Frame.LayoutSecure(f)
    if f.secure and InCombatLockdown() then return false end
    f:SetSize(f.s.width, f.s.height)
    if f.secure then Frame.ApplyMenu(f) end
    return true
end

---------------------------------------------------------------------------
-- Colours
---------------------------------------------------------------------------
-- percent 0..1 of a bar when readable, else nil
local function Fraction(f, which, ptype)
    if f.fake then
        if which == "health" then return f.fake.hp / f.fake.maxhp end
        return f.fake.maxpower > 0 and f.fake.power / f.fake.maxpower or 0
    end
    local cur, max
    if which == "health" then cur, max = ns.Safe(UnitHealth, f.hunit), ns.Safe(UnitHealthMax, f.hunit)
    else cur, max = ns.Safe(UnitPower, f.hunit, ptype), ns.Safe(UnitPowerMax, f.hunit, ptype) end
    if cur and max and max > 0 then return cur / max end
    return nil
end

function Frame.ColorBar(f, which, ptype, ptoken)
    local b = f.s[which]
    local bar = f.bars[which]
    local fake, unit = f.fake, f.hunit
    bar.grad:SetAlpha(1)
    if which == "health" then
        -- offline: a full bar in light grey, never a gradient
        local offline
        if fake then offline = fake.offline else offline = IsOffline(unit) end
        if offline then
            bar.grad:SetAlpha(0)
            bar:SetStatusBarColor(OFFLINE_GREY.r, OFFLINE_GREY.g, OFFLINE_GREY.b)
            return
        end
    end
    if b.deadGray and which == "health" then
        local gray
        if fake then gray = fake.dead else gray = IsGray(unit) end
        if gray then
            bar.grad:SetAlpha(0)
            bar:SetStatusBarColor(DEAD_GREY.r, DEAD_GREY.g, DEAD_GREY.b)
            return
        end
    end
    local mode = b.colorMode
    if mode == "GRADIENT" then
        local a, z = ns.GradientColors(b)
        bar:SetStatusBarColor(a.r, a.g, a.b)
        bar.grad:SetStatusBarColor(z.r, z.g, z.b)
        return
    end
    if mode == "STATUS" then
        if fake then
            local c = ns.StatusColor(b, Fraction(f, which) or 1)
            bar:SetStatusBarColor(c.r, c.g, c.b)
            return
        end
        local ok, r, g, bl = ns.UnitStatusColor(unit, b, which == "power", ptype)
        if ok then bar:SetStatusBarColor(r, g, bl) return end
    end
    local c
    if mode == "CLASS" then
        if fake then c = ns.FakeColor(fake) else c = ns.UnitColor(unit, b.npcReaction) end
    elseif mode == "TYPE" then
        c = which == "health" and ns.HealthTypeColor() or ns.PowerColor(ptoken)
    end
    c = c or b.color
    bar:SetStatusBarColor(c.r, c.g, c.b)
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
-- the same range and value on a bar and its gradient layers (may be secret)
local function SetValues(bar, max, cur)
    for _, layer in ipairs({ bar, bar.grad, bar.shade }) do
        pcall(layer.SetMinMaxValues, layer, 0, max)
        pcall(layer.SetValue, layer, cur)
    end
end

function Frame.UpdateHealth(f)
    local bar = f.health
    if f.fake then
        if f.fake.offline then SetValues(bar, 1, 1)
        else SetValues(bar, f.fake.maxhp, f.fake.dead and 0 or f.fake.hp) end
    elseif f.hunit and IsOffline(f.hunit) then
        SetValues(bar, 1, 1)
    elseif f.hunit then
        local okM, max = pcall(UnitHealthMax, f.hunit)
        local okC, cur = pcall(UnitHealth, f.hunit)
        if okM and okC then SetValues(bar, max, cur) end
    end
    Frame.ColorBar(f, "health")
    Frame.UpdateHealPred(f)
end

---------------------------------------------------------------------------
-- Incoming heals (the game's heal prediction; values may be secret, they
-- only go to SetMinMaxValues / SetValue)
---------------------------------------------------------------------------
function Frame.LayoutHealPred(f)
    local hp, c = f.healPred, f.s.healPred
    if not hp then return end
    if not (c and c.enabled) then hp.clip:Hide() return end
    local h = f.health
    local rev = f.s.health.reverse
    local w = f.barWidth or f.s.width
    local over = math.max(0, c.overheal or 0) * w / 100
    hp.clip:ClearAllPoints()
    if rev then
        hp.clip:SetPoint("TOPLEFT", h, "TOPLEFT", -over, 0)
        hp.clip:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", 0, 0)
    else
        hp.clip:SetPoint("TOPLEFT", h, "TOPLEFT", 0, 0)
        hp.clip:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", over, 0)
    end
    hp.clip:SetFrameLevel(h:GetFrameLevel() + 2)     -- above the fill and its shading, below the border
    local tex = ns.TexturePath(f.s.health.texture)
    local fill = h:GetStatusBarTexture()
    local a, b = rev and "TOPRIGHT" or "TOPLEFT", rev and "TOPLEFT" or "TOPRIGHT"
    local a2, b2 = rev and "BOTTOMRIGHT" or "BOTTOMLEFT", rev and "BOTTOMLEFT" or "BOTTOMRIGHT"
    local prev = fill
    for i, bar in ipairs({ hp.mine, hp.other }) do
        bar:SetStatusBarTexture(tex)
        bar:SetOrientation("HORIZONTAL")
        bar:SetReverseFill(rev)
        bar:ClearAllPoints()
        bar:SetPoint(a, prev, b, 0, 0)
        bar:SetPoint(a2, prev, b2, 0, 0)
        bar:SetWidth(w)
        local alpha = i == 1 and c.alpha or c.alpha * 0.7
        bar:SetStatusBarColor(c.color.r, c.color.g, c.color.b, alpha)
        prev = bar:GetStatusBarTexture()
    end
    hp.clip:Show()
    Frame.UpdateHealPred(f)
end

local function Calculator(hp)
    if hp.calc ~= nil then return hp.calc end
    hp.calc = false
    if CreateUnitHealPredictionCalculator and UnitGetDetailedHealPrediction then
        local ok, calc = pcall(CreateUnitHealPredictionCalculator)
        if ok and calc then
            -- clamp at maximum health, not at the missing part: the clip frame
            -- decides how far past full the bars may show
            local modes = Enum and Enum.UnitIncomingHealClampMode
            if calc.SetIncomingHealClampMode and modes and modes.MaximumHealth then
                pcall(calc.SetIncomingHealClampMode, calc, modes.MaximumHealth)
            end
            hp.calc = calc
        end
    end
    return hp.calc
end

function Frame.UpdateHealPred(f)
    local hp, c = f.healPred, f.s.healPred
    if not hp or not (c and c.enabled) then return end
    local mine, others, max
    if f.fake then
        max, mine, others = f.fake.maxhp, (not f.fake.dead and not f.fake.offline) and f.fake.incoming or 0, 0
    elseif f.hunit and not IsGray(f.hunit) then
        local unit = f.hunit
        local okM, m = pcall(UnitHealthMax, unit)
        max = okM and m or nil
        local calc = Calculator(hp)
        if calc then
            local ok = pcall(UnitGetDetailedHealPrediction, unit, "player", calc)
            if ok then
                local okI, _, my, oth = pcall(calc.GetIncomingHeals, calc)
                if okI then mine, others = my, oth end
            end
        elseif UnitGetIncomingHeals then
            local okA, all = pcall(UnitGetIncomingHeals, unit)
            local okP, my = pcall(UnitGetIncomingHeals, unit, "player")
            if okA and okP and not IsSecret(all) and not IsSecret(my) then
                mine, others = my or 0, math.max(0, (all or 0) - (my or 0))
            elseif okA then
                mine, others = all, 0
            end
        end
    end
    if max == nil then mine, others, max = 0, 0, 1 end
    for i, bar in ipairs({ hp.mine, hp.other }) do
        if not pcall(bar.SetMinMaxValues, bar, 0, max) then bar:SetMinMaxValues(0, 1) end
        if not pcall(bar.SetValue, bar, (i == 1 and mine or others) or 0) then bar:SetValue(0) end
    end
end

function Frame.UpdatePower(f)
    local pb = f.s.power
    if not pb.enabled then return end
    local bar = f.power
    local has, ptype, token
    if f.fake then
        has = f.fake.maxpower > 0
        token = f.fake.powerToken or "MANA"
        if has then SetValues(bar, f.fake.maxpower, f.fake.power) end
    else
        local unit = f.hunit
        if not unit then return end
        local ok, pt, ptoken = pcall(UnitPowerType, unit)
        if ok and not IsSecret(pt) then ptype = pt end
        if ok and not IsSecret(ptoken) then token = ptoken end
        has = ns.HasPower(unit)
        if has then
            local okM, max = pcall(UnitPowerMax, unit, ptype)
            local okC, cur = pcall(UnitPower, unit, ptype)
            if okM and okC then SetValues(bar, max, cur) end
        end
    end
    has = has and true or false
    if (f.hasPower ~= false) ~= has then
        f.hasPower = has
        Frame.LayoutInner(f)
    end
    Frame.ColorBar(f, "power", ptype, token)
end

function Frame.UpdateTexts(f)
    for _, which in ipairs(BARS) do
        local bar = f.bars[which]
        local set = f.s.texts[which]
        for _, a in ipairs(ns.ANCHORS) do
            local t = set[a]
            if t.text ~= "" then
                local fs = bar.texts[a]
                ns.SetTemplateText(fs, f, t.text)
                local c, alpha = nil, 1
                if t.colorMode == "STATUS" then
                    -- health status colours of this frame's health bar;
                    -- "Offline" / "Dead" / "Ghost" always readable in light grey
                    local word
                    if f.fake then word = f.fake.offline or f.fake.dead
                    else word = ns.StatusWord and ns.StatusWord(f.hunit) end
                    if word then
                        c = OFFLINE_GREY
                    elseif f.fake then
                        local pct = f.fake.dead and 0 or f.fake.hp / f.fake.maxhp
                        c = ns.StatusColor(f.s.health, pct)
                        if t.hideFull and pct >= 1 then alpha = 0 end
                    else
                        local ok, r, g, bl, a = ns.UnitStatusColor(f.hunit, f.s.health, false, nil, t.hideFull)
                        if ok and pcall(fs.SetTextColor, fs, r, g, bl, a) then c = false
                        elseif ok then pcall(fs.SetTextColor, fs, r, g, bl) c = false end
                    end
                elseif t.colorMode == "CUSTOM" then c = t.color
                elseif t.colorMode == "ACCENT" then c = ns.AccentColor()
                elseif t.colorMode == "CLASS" then
                    if f.fake then c = ns.FakeColor(f.fake) else c = ns.UnitColor(f.hunit, true) end
                end
                if c ~= false then
                    c = c or { r = 1, g = 1, b = 1 }
                    fs:SetTextColor(c.r, c.g, c.b, alpha)
                end
            end
        end
    end
end

local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
function Frame.UpdatePortrait(f)
    local p = f.s.portrait
    local por = f.portrait
    if not p.enabled then return end
    local unit, fake = f.hunit, f.fake
    if p.mode == "3D" and not fake then
        por.tex:Hide()
        por.model:Show()
        pcall(por.model.SetUnit, por.model, unit)
        pcall(por.model.SetPortraitZoom, por.model, 1)
        pcall(por.model.SetCamDistanceScale, por.model, 1)
        return
    end
    por.model:Hide()
    por.tex:Show()
    local class
    if fake then class = fake.class
    else
        local ok, _, c = pcall(UnitClass, unit)
        if ok and not IsSecret(c) then class = c end
    end
    if (p.mode == "CLASS" or fake) and class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
        por.tex:SetTexture(CLASS_ICONS)
        por.tex:SetTexCoord(unpack(CLASS_ICON_TCOORDS[class]))
    elseif fake then
        por.tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        por.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    else
        por.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if SetPortraitTexture then pcall(SetPortraitTexture, por.tex, unit) end
    end
end

---------------------------------------------------------------------------
-- Hunter pet happiness (right side of the pet's health bar)
---------------------------------------------------------------------------
-- Forever: C_PetInfo.GetPetHappiness() (1 unhappy, 2 content, 3 happy),
-- hunter pets only (HasPetUI), with the stock pet frame's atlases
local HAPPY_ATLAS = { [1] = "UI-PetMad", [2] = "UI-PetNeutral", [3] = "UI-PetHappiness" }
local HAPPY_TEXT = { [1] = { "Unhappy", 1, 0.25, 0.25 }, [2] = { "Content", 1, 0.82, 0 }, [3] = { "Happy", 0.3, 1, 0.3 } }

local function ReadHappiness()
    local fn = (C_PetInfo and C_PetInfo.GetPetHappiness) or GetPetHappiness
    if not fn then return nil end
    if HasPetUI then
        local okH, _, hunterPet = pcall(HasPetUI)
        if okH and not ns.IsSecret(hunterPet) and not hunterPet then return nil end
    end
    local ok, v = pcall(fn)
    if ok and not ns.IsSecret(v) then return v end
end

function Frame.UpdateHappiness(f)
    if not f.happyIcon then return end
    local c = f.s.happiness
    local h
    if c and c.enabled then h = f.fake and 3 or ReadHappiness() end
    if not HAPPY_ATLAS[h] then
        f.happyIcon:Hide() f.happyText:Hide()
        if f.happyHover then f.happyHover:Hide() end
        return
    end
    local anchor = f.health
    if c.mode == "TEXT" then
        f.happyIcon:Hide()
        local t = HAPPY_TEXT[h]
        ns.ApplyFont(f.happyText, "GLOBAL", c.size, "OUTLINE")
        f.happyText:ClearAllPoints()
        f.happyText:SetPoint("RIGHT", anchor, "RIGHT", c.x, c.y)
        f.happyText:SetText(t[1])
        f.happyText:SetTextColor(t[2], t[3], t[4])
        f.happyText:Show()
        f.happyHover:ClearAllPoints()
        f.happyHover:SetAllPoints(f.happyText)
        f.happyHover:Show()
    else
        f.happyText:Hide()
        if f.happyAtlas ~= h then
            if not (f.happyIcon.SetAtlas and pcall(f.happyIcon.SetAtlas, f.happyIcon, HAPPY_ATLAS[h])) then
                -- older clients: the classic face sheet
                local coords = { [1] = { 0.375, 0.5625 }, [2] = { 0.1875, 0.375 }, [3] = { 0, 0.1875 } }
                f.happyIcon:SetTexture("Interface\\PetPaperDollFrame\\UI-PetHappiness")
                f.happyIcon:SetTexCoord(coords[h][1], coords[h][2], 0, 0.359375)
            end
            f.happyAtlas = h
        end
        f.happyIcon:SetSize(c.size, c.size)
        f.happyIcon:ClearAllPoints()
        f.happyIcon:SetPoint("RIGHT", anchor, "RIGHT", c.x, c.y)
        f.happyIcon:Show()
        f.happyHover:ClearAllPoints()
        f.happyHover:SetAllPoints(f.happyIcon)
        f.happyHover:Show()
    end
end

-- the stock pet frame's tooltip: mood, damage share, loyalty trend, diet
function Frame.HappinessTooltip(owner)
    local fn = (C_PetInfo and C_PetInfo.GetPetHappiness) or GetPetHappiness
    if not fn then return end
    local ok, h, dmg, loyalty = pcall(fn)
    if not ok or ns.IsSecret(h) then return end
    local text = (h == 1 and (PET_HAPPINESS1 or "Unhappy")) or (h == 2 and (PET_HAPPINESS2 or "Content"))
        or (h == 3 and (PET_HAPPINESS3 or "Happy"))
    local fake = owner:GetParent() and owner:GetParent():GetParent() and owner:GetParent():GetParent().fake
    if fake then text, dmg, loyalty = PET_HAPPINESS3 or "Happy", 125, 1 end
    if not text then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(text)
    if dmg and not ns.IsSecret(dmg) and PET_DAMAGE_PERCENTAGE then
        GameTooltip:AddLine(PET_DAMAGE_PERCENTAGE:format(dmg), 1, 1, 1)
    end
    if loyalty and not ns.IsSecret(loyalty) then
        if loyalty < 0 and LOSING_LOYALTY then GameTooltip:AddLine(LOSING_LOYALTY, 1, 0.3, 0.3)
        elseif loyalty > 0 and GAINING_LOYALTY then GameTooltip:AddLine(GAINING_LOYALTY, 0.3, 1, 0.3) end
    end
    local foods = C_PetInfo and C_PetInfo.GetPetFoodTypes
    if foods then
        local okF, diet = pcall(foods)
        if okF and type(diet) == "table" and #diet > 0 then
            local line = PET_DIET_TEMPLATE and PET_DIET_TEMPLATE:format(table.concat(diet, PET_FOOD_DELIMIT or ", "))
                or ("Diet: " .. table.concat(diet, ", "))
            GameTooltip:AddLine(line, 1, 0.82, 0, true)
        end
    end
    GameTooltip:Show()
end

do
    local hev = CreateFrame("Frame")
    hev:SetScript("OnEvent", function(_, event, unit, ptype)
        if event == "UNIT_POWER_UPDATE" and ptype ~= "HAPPINESS" then return end
        local f = ns.singles and ns.singles.pet
        if f then
            Frame.UpdateHappiness(f)
            -- the pet's state may not read yet right after it appears
            C_Timer.After(1, function() Frame.UpdateHappiness(f) end)
        end
    end)
    for _, e in ipairs({ "PET_UI_UPDATE", "PLAYER_ENTERING_WORLD" }) do pcall(hev.RegisterEvent, hev, e) end
    pcall(hev.RegisterUnitEvent, hev, "UNIT_HAPPINESS", "pet")
    pcall(hev.RegisterUnitEvent, hev, "UNIT_PET", "player")
    pcall(hev.RegisterUnitEvent, hev, "UNIT_POWER_UPDATE", "pet")
end

function Frame.Update(f)
    if not f.fake and not (f.hunit and Exists(f.hunit)) then return end
    Frame.UpdateHealth(f)
    Frame.UpdatePower(f)
    Frame.UpdateTexts(f)
    Frame.UpdatePortrait(f)
    Frame.UpdateHappiness(f)
    Frame.UpdateRaidIcon(f)
    Frame.UpdateRes(f)
    if not f.fake and f.cast then
        if CastAllowed(f) then ns.Cast.Start(f.cast, f.hunit)
        elseif f.s.castBar and f.s.castBar.enabled then ns.Cast.Stop(f.cast, true) end
    end
    Frame.UpdateRange(f)
    pcall(Frame.UpdateAuraSight, f)
end

-- a group member the game can't see (another zone, far away, offline): no
-- buff / debuff icons (the game shows every aura of such a unit, unfiltered);
-- the debuff edge round the frame stays
function Frame.UpdateAuraSight(f)
    local rows = f.auraRows
    if not rows then return end
    local unit, seen = f.hunit, true
    if unit and not f.fake and f.s and f.s.group then
        local okV, vis = pcall(UnitIsVisible, unit)
        if okV and not ns.IsSecret(vis) and not vis then seen = false end
        local okC, conn = pcall(UnitIsConnected, unit)
        if okC and not ns.IsSecret(conn) and conn == false then seen = false end
    end
    for which, row in pairs(rows) do
        if which ~= "edge" and row.SetMuted then row:SetMuted(not seen) end
    end
end

-- a once-a-second look as well (the range event isn't on every client)
C_Timer.NewTicker(1, function()
    if not ns.db then return end
    for _, f in ipairs(ns.allFrames) do
        if f.s and f.s.group and f.s.group.range and f:IsVisible() then pcall(Frame.UpdateRange, f) end
        if f.s and f.s.group and f:IsVisible() then pcall(Frame.UpdateAuraSight, f) end
    end
end)

-- group members out of range faded (EllesmereUI's way: UnitInRange's answer,
-- secret or not, straight into SetAlphaFromBoolean); yourself and frames
-- without the option at their normal opacity, offline members at 80%
function Frame.UpdateRange(f)
    local a = f.s.alpha
    local g = f.s.group
    local unit = f.hunit
    if f.fake or not (g and g.range) or not unit then f:SetAlpha(a) return end
    local okP, me = pcall(UnitIsUnit, unit, "player")
    if okP and ns.Bool(me) then f:SetAlpha(a) return end
    local okC, conn = pcall(UnitIsConnected, unit)
    if okC and not ns.IsSecret(conn) and conn == false then f:SetAlpha(a * 0.8) return end
    local ok, inRange = pcall(UnitInRange, unit)
    if ok and inRange ~= nil and f.SetAlphaFromBoolean then
        if pcall(f.SetAlphaFromBoolean, f, inRange, a, a * g.rangeAlpha) then return end
    end
    if ok and not ns.IsSecret(inRange) and inRange == false then f:SetAlpha(a * g.rangeAlpha) else f:SetAlpha(a) end
end

function Frame.Apply(f)
    f.s = ns.UnitSettings(f.key)
    Frame.LayoutSecure(f)
    Frame.LayoutInner(f)
    Frame.Update(f)
end

---------------------------------------------------------------------------
-- Every frame at once
---------------------------------------------------------------------------
function ns.ForEachFrame(fn)
    for _, f in ipairs(ns.allFrames) do fn(f) end
end

function ns.UpdateAllNames()
    ns.ForEachFrame(function(f) if f:IsVisible() then Frame.UpdateTexts(f) end end)
    if ns.UpdatePreviews then ns.UpdatePreviews() end
end

local function UpdateUnit(unit)
    ns.ForEachFrame(function(f) if f.hunit == unit then Frame.Update(f) end end)
end
ns.UpdateUnit = UpdateUnit

local function RefreshUnitAuras(unit)
    ns.ForEachFrame(function(f)
        if f.hunit ~= unit then return end
        -- friend <-> enemy: the buff row's purge filter / marks on or off
        if f.auraRows and f.s and EnemyOnly(f.s.buffs) and Hostile(f) ~= f.auraHostile then
            pcall(Frame.LayoutAuras, f)
        end
        Frame.RefreshAuras(f)
    end)
end

ns.On("INCOMING_RESURRECT_CHANGED", function(unit)
    ns.ForEachFrame(function(f) if not unit or f.hunit == unit then Frame.UpdateRes(f) end end)
end)

ns.On("RAID_TARGET_UPDATE", function()
    ns.ForEachFrame(function(f) if f:IsVisible() then Frame.UpdateRaidIcon(f) end end)
end)

ns.On("PLAYER_TARGET_CHANGED", function()
    UpdateUnit("target")
    UpdateUnit("targettarget")
    RefreshUnitAuras("target")
    RefreshUnitAuras("targettarget")
end)
-- a duel, mind control, ...: the unit turned friend or enemy
ns.On("UNIT_FACTION", function(unit)
    if unit == "target" or unit == "targettarget" or unit == "focus" or unit == "focustarget" then
        RefreshUnitAuras(unit)
    end
end)
ns.On("UNIT_TARGET", function(unit)
    if unit == "target" then
        UpdateUnit("targettarget")
        RefreshUnitAuras("targettarget")
    end
end)
-- the pet came, went or changed
ns.On("UNIT_PET", function(unit)
    if unit == "player" then
        UpdateUnit("pet")
        RefreshUnitAuras("pet")
    end
end)
ns.On("PLAYER_ENTERING_WORLD", function()
    ns.ForEachFrame(function(f) if f.hunit then Frame.Update(f) end end)
end)
