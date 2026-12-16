-- Members: who is online in every guild of the network. Our own guild comes live from the
-- game's roster; each other guild's relay sends its online members (O) every two minutes, and
-- at once when someone with Riket in another guild comes online. A guild nobody has sent for
-- five and a half minutes is shown as unknown.
-- Guild ranks (1.2) travel beside the list, so a client from before then still reads it: G is
-- one digit per member in the list's order (the rank's index, 0 = guild master), N the names.
-- Who is offline (1.4.3): every guild's members are kept between sessions (R.db.roster), with
-- when each was last online. Our own guild's come from the roster; each other guild's relay
-- sends its members offline within the last 30 days (F) when the channel has room, and anyone
-- seen in an online list is kept too, so a relay from before 1.4.3 still fills it in part.
-- Guild notes (1.8), for the Members page's search: our own guild's from the roster, each other
-- guild's public notes from its relay (T), sent with F. Officer notes stay in their own guild.

local ADDON_NAME, ns = ...
local R = ns.R
local Plain = R.Plain

local M = {}
ns.Members = M

M.SEND_EVERY = 120
M.KEEP = 330
M.PARTS_MAX = 20
M.OFFLINE_DAYS = 30       -- members offline longer are neither sent nor shown
M.OFFLINE_EVERY = 900     -- a relay sends who is offline this often
M.OFFLINE_GAP = 180       -- and not again sooner, however many come online
M.OFFLINE_PARTS_MAX = 40  -- about 280 members, the most recent
M.NOTE_PARTS_MAX = 16     -- about 90 guild notes, online members' first, then the most recent

M.guilds = {}        -- [guild] = { list = { { name, level, class, zone, rank, rankIndex } }, online, members, t, own, ranks, stamp, from }
M.inBG = {}          -- [name] = true: online members of our guild in a battleground, as the roster says
M.rev = 0            -- counts the changes to the guilds' lists (see Index below)
local assembling = {} -- [guild] = { stamp, from, parts, got, n }
local rankNames = {}  -- [guild] = { [index] = name }, from N
local rankDigits = {} -- [guild] = { stamp, from, digits }, from G, until the list it belongs to is in
local offAssembling = {} -- [guild] = { stamp, from, parts, got, n }, for F
local noteAssembling = {} -- [guild] = { stamp, from, parts, got, n }, for T
M.officer = {}            -- [name] = officer note: our own guild's, if our rank may read them; never sent

