-- Chat: one guild chat for every guild of the network. Each guild's relay repeats its /g to
-- the others (C), and every client shows the other guilds' lines in the chat windows that show
-- its own guild chat, in guild chat colour, as "[Guild] [Name]: text". The window keeps the
-- last lines of all of them.
-- A line the game hands us as a secret (in an encounter or a battleground, under Midnight's
-- rules) can't be read, so it isn't saved or repeated; the guild window still shows it.

local ADDON_NAME, ns = ...
local R = ns.R
local IsSecret = R.IsSecret

local Chat = {}
ns.Chat = Chat

Chat.LOG_MAX = 200
Chat.REPEAT_FOR = 20     -- the same line from the same author again this soon is a repeat

local recent = {}        -- [author .. "\0" .. text] = time
local recentCount = 0

-- Another player's text, safe to show: every escape sequence is shown as typed but
-- well-formed links (items, spells, professions, players), which stay clickable.
function Chat.SafeText(s)
	s = tostring(s or ""):gsub("|", "||")
	s = s:gsub("||c([^|]-)||H([^|]-)||h(%[[^|]-%])||h||r", "|c%1|H%2|h%3|h|r")
	return s
end

-- [Name], clickable, in the player's class colour when Riket knows the class.
local function PlayerLink(name)
	local class = ns.Members and ns.Members.ClassOf(name)
	return "|Hplayer:" .. name .. "|h[" .. (class and R.ClassName(name, class) or name) .. "]|h"
end

-- A guild's name as the chat shows it. With the special feature "shortNames": Nerdelandslaget is
-- NL 1, Nerdelandslaget II NL 2, and so on up to X; every other guild keeps its name.
local ROMAN = { I = 1, II = 2, III = 3, IV = 4, V = 5, VI = 6, VII = 7, VIII = 8, IX = 9, X = 10 }
local shortOf, shortCount = {}, 0   -- [guild] = its short name (the guild window draws up to 500 lines at once)
function Chat.Short(guild)
	if not (R.db and type(R.db.features) == "table" and R.db.features.shortNames == true) then return guild end
	local s = shortOf[guild]
	if not s then
		local n = guild == "Nerdelandslaget" and 1 or ROMAN[guild:match("^Nerdelandslaget (%u+)$") or ""]
		s = n and ("NL " .. n) or guild
		if shortCount >= 50 then shortOf, shortCount = {}, 0 end   -- (made-up guild names: never more than 50 kept)
		shortOf[guild] = s
		shortCount = shortCount + 1
	end
	return s
end

function Chat.Format(guild, author, text)
	return "[" .. Chat.Short(guild) .. "] " .. PlayerLink(author) .. ": " .. Chat.SafeText(text)
end

function Chat.Color()
	local c = ChatTypeInfo and ChatTypeInfo.GUILD
	if type(c) == "table" and c.r then return c.r, c.g, c.b end
	return 0.25, 1, 0.25
end

