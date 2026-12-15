-- HUF: group frames (party). A secure group header (SecureGroupHeaderTemplate)
-- makes one SecureUnitButton per member, so they are real unit frames:
-- clicks, @mouseover macros and click-casting work on them.
--
-- Options: myself in the group or not, horizontal / vertical, sorted by name,
-- by Blizzard's party order or by class. Raid frames come later: in a raid
-- the group frames hide.
--
-- The header makes its buttons itself (also in combat), so all 5 are made
-- right after login, outside combat; HUF builds its bars into each one there.

local _, ns = ...
local Frame = ns.Frame

local G = {}
ns.Group = G
G.buttons = {}

local CLASS_ORDER = "WARRIOR,PALADIN,DEATHKNIGHT,DEMONHUNTER,ROGUE,MONK,DRUID,HUNTER,SHAMAN,EVOKER,MAGE,WARLOCK,PRIEST"
local VISIBILITY = "[group:raid] hide; [group] show; hide"

local function S() return ns.db.units.party end

-- growth directions: header point, x / y step sign, the corner the header
-- is anchored by (the first member stays where s.point puts its top left)
local GROWTH = {
    DOWN  = { point = "TOP",    dx = 0,  dy = -1, corner = "TOPLEFT" },
    UP    = { point = "BOTTOM", dx = 0,  dy = 1,  corner = "BOTTOMLEFT" },
    RIGHT = { point = "LEFT",   dx = 1,  dy = 0,  corner = "TOPLEFT" },
    LEFT  = { point = "RIGHT",  dx = -1, dy = 0,  corner = "TOPRIGHT" },
}
G.GROWTH = GROWTH
function G.Growth(o)
    local key = o.orientation
    if key == "VERTICAL" then key = "DOWN" elseif key == "HORIZONTAL" then key = "RIGHT" end
    return GROWTH[key] or GROWTH.DOWN, key
end

-- padding between the frames: its own value for each direction
function G.Spacing(o)
    local g = G.Growth(o)
    if g.dx ~= 0 then return o.spacingH or o.spacing or 2 end
    return o.spacing or 10
end

-- puts a group frame (the header or its preview) so its first member's top
-- left corner is at s.point
function G.Place(frame, s)
    local g = G.Growth(s.group)
    local p = s.point
    local x, y = p[3] or 0, p[4] or 0
    if g.corner == "BOTTOMLEFT" then y = y - s.height
    elseif g.corner == "TOPRIGHT" then x = x + s.width end
    frame:ClearAllPoints()
    frame:SetPoint(g.corner, UIParent, p[2] or "TOPLEFT", x, y)
end

-- runs in the header's restricted environment for every new button
local function InitSnippet(w, h)
    return ([[
        self:SetWidth(%d)
        self:SetHeight(%d)
        self:SetAttribute("*type1", "target")
        self:SetAttribute("useOnKeyDown", false)
        self:GetParent():CallMethod("HUFInitButton", self:GetName())
    ]]):format(w, h)
end

-- HUF's bars and texts go into a button the header just made
local function InitButton(header, name)
    local b = name and _G[name]
    if not b or b.hufBuilt then return end
    b.hufBuilt = true
    local n = #G.buttons + 1
    b.hufLabel = "party" .. n
    b.previewTitle = "Group"
    local ok, err = pcall(Frame.Build, b, "party", true)
    if not ok then ns.LogError("group button " .. n, err) return end
    b:HookScript("OnShow", function(self) Frame.Update(self) G.UpdateThreat(self) end)
    G.buttons[n] = b
    Frame.SetUnit(b, b:GetAttribute("unit"))
    G.UpdateThreat(b)
    G.MakePet(b, n)
    if ns.ClickCast then ns.ClickCast.Register(b) end
    ns.Log("frame", "made group button %d (%s)", n, name)
end

