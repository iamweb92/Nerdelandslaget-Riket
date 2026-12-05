-- Verify: Discord verification (a special feature, off until a guild's leader turns it on).
-- In the nerds' Discord, Riket's bot (not running yet) answers "/riket verify <character>" with
-- a code it has signed: NL1.<payload>.<signature>, both base64url. The payload is
-- "1|discord id|discord name|character|when" and the signature RSA-2048 PKCS#1 v1.5 over its
-- SHA-256, by the bot's private key. Riket holds only the public key (V.KEY) and checks the
-- signature here, in plain Lua: nobody can make a code without the bot, and a code works only
-- for the character it names.
-- The protocol (see Core.lua's top too):
--   S;guild;on;when;by                    Discord verification on (1) or off (0) in that guild, as
--                                         set by "by" (its guild master or rank 1, or Riket's admin)
--                                         at "when"; the newest wins. Sent by whoever knows it.
--   V;guild;part;parts;chunk              my verified code in parts, sent while my guild has it on
--   U;name;when                           the admin takes back name's verification from "when"
--                                         (and anything older); only from the admin himself
local ADDON_NAME, ns = ...
local R = ns.R
local Plain = R.Plain

local V = {}
ns.Verify = V

V.KEY = nil              -- the bot's public modulus in hex (2048 bits, e = 65537), once it exists
V.E = 65537
V.LEADER_RANKS = 1       -- rank index 0 (guild master) and 1 may turn it on
V.CHUNK = 180            -- code characters per V message
V.FUTURE = 3600          -- a stamp further ahead than this (seconds) is nonsense

local function Admin(name) return ns.Promote and ns.Promote.ADMINS[name or ""] == true end
V.IsAdmin = Admin

---------------------------------------------------------------------------
-- SHA-256 (FIPS 180-4) on 32-bit words through the game's bit library, every result taken
-- mod 2^32 (the library may answer signed).
---------------------------------------------------------------------------

local bit = bit
local band, bor, bxor, bnot, rshift, lshift
if bit then band, bor, bxor, bnot, rshift, lshift = bit.band, bit.bor, bit.bxor, bit.bnot, bit.rshift, bit.lshift end
local W32 = 4294967296
local function u(x) return x % W32 end
local function rotr(x, n) return u(bor(rshift(x, n), lshift(x, 32 - n))) end
local function x3(a, b, c) return u(bxor(u(bxor(a, b)), c)) end   -- (two at a time: not every bit library takes three)

local K256 = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

-- The digest of the string s, as a string of 32 bytes.
function V.SHA256(s)
	local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
	local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
	local len = #s
	s = s .. "\128" .. string.rep("\0", (55 - len) % 64)
	local bits = len * 8
	local tail = {}
	for i = 8, 1, -1 do tail[i] = string.char(bits % 256) bits = math.floor(bits / 256) end
	s = s .. table.concat(tail)
	local w = {}
	for chunk = 1, #s, 64 do
		for i = 0, 15 do
			local a, b, c, d = s:byte(chunk + i * 4, chunk + i * 4 + 3)
			w[i] = ((a * 256 + b) * 256 + c) * 256 + d
		end
		for i = 16, 63 do
			local x, y = w[i - 15], w[i - 2]
			local s0 = x3(rotr(x, 7), rotr(x, 18), u(rshift(x, 3)))
			local s1 = x3(rotr(y, 17), rotr(y, 19), u(rshift(y, 10)))
			w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % W32
		end
		local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
		for i = 0, 63 do
			local S1 = x3(rotr(e, 6), rotr(e, 11), rotr(e, 25))
			local ch = u(bxor(band(e, f), band(u(bnot(e)), g)))
			local t1 = (h + S1 + ch + K256[i + 1] + w[i]) % W32
			local S0 = x3(rotr(a, 2), rotr(a, 13), rotr(a, 22))
			local maj = x3(band(a, b), band(a, c), band(b, c))
			local t2 = (S0 + maj) % W32
			h, g, f, e, d, c, b, a = g, f, e, (d + t1) % W32, c, b, a, (t1 + t2) % W32
		end
		h0, h1, h2, h3 = (h0 + a) % W32, (h1 + b) % W32, (h2 + c) % W32, (h3 + d) % W32
		h4, h5, h6, h7 = (h4 + e) % W32, (h5 + f) % W32, (h6 + g) % W32, (h7 + h) % W32
	end
	local out = {}
	for _, x in ipairs({ h0, h1, h2, h3, h4, h5, h6, h7 }) do
		out[#out + 1] = string.char(math.floor(x / 16777216) % 256, math.floor(x / 65536) % 256, math.floor(x / 256) % 256, x % 256)
	end
	return table.concat(out)
end

function V.Hex(s) return (s:gsub(".", function(c) return ("%02x"):format(c:byte()) end)) end

---------------------------------------------------------------------------
-- Base64url
---------------------------------------------------------------------------

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local B64I = {}
for i = 1, 64 do B64I[B64:byte(i)] = i - 1 end
B64I[("+"):byte()], B64I[("/"):byte()] = 62, 63   -- (plain base64 too)

-- The bytes of a base64url text (padding optional); nil if it isn't one.
function V.Unbase64(t)
	if type(t) ~= "string" then return nil end
	t = t:gsub("=+$", "")
	if #t % 4 == 1 then return nil end
	local out, acc, nbits = {}, 0, 0
	for i = 1, #t do
		local v = B64I[t:byte(i)]
		if not v then return nil end
		acc, nbits = acc * 64 + v, nbits + 6
		if nbits >= 8 then
			nbits = nbits - 8
			local p = 2 ^ nbits
			out[#out + 1] = string.char(math.floor(acc / p))
			acc = acc % p
		end
	end
	return table.concat(out)
end

---------------------------------------------------------------------------
-- RSA: numbers as 16-bit limbs, least significant first (index 0), multiplied the Montgomery
-- way, so a check is 17 multiplications of 2048-bit numbers.
---------------------------------------------------------------------------

local LIMB = 65536
local floor = math.floor

-- Big-endian bytes to s limbs (nil if the number doesn't fit).
local function FromBytes(bytes, s)
	local n = {}
	for i = 0, s - 1 do n[i] = 0 end
	local len = #bytes
	if len > s * 2 then return nil end
	for i = 0, len - 1 do
		local b = bytes:byte(len - i)
		local limb = floor(i / 2)
		n[limb] = n[limb] + (i % 2 == 1 and b * 256 or b)
	end
	return n
end

local function ToBytes(n, s)
	local out = {}
	for i = s - 1, 0, -1 do out[#out + 1] = string.char(floor(n[i] / 256), n[i] % 256) end
	return table.concat(out)
end

-- a >= b
local function GE(a, b, s)
	for i = s - 1, 0, -1 do
		if a[i] ~= b[i] then return a[i] > b[i] end
	end
	return true
end

-- a = a - b (a >= b)
local function Sub(a, b, s)
	local borrow = 0
	for i = 0, s - 1 do
		local x = a[i] - b[i] - borrow
		if x < 0 then x, borrow = x + LIMB, 1 else borrow = 0 end
		a[i] = x
	end
end

-- a * b / 2^(16 s) mod n (CIOS); a, b < n.
local function MontMul(a, b, key)
	local n, s, ninv = key.n, key.s, key.ninv
	local t = {}
	for i = 0, s + 1 do t[i] = 0 end
	for i = 0, s - 1 do
		local ai, C = a[i], 0
		for j = 0, s - 1 do
			local x = t[j] + ai * b[j] + C
			C = floor(x / LIMB)
			t[j] = x - C * LIMB
		end
		local x = t[s] + C
		C = floor(x / LIMB)
		t[s], t[s + 1] = x - C * LIMB, C
		local m = (t[0] * ninv) % LIMB
		x = t[0] + m * n[0]
		C = floor(x / LIMB)
		for j = 1, s - 1 do
			x = t[j] + m * n[j] + C
			C = floor(x / LIMB)
			t[j - 1] = x - C * LIMB
		end
		x = t[s] + C
		C = floor(x / LIMB)
		t[s - 1] = x - C * LIMB
		t[s] = t[s + 1] + C
	end
	local r = {}
	for i = 0, s - 1 do r[i] = t[i] end
	if t[s] > 0 or GE(r, n, s) then Sub(r, n, s) end
	return r
end

-- A key from its modulus in hex: limbs, -n^-1 mod 2^16, and 2^(32 s) mod n.
local keys = {}
function V.Key(hex)
	if type(hex) ~= "string" then return nil end
	if keys[hex] then return keys[hex] end
	hex = hex:gsub("%s", "")
	if hex:find("[^%x]") or #hex % 2 == 1 then return nil end
	local bytes = hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end):gsub("^%z+", "")
	local s = math.ceil(#bytes / 2)
	if s < 32 then return nil end
	local n = FromBytes(bytes, s)
	if n[0] % 2 == 0 or n[s - 1] == 0 then return nil end
	local inv = n[0]
	for _ = 1, 5 do inv = (inv * ((2 - (n[0] * inv) % LIMB) % LIMB)) % LIMB end
	local key = { n = n, s = s, ninv = (LIMB - inv) % LIMB, bytes = s * 2, len = #bytes }
	-- 2^(32 s) mod n: from 1, doubled 32 s times, n taken off whenever it is passed.
	local r = {}
	for i = 0, s - 1 do r[i] = 0 end
	r[0] = 1
	for _ = 1, 32 * s do
		local carry = 0
		for i = 0, s - 1 do
			local x = r[i] * 2 + carry
			if x >= LIMB then r[i], carry = x - LIMB, 1 else r[i], carry = x, 0 end
		end
		if carry == 1 or GE(r, n, s) then Sub(r, n, s) end
	end
	key.r2 = r
	keys[hex] = key
	return key
end

-- sig^e mod n as big-endian bytes, the length of the modulus; nil if sig isn't below n.
local function Power(sig, key)
	if #sig ~= key.len then return nil end
	local s = key.s
	local x = FromBytes(sig, s)
	if not x or GE(x, key.n, s) then return nil end
	local xm = MontMul(x, key.r2, key)   -- x in Montgomery form
	local y = xm
	local e, top = V.E, 1
	while top * 2 <= e do top = top * 2 end
	top = top / 2
	while top >= 1 do   -- left to right, past the top bit
		y = MontMul(y, y, key)
		if floor(e / top) % 2 == 1 then y = MontMul(y, xm, key) end
		top = top / 2
	end
	local one = {}
	for i = 0, s - 1 do one[i] = 0 end
	one[0] = 1
	return ToBytes(MontMul(y, one, key), s):sub(-key.len)
end

local SHA256_INFO = "\48\49\48\13\6\9\96\134\72\1\101\3\4\2\1\5\0\4\32"

-- Whether sig (bytes) is the key's RSASSA-PKCS1-v1_5 SHA-256 signature of message.
function V.CheckSignature(message, sig, keyHex)
	if not bit then return false end
	local key = V.Key(keyHex)
	if not key or type(sig) ~= "string" then return false end
	local em = Power(sig, key)
	if not em then return false end
	local t = SHA256_INFO .. V.SHA256(message)
	local pad = key.len - #t - 3
	if pad < 8 then return false end
	return em == "\0\1" .. string.rep("\255", pad) .. "\0" .. t
end

---------------------------------------------------------------------------
-- Codes
---------------------------------------------------------------------------

-- A code as the bot gives it, read and checked: { id, discord, name, t, code } or nil, why.
function V.Read(code, keyHex)
	keyHex = keyHex or V.KEY
	if not keyHex then return nil, "nokey" end
	if type(code) ~= "string" then return nil, "bad" end
	code = code:gsub("%s", "")
	local p64, s64 = code:match("^NL1%.([%w%-_]+)%.([%w%-_]+)$")
	if not p64 then return nil, "bad" end
	local payload, sig = V.Unbase64(p64), V.Unbase64(s64)
	if not payload or not sig then return nil, "bad" end
	local ver, id, discord, name, t = payload:match("^(%d+)|(%d+)|([^|]+)|([^|]+)|(%d+)$")
	if ver ~= "1" then return nil, "bad" end
	if not V.CheckSignature(payload, sig, keyHex) then return nil, "forged" end
	t = tonumber(t)
	if t > time() + V.FUTURE then return nil, "bad" end
	return { id = id, discord = discord, name = name, t = t, code = code }
end

---------------------------------------------------------------------------
-- The switch: each guild's leaders (or the admin) turn it on for their guild
---------------------------------------------------------------------------

-- Our rank's index in our guild (0 = guild master), or nil.
function V.MyRank()
	if not GetGuildInfo then return nil end
	local ok, _, _, r = pcall(GetGuildInfo, "player")
	r = ok and Plain(r) or nil
	return type(r) == "number" and r or nil
end

-- Whether name may turn it on and off in guild g: its guild master, rank 1, or the admin.
function V.MayLead(name, g)
	if Admin(name) then return true end
	if not name or not g then return false end
	if name == R.Me() then return R.MyGuild() == g and (V.MyRank() or 99) <= V.LEADER_RANKS end
	local k = R.db and R.db.roster[name]
	return k ~= nil and k.g == g and type(k.r) == "number" and k.r <= V.LEADER_RANKS
end

-- Whether we may: in our own guild, or in any as the admin.
function V.ICanLead(g) return V.MayLead(R.Me(), g or R.MyGuild()) end

function V.IsOn(g)
	local e = g and R.db and R.db.verifyOn[g]
	return e ~= nil and e.on == true
end

local function SendSwitch(g)
	local e = R.db.verifyOn[g]
	if e then R.Send(("S;%s;%d;%d;%s"):format(g, e.on and 1 or 0, e.t, e.by), "S" .. g) end
end

-- Turns it on or off in guild g, as us; false if we may not.
function V.Set(g, on)
	if not g or not V.ICanLead(g) then return false end
	local prev = R.db.verifyOn[g]
	local t = time()
	if prev and prev.t >= t then t = prev.t + 1 end
	R.db.verifyOn[g] = { on = on and true or false, t = t, by = R.Me() }
	SendSwitch(g)
	if on and g == R.MyGuild() then V.SendMine() end
	R.Changed("verify")
	return true
end

R.Handle("S", function(rest)
	local f = R.Split(rest, 4)
	if not f then return end
	local g, on, t, by = R.CleanGuild(f[1]), f[2], tonumber(f[3]), R.Name(f[4])
	if not g or (on ~= "0" and on ~= "1") or not t or not by or t > time() + V.FUTURE then return end
	if not V.MayLead(by, g) then return end
	local prev = R.db.verifyOn[g]
	if prev and prev.t >= t then return end
	R.db.verifyOn[g] = { on = on == "1", t = t, by = by }
	R.Changed("verify")
end)

---------------------------------------------------------------------------
-- Proofs: our own code, and everyone's we have checked
---------------------------------------------------------------------------

-- name's checked proof, unless the admin has taken it back: { id, discord, t } or nil.
function V.ProofOf(name)
	local p = name and R.db and R.db.proofs[name]
	if not p then return nil end
	local back = R.db.revoked[name]
	if back and p.t <= back then return nil end
	return p
end

-- Whether name's Discord name is the one its proof holds.
function V.Verified(name, discord)
	local p = V.ProofOf(name)
	return p ~= nil and discord ~= nil and p.discord:lower() == tostring(discord):lower()
end

local function Keep(r)
	R.db.proofs[r.name] = { id = r.id, discord = r.discord, t = r.t, code = r.code }
	R.Changed("verify", r.name)
end

-- Our code, pasted in the Discord tab: true, or false and why ("nokey", "bad", "forged",
-- "other": a good code for another character, "off": our guild hasn't turned it on).
function V.Use(code)
	local g = R.MyGuild()
	if not g or not V.IsOn(g) then return false, "off" end
	local r, why = V.Read(code)
	if not r then return false, why end
	if r.name ~= R.Me() then return false, "other" end
	local back = R.db.revoked[r.name]
	if back and r.t <= back then return false, "revoked" end
	Keep(r)
	if R.Discord() ~= r.discord then R.SetDiscord(r.discord) end   -- the Discord name the bot vouches for
	V.SendMine()
	return true, r
end

function V.SendMine()
	local g, p = R.MyGuild(), V.ProofOf(R.Me())
	if not (g and p and p.code and V.IsOn(g)) then return end
	local parts = math.ceil(#p.code / V.CHUNK)
	for i = 1, parts do
		R.Send(("V;%s;%d;%d;%s"):format(g, i, parts, p.code:sub((i - 1) * V.CHUNK + 1, i * V.CHUNK)), "V" .. i, true)
	end
end

local incoming = {}   -- [name] = { parts, got = { [i] = chunk } }
R.Handle("V", function(rest, who)
	local f = R.Split(rest, 4)
	if not f then return end
	local g, i, parts, chunk = R.CleanGuild(f[1]), tonumber(f[2]), tonumber(f[3]), f[4]
	if not g or not i or not parts or parts < 1 or parts > 6 or i < 1 or i > parts or chunk == "" or #chunk > V.CHUNK then return end
	local inc = incoming[who]
	if not inc or inc.parts ~= parts then inc = { parts = parts, got = {} } incoming[who] = inc end
	inc.got[i] = chunk
	for k = 1, parts do if not inc.got[k] then return end end
	incoming[who] = nil
	local code = table.concat(inc.got)
	local known = R.db.proofs[who]
	if known and known.code == code then return end
	local r = V.Read(code)
	if not r or r.name ~= who then return end
	local back = R.db.revoked[who]
	if back and r.t <= back then return end
	if known and known.t > r.t then return end
	Keep(r)
end)

---------------------------------------------------------------------------
-- The admin takes a verification back
---------------------------------------------------------------------------

local function SendRevoked()
	for name, t in pairs(R.db.revoked) do R.Send(("U;%s;%d"):format(name, t), "U" .. name, true) end
end

function V.Revoke(name)
	if not Admin(R.Me()) or not name then return false end
	local p = R.db.proofs[name]
	R.db.revoked[name] = p and p.t or time()
	R.Send(("U;%s;%d"):format(name, R.db.revoked[name]), "U" .. name, true)
	R.Changed("verify", name)
	return true
end

R.Handle("U", function(rest, who)
	if not Admin(who) then return end
	local f = R.Split(rest, 2)
	if not f then return end
	local name, t = R.Name(f[1]), tonumber(f[2])
	if not name or not t then return end
	if (R.db.revoked[name] or -1) >= t then return end
	R.db.revoked[name] = t
	R.Changed("verify", name)
end)

-- With every 5th hello: the switches we know, our proof, and (the admin) what he has taken back.
function V.Hello()
	if not R.db then return end
	for g in pairs(R.db.verifyOn) do if R.CleanGuild(g) then SendSwitch(g) end end
	V.SendMine()
	if Admin(R.Me()) then SendRevoked() end
end