-- A guild note safe to keep, send and show: no separators, escape codes or control characters,
-- trimmed, at most 31 bytes (the game's limit). Nil if nothing is left.
local function CleanNote(s)
	if type(s) ~= "string" or R.IsSecret(s) then return nil end
	s = s:gsub("[;|\\%c]", ""):match("^%s*(.-)%s*$")
	s = R.Cut(s, 31)
	return s ~= "" and s or nil
end
M.CleanNote = CleanNote

-- A member's public guild note, from any guild, or nil.
function M.NoteOf(name)
	local k = R.db and R.db.notes[name]
	return type(k) == "table" and k.n or nil
end

-- A member's officer note (our own guild only, and only if our rank may read them), or nil.
function M.OfficerNoteOf(name) return M.officer[name] end

-- Guild g's notes are now these ([name] = note); the ones it had before are forgotten.
local function SetNotes(g, notes)
	for name, k in pairs(R.db.notes) do
		if type(k) ~= "table" or k.g == g then R.db.notes[name] = nil end
	end
	for name, n in pairs(notes) do R.db.notes[name] = { g = g, n = n } end
end

-- A rank name safe to send and to show: no separators, no escape codes, at most 20 bytes.
local function CleanRank(s)
	if type(s) ~= "string" then return nil end
	s = s:gsub("[;/|]", "")
	s = R.Cut(s, 20)
	return s ~= "" and s or nil
end

function M.RankName(guild, index)
	if type(index) ~= "number" then return nil end
	local e = M.guilds[guild]
	local names = (e and e.ranks) or rankNames[guild] or (R.db and R.db.ranks[guild])
	return names and names[index]
end

---------------------------------------------------------------------------
-- Everyone in the guilds, online or not, kept between sessions
---------------------------------------------------------------------------

local DAY = 86400

-- Notes a member of guild g, last online at `seen` (or offline since we don't know when, if the
-- game didn't say: m.days == false).
local function Keep(m, g, seen)
	if not (R.db and m.name) then return end
	local k = R.db.roster[m.name]
	if not k then k = {} R.db.roster[m.name] = k end
	if k.g ~= g then k.s = nil end
	k.g, k.l, k.c = g, m.level or k.l, m.class or k.c
	if m.rankIndex then k.r = m.rankIndex end
	if not k.s or seen > k.s then k.s = seen end
	k.u = (m.days == false) or nil
end

-- A guild's members as one of its lists says: everyone online and offline. Members of g in
-- neither have left it, or were away too long. (Who is in the lists is marked with a number
-- that counts up, so no table is made for it at each roster update.)
local listed, marks = {}, 0
local function Replace(g, online, offline)
	local t = time()
	marks = marks + 1
	if marks % 100 == 0 then listed = {} end   -- (now and then, the names of those long gone go)
	for _, m in ipairs(online) do listed[m.name] = marks Keep(m, g, t) end
	for _, m in ipairs(offline) do listed[m.name] = marks Keep(m, g, t - (m.days or 0) * DAY) end   -- (days false: unknown)
	for name, k in pairs(R.db.roster) do
		if k.g == g and listed[name] ~= marks then R.db.roster[name] = nil end
	end
end

-- Forgets members not online for longer than OFFLINE_DAYS.
function M.Prune()
	if not R.db then return end
	local limit = time() - M.OFFLINE_DAYS * DAY
	for name, k in pairs(R.db.roster) do
		if type(k) ~= "table" or not k.s or k.s < limit then R.db.roster[name] = nil end
	end
	for name in pairs(R.db.notes) do   -- (and the notes of those forgotten)
		if not R.db.roster[name] then R.db.notes[name] = nil end
	end
end

-- Members of the guilds who are offline, last online within OFFLINE_DAYS: { name, guild, level,
-- class, rankIndex, rank, seen, unknown }. The Members page asks at every redraw, so the list
-- and its entries are Riket's own, filled in again each time: read them, don't keep or change
-- them.
local offList, offPool, offTurn = {}, {}, 0
function M.Offline()
	if not R.db then return {} end
	local t = time()
	local limit = t - M.OFFLINE_DAYS * DAY
	offTurn = offTurn + 1
	local n = 0
	for name, k in pairs(R.db.roster) do
		if type(k) == "table" and k.g and k.s and k.s >= limit and not M.IsOnline(name) then
			local o = offPool[name]
			if not o then o = { name = name } offPool[name] = o end
			o.guild, o.level, o.class, o.rankIndex = k.g, k.l, k.c, k.r
			o.rank, o.seen, o.unknown, o.turn = M.RankName(k.g, k.r), math.min(k.s, t), k.u, offTurn
			n = n + 1
			offList[n] = o
		end
	end
	for i = n + 1, #offList do offList[i] = nil end
	for name, o in pairs(offPool) do
		if o.turn ~= offTurn then offPool[name] = nil end
	end
	return offList
end

-- The average level of every guild's members, online or last online within OFFLINE_DAYS (the
-- same rule for every guild: the others' lists send no one away longer), and how many that is.
-- Nil while no one's level is known.
function M.AverageLevel()
	if not R.db then return nil, 0 end
	local limit = time() - M.OFFLINE_DAYS * DAY
	local sum, n = 0, 0
	for _, k in pairs(R.db.roster) do
		local l = type(k) == "table" and k.g and k.s and k.s >= limit and tonumber(k.l)
		if l and l >= 1 then sum, n = sum + l, n + 1 end
	end
	if n == 0 then return nil, 0 end
	return sum / n, n
end

-- Days since a roster member was last online, or nil if the game doesn't say.
local function DaysOffline(i)
	if not GetGuildRosterLastOnline then return nil end
	local ok, y, mo, d, h = pcall(GetGuildRosterLastOnline, i)
	if not ok then return nil end
	y, mo, d, h = Plain(y), Plain(mo), Plain(d), Plain(h)
	if type(y) ~= "number" and type(mo) ~= "number" and type(d) ~= "number" and type(h) ~= "number" then return nil end
	return (tonumber(y) or 0) * 365 + (tonumber(mo) or 0) * 30 + (tonumber(d) or 0) + (tonumber(h) or 0) / 24
end

-- Our own guild's members, from the game's roster: list = online, offline = the rest last
-- online within OFFLINE_DAYS, most recent first.
-- The roster is read again at every roster update, which in a big guild comes often, mostly
-- with nothing new. So each member keeps one table from one reading to the next (as do the
-- lists), and "members" is said only when something the window shows has changed: who is in
-- the guild, online or offline, their level, class, rank, zone, notes, or a new day offline.
local ownPool, ownReads = {}, 0   -- [name] = that member of our guild, as last read
local rankScratch = {}

-- Puts v in m[key]; true if it was something else.
local function Put(m, key, v)
	if m[key] == v then return false end
	m[key] = v
	return true
end

local function Day(d) return d and math.floor(d) or d end   -- (nil and false as they are)

local function ByDays(a, b)
	if (a.days or 1e9) ~= (b.days or 1e9) then return (a.days or 1e9) < (b.days or 1e9) end
	return a.name < b.name
end

-- Is this member of our guild in the lists of the last reading?
local function Listed(m) return m ~= nil and m.read == ownReads and m.where ~= false end

local function KeepNote(g, m)
	local k = R.db.notes[m.name]
	if m.note then
		if type(k) == "table" and k.g == g then k.n = m.note else R.db.notes[m.name] = { g = g, n = m.note } end
	elseif k ~= nil and (type(k) ~= "table" or k.g == g) then
		R.db.notes[m.name] = nil
	end
	M.officer[m.name] = m.officer
end

function M.ReadOwn()
	local g = R.MyGuild()
	if not g then return nil end
	local total = Plain((GetNumGuildMembers())) or 0
	local e = M.guilds[g]
	if not (e and e.own) then
		e = { list = {}, offline = {}, ranks = {}, own = true }
		M.guilds[g] = e
	end
	ownReads = ownReads + 1
	local changed = e.members ~= total
	local list, offline, nOn, nOff = e.list, e.offline, 0, 0
	for k in pairs(rankScratch) do rankScratch[k] = nil end
	for k in pairs(M.inBG) do M.inBG[k] = nil end
	for i = 1, total do
		local ok, name, rank, rankIndex, level, _, zone, note, officer, online, _, class = pcall(GetGuildRosterInfo, i)
		name = ok and R.Name(Plain(name))
		local m = name and ownPool[name]
		if name and not (m and m.read == ownReads) then   -- (a name twice in the roster: once is enough)
			if not m then m = { name = name } ownPool[name] = m end
			m.read = ownReads
			rank, rankIndex = Plain(rank), Plain(rankIndex)
			if type(rankIndex) ~= "number" then rankIndex = nil end
			if rankIndex and not rankScratch[rankIndex] then rankScratch[rankIndex] = CleanRank(rank) end
			local c = Put(m, "level", Plain(level))
			c = Put(m, "class", Plain(class)) or c
			c = Put(m, "rank", rank) or c
			c = Put(m, "rankIndex", rankIndex) or c
			c = Put(m, "note", CleanNote(Plain(note))) or c
			c = Put(m, "officer", CleanNote(Plain(officer))) or c
			local where
			if Plain(online) then
				where = "on"
				c = Put(m, "zone", Plain(zone)) or c
				if m.zone and R.BG_ZONES[m.zone] then M.inBG[name] = true end
				m.days = nil
				nOn = nOn + 1
				list[nOn] = m
			else
				local days = DaysOffline(i) or false
				if Day(days) ~= Day(m.days) then c = true end   -- (the hours tick on: not a change)
				m.zone, m.days = nil, days
				where = false
				if not days or days <= M.OFFLINE_DAYS then
					where = "off"
					nOff = nOff + 1
					offline[nOff] = m
				end
			end
			if Put(m, "where", where) or c then changed = true end
		end
	end
	for i = nOn + 1, #list do list[i] = nil end
	for i = nOff + 1, #offline do offline[i] = nil end
	for name, m in pairs(ownPool) do   -- gone from the roster
		if m.read ~= ownReads then
			ownPool[name] = nil
			if m.where then changed = true end
		end
	end
	table.sort(offline, ByDays)
	local same = true
	for k, v in pairs(rankScratch) do if e.ranks[k] ~= v then same = false end end
	for k in pairs(e.ranks) do if rankScratch[k] == nil then same = false end end
	if not same then
		local ranks = {}
		for k, v in pairs(rankScratch) do ranks[k] = v end
		e.ranks, changed = ranks, true
	end
	e.online, e.members, e.t = nOn, total, time()
	if R.db and nOn > 0 then   -- (a roster still loading lists nobody, not even us)
		Replace(g, list, offline)
		if next(e.ranks) then R.db.ranks[g] = e.ranks end
		for i = 1, nOn do KeepNote(g, list[i]) end
		for i = 1, nOff do KeepNote(g, offline[i]) end
		for name, k in pairs(R.db.notes) do   -- (the notes of those no longer listed go)
			if type(k) ~= "table" or (k.g == g and not Listed(ownPool[name])) then R.db.notes[name] = nil end
		end
		for name in pairs(M.officer) do
			if not Listed(ownPool[name]) then M.officer[name] = nil end
		end
	end
	if not R.fullName then R.FindMyName() end
	if changed then
		M.rev = M.rev + 1
		R.Changed("members")
	end
	return e, changed
end

-- This character's public guild note and roster index, or nil while the roster isn't in.
function M.MyNote()
	local me = R.Me()
	local total = Plain((GetNumGuildMembers())) or 0
	for i = 1, total do
		local ok, name, _, _, _, _, _, note = pcall(GetGuildRosterInfo, i)
		if ok and R.Name(Plain(name)) == me then return Plain(note) or "", i end
	end
	return nil
end

function M.CanEditNote()
	if not CanEditPublicNote then return false end
	local ok, can = pcall(CanEditPublicNote)
	return ok and Plain(can) and true or false
end

-- Writes this character's public guild note (31 bytes at most). True if the game took it.
function M.WriteNote(text)
	text = R.Cut(tostring(text or ""), 31)
	local guid = UnitGUID and Plain(UnitGUID("player"))
	if C_GuildInfo and C_GuildInfo.SetNote and guid then
		if pcall(C_GuildInfo.SetNote, guid, text, true) then return true end
	end
	local _, index = M.MyNote()
	if GuildRosterSetPublicNote and index then
		return (pcall(GuildRosterSetPublicNote, index, text))
	end
	return false
end

-- Who is in the guilds' online lists, by name: asked for every row of the Professions page and
-- every chat line, so it is looked up in an index instead of read through every list each time.
-- The index is made again when a list changes (M.rev counts that) or one runs out (M.KEEP).
local fresh, classes = {}, {}   -- [name] = true, in a list fresh enough to show; [name] = class, from any list
local indexRev, indexUntil = -1, 0
local NONE = {}
local function Index()
	local t = time()
	if indexRev == M.rev and t <= indexUntil then return end
	indexRev, indexUntil = M.rev, math.huge
	for k in pairs(fresh) do fresh[k] = nil end
	for k in pairs(classes) do classes[k] = nil end
	for g, e in pairs(M.guilds) do
		local shown = M.Get(g) ~= nil
		-- (a list kept past its time in a battleground goes when we are out: M.rev changes then)
		if shown and not e.own and e.t + M.KEEP >= t then indexUntil = math.min(indexUntil, e.t + M.KEEP) end
		for _, m in ipairs(e.list or NONE) do
			if shown then fresh[m.name] = true end
			if m.class and classes[m.name] == nil then classes[m.name] = m.class end
		end
	end
end

-- Is this player online? Everyone who shares professions runs Riket, and Riket says hello every
-- minute; the guilds' online lists cover the rest.
function M.IsOnline(name)
	if not name then return false end
	if name == R.Me() then return true end
	local p = R.peers[name]
	if p and time() - p.t <= R.PEER_FOR then return true end
	Index()
	return fresh[name] == true
end

-- A player's class (its file name, "MAGE"), from whatever Riket knows of them: the guilds'
-- online lists, the members kept between sessions, the professions board. Nil if none says.
function M.ClassOf(name)
	if not name then return nil end
	Index()
	if classes[name] then return classes[name] end
	local k = R.db and R.db.roster[name]
	if type(k) == "table" and k.c then return k.c end
	local c = R.db and R.db.crafters[name]
	if type(c) == "table" and c.class then return c.class end
	return nil
end

-- A guild's entry if it is fresh enough to show, else nil. In a battleground, where no list
-- reaches us, the lists fresh when we went in stay (1.12.3).
function M.Get(guild)
	local e = M.guilds[guild]
	if e and (e.own or time() - e.t <= M.KEEP or (R.bgSince ~= nil and R.bgSince - e.t <= M.KEEP)) then return e end
	return nil
end

-- In or out of a battleground: what counts as fresh changes, so the index is made again.
R.OnChange(function(what) if what == "bg" then M.rev = M.rev + 1 end end)

function M.Ask()
	if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
end

local stamp = 0
function M.Send()
	if not R.ready or not R.IAmRelay() or not R.OtherGuildOnline() then return end
	local own = M.ReadOwn()
	if not own then return end
	local g = R.MyGuild()
	stamp = stamp % 999 + 1
	local head = ("O;%s;%d;99;99;%d;%d;"):format(g, stamp, own.online, own.members)
	local budget = R.MAX_BYTES - #head
	local parts, counts, cur, len = {}, {}, {}, 0   -- len: the part so far, joined by '/'
	for _, m in ipairs(own.list) do
		local e = m.name .. "," .. (m.level or 0) .. "," .. R.ClassID(m.class)
		if #cur > 0 and len + 1 + #e > budget then
			parts[#parts + 1], counts[#parts + 1] = table.concat(cur, "/"), #cur
			cur, len = {}, 0
		end
		len = len + (#cur > 0 and 1 or 0) + #e
		cur[#cur + 1] = e
	end
	parts[#parts + 1], counts[#parts + 1] = table.concat(cur, "/"), #cur   -- (nobody online still says so)
	local n = math.min(#parts, M.PARTS_MAX)
	local listed = 0
	for i = 1, n do
		R.Send(("O;%s;%d;%d;%d;%d;%d;%s"):format(g, stamp, i, n, own.online, own.members, parts[i]), "O" .. i)
		listed = listed + counts[i]
	end
	-- the ranks of the members just sent, one digit each, then the rank names
	local digits = {}
	for i = 1, listed do
		local ri = own.list[i].rankIndex
		digits[i] = (ri and ri >= 0 and ri <= 9) and tostring(ri) or "-"
	end
	R.Send(R.Cut(("G;%s;%d;%s"):format(g, stamp, table.concat(digits)), R.MAX_BYTES), "G")
	local names, last = {}, 0
	for i = 0, 9 do
		names[i + 1] = own.ranks[i] or ""
		if own.ranks[i] then last = i + 1 end
	end
	if last > 0 then R.Send(R.Cut("N;" .. g .. ";" .. table.concat(names, "/", 1, last), R.MAX_BYTES), "N") end
end

-- Who in our guild is offline, for the other guilds. Only the relay sends it, OFFLINE_GAP apart
-- at the closest, and only when the channel has nothing else to send.
local offStamp, lastOffline = 0, nil
function M.SendOffline()
	if not R.ready or not R.IAmRelay() or not R.OtherGuildOnline() then return end
	if lastOffline and GetTime() - lastOffline < M.OFFLINE_GAP then return end
	local own = M.ReadOwn()
	if not own or #own.list == 0 then return end
	lastOffline = GetTime()
	local g = R.MyGuild()
	offStamp = offStamp % 999 + 1
	local budget = R.MAX_BYTES - #("F;%s;%d;99;99;"):format(g, offStamp)
	local parts, cur, len = {}, {}, 0
	for _, m in ipairs(own.offline) do
		local ri = m.rankIndex
		local e = m.name .. "," .. (m.level or 0) .. "," .. R.ClassID(m.class) .. "," ..
			((ri and ri >= 0 and ri <= 9) and tostring(ri) or "-") .. "," .. (m.days and math.floor(m.days) or "-")
		if #cur > 0 and len + 1 + #e > budget then
			parts[#parts + 1] = table.concat(cur, "/")
			cur, len = {}, 0
			if #parts == M.OFFLINE_PARTS_MAX then break end
		end
		len = len + (#cur > 0 and 1 or 0) + #e
		cur[#cur + 1] = e
	end
	if #parts < M.OFFLINE_PARTS_MAX then parts[#parts + 1] = table.concat(cur, "/") end   -- (nobody offline still says so)
	for i = 1, #parts do
		R.Send(("F;%s;%d;%d;%d;%s"):format(g, offStamp, i, #parts, parts[i]), "F" .. i, true)
	end
	M.SendNotes(own, g, offStamp)
end

-- Our guild's public notes, for the other guilds' search: online members' first, then who is
-- offline, most recent first. Sent with who is offline, after it.
function M.SendNotes(own, g, st)
	local budget = R.MAX_BYTES - #("T;%s;%d;99;99;"):format(g, st)
	local parts, cur, len = {}, {}, 0
	for _, l in ipairs({ own.list, own.offline }) do
		for _, m in ipairs(l) do
			if m.note and #parts < M.NOTE_PARTS_MAX then
				local e = m.name .. "," .. m.note:gsub("/", "\\")
				if #cur > 0 and len + 1 + #e > budget then
					parts[#parts + 1] = table.concat(cur, "/")
					cur, len = {}, 0
				end
				if #parts < M.NOTE_PARTS_MAX then
					len = len + (#cur > 0 and 1 or 0) + #e
					cur[#cur + 1] = e
				end
			end
		end
	end
	if #parts < M.NOTE_PARTS_MAX then parts[#parts + 1] = table.concat(cur, "/") end   -- (no notes still says so)
	for i = 1, #parts do
		R.Send(("T;%s;%d;%d;%d;%s"):format(g, st, i, #parts, parts[i]), "T" .. i, true)
	end
end

-- Puts the G digits on the list they belong to (same sender, same round), once both are in.
local function ApplyRanks(g)
	local e, d = M.guilds[g], rankDigits[g]
	if not (e and d and not e.own and e.stamp == d.stamp and e.from == d.from) then return false end
	for i, m in ipairs(e.list) do m.rankIndex = tonumber(d.digits:sub(i, i)) end
	rankDigits[g] = nil
	return true
end

R.Handle("O", function(rest, who)
	local f = R.Split(rest, 7)
	if not f then return end
	local g = R.CleanGuild(f[1])
	local st, part, parts = tonumber(f[2]), tonumber(f[3]), tonumber(f[4])
	if not g or g == R.MyGuild() or not st or not part or not parts or part < 1 or part > parts or parts > M.PARTS_MAX then return end
	R.Heard(who, g)
	local a = assembling[g]
	if not a or a.stamp ~= st or a.from ~= who or a.parts ~= parts then
		a = { stamp = st, from = who, parts = parts, got = {}, n = 0 }
		assembling[g] = a
	end
	if a.got[part] then return end
	local list = {}
	for e in f[7]:gmatch("[^/]+") do
		local name, level, class = e:match("^([^,|]+),(%d+),(%d+)$")
		if name then list[#list + 1] = { name = name, level = tonumber(level), class = R.ClassFile(class) } end
	end
	a.got[part], a.n = list, a.n + 1
	if a.n < a.parts then return end
	local all = {}
	for i = 1, a.parts do
		for _, m in ipairs(a.got[i]) do all[#all + 1] = m end
	end
	M.guilds[g] = { list = all, online = tonumber(f[5]) or #all, members = tonumber(f[6]), t = time(), from = who,
		stamp = st, ranks = rankNames[g] }
	M.rev = M.rev + 1
	assembling[g] = nil
	ApplyRanks(g)
	for _, m in ipairs(all) do Keep(m, g, time()) end
	R.Changed("members")
end)

R.Handle("G", function(rest, who)
	local f = R.Split(rest, 3)
	if not f then return end
	local g, st = R.CleanGuild(f[1]), tonumber(f[2])
	if not g or g == R.MyGuild() or not st or not f[3]:match("^[%d%-]*$") then return end
	rankDigits[g] = { stamp = st, from = who, digits = f[3] }
	if ApplyRanks(g) then
		for _, m in ipairs(M.guilds[g].list) do Keep(m, g, time()) end
		R.Changed("members")
	end
end)

R.Handle("F", function(rest, who)
	local f = R.Split(rest, 5)
	if not f then return end
	local g = R.CleanGuild(f[1])
	local st, part, parts = tonumber(f[2]), tonumber(f[3]), tonumber(f[4])
	if not g or g == R.MyGuild() or not st or not part or not parts or part < 1 or part > parts or parts > M.OFFLINE_PARTS_MAX then return end
	local a = offAssembling[g]
	if not a or a.stamp ~= st or a.from ~= who or a.parts ~= parts then
		a = { stamp = st, from = who, parts = parts, got = {}, n = 0 }
		offAssembling[g] = a
	end
	if a.got[part] then return end
	local list = {}
	for e in f[5]:gmatch("[^/]+") do
		local name, level, class, rank, days = e:match("^([^,|]+),(%d+),(%d+),([%d%-]),([%d%-]+)$")
		days = tonumber(days)
		if name and (not days or days <= M.OFFLINE_DAYS) then
			list[#list + 1] = { name = name, level = tonumber(level), class = R.ClassFile(class), rankIndex = tonumber(rank), days = days or false }
		end
	end
	a.got[part], a.n = list, a.n + 1
	if a.n < a.parts then return end
	local all = {}
	for i = 1, a.parts do
		for _, m in ipairs(a.got[i]) do all[#all + 1] = m end
	end
	offAssembling[g] = nil
	local e = M.Get(g)
	Replace(g, e and e.list or {}, all)
	R.Changed("members")
end)

R.Handle("T", function(rest, who)
	local f = R.Split(rest, 5)
	if not f then return end
	local g = R.CleanGuild(f[1])
	local st, part, parts = tonumber(f[2]), tonumber(f[3]), tonumber(f[4])
	if not g or g == R.MyGuild() or not st or not part or not parts or part < 1 or part > parts or parts > M.NOTE_PARTS_MAX then return end
	local a = noteAssembling[g]
	if not a or a.stamp ~= st or a.from ~= who or a.parts ~= parts then
		a = { stamp = st, from = who, parts = parts, got = {}, n = 0 }
		noteAssembling[g] = a
	end
	if a.got[part] then return end
	local notes = {}
	for e in f[5]:gmatch("[^/]+") do
		local name, note = e:match("^([^,|]+),(.+)$")
		note = note and CleanNote((note:gsub("\\", "/")))
		if name and note then notes[name] = note end
	end
	a.got[part], a.n = notes, a.n + 1
	if a.n < a.parts then return end
	local all = {}
	for i = 1, a.parts do
		for name, note in pairs(a.got[i]) do all[name] = note end
	end
	noteAssembling[g] = nil
	SetNotes(g, all)
	R.Changed("members")
end)

R.Handle("N", function(rest, who)
	local f = R.Split(rest, 2)
	if not f then return end
	local g = R.CleanGuild(f[1])
	if not g or g == R.MyGuild() then return end
	local names, i = {}, 0
	for name in (f[2] .. "/"):gmatch("([^/]*)/") do
		if i > 9 then break end
		names[i] = CleanRank(name)
		i = i + 1
	end
	rankNames[g] = names
	R.db.ranks[g] = names
	if M.guilds[g] and not M.guilds[g].own then M.guilds[g].ranks = names end
	R.Changed("members")
end)

-- Someone with Riket in another guild came online: our relay sends our roster soon.
local soon = false
R.OnChange(function(what, _, guild)
	if what ~= "peer" or guild == R.MyGuild() or soon then return end
	soon = true
	C_Timer.After(3 + math.random() * 4, function()
		soon = false
		M.Send()
		M.SendOffline()
	end)
end)

R.WhenReady(function()
	M.Ask()
	M.Prune()
	C_Timer.NewTicker(M.SEND_EVERY, function()
		M.Ask()
		C_Timer.After(2, M.Send)
	end)
	C_Timer.NewTicker(M.OFFLINE_EVERY, function() C_Timer.After(5, M.SendOffline) end)
end)

-- The roster changes often: read it once a second at most (ReadOwn says "members" if anything
-- in it changed).
local rosterSoon = false
local function ReadRoster()
	rosterSoon = false
	M.ReadOwn()
end
R.On("GUILD_ROSTER_UPDATE", function()
	if not R.db or rosterSoon then return end
	rosterSoon = true
	C_Timer.After(1, ReadRoster)
end)
