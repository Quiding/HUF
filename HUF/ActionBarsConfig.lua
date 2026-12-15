-- HUF: settings page for the action bars (General > Action Bars): ActionBars.lua and ExtraBars.lua.
-- Tabs: the action bars (one set of controls; the "Bar" list picks which bar they change),
-- XP & reputation, and the game's micro menu / bag bar / queue button.

local _, ns = ...
local UI = ns.UI
local COL_W, COL2_X, TOP = 330, 366, -36

local sel = "MainBar"

local function SubFrame(page)
    local f = CreateFrame("Frame", nil, page)
    f:SetPoint("TOPLEFT", 0, TOP - 16)
    f:SetSize(ns.PAGE_W, ns.PAGE_H + TOP - 16)
    return f
end

local function Refresh() if ns.RefreshConfig then ns.RefreshConfig() end end

---------------------------------------------------------------------------
-- Preview: the bar picked in "Bar", drawn with its own icons, keys and macro
-- names in the current look (buttons, rows, size, spacing, border, zoom, ...),
-- scaled down to fit the box. Redrawn a few times a second while it shows, so
-- every change (sliders while dragging too) is seen at once.
---------------------------------------------------------------------------
local PREVIEW_H = 100
local function Secret(v) return ns.IsSecret and ns.IsSecret(v) end
local function Font() return (ns.FontPath and ns.FontPath("GLOBAL")) or STANDARD_TEXT_FONT end

-- icon, key text, macro name of button i of a bar (nil: an empty slot)
local function SlotInfo(info, s, i)
    local icon, key, name
    if info.stance then
        local ok, tex = pcall(GetShapeshiftFormInfo, i)
        if ok and not Secret(tex) then icon = tex end
    elseif info.pet then
        local ok, _, tex, isToken = pcall(GetPetActionInfo, i)
        if ok and not Secret(tex) then icon = (isToken and type(tex) == "string") and _G[tex] or tex end
    else
        local slot = info.page and ((info.page - 1) * 12 + i) or nil
        if not slot then
            local b = _G[info.prefix .. i]
            local a = b and rawget(b, "action")
            slot = (type(a) == "number" and not Secret(a)) and a or i
        end
        local ok, tex = pcall(GetActionTexture, slot)
        if ok and not Secret(tex) then icon = tex end
        local okN, txt = pcall(GetActionText, slot)
        if okN and type(txt) == "string" and not Secret(txt) then name = txt end
    end
    -- the key: a borrowed bar's own (bars 9 / 10), else what the game's button shows
    if info.bind then
        local k = type(s.keys) == "table" and s.keys[i]
        if type(k) == "string" and k ~= "" then key = GetBindingText and GetBindingText(k, true) or k end
    else
        local b = _G[info.prefix .. i]
        local hk = b and (b.HotKey or _G[(b:GetName() or "") .. "HotKey"])
        local ok, t = false, nil
        if hk and hk.GetText then ok, t = pcall(hk.GetText, hk) end
        if ok and type(t) == "string" and not Secret(t) and t ~= RANGE_INDICATOR then key = t end
    end
    return icon, key, name
end

