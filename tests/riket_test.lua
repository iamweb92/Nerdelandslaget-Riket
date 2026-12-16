-- Offline test for Nerdelandslaget: Riket. Simulates several WoW clients (each its own globals)
-- in different "nerd" guilds on one shared channel, with a fake clock and a fake guild window
-- (J), and checks the guild chat bridge, the online lists, the professions board, the Discord
-- name and Riket in the guild window: its tabs, its pages and the merged guild chat.
-- Usage: luajit riket_test.lua <addon folder>
local DIR = assert(arg[1], "addon folder")
local FILES = { "Core.lua", "Chat.lua", "Members.lua", "Promote.lua", "Professions.lua", "Verify.lua", "UI.lua" }

local now = 1795000000
local timers = {}

-- Garbage and time, by whoever spent them: each client's event handlers and timers are charged
-- with what they allocate (the clients share one Lua, so collectgarbage alone can't tell them
-- apart). Meter.on while measuring, with the garbage collector stopped.
local Meter = { on = false, last = 0, clock = 0, kb = {}, cpu = {} }
function Meter.Charge(who)   -- who runs from now on; returns who ran until now
	if Meter.on then
		local n, c = collectgarbage("count"), os.clock()
		local was = Meter.cur or "harness"
		Meter.kb[was] = (Meter.kb[was] or 0) + (n - Meter.last)
		Meter.cpu[was] = (Meter.cpu[was] or 0) + (c - Meter.clock)
		Meter.last, Meter.clock = n, c
	end
	local prev = Meter.cur
	Meter.cur = who
	return prev
end