local function Log(guild, author, text, other, protected)
	local log = R.db.chatLog
	local e = { t = time(), g = guild, a = author, x = text, o = other or nil, p = protected or nil }
	log[#log + 1] = e
	while #log > Chat.LOG_MAX do table.remove(log, 1) end
	R.Changed("chat", e)
end

-- Does chat window f show guild chat? The game removes a message group from a window by
-- blanking its place in the list (Move to New Window does), so the list can have holes and is
-- read with pairs, or asked through the window's own ContainsMessageGroup.
local function ShowsGuild(f)
	if type(f) ~= "table" then return false end
	if type(f.ContainsMessageGroup) == "function" then
		local ok, yes = pcall(f.ContainsMessageGroup, f, "GUILD")
		if ok and not IsSecret(yes) and type(yes) == "boolean" then return yes end
	end
	local types = f.messageTypeList
	if type(types) == "table" then
		for _, t in pairs(types) do if t == "GUILD" then return true end end
	end
	return false
end

-- The chat windows that show our guild chat (the first window if none says so): every window
-- the game has made (CHAT_FRAMES, which holds the pop-out ones too), else ChatFrame1-10.
function Chat.GuildFrames()
	local out, seen, names = {}, {}, {}
	if type(CHAT_FRAMES) == "table" then
		for _, n in pairs(CHAT_FRAMES) do names[#names + 1] = n end
	end
	for i = 1, (NUM_CHAT_WINDOWS or 10) do names[#names + 1] = "ChatFrame" .. i end
	for _, n in ipairs(names) do
		local f = type(n) == "string" and _G[n]
		if type(f) == "table" and not seen[f] then
			seen[f] = true
			if ShowsGuild(f) then out[#out + 1] = f end
		end
	end
	if #out == 0 and DEFAULT_CHAT_FRAME then out[1] = DEFAULT_CHAT_FRAME end
	return out
end

-- The game's tag for guild chat lines in a chat window (their "access ID"). Lines with it go
-- along when someone moves guild chat to a new window, as the game's own guild lines do;
-- without it ours would stay behind in the old one. The game hands one out the first time it
-- shows a guild line; we only look it up (ChatHistory_GetChatType reads, it never writes), as
-- asking for it with ChatHistory_GetAccessID would make one from addon code and taint the
-- game's own chat. Until a guild line has been shown this session, ours go untagged.
local guildAccessID
function Chat.GuildAccessID()
	if guildAccessID then return guildAccessID end
	local read = ChatHistory_GetChatType
	if type(read) ~= "function" then return nil end
	for id = 1, 5000 do
		local ok, kind, target, sender = pcall(read, id)
		if not ok or (not IsSecret(kind) and kind == nil) then return nil end   -- past the last one
		if not IsSecret(kind) and kind == "GUILD" and not IsSecret(target) and target == nil
			and not IsSecret(sender) and sender == nil then
			guildAccessID = id
			return id
		end
	end
end

function Chat.ShowInChat(guild, author, text)
	if not R.db.toChatFrame then return end
	local line = Chat.Format(guild, author, text)
	local r, g, b = Chat.Color()
	local info = ChatTypeInfo and ChatTypeInfo.GUILD
	local typeIndex = type(info) == "table" and info.id or nil   -- so guild colour changes reach our lines too
	local access = Chat.GuildAccessID()
	for _, f in ipairs(Chat.GuildFrames()) do pcall(f.AddMessage, f, line, r, g, b, typeIndex, access) end
end

-- Our own guild's lines the game hands us as secrets (in a battleground, on WoW: Forever):
-- unreadable, so never saved or repeated, but kept for this session for the guild window,
-- which can show a secret as it is.
Chat.secret = {}

-- Who has a GUID in our guild: name and class file from the roster, which has the whole name
-- (the game's own name for a GUID may be the first part only). Filled at most once a minute.
local byGUID, byGUIDAt = {}, nil
function Chat.ByGUID(guid)
	if IsSecret(guid) or type(guid) ~= "string" or guid == "" then return nil end
	local hit = byGUID[guid]
	if hit then return hit[1], hit[2] end
	if not (GetNumGuildMembers and GetGuildRosterInfo) or (byGUIDAt and time() - byGUIDAt < 60) then return nil end
	byGUIDAt = time()
	for i = 1, R.Plain((GetNumGuildMembers())) or 0 do
		local ok, full, _, _, _, _, _, _, _, _, _, class, _, _, _, _, _, g = pcall(GetGuildRosterInfo, i)
		local name, id = ok and R.Name(R.Plain(full)), ok and R.Plain(g)
		if name and type(id) == "string" then byGUID[id] = { name, R.Plain(class) } end
	end
	hit = byGUID[guid]
	if hit then return hit[1], hit[2] end
	return nil
end

-- Our own guild's /g: kept for the window, and repeated to the other guilds by our relay.
R.On("CHAT_MSG_GUILD", function(text, sender, ...)
	if IsSecret(text) or IsSecret(sender) then
		local s = Chat.secret
		local name, class = Chat.ByGUID((select(10, ...)))   -- (the GUID: the event's 12th)
		local e = { t = time(), a = sender, x = text, n = name, c = type(class) == "string" and class or nil,
			g = (select(10, ...)) }   -- (g: the GUID, kept as it came, secret or not)
		s[#s + 1] = e
		while #s > Chat.LOG_MAX do table.remove(s, 1) end
		R.Changed("secretChat", e)
		return
	end
	if type(text) ~= "string" or text == "" then return end
	local guild = R.MyGuild()
	local author = R.Name(sender)
	if not guild or not author or not R.db then return end
	-- Text the game hands addons only as a protected code (|K...|k) shows right here, but means
	-- nothing on another player's client: it is kept, not repeated.
	local protected = text:find("|K", 1, true) ~= nil
	Log(guild, author, text, false, protected)
	if protected then
		if not Chat.toldProtected then
			Chat.toldProtected = true
			R.Print("the game hides guild chat text from addons here, so Riket can't pass it to the other guilds.")
		end
		return
	end
	if R.ready and R.IAmRelay() and R.OtherGuildOnline() then
		local head = "C;" .. guild .. ";" .. author .. ";"
		R.Send(head .. R.Cut(text, R.MAX_BYTES - #head))
	end
end)

-- Another guild's /g: from its relay on the channel (C), or passed on by our relay on GUILD to
-- those of us in a battleground (A; its sender is one of ours, not of that guild).
local function Take(rest, who, passedOn)
	local f = R.Split(rest, 3)
	if not f then return end
	local guild, author, text = R.CleanGuild(f[1]), f[2], f[3]
	if not guild or guild == R.MyGuild() or author == "" or author:find("[|;]") or text == "" then return end
	if not passedOn then R.Heard(who, guild) end
	local key, now = author .. "\0" .. text, time()
	if recent[key] and now - recent[key] < Chat.REPEAT_FOR then return end
	if recentCount > 200 then
		for k, t in pairs(recent) do if now - t >= Chat.REPEAT_FOR then recent[k] = nil recentCount = recentCount - 1 end end
	end
	if not recent[key] then recentCount = recentCount + 1 end
	recent[key] = now
	Log(guild, author, text, true)
	Chat.ShowInChat(guild, author, text)
	if not passedOn and R.ready and R.IPassOn() and R.BGMateOnline() then
		R.Send("A;" .. rest, nil, false, "GUILD")
	end
end
R.Handle("C", function(rest, who) Take(rest, who, false) end)
R.Handle("A", function(rest, who) Take(rest, who, true) end)

-- Writes to our own /g (from the window's box: a key press, which the game asks for).
function Chat.Say(text)
	if type(text) ~= "string" or text:match("^%s*$") or not IsInGuild() then return end
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
	local ok, err = pcall(send, text, "GUILD")
	if not ok then R.Log("guild chat failed:", err) end
end
