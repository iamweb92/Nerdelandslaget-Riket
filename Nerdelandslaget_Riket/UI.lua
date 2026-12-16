-- UI: Riket inside the guild window (J). Three tabs of its own on the window's right side,
-- under the window's own tabs: Members (who is online in every nerd guild), Professions and
-- Discord (where everyone sets their Discord name; Riket stays off until then). While the window
-- shows the guild's chat, the other nerd guilds' lines are merged into it. Plus the minimap
-- button and /riket.
-- Built from Blizzard's own templates so it looks like the rest of the game. Each template is
-- looked up before use; a client that lacks one gets a plain stand-in instead of an error.
-- Riket only draws on top of the guild window and listens to it; nothing of Blizzard's is
-- replaced. Errors in those parts are said once in chat, and /riket check shows what it sees.

local ADDON_NAME, ns = ...
local R, Chat, M, P = ns.R, ns.Chat, ns.Members, ns.Prof

local UI = {}
ns.UI = UI

local TITLE = "Nerdelandslaget: Riket"
local CREDIT = "Made by Neophyte"
UI.TITLE, UI.CREDIT = TITLE, CREDIT

local GREY = "|cff808080"

local function HasTemplate(t)
	if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo) then return false end
	local ok, info = pcall(C_XMLUtil.GetTemplateInfo, t)
	return ok and info ~= nil
end
UI.HasTemplate = HasTemplate

local function IsTable(v) return type(v) == "table" end

local function Sound(kit)
	if PlaySound and SOUNDKIT and SOUNDKIT[kit] then pcall(PlaySound, SOUNDKIT[kit]) end
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local function Text(parent, font, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

-- Tooltip the Blizzard way: white title, gold lines, green instructions.
local function Tip(owner, title, lines, hints, anchor)
	GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
	GameTooltip:SetText(title or "", 1, 1, 1)
	for _, l in ipairs(lines or {}) do GameTooltip:AddLine(l, 1, 0.82, 0, true) end
	for _, l in ipairs(hints or {}) do GameTooltip:AddLine(l, 0.1, 1, 0.1, true) end
	GameTooltip:Show()
end
local function HideTip() GameTooltip:Hide() end

local function Button(parent, label, w)
	local b
	if HasTemplate("UIPanelButtonTemplate") then
		b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	else
		b = CreateFrame("Button", nil, parent)
		b:SetNormalFontObject("GameFontNormal")
		b:SetHighlightFontObject("GameFontHighlight")
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.35, 0.05, 0.05, 0.9)
	end
	b:SetSize(w or 120, 22)
	b:SetText(label or "")
	return b
end

local function Check(parent, label, checked, onChange, tip)
	local b
	if HasTemplate("UICheckButtonTemplate") then
		b = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	else
		b = CreateFrame("CheckButton", nil, parent)
		b:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
		b:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
		b:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
		b:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
	end
	b:SetSize(24, 24)
	b.label = Text(b, "GameFontHighlightSmall")
	b.label:SetPoint("LEFT", b, "RIGHT", 0, 1)
	b.label:SetText(label)
	b:SetHitRectInsets(0, -((R.Plain(b.label:GetStringWidth()) or 0) + 4), 0, 0)
	b:SetChecked(checked and true or false)
	b:SetScript("OnClick", function(self)
		local on = self:GetChecked() and true or false
		Sound(on and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		onChange(on)
	end)
	if tip then
		b:SetScript("OnEnter", function(self) Tip(self, label, { tip }) end)
		b:SetScript("OnLeave", HideTip)
	end
	return b
end

local function Input(parent)
	local e
	if HasTemplate("InputBoxTemplate") then
		e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
		e.pad = 0
	else
		e = CreateFrame("EditBox", nil, parent)
		e:SetFontObject(ChatFontNormal or GameFontHighlight)
		e:SetTextInsets(6, 6, 0, 0)
		local bg = e:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0, 0, 0, 0.5)
		e.pad = 6
	end
	e:SetAutoFocus(false)
	e:SetHeight(20)
	e:SetMaxLetters(255)
	return e
end

local function Menu(owner, build)
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(owner, function(_, root) build(root) end)
	end
end

-- The Blizzard dropdown; on a client without it, a panel button that opens the same menu.
local function Dropdown(parent, width, defaultText, build)
	if HasTemplate("WowStyle1DropdownTemplate") then
		local ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
		if ok and IsTable(dd) and dd.SetupMenu then
			dd:SetWidth(width)
			if dd.SetDefaultText then dd:SetDefaultText(defaultText) end
			dd:SetupMenu(function(_, root) build(root) end)
			function dd:RiketUpdate()
				if self.IsMenuOpen and self:IsMenuOpen() then return end
				if self.GenerateMenu then self:GenerateMenu() end
			end
			return dd
		end
	end
	local b = Button(parent, defaultText, width)
	b:SetScript("OnClick", function(self) Menu(self, build) end)
	b.standIn = true
	function b:RiketUpdate(text) self:SetText(text or defaultText) end
	return b
end