local function Schedule(t, fn, every, owner) timers[#timers + 1] = { at = t, fn = fn, every = every, owner = owner } end
local function Advance(seconds)
	local stop = now + seconds
	while true do
		table.sort(timers, function(a, b) return a.at < b.at end)
		local t = timers[1]
		if not t or t.at > stop then break end
		table.remove(timers, 1)
		now = t.at
		local prev = Meter.Charge(t.owner)
		t.fn()
		Meter.Charge(prev)
		if t.every then Schedule(now + t.every, t.fn, t.every, t.owner) end
	end
	now = stop
end


-- A frame stand-in: every method exists; Get* answer a harmless value. The methods are made
-- once (one made at every call would be garbage the game never makes, and the garbage test
-- below would count it).
local Stub
local STUB = {
	SetScript = function(self, kind, fn) self.scripts[kind] = fn end,
	GetScript = function(self, kind) return self.scripts[kind] end,
	HookScript = function(self, kind, fn)
		local old = self.scripts[kind]
		self.scripts[kind] = old and function(...) old(...) fn(...) end or fn
	end,
	RegisterEvent = function(self, e) self.events[e] = true end,
	IsShown = function(self) return self.shown ~= false end,
	IsVisible = function(self) return self.shown ~= false end,
	Show = function(self) self.shown = true if self.scripts.OnShow then self.scripts.OnShow(self) end end,
	Hide = function(self) self.shown = false if self.scripts.OnHide then self.scripts.OnHide(self) end end,
	SetShown = function(self, v) self.shown = v and true or false end,
	GetText = function(self) return self.text or "" end,
	SetText = function(self, v) self.text = v end,
	AddMessage = function(self, line, ...)
		local l = rawget(self, "lines") or {} rawset(self, "lines", l) table.insert(l, line)
		local m = rawget(self, "meta") or {} rawset(self, "meta", m) table.insert(m, { line, ... })
	end,
	ContainsMessageGroup = function(self, group)   -- the game's: pairs, as the list can have holes
		for _, t in pairs(rawget(self, "messageTypeList") or {}) do if t == group then return true end end
		return false
	end,
	Clear = function(self) rawset(self, "lines", {}) end,
	SetAlpha = function(self, a) self.alpha = a end,
	SetFrameStrata = function(self, v) self.strata = v end,
	SetPoint = function(self, ...) local p = rawget(self, "points") or {} rawset(self, "points", p) p[#p + 1] = { ... } end,
	ClearAllPoints = function(self) rawset(self, "points", {}) end,
	SetEnabled = function(self, v) self.enabled = v and true or false end,
	GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end,
	GetMinMaxValues = function() return 0, 0 end,
	GetHeight = function() return 400 end,
	GetWidth = function() return 700 end,
	GetCenter = function() return 100, 100 end,
	GetChecked = function(self) return self.checked == true end,
	SetAttribute = function(self, a, v) local t = rawget(self, "attrs") or {} rawset(self, "attrs", t) t[a] = v end,
	GetAttribute = function(self, a) return (rawget(self, "attrs") or {})[a] end,
	SetChecked = function(self, v) self.checked = v and true or false end,
	SetNormalTexture = function(self, v) self.normalTexture = v end,
	CreateTexture = function(self, n, layer)
		local tx = Stub(n) tx.layer = layer
		local l = rawget(self, "textures") or {} rawset(self, "textures", l) l[#l + 1] = tx
		return tx
	end,
	SetTexture = function(self, v) self.file = v end,
	GetTexture = function(self) return self.file end,
	SetTexCoord = function(self, ...) self.coords = { ... } end,
	SetSize = function(self, w, h) self.size = { w, h } end,
	GetDrawLayer = function(self) return self.layer end,
	HasFocus = function() return false end,
	GetTop = function() return nil end,
	GetBottom = function() return nil end,
}
local function Zero() return 0 end
local function Nothing() end
local function NewStub() return Stub() end
local STUB_META = { __index = function(t, k)
	local m = STUB[k]
	if m then return m end
	if type(k) == "string" and k:match("^Get") then return Zero end
	if type(k) == "string" and k:match("^Create") then return NewStub end
	if type(k) == "string" and k:match("^%u") then return Nothing end
	return nil
end }
Stub = function(name)
	return setmetatable({ scripts = {}, events = {}, name = name }, STUB_META)
end

-- A secret value as strict as the game's: it can be joined with .. (the result is a secret too)
-- and shown in a widget, nothing else. Reading, comparing or measuring it raises an error.
local Secrets = { META = {} }   -- (one local: the main chunk is near its 200)
function Secrets.Secret(v) return setmetatable({ secret = v }, Secrets.META) end
function Secrets.IsSecret(v) return getmetatable(v) == Secrets.META end
function Secrets.Unsecret(v) if Secrets.IsSecret(v) then return rawget(v, "secret") end return v end
Secrets.META.__concat = function(a, b)
	assert(type(a) == "string" or type(a) == "number" or Secrets.IsSecret(a), "secret joined with a " .. type(a))
	assert(type(b) == "string" or type(b) == "number" or Secrets.IsSecret(b), "secret joined with a " .. type(b))
	return Secrets.Secret(Secrets.Unsecret(a) .. Secrets.Unsecret(b))
end
Secrets.META.__index = function() error("a secret value was read", 2) end
Secrets.META.__newindex = Secrets.META.__index
Secrets.META.__len = Secrets.META.__index
Secrets.META.__lt = Secrets.META.__index
Secrets.META.__le = Secrets.META.__index
Secrets.META.__eq = Secrets.META.__index
Secrets.META.__call = Secrets.META.__index

local clients, byName = {}, {}
-- recipe names, as the game's spell data has them
local RECIPE_NAMES = {}
for k = 0, 49 do RECIPE_NAMES[2660 + k * 7] = ((k % 2 == 0) and "Copper " or "Bronze ") .. ("Thing %02d"):format(k) end
-- items: [id] = { name, quality, item level, equip location }
local ITEMS = {
	[100] = { "Epic Helm", 4, 66, "INVTYPE_HEAD" },
	[101] = { "Blue Ring", 3, 60, "INVTYPE_FINGER" },
	[102] = { "Epic Greatsword", 4, 70, "INVTYPE_2HWEAPON" },
	[103] = { "Blue Bow", 3, 60, "INVTYPE_RANGED" },
	[104] = { "Grey Shirt", 0, 1, "INVTYPE_BODY" },
	[105] = { "White Belt", 1, 20, "INVTYPE_WAIST" },
	[106] = { "Legendary Sword", 5, 80, "INVTYPE_WEAPONMAINHAND" },
	[107] = { "Green Boots", 2, 40, "INVTYPE_FEET" },
	[108] = { "Epic Chest", 4, 130, "INVTYPE_CHEST" },
	[109] = { "Blue Gloves", 3, 60, "INVTYPE_HAND" },
}
local GUILD_CLUB, GUILD_STREAM, OFFICER_STREAM, OTHER_CLUB = "club-guild", "stream-guild", "stream-officer", "club-friends"

local function Client(name, guild, opts)
	opts = opts or {}
	local env = setmetatable({}, { __index = _G })
	local c = { name = name, guild = guild, env = env, frames = {}, sent = {}, chat = {}, clubMessages = {}, opts = opts }
	env._G = env
	env.time = function() return now end
	env.GetTime = function() return now end
	env.date = function(fmt, t) return os.date(fmt, t or now) end
	env.GetMoney = function() return c.money or opts.money or 0 end
	c.prints = {}
	env.print = function(...) c.printed = (c.printed or 0) + 1 c.prints[#c.prints + 1] = table.concat({ ... }, " ") end
	env.C_Timer = {
		After = function(s, fn) Schedule(now + s, fn, nil, c) end,
		NewTicker = function(s, fn) Schedule(now + s, fn, s, c) end,
	}
	local KNOWN = { UIPanelButtonTemplate = true, UICheckButtonTemplate = true, InputBoxTemplate = true,
		WowStyle1DropdownTemplate = true, WowScrollBoxList = true, MinimalScrollBar = true, WowTrimScrollBar = true,
		InsetFrameTemplate = true, CommunitiesFrameTabTemplate = true, BackdropTemplate = true, SecureActionButtonTemplate = true }
	env.C_XMLUtil = { GetTemplateInfo = function(t)
		if opts.noTemplates then return nil end
		if KNOWN[t] then return { type = "Frame" } end
	end }
	c.menus = {}
	local function Root()
		local r = { items = {} }
		function r:CreateRadio(text, is, set, data) self.items[#self.items + 1] = { text = text, is = is, set = set, data = data } return Stub() end
		function r:CreateButton(text, fn) self.items[#self.items + 1] = { text = text, fn = fn } return Stub() end
		function r:CreateTitle(text) self.items[#self.items + 1] = { title = text } return Stub() end
		return r
	end
	c.Root = Root
	env.CreateFrame = function(kind, fname, parent, template)
		for t in (template or ""):gmatch("[^,%s]+") do
			if not env.C_XMLUtil.GetTemplateInfo(t) then error("Couldn't find inherited node " .. t) end
		end
		local f = Stub(fname)
		f.kind, f.template, f.parent = kind, template, parent
		if template == "CommunitiesFrameTabTemplate" then   -- as the game's: the frame (BORDER), the icon
			local border = Stub() border.layer, border.file = "BORDER", "Interface\\SpellBook\\SpellBook-SkillLineTab"
			f.Icon = Stub() f.Icon.layer = "ARTWORK"
			f.templateFrame = border
			f.GetRegions = function() return f.Icon, border end
		elseif template == "WowScrollBoxList" then
			f.rows = {}
			f.SetDataProvider = function(self, dp)
				self.dp = dp
				c.dataProviders = (c.dataProviders or 0) + 1
				for i, item in ipairs(dp.items) do
					local row = self.rows[i] or Stub()
					self.rows[i] = row
					self.view.init(row, item)
				end
			end
			f.ForEachFrame = function(self, fn)   -- (the game's: the rows shown, here every one)
				for i, item in ipairs(self.dp and self.dp.items or {}) do
					if fn(self.rows[i], item) then return end
				end
			end
		elseif kind == "DropdownButton" then
			f.SetupMenu = function(self, gen) self.gen = gen self:GenerateMenu() end
			f.GenerateMenu = function(self) local root = Root() self.gen(self, root) self.root = root end
		end
		c.frames[#c.frames + 1] = f
		if fname then env[fname] = f end
		return f
	end
	env.CreateScrollBoxListLinearView = function()
		local v = {}
		function v:SetElementExtent(h) self.h = h end
		function v:SetElementInitializer(kind, fn) self.kind, self.init = kind, fn end
		return v
	end
	env.ScrollUtil = {
		InitScrollBoxListWithScrollBar = function(box, bar, view) box.view = view end,
		AddManagedScrollBarVisibilityBehavior = function() end,
		InitScrollingMessageFrameWithScrollBar = function(smf, bar) c.chatBar = bar end,
	}
	env.CreateDataProvider = function(items) return { items = items } end
	env.CreateAnchor = function(...) return { ... } end
	env.ScrollBoxConstants = { RetainScrollPosition = 1 }
	env.SOUNDKIT = { IG_CHARACTER_INFO_TAB = 841 }
	env.PlaySound = function(k) c.sounds = (c.sounds or 0) + 1 end
	local version = opts.version or io.open(DIR .. "/Nerdelandslaget_Riket.toc"):read("*a"):match("## Version: ([%d%.]+)")
	env.C_AddOns = {
		GetAddOnMetadata = function(_, key) if key == "Version" then return version end end,
		IsAddOnLoaded = function(n) return n == "Blizzard_Communities" and env.CommunitiesFrame ~= nil end,
	}
	env.UIParent, env.Minimap = Stub(), Stub()
	env.GameTooltip = Stub()
	env.GameTooltip.SetText = function(self, t) self.tlines = { t } end
	env.GameTooltip.AddLine = function(self, t) table.insert(self.tlines, t) end
	env.GameTooltip.SetSpellByID = function(self, id) self.tlines = { "spell " .. id } end
	env.C_Spell = {
		GetSpellName = function(id) return RECIPE_NAMES[id] end,
		GetSpellTexture = function(id) return 134400 + (id % 7) end,
		GetSpellLink = function(id) return "|cff71d5ff|Hspell:" .. id .. ":0|h[" .. (RECIPE_NAMES[id] or ("Spell " .. id)) .. "]|h|r" end,
	}
	env.ChatFrame_SendTell = function(who) c.tellTo = who end
	env.SlashCmdList = {}
	env.tinsert = table.insert
	env.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
	env.Mixin = function(o) return o end
	env.BackdropTemplateMixin = {}
	env.STANDARD_TEXT_FONT = "font"
	env.NUM_CHAT_WINDOWS = 2
	env.ChatFrame1 = Stub()
	env.ChatFrame1.messageTypeList = { "SAY", "GUILD" }
	env.DEFAULT_CHAT_FRAME = env.ChatFrame1
	env.ChatTypeInfo = { GUILD = { r = 0.25, g = 1, b = 0.25 } }
	env.RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
	env.issecretvalue = function(v) return v == "SECRET" or Secrets.IsSecret(v) end
	env.UnitName = function() if opts.fullUnitName then return name end return (name:match("^(%S+)")) end
	env.UnitClass = function() return "Warrior", opts.class or "WARRIOR" end
	env.UnitLevel = function() return opts.level or 60 end
	-- What the character wears: c.gear = { [slot] = itemID } over ITEMS; c.uncached = { [itemID] = true }
	-- answers like an item the game hasn't loaded yet.
	env.GetInventoryItemLink = function(unit, slot)
		local id = (c.gear or opts.gear or {})[slot]
		return id and ("|cffa335ee|Hitem:" .. id .. "::::|h[Item]|h|r") or nil
	end
	env.C_Item = { GetItemInfo = function(link)
		local id = tonumber(tostring(link):match("item:(%d+)"))
		local it = id and ITEMS[id]
		if not it or (c.uncached and c.uncached[id]) then return nil end
		return it[1], link, it[2], it[3], 1, "Armor", "Plate", 1, it[4]
	end }
	env.IsInGuild = function() return c.guild ~= nil end
	env.GetGuildInfo = function() return c.guild, "Member", c.rankIndex or opts.rankIndex or 3 end
	if opts.ranks then
		env.GuildControlGetNumRanks = function() local n = 0 for i in pairs(opts.ranks) do n = math.max(n, i + 1) end return n end
		env.GuildControlGetRankName = function(i) return opts.ranks[i - 1] end
	end
	env.CanGuildPromote = function() return opts.canPromote == true end
	env.CanGuildRemove = function() return opts.canRemove == true end
	env.IsShiftKeyDown = function() return c.shift == true end
	env.InCombatLockdown = function() return c.combat == true end
	env.GetBuildInfo = function() return "1.60.1", "69913", "Nov 25 2026", 16001 end
	env.UISpecialFrames = {}
	env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
	env.strsplit = function(sep, s, n)
		local out, pos = {}, 1
		while true do
			if n and #out == n - 1 then out[#out + 1] = s:sub(pos) break end
			local a, b = s:find(sep, pos, true)
			if not a then out[#out + 1] = s:sub(pos) break end
			out[#out + 1] = s:sub(pos, a - 1)
			pos = b + 1
		end
		return unpack(out)
	end
	local roster = opts.roster or { { name, 60, "WARRIOR", true } }
	-- The game's class for a GUID: a secret one gives a secret class. As in the game, a table
	-- can't be asked with a secret key, but C_ClassColor and C_ColorUtil take secrets (and give
	-- secrets back).
	env.GetPlayerInfoByGUID = function(g)
		local who = tostring(Secrets.Unsecret(g)):match("^Player%-1%-(.+)$")
		for _, r in ipairs(roster) do
			if r[1] == who then
				if Secrets.IsSecret(g) then return Secrets.Secret("Class"), Secrets.Secret(r[3]) end
				return "Class", r[3]
			end
		end
	end
	setmetatable(env.RAID_CLASS_COLORS, { __index = function(t, k)
		if Secrets.IsSecret(k) then error("attempted to index a table that cannot be indexed with secret keys", 2) end
	end })
	env.C_ClassColor = { GetClassColor = function(class)
		assert(class ~= nil, "className")
		local base = rawget(env.RAID_CLASS_COLORS, Secrets.Unsecret(class))
		if not base or not Secrets.IsSecret(class) then return base end
		return { r = Secrets.Secret(base.r), g = Secrets.Secret(base.g), b = Secrets.Secret(base.b) }
	end }
	env.C_ColorUtil = { WrapTextInColor = function(text, color)
		assert(type(color) == "table", "color")
		local r, g, b = Secrets.Unsecret(color.r), Secrets.Unsecret(color.g), Secrets.Unsecret(color.b)
		local s = string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255) .. Secrets.Unsecret(text) .. "|r"
		if Secrets.IsSecret(text) or Secrets.IsSecret(color.r) then return Secrets.Secret(s) end
		return s
	end }
	-- The game's Ambiguate takes a secret and gives one back: "Name-Realm" to "Name" in the guild.
	env.Ambiguate = function(n)
		local s = tostring(Secrets.Unsecret(n)):match("^([^%-]+)") or Secrets.Unsecret(n)
		if Secrets.IsSecret(n) then return Secrets.Secret(s) end
		return s
	end
	env.GetNumGuildMembers = function() return #roster, #roster end
	env.GetGuildRosterInfo = function(i)
		local r = roster[i]
		local note = (c.notes and c.notes[r[1]]) or r[7] or ""
		local officer = (c.officerNotes and c.officerNotes[r[1]]) or ""
		return r[1] .. "-CAMWOWEU5Realm2PvP", r[6] or "Member", r[5] or 3, r[2], "Class", r[9] or "Stormwind", note, officer, r[4], 0, r[3],
			0, 0, false, false, 0, (not opts.noGuid) and ("Player-1-" .. r[1]) or nil
	end
	env.GetGuildRosterLastOnline = function(i)
		local r = roster[i]
		if not r or r[4] then return nil end
		return 0, 0, r[8] or 0, 0
	end
	c.notes = {}
	env.C_GuildInfo = {
		GuildRoster = function() end,
		SetNote = function(guid, text, isPublic) c.noteSet = { guid = guid, text = text, public = isPublic } c.notes[name] = text end,
	}
	env.UnitGUID = function() return "Player-1-" .. name end
	env.CanEditPublicNote = function() return opts.canEdit == true end
	c.popups = {}
	env.StaticPopupDialogs = {}
	env.StaticPopup_Show = function(which, a, b) c.popups[#c.popups + 1] = { which = which, a = a, b = b } return Stub() end
	env.hooksecurefunc = function(t, key, fn)
		if type(t) == "string" then t, key, fn = env, t, key end
		local orig = t[key]
		t[key] = function(...) local r = { orig(...) } fn(...) return unpack(r) end
	end
	env.Enum = {
		SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8 },
		ClubType = { BattleNet = 0, Character = 1, Guild = 2 },
		ClubStreamType = { General = 0, Guild = 1, Officer = 2 },
	}
	-- the game's side of guild chat: messages per client, as C_Club holds them
	env.C_Club = {
		GetClubInfo = function(id) return { clubType = id == GUILD_CLUB and 2 or 1 } end,
		GetStreamInfo = function(clubId, streamId) return { streamType = streamId == GUILD_STREAM and 1 or 2 } end,
		GetMessageRanges = function(clubId, streamId)
			if streamId ~= GUILD_STREAM or #c.clubMessages == 0 then return {} end
			return { { oldestMessageId = { epoch = 0, position = 1 }, newestMessageId = { epoch = 0, position = #c.clubMessages } } }
		end,
		GetMessagesInRange = function(clubId, streamId, oldest, newest)
			local out = {}
			for i = oldest.position, newest.position do out[#out + 1] = c.clubMessages[i] end
			return out
		end,
		GetMessageInfo = function(clubId, streamId, id) return c.clubMessages[id.position] end,
	}
	-- the guild window (J): Blizzard_Communities, loaded at the first ToggleGuildFrame. Its four
	-- side tabs sit with GuildInfoTab above GuildBenefitsTab, unlike their order in its code.
	local TAB_SPOTS = { ChatTab = { 400, 368 }, RosterTab = { 351, 319 }, GuildInfoTab = { 302, 270 }, GuildBenefitsTab = { 253, 221 } }
	local function Communities()
		local host = Stub("CommunitiesFrame")
		host.shown = false
		host.GetWidth = function() return opts.hostWidth or 814 end
		host.GetHeight = function() return 426 end
		host.mode = "CHAT"
		host.club, host.stream = GUILD_CLUB, GUILD_STREAM
		host.GetDisplayMode = function(self) return self.mode end
		host.SetDisplayMode = function(self, m) self.mode = m end
		host.GetSelectedClubId = function(self) return self.club end
		host.GetSelectedStreamId = function(self) return self.stream end
		host.SelectClub = function(self, id) self.club = id end
		host.SelectStream = function(self, clubId, streamId) self.club, self.stream = clubId, streamId end
		for i, key in ipairs({ "ChatTab", "RosterTab", "GuildBenefitsTab", "GuildInfoTab" }) do
			local t = Stub(key)
			t.checked, t.shown = (i == 1), true
			local spot = TAB_SPOTS[key]
			t.GetTop = function() return spot[1] end
			t.GetBottom = function() return spot[2] end
			host[key] = t
		end
		host.Chat = Stub("Chat")
		host.Chat.MessageFrame = Stub("Blizzard chat")
		host.Chat.ScrollBar = Stub("Blizzard chat bar")
		-- the list of guild and communities on the left: 374 high, its entries 68 high from the
		-- top; c.listEntries says how many show (the guild and "Join or Create Community")
		local list = Stub("CommunitiesList")
		list.GetTop = function() return 403 end
		list.GetBottom = function() return 29 end
		list.ScrollBox = Stub("CommunitiesList.ScrollBox")
		list.ScrollBox.ScrollTarget = Stub("CommunitiesList.ScrollTarget")
		c.listEntries = 2
		local entries = {}
		for i = 1, 6 do
			local e = Stub("entry" .. i)
			e.GetBottom = function() return 403 - 68 * i end
			e.IsShown = function() return i <= c.listEntries end
			entries[i] = e
		end
		list.ScrollBox.ScrollTarget.GetChildren = function() return unpack(entries) end
		host.CommunitiesList = list
		env.CommunitiesFrame = host
		env.COMMUNITIES_FRAME_DISPLAY_MODES = { MINIMIZED = "MINIMIZED", CHAT = "CHAT", ROSTER = "ROSTER" }
		return host
	end
	env.ToggleGuildFrame = function()
		if not env.CommunitiesFrame then Communities() c.Fire("ADDON_LOADED", "Blizzard_Communities") end
		local h = env.CommunitiesFrame
		if h.shown then h:Hide() else h:Show() end
	end
	env.GetChannelName = function(n) if n == "NLRiketNet" and c.joined then return 5, n end return 0 end
	-- c.instance = "pvp": in a battleground, cross-realm: the channel still has its number, but
	-- nothing on it gets in or out (GUILD does)
	env.IsInInstance = function() if c.instance then return true, c.instance end return false, "none" end
	env.JoinTemporaryChannel = function(n) if not opts.noChannel then c.joined = true end end
	env.C_ChatInfo = {
		RegisterAddonMessagePrefix = function() end,
		InChatMessagingLockdown = function() return c.lockdown == true end,
		SendAddonMessage = function(prefix, text, dist, target)
			assert(#text <= 255, "addon message too long: " .. #text)
			c.sent[#c.sent + 1] = text
			c.sentAt = c.sentAt or {}
			c.sentAt[#c.sent] = now
			for _, o in ipairs(clients) do
				if c.loaded and o.loaded and ((dist == "CHANNEL" and c.joined and o.joined and not o.instance and not c.instance) or (dist == "GUILD" and o.guild == c.guild)) then
					o.Fire("CHAT_MSG_ADDON", prefix, text, dist, name .. "-CAMWOWEU5Realm2PvP")
				end
			end
			return 0
		end,
		-- /g: the game keeps it as a guild chat message for everyone in the guild and tells them
		-- In a battleground (o.instance) only the guild chat event comes: the game's history gets the
		-- line once out again (o.Backfill(), as the history the game asks for then).
		SendChatMessage = function(text, kind)
			for _, o in ipairs(clients) do
				if o.guild == c.guild then
					local id = { epoch = now * 1e6, position = #o.clubMessages + 1 }
					local shown = o.opts.protectedChat and ("|Kw" .. (4999 + id.position) .. "|k") or text
					local m = { messageId = id, author = { name = name .. "-CAMWOWEU5Realm2PvP", classID = opts.class == "MAGE" and 8 or 1 }, content = shown }
					if o.instance then
						o.clubLater = o.clubLater or {}
						o.clubLater[#o.clubLater + 1] = m
						-- (o.secretChat: as WoW: Forever hands it in a battleground, text and sender secret,
						-- the GUID (12th) readable; o.secretGuid: that too)
						local who, guid = name .. "-CAMWOWEU5Realm2PvP", "Player-1-" .. name
						if o.secretGuid then guid = Secrets.Secret(guid) end
						if o.secretChat then o.Fire("CHAT_MSG_GUILD", Secrets.Secret(shown), Secrets.Secret(who), "", "", "", "", 0, 0, "", 0, id.position, guid)
						else o.Fire("CHAT_MSG_GUILD", shown, who) end
					else
						o.clubMessages[#o.clubMessages + 1] = m
						o.Fire("CHAT_MSG_GUILD", shown, name .. "-CAMWOWEU5Realm2PvP")
						o.Fire("CLUB_MESSAGE_ADDED", GUILD_CLUB, GUILD_STREAM, id)
					end
				end
			end
		end,
	}
	env.C_SkillInfo = { GetSkillLineInfoByID = function(id)
		local p = (opts.profs or {})[id]
		return { name = ({ [164] = "Blacksmithing", [186] = "Mining", [171] = "Alchemy" })[id] or ("Skill" .. id),
			rank = p and p[1] or 0, maxRank = p and p[2] or 0 }
	end }
	env.C_TradeSkillUI = {
		GetBaseProfessionInfo = function()
			local p = (opts.profs or {})[c.openProf]
			return { professionID = c.openProf, professionName = ({ [164] = "Blacksmithing", [171] = "Alchemy", [186] = "Mining" })[c.openProf],
				skillLevel = p and p[1] or 250, maxSkillLevel = p and p[2] or 300 }
		end,
		-- recipes: opts.recipes[skillLine] = { { id, learned } }
		GetAllRecipeIDs = function()
			local out = {}
			for i, r in ipairs((opts.recipes or {})[c.openProf] or {}) do out[i] = r[1] end
			return out
		end,
		GetRecipeInfo = function(id)
			for _, r in ipairs((opts.recipes or {})[c.openProf] or {}) do
				if r[1] == id then return { recipeID = id, learned = r[2], name = RECIPE_NAMES[id] } end
			end
		end,
		GetTradeSkillListLink = function() return "|cffffd000|Htrade:Player-1234-ABCD:2018:164|h[Blacksmithing]|h|r" end,
	}
	env.MenuUtil = { CreateContextMenu = function(owner, gen) local root = Root() gen(owner, root) c.menus[#c.menus + 1] = root end }
	env.SetItemRef = function(ref, link) c.opened = ref if c.recipesOpen then c.Fire("TRADE_SKILL_SHOW") end end
	env.IsModifiedClick = function(kind) return kind == "CHATLINK" and c.shift == true end
	env.ChatEdit_InsertLink = function(link) c.inserted = link c.insertedAll = c.insertedAll or {} table.insert(c.insertedAll, link) return true end
	function c.Backfill()
		for _, m in ipairs(c.clubLater or {}) do
			m.messageId.position = #c.clubMessages + 1
			c.clubMessages[#c.clubMessages + 1] = m
		end
		c.clubLater = nil
		c.Fire("CLUB_MESSAGE_HISTORY_RECEIVED", GUILD_CLUB, GUILD_STREAM)
	end
	function c.Fire(event, ...)
		local prev = Meter.Charge(c)
		for _, f in ipairs(c.frames) do
			if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
		end
		Meter.Charge(prev)
	end
	-- other addons loaded first (opts.before = { { folder, addon name } }), as the game loads them
	for _, other in ipairs(opts.before or {}) do
		local folder, addon = other[1], other[2]
		local ons = {}
		for line in io.lines(folder .. "/" .. addon .. ".toc") do
			local file = line:gsub("\r", ""):match("^([^#%s].-%.lua)$")
			if file then
				local chunk = assert(loadfile(folder .. "/" .. file:gsub("\\", "/")))
				setfenv(chunk, env)
				chunk(addon, ons)
			end
		end
		c.otherNs = c.otherNs or {}
		c.otherNs[addon] = ons
	end
	local ns = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(DIR .. "/" .. file))
		setfenv(chunk, env)
		chunk("Nerdelandslaget_Riket", ns)
	end
	c.ns = ns
	c.R = ns.R
	clients[#clients + 1] = c
	byName[name] = c
	c.loaded = true
	if opts.discord ~= false then env.NLRiketDB = { discord = opts.discord or (name:match("^(%S+)"):lower() .. "_dc") } end
	for _, other in ipairs(opts.before or {}) do c.Fire("ADDON_LOADED", other[2]) end
	c.Fire("ADDON_LOADED", "Nerdelandslaget_Riket")
	c.Fire("PLAYER_LOGIN")
	c.Fire("PLAYER_ENTERING_WORLD")
	return c
end

local fails, checks = 0, 0
local function ok(cond, what)
	checks = checks + 1
	if not cond then fails = fails + 1 print("FAIL " .. what) end
end
local function Lines(c) return rawget(c.env.ChatFrame1, "lines") or {} end
local function has(list, pat)
	for _, l in ipairs(list or {}) do if type(l) == "string" and l:find(pat, 1, true) then return true end end
	return false
end
local function find(list, pat)
	for i, l in ipairs(list or {}) do if type(l) == "string" and l:find(pat, 1, true) then return i end end
end

-- Garbage and time a minute for one client in a busy network: two guilds of 500 members, 300 of
-- each online. The other guild's relay sends its lists as usual; 60 others with Riket say hello
-- once a minute (with their gold and gear every fifth time); both guilds' chat has a line now and
-- then; and the game updates the roster every 20 seconds, someone logging on or off at every
-- other update. First with the guild window closed, then open on Members, offline players shown.
-- BENCH=<minutes> runs only this and prints it; the test below runs it shorter.
-- bg: 10 of X's guild with Riket are in Alterac Valley (so X, the relay, passes the other guilds'
-- lines on to GUILD); short: X shows NL 1/NL 2 in chat. Always a line from another guild every
-- 10 seconds.
function Meter.Bench(minutes, mode)   -- mode: nil, "bg" (10 in a battleground), "short" (NL names) or "both"
	local bg, short = mode == "bg" or mode == "both", mode == "short" or mode == "both"
	local tag = ({ bg = " II", short = " III", both = " IV" })[mode or ""] or ""
	local RANK_NAMES = { "Officer", "Veteran", "Member", "Fersking" }
	local function Roster(prefix, me)
		local r = { { me, 60, "WARRIOR", true, 0, "Guild Master" } }
		for i = 2, 500 do
			local on = i <= 300
			r[i] = { ("%s Number%03d"):format(prefix, i), 10 + i % 51, i % 2 == 0 and "MAGE" or "WARRIOR", on, 1 + i % 4,
				RANK_NAMES[1 + i % 4], i % 3 == 0 and ("Alt of " .. prefix .. " " .. i) or nil, (not on) and (i % 28) or nil,
				(bg and prefix == "Benk" and i <= 11) and "Alterac Valley" or nil }
		end
		return r
	end
	local X = Client("Aaron Abel", "Nerdebenken" .. tag, { roster = Roster("Benk", "Aaron Abel") })
	local Y = Client("Abel Aas", "Nerdeklanen" .. tag, { roster = Roster("Klan", "Abel Aas") })
	if short then X.R.db.features.shortNames = true end
	local peers = {}
	for i = 2, 31 do peers[#peers + 1] = { ("Benk Number%03d"):format(i), "Nerdebenken" .. tag, inBG = bg and i <= 11 } end
	for _, p in ipairs(peers) do   -- (those in the battleground: known to have Riket from before; silent on the channel)
		if p.inBG then X.R.db.discords[p[1]] = p[1]:gsub(" ", ""):lower() end
	end
	for i = 2, 31 do peers[#peers + 1] = { ("Klan Number%03d"):format(i), "Nerdeklanen" .. tag } end
	local hellos, turns, others = 0, 0, 0
	Schedule(now + 3, function()   -- another guild's /g, from its relay
		others = others + 1
		X.Fire("CHAT_MSG_ADDON", "NLRIKET1", "C;Nerdelandslaget II;Klan Number007;linje " .. others, "CHANNEL", "Klan Number002-Realm")
	end, 10)
	Schedule(now + 1, function()   -- a hello a second: each of the 60 once a minute
		hellos = hellos + 1
		local k = hellos % #peers + 1
		local p = peers[k]
		if p.inBG then return end
		local function Say(text) X.Fire("CHAT_MSG_ADDON", "NLRIKET1", text, "CHANNEL", p[1] .. "-Realm") end
		Say("H;" .. p[2] .. ";1.12.0;" .. p[1]:gsub(" ", ""):lower())
		if (math.floor(hellos / #peers) + k) % 5 == 0 then
			Say("M;" .. p[2] .. ";" .. (1000000 + hellos))
			Say("E;" .. p[2] .. ";" .. (50 + hellos % 20) .. ";" .. (400 + hellos % 300) .. ";3")
		end
	end, 1)
	Schedule(now + 7, function() Y.env.C_ChatInfo.SendChatMessage("hei fra klanen " .. hellos, "GUILD") end, 20)
	Schedule(now + 13, function() X.env.C_ChatInfo.SendChatMessage("hei fra benken " .. hellos, "GUILD") end, 30)
	Schedule(now + 5, function()
		turns = turns + 1
		if turns % 2 == 0 then   -- someone logs on or off
			local r = X.opts.roster[250 + (turns / 2) % 100]
			r[4] = not r[4]
			r[8] = (not r[4]) and 0 or nil
		end
		X.Fire("GUILD_ROSTER_UPDATE")
	end, 20)
	local draws = 0
	local function Measure(mins)
		Advance(30)
		collectgarbage("collect") collectgarbage("stop")
		Meter.kb, Meter.cpu, Meter.on, draws = {}, {}, true, 0
		Meter.last, Meter.clock = collectgarbage("count"), os.clock()
		for _ = 1, mins do
			Advance(60)
			Meter.Charge(Meter.cur)
			collectgarbage("collect") collectgarbage("stop")
			Meter.last, Meter.clock = collectgarbage("count"), os.clock()
		end
		Meter.on = false
		collectgarbage("restart")
		return (Meter.kb[X] or 0) / mins, (Meter.cpu[X] or 0) * 1000 / mins
	end
	local b = {}
	b.closedKB, b.closedMS = Measure(minutes)
	X.ns.UI.Open(1)
	local mp = X.ns.UI.pages[1]
	mp.offline.checked = true
	mp.offline.scripts.OnClick(mp.offline)
	local refresh = mp.Refresh
	mp.Refresh = function(...) draws = draws + 1 return refresh(...) end
	b.openKB, b.openMS = Measure(minutes)
	b.draws, b.listed = draws / minutes, #mp.list.items
	b.passedOn, b.otherLines = 0, 0
	for _, e in ipairs(X.R.db.chatLog) do if e.o then b.otherLines = b.otherLines + 1 end end   -- (every line from the other guilds)
	for _, t in ipairs(X.sent) do if t:sub(1, 2) == "A;" then b.passedOn = b.passedOn + 1 end end
	b.shortShown = has(Lines(X), "[NL 2] |Hplayer:Klan Number007")
	b.text = ((mode and ("[" .. mode .. "] ") or "")
		.. "garbage a minute for one client, two guilds of 500 (300 online): window closed %d KB, %.1f ms of Lua;"
		.. " open on Members (offline shown, %d listed) %d KB, %.1f ms, %.1f redraws; %d of %d lines passed on"):format(b.closedKB, b.closedMS, b.listed,
		b.openKB, b.openMS, b.draws, b.passedOn, b.otherLines)
	return b
end
if os.getenv("BENCH") then
	print(Meter.Bench(tonumber(os.getenv("BENCH")) or 10).text)
	os.exit(0)
end

-- Two guilds: Aria and Bjorn in <Nerdelandslaget>, Cato in <Nerdelandslaget II>; Dina is in no
-- nerd guild.
local A = Client("Aria Ashfall", "Nerdelandslaget", { roster = { { "Aria Ashfall", 60, "WARRIOR", true }, { "Bjorn Ironside", 58, "MAGE", true },
	{ "Offline Olaf", 40, "MAGE", false, 3, "Member", nil, 2 }, { "Gone Gunnar", 20, "WARRIOR", false, 3, "Member", nil, 90 } },
	profs = { [164] = { 250, 300 }, [186] = { 280, 300 } }, recipes = { [164] = (function()
		local r = {}
		for k = 0, 49 do r[#r + 1] = { 2660 + k * 7, k < 40 } end
		return r
	end)() } })
local B = Client("Bjorn Ironside", "Nerdelandslaget", { class = "MAGE", roster = { { "Aria Ashfall", 60, "WARRIOR", true }, { "Bjorn Ironside", 58, "MAGE", true } } })
local bigRoster = {}
local RANKS = { [0] = "Guild Master", "Officer", "Veteran", "Member" }
for i = 1, 60 do bigRoster[i] = { ("Member Number%02d"):format(i), 10 + i % 50, "MAGE", true, i % 4, RANKS[i % 4] } end
for i = 1, 30 do bigRoster[60 + i] = { ("Asleep Number%02d"):format(i), 20 + i, "MAGE", false, i % 4, RANKS[i % 4], nil, i % 25 } end
local bigRecipes = {}
for k = 1, 600 do bigRecipes[k] = { 10000 + k * k, true } end
local Cc = Client("Cato Cobalt", "Nerdelandslaget II", { class = "MAGE", roster = bigRoster, profs = { [171] = { 300, 300 } }, recipes = { [171] = bigRecipes } })
local D = Client("Dina Dust", "Some Other Guild", {})

Advance(30)   -- everyone joins, says hello, asks for professions

ok(A.R.ready and Cc.R.ready, "clients get ready")
ok(A.R.MyGuild() == "Nerdelandslaget" and Cc.R.MyGuild() == "Nerdelandslaget II", "guild rule takes both nerd guilds")
ok(D.R.MyGuild() == nil, "a guild without nerd in its name is not in the network")
ok(A.R.Relay("Nerdelandslaget") == "Aria Ashfall", "the name that sorts first relays")
ok(A.R.IAmRelay() and not B.R.IAmRelay(), "only one relay per guild")
ok(B.R.Relay("Nerdelandslaget") == "Aria Ashfall", "everyone agrees on the relay")
ok(Cc.R.IAmRelay(), "a guild's only Riket user relays it")

-- Guild chat: Bjorn writes in /g of <Nerdelandslaget>; Cato in the other guild sees it once.
A.env.C_ChatInfo.SendChatMessage("Hello from NL |cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r |TInterface\\Icons\\Huge:500|t", "GUILD")
Advance(5)
local cLines = Lines(Cc)
ok(#cLines == 1, "the other guild gets the line once (got " .. #cLines .. ")")
ok(has(cLines, "[Nerdelandslaget] |Hplayer:Aria Ashfall|h[" .. Cc.R.ClassName("Aria Ashfall", "WARRIOR") .. "]|h: Hello from NL"), "shown as [Guild] [Name]: text, the name in class colour: " .. tostring(cLines[1]))
ok(has(cLines, "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"), "item links stay clickable")
ok(has(cLines, "||TInterface"), "texture codes are shown as text, not drawn")
ok(#(Lines(B)) == 0, "our own guild's line is not shown twice to our guild")
ok(#Cc.R.db.chatLog == 1 and Cc.R.db.chatLog[1].o == true, "kept in the window's log as another guild's line")

-- The other direction: Cato writes in <Nerdelandslaget II>.
Cc.env.C_ChatInfo.SendChatMessage("Hei fra NL II", "GUILD")
Advance(5)
ok(has(Lines(A), "[Nerdelandslaget II] |Hplayer:Cato Cobalt|h[" .. A.R.ClassName("Cato Cobalt", "MAGE") .. "]|h: Hei fra NL II"), "NL II's /g reaches NL (Aria), in class colour: " .. tostring(Lines(A)[1]))
ok(has(Lines(B), "Hei fra NL II"), "NL II's /g reaches NL (Bjorn)")
ok(not has(Lines(D), "Hei fra NL II"), "outsiders see nothing")

-- A repeat from a second relay (both think they relay for a moment) is dropped.
A.Fire("CHAT_MSG_ADDON", "NLRIKET1", "C;Nerdelandslaget II;Cato Cobalt;Hei fra NL II", "CHANNEL", "Someone Else-X")
ok(#Lines(A) == 1, "a repeated line within 20 seconds is dropped")
A.Fire("CHAT_MSG_ADDON", "NLRIKET1", "C;Nerdelandslaget II;Ghost Writer;boo", "CHANNEL", "Cato Cobalt-X")
ok(has(Lines(A), "[Nerdelandslaget II] |Hplayer:Ghost Writer|h[Ghost Writer]|h: boo"), "someone whose class nobody knows keeps the guild chat colour")
A.R.db.roster["Ghost Writer"] = { g = "Nerdelandslaget II", l = 20, c = "MAGE", s = now - 86400 }
A.Fire("CHAT_MSG_ADDON", "NLRIKET1", "C;Nerdelandslaget II;Ghost Writer;boo again", "CHANNEL", "Cato Cobalt-X")
ok(has(Lines(A), "[Nerdelandslaget II] |Hplayer:Ghost Writer|h[" .. A.R.ClassName("Ghost Writer", "MAGE") .. "]|h: boo again"), "the class from the members kept between sessions, when the online list hasn't come yet")
A.R.db.roster["Ghost Writer"] = nil

-- Move to New Window: guild chat moved from ChatFrame1 to a new window. The game blanks GUILD's
-- place in the old window's list (a hole), and ChatFrame3 is past NUM_CHAT_WINDOWS here, so only
-- CHAT_FRAMES knows it.
local oldTypes = A.env.ChatFrame1.messageTypeList
A.env.ChatFrame1.messageTypeList = { "SAY", nil, "SYSTEM" }
local W3 = Stub()
W3.messageTypeList = { "GUILD", "GUILD_ACHIEVEMENT", "GUILD_ITEM_LOOTED" }
A.env.ChatFrame3, A.env.CHAT_FRAMES = W3, { "ChatFrame1", "ChatFrame2", "ChatFrame3" }
A.env.ChatTypeInfo.GUILD.id = 4
local HISTORY, made = {}, 0   -- the game's chat access IDs so far: none yet
A.env.ChatHistory_GetChatType = function(id) local e = HISTORY[id] if e then return e[1], e[2], e[3] end end
A.env.ChatHistory_GetAccessID = function() made = made + 1 return 99 end
local n1 = #Lines(A)
A.Fire("CHAT_MSG_ADDON", "NLRIKET1", "C;Nerdelandslaget II;Cato Cobalt;før noen har skrevet i guild", "CHANNEL", "Cato Cobalt-X")
ok(#Lines(A) == n1 and has(rawget(W3, "lines") or {}, "før noen har skrevet i guild"),
	"guild chat moved to a new window: the other guilds' lines go there, not to the old one")
local m1 = (rawget(W3, "meta") or {})[1] or {}
ok(m1[5] == 4 and m1[6] == nil, "tagged as guild chat (so guild colour changes reach it); no access ID before the game has shown a guild line")
HISTORY = { { "SAY" }, { "GUILD", nil, "Player-1-00000001" }, { "GUILD" }, { "WHISPER", "BJORN" } }
A.Fire("CHAT_MSG_ADDON", "NLRIKET1", "C;Nerdelandslaget II;Cato Cobalt;etter at guild har vist en linje", "CHANNEL", "Cato Cobalt-X")
local m2 = (rawget(W3, "meta") or {})[2] or {}
ok(m2[1] and m2[1]:find("etter at guild", 1, true) and m2[6] == 3,
	"with the game's guild access ID (not a sender's), so Move to New Window takes our lines along with its own")
ok(made == 0, "the access ID is only looked up, never made by Riket (that would taint the game's chat)")
-- Guild chat ticked back on in the old window: the game appends it after the hole.
A.env.ChatFrame1.messageTypeList = { "SAY", nil, "SYSTEM", "GUILD" }
A.Fire("CHAT_MSG_ADDON", "NLRIKET1", "C;Nerdelandslaget II;Cato Cobalt;nå i begge vinduene", "CHANNEL", "Cato Cobalt-X")
ok(has(Lines(A), "nå i begge vinduene") and has(rawget(W3, "lines") or {}, "nå i begge vinduene"),
	"a window whose guild chat sits after a hole in its list still counts, beside the new one")
A.env.ChatFrame1.messageTypeList, A.env.ChatFrame3, A.env.CHAT_FRAMES = oldTypes, nil, nil
A.env.ChatHistory_GetChatType, A.env.ChatHistory_GetAccessID, A.env.ChatTypeInfo.GUILD.id = nil, nil, nil

-- Secret lines (an encounter) are neither read nor repeated.
local before = #A.sent
A.Fire("CHAT_MSG_GUILD", "SECRET", "Aria Ashfall-X")
ok(#A.sent == before, "a secret line is not repeated")

-- The toggle turns chat-window lines off.
Cc.R.db.toChatFrame = false
A.env.C_ChatInfo.SendChatMessage("silent", "GUILD")
Advance(5)
ok(not has(Lines(Cc), "silent") and has({ Cc.R.db.chatLog[#Cc.R.db.chatLog].x }, "silent"), "toggle off: only the window shows it")
Cc.R.db.toChatFrame = true

-- Members: wait for the roster round.
Advance(130)
local nl2 = A.ns.Members.Get("Nerdelandslaget II")
ok(nl2 and nl2.online == 60 and #nl2.list == 60, "a 60-member online list crosses in parts (got " .. tostring(nl2 and #nl2.list) .. ")")
ok(nl2 and nl2.list[1].class == "MAGE", "classes travel as ids")
local nl = Cc.ns.Members.Get("Nerdelandslaget")
ok(nl and nl.online == 2 and nl.members == 4, "NL's online count and size reach NL II")
ok(B.ns.Members.Get("Nerdelandslaget II") ~= nil, "every client of the other guild gets the list")
local own = A.ns.Members.Get("Nerdelandslaget")
ok(own and own.own and own.online == 2, "our own guild comes from the roster")
for _, t in ipairs(Cc.sent) do ok(#t <= 250, "messages stay under 250 bytes") end

-- Guild ranks travel beside the list (G digits, N names).
ok(nl2.list[1].rankIndex == 1 and nl2.list[4].rankIndex == 0 and nl2.list[60].rankIndex == 0, "rank digits reach the other guild")
ok(A.ns.Members.RankName("Nerdelandslaget II", 0) == "Guild Master" and A.ns.Members.RankName("Nerdelandslaget II", 3) == "Member", "and the rank names")
ok(Cc.ns.Members.Get("Nerdelandslaget").list[1].rankIndex == 3, "both ways")
local oldOK, oldN = true, 0
for _, t in ipairs(Cc.sent) do
	local entries = t:match("^O;[^;]*;[^;]*;[^;]*;[^;]*;[^;]*;[^;]*;(.*)$")
	if entries then
		for e in entries:gmatch("[^/]+") do
			oldN = oldN + 1
			if not e:match("^([^,|]+),(%d+),(%d+)$") then oldOK = false end
		end
	end
end
ok(oldOK and oldN >= 60, "the list itself is unchanged, so a client from before 1.2 still reads every member (" .. oldN .. ")")
B.Fire("CHAT_MSG_ADDON", "NLRIKET1", "O;Nerdz;5;1;1;1;9;Old Timer,44,1", "CHANNEL", "Old Relay-X")
local nz = B.ns.Members.Get("Nerdz")
ok(nz and nz.list[1].name == "Old Timer" and nz.list[1].rankIndex == nil, "a relay from before 1.2 still works, just without ranks")
B.Fire("CHAT_MSG_ADDON", "NLRIKET1", "N;Nerdz;|TInterface\\Icons\\Huge:900|t/Officer", "CHANNEL", "Old Relay-X")
ok(not B.ns.Members.RankName("Nerdz", 0):find("|", 1, true) and B.ns.Members.RankName("Nerdz", 1) == "Officer", "rank names can't carry escape codes")
for _, t in ipairs(A.sent) do ok(#t <= 250, "rank messages stay under 250 bytes") end

-- Who is offline: our own guild from the roster, the other guilds from their relay (F).
local function OffNames(c) local t = {} for _, m in ipairs(c.ns.Members.Offline()) do t[m.name] = m end return t end
local aOff = OffNames(A)
ok(aOff["Offline Olaf"] and aOff["Offline Olaf"].guild == "Nerdelandslaget" and not aOff["Gone Gunnar"], "our own guild's offline members come from the roster, not those away over 30 days")
local sleepy = 0
for name in pairs(aOff) do if name:find("^Asleep") then sleepy = sleepy + 1 end end
ok(sleepy == 30, "the other guild's offline members cross in parts (got " .. sleepy .. ")")
local s7 = aOff["Asleep Number07"]
ok(s7 and s7.level == 27 and s7.class == "MAGE" and s7.rankIndex == 3 and s7.rank == "Member" and math.abs((now - s7.seen) - 7 * 86400) < 600,
	"with level, class, rank and when they were last online")
ok(OffNames(B)["Asleep Number07"] ~= nil, "every client of the other guild gets them")
local cOff = OffNames(Cc)
ok(cOff["Offline Olaf"] and not cOff["Gone Gunnar"] and not cOff["Aria Ashfall"] and not cOff["Member Number01"] and not cOff["Cato Cobalt"],
	"both ways, and nobody online counts as offline")
local fN, fOK = 0, true
for _, t in ipairs(Cc.sent) do
	if t:find("^F;") then fN = fN + 1 if #t > 250 then fOK = false end end
end
ok(fN >= 4 and fN <= 8 and fOK, "who is offline goes in a few messages under 250 bytes, not every minute (" .. fN .. ")")
ok(A.R.db.roster["Asleep Number07"] and A.R.db.roster["Asleep Number07"].g == "Nerdelandslaget II", "kept in the saved data, for the next login")
ok(not has(A.sent, "Gone Gunnar"), "someone away over 30 days isn't sent")

-- The average level: every guild's members, online or offline within 30 days, nobody else.
do
	local AM = A.ns.Members
	local sum, n, guilds = 0, 0, {}
	local function Add(name, g, l) if l and l >= 1 then sum, n, guilds[g] = sum + l, n + 1, true end end
	for g, e in pairs(AM.guilds) do for _, m in ipairs(e.list) do Add(m.name, g, m.level) end end
	for _, m in ipairs(AM.Offline()) do Add(m.name, m.guild, m.level) end
	local avg, count = AM.AverageLevel()
	ok(guilds["Nerdelandslaget"] and guilds["Nerdelandslaget II"] and count == n and avg and math.abs(avg - sum / n) < 1e-9,
		"the average level counts both guilds' members, online and offline (" .. tostring(avg) .. " of " .. tostring(count) .. ", " .. (sum / n) .. " of " .. n .. ")")
	local db = A.R.db.roster
	local keep = db["Zero Level"]
	db["Zero Level"] = { g = "Nerdelandslaget II", l = 0, s = now }
	db["Long Gone"] = { g = "Nerdelandslaget III", l = 1, s = now - 31 * 86400 }
	db["Far Guild"] = { g = "Nerdelandslaget III", l = 60, s = now - 86400 }
	local avg2, count2 = AM.AverageLevel()
	ok(count2 == n + 1 and math.abs(avg2 - (sum + 60) / (n + 1)) < 1e-9,
		"a guild nobody is online in still counts; level 0 and away over 30 days don't")
	db["Zero Level"], db["Long Gone"], db["Far Guild"] = keep, nil, nil
	A.R.db.roster, db = {}, A.R.db.roster
	ok(AM.AverageLevel() == nil, "no average before anyone's level is known")
	A.R.db.roster = db
end
A.R.db.roster["Ancient One"] = { g = "Nerdelandslaget II", l = 10, c = "MAGE", s = now - 31 * 86400 }
ok(not OffNames(A)["Ancient One"], "someone away over 30 days isn't shown")
A.ns.Members.Prune()
ok(A.R.db.roster["Ancient One"] == nil, "and is forgotten")

-- The guild chat goes first: a line sent with a round of who is offline still waiting goes out
-- before it. And someone who left the guild is gone after the next round.
Advance(200)
table.remove(bigRoster, 90)   -- Asleep Number30 leaves
Cc.ns.Members.SendOffline()
local mark = #Cc.sent
Cc.env.C_ChatInfo.SendChatMessage("first things first", "GUILD")
Advance(15)
local iC, iF
for i = mark + 1, #Cc.sent do
	if Cc.sent[i]:find("^C;.*first things first") then iC = i end
	if Cc.sent[i]:find("^F;") then iF = iF or i end
end
ok(iC and iF and iC < iF, "a guild chat line goes before a round of who is offline")
ok(A.R.db.roster["Asleep Number30"] == nil and A.R.db.roster["Asleep Number29"] ~= nil, "someone who left the other guild is dropped at its next round")
Advance(30)
for i = 1, 10 do Cc.R.Send("Z;can wait " .. i, nil, true) end   -- a long round, from a kind nobody reads
Advance(0.3)
Cc.env.C_ChatInfo.SendChatMessage("no waiting", "GUILD")
local said = now
Advance(15)
local at
for i, t in ipairs(Cc.sent) do if t:find("^C;.*no waiting") then at = Cc.sentAt[i] end end
ok(at and at - said <= 0.31, "a long round of who is offline keeps a message back, so a guild chat line goes at once (after " .. tostring(at and at - said) .. "s)")

-- Professions.
local cr = Cc.R.db.crafters["Aria Ashfall"]
ok(cr and cr.profs[164] and cr.profs[164].rank == 250 and cr.profs[186].rank == 280, "professions with skill reach the other guild")
ok(A.R.db.crafters["Cato Cobalt"] and A.R.db.crafters["Cato Cobalt"].profs[171].rank == 300, "and the other way")
ok(not (cr and cr.links and cr.links[164]), "no link before the window was opened")
A.openProf = 164
A.Fire("TRADE_SKILL_SHOW")
Advance(5)
cr = Cc.R.db.crafters["Aria Ashfall"]
ok(cr and cr.links and cr.links[164] == "|cffffd000|Htrade:Player-1234-ABCD:2018:164|h[Blacksmithing]|h|r", "opening the window shares the link")
local rows = Cc.ns.Prof.Rows(164)
ok(#rows == 1 and rows[1].name == "Aria Ashfall" and rows[1].link, "the board lists the crafter with the link")
ok(Cc.ns.Prof.ValidLink("|cffffd000|Htrade:x|h[A]|h|r|TInterface\\Icons\\X:900|t") == false, "a link with anything after it is refused")
Cc.Fire("CHAT_MSG_ADDON", "NLRIKET1", "K;164;|TInterface\\Icons\\Huge:900|t", "CHANNEL", "Aria Ashfall-X")
ok(Cc.R.db.crafters["Aria Ashfall"].links[164]:find("Htrade", 1, true), "a bad link does not replace a good one")
local all = Cc.ns.Prof.Rows(0)
ok(#all == 3, "the board holds everyone's professions: Aria 2, Cato 1 (got " .. #all .. ")")

-- Recipes: opening a profession window reads the ones we know, and everyone gets them.
local Pc = Cc.ns.Prof
local aRec = A.R.char.recipes[164]
local aIds = A.ns.Prof.Decode(aRec)
ok(aIds and #aIds == 40, "opening a profession window reads the recipes we know, not the others (got " .. tostring(aIds and #aIds) .. ")")
local cRec = Pc.RecipesOf("Aria Ashfall", 164)
ok(cRec and cRec.n == 40 and cRec.s == aRec, "and they reach the other guild")
local s1, n1 = Pc.Encode({ 30, 10, 20, 10, 999999 })
ok(n1 == 4 and table.concat(Pc.Decode(s1), ",") == "10,20,30,999999", "recipe lists pack and unpack, sorted and once each: " .. s1)
ok(Pc.Decode("") == nil and Pc.Decode("a,,b") == nil and Pc.Decode("1,0") == nil and Pc.Decode("|Hx") == nil, "a bad recipe list is refused")
local xBefore = #Cc.sent
Cc.openProf = 171
Cc.Fire("TRADE_SKILL_SHOW")
Advance(20)
local xParts = 0
for i = xBefore + 1, #Cc.sent do
	local t = Cc.sent[i]
	if t:find("^X;171;") then xParts = xParts + 1 ok(#t <= 250, "recipe messages stay under 250 bytes") end
end
local big = A.ns.Prof.RecipesOf("Cato Cobalt", 171)
ok(big and big.n == 600 and xParts >= 5 and xParts <= 9, "600 recipes cross in a few parts (" .. xParts .. ")")
ok(Pc.AskRecipes("Aria Ashfall", 186) and not Pc.AskRecipes("Aria Ashfall", 186), "asking twice in a row asks once")
Advance(5)
ok(Pc.notRead["Aria Ashfall:186"] ~= nil, "someone who hasn't opened that window yet says so")
local bX = false
for _, t in ipairs(B.sent) do if t:find("^X;186;") then bX = true end end
ok(not bX, "only the one asked answers")

-- Discord names travel in the hello.
local tocVersion = io.open(DIR .. "/Nerdelandslaget_Riket.toc"):read("*a"):match("## Version: ([%d%.]+)")
ok(A.R.db.discords["Cato Cobalt"] == "cato_dc" and Cc.R.db.discords["Aria Ashfall"] == "aria_dc", "Discord names reach the other guild")
ok(has(A.sent, "H;Nerdelandslaget;" .. tocVersion .. ";aria_dc"), "the hello carries the Discord name")
B.Fire("CHAT_MSG_ADDON", "NLRIKET1", "H;Nerdz;1.1.0", "CHANNEL", "Old Timer-X")
ok(B.R.peers["Old Timer"] and B.R.peers["Old Timer"].version == "1.1.0" and B.R.db.discords["Old Timer"] == nil, "a hello from before 1.3 still counts")
B.Fire("CHAT_MSG_ADDON", "NLRIKET1", "H;Nerdz;1.3.0;|TInterface\\X:900|t", "CHANNEL", "Bad Actor-X")
ok(not (B.R.db.discords["Bad Actor"] or ""):find("|", 1, true), "a Discord name can't carry escape codes")

---------------------------------------------------------------------------
-- Riket in the guild window (J)
---------------------------------------------------------------------------

-- Xnik's Nerdelandslaget suite is installed for Cato: its Dungeon Finder offers itself to other addons.
Cc.env.Nerdelandslaget = { modules = { { key = "lfg", title = "Dungeon Finder", desc = "Sign up for several dungeons at once.",
	icon = "Interface\\Icons\\INV_Misc_GroupLooking", toggle = function() Cc.lfgToggled = (Cc.lfgToggled or 0) + 1 end,
	tooltip = function(tt) tt:AddLine("2 groups · 3 looking") end } } }
Cc.env.Nerdelandslaget.modules.lfg = Cc.env.Nerdelandslaget.modules[1]
Cc.ns.UI.Open(1)
local host = Cc.env.CommunitiesFrame
local panel = Cc.env.NLRiketFrame
local tM, tP, tD = Cc.env.NLRiketTabMembers, Cc.env.NLRiketTabProfessions, Cc.env.NLRiketTabDiscord
ok(host and host.shown, "/riket opens the guild window, loading it the first time")
ok(panel and panel.inJ and panel.parent == host and panel.shown, "Riket's pages sit inside the guild window")
ok(tM and tP and tD and tM.parent == host and tM.template == "CommunitiesFrameTabTemplate", "three tabs of its own, drawn like the window's")
ok(tM.shown and tP.shown and tD.shown, "all three show")
local p1 = tM.points and tM.points[1]
ok(p1 and p1[1] == "TOP" and p1[2] == host.GuildBenefitsTab and p1[3] == "BOTTOM" and p1[5] == -17,
	"under the window's lowest tab (GuildBenefitsTab, though GuildInfoTab comes last in its code), with the window's gap")
ok(tP.points[1][2] == tM and tD.points[1][2] == tP, "one under the other")
local tL = Cc.env.NLRiketTabSuitelfg
local lp = tL and tL.points[1]
ok(tL and tL.shown and tL.parent == host and lp[1] == "LEFT" and lp[2] == tM and lp[3] == "RIGHT" and lp[4] == 10 and lp[5] == 0,
	"Xnik's Dungeon Finder gets a tab to the right of the NL tab, with a little air between")
ok(tL.Icon.file == "Interface\\AddOns\\Nerdelandslaget_Riket\\media\\lfg128" and io.open(DIR .. "/media/lfg128.tga"),
	"it wears Riket's own Dungeon Finder icon, not the game's silhouette: " .. tostring(tL.Icon.file))
local fr, fl = tL.frameRight, tL.frameLeft
ok(tL.templateFrame.shown == false and fr and fl and fr.layer == "BORDER" and fl.layer == "BORDER"
	and fr.file == tL.templateFrame.file and fl.file == fr.file,
	"its frame without the hinges: the template's frame hidden, two halves of the same texture in its place")
ok(fr.size[1] == 45 and fr.size[2] == 64 and fr.coords[1] == 19 / 64 and fr.coords[2] == 1
	and fr.points[1][1] == "TOPLEFT" and fr.points[1][2] == tL and fr.points[1][3] == "TOP" and fr.points[1][4] == 0 and fr.points[1][5] == 11,
	"the right half: the texture from the button's middle on, where the frame always was")
ok(fl.size[1] == 45 and fl.coords[1] == 1 and fl.coords[2] == 19 / 64 and fl.coords[3] == 0 and fl.coords[4] == 1
	and fl.points[1][1] == "TOPRIGHT" and fl.points[1][2] == tL and fl.points[1][3] == "TOP" and fl.points[1][5] == 11,
	"the left half: the same right half, mirrored")
ok(tM.templateFrame.shown ~= false and not tM.frameLeft, "the NL tab keeps the window's frame, hinges and all (they sit against the window)")
tL.scripts.OnClick(tL)
ok(Cc.lfgToggled == 1 and not tL.checked and panel.shown and tM.checked, "it opens the Dungeon Finder's own window, and leaves Riket's page as it was")
tL.scripts.OnEnter(tL)
ok(has(Cc.env.GameTooltip.tlines, "Sign up for several dungeons at once.") and has(Cc.env.GameTooltip.tlines, "2 groups · 3 looking")
	and has(Cc.env.GameTooltip.tlines, "Nerdelandslaget addon by Xnik, comes with Riket"), "its tooltip: the module's, and whose it is")
ok(tM.checked and not tP.checked and host.ChatTab.checked == false, "Members marked, the window's own tab not")
ok(not Cc.env.NLRiketFrameTab1, "no window of its own any more")
ok(panel.credit.text:find("Made by Neophyte", 1, true) and panel.credit.text:find("v" .. tocVersion, 1, true), "the credit with the version: " .. tostring(panel.credit.text))
ok(panel.status.text and panel.status.text:find("Nerdelandslaget II", 1, true) and panel.status.text:find("60 of 89 online", 1, true), "the status strip shows who is online: " .. tostring(panel.status.text))
do
	local avg = Cc.ns.Members.AverageLevel()
	ok(avg and panel.status.text:find(("\nAverage level: %.1f"):format(avg), 1, true),
		"and under it every guild's average level: " .. tostring(panel.status.text))
end

-- Members.
local mp = Cc.ns.UI.pages[1]
ok(mp.list.native and mp.list.box and mp.list.box.template == "WowScrollBoxList", "members sit in Blizzard's scroll box")
ok(#mp.list.box.dp.items == 62, "every online member is listed: 60 + 2 (got " .. #mp.list.box.dp.items .. ")")
local row1 = mp.list.box.rows[1]
ok(row1.name.text:find("Member Number01", 1, true), "own guild first, sorted by name: " .. tostring(row1.name.text))
ok(row1.rank.text == "Officer" and mp.list.box.rows[62].rank.text == "Member", "the Rank column, own guild and the other")
ok(#mp.headers == 6 and mp.headers[4].label.text == "Rank" and mp.headers[5].label.text == "Discord" and mp.headers[6].label.text == "Zone",
	"six columns, Rank and Discord among them; no gear columns until that special feature is ticked")
local aria
for _, r in ipairs(mp.list.box.rows) do if r.item and r.item.name == "Aria Ashfall" then aria = r end end
ok(aria and aria.discord.text == "aria_dc", "the Discord column")
local function Sorted(items, key, desc)
	for i = 2, #items do
		local a, b = items[i - 1][key], items[i][key]
		if a and b and ((desc and a < b) or (not desc and a > b)) then return false end
	end
	return true
end
mp.headers[2].scripts.OnClick(mp.headers[2])
ok(Cc.R.db.memberSort.key == "level" and Cc.R.db.memberSort.desc == true and mp.list.items[1].level == 60 and Sorted(mp.list.items, "level", true), "Level: the first click sorts highest first")
ok(mp.headers[2].arrow.shown == true and mp.headers[1].arrow.shown == false, "the arrow sits on Level")
mp.headers[2].scripts.OnClick(mp.headers[2])
ok(Cc.R.db.memberSort.desc == false and Sorted(mp.list.items, "level", false) and mp.list.items[1].level == 10, "the second click turns it round")
mp.headers[4].scripts.OnClick(mp.headers[4])
ok(mp.list.items[1].rankIndex == 0 and Sorted(mp.list.items, "rankIndex", false), "Rank: guild master first")
Cc.R.db.memberSort.key, Cc.R.db.memberSort.desc = "guild", false
mp:Refresh()
local last = mp.list.box.rows[62]
last.scripts.OnClick(last, "RightButton")
local menu = Cc.menus[#Cc.menus]
ok(menu.items[1].title == "Bjorn Ironside" and menu.items[2].text == "Whisper" and menu.items[3].text == "Invite to group", "right-click opens whisper and invite")

-- Offline members, on request.
mp.offline.checked = true
mp.offline.scripts.OnClick(mp.offline)
ok(Cc.R.db.memberOffline and #mp.list.items == 62 + 29 + 1, "\"Show offline players\" adds who is offline: 29 of ours, 1 of theirs (got " .. #mp.list.items .. ")")
local items = mp.list.items
ok(not items[60].offline and items[61].offline and items[61].name == "Asleep Number01" and items[89].offline and items[90].name == "Aria Ashfall"
	and items[92].name == "Offline Olaf", "online first in each guild, then who is offline")
local olaf
for _, r in ipairs(mp.list.box.rows) do if r.item and r.item.name == "Offline Olaf" then olaf = r end end
ok(olaf and olaf.alpha == 0.55 and olaf.zone.text == "Offline 2 days" and olaf.level.text == 40 and olaf.rank.text == "Member",
	"greyed, with how long since: " .. tostring(olaf and olaf.zone.text))
local menus = #Cc.menus
olaf.scripts.OnClick(olaf, "LeftButton")
olaf.scripts.OnClick(olaf, "RightButton")
ok(has(Cc.prints, "Offline Olaf is offline (last online 2 days ago).") and #Cc.menus == menus, "clicking someone offline says so instead of whispering")
olaf.scripts.OnEnter(olaf)
ok(has(Cc.env.GameTooltip.tlines, "Offline, last online 2 days ago"), "and the tooltip says it")
mp.offline.checked = false
mp.offline.scripts.OnClick(mp.offline)
ok(not Cc.R.db.memberOffline and #mp.list.items == 62, "unticking hides them again")

-- Redrawing (1.12): what the others send is drawn at most every 2 seconds, and only where it
-- shows. A redraw with nothing new keeps its tables; a roster update with nothing new is no change.
do
	local draws, chests = 0, 0
	local refresh, chest = mp.Refresh, mp.RefreshChest
	mp.Refresh = function(...) draws = draws + 1 return refresh(...) end
	mp.RefreshChest = function(...) chests = chests + 1 return chest(...) end
	Advance(5)
	draws, chests = 0, 0
	for _ = 1, 20 do Cc.R.Changed("members") end   -- a burst (an online list in parts, roster updates)
	ok(draws == 0, "a change is noted, not drawn at once")
	Advance(0.1)
	ok(draws == 1, "a burst of changes is drawn once (" .. draws .. ")")
	for _ = 1, 10 do Cc.R.Changed("peer") Advance(0.5) end
	ok(draws >= 2 and draws <= 4, "changes that keep coming: at most one redraw every 2 seconds (" .. draws .. " in 5 seconds)")
	Advance(5)
	draws, chests = 0, 0
	Cc.R.Changed("gold", "Someone")
	Advance(3)
	ok(chests == 1 and draws == 0, "new gold redraws only the war chest (" .. chests .. ", " .. draws .. ")")
	Cc.R.Changed("gear", "Someone")
	Cc.R.Changed("profs")
	Advance(3)
	ok(draws == 0, "new gear redraws nothing while the gear columns are off, nor professions the Members page")
	Cc.R.db.features.gear = true
	Cc.R.Changed("gear", "Someone")
	Advance(3)
	ok(draws == 1, "new gear redraws the list while they are on")
	Cc.R.db.features.gear = false
	mp:Refresh()
	local first, dp, dps = mp.list.items[1], mp.list.box.dp, Cc.dataProviders
	mp:Refresh()
	ok(mp.list.items[1] == first and mp.list.box.dp == dp and Cc.dataProviders == dps,
		"a redraw with nothing new keeps the rows' items, and Blizzard's list keeps its list")
	mp.headers[2].scripts.OnClick(mp.headers[2])
	ok(mp.list.box.dp ~= dp and mp.list.items[1].level == 60, "a new order is a new list for it")
	Cc.R.db.memberSort.key, Cc.R.db.memberSort.desc = "guild", false
	mp:Refresh()
	mp.Refresh, mp.RefreshChest = refresh, chest

	local said = 0
	Cc.R.OnChange(function(what) if what == "members" then said = said + 1 end end)
	local CM = Cc.ns.Members
	CM.ReadOwn()
	local own = CM.Get("Nerdelandslaget II")
	local m5 = own.list[5]
	said = 0
	local _, changed = CM.ReadOwn()
	ok(said == 0 and not changed and CM.Get("Nerdelandslaget II") == own and own.list[5] == m5,
		"the roster read again with nothing new changes nothing, and makes no new tables")
	bigRoster[5][2] = bigRoster[5][2] + 1   -- a level up
	_, changed = CM.ReadOwn()
	ok(said == 1 and changed and own.list[5] == m5 and m5.level == bigRoster[5][2], "a level up is a change, said as \"members\"")
	bigRoster[5][2] = bigRoster[5][2] - 1
	bigRoster[7][4] = false   -- someone logs off
	CM.ReadOwn()
	ok(said == 2 and not CM.IsOnline("Member Number07") and #own.list == 59 and own.online == 59, "and logging off (" .. said .. ")")
	bigRoster[7][4] = true
	CM.ReadOwn()
	ok(said == 3 and CM.IsOnline("Member Number07") and CM.ClassOf("Member Number07") == "MAGE", "and on again")
	bigRoster[5][2] = bigRoster[5][2] + 1
	Cc.Fire("GUILD_ROSTER_UPDATE")
	Advance(1.5)
	ok(m5.level == bigRoster[5][2], "the game's roster update reads it, a second later")
	bigRoster[5][2] = bigRoster[5][2] - 1
	CM.ReadOwn()
	local o1 = CM.Offline()[1]
	ok(o1 and CM.Offline()[1] == o1, "who is offline is kept in the same tables too")
end

-- Guild notes cross to the other guilds (T, with who is offline); officer notes never do.
A.notes["Offline Olaf"] = "Kari sin alt / BS"
A.notes["Bjorn Ironside"] = "Tank; |cffff0000red|r"
A.officerNotes = { ["Offline Olaf"] = "secret officer stuff" }
Cc.officerNotes = { ["Member Number05"] = "trial ends friday" }
Cc.notes["Member Number07"] = "Discord: KÅRE"
Cc.ns.Members.ReadOwn()
Advance(200)
A.ns.Members.SendOffline()
Cc.ns.Members.SendOffline()
Advance(30)
local CM = Cc.ns.Members
ok(CM.NoteOf("Offline Olaf") == "Kari sin alt / BS", "a guild note crosses to the other guild, '/' and all: " .. tostring(CM.NoteOf("Offline Olaf")))
ok(CM.NoteOf("Bjorn Ironside") and not CM.NoteOf("Bjorn Ironside"):find("[|;]"), "without separators or escape codes: " .. tostring(CM.NoteOf("Bjorn Ironside")))
ok(A.ns.Members.OfficerNoteOf("Offline Olaf") == "secret officer stuff" and CM.OfficerNoteOf("Offline Olaf") == nil and not has(A.sent, "secret officer"),
	"an officer note is read in its own guild, and never sent")
ok(A.ns.Members.NoteOf("Member Number07") == "Discord: KÅRE", "both ways")
local tN = 0
for _, t in ipairs(A.sent) do if t:find("^T;") then tN = tN + 1 ok(#t <= 250, "note messages stay under 250 bytes") end end
ok(tN >= 1, "the notes go out with who is offline (" .. tN .. ")")

-- Searching the Members page: names, Discord names, guild notes; offline players too.
local function Search(text)
	mp.search.text = text
	mp.search.scripts.OnTextChanged(mp.search)
	return mp.list.items
end
local function RowFor(name)
	for _, r in ipairs(mp.list.box.rows) do if r.item and r.item.name == name then return r end end
end
local found = Search("kari")
ok(#found == 1 and found[1].name == "Offline Olaf" and found[1].offline and mp.search.hint.shown == false,
	"a search finds a guild note in another guild, offline players too (" .. #found .. ")")
ok(RowFor("Offline Olaf") and RowFor("Offline Olaf").zone.text:find("Kari sin alt / BS", 1, true), "the note shows where the zone was")
RowFor("Offline Olaf").scripts.OnEnter(RowFor("Offline Olaf"))
ok(has(Cc.env.GameTooltip.tlines, "Note: Kari sin alt / BS"), "and in the tooltip")
found = Search("ARIA")
ok(#found == 1 and found[1].name == "Aria Ashfall" and not found[1].found, "by name, whatever the case")
found = Search("bjorn_d")
ok(#found == 1 and found[1].name == "Bjorn Ironside", "by Discord name")
found = Search("kåre")
ok(#found == 1 and found[1].name == "Member Number07" and found[1].found == "Discord: KÅRE", "Æ Ø Å match whatever the case")
found = Search("trial")
ok(#found == 1 and found[1].name == "Member Number05" and RowFor("Member Number05").zone.text:find("Officer note: trial ends friday", 1, true),
	"officer notes, in our own guild")
found = Search("secret officer")
ok(#found == 0 and mp.list.empty.text:find("secret officer", 1, true), "not the other guild's officer notes; and it says nothing matched")
found = Search("")
ok(#found == 62 and mp.search.hint.shown == true, "an empty search shows the list as before")

-- A note taken away is gone at the next round.
A.notes["Offline Olaf"] = nil
Advance(200)
A.ns.Members.SendOffline()
Advance(30)
ok(CM.NoteOf("Offline Olaf") == nil and CM.NoteOf("Bjorn Ironside") ~= nil, "a note taken away is forgotten at the next round")

-- Professions.
tP.scripts.OnClick(tP)
local pp = Cc.ns.UI.pages[2]
ok(pp.shown and not mp.shown and tP.checked and not tM.checked and Cc.R.db.tab == 2, "the Professions tab shows its page")
local names = {}
for _, it in ipairs(pp.filter.root.items) do names[#names + 1] = it.text end
ok(names[1] == "All professions" and has(names, "Alchemy") and has(names, "Blacksmithing"), "the dropdown offers every known profession")
ok(#pp.list.box.dp.items == 3, "all three professions listed")
for _, it in ipairs(pp.filter.root.items) do if it.text == "Alchemy" then it.set(it.data) end end
ok(Cc.R.db.profFilter == 171 and #pp.list.box.dp.items == 1, "choosing Alchemy filters the list")
for _, it in ipairs(pp.filter.root.items) do if it.text == "All professions" then it.set(it.data) end end
local function RowOf(list, fn)
	for _, r in ipairs(list.box.rows) do if r.item and fn(r.item) then return r end end
end
local rv = pp.recipes

-- Clicking a profession shows its recipes in Riket, asking the player for them when needed.
Cc.R.db.recipes["Aria Ashfall"] = nil
Advance(25)   -- (past the time Aria waits before sending the same recipes again)
local bs = RowOf(pp.list, function(it) return it.id == 164 end)
bs.link.scripts.OnClick(bs.link, "LeftButton")
ok(rv.shown and not pp.listView.shown and rv.list.empty.text:find("Asking Aria", 1, true), "clicking a profession opens its recipes, asking the player: " .. tostring(rv.list.empty.text))
for _ = 1, 10 do   -- (the question waits its turn behind what is already being sent, such as our online list)
	if has(Cc.sent, "W;Aria Ashfall;164") then break end
	Advance(0.5)
end
ok(has(Cc.sent, "W;Aria Ashfall;164"), "the question goes out")
Advance(3)
local ritems = rv.list.items
ok(#ritems == 40 and ritems[1].name == "Bronze Thing 01" and ritems[40].name == "Copper Thing 38", "the answer fills the list, A to Z (" .. #ritems .. ")")
ok(rv.title.text:find("Blacksmithing 250/300", 1, true) and rv.title.text:find("40 recipes", 1, true), "the title: who, profession, skill, how many: " .. tostring(rv.title.text))
local r1 = rv.list.box.rows[1]
ok(r1.name.text == "Bronze Thing 01", "a row shows the recipe's name")
rv.search.text = "copper"
rv.search.scripts.OnTextChanged(rv.search)
ok(#rv.list.items == 20 and rv.search.hint.shown == false, "the search box filters by name")
rv.search.text = "nothing like this"
rv.search.scripts.OnTextChanged(rv.search)
ok(#rv.list.items == 0 and rv.list.empty.text:find("No recipes match", 1, true), "and says when nothing matches")
rv.search.text = ""
rv.search.scripts.OnTextChanged(rv.search)
r1 = rv.list.box.rows[1]
r1.scripts.OnEnter(r1)
ok(Cc.env.GameTooltip.tlines[1] == "spell " .. r1.item.id and has(Cc.env.GameTooltip.tlines, "Click to ask Aria to make it"), "its tooltip is the recipe's, with what a click does")
Cc.insertedAll = {}
r1.scripts.OnClick(r1, "LeftButton")
ok(Cc.tellTo == "Aria Ashfall" and Cc.inserted == "Can you make |cff71d5ff|Hspell:" .. r1.item.id .. ":0|h[Bronze Thing 01]|h|r?", "a click whispers Aria: can you make it? " .. tostring(Cc.inserted))
Cc.tellTo, Cc.shift = nil, true
r1.scripts.OnClick(r1, "LeftButton")
Cc.shift = false
ok(Cc.tellTo == nil and Cc.inserted == "|cff71d5ff|Hspell:" .. r1.item.id .. ":0|h[Bronze Thing 01]|h|r", "shift-click puts the recipe in chat")

-- Riket never opens the game's profession window: one opened from an addon stays blank.
ok(rv.game == nil, "no \"Open in game\" button any more")
rv.back.scripts.OnClick(rv.back)
ok(not rv.shown and pp.listView.shown and #pp.list.items == 3, "Back returns to everyone's professions")

-- Our own recipes: no asking, no whispering.
local mineRow = RowOf(pp.list, function(it) return it.me end)
mineRow.scripts.OnClick(mineRow, "LeftButton")
ok(rv.shown and #rv.list.items == 600 and not has(Cc.sent, "W;Cato Cobalt"), "our own profession shows our recipes, with no question")
Cc.tellTo = nil
rv.list.box.rows[1].scripts.OnClick(rv.list.box.rows[1], "LeftButton")
ok(Cc.tellTo == nil, "and a click on our own recipe whispers nobody")
rv.back.scripts.OnClick(rv.back)

-- Someone online with an older Riket: no answer, and it says so.
Cc.R.db.crafters["Old Smith"] = { guild = "Nerdelandslaget", class = "WARRIOR", level = 60, t = now, profs = { [164] = { rank = 200, max = 300 } }, links = {} }
Cc.R.peers["Old Smith"] = { guild = "Nerdelandslaget", t = now, version = "1.4.2" }
pp:Refresh()
local old = RowOf(pp.list, function(it) return it.name == "Old Smith" end)
old.scripts.OnClick(old, "LeftButton")
ok(rv.list.empty.text:find("Asking Old", 1, true), "asking someone with an older Riket")
Advance(9)
ok(rv.list.empty.text:find("No answer from Old", 1, true) and rv.list.empty.text:find("1.4.4", 1, true), "no answer: it says they may need to update: " .. tostring(rv.list.empty.text))
rv.back.scripts.OnClick(rv.back)

-- Offline players are hidden; their recipes show if Riket has heard them, with no question.
Cc.R.db.crafters["Emo Lock"] = { guild = "Nerdelandslaget", class = "WARLOCK", level = 40, t = now - 3600,
	profs = { [197] = { rank = 100, max = 150 } }, links = { [197] = "|cffffd000|Htrade:Player-1-EMO:3908:197|h[Tailoring]|h|r" } }
Cc.R.db.crafters["Quiet Smith"] = { guild = "Nerdelandslaget", class = "WARRIOR", level = 30, t = now - 3600, profs = { [164] = { rank = 50, max = 75 } }, links = {} }
Cc.R.db.recipes["Emo Lock"] = { [197] = { s = (Pc.Encode({ 2660, 2667, 2674 })), n = 3, t = now - 2 * 86400 } }
pp:Refresh()
local names2 = {}
for _, it in ipairs(pp.list.items) do names2[#names2 + 1] = it.name end
ok(not has(names2, "Emo Lock") and not has(names2, "Quiet Smith"), "an offline player's professions are hidden")
pp.offline.checked = true
pp.offline.scripts.OnClick(pp.offline)
local emo = RowOf(pp.list, function(it) return it.name == "Emo Lock" end)
ok(Cc.R.db.profOffline and emo and emo.item.online == false and emo.alpha == 0.55 and emo.name.text:find("(offline)", 1, true), "\"Show offline players\" shows them, greyed")
local sentBefore = #Cc.sent
emo.scripts.OnClick(emo, "LeftButton")
local askedEmo = false
for i = sentBefore + 1, #Cc.sent do if Cc.sent[i]:find("^W;Emo Lock") then askedEmo = true end end
ok(#rv.list.items == 3 and not askedEmo and rv.title.text:find("heard 2d ago", 1, true), "an offline player's recipes, as last heard, without asking: " .. tostring(rv.title.text))
rv.back.scripts.OnClick(rv.back)
local quiet = RowOf(pp.list, function(it) return it.name == "Quiet Smith" end)
quiet.scripts.OnClick(quiet, "LeftButton")
ok(#rv.list.items == 0 and rv.list.empty.text:find("Quiet is offline, and Riket hasn't seen", 1, true), "someone offline whose recipes nobody has heard: it says so")
rv.back.scripts.OnClick(rv.back)
emo = RowOf(pp.list, function(it) return it.name == "Emo Lock" end)
Cc.shift = true
emo.link.scripts.OnClick(emo.link, "LeftButton")
Cc.shift = false
ok(Cc.inserted and Cc.inserted:find("Tailoring", 1, true) and not rv.shown, "shift-click on a profession link still puts it in chat")
emo.scripts.OnClick(emo, "RightButton")
local pm = Cc.menus[#Cc.menus]
ok(pm.items[1].title == "Emo Lock" and pm.items[2].text == "Show recipes" and pm.items[3].text == "Whisper" and #pm.items == 3, "right-click: recipes and whisper, not the game's window")
pp.offline.checked = false
pp.offline.scripts.OnClick(pp.offline)
local emoShown = false
for _, it in ipairs(pp.list.items) do if it.name == "Emo Lock" then emoShown = true end end
ok(not Cc.R.db.profOffline and not emoShown, "and unticking hides them again")
Cc.R.db.crafters["Old Smith"], Cc.R.peers["Old Smith"] = nil, nil
pp:Refresh()

-- The rogues' poisons window has a name, not "#40"; and the recipe search finds who can make what.
do
	local getInfo = Cc.env.C_SkillInfo.GetSkillLineInfoByID
	Cc.env.C_SkillInfo.GetSkillLineInfoByID = function(id) if id == 40 then return { name = "" } end return getInfo(id) end
	ok(Pc.Name(40) == "Poisons", "skill line 40 is called Poisons, not #40: " .. tostring(Pc.Name(40)))
	Cc.env.C_SkillInfo.GetSkillLineInfoByID = getInfo

	RECIPE_NAMES[10001] = "Elixir of Thing 01"   -- one of Cato's own
	local s = pp.search
	local function Find(q)
		s.text = q
		s.scripts.OnTextChanged(s)
		return pp.hits.items
	end
	local hits = Find("THING 01")
	ok(pp.found.shown and not pp.normal.shown and s.hint.shown == false, "a recipe search shows its results in place of the list")
	ok(not Cc.R.db.profOffline and #hits == 2 and hits[1].crafter == "Aria Ashfall" and hits[2].me, "it finds who online can make it, whatever the case, not who is offline (" .. #hits .. ")")
	local emoRec = Cc.R.db.recipes["Emo Lock"][197]
	local emoS = emoRec.s
	emoRec.s = (Pc.Encode({ 2660, 2667, 2674, 2660 + 45 * 7 }))   -- Bronze Thing 45: only Emo, who is offline, has it
	hits = Find("thing 45")
	ok(#hits == 0 and pp.hits.empty.text:find("Nobody online", 1, true) and pp.hits.empty.text:find("Show offline players", 1, true),
		"only someone offline has it: it says so, and how to see them: " .. tostring(pp.hits.empty.text))
	pp.offline.checked = true
	pp.offline.scripts.OnClick(pp.offline)
	hits = pp.hits.items
	ok(#hits == 1 and hits[1].crafter == "Emo Lock" and hits[1].offline, "\"Show offline players\" shows them in the search too")
	emoRec.s = emoS
	hits = Find("THING 01")
	ok(#hits == 3 and hits[1].name == "Bronze Thing 01" and hits[1].crafter == "Aria Ashfall" and hits[2].crafter == "Emo Lock" and hits[2].offline
		and hits[3].name == "Elixir of Thing 01" and hits[3].me, "it finds everyone who can make it, whatever the case, A to Z, online first (" .. #hits .. ")")
	local aria, emo = RowOf(pp.hits, function(it) return it.crafter == "Aria Ashfall" end), RowOf(pp.hits, function(it) return it.crafter == "Emo Lock" end)
	ok(aria.recipe.text == "Bronze Thing 01" and aria.prof.text:find("Blacksmithing", 1, true) and aria.prof.text:find("250/300", 1, true) and aria.guild.text:find("Nerdelandslaget", 1, true),
		"a row: the recipe, who, their guild, their profession and skill")
	ok(emo.alpha == 0.55 and emo.name.text:find("(offline)", 1, true), "offline crafters show too, greyed")
	Cc.tellTo, Cc.inserted = nil, nil
	aria.scripts.OnClick(aria, "LeftButton")
	ok(Cc.tellTo == "Aria Ashfall" and Cc.inserted and Cc.inserted:find("Can you make", 1, true) and Cc.inserted:find("Bronze Thing 01", 1, true), "a click asks the crafter to make it")
	Cc.tellTo = nil
	emo.scripts.OnClick(emo, "LeftButton")
	ok(Cc.tellTo == nil and has(Cc.prints, "Emo Lock is offline."), "a click on someone offline says so, and whispers nobody")
	Cc.shift = true
	emo.scripts.OnClick(emo, "LeftButton")
	Cc.shift = false
	ok(Cc.inserted == "|cff71d5ff|Hspell:2667:0|h[Bronze Thing 01]|h|r", "shift-click puts the recipe in chat")
	aria.scripts.OnEnter(aria)
	ok(has(Cc.env.GameTooltip.tlines, "Click to ask Aria to make it") and has(Cc.env.GameTooltip.tlines, "Right-click for more"), "its tooltip says what the clicks do")
	aria.scripts.OnClick(aria, "RightButton")
	local m = Cc.menus[#Cc.menus]
	ok(m.items[1].title == "Aria Ashfall" and m.items[2].text == "Show recipes", "right-click: their recipes and a whisper")
	Cc.R.db.profFilter = 171
	hits = Find("thing 01")
	ok(#hits == 1 and hits[1].me, "the profession filter holds for the search too")
	Cc.R.db.profFilter = 0
	hits = Find("nothing like this")
	ok(#hits == 0 and pp.hits.empty.text:find("nothing like this", 1, true), "it says when nobody has it")
	pp.offline.checked = false
	pp.offline.scripts.OnClick(pp.offline)
	Find("")
	ok(pp.normal.shown and not pp.found.shown and #pp.list.items > 0 and s.hint.shown == true, "an empty search gives the list back")
	RECIPE_NAMES[10001] = nil
end

-- Discord, for a player whose rank can't edit notes.
tD.scripts.OnClick(tD)
local dpc = Cc.ns.UI.pages[3]
ok(dpc.shown and dpc.input.text == "cato_dc" and dpc.state.text:find("Riket is on", 1, true), "the Discord tab shows the name and that Riket is on")
ok(dpc.noteBtn.enabled == false and dpc.noteInfo.text:find("can't edit", 1, true), "where the rank can't edit notes, it says so")

-- The window's own tabs and ours.
host.RosterTab.scripts.OnClick(host.RosterTab)
ok(not panel.shown and not tD.checked, "the window's own tab takes Riket away")
host.ChatTab.checked = true
tP.scripts.OnClick(tP)
ok(panel.shown and tP.checked and host.ChatTab.checked == false, "a Riket tab brings its page back")
tP.scripts.OnClick(tP)
ok(not panel.shown and not tP.checked and host.ChatTab.checked == true, "and clicking it again gives the window back as it was")

-- The guild chat, merged.
local mf = host.Chat.MessageFrame
local CO = Cc.ns.UI.CO
local merged = rawget(CO.smf, "lines") or {}
ok(CO.box.shown and mf.alpha == 0 and CO.box.parent == host.Chat, "the merged chat takes the guild chat's place")
local iNL, iOwn, iSilent = find(merged, "Hello from NL"), find(merged, "Hei fra NL II"), find(merged, "silent")
ok(iNL and iOwn and iSilent and iNL < iOwn and iOwn < iSilent, "both guilds' lines, in time order")
ok(has(merged, "|cffffd100[Nerdelandslaget]|r |Hplayer:Aria Ashfall|h["), "the other guild's lines carry its name")
ok(merged[iOwn] and merged[iOwn]:find("^|cffffd100%[Nerdelandslaget II%]|r |Hplayer:Cato Cobalt|h%[|c") ~= nil, "our own lines carry our guild's name too (1.12.3), name in class colour: " .. tostring(merged[iOwn]))
A.env.C_ChatInfo.SendChatMessage("live from NL", "GUILD")
Advance(5)
merged = rawget(CO.smf, "lines")
ok(merged[#merged]:find("live from NL", 1, true), "a new line from the other guild comes in at the bottom")
local n = #merged
Cc.env.C_ChatInfo.SendChatMessage("live from NL II", "GUILD")
Advance(1)
merged = rawget(CO.smf, "lines")
ok(#merged == n + 1 and merged[#merged]:find("live from NL II", 1, true), "our own new line comes once, from the game's message")
host:SelectStream(GUILD_CLUB, OFFICER_STREAM)
ok(not CO.box.shown and mf.alpha == 1, "officer chat stays the window's own")
host:SelectStream(GUILD_CLUB, GUILD_STREAM)
ok(CO.box.shown and mf.alpha == 0 and has(rawget(CO.smf, "lines"), "live from NL II"), "back on guild chat it's merged again")
host:SelectClub(OTHER_CLUB)
ok(not tM.shown and not tL.shown and not CO.box.shown and mf.alpha == 1, "another community: no Riket tabs, and its own chat")
host:SelectClub(GUILD_CLUB)
ok(tM.shown and CO.box.shown, "back on the guild: tabs and merged chat return")
-- Links in the merged chat: safe ones open, a profession's goes to Riket, the rest are left
-- to the normal chat window (opening the game's windows from an addon spoils them).
local click = CO.smf.scripts.OnHyperlinkClick
Cc.opened = nil
click(CO.smf, "item:19019::::::::60:::::", "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r", "LeftButton")
ok(Cc.opened == "item:19019::::::::60:::::", "an item link opens as usual")
Cc.opened = nil
click(CO.smf, "achievement:6:Player-1:0:0:0:0:0:0:0:0", "|cffffff00|Hachievement:6:Player-1:0:0:0:0:0:0:0:0|h[Level 10]|h|r", "LeftButton")
ok(Cc.opened == nil and has(Cc.prints, "click that link in your normal chat window"), "an achievement link isn't opened from Riket's chat, and it says where to click it")
Cc.R.db.profFilter = 0
click(CO.smf, "trade:Player-1-ABC:2259:171", "|cffffd000|Htrade:Player-1-ABC:2259:171|h[Alchemy]|h|r", "LeftButton")
ok(Cc.opened == nil and Cc.R.db.profFilter == 171 and Cc.ns.UI.pages[2].shown and has(Cc.prints, "profession links don't open"), "a profession link opens Riket's professions for it, never the game's window")
Cc.R.db.profFilter = 0
Cc.ns.UI.Open(1)
host.ChatTab.scripts.OnClick(host.ChatTab)
host:SelectStream(GUILD_CLUB, GUILD_STREAM)
host:SetDisplayMode("MINIMIZED")
ok(not tM.shown and not tL.shown, "the small chat-only mode has no Riket tabs")
host:SetDisplayMode("CHAT")
ok(tM.shown, "full size brings them back")

-- Closing and toggling.
Cc.ns.UI.Open(2)
host:Hide()
ok(not panel.shown and not tP.checked and not CO.box.shown and mf.alpha == 1, "closing the guild window closes Riket and gives back its chat")
Cc.ns.UI.Open(1)
ok(host.shown and panel.shown and tM.checked, "/riket members opens it again")
Cc.ns.UI.Toggle()
ok(not host.shown and not panel.shown, "toggling closes the guild window")

-- Minimap button and the addon list entry.
local MB = Cc.env.NLRiketMapButton
MB.scripts.OnEnter(MB)
ok(has(Cc.env.GameTooltip.tlines, "Made by Neophyte"), "the minimap tooltip carries the credit")
MB.scripts.OnClick(MB, "RightButton")
local mm = Cc.menus[#Cc.menus]
ok(mm.items[1].title == "Nerdelandslaget: Riket" and mm.items[2].text == "Members" and mm.items[4].text == "Discord", "the minimap menu reaches the three pages")
MB.scripts.OnClick(MB, "LeftButton")
ok(host.shown and panel.shown, "the minimap button opens Riket in the guild window")
ok(type(Cc.env.NLRiket_OnAddonCompartmentClick) == "function" and type(Cc.env.NLRiket_OnAddonCompartmentEnter) == "function", "the addon list entry has its functions")

-- /riket check, and errors said out loud.
ok(not has(Cc.prints, "in the guild window:"), "no errors in the guild window: " .. tostring(Cc.prints[find(Cc.prints, "in the guild window:") or 0]))
Cc.env.SlashCmdList.NLRIKET("check")
ok(has(Cc.prints, "its tabs: ChatTab, RosterTab, GuildBenefitsTab, GuildInfoTab") and has(Cc.prints, "Riket's tabs under GuildBenefitsTab, shown true"), "/riket check tells what it sees")
local r = Cc.ns.UI.Safe("test something", function() error("boom") end)
ok(r == nil and has(Cc.prints, "couldn't test something in the guild window") and Cc.ns.UI.J.lastError:find("boom", 1, true), "an error in the guild window is said in chat, not swallowed")
local okSlash = pcall(function() Cc.env.SlashCmdList.NLRIKET("status") Cc.env.SlashCmdList.NLRIKET("help") end)
ok(okSlash, "/riket status and help work")

-- Outside the nerd guilds: no tabs, nothing to open.
D.ns.UI.Open(1)
ok(has(D.prints, "Riket is for the guilds") and not D.env.NLRiketFrame, "outside the network /riket just says so")
D.env.ToggleGuildFrame()
ok(D.env.NLRiketTabMembers and D.env.NLRiketTabMembers.shown == false, "and the guild window has no Riket tabs")

---------------------------------------------------------------------------
-- A newcomer: nothing until the Discord name is set, in the Discord tab
---------------------------------------------------------------------------

local N = Client("Nora Nyhet", "Nerdelandslaget", { discord = false, canEdit = true })
Advance(30)
ok(not N.R.ready and N.R.waiting and #N.sent == 0, "without a Discord name Riket stays off and sends nothing")
ok(N.popups[1] and N.popups[1].which == "NLRIKET_DISCORD", "the login points to the Discord tab")
N.env.StaticPopupDialogs.NLRIKET_DISCORD.OnAccept()
local Nhost, Npanel = N.env.CommunitiesFrame, N.env.NLRiketFrame
ok(Nhost and Nhost.shown and Npanel and Npanel.shown and N.R.db.tab == 3 and N.env.NLRiketTabDiscord.checked, "its button opens the guild window on the Discord tab")
N.env.NLRiketTabMembers.scripts.OnClick(N.env.NLRiketTabMembers)
ok(N.R.db.tab == 3 and N.env.NLRiketTabDiscord.checked and not N.env.NLRiketTabMembers.checked, "the other tabs wait for the Discord name")
local dp = N.ns.UI.pages[3]
ok(dp.state.text:find("Riket is off", 1, true) and not N.ns.UI.CO.box.shown, "the Discord tab says Riket is off, and the chat isn't merged yet")
dp.input.text = "x"
dp.save.scripts.OnClick(dp.save)
ok(not N.R.Discord() and dp.state.text:find("two letters", 1, true), "one letter is refused")
dp.input.text = "  nora|nyhet  "
dp.input.scripts.OnEnterPressed(dp.input)
ok(N.R.Discord() == "noranyhet", "Enter saves it, trimmed and cleaned: " .. tostring(N.R.Discord()))
Advance(5)
ok(N.R.ready and has(N.sent, ";noranyhet"), "setting it starts Riket")
ok(N.ns.UI.CO.box.shown, "and merges the guild chat")
dp:Refresh()
ok(dp.note.text:find("(empty)", 1, true) and dp.noteBtn.enabled == true, "her rank may edit notes: the button is on")
dp.noteBtn.scripts.OnClick(dp.noteBtn)
ok(N.noteSet and N.noteSet.text == "noranyhet" and N.noteSet.public == true and N.noteSet.guid == "Player-1-Nora Nyhet", "the button writes her public guild note")
Advance(3)
ok(dp.note.text:find("noranyhet", 1, true) and dp.noteBtn.enabled == false and dp.noteInfo.text:find("holds", 1, true), "and the tab then shows it there")
dp.show.checked = false
dp.show.scripts.OnClick(dp.show)
ok(N.R.db.toChatFrame == false, "the chat window setting lives in the Discord tab")
N.env.NLRiketTabMembers.scripts.OnClick(N.env.NLRiketTabMembers)
ok(N.R.db.tab == 1 and N.env.NLRiketTabMembers.checked, "with the name set, the other tabs open")
ok(not has(N.prints, "in the guild window:"), "no errors for the newcomer")

---------------------------------------------------------------------------
-- Forever's names: the game gives us only "Aria", everyone else sees "Aria Ashfall"
---------------------------------------------------------------------------

ok(A.env.UnitName("player") == "Aria" and A.R.Me() == "Aria Ashfall" and Cc.R.Me() == "Cato Cobalt", "our whole name: by our GUID in the roster (Aria), or by our own hello coming back (Cato, not in his test roster)")
ok(A.R.db.crafters["Aria"] == nil and A.R.db.crafters["Aria Ashfall"] ~= nil, "our professions are kept once, under our whole name")
local mine = 0
for _, row in ipairs(A.ns.Prof.Rows(0)) do if row.name:find("^Aria") then mine = mine + 1 end end
ok(mine == 2, "and listed once each, as ours (got " .. mine .. ")")
local G = Client("Gro Gullsmed", "Nerdelandslaget", { noGuid = true, roster = { { "Gro Gullsmed", 30, "WARRIOR", true }, { "Groa Stein", 20, "MAGE", true } } })
Advance(15)
ok(G.R.Me() == "Gro Gullsmed", "without GUIDs: the only roster name that starts with ours (\"Groa Stein\" doesn't)")
local Hh = Client("Hans Hval", "Nerdelandslaget", { noGuid = true, roster = { { "Hans Hval", 30, "WARRIOR", true }, { "Hans Hogg", 20, "MAGE", true } } })
Advance(15)
ok(Hh.R.Me() == "Hans Hval", "two roster names start with ours: our own hello coming back tells which (got " .. tostring(Hh.R.Me()) .. ")")
ok(Hh.R.db.discords["Hans"] == nil and Hh.R.db.discords["Hans Hval"] == "hans_dc", "and nothing stays under the short name")
Hh.R.db.gold["Hans"] = { g = "Nerdelandslaget", c = 5000000, t = Hh.env.time() }   -- (kept before the whole name was known)
Hh.R.fullName = nil
Hh.R.LearnName("Hans Hval")
Hh.money = 5000000
local hhSum, hhN = Hh.R.GoldTotal()
ok(Hh.R.db.gold["Hans"] == nil and Hh.R.db.gold["Hans Hval"] and Hh.R.db.gold["Hans Hval"].c == 5000000,
	"our gold too: kept once, under our whole name")
local hhMine = 0
for name in pairs(Hh.R.db.gold) do if name:find("^Hans") and name ~= "Hans Hogg" then hhMine = hhMine + 1 end end
ok(hhMine == 1, "so the war chest counts ours once, not twice (got " .. hhMine .. ", sum " .. hhSum .. " from " .. hhN .. ")")
Hh.money = nil   -- (back to none, so the others' war chest below isn't changed by Hans)
Hh.R.GoldTotal()

---------------------------------------------------------------------------
-- Guild chat text the game only hands addons as a protected code
---------------------------------------------------------------------------

local K = Client("Kari Kode", "Nerdelandslaget II", { protectedChat = true, class = "MAGE" })
Advance(15)
K.ns.UI.Open(3)
host = K.env.CommunitiesFrame
host.RosterTab.scripts.OnClick(host.RosterTab)   -- (back to the window's own view, its guild chat)
local sentBefore = #K.sent
K.env.C_ChatInfo.SendChatMessage("secret plans", "GUILD")
Advance(3)
local kLines = rawget(K.ns.UI.CO.smf, "lines") or {}
ok(K.ns.UI.CO.box.shown and has(kLines, "|Kw") and not has(kLines, "||Kw"), "the game's protected text goes to the merged chat as the game gave it, for it to draw")
local relayed = false
for i = sentBefore + 1, #K.sent do if K.sent[i]:find("^C;") then relayed = true end end
ok(not relayed, "it is not passed to the other guilds, where it would mean nothing")
ok(has(K.prints, "hides guild chat text from addons"), "and Riket says so once")
ok(K.env.NLRiketTabSuitelfg == nil, "without Xnik's addon there is no Dungeon Finder tab")
ok(K.env.NLRiketFrame.strata == "HIGH", "Riket's panel lies a layer above the guild window, so its chat box doesn't show through")
ok(K.ns.UI.CO.ourBar and K.ns.UI.CO.ourBar.template == "MinimalScrollBar" and K.ns.UI.CO.ourBar.points[1][1] == "TOP", "the merged chat's scroll bar is the thin one, centred in the window's bar's place")

-- A game that doesn't say when someone was last online: they show as just "Offline".
local L = Client("Lise Lang", "Nerdelandslaget", { roster = { { "Lise Lang", 60, "WARRIOR", true }, { "Quiet Quinn", 30, "MAGE", false } } })
L.env.GetGuildRosterLastOnline = nil
Advance(15)
L.R.db.memberOffline = true
L.ns.UI.Open(1)
local qrow
for _, r in ipairs(L.ns.UI.pages[1].list.box.rows) do if r.item and r.item.name == "Quiet Quinn" then qrow = r end end
ok(qrow and qrow.item.unknown and qrow.zone.text == "Offline", "without the game's last-online time, someone offline shows as just \"Offline\"")
qrow.scripts.OnClick(qrow, "LeftButton")
ok(has(L.prints, "Quiet Quinn is offline.") and not has(L.prints, "Quiet Quinn is offline (last"), "and clicking says only that")

---------------------------------------------------------------------------
-- Promoting: a captain or higher promotes ferskinger online with a guild note to spiller
---------------------------------------------------------------------------

local PROMO_RANKS = { [0] = "Sjef", "Kaptein", "Spiller", "Fersking" }
local KP = Client("Kaia Kaptein", "Nerdeskolen", { rankIndex = 1, ranks = PROMO_RANKS, canPromote = true, roster = {
	{ "Kaia Kaptein", 60, "WARRIOR", true, 1, "Kaptein", "kaia_dc" },
	{ "Ny Spiller", 12, "MAGE", true, 3, "Fersking", "nyspiller" },
	{ "Annen Ny", 14, "MAGE", true, 3, "Fersking", "annen_dc" },
	{ "Uten Note", 10, "MAGE", true, 3, "Fersking", "   " },
	{ "Bare Proff", 15, "MAGE", true, 3, "Fersking", "Ench/Tailor 300" },
	{ "Proff Navn", 16, "MAGE", true, 3, "Fersking", "BS/LW - Ola" },
	{ "Borte Bort", 20, "MAGE", false, 3, "Fersking", "borte" },
	{ "Gammel Spiller", 60, "MAGE", true, 2, "Spiller", "gammel" } } })
Advance(30)
local PRm = KP.ns.Promote
local plan = PRm.Plan()
ok(plan.allowed and plan.steps == 1 and table.concat(plan.list, ",") == "Annen Ny,Ny Spiller,Proff Navn",
	"ferskinger online with a name in the note, and only them (not \"Ench/Tailor 300\"): " .. table.concat(plan.list, ","))
local NH = KP.ns.Promote.NoteHasName
local noName = { "", "   ", "Ench", "BS", "bs", "LW 300", "Alch/Herb", "alchherb", "AlchHerb", "Leatherworking + Skinning", "Ench & Tailor",
	"First Aid 300", "Gruvedrift og smed", "Lær/flå", "LÆR", "JCs", "Prof: BS/Mining", "discord", "Engi (gnomish)", "Herbalism 300/300",
	"Tailor, Enchanter", "BSLW", "max cooking + fishing", "Skinning/LW 375", "alch transmute master", "Mining - 300 - Smelting",
	"Tank", "healer", "Healz", "Mage", "Resto druid", "Prot pala / BS", "DK tank", "DPS", "dps'er", "Shammy healer", "Lock 60",
	"Hunter (huntard)", "Prest og healer", "Kriger", "Tanking + Healing", "mage/alch", "Warrior DPS", "Holy priest", "Feral",
	"Main: mage", "alt", "Healers", "tanky", "Rogue/Combat", "Mage alt", "PvP warlock", "Kokken", "Raider", "Ench - healer - alt" }
local bad = {}
for _, n in ipairs(noName) do if NH(n) then bad[#bad + 1] = n end end
ok(#bad == 0, "professions alone are no name: " .. table.concat(bad, " | "))
local withName = { "Kalle", "kalle_99", "Ench - Kalle", "Alch (Kristian)", "nyspiller", "annen_dc", "BS/Mining - Ola", "Lærke", "Øystein",
	"Minna", "Herbert", "Engelbert", "Tina", "Faen", "Desmond", "Lars", "LW - Mats", "Tank - Kalle", "Healer Ola", "Mage (Kristian)",
	"Rogers", "Engen", "Warren", "Brewer", "Banks", "Magnus", "Shamir", "Dev", "Holmen", "Elena", "Tankred", "Monica", "Prestegard", "Pål" }
bad = {}
for _, n in ipairs(withName) do if not NH(n) then bad[#bad + 1] = n end end
ok(#bad == 0, "a name, with or without professions, counts: " .. table.concat(bad, " | "))
KP.ns.UI.Open(1)
local pbtn = KP.env.NLRiketPromoteButton
ok(pbtn and pbtn.shown and pbtn.text == "Promote to Spiller (3)" and pbtn.enabled ~= false and pbtn.template:find("SecureActionButtonTemplate", 1, true),
	"a captain sees a secure button on the Members page: " .. tostring(pbtn and pbtn.text))
ok(pbtn.parent ~= KP.env.NLRiketFrame and pbtn.strata == "DIALOG", "it belongs to no frame of Riket's, so nothing of Riket's gets locked in combat")
pbtn.scripts.PreClick(pbtn, "LeftButton", false)
ok(pbtn.attrs.type == "macro" and pbtn.attrs.macrotext == "/gpromote Annen Ny\n/gpromote Ny Spiller\n/gpromote Proff Navn", "the click runs /gpromote for each: " .. tostring(pbtn.attrs.macrotext))
ok(has(KP.prints, "promoting Annen Ny, Ny Spiller, Proff Navn to Spiller."), "and says who")
pbtn.scripts.OnEnter(pbtn)
ok(has(KP.env.GameTooltip.tlines, "Annen Ny, Ny Spiller, Proff Navn"), "its tooltip names them")
KP.env.C_GuildInfo.IsGuildRankAssignmentAllowed = function(guid, order) return not (guid == "Player-1-Ny Spiller" and order == 3) end
ok(table.concat(PRm.Plan().list, ",") == "Annen Ny,Proff Navn", "someone the game says can't get that rank is left out")
KP.env.C_GuildInfo.IsGuildRankAssignmentAllowed = nil
local m2 = PRm.Macro({ list = { "Aa Bb" }, steps = 2 })
ok(m2 == "/gpromote Aa Bb\n/gpromote Aa Bb", "a rank between them: one /gpromote for each step")
local many = {}
for i = 1, 30 do many[i] = ("Fersk Nummer%02d"):format(i) end
local m3, done3 = PRm.Macro({ list = many, steps = 1 })
ok(#m3 <= 255 and #done3 > 5 and #done3 < 30, "a macro holds 255 characters: the rest wait for the next click (" .. #done3 .. " now)")
KP.rankIndex = 2
PRm.Update()
ok(not pbtn.shown and not PRm.Plan().allowed, "a spiller doesn't get the button")
KP.rankIndex = nil
PRm.Update()
ok(pbtn.shown, "a captain again does")
KP.combat = true
KP.Fire("PLAYER_REGEN_DISABLED")
pbtn.attrs.macrotext = "untouched"
pbtn.scripts.PreClick(pbtn, "LeftButton", false)
PRm.Update()
ok(not pbtn.shown and pbtn.attrs.macrotext == "untouched", "in combat it hides and nothing on it changes")
KP.combat = false
KP.Fire("PLAYER_REGEN_ENABLED")
ok(pbtn.shown, "and comes back after")
KP.env.NLRiketTabProfessions.scripts.OnClick(KP.env.NLRiketTabProfessions)
ok(not pbtn.shown, "only on the Members page")
KP.ns.UI.Open(1)
KP.env.CommunitiesFrame:Hide()
ok(not pbtn.shown, "and not once the guild window closes")
ok(Cc.env.NLRiketPromoteButton == nil, "a guild without those ranks never gets the button")

-- Riket's admin (Sexy Neophyte) sees the button everywhere; without the rank a click only says so.
local SN = Client("Sexy Neophyte", "Nerdeskolen", { rankIndex = 2, ranks = PROMO_RANKS, canPromote = true, roster = {
	{ "Sexy Neophyte", 60, "WARRIOR", true, 2, "Spiller", "neophyte" },
	{ "Ny Spiller", 12, "MAGE", true, 3, "Fersking", "nyspiller" } } })
Advance(30)
ok(SN.R.Me() == "Sexy Neophyte" and SN.ns.Promote.IsAdmin() and not KP.ns.Promote.IsAdmin(), "Sexy Neophyte is the admin, nobody else")
SN.ns.UI.Open(1)
local sbtn = SN.env.NLRiketPromoteButton
ok(sbtn and sbtn.shown and sbtn.text == "Promote to Spiller" and sbtn.enabled ~= false, "the admin sees the button though he is only a spiller")
sbtn.scripts.OnEnter(sbtn)
ok(has(SN.env.GameTooltip.tlines, "You don't have the rank for this in Nerdeskolen: only Kaptein and higher can promote."), "its tooltip says why it won't work")
sbtn.scripts.PreClick(sbtn, "LeftButton", false)
ok(sbtn.attrs.macrotext == "" and has(SN.prints, "you don't have the rank for this in Nerdeskolen: only Kaptein and higher can promote. Nothing was done."),
	"a click says he doesn't have the rank, and runs nothing: " .. tostring(SN.prints[#SN.prints]))
SN.rankIndex = 1
sbtn.scripts.PreClick(sbtn, "LeftButton", false)
SN.ns.Promote.Update()
ok(sbtn.attrs.macrotext == "/gpromote Ny Spiller" and sbtn.text == "Promote to Spiller (1)", "with the rank it promotes, like for anyone")
SN.rankIndex = nil
local SN2 = Client("Sexy Neophyte", "Nerdelandslaget II", { rankIndex = 3, roster = { { "Sexy Neophyte", 60, "WARRIOR", true, 3, "Member", "neophyte" } } })
Advance(30)
SN2.ns.UI.Open(1)
local sbtn2 = SN2.env.NLRiketPromoteButton
sbtn2.scripts.PreClick(sbtn2, "LeftButton", false)
ok(sbtn2.shown and sbtn2.attrs.macrotext == "" and has(SN2.prints, "Nerdelandslaget II has no ranks Kaptein, Spiller and Fersking, so there is nobody to promote. Nothing was done."),
	"in a guild without those ranks too: it says so and does nothing")
ok(not has(KP.prints, "in the guild window:"), "no errors: " .. tostring(KP.prints[find(KP.prints, "in the guild window:") or 0]))

---------------------------------------------------------------------------
-- Removing from the guild: a red cross after the name, shift-click removes
---------------------------------------------------------------------------

local function MemberRow(c, who)
	for _, r in ipairs(c.ns.UI.pages[1].list.box.rows) do if r.item and r.item.name == who then return r end end
end
local function Crossed(c)
	local out = {}
	for _, r in ipairs(c.ns.UI.pages[1].list.box.rows) do
		if r.item and r.kick and r.kick.shown then out[#out + 1] = r.item.name end
	end
	table.sort(out)
	return table.concat(out, ",")
end
table.insert(KP.opts.roster, { "Store Sjef", 60, "WARRIOR", true, 0, "Sjef", "sjef" })
KP.opts.canRemove = true
KP.R.db.memberOffline = true
KP.ns.Members.ReadOwn()
KP.ns.UI.Open(1)
KP.ns.UI.pages[1]:Refresh()
local crossed = Crossed(KP)
ok(crossed == "Annen Ny,Bare Proff,Borte Bort,Gammel Spiller,Ny Spiller,Proff Navn,Uten Note",
	"a captain who may remove gets the cross on everyone in the guild below her, offline too, and not on herself, the boss or other guilds: " .. crossed)
local nyRow = MemberRow(KP, "Ny Spiller")
nyRow.kick.scripts.OnEnter(nyRow.kick)
local kb = KP.env.NLRiketKickButton
ok(kb and kb.shown and kb.template == "SecureActionButtonTemplate" and kb.parent == KP.env.UIParent and kb.strata == "DIALOG",
	"the mouse on a cross puts a secure button of its own over it")
ok(has(KP.env.GameTooltip.tlines, "Shift-click to remove Ny Spiller from Nerdeskolen. It can't be undone."), "its tooltip says how and who")
KP.shift = false
kb.scripts.PreClick(kb, "LeftButton", false)
ok(kb.attrs.type == "macro" and kb.attrs.macrotext == "" and has(KP.prints, "shift-click the cross to remove Ny Spiller from Nerdeskolen. Nothing was done."),
	"a plain click removes nobody and says to shift-click: " .. tostring(kb.attrs.macrotext))
KP.shift = true
kb.scripts.PreClick(kb, "LeftButton", false)
ok(kb.attrs.macrotext == "/gremove Ny Spiller" and has(KP.prints, "removing Ny Spiller from Nerdeskolen."), "a shift-click runs /gremove: " .. tostring(kb.attrs.macrotext))
nyRow.item = { name = "Kaia Kaptein", guild = "Nerdeskolen", rankIndex = 1 }   -- (the list scrolled under the mouse)
nyRow.kick:Hide()
kb.scripts.PreClick(kb, "LeftButton", false)
ok(kb.attrs.macrotext == "", "the click reads the row as it is then: no cross there, nobody removed")
KP.ns.UI.pages[1]:Refresh()
KP.combat = true
KP.Fire("PLAYER_REGEN_DISABLED")
ok(not kb.shown, "in combat the button hides")
kb.attrs.macrotext = "untouched"
local gRow = MemberRow(KP, "Gammel Spiller")
gRow.kick.scripts.OnEnter(gRow.kick)
kb.scripts.PreClick(kb, "LeftButton", false)
ok(not kb.shown and kb.attrs.macrotext == "untouched" and has(KP.env.GameTooltip.tlines, "Not in combat."), "and nothing on it changes; the cross says why")
KP.combat = false
KP.Fire("PLAYER_REGEN_ENABLED")
KP.shift = false
KP.opts.canRemove = false
KP.ns.UI.pages[1]:Refresh()
ok(Crossed(KP) == "", "a rank that may not remove sees no crosses: " .. Crossed(KP))
KP.opts.canRemove = true
KP.ns.UI.pages[1]:Refresh()
gRow = MemberRow(KP, "Gammel Spiller")
gRow.kick.scripts.OnEnter(gRow.kick)
ok(kb.shown, "the button comes back over a cross after combat")
KP.env.NLRiketTabProfessions.scripts.OnClick(KP.env.NLRiketTabProfessions)
ok(not kb.shown, "and goes when the Members page does")
KP.R.db.memberOffline = false

-- The admin sees the crosses without the rank to remove; his click says why and removes nobody.
SN.opts.canRemove = false
SN.ns.UI.Open(1)
SN.ns.UI.pages[1]:Refresh()
ok(Crossed(SN) == "Ny Spiller", "the admin sees the cross though his rank may not remove: " .. Crossed(SN))
local snRow = MemberRow(SN, "Ny Spiller")
snRow.kick.scripts.OnEnter(snRow.kick)
local skb = SN.env.NLRiketKickButton
ok(skb and skb.shown and has(SN.env.GameTooltip.tlines, "Shown to you as Riket's admin. A click does nothing here."), "its tooltip says it does nothing for him")
SN.shift = true
skb.scripts.PreClick(skb, "LeftButton", false)
ok(skb.attrs.macrotext == "" and has(SN.prints, "your rank in Nerdeskolen may not remove members. Nothing was done."),
	"a shift-click says why and removes nobody: " .. tostring(SN.prints[#SN.prints]))
SN.shift = false
ok(not has(KP.prints, "in the guild window:") and not has(SN.prints, "in the guild window:"), "no errors with the crosses")

-- The founder: the gold elite dragon in line before his name, and on nobody else's.
local founderRow, otherRow = MemberRow(SN, "Sexy Neophyte"), MemberRow(SN, "Ny Spiller")
ok(founderRow and founderRow.name:GetText() == "|A:nameplates-icon-elite-gold:16:16|a" .. SN.R.ClassName("Sexy Neophyte", "WARRIOR"),
	"Sexy Neophyte's name in Members has the elite dragon before it: " .. tostring(founderRow and founderRow.name:GetText()))
ok(otherRow and otherRow.name:GetText() == SN.R.ClassName("Ny Spiller", otherRow.item.class) and not otherRow.name:GetText():find("elite", 1, true),
	"and nobody else's does: " .. tostring(otherRow and otherRow.name:GetText()))
ok(founderRow.founder.shown and not otherRow.founder.shown, "the dragon's hover frame is on his row only")
founderRow.founder.scripts.OnEnter(founderRow.founder)
ok(SN.env.GameTooltip.tlines[1] == "Sexy Neophyte" and has(SN.env.GameTooltip.tlines, "The founder of Nerdelandslaget: Riket."),
	"the mouse on the dragon says he founded Riket: " .. table.concat(SN.env.GameTooltip.tlines, " / "))

-- A client without any of the templates still builds, with plain stand-ins.
local F = Client("Frida Fjell", "Nerdelandslaget II", { noTemplates = true, class = "MAGE" })
F.env.Nerdelandslaget = { modules = { { key = "lfg", title = "Dungeon Finder", toggle = function() end } } }
Advance(30)
local okF, errF = pcall(function() F.ns.UI.Open(1) F.ns.UI.Open(2) F.ns.UI.Open(3) F.ns.UI.Refresh() end)
ok(okF and F.env.NLRiketFrame and F.env.NLRiketFrame.shown, "without the templates it still builds: " .. tostring(errF))
ok(F.env.NLRiketTabMembers.template == nil and F.ns.UI.pages[1].list.plain and F.ns.UI.pages[2].filter.standIn, "plain tabs, list and filter button")
ok(not has(F.prints, "in the guild window:"), "and no errors: " .. tostring(F.prints[find(F.prints, "in the guild window:") or 0]))
local fL = F.env.NLRiketTabSuitelfg
ok(fL and fL.frameTex and fL.frameTex.shown == false and fL.frameLeft and fL.frameLeft.file == "Interface\\SpellBook\\SpellBook-SkillLineTab"
	and fL.frameLeft.layer == "BACKGROUND", "a plain Dungeon Finder tab gets its frame without hinges too")

-- Someone seen in a list from a relay before 1.4.3 (no F) is still kept, and shows as offline
-- once that list is old.
Advance(30)   -- (his hello has run out too)
local bo = OffNames(B)["Old Timer"]
ok(bo and bo.guild == "Nerdz" and bo.level == 44, "seen online once, offline later")

-- Guilds with "nørd" in the name are in the network too (1.4.6), Ø or ø.
local IsNerd = A.R.IsNerdGuild
ok(IsNerd("Nørdeklubben") and IsNerd("DE NØRDE GUTTA") and IsNerd("Nerdelandslaget") and IsNerd("nerdz"), "\"nørd\" counts, in any case, beside \"nerd\"")
ok(not IsNerd("Nordmenn") and not IsNerd("Nørrøna") and not IsNerd("Some Other Guild") and not IsNerd(nil), "other names don't")
ok(A.R.CleanGuild("Nørdeklubben") == "Nørdeklubben", "a nørd guild's name travels in messages")
local Z = Client("Zara Zink", "Nørdeklubben", { class = "MAGE" })
Advance(30)
ok(Z.R.MyGuild() == "Nørdeklubben" and Z.R.ready, "a player in a nørd guild starts Riket")
A.env.C_ChatInfo.SendChatMessage("hei nørder", "GUILD")
Advance(5)
ok(has(Lines(Z), "[Nerdelandslaget] |Hplayer:Aria Ashfall|h[" .. Z.R.ClassName("Aria Ashfall", "WARRIOR") .. "]|h: hei nørder"), "and gets the other guilds' chat")
Z.env.C_ChatInfo.SendChatMessage("hei nerder", "GUILD")
Advance(5)
ok(has(Lines(A), "[Nørdeklubben] |Hplayer:Zara Zink|h[" .. A.R.ClassName("Zara Zink", A.ns.Members.ClassOf("Zara Zink") or "?") .. "]|h: hei nerder"), "and the others get theirs")

-- With Xnik's real addon (HANS=<folder> to the test), loaded before Riket as the game does.
local HANS = os.getenv("HANS")
if HANS then
	local Hn = Client("Hanne Hansen", "Nerdelandslaget", { before = { { HANS .. "/Nerdelandslaget", "Nerdelandslaget" }, { HANS .. "/Nerdelandslaget_LFG", "Nerdelandslaget_LFG" } } })
	Advance(30)
	Hn.ns.UI.Open(1)
	local hl = Hn.env.NLRiketTabSuitelfg
	ok(type(Hn.env.Nerdelandslaget) == "table" and hl and hl.shown and hl.points[1][2] == Hn.env.NLRiketTabMembers, "with Xnik's real addon: the Dungeon Finder tab is there, beside the NL tab")
	local okClick, errClick = pcall(hl.scripts.OnClick, hl)
	ok(okClick and not has(Hn.prints, "in the guild window:"), "and clicking it runs his module without errors: " .. tostring(errClick) .. " " .. tostring(Hn.prints[find(Hn.prints, "in the guild window:") or 0]))
end

-- The war chest (1.7): every Riket says how much gold it carries, everyone adds up the last
-- heard from each; and how many have Riket online.
local GA = Client("Gull Gunnar", "Nerdelandslaget", { money = 12345678 })
local GB = Client("Rik Rita", "Nørdeklubben", { money = 5000000, class = "MAGE" })
Advance(30)
local function Gold(c, who) local e = c.R.db.gold[who] return e and e.c end
ok(Gold(GA, "Rik Rita") == 5000000 and Gold(GB, "Gull Gunnar") == 12345678, "each Riket hears the others' gold, across guilds")
ok((GA.R.db.gold["Rik Rita"] or {}).g == "Nørdeklubben", "with their guild")
local sum, n = GA.R.GoldTotal()
ok(sum == 17345678 and n >= 2 and Gold(GA, "Gull Gunnar") == 12345678, "the sum counts ourselves too: " .. tostring(sum))
ok(GA.R.FormatGold(12345678) == "1,234g" and GA.R.FormatGold(12345678, true) == "1,234g 56s 78c" and GA.R.FormatGold(0) == "0g",
	"gold reads as gold: " .. GA.R.FormatGold(12345678, true))
ok(GA.R.Thousands(1234567) == "1,234,567" and GA.R.Thousands(123456) == "123,456" and GA.R.Thousands(100) == "100", "with thousands separated")

-- The gold changes: told once, within half a minute, however many times it changes.
local function GCount(c) local k = 0 for _, t in ipairs(c.sent) do if t:sub(1, 2) == "M;" then k = k + 1 end end return k end
local before = GCount(GB)
GB.money = 15000000
GB.Fire("PLAYER_MONEY") GB.Fire("PLAYER_MONEY") GB.Fire("PLAYER_MONEY")
Advance(35)
ok(Gold(GA, "Rik Rita") == 15000000 and GCount(GB) == before + 1, "a change of gold is told once: " .. (GCount(GB) - before))

-- Nonsense is dropped; a guild outside the network too.
local function Fake(text) GA.Fire("CHAT_MSG_ADDON", "NLRIKET1", text, "CHANNEL", "Fake Faker-Realm") end
Fake("M;Nerdelandslaget;lots") Fake("M;Nerdelandslaget;-5") Fake("M;Nerdelandslaget;999999999999") Fake("M;Some Other Guild;100")
ok(GA.R.db.gold["Fake Faker"] == nil, "no gold from nonsense or outside the network")
Fake("M;Nerdelandslaget;12.7")
ok(Gold(GA, "Fake Faker") == 12, "whole copper only")

-- Nobody heard from in 60 days is left out.
GA.R.db.gold["Gammel Gubbe"] = { g = "Nerdelandslaget", c = 99990000, t = GA.env.time() - 61 * 86400 }
local sum2 = GA.R.GoldTotal()
ok(GA.R.db.gold["Gammel Gubbe"] == nil and sum2 == 12345678 + 15000000 + 12, "gold not heard of in 60 days is forgotten: " .. sum2)

-- /riket gold off: the others forget ours; on: they hear it again.
GB.env.SlashCmdList.NLRIKET("gold off")
Advance(5)
ok(Gold(GA, "Rik Rita") == nil and Gold(GB, "Rik Rita") == nil, "/riket gold off: our gold is forgotten everywhere")
Advance(300)
ok(Gold(GA, "Rik Rita") == nil, "and isn't sent again with the hellos")
GB.env.SlashCmdList.NLRIKET("gold on")
Advance(5)
ok(Gold(GA, "Rik Rita") == 15000000, "/riket gold on: shared again")

-- How many have Riket online, per guild.
local online, per = GA.R.RiketOnline()
ok(online >= 2 and per["Nerdelandslaget"] >= 1 and per["Nørdeklubben"] >= 1, "how many have Riket online, per guild")

-- In the window: the war chest and the count left of the credit, each with a tooltip.
GA.ns.UI.Open(1)
local mp = GA.ns.UI.pages[1]
local sumNow = GA.R.GoldTotal()
ok(mp.gold and mp.gold.text.text:find(GA.R.FormatGold(sumNow), 1, true) and mp.gold.text.text:find("UI-GoldIcon", 1, true),
	"the war chest shows in the bottom bar: " .. tostring(mp.gold and mp.gold.text.text))
ok(mp.users and mp.users.text.text == ("%d with Riket"):format(online), "and how many have Riket: " .. tostring(mp.users and mp.users.text.text))
mp.gold.scripts.OnEnter(mp.gold)
local tl = GA.env.GameTooltip.tlines
ok(tl[1] == "The nerds' war chest" and has(tl, GA.R.FormatGold(sumNow, true)) and has(tl, "epic mounts"), "the war chest's tooltip: the sum to the copper, in epic mounts")
mp.users.scripts.OnEnter(mp.users)
tl = GA.env.GameTooltip.tlines
ok(tl[1] == "Nerds with Riket" and has(tl, online .. " online right now") and has(tl, "Nørdeklubben: "), "the count's tooltip, per guild")
ok(GA.ns.UI.Quip(2000000, 2, 2) == "Split evenly, that's 100g each. Please don't." and GA.ns.UI.Quip(10000000, 1, 5):find("^Or 20 respecs"),
	"the quips fill in their numbers")
for i = 1, #GA.ns.UI.QUIPS do ok(type(GA.ns.UI.Quip(sumNow, 2, i)) == "string", "quip " .. i .. " works") end
-- A new gold refreshes it while the window is open.
GB.money = 25000000
GB.Fire("PLAYER_MONEY")
Advance(35)
ok(mp.gold.text.text:find(GA.R.FormatGold((GA.R.GoldTotal())), 1, true) and Gold(GA, "Rik Rita") == 25000000, "and follows new gold while open")

;(function()   -- (a function of its own: the main chunk may hold only 200 locals)
-- Gear (1.9): every Riket works out its average item level and GearScore and tells the others (E).
local IS = GA.R.ItemScore
ok(IS(4, 66, "INVTYPE_HEAD") == 62 and IS(3, 60, "INVTYPE_FINGER") == 34 and IS(4, 70, "INVTYPE_2HWEAPON") == 136
	and IS(3, 60, "INVTYPE_RANGED") == 19 and IS(2, 40, "INVTYPE_FEET") == 22, "an item's GearScore, as GearScoreLite counts it")
ok(IS(4, 130, "INVTYPE_CHEST") == 110 and IS(5, 80, "INVTYPE_WEAPONMAINHAND") == 108 and IS(1, 20, "INVTYPE_WAIST") == 0
	and IS(0, 1, "INVTYPE_BODY") == nil and IS(6, 60, "INVTYPE_HEAD") == nil,
	"above item level 120 its other table, legendary x1.3, white almost nothing, shirts and artifacts not at all")
local KIT = { [1] = 100, [4] = 104, [10] = 109, [11] = 101, [12] = 101, [16] = 102, [18] = 103 }
local function Kit() local t = {} for k, v in pairs(KIT) do t[k] = v end return t end
local WA = Client("Geir Gear", "Nerdelandslaget", { gear = Kit() })
local WB = Client("Berit Bue", "Nørdeklubben", { class = "HUNTER" })
WB.gear = Kit()
Advance(30)
local i, s, q = WA.R.MyGear()
ok(i == 26 and s == 330 and q == 3, ("our own: item level over 17 slots, the two-hander twice, the shirt left out; GS summed; mostly blue (%s %s %s)"):format(tostring(i), tostring(s), tostring(q)))
local function GearOf(c, who) local e = c.R.db.gear[who] return e and (e.i .. "/" .. e.s .. "/" .. e.q) end
ok(GearOf(WA, "Berit Bue") == "26/319/3",
	"heard across guilds, a hunter's weapons weighed as GearScoreLite does: " .. tostring(GearOf(WA, "Berit Bue")))
ok(GearOf(WB, "Geir Gear") == "26/330/3" and (WB.R.db.gear["Geir Gear"] or {}).g == "Nerdelandslaget", "both ways, with the guild")

-- A change of gear: told once, after it has settled.
local function ECount(c) local k = 0 for _, t in ipairs(c.sent) do if t:sub(1, 2) == "E;" then k = k + 1 end end return k end
local eBefore = ECount(WB)
WB.gear[16] = 106
WB.Fire("PLAYER_EQUIPMENT_CHANGED") WB.Fire("PLAYER_EQUIPMENT_CHANGED") WB.Fire("PLAYER_EQUIPMENT_CHANGED")
Advance(15)
ok(GearOf(WA, "Berit Bue") == "22/310/3" and ECount(WB) == eBefore + 1, "a new weapon is told once: " .. tostring(GearOf(WA, "Berit Bue")) .. ", " .. (ECount(WB) - eBefore))

-- An item the game hasn't loaded yet: nothing half-counted is sent; it's tried again.
WB.uncached = { [108] = true }
WB.gear[1] = 108
WB.Fire("PLAYER_EQUIPMENT_CHANGED")
Advance(12)
ok(GearOf(WA, "Berit Bue") == "22/310/3", "nothing sent while an item isn't loaded")
WB.uncached = nil
Advance(12)
ok(GearOf(WA, "Berit Bue") == "26/358/3", "and sent once it is: " .. tostring(GearOf(WA, "Berit Bue")))

-- Nonsense is dropped; a guild outside the network too.
local function FakeE(text) WA.Fire("CHAT_MSG_ADDON", "NLRIKET1", text, "CHANNEL", "Fake Faker-Realm") end
FakeE("E;Nerdelandslaget;abc;1;1") FakeE("E;Nerdelandslaget;5000;1;1") FakeE("E;Some Other Guild;60;700;4")
FakeE("E;Nerdelandslaget;60;700;9") FakeE("E;Nerdelandslaget;60;700")
ok(WA.R.db.gear["Fake Faker"] == nil, "no gear from nonsense or outside the network")
FakeE("E;Nerdelandslaget;61;905;4")
ok(GearOf(WA, "Fake Faker") == "61/905/4", "a good one is kept")
WA.R.db.gear["Fake Faker"].t = WA.env.time() - 61 * 86400
ok(WA.R.GearOf("Fake Faker") == nil and WA.R.db.gear["Fake Faker"] == nil, "and forgotten after 60 days")

-- The colours: the iLvl in the quality most worn, the GS in GearScore's steps.
local UIw = WA.ns.UI
ok(UIw.GearText({ i = 61, s = 905, q = 4 }, "ilvl") == "|cffa335ee61|r" and UIw.GearText({ i = 61, s = 905, q = 4 }, "gs") == "|cffa335ee905|r",
	"purple: " .. UIw.GearText({ i = 61, s = 905, q = 4 }, "gs"))
ok(UIw.GearText({ i = 40, s = 399, q = 2 }, "gs"):find("9d9d9d", 1, true) and UIw.GearText({ i = 40, s = 400, q = 2 }, "gs"):find("1eff00", 1, true)
	and UIw.GearText({ i = 40, s = 650, q = 2 }, "gs"):find("0070dd", 1, true) and UIw.GearText({ i = 40, s = 1050, q = 2 }, "gs"):find("ff8000", 1, true),
	"GS steps: grey, green from 400, blue from 650, orange from 1050")
ok(UIw.GearText(nil, "gs"):find("-", 1, true), "a dash for someone without Riket")

-- In the Members page: the two columns, a tooltip on each header, sorting, and the row's tooltip.
Advance(200)
WA.ns.UI.Open(1)
local wp = WA.ns.UI.pages[1]
wp:Refresh()
local function WRow(name) for _, r in ipairs(wp.list.box.rows) do if r.item and r.item.name == name then return r end end end
local me, berit = WRow("Geir Gear"), WRow("Berit Bue")
ok(#wp.headers == 6 and me and me.ilvl.shown == false and me.gs.shown == false and WA.R.db.features.gear == false,
	"special features are off at first: no gear columns, though the gear is heard")
berit.scripts.OnEnter(berit)
ok(not has(WA.env.GameTooltip.tlines, "Gear: item level 26, GearScore 358"), "nor gear in the row's tooltip")

-- Special features: the button in the top bar opens the ticks.
local fb, fpanel = WA.ns.UI.featuresButton, WA.ns.UI.featuresPanel
ok(fb and fb.text == "Special features" and fb.parent == WA.env.NLRiketFrame and fb.points[1][1] == "TOPRIGHT" and fb.points[1][4] == -212,
	"a Special features button in the top bar, left of the promote button and the profession filter")
ok(fpanel and not fpanel.shown, "its panel hidden until clicked")
fb.scripts.OnClick(fb)
ok(fpanel.shown and fpanel.checks.gear and fpanel.checks.jOpensRiket and fpanel.checks.gear.checked == false and fpanel.checks.jOpensRiket.checked == false,
	"a click shows two ticks, both off")
ok(fpanel.checks.gear.label.text == "iLvl and GearScore" and fpanel.checks.jOpensRiket.label.text == "J opens Riket", "named for what they do")
fpanel.checks.gear.checked = true
fpanel.checks.gear.scripts.OnClick(fpanel.checks.gear)
ok(WA.R.db.features.gear == true, "ticking iLvl and GearScore keeps it")
me, berit = WRow("Geir Gear"), WRow("Berit Bue")
ok(#wp.headers == 8 and wp.headers[6].label.text == "iLvl" and wp.headers[7].label.text == "GS" and wp.headers[8].label.text == "Zone"
	and me.ilvl.shown and me.gs.shown, "and the page has the two columns at once, between Discord and Zone")
fb.scripts.OnClick(fb)
ok(not fpanel.shown, "a second click on the button closes the panel")
ok(me and me.ilvl.text == "|cff0070dd26|r" and me.gs.text:find("330", 1, true), "our own row: " .. tostring(me and me.ilvl.text) .. " " .. tostring(me and me.gs.text))
ok(berit and berit.gs.text:find("358", 1, true), "the other guild's row: " .. tostring(berit and berit.gs.text))
wp.headers[6].scripts.OnEnter(wp.headers[6])
ok(WA.env.GameTooltip.tlines[1] == "iLvl: average item level" and has(WA.env.GameTooltip.tlines, "divided by 17 slots"), "the iLvl header explains itself")
wp.headers[7].scripts.OnEnter(wp.headers[7])
ok(WA.env.GameTooltip.tlines[1] == "GS: GearScore" and has(WA.env.GameTooltip.tlines, "x slot weight x 1.86"), "and the GS header")
wp.headers[7].scripts.OnClick(wp.headers[7])
ok(WA.R.db.memberSort.key == "gs" and WA.R.db.memberSort.desc == true and wp.list.items[1].name == "Berit Bue", "GS: the first click sorts highest first")
berit = WRow("Berit Bue")
berit.scripts.OnEnter(berit)
ok(has(WA.env.GameTooltip.tlines, "Gear: item level 26, GearScore 358"), "the row's tooltip has the gear")
fb.scripts.OnClick(fb)
fpanel.checks.gear.checked = false
fpanel.checks.gear.scripts.OnClick(fpanel.checks.gear)
me = WRow("Geir Gear")
ok(WA.R.db.features.gear == false and #wp.headers == 6 and wp.headers[6].label.text == "Zone" and me.ilvl.shown == false
	and WA.R.db.memberSort.key == "guild", "unticked: the columns go again, and a sort by GS goes back to guild")
local eNow = ECount(WA)
Advance(WA.R.HELLO_EVERY * WA.R.GOLD_EVERY + 5)
ok(ECount(WA) > eNow, "the gear is still told to the others with the feature off, so their columns fill")

-- J opens Riket: the guild window, as it opens, shows Riket's page in place of Blizzard's chat.
WA.ns.UI.Toggle()   -- (closes the window, Riket and all)
ok(not WA.env.CommunitiesFrame.shown, "the window closed")
WA.env.ToggleGuildFrame()
Advance(1)
ok(WA.env.CommunitiesFrame.shown and not WA.env.NLRiketFrame.shown, "off: J opens the guild window as Blizzard has it")
WA.env.ToggleGuildFrame()
WA.R.db.features.jOpensRiket = true
WA.R.db.tab = 1
WA.env.ToggleGuildFrame()
Advance(1)
ok(WA.env.CommunitiesFrame.shown and WA.env.NLRiketFrame.shown and wp.shown and WA.env.NLRiketTabMembers.checked
	and WA.env.CommunitiesFrame.ChatTab.checked == false, "on: J opens it on Riket's Members page")
WA.env.CommunitiesFrame.ChatTab.scripts.OnClick(WA.env.CommunitiesFrame.ChatTab)
ok(not WA.env.NLRiketFrame.shown, "and the window's own chat tab still takes you to Blizzard's chat")
WA.env.ToggleGuildFrame()
WA.R.db.features.jOpensRiket = false
ok(not has(WA.prints, "in the guild window:"), "no errors with the special features")
WA.R.db.memberSort.key, WA.R.db.memberSort.desc = "guild", false

end)()
---------------------------------------------------------------------------
-- Discord verification (Verify.lua): a special feature for each guild's leaders, off at first
---------------------------------------------------------------------------
;(function()   -- (a function of its own: the main chunk may hold only 200 locals)

-- A test key (made with openssl; only its public modulus is here) and codes it signed.
local TEST_KEY = "E8C5B1F8F60241D3179237119860B00E49779388C1BEE155F2212FC2726A2E8EBC1C012DB75714F20048ED5180A8D839A6940A136F86688D309388A20DDEB683F9F747D88C562A121C2BE1827C456752142D3F4F77C8173F18300D7D7D9FA37D6D5AF05A2F6FA47D37642AFA31D910935B0778222D0CBAD0646761438B5713389E2EAEDB6FFC6619B50FBB5F6C2208484242D67790E1EB95693E367C037892A047F0550C5922A32888BDD49F934FE48F76E81BAB7B6D2BA535554D75EE1348E03AFF80576D15B7D65DF40B8E7F6C7254885517A13817AA850DA10F151CFD8655462C39887EF26999A4997C12DFCBBDE4F188B02BECE3A709F0DB393D47DC2085"
local CODE_VIDAR = "NL1.MXwyMjIyMjIyMjIyMjIyMjIyMjJ8dmlkYXJfZGN8VmlkYXIgVmFubGlnfDEwMDA.HZXlNpheMLHWcMN3-EAwBaHHJrte6veqK2Po3HWnbvr5AmFgRxrMREb9BG0JWb-QkuoPWVSrwn-tRkZ9RkRHKfgrJ30BDpPZtgD62KrpuVea7bZfSJVqxIFi9bwLP_DQOg6IixdwFf7H27YFvz5M0pBV4nMuwS0CqgfHZfMT0AxcocLBqbTK-g0qHak3pFqxR_wbjtd55egQER3POUwpWrRpdOa7VY2W5bvXYpH7pT9vH9CLeXHObFMJVNJpJW8bRzAcGjiMtPMZz_lF9zdmoNDWcbyrp_ZUweUcbkXACiJ-LPCNM4giyiRreOFuvp5jv8jxAE4T7QkmvIWvcc3IPQ"
local CODE_OTHER = "NL1.MXwzMzMzMzMzMzMzMzMzMzMzMzN8c29tZW9uZV9kY3xTb21lb25lIEVsc2V8MTAwMA.j1A1rUeAMove_P1bh07KfjdK92ReuaQzH2vbnnCHaV4jCONih6zAbTNDafWB9SYfu3JrCtwoDSj8TYdw6aLVBQ-cnOWtkWQdSfH2IMm0OTLFazeZLRo4Uxik7RrgV1q3HIXG2r-XQ8uVBiagdREoPxOXRP-e8aG7UrTs3SV9u1SNldQKpy6ygwpMhS2Eu_j2Kg_2VDXRMdJb9FmYr-iT50VfZMe66x0_W_bm4wVtU8dgW8N4zqjFniOFJTdZCo7fvdPYhgm8BmYtGNBFuJH7D0BnJ36Gay75YwEmBi9bP81PVPR_IENTWi7F8ra2i6jjkA1SrXhpXY39sbPvOjrpTw"
local CODE_SN = "NL1.MXw0NDQ0NDQ0NDQ0NDQ0NDQ0NDR8bmVvcGh5dGV8U2V4eSBOZW9waHl0ZXwxMDAw.gCbRknkwlI_LIs74_J8sk8PVhKDRM7hixLQzZ_Jmj3BpU638tfDrPPISOmCkBile-SRa4G_JIIs0tEzEqE0eRVHGGxEAxHQHc0SNXy68SdhgyfpMlJuHUOquaPXjMd_1g7xiFLv3B_wJPHnVx5yhcRkQUgG5gpyDHc1v3aiErIRPRqGBbaXeI30mlzn9AKDHScpWoF38XsiotKfR4WRVOTRclAfhlDlxbLyRKuFrWtX7C0aTLkdvrcL7usiqqULa4Fl7uk5QbO4cJEFe2TzjM_s29LgQl7GXZqXBPjFOOSW7l-X5yjvq5gkSMTavlvZxCiHsiG4_ul7XOzV9zisEGw"
local Vf = A.ns.Verify
ok(Vf.Hex(Vf.SHA256("abc")) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
	and Vf.Hex(Vf.SHA256("")) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	and Vf.Hex(Vf.SHA256(string.rep("a", 1000))) == "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3",
	"SHA-256 as the standard has it, across blocks too")
ok(Vf.Unbase64("aGVsbG8gd29ybGQ") == "hello world" and Vf.Unbase64("a$b") == nil, "base64url read, nonsense refused")
ok(Vf.KEY == nil, "no key until Riket's bot exists")
local r0, why0 = Vf.Read(CODE_VIDAR)
ok(r0 == nil and why0 == "nokey", "so no code can be checked yet")
local rv = Vf.Read(CODE_VIDAR, TEST_KEY)
ok(rv and rv.name == "Vidar Vanlig" and rv.discord == "vidar_dc" and rv.id == "222222222222222222" and rv.t == 1000,
	"a code signed by the key is read: who, which Discord, when")
local forged = CODE_VIDAR:gsub("dmlkYXJfZGN8", "dmlkYXJfZGR8")   -- (vidar_dc -> vidar_dd in the payload)
local rf, whyf = Vf.Read(forged, TEST_KEY)
ok(rf == nil and whyf == "forged", "a changed payload fails the signature: " .. tostring(whyf))
local sigBad = CODE_VIDAR:sub(1, -3) .. (CODE_VIDAR:sub(-2, -2) == "A" and "B" or "A") .. CODE_VIDAR:sub(-1)
ok(Vf.Read(sigBad, TEST_KEY) == nil and Vf.Read("NL1.abc", TEST_KEY) == nil and Vf.Read("hello", TEST_KEY) == nil,
	"a changed signature and nonsense too")

local VROSTER = { { "Vera Leder", 60, "MAGE", true, 1, "Officer", "vera_dc" }, { "Vidar Vanlig", 60, "WARRIOR", true, 3, "Member", "vidar_dc" },
	{ "Vilde Venn", 60, "PRIEST", true, 3, "Member", "vilde_dc" } }
local VL = Client("Vera Leder", "Nerdeverket", { rankIndex = 1, roster = VROSTER })
local VV = Client("Vidar Vanlig", "Nerdeverket", { rankIndex = 3, roster = VROSTER })
local VW = Client("Vilde Venn", "Nerdeverket", { rankIndex = 3, roster = VROSTER })
for _, c in ipairs(clients) do c.ns.Verify.KEY = TEST_KEY end
Advance(30)
for _, c in ipairs({ VL, VV, VW }) do c.ns.Members.ReadOwn() end
ok(not VV.ns.Verify.IsOn("Nerdeverket") and VV.R.db.verifyOn["Nerdeverket"] == nil, "off in every guild at first")
ok(VL.ns.Verify.ICanLead() and not VV.ns.Verify.ICanLead() and SN.ns.Verify.ICanLead("Nerdeverket"),
	"rank 1 may lead in her guild, a member may not, the admin may in any")
ok(not VV.ns.Verify.Set("Nerdeverket", true) and VV.R.db.verifyOn["Nerdeverket"] == nil, "a member can't turn it on")
local okUse, whyUse = VV.ns.Verify.Use(CODE_VIDAR)
ok(not okUse and whyUse == "off", "nor use a code while it is off")

-- The leader's tick: only leaders and the admin see it; it warns, and asks before it goes on.
local function Features(c)
	c.ns.UI.Open(1)
	local b, p = c.ns.UI.featuresButton, c.ns.UI.featuresPanel
	if p.shown then b.scripts.OnClick(b) end
	b.scripts.OnClick(b)
	return p
end
local vvp = Features(VV)
ok(not vvp.leaderHead.shown and #vvp.leaders == 0, "a member sees no leader tick")
local vlp = Features(VL)
local lt = vlp.leaderRows[1]
ok(vlp.leaderHead.shown and #vlp.leaders == 1 and lt.shown and lt.label.text == "Discord verification for Nerdeverket" and lt.checked == false,
	"the guild's rank 1 sees one tick, for her guild, off")
lt.scripts.OnEnter(lt)
ok(has(VL.env.GameTooltip.tlines, "Off.") and has(VL.env.GameTooltip.tlines, "|cffff4040Warning:|r Everyone in Nerdeverket is then asked")
	and has(VL.env.GameTooltip.tlines, "Discord ID are shared"), "its tooltip warns what it does: " .. table.concat(VL.env.GameTooltip.tlines, " / "))
lt.checked = true
lt.scripts.OnClick(lt)
ok(lt.checked == false and vlp.ask.shown and vlp.ask.text.text:find("Turn on Discord verification for Nerdeverket?", 1, true)
	and vlp.ask.text.text:find("Warning", 1, true) and not VL.ns.Verify.IsOn("Nerdeverket"),
	"ticking it doesn't turn it on: a second warning asks first")
vlp.ask.no.scripts.OnClick(vlp.ask.no)
ok(not vlp.ask.shown and not VL.ns.Verify.IsOn("Nerdeverket"), "Cancel leaves it off")
lt.checked = true
lt.scripts.OnClick(lt)
vlp.ask.yes.scripts.OnClick(vlp.ask.yes)
ok(VL.ns.Verify.IsOn("Nerdeverket") and lt.checked == true and not vlp.ask.shown, "Turn on turns it on")
Advance(10)
ok(VV.ns.Verify.IsOn("Nerdeverket") and VW.ns.Verify.IsOn("Nerdeverket") and VV.R.db.verifyOn["Nerdeverket"].by == "Vera Leder",
	"the whole guild hears it, from a leader they see in their roster")

-- A member saying it is on, or off, is not believed.
VV.R.Send("S;Nerdeverket;0;" .. (VV.env.time() + 5) .. ";Vidar Vanlig")
Advance(5)
ok(VW.ns.Verify.IsOn("Nerdeverket"), "a member's own switch is ignored")
VV.R.Send("S;Nerdeverket;0;" .. (VV.env.time() + 5) .. ";Kim Ukjent")
Advance(5)
ok(VW.ns.Verify.IsOn("Nerdeverket"), "and one naming someone not a leader")

-- The Discord tab: the code box shows once it is on; a code for someone else, or forged, is refused.
VV.ns.UI.Open(3)
local vdp = VV.ns.UI.pages[3]
vdp:Refresh()
ok(vdp.vbox.shown and vdp.vinfo.text:find("/riket verify Vidar Vanlig", 1, true) and vdp.vstate.text == "Not verified yet.",
	"the Discord tab asks for the code, with the bot command for this character")
vdp.vinput.text = CODE_OTHER
vdp.vbtn.scripts.OnClick(vdp.vbtn)
ok(vdp.vstate.text:find("another character", 1, true) and VV.R.db.proofs["Vidar Vanlig"] == nil, "someone else's code is refused")
vdp.vinput.text = forged
vdp.vbtn.scripts.OnClick(vdp.vbtn)
ok(vdp.vstate.text:find("isn't signed", 1, true), "a forged one too")
vdp.vinput.text = "  " .. CODE_VIDAR .. "  "
vdp.vbtn.scripts.OnClick(vdp.vbtn)
ok(VV.ns.Verify.Verified("Vidar Vanlig", "vidar_dc") and vdp.vstate.text:find("Verified as vidar_dc", 1, true) and has(VV.prints, "your Discord name is verified: vidar_dc."),
	"his own code verifies him: " .. tostring(vdp.vstate.text))
Advance(30)
ok(VW.ns.Verify.Verified("Vidar Vanlig", "vidar_dc") and A.ns.Verify.Verified("Vidar Vanlig", "vidar_dc"),
	"the others get his code and check it themselves, in his guild and the others")
local nparts = math.ceil(#CODE_VIDAR / 180)
for i = 1, nparts do VW.R.Send(("V;Nerdeverket;%d;%d;%s"):format(i, nparts, CODE_VIDAR:sub((i - 1) * 180 + 1, i * 180))) end
Advance(5)
ok(A.R.db.proofs["Vilde Venn"] == nil, "a code passed on by someone else is not theirs")

-- Members: the mark after a verified Discord name, and in the row's tooltip.
VW.ns.UI.Open(1)
local vwp = VW.ns.UI.pages[1]
vwp:Refresh()
local vidRow, vilRow
for _, r in ipairs(vwp.list.box.rows) do
	if r.item and r.item.name == "Vidar Vanlig" then vidRow = r elseif r.item and r.item.name == "Vilde Venn" then vilRow = r end
end
ok(vidRow and vidRow.discord.text == "vidar_dc " .. VW.ns.UI.CHECK_MARK and vilRow and vilRow.discord.text == "vilde_dc",
	"Members marks the verified Discord name, and only it: " .. tostring(vidRow and vidRow.discord.text))
vidRow.scripts.OnEnter(vidRow)
ok(has(VW.env.GameTooltip.tlines, "Discord: vidar_dc " .. VW.ns.UI.CHECK_MARK .. " verified"), "and says so in the tooltip")

-- The admin: a tick for every guild, and he can take a verification back.
local snp = Features(SN)
local snGuilds = table.concat(snp.leaders, ",")
ok(#snp.leaders >= 2 and snGuilds:find("Nerdeverket", 1, true) and snGuilds:find("Nerdeskolen", 1, true), "the admin gets a tick for every guild: " .. snGuilds)
ok(SN.ns.Verify.Set("Nerdeverket", false) and SN.ns.Verify.Set("Nerdeverket", true), "and may turn any of them off and on")
Advance(10)
ok(VW.ns.Verify.IsOn("Nerdeverket") and VW.R.db.verifyOn["Nerdeverket"].by == "Sexy Neophyte", "his say reaches the guild")
SN.ns.Verify.Revoke("Vidar Vanlig")
Advance(30)
ok(not VW.ns.Verify.Verified("Vidar Vanlig", "vidar_dc") and not VV.ns.Verify.Verified("Vidar Vanlig", "vidar_dc"),
	"the admin takes Vidar's verification back, for everyone")
local okAgain, whyAgain = VV.ns.Verify.Use(CODE_VIDAR)
ok(not okAgain and whyAgain == "revoked", "and the old code doesn't work again")
VV.R.Send("U;Vilde Venn;99999")
Advance(5)
ok(VW.R.db.revoked["Vilde Venn"] == nil, "only the admin can take one back")

-- Promoting: with verification on in the guild (and the bot's key in place), only ferskinger
-- with a verified Discord name are promoted. Without it nothing changes.
local basePlan = KP.ns.Promote.Plan()
ok(basePlan.allowed and #basePlan.list > 0 and not basePlan.verify and #basePlan.unverified == 0,
	"off in Nerdeskolen: the promote button works as before (" .. table.concat(basePlan.list, ",") .. ")")
SN.ns.Verify.Set("Nerdeskolen", true)
Advance(10)
ok(KP.ns.Verify.IsOn("Nerdeskolen"), "the admin turns it on in Nerdeskolen")
local vPlan = KP.ns.Promote.Plan()
ok(vPlan.verify and #vPlan.list == 0 and table.concat(vPlan.unverified, ",") == table.concat(basePlan.list, ","),
	"on: nobody unverified is promoted; they are listed as not verified: " .. table.concat(vPlan.unverified, ","))
local first = basePlan.list[1]
KP.R.db.discords[first] = "first_dc"
KP.R.db.proofs[first] = { id = "5", discord = "first_dc", t = 1000, code = "x" }
vPlan = KP.ns.Promote.Plan()
ok(table.concat(vPlan.list, ",") == first and not table.concat(vPlan.unverified, ","):find(first, 1, true),
	"one with a verified Discord name is promoted again: " .. table.concat(vPlan.list, ","))
local kbtn = KP.env.NLRiketPromoteButton
kbtn.plan = nil
KP.R.db.proofs[first] = nil
kbtn.scripts.PreClick(kbtn, "LeftButton", false)
ok(kbtn.attrs.macrotext == "" and has(KP.prints, "no verified Discord name yet."), "a click with nobody verified promotes nobody and says why")
kbtn.scripts.OnEnter(kbtn)
ok(has(KP.env.GameTooltip.tlines, "Discord verification is on in your guild: only players with a verified Discord name are promoted."),
	"the button's tooltip says so")
KP.ns.Verify.KEY = nil
ok(not KP.ns.Promote.Plan().verify and #KP.ns.Promote.Plan().list == #basePlan.list, "and without the bot's key nothing changes, though it is on")
KP.ns.Verify.KEY = TEST_KEY
SN.ns.Verify.Set("Nerdeskolen", false)
Advance(10)

-- The leader turns it off again.
VL.ns.Verify.Set("Nerdeverket", false)
Advance(10)
VV.ns.UI.pages[3]:Refresh()
ok(not VV.ns.Verify.IsOn("Nerdeverket") and not VV.ns.UI.pages[3].vbox.shown, "off again: the code box goes")
ok(not has(VL.prints, "in the guild window:") and not has(VV.prints, "in the guild window:") and not has(SN.prints, "in the guild window:"),
	"no errors with Discord verification")

end)()

-- Christmas: Stian Blipp's GIF under the window's list of guild and communities, 1 December to
-- 6 January, where the list leaves room for it.
;(function()
	local UIx, XM = Cc.ns.UI, Cc.ns.UI.XMAS
	local function At(y, m, d) return os.time({ year = y, month = m, day = d, hour = 12 }) end
	ok(UIx.IsChristmas(At(2026, 12, 1)) and UIx.IsChristmas(At(2026, 12, 24)) and UIx.IsChristmas(At(2027, 1, 6)),
		"Christmas lasts from 1 December to 6 January")
	ok(not UIx.IsChristmas(At(2026, 11, 30)) and not UIx.IsChristmas(At(2027, 1, 7)) and not UIx.IsChristmas(At(2026, 7, 1)),
		"and not outside it")
	local tga = assert(io.open(DIR .. "/media/" .. XM.file .. ".tga", "rb")):read(18)
	local tw, th = tga:byte(13) + 256 * tga:byte(14), tga:byte(15) + 256 * tga:byte(16)
	ok(tga:byte(3) == 2 and tga:byte(17) == 32 and tw == XM.sheetW and th == XM.sheetH,
		"media/jul.tga is the sheet UI.lua thinks it is (" .. tw .. " x " .. th .. ", 32 bits)")
	ok(XM.cols * XM.frameW <= tw and math.ceil(XM.frames / XM.cols) * XM.frameH <= th, "and holds every frame")
	ok(XM.frameW == XM.frameH, "the frames are round: as tall as wide")
	local l, r, t, b = UIx.XmasCoords(XM.cols + 2)
	local fw, fh = XM.frameW / XM.sheetW, XM.frameH / XM.sheetH
	ok(math.abs(l - fw) + math.abs(r - 2 * fw) + math.abs(t - fh) + math.abs(b - 2 * fh) < 1e-9, "the frames go row by row through the sheet")

	local x = Cc.env.NLRiketXmas
	local list = Cc.env.CommunitiesFrame.CommunitiesList
	ok(x and x.parent == list and x.art, "the picture has a frame of its own on the window's list")
	x.scripts.OnUpdate(x, 1)
	ok(not x.art.shown and x.art.file == nil, "not in November (its texture not even loaded)")

	local realTime = Cc.env.time   -- (Riket asks the date of time(): the clock is set for the window to open)
	Cc.env.time = function() return At(2026, 12, 14) end
	x.scripts.OnShow(x)   -- the window opens in December
	x.scripts.OnUpdate(x, 0.01)
	local h = XM.size * XM.frameH / XM.frameW
	local p = x.art.points and x.art.points[#x.art.points]
	ok(x.art.shown and x.art.file == Cc.R.MEDIA .. "jul", "in December the window shows it")
	ok(x.art.size[1] == XM.size and math.abs(x.art.size[2] - h) < 1e-9, "at full size where there is room")
	ok(p and p[1] == "CENTER" and p[2] == list and p[3] == "BOTTOM" and p[5] == (267 - 29) / 2,
		"in the middle of the room under the list's last entry")
	if XM.frames > 1 then
		x.scripts.OnUpdate(x, XM.delay)
		local c2 = { UIx.XmasCoords(2) }
		ok(x.frame == 2 and x.art.coords[1] == c2[1] and x.art.coords[3] == c2[3], "the GIF's next frame after its delay")
		for _ = 2, XM.frames do x.scripts.OnUpdate(x, XM.delay) end
		local c1 = { UIx.XmasCoords(1) }
		ok(x.frame == 1 and x.art.coords[1] == c1[1] and x.art.coords[3] == c1[3], "and round again after the last")
	end

	Cc.listEntries = 3   -- the player joins a community
	x.scripts.OnUpdate(x, XM.every)
	local s = math.min(1, (403 - 3 * 68 - 29 - 2 * XM.margin) / h)
	ok(x.art.shown and math.abs(x.art.size[1] - XM.size * s) < 1e-9 and s < 1, "smaller under a third entry")
	Cc.listEntries = 4
	x.scripts.OnUpdate(x, XM.every)
	ok(not x.art.shown, "gone where the list leaves too little room")
	Cc.listEntries = 0
	x.scripts.OnUpdate(x, XM.every)
	ok(not x.art.shown, "and while the list has no entries yet (not laid out)")
	Cc.listEntries = 2
	x.scripts.OnUpdate(x, XM.every)
	ok(x.art.shown, "back when there is room again")

	Cc.env.time = function() return At(2027, 1, 7) end
	x.scripts.OnShow(x)
	x.scripts.OnUpdate(x, XM.every)
	ok(not x.art.shown, "gone after 6 January")
	Cc.env.time = realTime
	ok(not has(Cc.prints, "Christmas picture"), "no errors with the Christmas picture")
end)()

-- Battlegrounds (1.12): cross-realm, the channel doesn't reach in there, GUILD does. Alfa (who
-- sorts first, so the relay) goes into one; Beta becomes the relay, and passes the other guild's
-- lines on to GUILD for Alfa.
;(function()
	local bgRoster = { { "Bg Alfa", 60, "WARRIOR", true }, { "Bg Beta", 60, "MAGE", true } }
	local Al = Client("Bg Alfa", "Nerdebg", { roster = bgRoster })
	local Be = Client("Bg Beta", "Nerdebg", { roster = bgRoster })
	local Ga = Client("Bg Gamma", "Nerdebg II", {})
	Advance(30)
	ok(Be.R.Relay("Nerdebg") == "Bg Alfa", "before the battleground Alfa relays")
	local function ACount(c) local k = 0 for _, t in ipairs(c.sent) do if t:sub(1, 2) == "A;" then k = k + 1 end end return k end
	local function Count(c, pat) local k = 0 for _, l in ipairs(Lines(c)) do if l:find(pat, 1, true) then k = k + 1 end end return k end

	Al.instance = "pvp"
	Al.Fire("PLAYER_ENTERING_WORLD")
	Advance(3)
	ok(Be.R.bgMates["Bg Alfa"] ~= nil, "Alfa says on GUILD that she is in a battleground")
	ok(Be.R.IAmRelay() and Be.R.Relay("Nerdebg") == "Bg Beta", "Beta relays at once, not 150 seconds later")
	ok(not Al.R.IAmRelay(), "nobody in a battleground relays, not even by her own count")

	Ga.env.C_ChatInfo.SendChatMessage("hei til BG", "GUILD")
	Advance(5)
	ok(Count(Al, "hei til BG") == 1, "the other guild's line reaches Alfa in the battleground, once")
	ok(Count(Be, "hei til BG") == 1, "Beta sees it once, not again from her own A")
	ok(ACount(Be) == 1, "Beta passes it on once (" .. ACount(Be) .. ")")
	ok(not Al.R.peers["Bg Beta"] or Al.R.peers["Bg Beta"].guild == "Nerdebg", "the line passed on doesn't make Beta a member of the other guild")

	Al.env.C_ChatInfo.SendChatMessage("hilsen fra BG", "GUILD")
	Advance(5)
	ok(Count(Ga, "hilsen fra BG") == 1, "what Alfa writes in the battleground reaches the other guild through Beta")

	-- Out again: Beta stops passing lines on, and Alfa relays again.
	Al.instance = nil
	Al.Fire("PLAYER_ENTERING_WORLD")
	Advance(3)
	ok(Be.R.bgMates["Bg Alfa"] == nil and Be.R.Relay("Nerdebg") == "Bg Alfa", "out of the battleground Alfa is the relay again")
	Ga.env.C_ChatInfo.SendChatMessage("alle ute", "GUILD")
	Advance(5)
	ok(ACount(Be) == 1 and Count(Al, "alle ute") == 1, "nothing is passed on when nobody is in a battleground")

	-- The game keeps addons quiet in the battleground: the zone in the roster tells Beta, once
	-- Alfa's last hello is older than a hello's time (the roster can be two minutes old).
	Al.instance, Al.lockdown = "pvp", true
	Al.Fire("PLAYER_ENTERING_WORLD")
	bgRoster[1][9] = "Alterac Valley"
	Be.Fire("GUILD_ROSTER_UPDATE")
	Advance(3)
	ok(Be.R.Relay("Nerdebg") == "Bg Alfa", "at first her hello a moment ago counts over the roster")
	Advance(80)
	ok(Be.R.bgMates["Bg Alfa"] == nil, "(Alfa couldn't say so)")
	ok(Be.R.IAmRelay(), "then the roster's zone keeps Alfa out of the relay")
	local before = ACount(Be)
	Ga.env.C_ChatInfo.SendChatMessage("stille BG", "GUILD")
	Advance(5)
	ok(Count(Al, "stille BG") == 1 and ACount(Be) == before + 1, "the roster's zone is enough to pass lines on")

	-- Out again while the roster still says Alterac Valley: her hello counts, so one relay, and
	-- the B kept back in the battleground is never sent.
	Al.instance, Al.lockdown = nil, nil
	Al.Fire("PLAYER_ENTERING_WORLD")
	Advance(3)
	ok(Be.R.Relay("Nerdebg") == "Bg Alfa" and Al.R.IAmRelay() and not Be.R.IAmRelay(), "out again, her hello counts though the roster still says Alterac Valley: one relay")
	local staleB = false
	for i = #Al.sent, 1, -1 do if Al.sentAt[i] < now - 3 then break end if Al.sent[i]:sub(1, 2) == "B;" then staleB = true end end
	ok(not staleB, "the B kept back in the battleground is dropped, not sent once out")
	before = ACount(Be)
	Ga.env.C_ChatInfo.SendChatMessage("ute igjen", "GUILD")
	Advance(5)
	ok(ACount(Be) == before and Count(Al, "ute igjen") == 1, "and nothing is passed on")
	bgRoster[1][9] = nil
	for _, c in ipairs({ Al, Be, Ga }) do c.loaded = false end
end)()

-- The relay still on 1.11 (1.12.3): it knows nothing of passing lines on, and 1.12.0-1.12.2
-- leave that to the relay, so the first after it with 1.12.3 does it, and only that one. A
-- relay with 1.12 does it itself, and nobody else.
;(function()
	local roster = { { "Old Aase", 60, "WARRIOR", true }, { "Old Bjorn", 60, "MAGE", true },
		{ "Old Cato", 60, "MAGE", true }, { "Old Dina", 60, "WARRIOR", true }, { "Old Eirik", 60, "MAGE", true } }
	local As = Client("Old Aase", "Nerdeold", { roster = roster, version = "1.11.2" })
	local Bj = Client("Old Bjorn", "Nerdeold", { roster = roster, version = "1.12.2" })
	local Ca = Client("Old Cato", "Nerdeold", { roster = roster, version = "1.12.3" })
	local Di = Client("Old Dina", "Nerdeold", { roster = roster, version = "1.12.3" })
	local Ei = Client("Old Eirik", "Nerdeold", { roster = roster, version = "1.12.3" })
	local Gu = Client("Old Gunn", "Nerdeold II", {})
	As.R.IPassOn = function() return false end      -- (as 1.11, which passes nothing on:
	As.R.BGMateOnline = function() return false end  -- neither this way nor 1.12.2's)
	Bj.R.IPassOn = Bj.R.IAmRelay                     -- (as 1.12.0-1.12.2: only as the relay)
	Advance(30)
	ok(Ca.R.Relay("Nerdeold") == "Old Aase", "Aase, on 1.11, is the relay")
	Di.instance = "pvp"
	Di.Fire("PLAYER_ENTERING_WORLD")
	Advance(3)
	local function ACount(c) local k = 0 for _, t in ipairs(c.sent) do if t:sub(1, 2) == "A;" then k = k + 1 end end return k end
	Gu.env.C_ChatInfo.SendChatMessage("til gammel relay", "GUILD")
	Advance(5)
	ok(has(Lines(Di), "til gammel relay"), "the other guild's line reaches Dina in the battleground all the same")
	ok(ACount(Bj) == 0 and ACount(Ca) == 1 and ACount(Ei) == 0,
		"Cato passes it on, the first after Aase with 1.12.3 (Bjorn's 1.12.2 leaves it to the relay); Eirik doesn't")

	-- Aase logs off: Bjorn, on 1.12.2, is the relay, and passes lines on himself.
	As.loaded = false
	Advance(200)
	ok(Ca.R.Relay("Nerdeold") == "Old Bjorn", "Bjorn is the relay now")
	Gu.env.C_ChatInfo.SendChatMessage("til ny relay", "GUILD")
	Advance(5)
	ok(ACount(Bj) == 1 and ACount(Ca) == 1 and ACount(Ei) == 0, "a relay with 1.12 passes it on itself, and nobody else")
	ok(has(Lines(Di), "til ny relay"), "and it reaches Dina")
	local R = Ca.R
	ok(R.VersionAtLeast("1.12.0", "1.12.0") and R.VersionAtLeast("1.13", "1.12.0") and not R.VersionAtLeast("1.11.9", "1.12.0")
		and R.VersionAtLeast("1.12.10", "1.12.9") and not R.VersionAtLeast(nil, "1.12.0") and not R.VersionAtLeast("?", "1.12.0"),
		"versions compared as numbers")
	for _, c in ipairs({ Bj, Ca, Di, Ei, Gu }) do c.loaded = false end
end)()

-- A newer Riket (1.12.3): heard from two players, the chat hears of it once a session and the
-- status strip shows it; one player alone, or a made-up version from one, says nothing.
;(function()
	-- (Olav has this version, as every other client here; Nina and Per a later one)
	local Vo = Client("Ver Olav", "Nerdever", {})
	local V1 = Client("Ver Nina", "Nerdever", { version = "50.0.0" })
	Advance(70)
	local function Told(c) local k = 0 for _, l in ipairs(c.prints) do if l:find("a newer Riket is out", 1, true) then k = k + 1 end end return k end
	ok(Told(Vo) == 0 and Vo.R.newer == nil, "one player with a newer version isn't enough")
	Vo.Fire("CHAT_MSG_ADDON", "NLRIKET1", "H;Nerdever;50.1.0;", "CHANNEL", "Ver Faker-X")
	ok(Told(Vo) == 0 and Vo.R.newer == nil, "nor a made-up version from one more")
	local V2 = Client("Ver Per", "Nerdever", { version = "50.0.0" })
	Advance(70)
	local mine = Vo.R.VERSION
	ok(Told(Vo) == 1 and Vo.R.newer == "50.0.0" and has(Vo.prints, "(50.0.0, you have " .. mine .. ")"),
		"two players have it: the chat hears of it, with both versions")
	Advance(200)
	ok(Told(Vo) == 1, "once a session, not with every hello")
	ok(Told(V1) == 0 and Told(V2) == 0 and V1.R.newer == nil, "those who have it hear nothing")
	Vo.ns.UI.Open(1)
	Vo.ns.UI.Refresh()
	local status = Vo.env.NLRiketFrame.status.text or ""
	ok(status:find("Riket 50.0.0 is out (you have " .. mine .. ")", 1, true), "and the guild window's status strip shows it: " .. status)
	V1.ns.UI.Open(1)
	V1.ns.UI.Refresh()
	ok(not (V1.env.NLRiketFrame.status.text or ""):find("is out", 1, true), "not for those who have it")
	for _, c in ipairs({ Vo, V1, V2 }) do c.loaded = false end
end)()

-- In a battleground (1.12.3) nothing from the channel reaches us: the other guilds stay as they
-- were when we went in, and the status strip says so. Out again, what wasn't heard since goes.
;(function()
	local Fa = Client("Frys Alfa", "Nerdefrys", {})
	local Fb = Client("Frys Beta", "Nerdefrys II", { roster = { { "Frys Beta", 60, "MAGE", true }, { "Frys Gamma", 42, "WARRIOR", true } } })
	Advance(90)
	local M = Fa.ns.Members
	local function Listed() for _, g in ipairs(Fa.R.Guilds()) do if g == "Nerdefrys II" then return true end end return false end
	ok(M.Get("Nerdefrys II") ~= nil and Listed(), "(the other guild's list has come)")
	Fa.instance = "pvp"
	Fa.Fire("PLAYER_ENTERING_WORLD")
	Advance(600)
	ok(M.Get("Nerdefrys II") ~= nil and Listed(), "in a battleground, long after: the other guild is still there, as when we went in")
	local _, per = Fa.R.RiketOnline()
	ok(per["Nerdefrys II"] == 1 and M.IsOnline("Frys Gamma"), "with its players with Riket, and its members online as then")
	ok(not Fa.R.OtherGuildOnline(), "(what decides who sends goes by what is heard, not by what is shown)")
	Fa.ns.UI.Open(1)
	Fa.ns.UI.Refresh()
	local status = Fa.env.NLRiketFrame.status.text or ""
	ok(status:find("Nerdefrys II", 1, true) and status:find("In a battleground: the other guilds as when you went in", 1, true),
		"the status strip shows it, and says why: " .. status)
	Fb.loaded = false   -- (Beta logs off meanwhile)
	Fa.instance = nil
	Fa.Fire("PLAYER_ENTERING_WORLD")
	Advance(1)
	ok(M.Get("Nerdefrys II") == nil and not Listed() and not M.IsOnline("Frys Gamma"), "out again: what was kept goes, as nothing was heard since")
	Fa.ns.UI.Refresh()
	ok(not (Fa.env.NLRiketFrame.status.text or ""):find("In a battleground", 1, true), "and the status strip no longer says so")
	Fa.loaded = false
end)()

-- The guild window's chat in a battleground (1.12.1): the game doesn't keep its guild chat
-- history up in there, so our own guild's lines come from the guild chat itself; once out, from
-- the history again. Each line once, all the way.
;(function()
	local roster = { { "Chat Dag", 60, "WARRIOR", true }, { "Chat Emma", 60, "MAGE", true } }
	local Dg = Client("Chat Dag", "Nerdechat", { roster = roster })
	local Em = Client("Chat Emma", "Nerdechat", { roster = roster })
	Advance(30)
	Dg.ns.UI.Open(1)
	Dg.env.NLRiketTabMembers.scripts.OnClick(Dg.env.NLRiketTabMembers)   -- (back to the window's guild chat)
	local CO = Dg.ns.UI.CO
	CO.Update()
	ok(CO.box and CO.box.shown and CO.clubMode, "the guild window shows the merged chat")
	local function Merged(pat)
		local k = 0
		for _, l in ipairs(rawget(CO.smf, "lines") or {}) do if l:find(pat, 1, true) then k = k + 1 end end
		return k
	end
	Em.env.C_ChatInfo.SendChatMessage("foer BG", "GUILD")
	Advance(1)
	ok(Merged("foer BG") == 1, "before the battleground our guild's lines come from the game's history, once")

	Dg.instance = "pvp"
	Dg.Fire("PLAYER_ENTERING_WORLD")
	Advance(3)
	ok(Dg.R.bgSince ~= nil and Merged("foer BG") == 1, "into a battleground: nothing lost or doubled")
	Dg.env.C_ChatInfo.SendChatMessage("skrevet i BG", "GUILD")
	Em.env.C_ChatInfo.SendChatMessage("svar til BG", "GUILD")
	Advance(1)
	ok(Merged("skrevet i BG") == 1 and Merged("svar til BG") == 1, "in there our own and our guild's lines still come, once each")
	CO.Fill()
	ok(Merged("skrevet i BG") == 1 and Merged("svar til BG") == 1 and Merged("foer BG") == 1, "drawn again in there: the same lines, once each")
	local since = Dg.R.bgSince
	Advance(10)
	Dg.R.wasInBG, Dg.R.bgSince = nil, nil   -- (a /reload in there)
	Dg.Fire("PLAYER_ENTERING_WORLD")
	Advance(1)
	ok(Dg.R.bgSince == since and Merged("skrevet i BG") == 1, "a /reload in there keeps when we went in, and the lines")

	Dg.instance = nil
	Dg.Fire("PLAYER_ENTERING_WORLD")
	Dg.Backfill()
	Advance(1)
	ok(Dg.R.bgSince == nil and Dg.R.char.bgSince == nil, "out again")
	ok(Merged("skrevet i BG") == 1 and Merged("svar til BG") == 1 and Merged("foer BG") == 1, "the game's history has them again: each once")
	Em.env.C_ChatInfo.SendChatMessage("etter BG", "GUILD")
	Advance(1)
	ok(Merged("etter BG") == 1, "and new lines come from the game's history again, once")
	ok(not has(Dg.prints, "in the guild window:") and not has(Dg.prints, "merge the guild chat"), "no errors")
	for _, c in ipairs({ Dg, Em }) do c.loaded = false end
end)()

-- The same as WoW: Forever really does it (1.12.3): in a battleground the guild chat event hands
-- text and sender as secrets. Riket can't read them, but the guild window shows them anyway,
-- each once, for this session only: never saved, never repeated to the other guilds.
;(function()
	local roster = { { "Sec Dag", 60, "WARRIOR", true }, { "Sec Emma", 60, "MAGE", true } }
	local Dg = Client("Sec Dag", "Nerdesecret", { roster = roster })
	local Em = Client("Sec Emma", "Nerdesecret", { roster = roster })
	Advance(30)
	Dg.secretChat = true
	Dg.ns.UI.Open(1)
	Dg.env.NLRiketTabMembers.scripts.OnClick(Dg.env.NLRiketTabMembers)
	local CO = Dg.ns.UI.CO
	CO.Update()
	local function Merged(pat)
		local k = 0
		for _, l in ipairs(rawget(CO.smf, "lines") or {}) do
			local s = Secrets.Unsecret(l)
			if type(s) == "string" and s:find(pat, 1, true) then k = k + 1 end
		end
		return k
	end
	Em.env.C_ChatInfo.SendChatMessage("sikkert foer", "GUILD")
	Advance(1)
	ok(Merged("sikkert foer") == 1, "before the battleground: from the game's history")

	Dg.instance = "pvp"
	Dg.Fire("PLAYER_ENTERING_WORLD")
	Advance(3)
	Dg.env.C_ChatInfo.SendChatMessage("hemmelig fra meg", "GUILD")
	Em.env.C_ChatInfo.SendChatMessage("hemmelig svar", "GUILD")
	Advance(1)
	ok(Merged("hemmelig fra meg") == 1 and Merged("hemmelig svar") == 1,
		"secret lines in the battleground show in the guild window, once each")
	local function Line(name, class, text)   -- (the sender as the game gave it in the link, its short name shown)
		local shown = class and ("|c" .. Dg.R.ClassColor(class) .. name .. "|r") or name
		return "|cffffd100[Nerdesecret]|r |Hplayer:" .. name .. "-CAMWOWEU5Realm2PvP|h[" .. shown .. "]|h: " .. text
	end
	ok(Merged(Line("Sec Emma", "MAGE", "hemmelig svar")) == 1,
		"as any other line: our guild, who wrote it (Ambiguate drops the realm), in class colour by the GUID")
	CO.Fill()
	ok(Merged("hemmelig fra meg") == 1 and Merged("hemmelig svar") == 1 and Merged("sikkert foer") == 1,
		"drawn again in there: the same lines, once each")
	ok(Merged(Line("Sec Dag", "WARRIOR", "hemmelig fra meg")) == 1, "our own too, the same after drawing again")
	Dg.secretGuid = true
	Em.env.C_ChatInfo.SendChatMessage("med skjult guid", "GUILD")
	Advance(1)
	ok(Merged(Line("Sec Emma", "MAGE", "med skjult guid")) == 1,
		"the GUID secret too (as WoW: Forever does): in class colour all the same, through the game's own calls")
	Dg.Fire("CHAT_MSG_GUILD", Secrets.Secret("hvem er jeg"), Secrets.Secret("Ukjent Person-CAMWOWEU5Realm2PvP"),
		"", "", "", "", 0, 0, "", 0, 99, Secrets.Secret("Player-1-Ukjent Person"))
	ok(Merged("|cffffd100[Nerdesecret]|r |Hplayer:Ukjent Person-CAMWOWEU5Realm2PvP|h[Ukjent Person]|h: hvem er jeg") == 1,
		"someone the game knows no class for: the name as it is, no error")
	CO.Fill()
	ok(Merged(Line("Sec Emma", "MAGE", "med skjult guid")) == 1 and Merged("hvem er jeg") == 1, "drawn again: each as before, once")
	local secretLink = Secrets.Secret("player:Sec Emma-CAMWOWEU5Realm2PvP")
	CO.LinkClicked(CO.smf, secretLink, Secrets.Secret("[Sec Emma]"), "LeftButton")
	ok(has(Dg.prints, "click that name in your normal chat window"), "clicking a secret name: it says where instead, no error")
	Dg.secretGuid = nil
	local saved = false
	for _, e in ipairs(Dg.R.db.chatLog) do if Secrets.IsSecret(e.x) or Secrets.IsSecret(e.a) then saved = true end end
	ok(not saved, "secrets are never put in the saved chat log")
	ok(not has(Dg.sent, "hemmelig"), "nor sent anywhere")

	Dg.instance = nil
	Dg.Fire("PLAYER_ENTERING_WORLD")
	Dg.Backfill()
	Advance(1)
	ok(Merged("hemmelig fra meg") == 1 and Merged("hemmelig svar") == 1, "out again: from the game's history, once each")
	ok(#Dg.ns.Chat.secret == 0, "and the secret lines kept in there are let go")
	Dg.Fire("CHAT_MSG_GUILD", Secrets.Secret("i et encounter"), Secrets.Secret("Sec Emma-CAMWOWEU5Realm2PvP"))
	ok(#Dg.ns.Chat.secret == 0, "a secret outside a battleground (an encounter) isn't kept: the game's history has it")
	local errors = false
	for _, l in ipairs(Dg.R.db.log) do if l:find("error", 1, true) or l:find("couldn't", 1, true) then errors = true end end
	ok(not errors and not has(Dg.prints, "in the guild window:"), "no errors")
	for _, c in ipairs({ Dg, Em }) do c.loaded = false end
end)()

-- Special feature "NL 1 and NL 2 in chat" (1.12): the other guilds' lines say [NL n] instead of
-- the whole name, in the chat windows and in the guild window's chat. Off at first.
;(function()
	local S1 = Client("Short One", "Nerdelandslaget IV", {})
	local S2 = Client("Short Two", "Nerdealtslaget", {})
	Advance(30)
	local Short = S2.ns.Chat.Short
	ok(S2.R.db.features.shortNames == false and Short("Nerdelandslaget II") == "Nerdelandslaget II", "off at first: the whole name")
	S1.env.C_ChatInfo.SendChatMessage("kort navn av", "GUILD")
	Advance(5)
	ok(has(Lines(S2), "[Nerdelandslaget IV] |Hplayer:Short One"), "the whole name in chat while off")

	S2.ns.UI.Open(1)
	local check = S2.ns.UI.featuresPanel and S2.ns.UI.featuresPanel.checks.shortNames
	ok(check and check.label.text == "NL 1 and NL 2 in chat", "a tick for it among the special features")
	check.checked = true
	check.scripts.OnClick(check)
	ok(S2.R.db.features.shortNames == true, "ticking it keeps it")
	ok(Short("Nerdelandslaget") == "NL 1" and Short("Nerdelandslaget II") == "NL 2" and Short("Nerdelandslaget X") == "NL 10",
		"Nerdelandslaget is NL 1, Nerdelandslaget II NL 2 and so on")
	ok(Short("Nerdealtslaget") == "Nerdealtslaget" and Short("Nerdelandslaget XI") == "Nerdelandslaget XI" and Short("Nerdelandslaget 2") == "Nerdelandslaget 2",
		"every other guild keeps its name")
	S1.env.C_ChatInfo.SendChatMessage("kort navn paa", "GUILD")
	Advance(5)
	ok(has(Lines(S2), "[NL 4] |Hplayer:Short One|h[") and has(Lines(S2), "kort navn paa"), "the chat windows say [NL 4]")
	ok(S2.ns.UI.CO.Text("Nerdelandslaget II", "Cato Cobalt", "hei"):find("[NL 2]", 1, true), "and so does the guild window's chat")
	ok(not S1.R.db.features.shortNames and S1.ns.UI.CO.Text("Nerdelandslaget II", "Cato Cobalt", "hei"):find("[Nerdelandslaget II]", 1, true),
		"only for whoever ticked it")
	for _, c in ipairs({ S1, S2 }) do c.loaded = false end
end)()

-- Without the channel: falls back to GUILD (own guild only), no errors.
local E = Client("Eirik Edge", "Nerdelandslaget", { noChannel = true })
Advance(30)
ok(E.R.ready and E.R.ChannelID() == nil, "a client without the channel still starts")

-- Garbage while the guild window is open (1.12): a network as busy as two guilds of 500 members,
-- the window on Members with offline players shown. (The clients above are left out of it.)
-- Now and then a whole run makes two or three times the garbage, the code from before 1.12 too
-- (950 KB in 2 of 6 runs of 1.11.2; per minute alike, so not one task): over a limit, the bench
-- runs once more and the second counts. A real rise shows twice.
;(function()
	local function Bench(mode)
		for _, o in ipairs(clients) do o.joined, o.loaded, o.opts.noChannel = false, false, true end   -- (earlier clients leave)
		local r = Meter.Bench(3, mode)
		print(r.text)
		if r.openKB >= 1000 or r.closedKB >= 1000 then
			for _, o in ipairs(clients) do o.joined, o.loaded = false, false end
			r = Meter.Bench(3, mode)
			print("once more: " .. r.text)
		end
		return r
	end
	local b = Bench()
	ok(b.listed > 900, "the Members page lists everyone (" .. b.listed .. ")")
	ok(b.draws <= 10, "a few redraws a minute, not one for every message (" .. b.draws .. ")")
	ok(b.openKB < 1000, ("the open window makes little garbage: %d KB a minute"):format(b.openKB))
	ok(b.passedOn == 0 and not b.shortShown, "nobody in a battleground: nothing passed on, whole guild names")

	-- The same with 10 of the guild in a battleground and NL names on (1.12): held to the plain
	-- bench's limits (its garbage varies by a third from run to run either way).
	local g = Bench("both")
	-- (the first lines come before X is ready and has read the roster)
	ok(g.passedOn >= g.otherLines - 8 and g.passedOn <= g.otherLines, ("the other guilds' lines are passed on, once (%d of %d)"):format(g.passedOn, g.otherLines))
	ok(g.shortShown, "the chat says [NL 2]")
	ok(g.draws <= 10, "no more redraws (" .. g.draws .. ")")
	ok(g.openKB < 1000 and g.closedKB < 1000, ("battlegrounds and NL names: little garbage, %d KB a minute open, %d closed"):format(g.openKB, g.closedKB))
	ok(g.openMS < b.openMS * 2 + 10, ("nor time: %.1f ms of Lua a minute, %.1f without (shared CI machines vary)"):format(g.openMS, b.openMS))
end)()

print(("%d/%d checks passed"):format(checks - fails, checks))
os.exit(fails == 0 and 0 or 1)
