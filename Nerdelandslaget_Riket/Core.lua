-- Nerdelandslaget: Riket. One guild chat, one list of who is online and one list of everyone's
-- professions for every guild with "nerd" or "nørd" in its name (Nerdelandslaget, Nerdelandslaget II,
-- Nerdealtslaget...). A standalone addon: it needs nothing else, and sits beside Xnik's
-- Nerdelandslaget suite without sharing anything with it (its own channel, data and commands).
--
-- The guilds meet in a hidden chat channel (addon messages only; it never shows in chat). If it
-- can't be joined, messages go to GUILD, which reaches at least our own guild.
--
-- Messages (prefix NLRIKET1, fields separated by ';', free text last):
--   H;guild;version                       I have Riket (when ready, then every minute)
--   C;guild;author;text                   a line of that guild's /g, sent by its relay
--   O;guild;stamp;part;parts;online;members;entries
--                                         who is online in that guild, sent by its relay
--                                         entries: name,level,classID joined by '/'
--   F;guild;stamp;part;parts;entries      who in that guild is offline, last online within 30
--                                         days, newest first; sent by its relay now and then, when
--                                         nothing else waits. entries: name,level,classID,rank,days
--   P;guild;classID;level;professions     my professions: skillLine.rank.max joined by ','
--   K;skillLine;link                      the link to one of my professions
--   Q                                     please send me your professions
--   W;name;skillLine                      name: please send your recipes in that profession
--   X;skillLine;stamp;part;parts;recipes  my recipes in a profession (parts 0: not read yet);
--                                         recipes: the first id, then each the step from the one
--                                         before, in base 36, joined by ','
--   M;guild;copper                        how much gold my character carries (1.7), now and then;
--                                         no copper: I no longer share it, forget mine
--   E;guild;ilvl;gs;quality               my character's gear (1.9): average item level, GearScore
--                                         (GearScoreLite's formula) and the item quality most of
--                                         it has; with every 5th hello and soon after a change
--   T;guild;stamp;part;parts;entries      the public guild notes in that guild (1.8), sent by its
--                                         relay with F; entries: name,note joined by '/', a '/'
--                                         in a note sent as '\'. Officer notes never travel.
--   S;guild;on;when;by                    Discord verification (Verify.lua): on or off in that
--   V;guild;part;parts;chunk              guild; a player's code signed by Riket's bot, in parts;
--   U;name;when                           the admin taking a player's verification back
--   B;guild                               I am in a battleground (1.12), on GUILD: the channel
--                                         doesn't reach in there, GUILD does. Every minute.
--   A;guild;author;text                   a C line passed on, on GUILD, while someone of our
--                                         guild is in a battleground: by the relay, or if it is
--                                         older than 1.12, the first after it with 1.12.3 (R.IPassOn)
--
-- A guild's relay is its member with Riket whose name sorts first among those heard in the last
-- 150 seconds. Only the relay repeats its guild's /g and roster, so every line crosses once
-- (receivers drop a repeat within 20 seconds, in case two think they are the relay).
-- A member in a battleground never relays: the channel doesn't reach in there.
-- Nothing is verified: a message says what its sender says.
-- WoW Forever runs Midnight's secret values: anything the game hands us is checked first.

local ADDON_NAME, ns = ...

local R = {}
ns.R = R

R.PREFIX = "NLRIKET1"
R.CHANNEL = "NLRiketNet"
R.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "0"
R.HELLO_EVERY = 60     -- seconds between our "I have Riket"
R.PEER_FOR = 150       -- a member with Riket counts as online this long after we last heard him
R.MAX_BYTES = 250      -- an addon message at most (the game's limit is 255)
R.MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\media\\"

local DEFAULTS = {
	toChatFrame = true,   -- the other guilds' /g shows in the chat windows that show our /g
	window = {},
	tab = 1,
	profFilter = 0,       -- 0 = every profession
	profOffline = false,  -- the professions list shows players who are offline too
	memberSort = { key = "guild", desc = false },   -- the Members list's sort: name, level, guild, rank or zone
	memberOffline = false, -- the Members list shows members who are offline too
	-- Special features, each off until ticked (the button in the guild window's top bar).
	-- Gear is shared with the others either way; the tick only shows the columns.
	features = { gear = false, jOpensRiket = false, shortNames = false },
	verifyOn = {},         -- [guild] = { on, t = when set, by = who }: Discord verification, off until set
	proofs = {},           -- [name] = { id, discord, t, code }: Discord codes checked against the bot's key
	revoked = {},          -- [name] = when: the admin took back that player's codes from then and older
	roster = {},          -- [name] = { g = guild, l = level, c = class, r = rank index, s = when last online }
	ranks = {},           -- [guild] = { [index] = rank name }
	mapButton = true,
	mapAngle = 200,
	debug = false,
	-- discord = "name": this player's Discord name, for every character on the account. Riket
	-- stays off until it is set.
	discords = {},        -- [character] = Discord name, as each one's Riket says it
	notes = {},           -- [name] = { g = guild, n = public guild note }: every guild's notes, for the search
	gold = {},            -- [name] = { g = guild, c = copper, t = when heard }: the war chest
	shareGold = true,     -- we tell the others how much gold we carry (/riket gold off)
	gear = {},            -- [name] = { g = guild, i = item level, s = GearScore, q = quality most worn, t = when heard }
	crafters = {},        -- [name] = { guild, class, level, profs = { [skillLine] = { rank, max } }, links, t }
	recipes = {},         -- [name] = { [skillLine] = { s = recipes as X sends them, n = how many, t } }
	chatLog = {},         -- the last lines of every guild's /g, for the window
	log = {},
}
local CHAR_DEFAULTS = {
	profs = {},           -- [skillLine] = { rank, max, name }: what the profession window said last
	links = {},           -- [skillLine] = the profession's link, from the profession window
	recipes = {},         -- [skillLine] = the recipes this character knows, as X sends them
	noteAsked = false,    -- whether we have offered to put the Discord name in this character's guild note
}

---------------------------------------------------------------------------
-- Secret values (Midnight's rules, active on Forever)
---------------------------------------------------------------------------

local issecretvalue = issecretvalue
function R.IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
-- The value if it can be read, else nil. Use before any comparison or arithmetic.
function R.Plain(v)
	if v == nil or R.IsSecret(v) then return nil end
	return v
end
local IsSecret, Plain = R.IsSecret, R.Plain

---------------------------------------------------------------------------
-- Events: any number of handlers per event
---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local events = {}
function R.On(event, fn)
	if not events[event] then
		if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
		events[event] = {}
		frame:RegisterEvent(event)
	end
	table.insert(events[event], fn)
end
frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(events[event] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok then R.Log("error in", event, err) end
	end
end)

---------------------------------------------------------------------------
-- Log (in the saved data; /riket debug shows it in chat as it happens)
---------------------------------------------------------------------------

function R.Log(...)
	local parts = {}
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		parts[i] = IsSecret(v) and "<secret>" or tostring(v)
	end
	local line = date("%H:%M:%S ") .. table.concat(parts, " ")
	if not R.db then return end
	local log = R.db.log
	log[#log + 1] = line
	while #log > 300 do table.remove(log, 1) end
	if R.db.debug then print("|cffe8642bRiket|r " .. line) end
end

function R.Print(msg) print("|cffe8642bRiket:|r " .. tostring(msg)) end

---------------------------------------------------------------------------
-- Names and guilds
---------------------------------------------------------------------------

-- A character's name without its realm. Forever's names ("First Surname") are one across the
-- realm group, and the realm part is an internal id the server won't take back.
function R.Name(full)
	if type(full) ~= "string" or IsSecret(full) or full == "" then return nil end
	return full:match("^([^%-]+)") or full
end

-- Forever's names are "First Surname", and the game may give us only the first part of our own
-- (while the roster and everyone else see the whole). Our full name is found by our GUID in the
-- guild roster, by being the only roster name that starts with ours, or by hearing our own
-- hello come back on the channel.
function R.Me()
	return R.fullName or R.Name(UnitName("player"))
end

function R.LearnName(full)
	full = R.Name(full)
	if not full or full == R.fullName then return end
	local short = R.Name(UnitName("player"))
	R.fullName = full
	if R.db and short and short ~= full then   -- what was kept under the short name was us
		R.db.crafters[short] = nil
		R.db.discords[short] = nil
		R.db.gold[short] = nil   -- (or our gold counts twice in the war chest)
	end
	if R.db and R.Discord() then R.db.discords[full] = R.Discord() end
	R.Log("my name", full)
	R.Changed("me")
end

function R.FindMyName()
	if R.fullName then return R.fullName end
	local short = R.Name(UnitName("player"))
	if short and short:find(" ", 1, true) then R.LearnName(short) return short end
	if not (GetNumGuildMembers and GetGuildRosterInfo) then return nil end
	local guid = UnitGUID and R.Plain(UnitGUID("player"))
	local prefix = short and (short .. " ")
	local match, count = nil, 0
	for i = 1, R.Plain((GetNumGuildMembers())) or 0 do
		local ok, full, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, rguid = pcall(GetGuildRosterInfo, i)
		local name = ok and R.Name(R.Plain(full))
		if name then
			if guid and R.Plain(rguid) == guid then R.LearnName(name) return name end
			if name == short then return nil end   -- the game's name is our whole name after all
			if prefix and name:sub(1, #prefix) == prefix then match, count = name, count + 1 end
		end
	end
	if count == 1 then R.LearnName(match) return match end
	return nil
end

-- Is this a guild of the network? Every guild with "nerd" or "nørd" (1.4.6) in its name, any
-- case. (lower() knows only A to Z, so Ø becomes ø by hand: both are two bytes in UTF-8.)
-- Asked for every message that comes in, so each name's answer is kept (a few dozen names at
-- most; the list starts over if something sends many made-up ones).
R.GUILD_WORDS = { "nerd", "n\195\184rd" }
local nerdNames, nerdCount = {}, 0
function R.IsNerdGuild(name)
	if type(name) ~= "string" or IsSecret(name) then return false end
	local known = nerdNames[name]
	if known ~= nil then return known end
	local low = name:lower():gsub("\195\152", "\195\184")
	local yes = false
	for _, word in ipairs(R.GUILD_WORDS) do
		if low:find(word, 1, true) then yes = true break end
	end
	if nerdCount >= 200 then nerdNames, nerdCount = {}, 0 end
	nerdNames[name], nerdCount = yes, nerdCount + 1
	return yes
end

-- Our guild's name, or nil when we are in no guild of the network.
function R.MyGuild()
	if not IsInGuild() then return nil end
	local g = GetGuildInfo("player")
	if R.IsNerdGuild(g) then return g end
	return nil
end

-- A guild name as it may travel in a field.
function R.CleanGuild(g)
	if not R.IsNerdGuild(g) or #g > 32 or g:find("[;|/,]") then return nil end
	return g
end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

-- s cut to at most max bytes, never in the middle of a UTF-8 character.
function R.Cut(s, max)
	if type(s) ~= "string" or #s <= max then return s end
	local cut = max
	while cut > 0 do
		local b = s:byte(cut + 1)
		if not b or b < 0x80 or b >= 0xC0 then break end
		cut = cut - 1
	end
	return s:sub(1, cut)
end

-- The first n - 1 ';' fields of s and the rest of it as field n; nil if s has fewer.
-- Lower case for searching, Æ Ø Å too (lower() knows only A to Z).
function R.Fold(s)
	if type(s) ~= "string" then return "" end
	return (s:lower():gsub("\195\134", "\195\166"):gsub("\195\152", "\195\184"):gsub("\195\133", "\195\165"))
end

function R.Split(s, n)
	if type(s) ~= "string" then return nil end
	local out, pos = {}, 1
	for i = 1, n - 1 do
		local a = s:find(";", pos, true)
		if not a then return nil end
		out[i] = s:sub(pos, a - 1)
		pos = a + 1
	end
	out[n] = s:sub(pos)
	return out
end

-- "now", "4m", "2h", "3d"
function R.Ago(t)
	if type(t) ~= "number" then return "" end
	local s = math.max(0, time() - t)
	if s < 60 then return "now" end
	if s < 3600 then return math.floor(s / 60) .. "m" end
	if s < 86400 then return math.floor(s / 3600) .. "h" end
	return math.floor(s / 86400) .. "d"
end

local CLASS_ID = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7,
	MAGE = 8, WARLOCK = 9, MONK = 10, DRUID = 11, DEMONHUNTER = 12, EVOKER = 13 }
local CLASS_FILE = {}
for file, id in pairs(CLASS_ID) do CLASS_FILE[id] = file end
function R.ClassID(file) return CLASS_ID[file or ""] or 0 end
function R.ClassFile(id) return CLASS_FILE[tonumber(id) or 0] end

function R.ClassColor(file)
	local c
	if file and C_ClassColor and C_ClassColor.GetClassColor then c = C_ClassColor.GetClassColor(file) end
	if not c and file and RAID_CLASS_COLORS then c = RAID_CLASS_COLORS[file] end
	if not c then return "ffe8dcb5" end
	if c.GenerateHexColor then return c:GenerateHexColor() end
	return string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
end

function R.ClassName(name, file) return "|c" .. R.ClassColor(file) .. tostring(name) .. "|r" end

local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
function R.Changed(what, ...)
	for _, fn in ipairs(listeners) do
		local ok, err = pcall(fn, what, ...)
		if not ok then R.Log("listener error", err) end
	end
end

-- Opens a whisper to name in the chat box.
function R.Whisper(name)
	if not name then return end
	for _, fn in ipairs({ ChatFrameUtil and ChatFrameUtil.SendTell or false, ChatFrame_SendTell or false }) do   -- (false, not nil: ipairs stops at nil)
		if type(fn) == "function" and pcall(fn, name) then return end
	end
end

function R.Invite(name)
	local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
	if name and fn then pcall(fn, name) end
end

---------------------------------------------------------------------------
-- The hidden channel and the send queue
---------------------------------------------------------------------------

local BURST, REFILL, QUEUE_MAX = 5, 1.25, 60   -- messages at once, seconds per new one, waiting at most
local queue, tokens, lastRefill = {}, BURST, 0
local later = {}   -- what can wait (who is offline): sent only when the queue is empty, one message
                   -- always kept back for the guild chat

function R.ChannelID()
	local id = GetChannelName and GetChannelName(R.CHANNEL)
	if type(id) ~= "number" or IsSecret(id) or id <= 0 then return nil end
	return id
end

function R.JoinChannel()
	if R.ChannelID() then return true end
	if not R.MyGuild() then return false end   -- only members of the network sit in it
	local join = JoinTemporaryChannel or JoinChannelByName
	if not join then return false end
	local ok, err = pcall(join, R.CHANNEL)
	if not ok then R.Log("joining the channel failed:", err) end
	return ok
end

-- "NLRiketNet", "6. NLRiketNet" or "NLRiketNet - ..."
local function IsOurChannel(name)
	if type(name) ~= "string" or IsSecret(name) then return false end
	local base = name:gsub("^%d+%.%s*", "")
	base = base:match("^(.-) %- ") or base
	return base:lower() == R.CHANNEL:lower()
end

local function ChannelFilter(_, _, _, _, _, channelString, _, _, _, _, channelBase)
	return IsOurChannel(channelString) or IsOurChannel(channelBase)
end

local function SendOne(m)
	local dist, target = "GUILD", nil
	local id = m.dist ~= "GUILD" and R.ChannelID()
	if id then
		dist, target = "CHANNEL", id
	elseif not IsInGuild() then
		return true                    -- nowhere to send it: drop
	end
	local ok, res = pcall(C_ChatInfo.SendAddonMessage, R.PREFIX, m.text, dist, target)
	if not ok then
		R.Log("send failed", dist, res)
		return true
	end
	local E = Enum and Enum.SendAddonMessageResult
	if E and res ~= nil and res ~= E.Success then
		if res == E.AddonMessageThrottle or res == E.ChannelThrottle then return false end
		R.Log("send result", res, dist)
	end
	return true
end

local function Flush()
	local now = GetTime()
	tokens = math.min(BURST, tokens + (now - lastRefill) / REFILL)
	lastRefill = now
	if #queue == 0 and #later == 0 then return end
	if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return end
	while #queue > 0 and tokens >= 1 do
		if SendOne(queue[1]) then
			table.remove(queue, 1)
			tokens = tokens - 1
		else
			tokens = 0
			return
		end
	end
	while #queue == 0 and #later > 0 and tokens >= 2 do
		if SendOne(later[1]) then
			table.remove(later, 1)
			tokens = tokens - 1
		else
			tokens = 0
			return
		end
	end
end

-- key: a newer message with the same key replaces one still waiting in the queue.
-- canWait: it goes after everything else (see `later`). dist "GUILD": on GUILD, not the channel.
function R.Send(text, key, canWait, dist)
	if not R.ready then return end
	local q = canWait and later or queue
	local m = { text = R.Cut(text, R.MAX_BYTES), key = key }
	if dist then m.dist = dist end   -- (a field more in the constructor would make every message bigger)
	if key then
		for i, w in ipairs(q) do
			if w.key == key then q[i] = m return end
		end
	end
	if #q >= QUEUE_MAX then table.remove(q, 1) end
	q[#q + 1] = m
end

-- Drops a message still waiting with that key (one that no longer holds).
function R.Unsend(key)
	for i = #queue, 1, -1 do
		if queue[i].key == key then table.remove(queue, i) end
	end
end

local handlers = {}
function R.Handle(kind, fn) handlers[kind] = fn end

R.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
	if IsSecret(prefix) or IsSecret(text) or IsSecret(sender) or prefix ~= R.PREFIX or type(text) ~= "string" then return end
	if not R.MyGuild() then return end   -- outside the network we hear nothing
	if not R.Discord() then return end   -- nor before the Discord name is set
	local who = R.Name(sender)
	if not who then return end
	if not R.fullName and R.lastHello and text == R.lastHello and who ~= R.Me() then
		local short = R.Me()
		if short and who:sub(1, #short + 1) == short .. " " then R.LearnName(who) end   -- our own hello, under our whole name
	end
	if who == R.Me() then return end
	local kind, rest = text:match("^(%u);?(.*)$")
	local fn = kind and handlers[kind]
	if not fn then return end
	local ok, err = pcall(fn, rest, who)
	if not ok then R.Log("handler error", kind, err) end
end)

---------------------------------------------------------------------------
-- Who has Riket, and each guild's relay
---------------------------------------------------------------------------

R.peers = {}   -- [name] = { guild, t, version }

---------------------------------------------------------------------------
-- Discord names: every player sets theirs once, and Riket starts only then
---------------------------------------------------------------------------

-- A Discord name as typed: trimmed, without separators or escape codes, 2 to 32 bytes.
function R.CleanDiscord(s)
	if type(s) ~= "string" or IsSecret(s) then return nil end
	s = s:gsub("[%c;|/,]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	s = R.Cut(s, 32)
	if #s < 2 then return nil end
	return s
end

-- (asked for every message that comes in: cleaned once for each name set)
local rawDiscord, cleanDiscord = nil, nil
function R.Discord()
	if not R.db then return nil end
	local raw = R.db.discord
	if raw ~= rawDiscord or raw == nil then rawDiscord, cleanDiscord = raw, R.CleanDiscord(raw) end
	return cleanDiscord
end

function R.DiscordOf(name)
	if not name or not R.db then return nil end
	if name == R.Me() then return R.Discord() end
	return R.db.discords[name]
end

local Start
function R.SetDiscord(name)
	local d = R.CleanDiscord(name)
	if not d or not R.db then return false end
	R.db.discord = d
	local me = R.Me()
	if me then R.db.discords[me] = d end
	if R.ready then R.Hello() elseif Start then Start() end
	R.Changed("discord")
	return true
end

function R.Heard(name, guild, version, discord)
	guild = R.CleanGuild(guild)
	if not name or not guild then return end
	discord = R.CleanDiscord(discord)
	if discord and R.db then R.db.discords[name] = discord end
	local p = R.peers[name]
	local fresh = not p or p.guild ~= guild or time() - p.t > R.PEER_FOR
	p = p or {}
	p.guild, p.t = guild, time()
	if version and version ~= "" then p.version = version end
	R.peers[name] = p
	if fresh then R.Changed("peer", name, guild) end
	if version then R.NoteVersion(name, version) end
end

-- A newer Riket than ours (1.12.3), heard in hellos. It counts once two players have it, so one
-- made-up hello can't call it out. R.newer: the newest such version, shown in the guild
-- window's status strip; the chat hears of it once a session.
R.newerBy = {}   -- [version] = { [name] = true }: who has a version newer than ours
local newerCount = 0
local myVersionKnown = R.VERSION:match("^%d+%.%d+") ~= nil
function R.NoteVersion(name, v)
	if type(v) ~= "string" or not v:match("^%d%d?%d?%.%d%d?%d?%.%d%d?%d?$") then return end
	if not myVersionKnown or R.VersionAtLeast(R.VERSION, v) then return end
	if R.newer and R.VersionAtLeast(R.newer, v) then return end
	local by = R.newerBy[v]
	if not by then
		if newerCount >= 20 then R.newerBy, newerCount = {}, 0 end   -- (made-up versions: never more than 20 kept)
		by = {}
		R.newerBy[v], newerCount = by, newerCount + 1
	end
	by[name] = true
	local players = 0
	for _ in pairs(by) do players = players + 1 end
	if players < 2 then return end
	R.newer = v
	if not R.toldNewer then
		R.toldNewer = true
		R.Print(("a newer Riket is out (%s, you have %s). Update it in the CurseForge app."):format(v, R.VERSION))
	end
	R.Changed("newer")
end

---------------------------------------------------------------------------
-- Battlegrounds: cross-realm, so the channel doesn't reach in there; GUILD does. A member in one
-- says so on GUILD (B), and our relay passes the other guilds' lines on to GUILD (A). When the
-- game keeps addons quiet in there, the zone in the guild roster tells the relay instead.
---------------------------------------------------------------------------

R.BG_ZONES = { ["Alterac Valley"] = true, ["Warsong Gulch"] = true, ["Arathi Basin"] = true }
R.bgMates = {}   -- [name] = when that member of our guild last said B

function R.InBG()
	if not IsInInstance then return false end
	local ok, inside, kind = pcall(IsInInstance)
	if not ok then return false end
	kind = Plain(kind)
	return Plain(inside) == true and (kind == "pvp" or kind == "arena")
end

-- (Members keeps who the roster puts in a battleground, as it reads the roster: asked here for
-- every chat line, it costs a lookup, not a walk through the guild.)
local NONE = {}
local function RosterInBG() return ns.Members and ns.Members.inBG or NONE end

-- The roster is read every two minutes or so, so its zone can be old: it counts only for a
-- member we haven't heard on the channel since the last hello (nothing gets out of a
-- battleground onto the channel; out of one, the first thing Riket does is say hello).
local function RosterSaysBG(name, now)
	if not RosterInBG()[name] then return false end
	local p = R.peers[name]
	return not p or now - p.t > R.HELLO_EVERY + 15
end

-- Is this member of our guild in a battleground: said so lately, or the roster says so?
function R.InBGNow(name)
	local now = time()
	local t = R.bgMates[name]
	if t and now - t <= R.PEER_FOR then return true end
	return RosterSaysBG(name, now)
end

-- Is anyone else with Riket in our guild in a battleground (so our relay passes lines on)?
function R.BGMateOnline()
	local now = time()
	for name, t in pairs(R.bgMates) do
		if now - t <= R.PEER_FOR then return true end
		R.bgMates[name] = nil
	end
	if not R.db then return false end
	local me = R.Me()
	for name in pairs(RosterInBG()) do
		if name ~= me and R.db.discords[name] and RosterSaysBG(name, now) then return true end
	end
	return false
end

function R.SayInBG()
	local g = R.MyGuild()
	if g and R.ready and R.InBG() then R.Send("B;" .. g, "B", false, "GUILD") end
end

-- B;guild
R.Handle("B", function(rest, who)
	local g = R.CleanGuild((rest:match("^([^;]*)")))
	if g and g == R.MyGuild() then
		if not R.bgMates[who] then R.Log("in a battleground:", who) end
		R.bgMates[who] = time()
	end
end)

-- The name of a guild's relay: its member with Riket heard lately whose name sorts first (we
-- count ourselves for our own guild). Nobody in a battleground relays.
function R.Relay(guild)
	local best
	local mine = guild == R.MyGuild()
	if mine and not R.InBG() then best = R.Me() end
	local now = time()
	for name, p in pairs(R.peers) do
		if p.guild == guild and now - p.t <= R.PEER_FOR and (not best or name < best)
			and not (mine and R.InBGNow(name)) then best = name end
	end
	return best
end

function R.IAmRelay()
	local g = R.MyGuild()
	return g ~= nil and R.Me() ~= nil and R.Relay(g) == R.Me()
end

-- Is version v (from a hello) at least want ("a.b.c")? A missing or odd version counts as older.
-- (Asked for every hello and every line passed on: no tables made.)
local function Parts(v)
	local a, b, c = v:match("^(%d+)%.(%d+)%.?(%d*)")
	return tonumber(a), tonumber(b), tonumber(c) or 0
end
function R.VersionAtLeast(v, want)
	if type(v) ~= "string" or type(want) ~= "string" then return false end
	local a1, a2, a3 = Parts(v)
	if not a1 then return false end
	local b1, b2, b3 = Parts(want)
	if not b1 then return true end
	if a1 ~= b1 then return a1 > b1 end
	if a2 ~= b2 then return a2 > b2 end
	return a3 >= b3
end
R.PASSES_ON_SINCE = "1.12.0"   -- the first version whose relay passes lines on (A) to a battleground
R.TAKES_OVER_SINCE = "1.12.3"  -- the first that does it in an older relay's place (R.IPassOn)

-- Do I pass the other guilds' lines on to those of us in a battleground (A)? The relay's job,
-- if it has 1.12. A relay older than that doesn't know it, and then nobody did (1.12.0-1.12.2
-- leave it to the relay): so then it is the first after it, outside a battleground, with
-- 1.12.3 or later. Exactly one, as long as everyone hears the same hellos.
function R.IPassOn()
	local g, me = R.MyGuild(), R.Me()
	if not g or not me or R.InBG() then return false end
	local relay = R.Relay(g)
	if relay == me then return true end
	local rp = relay and R.peers[relay]
	if rp and R.VersionAtLeast(rp.version, R.PASSES_ON_SINCE) then return false end
	local now = time()
	for name, p in pairs(R.peers) do
		if name < me and p.guild == g and now - p.t <= R.PEER_FOR
			and R.VersionAtLeast(p.version, R.TAKES_OVER_SINCE) and not R.InBGNow(name) then return false end
	end
	return true
end

-- Is someone with Riket in another guild online (so there is anyone to send our guild to)?
function R.OtherGuildOnline()
	local mine, now = R.MyGuild(), time()
	for _, p in pairs(R.peers) do
		if p.guild ~= mine and now - p.t <= R.PEER_FOR then return true end
	end
	return false
end

-- The guilds of the network we know of, ours first, then the others heard lately.
-- Is this member with Riket one to show (the lists, the counts)? Heard lately; or, while we are
-- in a battleground, where nothing from the channel reaches us, heard when we went in (1.12.3:
-- the other guilds stay as they were then). For what is shown only: who relays goes by R.PEER_FOR.
function R.ShownPeer(p, now)
	return now - p.t <= R.PEER_FOR or (R.bgSince ~= nil and R.bgSince - p.t <= R.PEER_FOR)
end

function R.Guilds()
	local out, seen, now = {}, {}, time()
	local mine = R.MyGuild()
	if mine then out[1], seen[mine] = mine, true end
	for _, p in pairs(R.peers) do
		if not seen[p.guild] and R.ShownPeer(p, now) then
			seen[p.guild] = true
			out[#out + 1] = p.guild
		end
	end
	table.sort(out, function(a, b)
		if a == mine then return true elseif b == mine then return false end
		return a < b
	end)
	return out
end

-- H;guild;version;discord (before 1.3 without the Discord name; a client from then reads the
-- version and the name together as its version, which it only ever shows in /riket status)
R.Handle("H", function(rest, who)
	local f = R.Split(rest, 3) or R.Split(rest, 2)
	if f then R.Heard(who, f[1], f[2], f[3]) end
	R.bgMates[who] = nil   -- (nobody says hello in a battleground: out of it)
end)

-- (In a battleground only B: a hello there would make us the relay of a guild we can't reach.)
function R.Hello()
	local g = R.MyGuild()
	if g and R.InBG() then
		R.SayInBG()
	elseif g then
		R.lastHello = "H;" .. g .. ";" .. R.VERSION .. ";" .. (R.Discord() or "")
		R.Send(R.lastHello, "H")
		R.hellos = (R.hellos or 0) + 1
		if R.hellos % R.GOLD_EVERY == 1 then
			R.SendGold()
			R.GearNow()
			if ns.Verify then ns.Verify.Hello() end
		end
	end
end

---------------------------------------------------------------------------
-- The war chest: every Riket says how much gold its character carries, and everyone adds up
-- the last we heard from each (from the last R.GOLD_KEEP seconds), offline ones too.
---------------------------------------------------------------------------

R.GOLD_EVERY = 5               -- with every 5th hello (and soon after the gold changes)
R.GOLD_KEEP = 60 * 86400       -- a character not heard from in 60 days is left out
R.GOLD_MAX = 99999999999       -- the most a character can carry (9,999,999g 99s 99c)

local function CleanCopper(c)
	c = tonumber(R.Plain(c))
	if not c or c ~= c or c < 0 or c > R.GOLD_MAX then return nil end
	return math.floor(c)
end

function R.MyMoney()
	if type(GetMoney) ~= "function" then return nil end
	local ok, c = pcall(GetMoney)
	return ok and CleanCopper(c) or nil
end

-- What we know of our own: kept with the others, so the sum counts us too.
local function KeepMine()
	local me, g, c = R.Me(), R.MyGuild(), R.MyMoney()
	if not me or not R.db then return nil end
	if not g or not c or not R.db.shareGold then
		R.db.gold[me] = nil
		return nil
	end
	local e = R.db.gold[me]   -- (asked for at every look at the war chest: kept, not made anew)
	if type(e) ~= "table" then e = {} R.db.gold[me] = e end
	e.g, e.c, e.t = g, c, time()
	return g, c
end

function R.SendGold()
	if not R.ready then return end
	local g, c = KeepMine()
	if g then
		R.Send("M;" .. g .. ";" .. c, "M")
	elseif R.MyGuild() and not R.db.shareGold then
		R.Send("M;" .. R.MyGuild() .. ";", "M")   -- forget mine
	end
	R.Changed("gold")
end

R.Handle("M", function(rest, who)
	local f = R.Split(rest, 2)
	if not f then return end
	local g, c = R.CleanGuild(f[1]), CleanCopper(f[2])
	if g and f[2] == "" then   -- that player has stopped sharing
		R.db.gold[who] = nil
		R.Changed("gold", who)
		return
	end
	if not g or not c then return end
	R.db.gold[who] = { g = g, c = c, t = time() }
	R.Changed("gold", who)
end)

-- The war chest: copper in all, and how many characters it is from.
function R.GoldTotal()
	if not R.db then return 0, 0 end
	KeepMine()
	local sum, n, now = 0, 0, time()
	for name, e in pairs(R.db.gold) do
		if type(e) ~= "table" or type(e.c) ~= "number" or now - (e.t or 0) > R.GOLD_KEEP then
			R.db.gold[name] = nil
		else
			sum, n = sum + e.c, n + 1
		end
	end
	return sum, n
end

-- How many have Riket online right now (us too), and per guild (in a battleground: as when we
-- went in).
function R.RiketOnline()
	local n, per, now = 0, {}, time()
	local mine = R.MyGuild()
	if R.ready and mine then n, per[mine] = 1, 1 end
	for _, p in pairs(R.peers) do
		if R.ShownPeer(p, now) then
			n = n + 1
			per[p.guild] = (per[p.guild] or 0) + 1
		end
	end
	return n, per
end

-- 1234567 -> "1,234,567"
function R.Thousands(n)
	local s = tostring(math.floor(n or 0))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- Copper as gold: "1,234g", or with silver and copper too ("1,234g 5s 6c") when full.
function R.FormatGold(copper, full)
	copper = math.floor(copper or 0)
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	if not full then return R.Thousands(g) .. "g" end
	return ("%sg %ds %dc"):format(R.Thousands(g), s, c)
end

-- Soon after the gold changes (a loot, a repair), but at most once in 30 seconds.
local goldSoon = false
R.On("PLAYER_MONEY", function()
	if goldSoon or not R.ready then return end
	goldSoon = true
	C_Timer.After(30, function()
		goldSoon = false
		R.SendGold()
	end)
end)

---------------------------------------------------------------------------
-- Gear: every Riket works out its character's average item level and GearScore from what it
-- wears, and tells the others (E). The game shows nobody else's gear without an inspect.
---------------------------------------------------------------------------

R.GEAR_KEEP = 60 * 86400       -- a character not heard from in 60 days is left out
R.GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }   -- not the shirt (4) or tabard (19)

-- GearScoreLite's numbers (its informationLite.lua and GearScore_GetItemScore).
R.GS_SLOT = {
	INVTYPE_HEAD = 1, INVTYPE_NECK = 0.5625, INVTYPE_SHOULDER = 0.75, INVTYPE_CHEST = 1, INVTYPE_ROBE = 1,
	INVTYPE_WAIST = 0.75, INVTYPE_LEGS = 1, INVTYPE_FEET = 0.75, INVTYPE_WRIST = 0.5625, INVTYPE_HAND = 0.75,
	INVTYPE_FINGER = 0.5625, INVTYPE_TRINKET = 0.5625, INVTYPE_CLOAK = 0.5625,
	INVTYPE_2HWEAPON = 2, INVTYPE_WEAPON = 1, INVTYPE_WEAPONMAINHAND = 1, INVTYPE_WEAPONOFFHAND = 1,
	INVTYPE_SHIELD = 1, INVTYPE_HOLDABLE = 1,
	INVTYPE_RANGED = 0.3164, INVTYPE_RANGEDRIGHT = 0.3164, INVTYPE_THROWN = 0.3164, INVTYPE_RELIC = 0.3164,
}
R.GS_FORMULA = {
	A = { [4] = { 91.45, 0.65 }, [3] = { 81.375, 0.8125 }, [2] = { 73, 1 } },                      -- item level above 120
	B = { [4] = { 26, 1.2 }, [3] = { 0.75, 1.8 }, [2] = { 8, 2 }, [1] = { 0, 2.25 } },              -- 120 and below
}
R.GS_SCALE = 1.8618

-- One item's GearScore, as GearScoreLite counts it; nil for what it doesn't count.
-- (Heirlooms count as rares at their own item level: GearScoreLite's 187.05 is Wrath's.)
function R.ItemScore(quality, ilvl, equipLoc)
	local slot = R.GS_SLOT[equipLoc]
	if not slot or type(quality) ~= "number" or type(ilvl) ~= "number" then return nil end
	local scale = 1
	if quality == 5 then quality, scale = 4, 1.3
	elseif quality == 0 or quality == 1 then quality, scale = 2, 0.005
	elseif quality == 7 then quality = 3 end
	local f = (ilvl > 120 and R.GS_FORMULA.A or R.GS_FORMULA.B)[quality]
	if not f then return nil end
	return math.max(0, math.floor((ilvl - f[1]) / f[2] * slot * R.GS_SCALE * scale))
end

-- What our character wears: average item level (17 slots; a two-hander counts twice, an empty
-- slot as 0), GearScore, and the quality most of it has. nil while an item isn't loaded yet.
function R.MyGear()
	local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if type(GetInventoryItemLink) ~= "function" or type(getInfo) ~= "function" then return nil end
	local hunter = select(2, UnitClass("player")) == "HUNTER"
	local levels, gs, worn, count = 0, 0, 0, {}
	for _, slot in ipairs(R.GEAR_SLOTS) do
		local link = Plain(GetInventoryItemLink("player", slot))
		if link then
			local ok, _, _, quality, ilvl, _, _, _, _, equipLoc = pcall(getInfo, link)
			quality, ilvl, equipLoc = Plain(quality), Plain(ilvl), Plain(equipLoc)
			if not ok or type(ilvl) ~= "number" or type(quality) ~= "number" then return nil end
			levels, worn = levels + ilvl, worn + 1
			count[quality] = (count[quality] or 0) + 1
			if equipLoc == "INVTYPE_2HWEAPON" and slot == 16 then levels = levels + ilvl end   -- it fills the off hand too
			local s = R.ItemScore(quality, ilvl, equipLoc) or 0
			if hunter and slot == 16 then s = s * 0.3164 end
			if hunter and slot == 18 then s = s * 5.3224 end
			gs = gs + s
		end
	end
	if worn == 0 then return 0, 0, 1 end
	local most, best = nil, 0
	for q, n in pairs(count) do
		if n > best or (n == best and q > most) then most, best = q, n end
	end
	return math.floor(levels / #R.GEAR_SLOTS), math.floor(gs), most
end

local function KeepGear()
	local me, g = R.Me(), R.MyGuild()
	if not me or not g or not R.db then return nil end
	local i, s, q = R.MyGear()
	if not i then return nil end
	local e = R.db.gear[me]   -- (asked for at every look at the Members list: kept, not made anew)
	if type(e) ~= "table" then e = {} R.db.gear[me] = e end
	e.g, e.i, e.s, e.q, e.t = g, i, s, q, time()
	return g, i, s, q
end

local lastGear
function R.SendGear()
	if not R.ready or not R.MyGuild() then return end
	local g, i, s, q = KeepGear()
	if not g then return false end
	local text = "E;" .. g .. ";" .. i .. ";" .. s .. ";" .. q
	if text ~= lastGear or (R.hellos or 0) % R.GOLD_EVERY == 1 then R.Send(text, "E") end
	lastGear = text
	R.Changed("gear")
	return true
end

local function CleanNumber(v, max)
	v = tonumber(v)
	if not v or v ~= v or v < 0 or v > max then return nil end
	return math.floor(v)
end

-- E;guild;ilvl;gs;quality
R.Handle("E", function(rest, who)
	local f = R.Split(rest, 4)
	if not f then return end
	local g, i, s, q = R.CleanGuild(f[1]), CleanNumber(f[2], 1000), CleanNumber(f[3], 99999), CleanNumber(f[4], 7)
	if not g or not i or not s or not q then return end
	R.db.gear[who] = { g = g, i = i, s = s, q = q, t = time() }
	R.Changed("gear", who)
end)

-- A character's gear as last heard, or nil: { i = item level, s = GearScore, q = quality }.
function R.GearOf(name)
	if not name or not R.db then return nil end
	if name == R.Me() and R.ready then KeepGear() end
	local e = R.db.gear[name]
	if type(e) ~= "table" or type(e.i) ~= "number" or type(e.s) ~= "number" then return nil end
	if time() - (e.t or 0) > R.GEAR_KEEP then
		R.db.gear[name] = nil
		return nil
	end
	return e
end

-- Soon after the gear changes, once it has settled (a whole set swapped at once is one message).
local gearSoon, gearTries = false, 0
local function GearSoon(wait)
	if gearSoon or not R.ready then return end
	gearSoon = true
	C_Timer.After(wait or 10, function()
		gearSoon = false
		if R.SendGear() == false and gearTries < 6 then   -- an item not loaded yet: try again, a while
			gearTries = gearTries + 1
			GearSoon(10)
		else
			gearTries = 0
		end
	end)
end
R.On("PLAYER_EQUIPMENT_CHANGED", function() gearTries = 0 GearSoon() end)
-- With the hellos that carry the gold: at the start, then now and then.
function R.GearNow()
	if R.SendGear() == false then GearSoon(10) end
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------

R.onReady = {}
function R.WhenReady(fn) R.onReady[#R.onReady + 1] = fn end

local function Defaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			Defaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

R.On("ADDON_LOADED", function(name)
	if name ~= ADDON_NAME then return end
	NLRiketDB = NLRiketDB or {}
	R.db = Defaults(NLRiketDB, DEFAULTS)
	NLRiketCharDB = NLRiketCharDB or {}
	R.char = Defaults(NLRiketCharDB, CHAR_DEFAULTS)
	R.Changed("loaded")
end)

R.On("PLAYER_LOGIN", function()
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, R.PREFIX) end
	local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
	if add then
		for _, ev in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_CHANNEL",
			"CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
			pcall(add, ev, ChannelFilter)
		end
	end
	lastRefill = GetTime()
	C_Timer.NewTicker(0.3, Flush)
end)

-- Join a while after logging in, once General and Trade have their numbers, so ours never
-- takes one of theirs; then say hello and start the parts. Without a Discord name nothing
-- starts: the window asks for it, and setting it starts everything.
local loggedIn, starting = false, false
Start = function()
	if R.ready or starting or not loggedIn then return end
	R.FindMyName()
	if not R.Discord() then
		R.waiting = true
		R.Changed("needsDiscord")
		return
	end
	starting, R.waiting = true, false
	local me = R.Me()
	if me then R.db.discords[me] = R.Discord() end
	R.JoinChannel()
	C_Timer.After(2, function()
		R.ready = true
		R.Log("ready", R.VERSION, "guild", R.MyGuild(), "channel", R.ChannelID())
		R.Hello()
		C_Timer.NewTicker(R.HELLO_EVERY, R.Hello)
		for _, fn in ipairs(R.onReady) do
			local ok, err = pcall(fn)
			if not ok then R.Log("start error", err) end
		end
		R.Changed("ready")
	end)
end
local started = false
R.On("PLAYER_ENTERING_WORLD", function()
	-- Into a battleground or out of one: say so at once, not at the next hello.
	-- (A B the game kept back in there is dropped: sent now, it could come after our hello.)
	local bg = R.InBG()
	if not bg and R.wasInBG then R.Unsend("B") end
	if R.ready and (bg or R.wasInBG) then R.Hello() end
	-- R.bgSince: when we went in (the guild window's chat takes our own guild's lines from the
	-- guild chat itself from then on: the game's chat history isn't kept up in there). Kept for
	-- the character, so a /reload in there doesn't move it.
	local changed = bg ~= (R.wasInBG == true)
	R.wasInBG = bg
	if changed then
		local kept = R.char and R.char.bgSince
		R.bgSince = bg and ((kept and time() - kept < 7200 and kept) or time()) or nil
		R.Changed("bg")
	end
	if R.char then R.char.bgSince = R.bgSince end
	if started then return end
	started = true
	C_Timer.After(10, function()
		loggedIn = true
		Start()
	end)
end)

-- Rejoin if something (a chat addon, a /leave) dropped us.
R.On("CHANNEL_UI_UPDATE", function()
	if R.ready and not R.ChannelID() then
		C_Timer.After(5, function() if not R.ChannelID() then R.JoinChannel() end end)
	end
end)

-- A new guild: say hello there at once.
R.On("PLAYER_GUILD_UPDATE", function()
	if not R.ready then
		if R.waiting and R.MyGuild() then R.Changed("needsDiscord") end
		return
	end
	if R.MyGuild() then R.JoinChannel() end
	R.Hello()
	R.Changed("guild")
end)
