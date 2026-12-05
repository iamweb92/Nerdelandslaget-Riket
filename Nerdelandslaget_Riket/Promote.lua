-- Promote: one click for a captain (rank "Kaptein") or higher to promote everyone in our guild
-- who is online, has the rank "Fersking" and has written a name in their public guild note, to
-- the rank "Spiller". A note of only professions ("Ench", "BS/LW", "Alch 300") holds no name and
-- doesn't count; anything else in it does. It works on the guild's own ranks, with nothing from
-- the other guilds.
-- The game lets only its own code promote (C_GuildInfo.Promote is protected), so the button is
-- a secure macro button: just before the click it gets a macro of /gpromote lines, one for each
-- rank to climb, and the game runs them. A macro holds 255 characters, so a long list takes
-- more than one click. Nothing can be changed on a secure button in combat, so it hides then.
-- Riket's admin sees the button in every guild; where his rank (or the guild's ranks) doesn't
-- allow it, a click only says so and runs nothing.

local ADDON_NAME, ns = ...
local R = ns.R
local M = ns.Members
local Plain, IsSecret = R.Plain, R.IsSecret

local PR = {}
ns.Promote = PR

PR.CAPTAIN, PR.FROM, PR.TO = "Kaptein", "Fersking", "Spiller"
PR.MACRO_MAX = 255
PR.ADMINS = { ["Sexy Neophyte"] = true }

function PR.IsAdmin() return PR.ADMINS[R.Me() or ""] == true end

---------------------------------------------------------------------------
-- Is there a name in a guild note? Every word of letters (two or more) counts as a name, but
-- the words for professions, classes, specs and roles, in English, Norwegian and the usual short
-- forms, and the words that go with them (numbers, "and", "max", "prof", "er"...). Words run
-- together ("alchherb", "BSLW") and derived ones ("JCs", "healz", "tanking", "dps'er") count
-- as theirs.
---------------------------------------------------------------------------

PR.NOT_NAMES = {}
for w in ([[
alchemy alchemist alch alc alk alky alchy alche alchem alkemi alkymi alkymist alchemie
transmute transmuter transmutation elixir elixirs potion potions pot pots flask flasks
blacksmithing blacksmith bs bsmith smith smithing smithy armorsmith armoursmith weaponsmith
swordsmith axesmith hammersmith smed smeding smedarbeid
enchanting enchanter enchant ench enc enchy chanter chant dust disenchant disenchanting de
engineering engineer engi engy eng engie engin enginer engineeer gnomish goblin ingeniør ingenior ingenjør
herbalism herbalist herbing herb herbal herbo herby herbalisme urter urt urtesanking urtesanker urteplukker
inscription inscriber scribe scribing insc inscr scrib
jewelcrafting jewelcrafter jewelcraft jewel jewler jeweler jeweller jc gem gems juveler gullsmed
leatherworking leatherworker leatherwork leather lw lwer lwing tribal elemental dragonscale
lær lærarbeid lærarbeider garver garving
mining miner mine min smelting smelt gruve gruvedrift gruvearbeider
skinning skinner skin skinn flå flåing flåer flaa flaaing
tailoring tailor tail tai tailo cloth clothier mooncloth spellcloth shadoweave spellfire skredder sy søm sying
cooking cook chef kokk matlaging
first aid firstaid fa bandage førstehjelp forstehjelp
fishing fisher fisherman fish fiske fisker fiskar
prof proff profession yrke yrker craft crafter crafting gather gathering gatherer
master grandmaster grand artisan expert journeyman apprentice illustrious spec specc specced specialization
max maxed maks lvl lv level skill skilled done ferdig and og the of av med with w discord disc dc
warrior warri wari war krieger kriger
paladin pala pally paly palla paladine
hunter hunt hunta huntard jeger jæger
rogue rouge rogu thief tyv røver snikmorder
priest pri prie prest preist
shaman sham shammy shammie shamy shamm sjaman
mage mag magus magiker trollmann wizard
warlock lock lockie wl wlock heksemester
druid dru drood druide dudu
deathknight death knight dk dødsridder
monk munk
demonhunter demon dh demonjeger
evoker evo evok
tank offtank maintank ot mt healer heal healbot offheal hps dps dd dmg damage damager dealer
melee mele ranged range caster support hybrid offspec mainspec os ms dual
raid raider raiding pvp pve rp mythic mplus key keys pug casual hardcore social alt main twink
prot protection holy ret retri retribution discipline shadow shadowpriest sp arms fury frost fire arcane
balance boomkin boomy moonkin feral resto restoration ele enh enha enhance enhancement affli affliction
demo demonology destro destruction assa assassination combat sub subtlety bm beastmaster mm marksman
survival surv blood unholy uh brewmaster mistweaver mw windwalker ww havoc veng vengeance
devastation preservation pres augmentation aug
er en ene et ei jeg meg mitt på pa som til for fra har is an my
]]):gmatch("%S+") do PR.NOT_NAMES[w] = true end