-- Every change to the header runs inside a secure snippet (a secure
-- handler's Execute): the header and its update code then never carry HUF's
-- taint. Set from plain addon code, the header remembered that taint and its
-- own later updates in combat were blocked (ADDON_ACTION_BLOCKED
-- HUF_Party:SetHeight() and friends, 5x a second).
local APPLY = [[
    local h = self:GetFrameRef("header")
    local point = self:GetAttribute("huf-point")
    if h:GetAttribute("point") ~= point then
        -- the header adds a new anchor to the old one: clear the old first
        for i = 1, 5 do
            local b = self:GetFrameRef("button" .. i)
            if b then b:ClearAllPoints() end
        end
    end
    h:SetAttribute("showPlayer", self:GetAttribute("huf-showPlayer"))
    h:SetAttribute("point", point)
    h:SetAttribute("xOffset", self:GetAttribute("huf-xOffset"))
    h:SetAttribute("yOffset", self:GetAttribute("huf-yOffset"))
    h:SetAttribute("groupBy", self:GetAttribute("huf-groupBy"))
    h:SetAttribute("groupingOrder", self:GetAttribute("huf-groupingOrder"))
    h:SetAttribute("sortMethod", self:GetAttribute("huf-sortMethod"))
    h:SetAttribute("initialConfigFunction", self:GetAttribute("huf-init"))
]]

-- makes all 5 buttons now, outside combat: one unit (me, solo) shown from
-- index -3 = 5 buttons, then back to normal
local CREATE = [[
    local h = self:GetFrameRef("header")
    h:SetAttribute("template", "SecureUnitButtonTemplate")
    h:SetAttribute("templateType", "Button")
    h:SetAttribute("showParty", true)
    h:SetAttribute("showRaid", false)
    h:SetAttribute("showSolo", true)
    h:SetAttribute("showPlayer", true)
    h:SetAttribute("startingIndex", -3)
    h:Show()
    h:SetAttribute("startingIndex", 1)
    h:SetAttribute("showSolo", false)
    h:SetAttribute("showPlayer", self:GetAttribute("huf-showPlayer"))
]]

-- the wanted header settings, as attributes of the controller
local function Wanted(ctl)
    local s = S()
    local o = s.group
    local g = G.Growth(o)
    ctl:SetAttribute("huf-showPlayer", o.showPlayer and true or false)
    ctl:SetAttribute("huf-point", g.point)
    local sp = G.Spacing(o)
    ctl:SetAttribute("huf-xOffset", g.dx * sp)
    ctl:SetAttribute("huf-yOffset", g.dy * sp)
    if o.sort == "CLASS" then
        ctl:SetAttribute("huf-groupBy", "CLASS")
        ctl:SetAttribute("huf-groupingOrder", CLASS_ORDER)
        ctl:SetAttribute("huf-sortMethod", "NAME")
    else
        ctl:SetAttribute("huf-groupBy", nil)
        ctl:SetAttribute("huf-groupingOrder", nil)
        ctl:SetAttribute("huf-sortMethod", o.sort == "INDEX" and "INDEX" or "NAME")
    end
    ctl:SetAttribute("huf-init", InitSnippet(s.width, s.height))
end

local function RefButtons(ctl)
    for i, b in ipairs(G.buttons) do ctl:SetFrameRef("button" .. i, b) end
end

local function Create()
    if G.header then return end
    local h = CreateFrame("Frame", "HUF_Party", UIParent, "SecureGroupHeaderTemplate")
    G.header = h
    h.HUFInitButton = InitButton
    h:SetClampedToScreen(true)
    local ctl = CreateFrame("Frame", "HUF_PartyControl", UIParent, "SecureHandlerBaseTemplate")
    G.control = ctl
    ctl:SetFrameRef("header", h)
    Wanted(ctl)
    ctl:Execute(APPLY)
    ctl:Execute(CREATE)
    RefButtons(ctl)
    ns.Log("frame", "group header made, %d buttons", #G.buttons)
end

function G.Apply()
    local h = G.header
    if not h then return end
    local s = S()
    ns.RunOOC("group:apply", function()
        local ctl = G.control
        RefButtons(ctl)
        Wanted(ctl)
        ctl:Execute(APPLY)
        h:SetScale(s.scale)
        G.Place(h, s)
        local want = s.enabled and VISIBILITY or "hide"
        if h.hufWatch ~= want then
            UnregisterStateDriver(h, "visibility")
            RegisterStateDriver(h, "visibility", want)
            h.hufWatch = want
        end
        for _, b in ipairs(G.buttons) do Frame.LayoutSecure(b) end
        ns.Log("frame", "apply party: enabled=%s me=%s %s sort=%s size=%sx%s point=%s %s %s,%s",
            s.enabled, s.group.showPlayer, s.group.orientation, s.group.sort, s.width, s.height,
            s.point[1], s.point[2], s.point[3], s.point[4])
    end)
    for _, b in ipairs(G.buttons) do
        b.s = s
        ns.Try("layout group", Frame.LayoutInner, b)
        ns.Try("update group", Frame.Update, b)
        if b.hufPet then G.LayoutPet(b.hufPet) end
    end
end

-- red edge while an enemy attacks the member (units.party.group.threatBorder),
-- UnitThreatSituation 2 / 3 = it has the enemy's aggro (like the raid frames)
function G.UpdateThreat(b)
    local s = ns.db and ns.db.units.party.group
    local on = false
    if s and s.threatBorder and b.hunit then
        local ok, st = pcall(UnitThreatSituation, b.hunit)
        on = ok and not ns.IsSecret(st) and type(st) == "number" and st >= 2
    end
    if not b.hufThreatEdge then           -- made with the button (out of combat)
        local t = CreateFrame("Frame", nil, b)
        t:SetPoint("TOPLEFT", -2, 2)
        t:SetPoint("BOTTOMRIGHT", 2, -2)
        t:SetFrameLevel(b:GetFrameLevel() + 8)
        for i, pts in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local e = t:CreateTexture(nil, "OVERLAY")
            e:SetColorTexture(0.9, 0.1, 0.1, 1)
            e:SetPoint(pts[1]) e:SetPoint(pts[2])
            if i <= 2 then e:SetHeight(2) else e:SetWidth(2) end
        end
        b.hufThreatEdge = t
    end
    if b.hufThreatEdge then b.hufThreatEdge:SetShown(on) end
end
function G.UpdateThreatAll()
    for _, b in ipairs(G.buttons) do G.UpdateThreat(b) end
end
ns.On("UNIT_THREAT_SITUATION_UPDATE", function(unit)
    for _, b in ipairs(G.buttons) do
        if not unit or b.hunit == unit then G.UpdateThreat(b) end
    end
end)
ns.On("PLAYER_REGEN_ENABLED", G.UpdateThreatAll)

---------------------------------------------------------------------------
-- Pets (units.party.pets): a secure unit button inside each member's button.
-- Its unit is the member's own + "pet" (useparent-unit + unitsuffix: the game
-- maps "party1pet" to "partypet1"), so it follows the member in combat too;
-- shown by the game's unit watch while the pet exists.
---------------------------------------------------------------------------
G.pets = {}
local function PetUnit(unit)
    if unit == "player" then return "pet" end
    local n = type(unit) == "string" and unit:match("^party(%d)$")
    return n and ("partypet" .. n) or nil
end
G.PetUnit = PetUnit

function G.MakePet(b, n)
    if b.hufPet or InCombatLockdown() then return end
    local p = CreateFrame("Button", "HUF_PartyPet" .. n, b, "SecureUnitButtonTemplate")
    p:SetAttribute("useparent-unit", true)
    p:SetAttribute("unitsuffix", "pet")
    p:SetAttribute("*type1", "target")
    p:SetAttribute("useOnKeyDown", false)
    p:RegisterForClicks("AnyUp")
    -- its own opacity: the owner's range fading must not carry over (the pet can
    -- be in range while its owner isn't); the group's opacity is in its own alpha
    if p.SetIgnoreParentAlpha then p:SetIgnoreParentAlpha(true) end
    p.hufLabel = "partypet" .. n
    p.previewTitle = "Group pet"
    local ok, err = pcall(Frame.Build, p, "partypet", true)
    if not ok then ns.LogError("group pet " .. n, err) return end
    p:HookScript("OnShow", function(self) Frame.Update(self) end)
    b.hufPet = p
    p.hufOwner = b
    G.pets[n] = p
    if ns.ClickCast then ns.ClickCast.Register(p) end
    G.LayoutPet(p)
    Frame.SetUnit(p, PetUnit(b.hunit))
end

-- size, place and the unit watch (out of combat: secure buttons)
function G.LayoutPet(p)
    local s = S()
    local ps = s.pets
    if not ps then return end
    ns.RunOOC("group:pet:" .. p:GetName(), function()
        local owner = p.hufOwner
        local w = ps.width or s.width
        local h = ps.height or s.height
        p:SetSize(w, h)
        p:SetScale(ps.scale or 1)
        local pos = ps.pos or "AUTO"
        if pos == "AUTO" then pos = (G.Growth(s.group).dx ~= 0) and "BELOW" or "RIGHT" end
        local sc = ps.scale or 1
        local gap = (ps.padding or 2) / sc
        local ox, oy = (ps.x or 0) / sc, (ps.y or 0) / sc       -- extra shift (x right, y up)
        p:ClearAllPoints()
        if pos == "LEFT" then p:SetPoint("RIGHT", owner, "LEFT", -gap + ox, oy)
        elseif pos == "ABOVE" then p:SetPoint("BOTTOM", owner, "TOP", ox, gap + oy)
        elseif pos == "BELOW" then p:SetPoint("TOP", owner, "BOTTOM", ox, -gap + oy)
        else p:SetPoint("LEFT", owner, "RIGHT", gap + ox, oy) end
        if ps.enabled and s.enabled then
            if not p.hufWatched then RegisterUnitWatch(p) p.hufWatched = true end
        else
            if p.hufWatched then UnregisterUnitWatch(p) p.hufWatched = nil end
            p:Hide()
        end
        Frame.LayoutSecure(p)
    end)
    p.s = ns.UnitSettings("partypet")
    ns.Try("layout group pet", Frame.LayoutInner, p)
    ns.Try("update group pet", Frame.Update, p)
end

function G.PetUnits()
    for _, b in ipairs(G.buttons) do
        if b.hufPet then Frame.SetUnit(b.hufPet, PetUnit(b.hunit)) end
    end
end
ns.On("UNIT_PET", function() G.PetUnits() end)

-- names, classes and units move around when the group changes
local function RosterChanged()
    for _, b in ipairs(G.buttons) do
        local unit = b:GetAttribute("unit")
        if unit ~= b.hunit then Frame.SetUnit(b, unit) elseif unit then Frame.Update(b) end
        G.UpdateThreat(b)
        if b.hufPet then Frame.SetUnit(b.hufPet, PetUnit(b.hunit)) end
    end
end
ns.On("GROUP_ROSTER_UPDATE", RosterChanged)
ns.On("PLAYER_ENTERING_WORLD", RosterChanged)

function G.Report(add)
    local h = G.header
    if not h then add("group: header not made") return end
    add(("group: shown=%s buttons=%d driver=%s"):format(tostring(h:IsShown()), #G.buttons, tostring(h.hufWatch)))
    for i, b in ipairs(G.buttons) do
        add(("  party%d: unit=%s shown=%s"):format(i, tostring(b:GetAttribute("unit")), tostring(b:IsShown())))
    end
end

ns.OnLogin(function()
    ns.RunOOC("create:group", function()
        Create()
        G.Apply()
    end)
end)
ns.OnRefresh(function() if G.header then G.Apply() end end)