local function Preview(f, AB)
    local box = CreateFrame("Frame", nil, f)
    box:SetSize(COL_W, PREVIEW_H)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.3)
    local title = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    title:SetPoint("TOPLEFT", 6, -4)
    local holder = CreateFrame("Frame", nil, box)
    local cells = {}

    local function Cell(i)
        local c = cells[i]
        if c then return c end
        c = CreateFrame("Frame", nil, holder)
        c.bg = c:CreateTexture(nil, "BACKGROUND")
        c.bg:SetAllPoints()
        c.icon = c:CreateTexture(nil, "ARTWORK")
        c.icon:SetAllPoints()
        c.edges = {}
        for e = 1, 4 do c.edges[e] = c:CreateTexture(nil, "OVERLAY", nil, 7) end
        c.key = c:CreateFontString(nil, "OVERLAY")
        c.key:SetPoint("TOPRIGHT", -2, -2)
        c.key:SetJustifyH("RIGHT")
        c.name = c:CreateFontString(nil, "OVERLAY")
        c.name:SetPoint("BOTTOMLEFT", 1, 2)
        c.name:SetPoint("BOTTOMRIGHT", -1, 2)
        c.name:SetJustifyH("CENTER")
        c.name:SetWordWrap(false)
        cells[i] = c
        return c
    end

    local function Draw()
        local info, d = AB.BY[sel], ns.db and ns.db.actionBars
        local s = info and d and d.bars and d.bars[sel]
        if not s then box:Hide() return end
        local count = info.count or 12
        local n = math.max(1, math.min(s.buttons or count, count))
        local per = math.max(1, math.min(s.perRow or 12, n))
        local rows = math.ceil(n / per)
        local size, gap = s.size or 36, s.spacing or 2
        local w, h = per * size + (per - 1) * gap, rows * size + (rows - 1) * gap
        local scale = math.min(1, (COL_W - 16) / w, (PREVIEW_H - 26) / h)
        holder:SetScale(scale)
        holder:SetSize(w, h)
        holder:ClearAllPoints()
        holder:SetPoint("CENTER", box, "CENTER", 0, -7 / scale)
        local shown = d.enabled and s.enabled ~= false
        title:SetText(info.label .. (shown and "" or "  (not shown)"))
        holder:SetAlpha(shown and 1 or 0.45)
        -- the look, as ActionBars.lua's Skin / Texts give the real buttons
        local z = d.iconZoom or 0.055
        local bc = d.borderAccent and { r = ns.ACCENT[1], g = ns.ACCENT[2], b = ns.ACCENT[3] } or d.borderColor or { r = 0, g = 0, b = 0 }
        local kc = d.keyColor or { r = 1, g = 1, b = 1 }
        local fill = d.fillGaps ~= false and gap > 0
        local g = fill and gap / 2 or 0
        local t = (d.border or 1) / scale + g      -- about one screen pixel per border step
        for i = 1, math.max(n, #cells) do
            local c = i <= n and Cell(i) or cells[i]
            if i > n then c:Hide()
            else
                local col, row = (i - 1) % per, math.floor((i - 1) / per)
                c:SetSize(size, size)
                c:ClearAllPoints()
                if s.rowsUp then c:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", col * (size + gap), row * (size + gap))
                else c:SetPoint("TOPLEFT", holder, "TOPLEFT", col * (size + gap), -row * (size + gap)) end
                local icon, key, name = SlotInfo(info, s, i)
                c.bg:SetColorTexture(0, 0, 0, d.slotAlpha or 0.6)
                c.icon:SetTexture(icon)
                c.icon:SetTexCoord(z, 1 - z, z, 1 - z)
                c.icon:SetShown(icon ~= nil)
                local e = c.edges
                e[1]:ClearAllPoints(); e[1]:SetPoint("TOPLEFT", -g, g); e[1]:SetPoint("TOPRIGHT", g, g); e[1]:SetHeight(t)
                e[2]:ClearAllPoints(); e[2]:SetPoint("BOTTOMLEFT", -g, -g); e[2]:SetPoint("BOTTOMRIGHT", g, -g); e[2]:SetHeight(t)
                e[3]:ClearAllPoints(); e[3]:SetPoint("TOPLEFT", -g, g); e[3]:SetPoint("BOTTOMLEFT", -g, -g); e[3]:SetWidth(t)
                e[4]:ClearAllPoints(); e[4]:SetPoint("TOPRIGHT", g, g); e[4]:SetPoint("BOTTOMRIGHT", g, -g); e[4]:SetWidth(t)
                for _, tx in ipairs(e) do
                    tx:SetColorTexture(bc.r, bc.g, bc.b, 1)
                    tx:SetShown((d.border or 1) > 0)
                end
                c.key:SetFont(Font(), d.keySize or 12, "OUTLINE")
                c.key:SetTextColor(kc.r, kc.g, kc.b)
                c.key:SetText((not s.hideHotkey and key) or "")
                c.name:SetFont(Font(), math.max(6, 10 * size / 36), "OUTLINE")
                c.name:SetText((not s.hideMacro and name) or "")
                c:Show()
            end
        end
        box:Show()
    end

    local wait = 0
    box:SetScript("OnShow", function() wait = 0 pcall(Draw) end)
    box:SetScript("OnUpdate", function(_, el)
        wait = wait - el
        if wait > 0 then return end
        wait = 0.25
        local ok, err = pcall(Draw)
        if not ok and ns.LogError then ns.LogError("abpreview", err) wait = 5 end
    end)
    return box
end

---------------------------------------------------------------------------
-- Action bars
---------------------------------------------------------------------------
local function BarsTab(f)
    local AB = ns.ActionBars
    local D = function() return ns.db.actionBars end
    local B = function() return D().bars[sel] end
    local function Opt(k) return function() return B()[k] end, function(v) B()[k] = v end end
    local function Max() local info = AB.BY[sel] return info and info.count or 12 end

    local L = UI.Column(f, 0, 0, COL_W)
    L:Header("Action bars")
    L:Check("Use HUF's action bars", function() return D().enabled end, function(v)
        D().enabled = v
        if v then AB.Apply() else ns.AskReload("The game's action bars come back after a reload.") end
    end, "The game's own action buttons in HUF's bars: placed and sized by HUF, in a flat look. Key bindings, cooldowns, stances and forms work as before. Off: the game's bars, untouched.")
    local choices = {}
    for _, info in ipairs(AB.BARS) do choices[#choices + 1] = { value = info.key, text = info.label } end
    L:Cycle("Bar", choices, function() return sel end, function(v) sel = v Refresh() end, "Which bar the settings below change.")
    local ge, se = Opt("enabled")
    L:Check("Show this bar", ge, function(v)
        se(v)
        if v then AB.Apply()
        elseif AB.Taken(sel) then ns.AskReload("The game's own bar comes back after a reload.") end
    end, "Off: HUF leaves the game's bar alone (it is back after a reload if HUF had taken it). Bars 9 and 10 (EllesmereUI's extra bars, action slots 13-24 and 109-120) use bar 7's and bar 8's buttons, so each needs that bar off.")
    L:Slider("Buttons", 1, 12, 1, function() return math.min(B().buttons or 12, Max()) end, function(v) B().buttons = math.min(v, Max()) end).EnableInput()
    L:Slider("Buttons per row", 1, 12, 1, Opt("perRow")).EnableInput()
    local gu, su = Opt("rowsUp")
    L:Check("New rows above", gu, su, "The first buttons in the bottom row, the next rows above them (as EllesmereUI). Off: rows go down.")
    L:Slider("Button size", 16, 64, 1, Opt("size")).EnableInput()
    L:Slider("Spacing", 0, 20, 1, Opt("spacing")).EnableInput()
    local gm, sm = Opt("mouseover")
    L:Check("Only on mouseover", gm, function(v) sm(v) AB.Fade() end,
        "The bar shows while the mouse is over it, or while you drag a spell or item.")
    local gh, sh = Opt("hideHotkey")
    L:Check("Hide key bindings", gh, sh)
    local gn, sn = Opt("hideMacro")
    L:Check("Hide macro names", gn, sn)
    local keys = UI.Label(f, "")
    keys:SetWidth(COL_W)
    keys:SetJustifyH("LEFT")
    keys:SetWordWrap(true)
    L:Add(keys, 30)
    keys.Refresh = function()
        local info = AB.BY[sel]
        if not (info and info.bind) then keys:SetText("") return end
        local k, list = B().keys, {}
        for i = 1, 12 do if type(k) == "table" and k[i] and k[i] ~= "" then list[#list + 1] = i .. "=" .. k[i] end end
        local lender = AB.BY[info.lender]
        keys:SetText(("Keys: %s%s"):format(#list > 0 and table.concat(list, ", ") or "none (taken from EllesmereUI by the import)",
            AB.Allowed(sel) and "" or ("\n|cffff8040Needs " .. lender.label .. " off.|r")))
    end
    -- refreshed with the page's widgets (the bar picked changes it)
    local pg = f
    while pg and type(rawget(pg, "widgets")) ~= "table" do pg = pg:GetParent() end
    if pg then table.insert(pg.widgets, keys) end
    L:Note("Move the bars in unlock mode (/huf unlock); right-click a bar's box for its settings. Changes wait until combat ends.")
    L:Space(6)
    L:Add(Preview(f, AB), PREVIEW_H)

    local R = UI.Column(f, COL2_X, 0, COL_W)
    R:Header("Look (every bar)")
    R:Slider("Border", 0, 3, 1, function() return D().border end, function(v) D().border = v end)
    R:Check("Border in the accent colour", function() return D().borderAccent end, function(v) D().borderAccent = v end)
    R:Color("Border colour", function() return D().borderColor end, function(c) D().borderColor = c end)
    R:Slider("Icon zoom", 0, 0.3, 0.005, function() return D().iconZoom or 0.055 end, function(v) D().iconZoom = v end, "%.3f")
    R:Slider("Slot background", 0, 1, 0.05, function() return D().slotAlpha end, function(v) D().slotAlpha = v end, "%.2f")
    R:Check("Fill the gaps between buttons", function() return D().fillGaps ~= false end, function(v) D().fillGaps = v end,
        "The borders reach over the spacing, so the lines between the buttons are solid (as EllesmereUI's bars). Off: a thin border on each button and see-through gaps.")
    R:Slider("Key text size", 6, 24, 1, function() return D().keySize end, function(v) D().keySize = v end)
    R:Color("Key text colour", function() return D().keyColor end, function(c) D().keyColor = c end)
    R:Check("Red when out of range", function() return D().rangeTint end,
        function(v) D().rangeTint = v if AB.RangeTintAll then AB.RangeTintAll() end end,
        "Every bar: an icon turns red while your target is out of the spell's range (the colour below).")
    R:Color("Out of range colour", function() return D().rangeColor or { r = 0.8, g = 0.1, b = 0.1 } end,
        function(c) D().rangeColor = c if AB.RangeTintAll then AB.RangeTintAll() end end)
    R:Slider("Stack count size", 6, 24, 1, function() return D().countSize end, function(v) D().countSize = v end)
    -- EllesmereUI: only when there is something to import - EllesmereUI itself, or the copy HUF
    -- kept of its action bars while it was on
    local src, from = AB.EllesmereSource()
    if not src then return end
    R:Header("EllesmereUI")
    local msg = UI.Label(f, "")
    msg:SetWidth(COL_W)
    msg:SetJustifyH("LEFT")
    msg:SetWordWrap(true)
    local IsLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    local live = IsLoaded and IsLoaded("EllesmereUI")
    R:Button(live and "Import EllesmereUI's action bars" or "Import EllesmereUI's action bars (saved copy)", function()
        local ok, text = AB.ImportEllesmere()
        msg:SetText(ok and ("|cff60ff60" .. text .. "|r") or ("|cffff6060" .. text .. "|r"))
        if ok then Refresh() end
    end)
    R:Add(msg, 44)
    local copy = HUFDB and HUFDB.ellesmereActionBars
    R:Note("Every bar (1-10, stance, pet), the XP and reputation bars, micro menu, bag bar and queue button: buttons, rows, size, spacing, place, mouseover, texts, bar 9 / 10 keys. Works while EllesmereUI is on, and from the copy HUF keeps once it is off."
        .. ((copy and copy.time) and ("\nCopy kept: " .. date("%Y-%m-%d %H:%M", copy.time) .. ".") or ""))
end

---------------------------------------------------------------------------
-- XP & reputation
---------------------------------------------------------------------------
local TEXT = { { value = "ALWAYS", text = "Always" }, { value = "MOUSEOVER", text = "On mouseover" }, { value = "NEVER", text = "Never" } }

local function DataColumn(col, key, title)
    local X = function() return ns.db.actionBars.extra[key] end
    local function Opt(k) return function() return X()[k] end, function(v) X()[k] = v end end
    col:Header(title)
    local ge, se = Opt("enabled")
    col:Check("Use HUF's " .. title:lower(), ge, function(v)
        se(v)
        if ns.ExtraBars then ns.ExtraBars.Apply() end
        if not v then ns.AskReload("The game's XP / reputation bars come back after a reload.") end
    end, key == "xp" and "XP with the rested part in a second colour; hidden at the highest level." or "The reputation you watch (Character > Reputation: \"Show as experience bar\"), in its standing's colour.")
    col:Slider("Width", 50, 1600, 1, Opt("width")).EnableInput()
    col:Slider("Height", 2, 40, 1, Opt("height")).EnableInput()
    col:Cycle("Numbers", TEXT, Opt("text"))
    col:Slider("Text size", 6, 24, 1, Opt("textSize"))
    local gm, sm = Opt("mouseover")
    col:Check("Only on mouseover", gm, sm)
    if key == "xp" then
        local gx, sx = Opt("hideMaxLevel")
        col:Check("Hide at the highest level", gx, sx)
    end
end

local function DataTab(f)
    local L = UI.Column(f, 0, 0, COL_W)
    DataColumn(L, "xp", "XP bar")
    local R = UI.Column(f, COL2_X, 0, COL_W)
    DataColumn(R, "rep", "Reputation bar")
    R:Space(8)
    R:Check("Hide the game's XP / reputation bars", function() return ns.db.actionBars.extra.hideBlizzardStatus ~= false end,
        function(v) ns.db.actionBars.extra.hideBlizzardStatus = v if not v then ns.AskReload("The game's bars come back after a reload.") end end,
        "While HUF's XP or reputation bar is on.")
    L:Note("On with HUF's action bars (Action bars tab). Move them in unlock mode (/huf unlock). Border colour: the action bars'.")
end

---------------------------------------------------------------------------
-- Micro menu, bag bar, queue button
---------------------------------------------------------------------------
local function HeldColumn(col, key, title, tip)
    local X = function() return ns.db.actionBars.extra[key] end
    local function Opt(k) return function() return X()[k] end, function(v) X()[k] = v end end
    col:Header(title)
    local avail = ns.ExtraBars and ns.ExtraBars.Available(key)
    local ge, se = Opt("enabled")
    col:Check("Move it with HUF", ge, function(v)
        se(v)
        if ns.ExtraBars then ns.ExtraBars.Apply() end
        if not v then ns.AskReload("The game places it again after a reload.") end
    end, tip .. (avail and "" or " (not found on this client)"))
    col:Slider("Scale", 0.5, 2, 0.05, function() return X().scale end, function(v) X().scale = v end, "%.2f")
    local gm, sm = Opt("mouseover")
    col:Check("Only on mouseover", gm, sm)
    local gh, sh = Opt("hidden")
    col:Check("Hide it", gh, sh)
end

local function MenusTab(f)
    local L = UI.Column(f, 0, 0, COL_W)
    HeldColumn(L, "micro", "Micro menu", "The game's menu buttons (character, spellbook, talents, ...): moved in unlock mode, scaled, faded or hidden.")
    L:Space(8)
    HeldColumn(L, "queue", "Queue button", "The looking-for-group eye.")
    local R = UI.Column(f, COL2_X, 0, COL_W)
    HeldColumn(R, "bags", "Bag bar", "The game's bag buttons.")
    R:Note("On with HUF's action bars (Action bars tab). The first time, each one stays where the game had it; move it in unlock mode (/huf unlock).")
end

ns.RegisterPage("actionbars", "Action Bars", "general", function(page)
    local tabs = { { "bars", "Action bars" }, { "data", "XP & reputation" }, { "menus", "Menu, bags & queue" } }
    local subs, strip = {}, nil
    local function Show(k)
        for n, sf in pairs(subs) do sf:SetShown(n == k) end
        strip:Select(k)
    end
    strip = UI.SubTabs(page, tabs, Show)
    strip:SetPoint("TOPLEFT", 0, -22)
    strip:SetPoint("TOPRIGHT", 0, -22)
    subs.bars = SubFrame(page); BarsTab(subs.bars)
    subs.data = SubFrame(page); DataTab(subs.data)
    subs.menus = SubFrame(page); MenusTab(subs.menus)
    if strip.Bind then strip:Bind(subs, Show) end
    Show("bars")
    -- ns.OpenConfigTab("actionbars", <bar key> | "data" | "menus")
    page.OpenTab = function(key)
        if subs[key] then Show(key) return end
        if ns.ActionBars.BY[key] then sel = key end
        Show("bars")
        Refresh()
    end
end, function() return ns.db.actionBars.enabled end)