-- what run-together words can be made of: the long ones and the well-known short ones
local PIECES = { bs = true, lw = true, jc = true, fa = true, dk = true, dh = true, wl = true, dd = true }
for w in pairs(PR.NOT_NAMES) do if #w >= 3 then PIECES[w] = true end end

local Fold = R.Fold   -- lower case, Æ Ø Å too

local function RunTogether(word)
	local n = #word
	if n > 40 then return false end
	local can = { [0] = true }
	for i = 2, n do
		for j = 0, i - 2 do
			if can[j] and PIECES[word:sub(j + 1, i)] then can[i] = true break end
		end
	end
	return can[n] == true
end

-- derived words: "JCs", "herbs", "healz", "tanky", "tanking", "healers", "dps'er", "kokken";
-- only from words of four letters or more, and a few short ones, so a name that happens to
-- end like that stays a name ("Mats", "Engen", "Rogers")
local SUFFIXES = { "ene", "ers", "ing", "er", "en", "ar", "ie", "y", "z", "s" }
local SHORT_BASES = { bs = true, lw = true, jc = true, dk = true, dh = true, dps = true }

local function NotName(word)
	if PR.NOT_NAMES[word] or RunTogether(word) then return true end
	for _, suffix in ipairs(SUFFIXES) do
		if #word > #suffix and word:sub(-#suffix) == suffix then
			local base = word:sub(1, -#suffix - 1)
			if (#base >= 4 or SHORT_BASES[base]) and (PR.NOT_NAMES[base] or RunTogether(base)) then return true end
		end
	end
	return false
end

function PR.NoteHasName(note)
	if type(note) ~= "string" or IsSecret(note) then return false end
	for word in Fold(note):gmatch("[%a\128-\255]+") do
		if #word >= 2 and not NotName(word) then return true end
	end
	return false
end

local function Try(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if not ok then return nil end
	return Plain(a), Plain(b), Plain(c)
end

local function Same(a, b)
	return type(a) == "string" and type(b) == "string" and strtrim(a):lower() == strtrim(b):lower()
end

-- Our guild's rank names by index, 0 being the guild master.
function PR.Ranks()
	local ranks = {}
	local n = tonumber((Try(GuildControlGetNumRanks))) or 0
	for i = 1, n do
		local name = Try(GuildControlGetRankName, i)
		if type(name) == "string" then ranks[i - 1] = name end
	end
	if not next(ranks) then   -- (from the roster: only ranks someone holds)
		local own = M.ReadOwn()
		for i, name in pairs(own and own.ranks or {}) do ranks[i] = name end
	end
	return ranks
end

local function IndexOf(ranks, name)
	for i, n in pairs(ranks) do
		if Same(n, name) then return i end
	end
	return nil
end

-- What the button would do now: { allowed, reason, from, to, steps, list = { names } }. Not
-- allowed: reason says why (for the tooltip and the chat), and the button stays hidden, but for
-- Riket's admin.
-- With Discord verification on in our guild (Verify.lua) and Riket's bot key in place, only
-- players whose Discord name is verified are promoted; the others go in plan.unverified. Until
-- then (no key yet, or the guild hasn't turned it on) nothing changes.
function PR.NeedsVerified(guild)
	local V = ns.Verify
	return V ~= nil and V.KEY ~= nil and guild ~= nil and V.IsOn(guild)
end

function PR.Plan()
	local plan = { list = {}, unverified = {} }
	local guild = R.MyGuild()
	if not guild then plan.reason = "You are in no nerd guild." return plan end
	local ranks = PR.Ranks()
	local captain, from, to = IndexOf(ranks, PR.CAPTAIN), IndexOf(ranks, PR.FROM), IndexOf(ranks, PR.TO)
	if not (captain and from and to) or to >= from then
		plan.reason = ("%s has no ranks %s, %s and %s, so there is nobody to promote."):format(guild, PR.CAPTAIN, PR.TO, PR.FROM)
		return plan
	end
	local _, _, mine = Try(GetGuildInfo, "player")
	if type(mine) ~= "number" or mine > captain then
		plan.reason = ("You don't have the rank for this in %s: only %s and higher can promote."):format(guild, PR.CAPTAIN)
		return plan
	end
	if CanGuildPromote and not Try(CanGuildPromote) then plan.reason = ("Your rank in %s may not promote."):format(guild) return plan end
	plan.allowed, plan.from, plan.to, plan.steps = true, from, to, from - to
	plan.verify = PR.NeedsVerified(guild)
	local me = R.Me()
	for i = 1, tonumber((Try(GetNumGuildMembers))) or 0 do
		local ok, name, _, rankIndex, _, _, _, note, _, online, _, _, _, _, _, _, _, guid = pcall(GetGuildRosterInfo, i)
		name, rankIndex, note, online, guid = ok and R.Name(Plain(name)), Plain(rankIndex), Plain(note), Plain(online), Plain(guid)
		if name and name ~= me and online and rankIndex == from and PR.NoteHasName(note) then
			local fine = true
			if guid and C_GuildInfo and C_GuildInfo.IsGuildRankAssignmentAllowed then
				fine = Try(C_GuildInfo.IsGuildRankAssignmentAllowed, guid, to + 1) ~= false
			end
			if fine and plan.verify and not ns.Verify.Verified(name, R.DiscordOf(name)) then
				plan.unverified[#plan.unverified + 1] = name
			elseif fine then
				plan.list[#plan.list + 1] = name
			end
		end
	end
	table.sort(plan.list)
	table.sort(plan.unverified)
	return plan
end

-- The macro for the button: /gpromote for each player, once per rank to climb, as many players
-- as fit in a macro. Returns the macro and the players in it.
function PR.Macro(plan)
	local cmd = (type(SLASH_GUILD_PROMOTE1) == "string" and SLASH_GUILD_PROMOTE1 ~= "") and SLASH_GUILD_PROMOTE1 or "/gpromote"
	local lines, done, used = {}, {}, 0
	for _, name in ipairs(plan.list or {}) do
		local mine = {}
		for _ = 1, plan.steps or 1 do mine[#mine + 1] = cmd .. " " .. name end
		local chunk = table.concat(mine, "\n")
		local size = #chunk + (#lines > 0 and 1 or 0)
		if used + size > PR.MACRO_MAX then break end
		lines[#lines + 1] = chunk
		done[#done + 1] = name
		used = used + size
	end
	return table.concat(lines, "\n"), done
end

---------------------------------------------------------------------------
-- The button. It belongs to no frame of Riket's (a secure frame would make its parents and
-- anchors locked in combat too), so it sits on its own over the Members page, placed by hand.
---------------------------------------------------------------------------

local button, page, panel
local kick   -- the secure button for removing from the guild (below)

local function Combat() return InCombatLockdown and InCombatLockdown() and true or false end

local function Tip(self)
	local plan = self.plan
	if not plan then return end
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
	GameTooltip:SetText(("Promote to %s"):format(PR.TO), 1, 1, 1)
	GameTooltip:AddLine(("Everyone online with the rank %s who has written a name in their guild note. Professions, classes and roles alone (\"Ench\", \"BS/LW\", \"Resto druid\", \"tank\") don't count."):format(PR.FROM), 1, 0.82, 0, true)
	if not plan.allowed then
		GameTooltip:AddLine(plan.reason or "", 1, 0.3, 0.3, true)
		GameTooltip:AddLine("Shown to you as Riket's admin. A click does nothing here.", 0.6, 0.6, 0.6, true)
	elseif #plan.list > 0 then
		GameTooltip:AddLine(table.concat(plan.list, ", "), 1, 1, 1, true)
	else
		GameTooltip:AddLine(("Nobody online with the rank %s and a name in their guild note right now."):format(PR.FROM), 0.6, 0.6, 0.6, true)
	end
	if plan.verify then
		GameTooltip:AddLine("Discord verification is on in your guild: only players with a verified Discord name are promoted.", 1, 0.5, 0.25, true)
		if #plan.unverified > 0 then
			GameTooltip:AddLine("Not verified yet: " .. table.concat(plan.unverified, ", "), 0.6, 0.6, 0.6, true)
		end
	end
	GameTooltip:AddLine(("For %s and higher."):format(PR.CAPTAIN), 0.6, 0.6, 0.6, true)
	GameTooltip:Show()
end

local function Create()
	if button or not CreateFrame then return button end
	local tpl = "SecureActionButtonTemplate"
	local ui = ns.UI
	if ui and ui.HasTemplate("UIPanelButtonTemplate") then tpl = tpl .. ",UIPanelButtonTemplate" end
	local ok, b = pcall(CreateFrame, "Button", "NLRiketPromoteButton", UIParent, tpl)
	if not ok or not b then R.Log("promote button:", b) return nil end
	button = b
	b:SetSize(190, 22)
	b:SetFrameStrata("DIALOG")
	b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
	b:SetAttribute("type", "macro")
	b:SetAttribute("macrotext", "")
	b:Hide()
	-- just before the game runs the click: the macro for who is there now
	b:SetScript("PreClick", function(self, _, down)
		if Combat() then return end
		local plan = PR.Plan()
		self.plan = plan
		local text, done = "", {}
		if plan.allowed then text, done = PR.Macro(plan) end
		self:SetAttribute("macrotext", text)
		if down == false or down == nil then   -- (say it once, not on both press and release)
			if not plan.allowed then
				R.Print((plan.reason or "You can't promote here."):gsub("^You", "you") .. " Nothing was done.")
			elseif #done == 0 and #(plan.unverified or {}) > 0 then
				R.Print(("nobody to promote: %s %s no verified Discord name yet."):format(table.concat(plan.unverified, ", "),
					#plan.unverified == 1 and "has" or "have"))
			elseif #done == 0 then
				R.Print(("nobody online with the rank %s and a name in their guild note to promote."):format(PR.FROM))
			else
				local rest = #plan.list - #done
				R.Print(("promoting %s to %s.%s"):format(table.concat(done, ", "), PR.TO,
					rest > 0 and ("  Click again for the other " .. rest .. ".") or ""))
			end
		end
	end)
	b:SetScript("OnEnter", Tip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

-- Places the button in the Members page's top right corner, in UIParent's coordinates.
local function Place()
	if not (button and panel) then return end
	local right, top = Plain(panel:GetRight()), Plain(panel:GetTop())
	if type(right) ~= "number" or type(top) ~= "number" then return end
	local ps, us = Plain(panel:GetEffectiveScale()), Plain(UIParent:GetEffectiveScale())
	if type(ps) ~= "number" or ps <= 0 then ps = 1 end
	if type(us) ~= "number" or us <= 0 then us = 1 end
	local s = ps / us
	button:ClearAllPoints()
	button:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right * s - 12, top * s - 31)
end

-- Shows the button over the Members page for those it is for, and hides it everywhere else.
-- Nothing changes on it in combat (it hides as combat starts).
function PR.Update()
	if Combat() then return end
	local want = page and page:IsVisible() and panel and panel:IsVisible()
	if kick and not want then kick:Hide() end
	local plan = want and PR.Plan()
	if not (plan and (plan.allowed or PR.IsAdmin())) then
		if button then button:Hide() end
		return
	end
	if not Create() then return end
	button.plan = plan
	if plan.allowed then
		button:SetText(("Promote to %s (%d)"):format(PR.TO, #plan.list))
		button:SetEnabled(#plan.list > 0)
	else   -- (the admin, without the rank: the click explains)
		button:SetText(("Promote to %s"):format(PR.TO))
		button:SetEnabled(true)
	end
	Place()
	button:Show()
end

-- The Members page tells us where it is; it calls Update as it shows, hides and refreshes.
function PR.Attach(membersPage, riketPanel)
	page, panel = membersPage, riketPanel
	local wait = 0
	page:HookScript("OnShow", PR.Update)
	page:HookScript("OnHide", PR.Update)
	page:HookScript("OnUpdate", function(_, elapsed)   -- (follow the window if it moves)
		wait = wait + (elapsed or 0)
		if wait < 0.5 then return end
		wait = 0
		if button and button:IsShown() and not Combat() then Place() end
	end)
end

---------------------------------------------------------------------------
-- Removing from the guild: a red cross after the name of everyone in our guild whose rank is
-- below ours, for those whose rank may remove members (CanGuildRemove). Riket's admin sees the
-- crosses on everyone in his guild even without that; his click only says why it won't work.
-- Offline members get the cross too. Only a shift-click removes; a plain click says so.
-- Removing is protected like promoting, so it is a /gremove macro on one secure button of its
-- own, laid over the cross the mouse is on (out of combat only). At the click it reads who is in
-- that row then, so a list that has scrolled under it never removes the wrong one.
---------------------------------------------------------------------------

PR.KICK_ICON = "Interface\\RaidFrame\\ReadyCheck-NotReady"

-- Whether we may remove anyone: { allowed, guild, mine (our rank index), reason }.
function PR.KickRights()
	local guild = R.MyGuild()
	if not guild then return { reason = "You are in no nerd guild." } end
	local _, _, mine = Try(GetGuildInfo, "player")
	local rights = { guild = guild, mine = type(mine) == "number" and mine or nil }
	if not rights.mine then rights.reason = ("Riket can't read your rank in %s."):format(guild)
	elseif not (CanGuildRemove and Try(CanGuildRemove)) then rights.reason = ("Your rank in %s may not remove members."):format(guild)
	else rights.allowed = true end
	return rights
end

-- Whether a member of the list gets the cross: in our guild, not us, and below our rank (for
-- the admin without the rights: anyone in his guild but himself).
function PR.ShowsKick(m, rights)
	rights = rights or PR.KickRights()
	if type(m) ~= "table" or type(m.name) ~= "string" or not rights.guild or m.guild ~= rights.guild or m.name == R.Me() then return false end
	if rights.allowed then return type(m.rankIndex) == "number" and m.rankIndex > rights.mine end
	return PR.IsAdmin()
end

local function KickTip(self)
	local owner = self.owner
	local m = owner and owner.row and owner.row.item
	if not m then return end
	local rights = PR.KickRights()
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText("Remove from guild", 1, 1, 1)
	GameTooltip:AddLine(("Shift-click to remove %s from %s. It can't be undone."):format(m.name, rights.guild or "the guild"), 1, 0.82, 0, true)
	if not rights.allowed then
		GameTooltip:AddLine(rights.reason or "", 1, 0.3, 0.3, true)
		GameTooltip:AddLine("Shown to you as Riket's admin. A click does nothing here.", 0.6, 0.6, 0.6, true)
	end
	GameTooltip:Show()
end

local function CreateKick()
	if kick or not CreateFrame then return kick end
	local ok, b = pcall(CreateFrame, "Button", "NLRiketKickButton", UIParent, "SecureActionButtonTemplate")
	if not ok or not b then R.Log("kick button:", b) return nil end
	kick = b
	b:SetSize(18, 18)
	b:SetFrameStrata("DIALOG")
	b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
	b:SetAttribute("type", "macro")
	b:SetAttribute("macrotext", "")
	b:Hide()
	b:SetScript("PreClick", function(self, _, down)
		if Combat() then return end
		local owner = self.owner
		local m = owner and owner:IsVisible() and owner.row and owner.row.item
		local rights = PR.KickRights()
		local fine = m and PR.ShowsKick(m, rights)
		local shift = IsShiftKeyDown and IsShiftKeyDown() and true or false
		local cmd = (type(SLASH_GUILD_UNINVITE1) == "string" and SLASH_GUILD_UNINVITE1 ~= "") and SLASH_GUILD_UNINVITE1 or "/gremove"
		self:SetAttribute("macrotext", (fine and rights.allowed and shift) and (cmd .. " " .. m.name) or "")
		if not fine or not (down == false or down == nil) then return end
		if not rights.allowed then
			R.Print((rights.reason or "You can't remove anyone here."):gsub("^%u", string.lower) .. " Nothing was done.")
		elseif not shift then
			R.Print(("shift-click the cross to remove %s from %s. Nothing was done."):format(m.name, rights.guild))
		else
			R.Print(("removing %s from %s."):format(m.name, rights.guild))
		end
	end)
	b:SetScript("OnEnter", KickTip)
	b:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		if not Combat() then self:Hide() end
	end)
	return b
end

-- The mouse is on a row's cross: the secure button goes over it.
function PR.KickHover(cross)
	if Combat() then
		GameTooltip:SetOwner(cross, "ANCHOR_RIGHT")
		GameTooltip:SetText("Remove from guild", 1, 1, 1)
		GameTooltip:AddLine("Not in combat.", 1, 0.3, 0.3, true)
		GameTooltip:Show()
		return
	end
	if not CreateKick() then return end
	local x, y = cross:GetCenter()
	x, y = Plain(x), Plain(y)
	if type(x) ~= "number" or type(y) ~= "number" then return end
	local cs, us = Plain(cross:GetEffectiveScale()), Plain(UIParent:GetEffectiveScale())
	if type(cs) ~= "number" or cs <= 0 then cs = 1 end
	if type(us) ~= "number" or us <= 0 then us = 1 end
	local s = cs / us
	kick.owner = cross
	kick:ClearAllPoints()
	kick:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * s, y * s)
	kick:Show()
	KickTip(kick)
end

-- A row was filled again (a refresh, a scroll): the button over its cross follows.
function PR.KickRowChanged(cross)
	if not (kick and kick.owner == cross and kick:IsShown()) or Combat() then return end
	if cross:IsShown() then KickTip(kick) else GameTooltip:Hide() kick:Hide() end
end

-- The cross in a row of the Members list, x from the row's left edge.
function PR.KickCross(row, x)
	local b = CreateFrame("Button", nil, row)
	b.row = row
	b:SetSize(14, 14)
	b:SetPoint("LEFT", x, 0)
	local t = b:CreateTexture(nil, "ARTWORK")
	t:SetAllPoints()
	t:SetTexture(PR.KICK_ICON)
	b:SetScript("OnEnter", PR.KickHover)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function() if Combat() then R.Print("you can't remove anyone in combat.") end end)
	b:Hide()
	return b
end

R.On("PLAYER_REGEN_DISABLED", function()
	if button then button:Hide() end
	if kick then kick:Hide() end
end)
R.On("PLAYER_REGEN_ENABLED", function() PR.Update() end)