-- Column headers drawn with the Who list's header art. With onSort, a column that names a sort
-- key ({ label, x, width, key }) is a button: click to sort, click again to turn the order round.
local HEADER_ART = "Interface\\FriendsFrame\\WhoFrame-ColumnTabs"
local SORT_ARROW = "Interface\\Buttons\\UI-SortArrow"
local function Headers(parent, cols, onSort)
	local headers = {}
	for _, c in ipairs(cols) do
		local sortable = onSort and c[4]
		local h = CreateFrame(sortable and "Button" or "Frame", nil, parent)
		h:SetSize(c[3], 24)
		h:SetPoint("TOPLEFT", c[2], 0)
		local l = h:CreateTexture(nil, "BACKGROUND")
		l:SetTexture(HEADER_ART)
		l:SetTexCoord(0, 0.078125, 0, 0.75)
		l:SetSize(5, 24)
		l:SetPoint("TOPLEFT")
		local r = h:CreateTexture(nil, "BACKGROUND")
		r:SetTexture(HEADER_ART)
		r:SetTexCoord(0.90625, 0.96875, 0, 0.75)
		r:SetSize(4, 24)
		r:SetPoint("TOPRIGHT")
		local m = h:CreateTexture(nil, "BACKGROUND")
		m:SetTexture(HEADER_ART)
		m:SetTexCoord(0.078125, 0.90625, 0, 0.75)
		m:SetPoint("TOPLEFT", l, "TOPRIGHT")
		m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
		local t = Text(h, "GameFontHighlightSmall")
		t:SetPoint("LEFT", 8, 0)
		t:SetText(c[1])
		h.label = t
		if sortable then
			h.key = c[4]
			local hl = h:CreateTexture(nil, "HIGHLIGHT")
			hl:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight")
			hl:SetBlendMode("ADD")
			hl:SetPoint("TOPLEFT", -2, 5)
			hl:SetPoint("BOTTOMRIGHT", 2, -7)
			h.arrow = h:CreateTexture(nil, "OVERLAY")
			h.arrow:SetTexture(SORT_ARROW)
			h.arrow:SetSize(9, 8)
			h.arrow:SetPoint("LEFT", t, "RIGHT", 3, -1)
			h.arrow:Hide()
			h:SetScript("OnClick", function()
				Sound("U_CHAT_SCROLL_BUTTON")
				onSort(c[4])
			end)
		end
		if c[5] then
			h:SetScript("OnEnter", function(self) Tip(self, c[5][1], c[5][2], sortable and { "Click to sort" } or nil, "ANCHOR_TOP") end)
			h:SetScript("OnLeave", HideTip)
		end
		headers[#headers + 1] = h
	end
	return headers
end

-- Shows the arrow on the column the list is sorted by: down for highest first, up for lowest.
local function MarkSort(headers, key, desc)
	for _, h in ipairs(headers) do
		if h.arrow then
			h.arrow:SetShown(h.key == key)
			if desc then h.arrow:SetTexCoord(0, 0.5625, 0, 1) else h.arrow:SetTexCoord(0, 0.5625, 1, 0) end
		end
	end
end

-- Lays columns out over a width: spec = { { label, share, sortKey, tip }, ... }, where tip is
-- { title, lines } for the header's tooltip.
local function Columns(spec, width)
	local cols, x = {}, 0
	for i, c in ipairs(spec) do
		local w = (i == #spec) and (width - x) or math.floor(width * c[2] + 0.5)
		cols[i] = { c[1], x, w, c[3], c[4] }
		x = x + w
	end
	return cols
end
UI.Columns = Columns

local function Cell(row, col, font)
	local fs = Text(row, font or "GameFontHighlightSmall")
	fs:SetPoint("LEFT", col[2] + 8, 0)
	fs:SetWidth(col[3] - 12)
	return fs
end

---------------------------------------------------------------------------
-- Lists: Blizzard's scroll box with the thin scroll bar, or a plain pooled list
---------------------------------------------------------------------------

local function SetupRow(row, rowH)
	row:SetHeight(rowH)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.stripe = row:CreateTexture(nil, "BACKGROUND")
	row.stripe:SetAllPoints()
	row.stripe:SetColorTexture(1, 1, 1, 0.035)
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
end

local function FillRow(row, item, update)
	row.item = item
	row.stripe:SetShown((item.index or 1) % 2 == 0)
	update(row, item)
end

local function NativeList(holder, rowH, create, update)
	local box = CreateFrame("Frame", nil, holder, "WowScrollBoxList")
	local bar = CreateFrame("EventFrame", nil, holder, "MinimalScrollBar")
	holder.box, holder.bar = box, bar
	bar:SetPoint("TOPRIGHT", 0, -2)
	bar:SetPoint("BOTTOMRIGHT", 0, 2)
	box:SetPoint("TOPLEFT")
	box:SetPoint("BOTTOMRIGHT", -16, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(rowH)
	view:SetElementInitializer("Button", function(row, item)
		if not row.riketMade then
			SetupRow(row, rowH)
			create(row)
			row.riketMade = true
		end
		FillRow(row, item, update)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
	if ScrollUtil.AddManagedScrollBarVisibilityBehavior then
		ScrollUtil.AddManagedScrollBarVisibilityBehavior(box, bar,
			{ CreateAnchor("TOPLEFT", holder, "TOPLEFT", 0, 0), CreateAnchor("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -16, 0) },
			{ CreateAnchor("TOPLEFT", holder, "TOPLEFT", 0, 0), CreateAnchor("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0) })
	end
	return function(items)
		box:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
	end
end

local function PlainList(holder, rowH, create, update)
	local list = CreateFrame("Frame", nil, holder)
	list:SetAllPoints()
	list:SetClipsChildren(true)
	list.items, list.rows, list.offset = {}, {}, 0
	local bar = CreateFrame("Slider", nil, list)
	bar:SetOrientation("VERTICAL")
	bar:SetWidth(12)
	bar:SetPoint("TOPRIGHT", 0, -2)
	bar:SetPoint("BOTTOMRIGHT", 0, 2)
	bar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
	local track = bar:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints()
	track:SetColorTexture(0, 0, 0, 0.35)
	bar:SetMinMaxValues(0, 0)
	bar:SetValueStep(1)
	bar:SetObeyStepOnDrag(true)
	bar:SetScript("OnValueChanged", function(_, v)
		v = math.floor(v + 0.5)
		if v ~= list.offset then list.offset = v list:Refresh() end
	end)
	function list:Refresh()
		local n = math.max(1, math.floor((R.Plain(self:GetHeight()) or 0) / rowH))
		local maxOff = math.max(0, #self.items - n)
		if self.offset > maxOff then self.offset = maxOff end
		bar:SetMinMaxValues(0, maxOff)
		bar:SetShown(maxOff > 0)
		if bar:GetValue() ~= self.offset then bar:SetValue(self.offset) end
		local width = (R.Plain(self:GetWidth()) or 0) - (maxOff > 0 and 16 or 0)
		for i = 1, n do
			local row = self.rows[i]
			if not row then
				row = CreateFrame("Button", nil, self)
				SetupRow(row, rowH)
				row:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
				create(row)
				self.rows[i] = row
			end
			row:SetWidth(width)
			local item = self.items[self.offset + i]
			if item then FillRow(row, item, update) row:Show() else row.item = nil row:Hide() end
		end
		for i = n + 1, #self.rows do self.rows[i]:Hide() end
	end
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(self, delta)
		local _, maxOff = bar:GetMinMaxValues()
		bar:SetValue(math.max(0, math.min(maxOff, self.offset - delta * 2)))
	end)
	list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
	holder.plain = list
	return function(items) list.items = items list:Refresh() end
end

local function List(parent, rowH, create, update, emptyText)
	local holder = CreateFrame("Frame", nil, parent)
	local set, native
	if HasTemplate("WowScrollBoxList") and HasTemplate("MinimalScrollBar") and ScrollUtil
		and ScrollUtil.InitScrollBoxListWithScrollBar and CreateScrollBoxListLinearView and CreateDataProvider and CreateAnchor then
		local ok, fn = pcall(NativeList, holder, rowH, create, update)
		if ok then set, native = fn, true
		else
			R.Log("scroll box failed:", fn)
			if holder.box then holder.box:Hide() end
			if holder.bar then holder.bar:Hide() end
		end
	end
	if not set then set = PlainList(holder, rowH, create, update) end
	holder.native = native
	holder.empty = Text(holder, "GameFontDisable", "CENTER")
	holder.empty:SetPoint("TOPLEFT", 20, -40)
	holder.empty:SetPoint("TOPRIGHT", -20, -40)
	holder.empty:SetWordWrap(true)
	holder.empty:SetText(emptyText or "")
	-- The same items in the same order as last time (a page that keeps its items, redrawn for a
	-- change in some of them): Blizzard's list keeps them, and only the rows it shows are filled
	-- in again. Anything else is a new list for it.
	local prev = {}
	function holder:SetItems(items)
		items = items or {}
		local same = self.native and #items == #prev and self.box ~= nil and type(self.box.ForEachFrame) == "function"
		for i, it in ipairs(items) do
			it.index = i
			if prev[i] ~= it then same = false end
		end
		self.items = items
		local ok, err
		if same then
			ok, err = pcall(self.box.ForEachFrame, self.box, function(row, item)
				if item then FillRow(row, item, update) end
			end)
		else
			ok, err = pcall(set, items)
		end
		for i = 1, #items do prev[i] = items[i] end
		for i = #items + 1, #prev do prev[i] = nil end
		if not ok and self.native then   -- the scroll box refused: use the plain list from now on
			R.Log("scroll box failed:", err)
			self.native = false
			if self.box then self.box:Hide() end
			if self.bar then self.bar:Hide() end
			set = PlainList(self, rowH, create, update)
			set(items)
		end
		self.empty:SetShown(#items == 0)
	end
	return holder
end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

-- Our own guild in guild-chat green, the others in gold.
local function GuildTag(g)
	if g == R.MyGuild() then return "|cff40ff40" .. tostring(g) .. "|r" end
	return "|cffffd100" .. tostring(g) .. "|r"
end

local function GuildLines()
	local lines = {}
	for _, g in ipairs(R.Guilds()) do
		local e = M.Get(g)
		lines[#lines + 1] = g .. ": " .. (e and (e.online .. " online") or "waiting for its list")
	end
	return lines
end


---------------------------------------------------------------------------
-- The panel: Riket's pages laid over the guild window's content
---------------------------------------------------------------------------

local frame          -- the panel inside the guild window, once built
local pages = {}
local J = {}         -- the guild window (J)
local CO = {}        -- the merged guild chat in the guild window
UI.J, UI.CO = J, CO

local PAGE_MEMBERS, PAGE_PROFS, PAGE_DISCORD = 1, 2, 3
UI.PAGE_MEMBERS, UI.PAGE_PROFS, UI.PAGE_DISCORD = PAGE_MEMBERS, PAGE_PROFS, PAGE_DISCORD
local PAGES = {
	{ key = "Members", label = "Members", icon = R.MEDIA .. "round64", tip = "Who is online in every nerd guild, and who isn't." },
	{ key = "Professions", label = "Professions", icon = "Interface\\Icons\\Trade_BlackSmithing", tip = "Everyone's professions, with links to the recipes." },
	{ key = "Discord", label = "Discord", icon = "Interface\\Icons\\INV_Misc_Note_01", tip = "Your Discord name. Riket needs it." },
}

local function Host() return _G.CommunitiesFrame end
UI.Host = Host

-- The guild window parts run inside Blizzard's frames: an error there is said once in chat
-- instead of failing silently.
local said = {}
local function Safe(what, fn, ...)
	local res = { pcall(fn, ...) }
	if res[1] then return unpack(res, 2) end
	J.lastError = what .. ": " .. tostring(res[2])
	R.Log("guild window", J.lastError)
	if not said[what] then
		said[what] = true
		R.Print("couldn't " .. what .. " in the guild window: " .. tostring(res[2]) .. "  (/riket check)")
	end
	return nil
end
UI.Safe = Safe

local function Status()
	if not frame then return end
	local parts = {}
	for _, g in ipairs(R.Guilds()) do
		local e = M.Get(g)
		local s = GuildTag(g) .. " "
		if e then
			s = s .. e.online .. (e.members and e.members > 0 and (" of " .. e.members) or "") .. " online"
		else
			s = s .. GREY .. "waiting for its list|r"
		end
		parts[#parts + 1] = s
	end
	if R.ready and not R.ChannelID() then parts[#parts + 1] = "|cffff8040No shared channel: only your own guild|r" end
	if not R.Discord() then parts[#parts + 1] = "|cffff8040Riket is off until you set your Discord name|r" end
	local text = table.concat(parts, "     ")
	local avg = M.AverageLevel()
	if avg then text = text .. ("\nAverage level: %.1f"):format(avg) end
	if R.newer then   -- (a newer Riket, heard from two players at least: R.NoteVersion)
		text = text .. (avg and "     " or "\n") .. ("|cffffd100Riket %s is out (you have %s)|r"):format(R.newer, R.VERSION)
	end
	frame.status:SetText(text)
end

local function Select(i)
	if not pages[i] then i = PAGE_MEMBERS end
	if i ~= PAGE_DISCORD and not R.Discord() then i = PAGE_DISCORD end   -- nothing else until the Discord name is set
	R.db.tab = i
	for k, p in ipairs(pages) do p:SetShown(k == i) end
	local open = frame ~= nil and frame:IsShown()
	for k, t in ipairs(J.tabs or {}) do t:SetChecked(open and k == i) end
	if i == PAGE_MEMBERS then M.Ask() M.ReadOwn() end
	if pages[i].Refresh then pages[i]:Refresh() end
	Safe("place the promote button", ns.Promote.Update)
end
UI.Select = Select

---------------------------------------------------------------------------
-- Page 1: Members
---------------------------------------------------------------------------

local ILVL_TIP = { "iLvl: average item level", {
	"The item level of everything the character wears, divided by 17 slots (all but the shirt and tabard).",
	"A two-handed weapon counts twice. An empty slot counts as 0.",
	"Its colour is the quality most of the gear has.",
	"Only for players with Riket. Each one's Riket works it out and tells the others." } }
local GS_TIP = { "GS: GearScore", {
	"GearScoreLite's formula. Every item gives points:",
	"(item level - A) / B x slot weight x 1.86",
	"A and B come from its quality: epic gives the most, grey and white almost nothing.",
	"Head, chest, legs and one-handers weigh 1, shoulders, waist, feet and hands 0.75, neck, wrists, rings, trinkets and cloak 0.56, two-handers 2, ranged 0.32.",
	"Its colour: green from 400, blue from 650, purple from 850, orange from 1050.",
	"Only for players with Riket." } }
-- The Members columns, and with the gear special feature ticked: iLvl and GS too.
local MEMBER_SPEC = { { "Name", 0.20, "name" }, { "Level", 0.07, "level" }, { "Guild", 0.18, "guild" },
	{ "Rank", 0.15, "rank" }, { "Discord", 0.18, "discord" }, { "Zone", 0.22, "zone" } }
local MEMBER_SPEC_GEAR = { { "Name", 0.18, "name" }, { "Level", 0.06, "level" }, { "Guild", 0.16, "guild" },
	{ "Rank", 0.12, "rank" }, { "Discord", 0.15, "discord" }, { "iLvl", 0.06, "ilvl", ILVL_TIP },
	{ "GS", 0.06, "gs", GS_TIP }, { "Zone", 0.21, "zone" } }
local GEAR_KEYS = { ilvl = true, gs = true }

-- A special feature: ticked in the window's top bar, off until then.
function UI.Feature(key) return R.db ~= nil and type(R.db.features) == "table" and R.db.features[key] == true end
local FIRST_DESC = { level = true, ilvl = true, gs = true }   -- a column's first click: highest first, the rest A to Z

-- The game's item quality colours, and GearScore's steps through them at level 60.
UI.QUALITY_COLOR = { [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee", [5] = "ff8000", [6] = "e6cc80", [7] = "00ccff" }
UI.GS_STEPS = { { 1050, 5 }, { 850, 4 }, { 650, 3 }, { 400, 2 } }
function UI.GearText(e, which)
	if not e then return GREY .. "-|r" end
	local q = e.q
	if which == "gs" then
		q = 0
		for _, step in ipairs(UI.GS_STEPS) do
			if e.s >= step[1] then q = step[2] break end
		end
	end
	return "|cff" .. (UI.QUALITY_COLOR[q] or "ffffff") .. (which == "gs" and e.s or e.i) .. "|r"
end

-- What a member is sorted by in a column; nil (unknown) always sorts last.
local function MemberValue(m, key, mine)
	if key == "level" then return (m.level and m.level > 0) and m.level or nil
	elseif key == "ilvl" then return m.gear and m.gear.i or nil
	elseif key == "gs" then return m.gear and m.gear.s or nil
	elseif key == "rank" then return m.rankIndex
	elseif key == "guild" then return m.guild == mine and "" or m.guild:lower()
	elseif key == "zone" then return (m.zone and m.zone ~= "") and m.zone:lower() or nil
	elseif key == "discord" then return m.discord and m.discord:lower() or nil
	end
	return m.name:lower()
end

local function SortMembers(items, key, desc)
	local mine = R.MyGuild()
	for _, m in ipairs(items) do m.sortv = MemberValue(m, key, mine) end   -- (once each, not at every comparison)
	table.sort(items, function(a, b)
		local va, vb = a.sortv, b.sortv
		if va ~= vb then
			if va == nil then return false end
			if vb == nil then return true end
			if desc then return va > vb end
			return va < vb
		end
		if a.guild ~= b.guild then return a.guild == mine or (b.guild ~= mine and a.guild < b.guild) end
		if (a.offline or false) ~= (b.offline or false) then return not a.offline end   -- online first
		return a.name < b.name
	end)
end
UI.SortMembers = SortMembers

-- "3 days", "5 hours": how long since a member was online.
local function Ago(seen)
	local s = math.max(0, time() - (seen or time()))
	if s < 3600 then return "less than an hour" end
	if s < 86400 then
		local h = math.floor(s / 3600)
		return h .. (h == 1 and " hour" or " hours")
	end
	local d = math.floor(s / 86400)
	return d .. (d == 1 and " day" or " days")
end
UI.Ago = Ago

local function OfflineFor(m)
	if m.unknown then return "Offline" end
	return "Offline, last online " .. Ago(m.seen) .. " ago"
end

local function SayOffline(m)
	R.Print(m.unknown and (m.name .. " is offline.") or (m.name .. " is offline (last online " .. Ago(m.seen) .. " ago)."))
end

-- Does a member match the search q (folded to lower case)? By name or Discord name, or by their
-- guild note or officer note: then the second value is the note, to show in the list.
local function In(s, q) return s ~= nil and R.Fold(s):find(q, 1, true) ~= nil end
function UI.MemberMatches(m, q)
	if In(m.name, q) or In(m.discord, q) then return true, nil end
	local note, officer = M.NoteOf(m.name), M.OfficerNoteOf(m.name)
	if In(note, q) then return true, note end
	if In(officer, q) then return true, "Officer note: " .. officer end
	return false
end

local function MemberMenu(row)
	local m = row.item
	if not m then return end
	if m.offline then SayOffline(m) return end
	Menu(row, function(root)
		root:CreateTitle(m.name)
		root:CreateButton("Whisper", function() R.Whisper(m.name) end)
		root:CreateButton("Invite to group", function() R.Invite(m.name) end)
		if ns.Verify.IsAdmin(R.Me()) and ns.Verify.ProofOf(m.name) then   -- (Riket's admin only)
			root:CreateButton("Take back Discord verification", function()
				ns.Verify.Revoke(m.name)
				R.Print(m.name .. "'s Discord verification is taken back.")
			end)
		end
	end)
end

---------------------------------------------------------------------------
-- The founder: the gold elite dragon in line before his name in Members, a tribute to Riket's maker
---------------------------------------------------------------------------

UI.FOUNDERS = { ["Sexy Neophyte"] = true }
UI.DRAGON = "|A:nameplates-icon-elite-gold:16:16|a"   -- (the nameplates' elite dragon)
function UI.MemberName(name, class)
	local s = R.ClassName(name, class)
	if UI.FOUNDERS[name] then return UI.DRAGON .. s end
	return s
end

---------------------------------------------------------------------------
-- The war chest and how many have Riket: in the Members page's bottom bar, left of the credit
---------------------------------------------------------------------------

local COIN = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local EPIC_MOUNT = 1000 * 10000   -- copper: epic riding and the mount
local RESPEC = 50 * 10000         -- copper: the dearest respec

UI.QUIPS = {
	"Nobody has asked for a loan. Yet.",
	"Split evenly, that's %s each. Please don't.",
	"The goblins in Booty Bay have started taking notes.",
	"Not counting the mailboxes. Or the alts we pretend we don't have.",
	"Or %s respecs, for when the talent build was a mistake.",
	"Kept in our own bags, not a guild bank. Very trusting of us.",
	"One day it will all go on Arcanite Reapers.",
	"Somewhere a nerd is still saving up for their first mount.",
}

function UI.Quip(sum, n, i)
	i = i or math.random(#UI.QUIPS)
	local q = UI.QUIPS[i]
	if q:find("each") then return q:format(R.FormatGold(n > 0 and sum / n or 0)) end
	if q:find("respecs") then return q:format(R.Thousands(sum / RESPEC)) end
	return q
end

function UI.ChestTip(owner)
	local sum, n = R.GoldTotal()
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:SetText("The nerds' war chest", 1, 1, 1)
	if n == 0 then
		GameTooltip:AddLine("Nobody's gold heard yet. Empty pockets, or shy nerds.", 1, 0.82, 0, true)
	else
		GameTooltip:AddLine(COIN .. " " .. R.FormatGold(sum, true), 1, 0.82, 0)
		GameTooltip:AddLine(("in the bags of %d %s with Riket"):format(n, n == 1 and "nerd" or "nerds"), 1, 1, 1)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(("Enough for %s epic mounts."):format(R.Thousands(sum / EPIC_MOUNT)), 1, 0.82, 0, true)
		GameTooltip:AddLine(UI.Quip(sum, n), 1, 0.82, 0, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Each nerd's last known gold, from everyone with Riket in the last 60 days.", 0.6, 0.6, 0.6, true)
	if not R.db.shareGold then
		GameTooltip:AddLine("You don't share yours. /riket gold on to chip in.", 0.6, 0.6, 0.6, true)
	end
	GameTooltip:Show()
end

function UI.UsersTip(owner)
	local online, per = R.RiketOnline()
	local _, known = R.GoldTotal()
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:SetText("Nerds with Riket", 1, 1, 1)
	GameTooltip:AddLine(("%d online right now"):format(online), 1, 0.82, 0)
	for _, g in ipairs(R.Guilds()) do
		if per[g] then GameTooltip:AddLine(("   %s: %d"):format(g, per[g]), 1, 1, 1) end
	end
	GameTooltip:AddLine(("%d seen in the last 60 days"):format(math.max(known, online)), 1, 0.82, 0)
	GameTooltip:Show()
end

local function Chest(page)
	local function Part(font)
		local b = CreateFrame("Button", nil, page)
		b.text = Text(b, font, "RIGHT")
		b.text:SetPoint("RIGHT")
		b:SetHeight(16)
		b:SetScript("OnLeave", HideTip)
		return b
	end
	local function Dot()
		local d = Text(page, "GameFontDisableSmall")
		d:SetText("·")
		return d
	end
	local dot2 = Dot()
	dot2:SetPoint("RIGHT", frame.credit, "LEFT", -8, 0)
	local users = Part("GameFontHighlightSmall")
	users:SetPoint("RIGHT", dot2, "LEFT", -8, 0)
	users:SetScript("OnEnter", UI.UsersTip)
	local dot1 = Dot()
	dot1:SetPoint("RIGHT", users, "LEFT", -8, 0)
	local gold = Part("GameFontNormalSmall")
	gold:SetPoint("RIGHT", dot1, "LEFT", -8, 0)
	gold:SetScript("OnEnter", UI.ChestTip)
	page.gold, page.users = gold, users

	function page:RefreshChest()
		local sum = R.GoldTotal()
		local online = R.RiketOnline()
		gold.text:SetText(COIN .. " " .. R.FormatGold(sum))
		users.text:SetText(("%d with Riket"):format(online))
		gold:SetWidth(gold.text:GetStringWidth() + 2)
		users:SetWidth(users.text:GetStringWidth() + 2)
	end
	return gold
end

local function BuildMembers(page, width)
	-- Two layouts, with and without the gear columns; the special feature picks one, and a row is
	-- laid out again when the pick changed since its last turn.
	local function OnSort(key)
		local s = R.db.memberSort
		if s.key == key then s.desc = not s.desc
		else s.key, s.desc = key, FIRST_DESC[key] or false end
		page:Refresh()
	end
	local layouts = {}
	for _, gear in ipairs({ false, true }) do
		local c = Columns(gear and MEMBER_SPEC_GEAR or MEMBER_SPEC, width)
		local hs = Headers(page, c, OnSort)
		for _, h in ipairs(hs) do h:Hide() end
		layouts[gear] = { cols = c, headers = hs, gear = gear }
	end
	local function Lay(row, L)
		local c = L.cols
		local function At(fs, col)
			fs:ClearAllPoints()
			fs:SetPoint("LEFT", col[2] + 8, 0)
			fs:SetWidth(col[3] - 12)
		end
		At(row.name, c[1])
		row.name:SetWidth(c[1][3] - 30)   -- (room for the cross)
		row.kick:ClearAllPoints()
		row.kick:SetPoint("LEFT", c[1][2] + c[1][3] - 20, 0)
		At(row.level, c[2]) At(row.guild, c[3]) At(row.rank, c[4]) At(row.discord, c[5])
		if L.gear then At(row.ilvl, c[6]) At(row.gs, c[7]) end
		row.ilvl:SetShown(L.gear) row.gs:SetShown(L.gear)
		At(row.zone, c[#c])
		row.layout = L
	end
	function page:Layout()
		local L = layouts[UI.Feature("gear")]
		if self.layout == L then return end
		if self.layout then for _, h in ipairs(self.layout.headers) do h:Hide() end end
		for _, h in ipairs(L.headers) do h:Show() end
		self.layout, self.headers = L, L.headers
		if not L.gear and GEAR_KEYS[R.db.memberSort.key] then R.db.memberSort.key, R.db.memberSort.desc = "guild", false end
	end
	page:Layout()
	local cols = layouts[false].cols
	local list = List(page, 20, function(row)
		row.name = Cell(row, cols[1])
		row.kick = ns.Promote.KickCross(row, cols[1][2] + cols[1][3] - 20)
		-- Over the founder's dragon: a tooltip of its own. Only the mouse's motion stops here;
		-- clicks go through to the row (whisper, the menu).
		local fd = CreateFrame("Frame", nil, row)
		fd:SetSize(18, 18)
		fd:SetPoint("LEFT", row.name, "LEFT", -1, 0)
		fd:EnableMouse(true)
		if fd.SetMouseClickEnabled then fd:SetMouseClickEnabled(false) end
		fd:SetScript("OnEnter", function(self)
			Tip(self, row.item and row.item.name, { "The founder of " .. TITLE .. "." })
		end)
		fd:SetScript("OnLeave", HideTip)
		fd:Hide()
		row.founder = fd
		row.level = Cell(row, cols[2])
		row.guild = Cell(row, cols[3])
		row.rank = Cell(row, cols[4])
		row.discord = Cell(row, cols[5])
		row.discord:SetTextColor(0.6, 0.65, 1)
		row.ilvl = Cell(row, cols[6])
		row.gs = Cell(row, cols[6])
		row.zone = Cell(row, cols[6])
		row.zone:SetTextColor(0.82, 0.82, 0.82)
		Lay(row, page.layout)
		row:SetScript("OnClick", function(self, button)
			if not self.item then return end
			if self.item.offline then SayOffline(self.item)
			elseif button == "RightButton" then MemberMenu(self) else R.Whisper(self.item.name) end
		end)
		row:SetScript("OnEnter", function(self)
			local m = self.item
			if not m then return end
			local lines = { m.guild }
			if m.rank then lines[#lines + 1] = "Rank: " .. m.rank end
			if m.discord then
				lines[#lines + 1] = "Discord: " .. m.discord .. (ns.Verify.Verified(m.name, m.discord) and (" " .. UI.CHECK_MARK .. " verified") or "")
			end
			if m.gear and UI.Feature("gear") then lines[#lines + 1] = ("Gear: item level %d, GearScore %d"):format(m.gear.i, m.gear.s) end
			local note, officer = M.NoteOf(m.name), M.OfficerNoteOf(m.name)
			if note then lines[#lines + 1] = "Note: " .. note end
			if officer then lines[#lines + 1] = "Officer note: " .. officer end
			if m.offline then
				lines[#lines + 1] = OfflineFor(m)
				Tip(self, m.name, lines)
				return
			end
			if m.zone and m.zone ~= "" then lines[#lines + 1] = m.zone end
			Tip(self, m.name, lines, { "Click to whisper", "Right-click for more" })
		end)
		row:SetScript("OnLeave", HideTip)
	end, function(row, m)
		if row.layout ~= page.layout then Lay(row, page.layout) end
		row:SetAlpha(m.offline and 0.55 or 1)
		row.name:SetText(UI.MemberName(m.name, m.class))
		row.founder:SetShown(UI.FOUNDERS[m.name] == true)
		row.level:SetText(m.level and m.level > 0 and m.level or "")
		row.guild:SetText(GuildTag(m.guild))
		row.rank:SetText(m.rank or "")
		row.discord:SetText(m.discord and (ns.Verify.Verified(m.name, m.discord) and (m.discord .. " " .. UI.CHECK_MARK) or m.discord) or "")
		row.ilvl:SetText(UI.GearText(m.gear, "ilvl"))
		row.gs:SetText(UI.GearText(m.gear, "gs"))
		if m.found then   -- found by a note: the note, where the zone was
			row.zone:SetText(GREY .. m.found .. "|r")
		else
			row.zone:SetText(m.offline and (m.unknown and "Offline" or ("Offline " .. Ago(m.seen))) or m.zone or "")
		end
		row.kick:SetShown(ns.Promote.ShowsKick(m))
		ns.Promote.KickRowChanged(row.kick)
	end, "Nobody online yet. Members of the other guilds show once one of them with Riket is online.")
	list:SetPoint("TOPLEFT", 0, -26)
	list:SetPoint("BOTTOMRIGHT")
	page.list = list

	local offline = Check(page, "Show offline players", R.db.memberOffline, function(on)
		R.db.memberOffline = on
		page:Refresh()
	end, "Members who were online in the last 30 days, greyed out, with how long since.")
	offline:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 2)
	page.offline = offline
	local search = Input(page)
	search:SetSize(160, 20)
	search:SetPoint("LEFT", offline.label, "RIGHT", 16 + (search.pad or 0), -1)
	search.hint = Text(search, "GameFontDisableSmall")
	search.hint:SetPoint("LEFT", 6 - (search.pad or 0), 0)
	search.hint:SetText("Search name, Discord, note")
	search:SetScript("OnTextChanged", function(self)
		self.hint:SetShown((self:GetText() or "") == "")
		page:Refresh()
	end)
	search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	search:SetScript("OnEnter", function(self)
		Tip(self, "Search", { "Names, Discord names and guild notes in every nerd guild, offline players too.",
			"Officer notes too, in your own guild, if your rank can read them." }, nil, "ANCHOR_TOP")
	end)
	search:SetScript("OnLeave", HideTip)
	page.search = search
	local hint = Text(page, "GameFontDisableSmall")
	hint:SetPoint("LEFT", search, "RIGHT", 16, 1)
	hint:SetText("Click a column to sort   ·   Right-click a name for more")
	local chest = Chest(page)
	hint:SetPoint("RIGHT", chest, "LEFT", -16, 0)   -- (cut short rather than under the war chest)

	-- The rows' items, one for each member listed, are kept from one redraw to the next: a redraw
	-- fills them in again instead of making a thousand new tables, and Blizzard's list keeps
	-- them while the order is the same. pool: [guild] = { [name] = item }; shown: the list.
	local pool, shown, turn = {}, {}, 0
	local function Item(g, name)
		local byName = pool[g]
		if not byName then byName = {} pool[g] = byName end
		local it = byName[name]
		if not it then it = { name = name, guild = g } byName[name] = it end
		if it.turn == turn then return nil end   -- (listed twice: once is enough)
		it.turn = turn
		return it
	end
	local function Add(it, q, n)   -- n: how many are listed so far; returns the new count
		if q ~= "" then
			local hit, found = UI.MemberMatches(it, q)
			if not hit then return n end
			it.found = found
		end
		n = n + 1
		shown[n] = it
		return n
	end

	function page:Refresh()
		self:Layout()
		turn = turn + 1
		local n, hidden = 0, 0
		local q = R.Fold(strtrim(search:GetText() or ""))
		for _, g in ipairs(R.Guilds()) do
			local e = M.Get(g)
			if e then
				for _, m in ipairs(e.list) do
					local it = Item(g, m.name)
					if it then
						it.level, it.class, it.zone, it.rankIndex = m.level, m.class, m.zone, m.rankIndex
						it.rank = m.rank or M.RankName(g, m.rankIndex)
						it.discord, it.gear = R.DiscordOf(m.name), R.GearOf(m.name)
						it.offline, it.seen, it.unknown, it.found = nil, nil, nil, nil
						n = Add(it, q, n)
					end
				end
			end
		end
		for _, m in ipairs(M.Offline()) do
			if R.db.memberOffline or q ~= "" then   -- (a search looks among who is offline too)
				local it = Item(m.guild, m.name)
				if it then
					it.level, it.class, it.zone, it.rankIndex, it.rank = m.level, m.class, nil, m.rankIndex, m.rank
					it.discord, it.gear = R.DiscordOf(m.name), R.GearOf(m.name)
					it.offline, it.seen, it.unknown, it.found = true, m.seen, m.unknown, nil
					n = Add(it, q, n)
				end
			else
				hidden = hidden + 1
			end
		end
		for i = n + 1, #shown do shown[i] = nil end
		for g, byName in pairs(pool) do   -- (the items of members no longer listed go)
			for name, it in pairs(byName) do
				if it.turn ~= turn then byName[name] = nil end
			end
			if next(byName) == nil then pool[g] = nil end
		end
		local items = shown
		if q ~= "" then
			list.empty:SetText("Nobody's name, Discord name or guild note holds \"" .. strtrim(search:GetText()) .. "\".")
		else
			list.empty:SetText(hidden > 0 and "Nobody online right now. Tick \"Show offline players\" to see everyone."
				or "Nobody online yet. Members of the other guilds show once one of them with Riket is online.")
		end
		local s = R.db.memberSort
		SortMembers(items, s.key, s.desc)
		MarkSort(self.headers, s.key, s.desc)
		list:SetItems(items)
		self:RefreshChest()
	end
end

---------------------------------------------------------------------------
-- Page 2: Professions
---------------------------------------------------------------------------

local PROF_SPEC = { { "Profession", 0.20 }, { "Name", 0.25 }, { "Guild", 0.21 }, { "Skill", 0.10 }, { "Link", 0.24 } }
local FIND_SPEC = { { "Recipe", 0.34 }, { "Name", 0.23 }, { "Guild", 0.21 }, { "Profession", 0.22 } }

-- Text into the chat box that is open (a link, a question).
local function InsertChat(text)
	for _, fn in ipairs({ ChatFrameUtil and ChatFrameUtil.InsertLink or false, ChatEdit_InsertLink or false }) do
		if type(fn) == "function" then
			local ok, done = pcall(fn, text)
			if ok and done then return true end
		end
	end
	local get = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow) or ChatEdit_GetActiveWindow
	local ok, box = pcall(function() return get and get() end)
	if ok and IsTable(box) and box.Insert then box:Insert(text) return true end
	return false
end
UI.InsertChat = InsertChat

local function Skill(item)
	return item.max and item.max > 0 and (item.rank .. "/" .. item.max) or tostring(item.rank)
end

local function First(name) return (name or ""):match("^(%S+)") or name or "" end

-- A recipe: shift-click puts it in chat, a click asks its crafter to make it.
function UI.RecipeClicked(r)
	if not r then return end
	local link = P.RecipeLink(r.id) or r.name
	if IsModifiedClick and IsModifiedClick("CHATLINK") then InsertChat(link) return end
	if r.me then return end
	R.Whisper(r.crafter)
	InsertChat("Can you make " .. link .. "?")
end

local function RecipeTip(row)
	local r = row.item
	if not r then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local ok = type(GameTooltip.SetSpellByID) == "function" and pcall(GameTooltip.SetSpellByID, GameTooltip, r.id)
	if not ok then GameTooltip:SetText(r.name, 1, 1, 1) end
	if r.prof then GameTooltip:AddLine(r.crafter .. ", " .. r.prof.profession .. " " .. Skill(r.prof), 1, 1, 1, true) end   -- (a search's row)
	if r.offline then GameTooltip:AddLine(First(r.crafter) .. " is offline", 0.6, 0.6, 0.6, true)
	elseif not r.me then GameTooltip:AddLine("Click to ask " .. First(r.crafter) .. " to make it", 0.1, 1, 0.1, true) end
	GameTooltip:AddLine("Shift-click to put it in chat", 0.1, 1, 0.1, true)
	if r.prof then GameTooltip:AddLine("Right-click for more", 0.1, 1, 0.1, true) end
	GameTooltip:Show()
end

local function BuildProfessions(page, width)
	local cols = Columns(PROF_SPEC, width)
	local lv = CreateFrame("Frame", nil, page)   -- the list of everyone's professions
	lv:SetAllPoints()
	local rv = CreateFrame("Frame", nil, page)   -- or one player's recipes in one of them
	rv:SetAllPoints()
	rv:Hide()
	page.listView, page.recipes = lv, rv
	local view = {}   -- the recipes shown: item (the profession's row), token, asking, noAnswer

	local filter
	local function FilterLabel()
		local f = R.db.profFilter or 0
		return f == 0 and "All professions" or P.Name(f)
	end
	filter = Dropdown(lv, 180, "All professions", function(root)
		local function is(id) return (R.db.profFilter or 0) == id end
		local function set(id)
			R.db.profFilter = id
			page:FillList()
			if filter.standIn then filter:RiketUpdate(FilterLabel()) end
		end
		root:CreateRadio("All professions", is, set, 0)
		for _, k in ipairs(P.Known()) do root:CreateRadio(k.name, is, set, k.id) end
	end)
	filter:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -30)
	page.filter = filter

	local function ProfMenu(owner, item)
		Menu(owner, function(root)
			root:CreateTitle(item.name)
			root:CreateButton("Show recipes", function() page:ShowRecipes(item) end)
			if not item.me then root:CreateButton("Whisper", function() R.Whisper(item.name) end) end
		end)
	end

	local normal = CreateFrame("Frame", nil, lv)   -- everyone's professions
	normal:SetAllPoints()
	local found = CreateFrame("Frame", nil, lv)    -- or, while searching, the recipes that match
	found:SetAllPoints()
	found:Hide()
	page.normal, page.found = normal, found

	Headers(normal, cols)
	local list = List(normal, 20, function(row)
		row.prof = Cell(row, cols[1], "GameFontNormalSmall")
		row.name = Cell(row, cols[2])
		row.guild = Cell(row, cols[3])
		row.skill = Cell(row, cols[4])
		row.link = CreateFrame("Button", nil, row)
		row.link:SetPoint("LEFT", cols[5][2] + 8, 0)
		row.link:SetSize(cols[5][3] - 12, 18)
		row.link:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row.link.text = Text(row.link, "GameFontHighlightSmall")
		row.link.text:SetPoint("LEFT")
		row.link.text:SetPoint("RIGHT")
		row.link:SetScript("OnClick", function(self, button)
			local item = row.item
			if not item then return end
			if item.link and IsModifiedClick and IsModifiedClick("CHATLINK") then InsertChat(item.link) return end   -- into chat
			if button == "RightButton" then ProfMenu(self, item) else page:ShowRecipes(item) end
		end)
		row.link:SetScript("OnEnter", function(self)
			local item = row.item
			if not item then return end
			local hints = { "Click to see the recipes" }
			if item.link then hints[2] = "Shift-click to put the link in chat" end
			Tip(self, item.profession, { item.name .. ", " .. Skill(item) }, hints)
		end)
		row.link:SetScript("OnLeave", HideTip)
		row:SetScript("OnClick", function(self, button)
			local item = self.item
			if not item then return end
			if button == "RightButton" then ProfMenu(self, item) else page:ShowRecipes(item) end
		end)
		row:SetScript("OnEnter", function(self)
			local item = self.item
			if not item then return end
			local ago = R.Ago(item.t)
			local lines = { item.guild, "Heard " .. ago .. (ago == "now" and "" or " ago") }
			Tip(self, item.name, lines, { "Click to see the recipes", "Right-click for more" })
		end)
		row:SetScript("OnLeave", HideTip)
	end, function(row, item)
		row:SetAlpha(item.online and 1 or 0.55)
		row.prof:SetText(item.profession)
		row.name:SetText(R.ClassName(item.name, item.class) .. (item.me and (" " .. GREY .. "(you)|r") or (not item.online and (" " .. GREY .. "(offline)|r") or "")))
		row.guild:SetText(GuildTag(item.guild))
		row.skill:SetText(Skill(item))
		row.link.text:SetText(item.link or (GREY .. "-|r"))
	end, "No professions yet. They show as members with Riket come online.")
	list:SetPoint("TOPLEFT", 0, -26)
	list:SetPoint("BOTTOMRIGHT")
	page.list = list

	local ask = Button(lv, "Ask everyone again", 150)
	ask:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 3)
	ask:SetScript("OnClick", function()
		P.Ask()
		P.SendMine(true)
	end)
	ask:SetScript("OnEnter", function(self)
		Tip(self, "Ask everyone again", { "Everyone online with Riket sends their professions.",
			"Open each of your profession windows once, and Riket shares your recipes." })
	end)
	ask:SetScript("OnLeave", HideTip)
	page.ask = ask
	local offline = Check(lv, "Show offline players", R.db.profOffline, function(on)
		R.db.profOffline = on
		page:FillList()
	end, "Players who are offline, greyed out. Their recipes show if Riket has seen them.")
	offline:SetPoint("LEFT", ask, "RIGHT", 12, 0)
	page.offline = offline

	-- The recipe search: who can make it, in every nerd guild.
	local search = Input(lv)
	search:SetSize(170, 20)
	search:SetPoint("LEFT", offline.label, "RIGHT", 16 + (search.pad or 0), -1)
	search.hint = Text(search, "GameFontDisableSmall")
	search.hint:SetPoint("LEFT", 6 - (search.pad or 0), 0)
	search.hint:SetText("Search recipes")
	search:SetScript("OnTextChanged", function(self)
		self.hint:SetShown((self:GetText() or "") == "")
		page:FillList()
	end)
	search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	search:SetScript("OnEnter", function(self)
		Tip(self, "Search recipes", { "Who online can make it, in every nerd guild. Tick \"Show offline players\" for the rest.",
			"Recipes show once their crafter has opened the profession window with Riket." }, nil, "ANCHOR_TOP")
	end)
	search:SetScript("OnLeave", HideTip)
	page.search = search

	local fcols = Columns(FIND_SPEC, width)
	Headers(found, fcols)
	local hits = List(found, 20, function(row)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", fcols[1][2] + 6, 0)
		row.recipe = Text(row, "GameFontNormalSmall")
		row.recipe:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.recipe:SetWidth(fcols[1][3] - 34)
		row.name = Cell(row, fcols[2])
		row.guild = Cell(row, fcols[3])
		row.prof = Cell(row, fcols[4])
		row:SetScript("OnClick", function(self, button)
			local r = self.item
			if not r then return end
			if button == "RightButton" then ProfMenu(self, r.prof) return end
			local shift = IsModifiedClick and IsModifiedClick("CHATLINK")
			if r.offline and not shift then R.Print(r.crafter .. " is offline.") return end
			UI.RecipeClicked(r)
		end)
		row:SetScript("OnEnter", RecipeTip)
		row:SetScript("OnLeave", HideTip)
	end, function(row, r)
		row:SetAlpha(r.offline and 0.55 or 1)
		row.icon:SetTexture(P.RecipeIcon(r.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
		row.recipe:SetText(r.name)
		row.name:SetText(R.ClassName(r.crafter, r.class) .. (r.me and (" " .. GREY .. "(you)|r") or (r.offline and (" " .. GREY .. "(offline)|r") or "")))
		row.guild:SetText(GuildTag(r.guild))
		row.prof:SetText(r.prof.profession .. " " .. GREY .. Skill(r.prof) .. "|r")
	end, "")
	hits:SetPoint("TOPLEFT", 0, -26)
	hits:SetPoint("BOTTOMRIGHT")
	page.hits = hits

	local function FillHits(q)
		local items, hidden = {}, 0   -- online players only, unless "Show offline players" is ticked
		for _, r in ipairs(P.FindRecipes(q, R.db.profFilter or 0)) do
			r.online = r.me or M.IsOnline(r.crafter)
			r.offline = not r.online
			if r.online or R.db.profOffline then items[#items + 1] = r else hidden = hidden + 1 end
		end
		table.sort(items, function(a, b)
			if a.name ~= b.name then return a.name < b.name end
			if a.online ~= b.online then return a.online end   -- online first
			if a.prof.rank ~= b.prof.rank then return a.prof.rank > b.prof.rank end
			return a.crafter < b.crafter
		end)
		local what = "\"" .. strtrim(search:GetText()) .. "\""
		if hidden > 0 then
			hits.empty:SetText("Nobody online has a recipe with " .. what .. ". Tick \"Show offline players\" to see who else can make it.")
		else
			hits.empty:SetText("Nobody has a recipe with " .. what .. " that Riket has heard of" ..
				((R.db.profFilter or 0) ~= 0 and (" in " .. P.Name(R.db.profFilter)) or "") ..
				". Recipes show once their crafter has opened the profession window with Riket.")
		end
		hits:SetItems(items)
	end

	-- online players only, unless asked; everyone's own professions always
	function page:FillList()
		local q = R.Fold(strtrim(search:GetText() or ""))
		normal:SetShown(q == "")
		found:SetShown(q ~= "")
		if q ~= "" then FillHits(q) return end
		local items, hidden = {}, 0
		for _, item in ipairs(P.Rows(R.db.profFilter or 0)) do
			item.online = item.me or M.IsOnline(item.name)
			if item.online or R.db.profOffline then items[#items + 1] = item else hidden = hidden + 1 end
		end
		list.empty:SetText(hidden > 0 and "Nobody with these professions is online right now. Tick \"Show offline players\" to see everyone."
			or "No professions yet. They show as members with Riket come online.")
		list:SetItems(items)
	end

	-- One player's recipes ---------------------------------------------------

	local back = Button(rv, "Back", 80)
	back:SetPoint("TOPLEFT", 2, -1)
	back:SetScript("OnClick", function() page:ShowList() end)
	rv.back = back
	rv.title = Text(rv, "GameFontNormal")
	rv.title:SetPoint("LEFT", back, "RIGHT", 12, 0)
	rv.title:SetPoint("RIGHT", rv, "RIGHT", -200, 0)
	local search = Input(rv)
	search:SetSize(170, 20)
	search:SetPoint("TOPRIGHT", -8, -2)
	search.hint = Text(search, "GameFontDisableSmall")
	search.hint:SetPoint("LEFT", 6 - (search.pad or 0), 0)
	search.hint:SetText("Search")
	rv.search = search

	local rlist = List(rv, 20, function(row)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", 6, 0)
		row.name = Text(row, "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.name:SetPoint("RIGHT", -8, 0)
		row:SetScript("OnClick", function(self) UI.RecipeClicked(self.item) end)
		row:SetScript("OnEnter", RecipeTip)
		row:SetScript("OnLeave", HideTip)
	end, function(row, r)
		row.icon:SetTexture(r.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		row.name:SetText(r.name)
	end, "")
	rlist:SetPoint("TOPLEFT", 0, -28)
	rlist:SetPoint("BOTTOMRIGHT")
	rv.list = rlist

	local hint = Text(rv, "GameFontDisableSmall")
	hint:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 9)
	rv.hint = hint
	hint:SetText("Click a recipe to ask for it   ·   Shift-click to put it in chat")

	local function Empty(item, rec, shown)
		local who = First(item.name)
		if rec then return shown == 0 and "No recipes match your search." or "" end
		if item.me then return "Open your " .. item.profession .. " window once, and Riket reads your recipes." end
		if view.asking then return "Asking " .. who .. " for the recipes..." end
		if P.notRead[item.name .. ":" .. item.id] then
			return who .. " hasn't opened the " .. item.profession .. " window with Riket 1.4.4 or newer yet. The recipes show once they have."
		end
		if not item.online then
			return who .. " is offline, and Riket hasn't seen these recipes yet. They show once " .. who .. " has opened the " ..
				item.profession .. " window with Riket 1.4.4 or newer."
		end
		if view.noAnswer then return "No answer from " .. who .. ". Riket shares recipes from version 1.4.4, so " .. who .. " may need to update." end
		return ""
	end

	function rv:Fill()
		local item = view.item
		if not item then return end
		local rec = P.RecipesOf(item.name, item.id)
		local title = R.ClassName(item.name, item.class) .. "   " .. item.profession .. " " .. Skill(item)
		if rec then
			title = title .. "   " .. GREY .. rec.n .. " recipes"
			if not item.me and time() - rec.t >= 3600 then title = title .. ", heard " .. R.Ago(rec.t) .. " ago" end
			title = title .. "|r"
		end
		rv.title:SetText(title)
		local items = {}
		if rec then
			local q = strtrim(search:GetText() or ""):lower()
			for _, id in ipairs(P.Decode(rec.s) or {}) do
				local name = P.RecipeName(id) or ("Recipe " .. id)
				if q == "" or name:lower():find(q, 1, true) then
					items[#items + 1] = { id = id, name = name, icon = P.RecipeIcon(id), crafter = item.name, me = item.me }
				end
			end
			table.sort(items, function(a, b) return a.name < b.name end)
		end
		rlist.empty:SetText(Empty(item, rec, #items))
		rlist:SetItems(items)
		hint:SetText(item.me and "Shift-click a recipe to put it in chat" or "Click a recipe to ask for it   ·   Shift-click to put it in chat")
	end

	search:SetScript("OnTextChanged", function(self)
		self.hint:SetShown((self:GetText() or "") == "")
		rv:Fill()
	end)
	search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

	function page:ShowRecipes(item)
		HideTip()
		view.item, view.token, view.asking, view.noAnswer = item, {}, false, false
		lv:Hide()
		rv:Show()
		search:SetText("")
		search.hint:Show()
		local rec = P.RecipesOf(item.name, item.id)
		if not item.me and item.online and not (rec and time() - rec.t < 120) and P.AskRecipes(item.name, item.id) then
			view.asking = true
			local token = view.token
			C_Timer.After(8, function()
				if view.token ~= token or not view.asking then return end
				view.asking, view.noAnswer = false, true
				rv:Fill()
			end)
		end
		rv:Fill()
	end
	function page:ShowList()
		view.item = nil
		rv:Hide()
		lv:Show()
		self:FillList()
	end

	R.OnChange(function(what, name, id)
		if what == "recipes" and lv:IsShown() and found:IsShown() and page:IsVisible() then UI.Soon("recipes") return end   -- new recipes for the search
		if what ~= "recipes" or not rv:IsShown() then return end
		local item = view.item
		if item and item.name == name and item.id == id then
			view.asking = false
			rv:Fill()
		end
	end)

	-- The filter's menu is made again only when the professions in it or the choice changed
	-- (making it makes a description of every entry).
	local menuIds, menuFilter = {}, nil
	function page:Refresh()
		local known, f = P.Known(), R.db.profFilter or 0
		local same = f == menuFilter and #known == #menuIds
		for i, k in ipairs(known) do
			if menuIds[i] ~= k.id then same = false end
			menuIds[i] = k.id
		end
		for i = #known + 1, #menuIds do menuIds[i] = nil end
		menuFilter = f
		if not same then filter:RiketUpdate(FilterLabel()) end
		self:FillList()
		if rv:IsShown() then rv:Fill() end
	end
end


---------------------------------------------------------------------------
-- Page 3: Discord. Everyone sets their Discord name here; Riket stays off until then. Where
-- the guild lets members edit notes, one click puts it in the guild note too.
---------------------------------------------------------------------------

local function BuildDiscord(page, width)
	local textWidth = math.min(width - 28, 640)
	local head = Text(page, "GameFontNormalLarge")
	head:SetPoint("TOPLEFT", 14, -12)
	head:SetText("Discord")
	local intro = Text(page, "GameFontHighlight")
	intro:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -8)
	intro:SetWidth(textWidth)
	intro:SetWordWrap(true)
	intro:SetText("Everyone in the nerd guilds sets their Discord name here. Riket stays off until you have, and the others see it next to your character.")

	local label = Text(page, "GameFontNormal")
	label:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -18)
	label:SetText("Your Discord name")
	local input = Input(page)
	input:SetSize(240, 20)
	input:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 6, -8)
	local save = Button(page, SAVE or "Save", 100)
	save:SetPoint("LEFT", input, "RIGHT", 12, 0)
	local state = Text(page, "GameFontHighlightSmall")
	state:SetPoint("TOPLEFT", input, "BOTTOMLEFT", -6, -10)
	state:SetWidth(textWidth)
	state:SetWordWrap(true)

	local noteHead = Text(page, "GameFontNormal")
	noteHead:SetPoint("TOPLEFT", state, "BOTTOMLEFT", 0, -22)
	noteHead:SetText("Guild note")
	local note = Text(page, "GameFontHighlightSmall")
	note:SetPoint("TOPLEFT", noteHead, "BOTTOMLEFT", 0, -8)
	note:SetWidth(textWidth)
	local noteBtn = Button(page, "Put my Discord name in my guild note", 280)
	noteBtn:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -8)
	local noteInfo = Text(page, "GameFontDisableSmall")
	noteInfo:SetPoint("TOPLEFT", noteBtn, "BOTTOMLEFT", 0, -6)
	noteInfo:SetWidth(textWidth)
	noteInfo:SetWordWrap(true)

	local show = Check(page, "Show the other guilds' guild chat in my chat windows too", R.db.toChatFrame,
		function(on) R.db.toChatFrame = on end,
		"Their lines always show in the guild window's guild chat. This puts them in your normal chat windows as well.")
	show:SetPoint("TOPLEFT", noteInfo, "BOTTOMLEFT", -2, -22)

	-- Discord verification, once the guild's leaders have turned it on (Verify.lua).
	local vbox = CreateFrame("Frame", nil, page)
	vbox:SetPoint("TOPLEFT", show, "BOTTOMLEFT", 2, -18)
	vbox:SetSize(textWidth, 110)
	local vhead = Text(vbox, "GameFontNormal")
	vhead:SetPoint("TOPLEFT")
	vhead:SetText("Verify your Discord name")
	local vinfo = Text(vbox, "GameFontHighlightSmall")
	vinfo:SetPoint("TOPLEFT", vhead, "BOTTOMLEFT", 0, -6)
	vinfo:SetWidth(textWidth)
	vinfo:SetWordWrap(true)
	local vinput = Input(vbox)
	vinput:SetSize(360, 20)
	vinput:SetMaxLetters(1000)
	vinput:SetPoint("TOPLEFT", vinfo, "BOTTOMLEFT", 6, -8)
	local vbtn = Button(vbox, "Verify", 100)
	vbtn:SetPoint("LEFT", vinput, "RIGHT", 12, 0)
	local vstate = Text(vbox, "GameFontHighlightSmall")
	vstate:SetPoint("TOPLEFT", vinput, "BOTTOMLEFT", -6, -8)
	vstate:SetWidth(textWidth)
	vstate:SetWordWrap(true)
	local WHY = {
		nokey = "|cffff8040Riket's Discord bot isn't running yet, so no code can be checked.|r",
		bad = "|cffff4040That isn't a code from Riket's bot. Copy all of it, from NL1. to the end.|r",
		forged = "|cffff4040That code isn't signed by Riket's bot.|r",
		other = "|cffff4040That code is for another character. Ask the bot again with this character's name.|r",
		revoked = "|cffff4040Riket's admin has taken that code back. Ask the bot for a new one.|r",
		off = "|cffff8040Discord verification is off in your guild.|r",
	}
	local function Verify()
		local ok, r = ns.Verify.Use(vinput:GetText())
		if ok then
			vinput:SetText("")
			vinput:ClearFocus()
			R.Print("your Discord name is verified: " .. r.discord .. ".")
			page:Refresh()
		else
			vstate:SetText(WHY[r] or WHY.bad)
		end
	end
	vinput:SetScript("OnEnterPressed", Verify)
	vinput:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	vbtn:SetScript("OnClick", Verify)
	vbox:Hide()
	page.vbox, page.vinput, page.vbtn, page.vstate, page.vinfo = vbox, vinput, vbtn, vstate, vinfo

	local function Save()
		if UI.SaveDiscord(input:GetText()) then
			input:ClearFocus()
			page:Refresh()
		else
			state:SetText("|cffff4040At least two letters, please.|r")
		end
	end
	input:SetScript("OnEnterPressed", Save)
	input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	save:SetScript("OnClick", Save)
	noteBtn:SetScript("OnClick", function()
		local d = R.Discord()
		if not d then return end
		if M.WriteNote(d) then R.Print("Your guild note is now your Discord name.")
		else R.Print("The game didn't take the guild note.") end
		M.Ask()
		C_Timer.After(2, function() if page:IsShown() then page:Refresh() end end)
	end)
	page.input, page.save, page.state, page.note, page.noteBtn, page.noteInfo, page.show = input, save, state, note, noteBtn, noteInfo, show

	function page:Refresh()
		local d = R.Discord()
		if not input:HasFocus() then input:SetText(d or "") end
		if d then state:SetText("|cff40ff40Riket is on.|r Your Discord name is " .. d .. ".")
		else state:SetText("|cffff8040Riket is off until you set your Discord name.|r") end
		local current = M.MyNote()
		if current == nil then note:SetText("Your guild note: " .. GREY .. "loading|r")
		else note:SetText("Your guild note: " .. (current ~= "" and (current:gsub("|", "||")) or (GREY .. "(empty)|r"))) end
		local can = M.CanEditNote()
		local holds = d ~= nil and current ~= nil and current:lower():find(R.Cut(d, 31):lower(), 1, true) ~= nil
		noteBtn:SetEnabled(d ~= nil and can and not holds)
		if holds then noteInfo:SetText("Your guild note holds your Discord name.")
		elseif not can then noteInfo:SetText("Your rank can't edit guild notes. Ask an officer to put your Discord name there.")
		else noteInfo:SetText("It shows in the guild roster, also for those without Riket.") end
		show:SetChecked(R.db.toChatFrame and true or false)
		local g = R.MyGuild()
		vbox:SetShown(g ~= nil and ns.Verify.IsOn(g))
		if vbox:IsShown() then
			vinfo:SetText(("Your guild has turned on Discord verification. In the nerds' Discord, write |cffffffff/riket verify %s|r and Riket's bot sends you a code. Paste it here.")
				:format(R.Me() or "your character"))
			local p = ns.Verify.ProofOf(R.Me())
			if p and ns.Verify.Verified(R.Me(), d) then
				vstate:SetText(UI.CHECK_MARK .. " |cff40ff40Verified as " .. p.discord .. ".|r")
			elseif p then
				vstate:SetText("|cffff8040Verified as " .. p.discord .. ", but your Discord name is now " .. tostring(d) .. ". Paste the code again, or ask the bot for a new one.|r")
			elseif not vinput:HasFocus() then
				vstate:SetText(ns.Verify.KEY and "Not verified yet." or WHY.nokey)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Special features: a button in the top bar, left of the promote button (Members) and the
-- profession filter, on every page. It opens a small panel of ticks; each feature is off until
-- ticked, and the ticks are kept for the whole account.
---------------------------------------------------------------------------

UI.FEATURES = {
	{ key = "gear", label = "iLvl and GearScore",
		tip = "Two columns in Members: each nerd's average item level and GearScore. Only players with Riket have them." },
	{ key = "jOpensRiket", label = "J opens Riket",
		tip = "The guild window opens on Riket's page (Members at first) instead of Blizzard's guild chat." },
	{ key = "shortNames", label = "NL 1 and NL 2 in chat",
		tip = "The other guilds' chat lines say [NL 1], [NL 2] and so on instead of the whole guild name." },
}

function UI.SetFeature(key, on)
	R.db.features[key] = on and true or false
	if key == "gear" and pages[PAGE_MEMBERS] and pages[PAGE_MEMBERS]:IsShown() then pages[PAGE_MEMBERS]:Refresh() end
	if key == "shortNames" and CO.smf and CO.box and CO.box:IsShown() then CO.Fill() end
end

-- Discord verification (Verify.lua): below the ticks, for the guild master and rank 1 of each
-- guild one tick for their guild, and for Riket's admin one for every guild. It is off until
-- one of them turns it on, and turning it on asks first.
UI.CHECK_MARK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t"

function UI.VerifyWarning(g)
	local lines = {
		"Everyone in " .. g .. " is then asked to prove their Discord name with a code from Riket's Discord bot.",
		"A verified player's Discord name and Discord ID are shared with everyone who has Riket.",
		"Only the guild master, rank 1 and Riket's admin can turn it on or off.",
	}
	if not ns.Verify.KEY then lines[#lines + 1] = "Riket's Discord bot isn't running yet: nobody can get a code until it is." end
	return lines
end

function UI.BuildLeaderFeatures(p, y)
	local V = ns.Verify
	local base = 46 + 44 * #UI.FEATURES
	local sep = p:CreateTexture(nil, "ARTWORK")
	sep:SetColorTexture(0.55, 0.45, 0.25, 0.6)
	sep:SetSize(300, 1)
	sep:SetPoint("TOPLEFT", 14, y - 2)
	local head = Text(p, "GameFontNormalSmall")
	head:SetPoint("TOPLEFT", 14, y - 10)
	head:SetText("|cffff8040For guild leaders|r")
	p.leaderSep, p.leaderHead, p.leaderRows = sep, head, {}

	-- Asked before it goes on: the warning again, and two buttons.
	local ask = CreateFrame("Frame", nil, p, HasTemplate("BackdropTemplate") and "BackdropTemplate" or nil)
	ask:SetSize(330, 150)
	ask:SetPoint("TOPRIGHT", p, "BOTTOMRIGHT", 0, -2)
	ask:EnableMouse(true)
	if ask.SetBackdrop then
		ask:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		ask:SetBackdropColor(0.2, 0.03, 0.03, 0.97)
	end
	ask.text = Text(ask, "GameFontHighlightSmall")
	ask.text:SetPoint("TOPLEFT", 14, -12)
	ask.text:SetWidth(302)
	ask.text:SetWordWrap(true)
	ask.yes = Button(ask, "Turn on", 110)
	ask.yes:SetPoint("BOTTOMLEFT", 14, 12)
	ask.no = Button(ask, CANCEL or "Cancel", 110)
	ask.no:SetPoint("BOTTOMRIGHT", -14, 12)
	ask.yes:SetScript("OnClick", function()
		if ask.guild then V.Set(ask.guild, true) end
		ask:Hide()
		p:UpdateLeaders()
	end)
	ask.no:SetScript("OnClick", function() ask:Hide() end)
	ask:Hide()
	p.ask = ask

	local function Row(i)
		local c = p.leaderRows[i]
		if c then return c end
		c = Check(p, "", false, function(on)
			if not c.guild then return end
			if on then   -- not yet: first the warning
				c:SetChecked(false)
				ask.guild = c.guild
				ask.text:SetText("|cffff4040Warning|r\nTurn on Discord verification for " .. c.guild .. "?\n\n"
					.. table.concat(UI.VerifyWarning(c.guild), "\n"))
				ask:Show()
			else
				V.Set(c.guild, false)
				ask:Hide()
			end
		end)
		c:SetScript("OnEnter", function(self)
			if not self.guild then return end
			local lines = UI.VerifyWarning(self.guild)
			lines[1] = "|cffff4040Warning:|r " .. lines[1]
			table.insert(lines, 1, V.IsOn(self.guild) and "On." or "Off.")
			Tip(self, "Discord verification", lines, nil, "ANCHOR_RIGHT")
		end)
		c:SetScript("OnLeave", HideTip)
		p.leaderRows[i] = c
		return c
	end

	function p:UpdateLeaders()
		local guilds, me = {}, R.MyGuild()
		if V.IsAdmin(R.Me()) then
			for _, g in ipairs(R.Guilds()) do guilds[#guilds + 1] = g end
		elseif me and V.ICanLead(me) then
			guilds[1] = me
		end
		sep:SetShown(#guilds > 0)
		head:SetShown(#guilds > 0)
		for i, g in ipairs(guilds) do
			local c = Row(i)
			c.guild = g
			c.label:SetText("Discord verification for " .. g)
			c:SetHitRectInsets(0, -((R.Plain(c.label:GetStringWidth()) or 0) + 4), 0, 0)
			c:SetChecked(V.IsOn(g))
			c:ClearAllPoints()
			c:SetPoint("TOPLEFT", 10, y - 26 - (i - 1) * 26)
			c:Show()
		end
		for i = #guilds + 1, #self.leaderRows do self.leaderRows[i]:Hide() self.leaderRows[i].guild = nil end
		self:SetHeight(base + (#guilds > 0 and (30 + 26 * #guilds) or 0))
		self.leaders = guilds
	end
	p:HookScript("OnHide", function() ask:Hide() end)
end

function UI.BuildFeatures()
	local b = Button(frame, "Special features", 140)
	b:SetHeight(22)
	b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -212, -31)
	local p = CreateFrame("Frame", nil, frame, HasTemplate("BackdropTemplate") and "BackdropTemplate" or nil)
	p:SetSize(330, 46 + 44 * #UI.FEATURES)
	p:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -4)
	p:SetFrameLevel((R.Plain(frame:GetFrameLevel()) or 0) + 20)
	p:EnableMouse(true)   -- (clicks on it don't fall through to the list under it)
	if p.SetBackdrop then
		p:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		p:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
	else
		local bg = p:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.05, 0.05, 0.05, 0.95)
	end
	local title = Text(p, "GameFontNormal")
	title:SetPoint("TOPLEFT", 14, -12)
	title:SetText("Special features")
	p.checks = {}
	for i, f in ipairs(UI.FEATURES) do
		local c = Check(p, f.label, UI.Feature(f.key), function(on) UI.SetFeature(f.key, on) end)
		c:SetPoint("TOPLEFT", 10, -34 - (i - 1) * 44)
		local d = Text(p, "GameFontDisableSmall")
		d:SetPoint("TOPLEFT", c.label, "BOTTOMLEFT", 0, -2)
		d:SetWidth(280)
		d:SetWordWrap(true)
		d:SetText(f.tip)
		c.key = f.key
		p.checks[f.key] = c
	end
	UI.BuildLeaderFeatures(p, -34 - #UI.FEATURES * 44)
	p:Hide()
	b:SetScript("OnClick", function()
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		if p:IsShown() then p:Hide() return end
		for key, c in pairs(p.checks) do c:SetChecked(UI.Feature(key)) end
		p:UpdateLeaders()
		p:Show()
	end)
	b:SetScript("OnEnter", function(self)
		Tip(self, "Special features", { "Extra features, each off until you tick it." }, { "Click to choose" }, "ANCHOR_TOP")
	end)
	b:SetScript("OnLeave", HideTip)
	frame:HookScript("OnHide", function() p:Hide() end)
	UI.featuresButton, UI.featuresPanel = b, p
end

---------------------------------------------------------------------------
-- Building the panel
---------------------------------------------------------------------------

local function Build(panel)
	frame = panel
	local width = R.Plain(panel:GetWidth()) or 0
	if width < 600 then width = 814 end   -- (the guild window's usual width, while it has none yet)
	local listWidth = width - 34          -- inside the inset, less the scroll bar

	-- the strip under the title bar: who is online, and each page's controls on the right
	frame.status = Text(frame, "GameFontHighlightSmall")
	frame.status:SetPoint("TOPLEFT", 66, -31)
	frame.status:SetPoint("RIGHT", frame, "RIGHT", -360, 0)   -- (left of Special features)
	frame.status:SetHeight(26)
	frame.status:SetJustifyV("TOP")
	frame.status:SetWordWrap(true)

	-- the bottom bar: the credit on the right
	frame.credit = Text(frame, "GameFontDisableSmall", "RIGHT")
	frame.credit:SetPoint("BOTTOMRIGHT", -12, 9)
	frame.credit:SetText(TITLE .. " v" .. tostring(R.VERSION) .. "   ·   " .. CREDIT)

	local content = CreateFrame("Frame", nil, frame)
	content:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT", 4, -4)
	content:SetPoint("BOTTOMRIGHT", frame.Inset, "BOTTOMRIGHT", -4, 4)
	for i, build in ipairs({ BuildMembers, BuildProfessions, BuildDiscord }) do
		local page = CreateFrame("Frame", nil, content)
		page:SetAllPoints()
		page:Hide()
		build(page, listWidth)
		pages[i] = page
	end
	UI.pages, UI.frame = pages, frame
	UI.BuildFeatures()
	frame:SetScript("OnShow", function() UI.Refresh() end)
	ns.Promote.Attach(pages[PAGE_MEMBERS], frame)
end

---------------------------------------------------------------------------
-- Keeping the window current. What the others send (lists, hellos, gold, gear) comes all the
-- time and often in bursts, and redrawing a page of a thousand members for each was most of
-- what Riket cost while the window was open. So a change is only noted, the window catches up
-- at most every REFRESH_GAP seconds, and only what shows it is redrawn: gold only the war
-- chest, gear only the Members list while its gear columns are on, any other kind only the page
-- that shows that kind (SHOWS) and the top bar.
---------------------------------------------------------------------------

UI.REFRESH_GAP = 2
local SHOWS = {
	[PAGE_MEMBERS] = { members = true, peer = true, ready = true, guild = true, discord = true, me = true, verify = true },
	[PAGE_PROFS] = { members = true, peer = true, ready = true, guild = true, me = true, profs = true, recipes = true },
	[PAGE_DISCORD] = { members = true, ready = true, guild = true, discord = true, me = true, verify = true },
}
local NOT_IN_BAR = { profs = true, recipes = true, gold = true, gear = true }   -- (who is online, the promote button)
local dirty, soon, drawn = {}, false, nil

function UI.Refresh()
	if not frame or not frame:IsShown() then return end
	dirty, drawn = {}, GetTime()   -- (all of it, now: what was waiting too)
	Safe("place the promote button", ns.Promote.Update)
	Status()
	local i = R.db.tab or PAGE_MEMBERS
	if pages[i] and pages[i]:IsShown() and pages[i].Refresh then pages[i]:Refresh() end
end

function UI.Flush()
	soon = false
	local d = dirty
	dirty = {}
	if not frame or not frame:IsShown() then return end
	drawn = GetTime()
	local i = R.db.tab or PAGE_MEMBERS
	local page = pages[i]
	local bar, full = false, false
	for what in pairs(d) do
		if not NOT_IN_BAR[what] then bar = true end
		if SHOWS[i] and SHOWS[i][what] then full = true end
	end
	if bar then
		Safe("place the promote button", ns.Promote.Update)
		Status()
	end
	if not (page and page:IsShown() and page.Refresh) then return end
	if i == PAGE_MEMBERS and d.gear and UI.Feature("gear") then full = true end
	if full then page:Refresh()
	elseif i == PAGE_MEMBERS and d.gold then page:RefreshChest() end
end

-- A change of this kind ("members", "gold"...) while the window is open: it catches up soon.
function UI.Soon(what)
	dirty[what] = true
	if soon then return end
	soon = true
	C_Timer.After(drawn and math.max(0, drawn + UI.REFRESH_GAP - GetTime()) or 0, UI.Flush)
end

---------------------------------------------------------------------------
-- The guild window (J): Riket's tabs under the window's own on its right side. Clicking one
-- lays Riket's pages over the window's content; the window's own tabs, closing the window or a
-- new mode take them away again.
---------------------------------------------------------------------------

local KNOWN_TABS = { "ChatTab", "RosterTab", "GuildBenefitsTab", "GuildInfoTab" }
J.keys = {}

-- The window's own side tabs: the ones we know, plus any other check button whose key ends in
-- "Tab" (a client may have more than we know of).
function J.BlizzardTabs()
	local host = Host()
	local list, seen = {}, {}
	if not IsTable(host) then return list end
	local function Add(key, t)
		if IsTable(t) and not seen[t] and not t.riket then
			seen[t] = true
			J.keys[t] = key
			list[#list + 1] = t
		end
	end
	for _, key in ipairs(KNOWN_TABS) do Add(key, host[key]) end
	for key, v in pairs(host) do
		if type(key) == "string" and key:match("Tab$") and IsTable(v) and type(v.IsObjectType) == "function"
			and v:IsObjectType("CheckButton") then Add(key, v) end
	end
	return list
end

-- The lowest of the window's shown tabs, by where it actually sits (the window's order of
-- them is its own); in our list's order while they have no position yet.
function J.LowestTab()
	local shown, all = {}, true
	for _, t in ipairs(J.BlizzardTabs()) do
		if t:IsShown() then
			local b = R.Plain(t:GetBottom())
			shown[#shown + 1] = { t = t, b = b }
			if type(b) ~= "number" then all = false end
		end
	end
	if #shown == 0 then return nil end
	if not all then return shown[#shown].t end
	table.sort(shown, function(x, y) return x.b > y.b end)
	return shown[#shown].t
end

-- The gap between the window's own tabs, so ours line up with them.
function J.TabGap()
	local tabs = {}
	for _, t in ipairs(J.BlizzardTabs()) do
		local top, bottom = R.Plain(t:GetTop()), R.Plain(t:GetBottom())
		if t:IsShown() and type(top) == "number" and type(bottom) == "number" then tabs[#tabs + 1] = { top = top, bottom = bottom } end
	end
	table.sort(tabs, function(x, y) return x.top > y.top end)
	if #tabs >= 2 then
		local gap = tabs[1].bottom - tabs[2].top
		if gap >= 0 and gap < 60 then return gap end
	end
	return 17
end

function J.Minimized()
	local host = Host()
	if IsTable(host) and host.GetDisplayMode and COMMUNITIES_FRAME_DISPLAY_MODES and COMMUNITIES_FRAME_DISPLAY_MODES.MINIMIZED ~= nil then
		local ok, mode = pcall(host.GetDisplayMode, host)
		if ok and mode == COMMUNITIES_FRAME_DISPLAY_MODES.MINIMIZED then return true end
	end
	return false
end

-- The club and stream the window shows.
function J.Selection()
	local host = Host()
	if not IsTable(host) then return nil end
	local clubId, streamId
	if host.GetSelectedClubId then
		local ok, id = pcall(host.GetSelectedClubId, host)
		if ok then clubId = R.Plain(id) end
	end
	if host.GetSelectedStreamId then
		local ok, id = pcall(host.GetSelectedStreamId, host)
		if ok then streamId = R.Plain(id) end
	end
	return clubId, streamId
end

-- Is it the guild (not another community)? strict: no when we can't tell.
function J.GuildSelected(strict)
	local clubId = J.Selection()
	if not clubId or not (C_Club and C_Club.GetClubInfo and Enum and Enum.ClubType) then return not strict end
	local ok, info = pcall(C_Club.GetClubInfo, clubId)
	if not ok or type(info) ~= "table" or info.clubType == nil then return not strict end
	return info.clubType == Enum.ClubType.Guild
end

-- Is it the guild's own chat (not officer chat)?
function J.GuildStreamSelected()
	if not J.GuildSelected(true) then return false end
	local clubId, streamId = J.Selection()
	if not streamId then return true end   -- (no way to tell: the guild's first stream is its chat)
	if not (C_Club and C_Club.GetStreamInfo and Enum and Enum.ClubStreamType) then return true end
	local ok, info = pcall(C_Club.GetStreamInfo, clubId, streamId)
	if not ok or type(info) ~= "table" or info.streamType == nil then return true end
	return info.streamType == Enum.ClubStreamType.Guild
end

function J.ShowTabs()
	local host = Host()
	if not (R.db and R.MyGuild() and IsTable(host)) then return false end
	if J.Minimized() then return false end
	return J.GuildSelected(false)
end

J.SUITE_GAP = 10   -- between the NL tab and the Dungeon Finder's, beside it: a little air

function J.PlaceTabs()
	local host = Host()
	if not J.tabs or not IsTable(host) then return end
	local show = J.ShowTabs()
	local lowest, gap = J.LowestTab(), J.TabGap()
	for i, t in ipairs(J.tabs) do
		t:ClearAllPoints()
		local above = (i == 1) and lowest or J.tabs[i - 1]
		if above then t:SetPoint("TOP", above, "BOTTOM", 0, -gap)
		else t:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, -40 - (i - 1) * (32 + gap)) end
		t:SetShown(show)
	end
	-- Xnik's modules (the Dungeon Finder) in a row to the right of the NL tab, Riket's first,
	-- with a little air between their frames
	Safe("add the Nerdelandslaget suite's tabs", J.SuiteTabs)
	local left = J.tabs[1]
	for _, t in ipairs(J.suite or {}) do
		t:ClearAllPoints()
		t:SetPoint("LEFT", left, "RIGHT", J.SUITE_GAP, 0)
		t:SetShown(show)
		left = t
	end
	if not show then J.Hide(false) end
end

local TAB_FRAME = "Interface\\SpellBook\\SpellBook-SkillLineTab"   -- the side tabs' frame

-- One of our side tabs, drawn like the window's own.
local function SideTab(i, spec)
	local host = Host()
	local t
	if HasTemplate("CommunitiesFrameTabTemplate") then
		t = CreateFrame("CheckButton", "NLRiketTab" .. spec.key, host, "CommunitiesFrameTabTemplate")
	else
		t = CreateFrame("CheckButton", "NLRiketTab" .. spec.key, host)
		t:SetSize(32, 32)
		local bg = t:CreateTexture(nil, "BACKGROUND")
		bg:SetTexture(TAB_FRAME)
		bg:SetSize(64, 64)
		bg:SetPoint("TOPLEFT", -3, 11)
		t.frameTex = bg
		t:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		t:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
		local checked = t:GetCheckedTexture()
		if IsTable(checked) then checked:SetBlendMode("ADD") end
	end
	if IsTable(t.Icon) then t.Icon:SetTexture(spec.icon) else t:SetNormalTexture(spec.icon) end
	t.riket, t.tooltip = true, spec.label
	t:SetScript("OnClick", function()
		Sound("IG_CHARACTER_INFO_TAB")
		Safe("open " .. spec.label, J.TabClicked, i)
	end)
	t:SetScript("OnEnter", function(self) Tip(self, spec.label, { spec.tip }, nil, "ANCHOR_RIGHT") end)
	t:SetScript("OnLeave", HideTip)
	t:Hide()
	return t
end

-- Xnik's addons (the Nerdelandslaget suite, which comes with Riket): each of its modules, the
-- Dungeon Finder for now, gets a tab beside Riket's NL tab that opens the module's own window.
-- The suite offers its modules to other addons in Nerdelandslaget.modules; with the suite
-- missing or off, there are no such tabs. The Dungeon Finder's tab wears Riket's own icon in
-- the NL tab's style (the NL disc with Xnik's role icons on it) instead of the game's.
local SUITE_ICONS = { lfg = R.MEDIA .. "lfg128" }

-- The side tabs' frame has two little hinges on its left that tuck behind the guild window's
-- edge. Beside the NL tab they would stick out, so a suite tab draws its frame as the right
-- half of the frame texture twice: as it is, and mirrored for the left half. The button's
-- middle sits 19 of the texture's 64 from its left edge (the frame starts 3 left of the
-- 32-wide button), and the frame reaches 11 above the button's top.
local FRAME_MIDDLE = 19 / 64
function UI.FrameWithoutHinges(t)
	local old = t.frameTex
	if not old then
		for _, r in ipairs({ t:GetRegions() }) do
			if IsTable(r) and r ~= t.Icon and r ~= t.IconOverlay and type(r.GetDrawLayer) == "function"
				and r:GetDrawLayer() == "BORDER" then old = r break end
		end
	end
	if not IsTable(old) then return false end
	local file = old:GetTexture()
	local layer = old:GetDrawLayer()
	old:Hide()
	t.frameRight = t:CreateTexture(nil, type(layer) == "string" and layer or "BORDER")
	t.frameLeft = t:CreateTexture(nil, type(layer) == "string" and layer or "BORDER")
	for _, tx in ipairs({ t.frameRight, t.frameLeft }) do
		tx:SetTexture((type(file) == "string" or type(file) == "number") and file or TAB_FRAME)
		tx:SetSize(64 * (1 - FRAME_MIDDLE), 64)
	end
	t.frameRight:SetPoint("TOPLEFT", t, "TOP", 0, 11)
	t.frameRight:SetTexCoord(FRAME_MIDDLE, 1, 0, 1)
	t.frameLeft:SetPoint("TOPRIGHT", t, "TOP", 0, 11)
	t.frameLeft:SetTexCoord(1, FRAME_MIDDLE, 0, 1)   -- (left > right: mirrored)
	return true
end
function UI.SuiteModules()
	local suite = _G.Nerdelandslaget
	local list = {}
	if IsTable(suite) and IsTable(suite.modules) then
		for _, m in ipairs(suite.modules) do
			if IsTable(m) and type(m.key) == "string" and (type(m.toggle) == "function" or type(m.open) == "function") then
				list[#list + 1] = m
			end
		end
	end
	return list
end

function J.SuiteTabs()
	J.suite = J.suite or {}
	for _, m in ipairs(UI.SuiteModules()) do
		if not J.suite[m.key] then
			local label = type(m.title) == "string" and m.title or m.key
			local t = SideTab(0, { key = "Suite" .. m.key:gsub("%W", ""), label = label,
				icon = SUITE_ICONS[m.key] or type(m.icon) == "string" and m.icon or "Interface\\Icons\\INV_Misc_GroupLooking", tip = m.desc })
			t.suite = m
			Safe("draw the " .. label .. " tab's frame", UI.FrameWithoutHinges, t)
			t:SetScript("OnClick", function(self)
				self:SetChecked(false)   -- (it opens a window of its own; no page of Riket's to mark)
				Sound("IG_CHARACTER_INFO_TAB")
				Safe("open " .. label, function() if m.toggle then m.toggle() else m.open() end end)
			end)
			t:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(label, 1, 1, 1)
				if type(m.desc) == "string" then GameTooltip:AddLine(m.desc, 1, 0.82, 0, true) end
				if type(m.tooltip) == "function" then pcall(m.tooltip, GameTooltip) end
				GameTooltip:AddLine("Nerdelandslaget addon by Xnik, comes with Riket", 0.6, 0.6, 0.6, true)
				GameTooltip:Show()
			end)
			J.suite[#J.suite + 1] = t
			J.suite[m.key] = t
		end
	end
end

local STRATA_ABOVE = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG", DIALOG = "FULLSCREEN",
	FULLSCREEN = "FULLSCREEN_DIALOG", FULLSCREEN_DIALOG = "FULLSCREEN_DIALOG" }

-- The panel Riket's pages are built into: the guild window's size, its own background and
-- inset over the window's content, leaving the title bar, close button and portrait alone.
function J.Panel()
	local host = Host()
	local f = CreateFrame("Frame", "NLRiketFrame", host)
	f:SetAllPoints(host)
	-- one stratum above the window, so none of its own parts (its chat box has a high level of
	-- its own) shows through
	local strata = R.Plain(host:GetFrameStrata())
	f:SetFrameStrata(STRATA_ABOVE[strata] or "HIGH")
	f:SetFrameLevel((R.Plain(host:GetFrameLevel()) or 0) + 10)
	f.inJ = true
	local function Cover(l, t, r, b, h)
		local c = CreateFrame("Frame", nil, f)
		c:SetFrameLevel(R.Plain(f:GetFrameLevel()) or 0)
		c:SetPoint("TOPLEFT", l, t)
		if h then c:SetPoint("TOPRIGHT", r, t) c:SetHeight(h) else c:SetPoint("BOTTOMRIGHT", r, b) end
		c:EnableMouse(true)   -- the window's own controls under it stay out of reach
		local bg = c:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
		bg:SetHorizTile(true)
		bg:SetVertTile(true)
		return c
	end
	Cover(58, -21, -2, nil, 39)   -- the strip under the title bar, right of the portrait
	Cover(2, -60, -2, 2)          -- everything below it
	local inset
	if HasTemplate("InsetFrameTemplate") then
		inset = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
	else
		inset = CreateFrame("Frame", nil, f)
		local t = inset:CreateTexture(nil, "BACKGROUND")
		t:SetAllPoints()
		t:SetColorTexture(0, 0, 0, 0.45)
	end
	inset:SetPoint("TOPLEFT", 4, -60)
	inset:SetPoint("BOTTOMRIGHT", -6, 26)
	f.Inset = inset
	f:Hide()
	return f
end

function J.TabClicked(i)
	if frame and frame:IsShown() and R.db.tab == i then J.Hide(true) else J.Show(i) end
end

function J.Show(i)
	local host = Host()
	if not IsTable(host) or not J.ShowTabs() then return false end
	if not frame then Build(J.Panel()) end
	if not frame:IsShown() then
		J.restore = {}
		for _, t in ipairs(J.BlizzardTabs()) do
			if t:GetChecked() then
				J.restore[#J.restore + 1] = t
				t:SetChecked(false)
			end
		end
		frame:Show()
	end
	Select(i or R.db.tab or PAGE_MEMBERS)
	return true
end

-- restore: put back the window's own tab marks (Riket was closed from its own tab).
function J.Hide(restore)
	for _, t in ipairs(J.tabs or {}) do t:SetChecked(false) end
	if not frame or not frame:IsShown() then return end
	frame:Hide()
	Safe("place the promote button", ns.Promote.Update)
	if restore and J.restore then
		for _, t in ipairs(J.restore) do t:SetChecked(true) end
	end
	J.restore = nil
end

-- Opens the guild window (loading it the first time) on one of Riket's pages.
function J.Open(i)
	local host = Host()
	if not (IsTable(host) and host:IsShown()) then
		if ToggleGuildFrame then pcall(ToggleGuildFrame) end
		host = Host()
	end
	if IsTable(host) and not J.attached then J.Attach() end
	if not (IsTable(host) and host:IsShown()) then return false end
	J.PlaceTabs()
	return J.Show(i)
end

-- The "J opens Riket" special feature: the guild window, as it opens, shows Riket's page (the
-- last one used, Members at first) in place of Blizzard's guild chat. Only Riket's own tabs and
-- marks change, as when its tab is clicked; the key binding is the game's as before.
function J.OpenOnRiket()
	if not UI.Feature("jOpensRiket") or (frame and frame:IsShown()) then return end
	local host = Host()
	if IsTable(host) and host:IsShown() then J.Show(R.db.tab or PAGE_MEMBERS) end
end

function J.Close()
	local host = Host()
	if IsTable(host) and host:IsShown() and ToggleGuildFrame then pcall(ToggleGuildFrame) end
	J.Hide(true)
end

function J.Attach()
	local host = Host()
	if J.attached or not IsTable(host) or not R.db then return end
	J.attached = true
	J.tabs = {}
	for i, spec in ipairs(PAGES) do J.tabs[i] = SideTab(i, spec) end
	UI.tabs = J.tabs
	for _, t in ipairs(J.BlizzardTabs()) do
		if t.HookScript then t:HookScript("OnClick", function() Safe("close Riket", J.Hide, false) end) end
	end
	host:HookScript("OnHide", function()
		Safe("close Riket", J.Hide, true)
		Safe("merge the guild chat", CO.Update)
	end)
	host:HookScript("OnShow", function()
		Safe("place its tabs", J.PlaceTabs)
		Safe("merge the guild chat", CO.Update)
		C_Timer.After(0, function()   -- once the tabs have their places (and the window its mode)
			Safe("place its tabs", J.PlaceTabs)
			Safe("open on Riket", J.OpenOnRiket)
		end)
	end)
	for _, method in ipairs({ "SetDisplayMode", "SelectClub", "SelectStream" }) do
		if type(host[method]) == "function" then
			hooksecurefunc(host, method, function()
				if method == "SetDisplayMode" then Safe("close Riket", J.Hide, false) end
				Safe("place its tabs", J.PlaceTabs)
				Safe("merge the guild chat", CO.Update)
			end)
		end
	end
	Safe("merge the guild chat", CO.Attach, host)
	Safe("hang up the Christmas picture", UI.Xmas, host)
	J.PlaceTabs()
end

R.On("ADDON_LOADED", function(name)
	if name == "Blizzard_Communities" then Safe("add its tabs", J.Attach) end
end)

---------------------------------------------------------------------------
-- Christmas: Stian Blipp, GM, in a Santa hat, in the empty space under the window's list of
-- guild and communities, from 1 December to 6 January. The picture is media/jul.tga: every
-- frame of his GIF round in a gold ring, in rows (tools/jul_flipbook.ps1 -Round makes it),
-- played by moving the texture's corners. The frame is Riket's own, on top of the list. It reads where the list's last entry
-- ends and keeps below it: smaller where there is less room, hidden where there is too little.
---------------------------------------------------------------------------

-- The flipbook in media/jul.tga, as tools/jul_flipbook.ps1 printed it.
local XMAS = {
	file = "jul", sheetW = 2048, sheetH = 256, frameW = 256, frameH = 256, cols = 8, frames = 6, delay = 0.23,
	size = 150,       -- the picture's width in the window; its height follows the frame's
	margin = 12,      -- room kept to the list's last entry and to its bottom edge
	minScale = 0.6,   -- smaller than this it isn't shown
	every = 0.5,      -- how often it looks again at where the list ends
}
UI.XMAS = XMAS

-- 1 December to 6 January, by the player's own clock.
function UI.IsChristmas(t)
	local d = date("*t", t or time())
	return d.month == 12 or (d.month == 1 and d.day <= 6)
end

-- The corners of frame i (from 1) in the sheet.
function UI.XmasCoords(i)
	local col, row = (i - 1) % XMAS.cols, math.floor((i - 1) / XMAS.cols)
	local l, t = col * XMAS.frameW / XMAS.sheetW, row * XMAS.frameH / XMAS.sheetH
	return l, l + XMAS.frameW / XMAS.sheetW, t, t + XMAS.frameH / XMAS.sheetH
end

-- The picture's scale between top (where the list's last entry ends) and bottom (the list's
-- bottom edge), or nil when there isn't room.
function UI.XmasScale(top, bottom)
	if type(top) ~= "number" or type(bottom) ~= "number" then return nil end
	local h = XMAS.size * XMAS.frameH / XMAS.frameW
	local s = math.min(1, (top - bottom - 2 * XMAS.margin) / h)
	return s >= XMAS.minScale and s or nil
end

-- The lowest bottom edge among the shown frames in ... (no table: this runs twice a second).
local function LowestShown(lowest, ...)
	for i = 1, select("#", ...) do
		local f = select(i, ...)
		if IsTable(f) and R.Plain(f:IsShown()) == true then
			local b = R.Plain(f:GetBottom())
			if type(b) == "number" and (lowest == nil or b < lowest) then lowest = b end
		end
	end
	return lowest
end

-- Puts the picture in the room under the list's entries, or hides it. Only reads the list.
function UI.PlaceXmas(x)
	local list, art = x.list, x.art
	local box = list.ScrollBox
	local target = IsTable(box) and box.ScrollTarget
	local top = x.on and IsTable(target) and LowestShown(nil, target:GetChildren()) or nil
	local bottom = top and R.Plain(list:GetBottom())
	local s = UI.XmasScale(top, bottom)
	if not s then
		x.top = nil
		if art:IsShown() then art:Hide() end
		return
	end
	if top ~= x.top or bottom ~= x.bottom then
		x.top, x.bottom = top, bottom
		if not x.loaded then x.loaded = true art:SetTexture(R.MEDIA .. XMAS.file) end
		art:SetSize(XMAS.size * s, XMAS.size * XMAS.frameH / XMAS.frameW * s)
		art:ClearAllPoints()
		art:SetPoint("CENTER", list, "BOTTOM", 1, (top - bottom) / 2)
	end
	if not art:IsShown() then art:Show() end
end

-- The next frame of the GIF when its time has come; the place twice a second.
local function XmasUpdate(x, elapsed)
	if not x.on then return end
	elapsed = R.Plain(elapsed) or 0
	x.wait = x.wait - elapsed
	if x.wait <= 0 then
		x.wait = XMAS.every
		UI.PlaceXmas(x)
	end
	if XMAS.frames < 2 or not x.art:IsShown() then return end
	x.t = (x.t + elapsed) % (XMAS.frames * XMAS.delay)
	local i = math.floor(x.t / XMAS.delay) + 1
	if i ~= x.frame then
		x.frame = i
		x.art:SetTexCoord(UI.XmasCoords(i))
	end
end

-- Each time the window opens: Christmas or not, by today's date.
local function XmasShown(x)
	x.on = UI.IsChristmas()
	x.wait, x.top = 0, nil
	if not x.on then x.art:Hide() end
end

function UI.Xmas(host)
	local list = IsTable(host) and host.CommunitiesList
	if UI.xmas or not IsTable(list) then return end
	local x = CreateFrame("Frame", "NLRiketXmas", list)
	x:SetAllPoints(list)
	x:SetFrameLevel((R.Plain(list:GetFrameLevel()) or 0) + 10)
	x.list, x.t, x.frame = list, 0, 1
	x.art = x:CreateTexture(nil, "ARTWORK")
	x.art:SetTexCoord(UI.XmasCoords(1))
	x.art:Hide()
	x:SetScript("OnShow", XmasShown)
	x:SetScript("OnUpdate", XmasUpdate)
	UI.xmas = x
	XmasShown(x)
end

---------------------------------------------------------------------------
-- The guild chat in the guild window, merged. While the window shows the guild's own chat,
-- Riket draws one chat in its place: the guild's lines as the game holds them, and the other
-- nerd guilds' lines in time order, as they come. The window's own box below still writes to /g.
---------------------------------------------------------------------------

local function ClassOf(name) return M.ClassOf(name) end

-- The chat's own time stamp for time t, when the player has them on.
local function Stamp(t)
	if CHAT_TIMESTAMP_FORMAT and BetterDate and t then
		local ok, s = pcall(BetterDate, CHAT_TIMESTAMP_FORMAT, math.floor(t))
		if ok and type(s) == "string" then return s end
	end
	return ""
end

-- The guild in front of a line, ours too (1.12.3): "[Guild] ".
local function Tag(guild)
	return guild and ("|cffffd100[" .. Chat.Short(guild) .. "]|r ") or ""
end

-- "[Guild] [Name]: text", every guild's ours too, with the chat's own time stamps when the
-- player has them on. raw: text from the game itself (its guild chat history), shown as the
-- game gives it: on Forever that is a protected code the game draws as the message. Text from
-- other players' addons is always made safe first.
function CO.Text(guild, name, text, class, t, raw)
	local who = "|Hplayer:" .. name .. "|h[" .. (class and R.ClassName(name, class) or name) .. "]|h"
	return Stamp(t) .. Tag(guild) .. who .. ": " .. (raw and tostring(text) or Chat.SafeText(text))
end

-- The class of a sender whose GUID is secret (as WoW: Forever hands it in a battleground), as
-- a plain class file, if the game lets us get there: GetPlayerInfoByGUID takes the secret and
-- gives the class, and that class's colour is found in RAID_CLASS_COLORS, whose key we then
-- know. Nil when any step is refused.
local function FindClass(guid)
	local _, class = GetPlayerInfoByGUID(guid)
	local color = RAID_CLASS_COLORS[class]
	if not color and C_ClassColor and C_ClassColor.GetClassColor then color = C_ClassColor.GetClassColor(class) end
	if type(color) ~= "table" then return nil end
	for k, v in pairs(RAID_CLASS_COLORS) do
		if v == color or (v.r == color.r and v.g == color.g and v.b == color.b) then return k end
	end
end
local function SecretClass(guid)
	if type(GetPlayerInfoByGUID) ~= "function" or type(RAID_CLASS_COLORS) ~= "table" then return nil end
	local ok, file = pcall(FindClass, guid)
	if ok and type(file) == "string" then return file end
	return nil
end

-- A secret line put together: only .. (which a secret allows), never a test of its truth.
local function JoinSecret(head, sender, name, color, text)
	if color then name = "|c" .. color .. name .. "|r" end
	return head .. "|Hplayer:" .. sender .. "|h[" .. name .. "]|h: " .. text
end

-- One of our guild's lines the game handed as secrets (Chat.secret), as the others look: our
-- guild, the sender as the game gave it (Ambiguate, the game's, drops a realm if it can), in
-- class colour when SecretClass gets there, and the text as it is. What is learnt of the
-- sender is kept with the line (plain flags say so: a secret is never compared). If even
-- joining is refused, the text alone.
function CO.SecretText(e)
	if not e.known then
		e.known = true
		e.cf = SecretClass(e.g) or false
		e.name = e.a
		if type(Ambiguate) == "function" then
			local ok, n = pcall(Ambiguate, e.a, "guild")
			if ok and (R.IsSecret(n) or type(n) == "string") then e.name = n end
		end
	end
	local ok, line = pcall(JoinSecret, Stamp(e.t) .. Tag(R.MyGuild()), e.a, e.name, e.cf and R.ClassColor(e.cf), e.x)
	if ok then return line end
	return e.x
end

-- One of the game's guild chat messages as a line, or nil (deleted, or a secret in an encounter).
function CO.FromClub(m)
	if type(m) ~= "table" or m.destroyed then return nil end
	local content, author = m.content, m.author
	if R.IsSecret(content) or type(content) ~= "string" or type(author) ~= "table" then return nil end
	local name = R.Name(R.Plain(author.name))
	if not name then return nil end
	local epoch = type(m.messageId) == "table" and R.Plain(m.messageId.epoch)
	return { t = type(epoch) == "number" and epoch / 1e6 or time(), guild = R.MyGuild(), name = name, text = content,
		class = author.classID and R.ClassFile(author.classID) or ClassOf(name), raw = true }
end

-- The guild's chat as the game holds it, oldest first (its latest stretch of history).
local function ClubLines(clubId, streamId)
	if not (C_Club and C_Club.GetMessageRanges and C_Club.GetMessagesInRange) then return nil end
	local ranges = C_Club.GetMessageRanges(clubId, streamId)
	if type(ranges) ~= "table" then return nil end
	local out, last = {}, ranges[#ranges]
	if not last then return out end
	for _, m in ipairs(C_Club.GetMessagesInRange(clubId, streamId, last.oldestMessageId, last.newestMessageId) or {}) do
		local line = CO.FromClub(m)
		if line then out[#out + 1] = line end
	end
	return out
end

function CO.Attach(host)
	local chat = host.Chat
	local mf = IsTable(chat) and chat.MessageFrame
	if not IsTable(mf) then return end
	local bar = (IsTable(chat.ScrollBar) and chat.ScrollBar) or (IsTable(mf.ScrollBar) and mf.ScrollBar) or nil
	local box = CreateFrame("Frame", nil, chat)
	box:SetFrameLevel((R.Plain(mf:GetFrameLevel()) or 0) + 20)
	box:SetPoint("TOPLEFT", mf, "TOPLEFT")
	box:SetPoint("BOTTOMRIGHT", bar or mf, "BOTTOMRIGHT")
	box:EnableMouse(true)   -- the hidden chat under it gets no clicks
	local smf = CreateFrame("ScrollingMessageFrame", nil, box)
	smf:SetPoint("TOPLEFT", mf, "TOPLEFT")
	smf:SetPoint("BOTTOMRIGHT", mf, "BOTTOMRIGHT")
	smf:SetFontObject((mf.GetFontObject and mf:GetFontObject()) or ChatFontNormal or GameFontHighlight)
	smf:SetJustifyH("LEFT")
	smf:SetFading(false)
	smf:SetMaxLines(500)
	smf:SetHyperlinksEnabled(true)
	if smf.SetIndentedWordWrap then smf:SetIndentedWordWrap(true) end
	smf:EnableMouseWheel(true)
	smf:SetScript("OnMouseWheel", function(self, delta)
		if delta > 0 then self:ScrollUp() else self:ScrollDown() end
	end)
	smf:SetScript("OnHyperlinkClick", function(self, link, text, button) CO.LinkClicked(self, link, text, button) end)
	-- Blizzard's thin scroll bar, centred in the window's own bar's place (a wider one spills
	-- over the member list next to it)
	if bar and HasTemplate("MinimalScrollBar") and ScrollUtil and ScrollUtil.InitScrollingMessageFrameWithScrollBar then
		local ours = CreateFrame("EventFrame", nil, box, "MinimalScrollBar")
		ours:SetPoint("TOP", bar, "TOP", 0, -4)
		ours:SetPoint("BOTTOM", bar, "BOTTOM", 0, 4)
		if not pcall(ScrollUtil.InitScrollingMessageFrameWithScrollBar, smf, ours) then ours:Hide() end
		CO.ourBar = ours
	end
	box:Hide()
	CO.box, CO.smf, CO.mf, CO.bar, CO.chat = box, smf, mf, bar, chat
	chat:HookScript("OnShow", function() Safe("merge the guild chat", CO.Update) end)
	chat:HookScript("OnHide", function() Safe("merge the guild chat", CO.Update) end)
end

-- On while the window shows the guild's own chat and Riket runs; the window's chat comes back
-- the moment it isn't.
-- A link clicked in the merged chat. The game's windows that some links open (professions,
-- achievements, the journal, collections) load the first time they are needed, and one loaded
-- from an addon's click stays spoiled for the session: the profession window comes up blank.
-- So Riket opens only links that need no such window, and never a profession's.
local SAFE_LINKS = { item = true, spell = true, enchant = true, quest = true, player = true, BNplayer = true,
	currency = true, keystone = true, battlepet = true, battlePetAbil = true, unit = true, instancelock = true }
function CO.LinkClicked(smf, link, text, button)
	-- A name in one of our guild's lines from a battleground is a secret: it can't be read here.
	if R.IsSecret(link) or R.IsSecret(text) then
		R.Print("click that name in your normal chat window: the game hides it from addons in a battleground.")
		return
	end
	local kind = type(link) == "string" and link:match("^([^:]+)")
	if SAFE_LINKS[kind] then
		if SetItemRef then pcall(SetItemRef, link, text, button, smf) end
		return
	end
	if IsModifiedClick and IsModifiedClick("CHATLINK") then InsertChat(text) return end
	if kind == "trade" then
		local line = tonumber(link:match(":(%d+)$"))
		R.db.profFilter = line and P.Canonical(line) or 0
		UI.Open(PAGE_PROFS)
		if pages[PAGE_PROFS] and pages[PAGE_PROFS].ShowList then pages[PAGE_PROFS]:ShowList() end
		R.Print("profession links don't open in WoW: Forever. Click a player here to see their recipes.")
		return
	end
	R.Print("click that link in your normal chat window. Opening it from here could break the game's own window.")
end

function CO.Update()
	if not CO.box then return end
	local host = Host()
	local visible = CO.chat.IsVisible and CO.chat:IsVisible()
	local on = R.ready and R.MyGuild() ~= nil and IsTable(host) and host:IsShown() and visible and J.GuildStreamSelected()
	if on then
		if not CO.box:IsShown() then
			CO.box:Show()
			CO.mf:SetAlpha(0)
			if CO.bar then CO.bar:SetAlpha(0) end
			CO.Fill()
		end
	elseif CO.box:IsShown() then
		CO.box:Hide()
		CO.mf:SetAlpha(1)
		if CO.bar then CO.bar:SetAlpha(1) end
	end
end

function CO.Fill()
	local smf = CO.smf
	smf:Clear()
	local clubId, streamId = J.Selection()
	local own = (clubId and streamId) and Safe("read the guild chat", ClubLines, clubId, streamId) or nil
	CO.clubMode = own ~= nil
	local lines = {}
	local since = R.bgSince   -- (in a battleground: our own lines since we went in from the log)
	for i, l in ipairs(own or {}) do
		if not (since and l.t >= since) then
			l.i = i
			lines[#lines + 1] = l
		end
	end
	for _, e in ipairs(R.db.chatLog) do
		-- the other guilds; our own too when the game's history isn't there, or isn't kept up
		if e.o or not CO.clubMode or (since and e.t >= since) then
			lines[#lines + 1] = { t = e.t, guild = e.g, name = e.a, text = e.x, class = ClassOf(e.a), raw = e.p, i = #lines + 1 }
		end
	end
	if since then   -- (and those the game handed as secrets in there)
		for _, e in ipairs(Chat.secret) do
			if e.t >= since then lines[#lines + 1] = { t = e.t, secret = e, i = #lines + 1 } end
		end
	end
	table.sort(lines, function(a, b)
		if a.t ~= b.t then return a.t < b.t end
		return a.i < b.i
	end)
	local r, g, b = Chat.Color()
	for k = math.max(1, #lines - 499), #lines do
		local l = lines[k]
		if l.secret then smf:AddMessage(CO.SecretText(l.secret), r, g, b)   -- (a secret is never tested, so not in and/or)
		else smf:AddMessage(CO.Text(l.guild, l.name, l.text, l.class, l.t, l.raw), r, g, b) end
	end
end

-- A line from Riket's chat log as it comes: the other guilds' (our own come from the game's
-- message event below, unless the game's history isn't there, or we are in a battleground,
-- where the game doesn't keep it up: there our own come from the guild chat, through the log).
function CO.Add(e)
	if not (CO.box and CO.box:IsShown()) then return end
	if not e.o and CO.clubMode and not R.bgSince then return end
	local r, g, b = Chat.Color()
	CO.smf:AddMessage(CO.Text(e.g, e.a, e.x, ClassOf(e.a), e.t, e.p), r, g, b)
end

-- A secret line of our guild as it comes, in a battleground (where it is our only source).
function CO.AddSecret(e)
	if not (CO.box and CO.box:IsShown() and R.bgSince) then return end
	local r, g, b = Chat.Color()
	CO.smf:AddMessage(CO.SecretText(e), r, g, b)
end

R.On("CLUB_MESSAGE_ADDED", function(clubId, streamId, messageId)
	if not (CO.box and CO.box:IsShown() and CO.clubMode) or R.bgSince then return end
	local c, s = J.Selection()
	if clubId ~= c or streamId ~= s then return end
	local ok, m = pcall(C_Club.GetMessageInfo, clubId, streamId, messageId)
	local line = ok and CO.FromClub(m)
	if line then
		local r, g, b = Chat.Color()
		CO.smf:AddMessage(CO.Text(line.guild, line.name, line.text, line.class, line.t, true), r, g, b)
	end
end)

R.On("CLUB_MESSAGE_HISTORY_RECEIVED", function(clubId, streamId)
	if not (CO.box and CO.box:IsShown()) then return end
	local c, s = J.Selection()
	if clubId == c and streamId == s then Safe("merge the guild chat", CO.Fill) end
end)

---------------------------------------------------------------------------
-- Opening Riket, and keeping it current
---------------------------------------------------------------------------

function UI.Open(i)
	if not R.db then return end
	if not R.MyGuild() then
		R.Print("Riket is for the guilds with \"nerd\" or \"nørd\" in their name.")
		return
	end
	if not Safe("open Riket", J.Open, i) then
		R.Print("couldn't open Riket in the guild window (J). /riket check tells what it sees.")
	end
end

function UI.Toggle()
	if frame and frame:IsShown() then J.Close() else UI.Open() end
end

local REDRAWN = { members = true, profs = true, peer = true, ready = true, guild = true, discord = true, me = true,
	gold = true, gear = true, verify = true, newer = true }
R.OnChange(function(what, e)
	if what == "guild" or what == "ready" or what == "discord" then
		Safe("place its tabs", J.PlaceTabs)
		Safe("merge the guild chat", CO.Update)
	end
	if what == "needsDiscord" then UI.AskDiscord() end
	if what == "chat" and e then Safe("merge the guild chat", CO.Add, e) end
	if what == "secretChat" and e then Safe("merge the guild chat", CO.AddSecret, e) end
	if what == "bg" and CO.box and CO.box:IsShown() then Safe("merge the guild chat", CO.Fill) end   -- (in or out: the other source)
	if not frame or not frame:IsShown() then return end
	if REDRAWN[what] then UI.Soon(what) end
end)

---------------------------------------------------------------------------
-- The Discord name: asked for at login when it isn't set, set in the Discord tab
---------------------------------------------------------------------------

if type(StaticPopupDialogs) == "table" then
	StaticPopupDialogs.NLRIKET_DISCORD = {
		text = TITLE .. "\n\nRiket needs your Discord name before it starts. Set it in the Discord tab of the guild window (J).",
		button1 = "Open the Discord tab",
		button2 = LATER or "Later",
		OnAccept = function() UI.Open(PAGE_DISCORD) end,
		timeout = 0,
		whileDead = true,
		hideOnEscape = true,
		preferredIndex = 3,
	}
end

function UI.SaveDiscord(text)
	local was = R.Discord()
	if not R.SetDiscord(text) then return false end
	if was then R.Print("Discord name changed to " .. R.Discord() .. ".")
	else R.Print("Discord name set to " .. R.Discord() .. ". Riket is starting.") end
	UI.Refresh()
	return true
end

-- At login when the Discord name isn't set: once per session.
function UI.AskDiscord()
	if UI.askedDiscord or not R.MyGuild() then return end
	UI.askedDiscord = true
	if StaticPopup_Show and type(StaticPopupDialogs) == "table" and StaticPopupDialogs.NLRIKET_DISCORD then
		StaticPopup_Show("NLRIKET_DISCORD")
	end
	R.Print("set your Discord name in the Discord tab of the guild window (J) to start Riket.")
end

---------------------------------------------------------------------------
-- Minimap button, the standard round kind: left-click opens, drag slides it round the rim,
-- right-click for a menu. The game's addon list on the minimap gets an entry too.
---------------------------------------------------------------------------

local function MapTip(owner, canDrag)
	local hints = { "Click to open", "Right-click for a menu" }
	if canDrag then hints[#hints + 1] = "Drag to move" end
	GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
	GameTooltip:SetText(TITLE, 1, 1, 1)
	for _, l in ipairs(GuildLines()) do GameTooltip:AddLine(l, 1, 0.82, 0) end
	for _, l in ipairs(hints) do GameTooltip:AddLine(l, 0.1, 1, 0.1) end
	GameTooltip:AddLine(CREDIT, 0.5, 0.5, 0.5)
	GameTooltip:Show()
end
UI.MapTip = MapTip

local function MapMenu(owner)
	Menu(owner, function(root)
		root:CreateTitle(TITLE)
		root:CreateButton("Members", function() UI.Open(1) end)
		root:CreateButton("Professions", function() UI.Open(2) end)
		root:CreateButton("Discord", function() UI.Open(3) end)
		root:CreateButton("Hide the minimap button", function()
			R.db.mapButton = false
			UI.MapButton()
			R.Print("Minimap button hidden. /riket button brings it back.")
		end)
	end)
end

local mb
local function PlaceButton()
	local mm = _G.Minimap
	local a = math.rad(R.db.mapAngle or 200)
	local w = R.Plain(mm:GetWidth()) or 140
	local r = w / 2 + 5
	mb:ClearAllPoints()
	mb:SetPoint("CENTER", mm, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function UI.MapButton()
	local mm = _G.Minimap
	if type(mm) ~= "table" then return end
	if not mb then
		mb = CreateFrame("Button", "NLRiketMapButton", mm)
		mb:SetSize(31, 31)
		mb:SetFrameStrata("MEDIUM")
		mb:SetFrameLevel(8)
		mb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		mb:RegisterForDrag("LeftButton")
		mb:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
		local bg = mb:CreateTexture(nil, "BACKGROUND")
		bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
		bg:SetSize(24, 24)
		bg:SetPoint("CENTER")
		local icon = mb:CreateTexture(nil, "ARTWORK")
		icon:SetTexture(R.MEDIA .. "round64")
		icon:SetSize(20, 20)
		icon:SetPoint("CENTER")
		local ring = mb:CreateTexture(nil, "OVERLAY")
		ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
		ring:SetSize(50, 50)
		ring:SetPoint("TOPLEFT")
		mb:SetScript("OnClick", function(self, button)
			if button == "RightButton" then MapMenu(self) else UI.Toggle() end
		end)
		mb:SetScript("OnDragStart", function(self)
			self:SetScript("OnUpdate", function()
				local mx, my = mm:GetCenter()
				mx, my = R.Plain(mx), R.Plain(my)
				if not (mx and my) then return end
				local s = R.Plain(mm:GetEffectiveScale()) or 1
				local cx, cy = GetCursorPosition()
				R.db.mapAngle = math.floor(math.deg(math.atan2(cy / s - my, cx / s - mx)) + 0.5) % 360
				PlaceButton()
			end)
		end)
		mb:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
		mb:SetScript("OnEnter", function(self) MapTip(self, true) end)
		mb:SetScript("OnLeave", HideTip)
	end
	mb:SetShown(R.db.mapButton)
	PlaceButton()
end

-- The addon list under the minimap (named in the .toc).
function NLRiket_OnAddonCompartmentClick()
	UI.Toggle()
end
function NLRiket_OnAddonCompartmentEnter(_, owner)
	if IsTable(owner) then MapTip(owner, false) end
end
function NLRiket_OnAddonCompartmentLeave()
	HideTip()
end

R.On("PLAYER_LOGIN", function()
	if R.db then UI.MapButton() end
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_Communities")
	if loaded then Safe("add its tabs", J.Attach) end
end)


---------------------------------------------------------------------------
-- /riket
---------------------------------------------------------------------------

-- What Riket sees of the guild window, for when something there doesn't show.
local function Check()
	local host = Host()
	R.Print(("guild window %s, Riket attached %s, open %s"):format(IsTable(host) and "loaded" or "not loaded yet",
		tostring(J.attached == true), tostring(IsTable(host) and host:IsShown())))
	if IsTable(host) then
		local names = {}
		for _, t in ipairs(J.BlizzardTabs()) do
			names[#names + 1] = (J.keys[t] or "?") .. (t:IsShown() and "" or " (hidden)")
		end
		R.Print("its tabs: " .. (#names > 0 and table.concat(names, ", ") or "none found"))
		local lowest = J.LowestTab()
		R.Print(("Riket's tabs under %s, shown %s; size %s x %s, small mode %s, guild chosen %s"):format(
			tostring(lowest and J.keys[lowest]), tostring(J.tabs and J.tabs[1] and J.tabs[1]:IsShown()),
			tostring(R.Plain(host:GetWidth())), tostring(R.Plain(host:GetHeight())), tostring(J.Minimized()), tostring(J.GuildSelected(true))))
		R.Print(("guild chat merged %s (the game's history %s), guild chat chosen %s"):format(
			tostring(CO.box ~= nil and CO.box:IsShown()), tostring(CO.clubMode == true), tostring(J.GuildStreamSelected())))
	end
	R.Print(("guild %s, Discord %s, Riket %s"):format(tostring(R.MyGuild()), tostring(R.Discord()), R.ready and "on" or "off"))
	if J.lastError then R.Print("last error: " .. J.lastError) end
end
UI.Check = Check

SLASH_NLRIKET1, SLASH_NLRIKET2 = "/riket", "/nll"
SlashCmdList.NLRIKET = function(msg)
	local cmd = strtrim(msg or ""):lower()
	if cmd == "" then UI.Toggle()
	elseif cmd == "members" or cmd == "medlemmer" then UI.Open(PAGE_MEMBERS)
	elseif cmd == "professions" or cmd == "prof" or cmd == "yrker" then UI.Open(PAGE_PROFS)
	elseif cmd == "discord" or cmd == "note" then UI.Open(PAGE_DISCORD)
	elseif cmd == "check" then Check()
	elseif cmd == "button" then
		R.db.mapButton = not R.db.mapButton
		UI.MapButton()
	elseif cmd == "gold off" or cmd == "gold on" then
		R.db.shareGold = cmd == "gold on"
		R.SendGold()
		R.Print(R.db.shareGold and "you share your gold in the war chest again" or "you no longer share your gold: the others forget it")
	elseif cmd == "debug" then
		R.db.debug = not R.db.debug
		R.Print("debug " .. (R.db.debug and "on" or "off"))
	elseif cmd == "status" then
		R.Print(("guild %s, Discord %s, channel %s, relay for my guild: %s"):format(tostring(R.MyGuild()), tostring(R.Discord()),
			tostring(R.ChannelID()), tostring(R.MyGuild() and R.Relay(R.MyGuild()))))
		for name, p in pairs(R.peers) do
			R.Print(("  %s <%s> %s, heard %s ago"):format(name, p.guild, p.version or "?", R.Ago(p.t)))
		end
		local mine = {}
		for id, rec in pairs(R.char.recipes) do
			local ids = P.Decode(rec)
			mine[#mine + 1] = P.Name(id) .. " " .. (ids and #ids or 0)
		end
		R.Print("my recipes read: " .. (#mine > 0 and table.concat(mine, ", ") or "none yet (open a profession window)"))
	else
		R.Print("/riket  opens Riket in the guild window (J)   ·   /riket members | professions | discord | check | button | gold on|off | status | debug")
		R.Print(GREY .. TITLE .. " v" .. tostring(R.VERSION) .. "   ·   " .. CREDIT .. "|r")
	end
end
