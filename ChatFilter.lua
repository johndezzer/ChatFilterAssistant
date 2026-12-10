-- Chat Filter: hides public chat lines written in Cyrillic, or sent by a
-- player with a Cyrillic name (user, 2026-12-10: guild ads in General).
-- It only sees text, so any language written in Cyrillic goes, and Russian
-- typed in Latin letters stays. Friends, guild and group are never hidden.
-- /cyr (or /chatfilter) for options; /cyr show prints what was hidden.
local ADDON = ...

-- One Cyrillic letter in UTF-8: a lead byte 0xD0-0xD3 and a continuation
-- byte (U+0400-U+04FF). Latin with accents, Greek and the rest start with
-- other lead bytes.
local CYR = "[\208-\211][\128-\191]"

local DEFAULTS = {
	on = true,
	min = 3,          -- Cyrillic letters in a line before it is hidden
	whispers = false, -- whispers too
	invites = false,  -- decline guild invites from Cyrillic guilds or players
}
local KEEP = 20       -- hidden lines kept for /cyr show

local db
local hidden = {}     -- the last hidden lines, oldest first
local count = 0       -- hidden this session
local lastLine        -- the filter runs once per chat frame: count a line once

local PUBLIC = {
	CHAT_MSG_CHANNEL = true, CHAT_MSG_SAY = true, CHAT_MSG_YELL = true,
	CHAT_MSG_EMOTE = true, CHAT_MSG_TEXT_EMOTE = true,
}
local WHISPER = { CHAT_MSG_WHISPER = true }

local function Say(s)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffChat Filter:|r " .. s) end
end

local function Letters(s)
	if type(s) ~= "string" or s == "" then return 0 end
	local _, n = s:gsub(CYR, "")
	return n
end

local function Short(name)
	if type(name) ~= "string" then return "?" end
	return (Ambiguate and Ambiguate(name, "none")) or name:match("^[^-]+") or name
end

-- People the player already talks to: never hidden.
local function Known(author, guid)
	local name = Short(author)
	if name == UnitName("player") then return true end
	if guid and C_FriendList and C_FriendList.IsFriend then
		local ok, yes = pcall(C_FriendList.IsFriend, guid)
		if ok and yes then return true end
	end
	if guid and IsGuildMember then
		local ok, yes = pcall(IsGuildMember, guid)
		if ok and yes then return true end
	end
	if (UnitInParty and UnitInParty(name)) or (UnitInRaid and UnitInRaid(name)) then return true end
	return false
end

local function Keep(event, channel, author, msg)
	local where = event == "CHAT_MSG_CHANNEL" and channel and channel ~= "" and channel
		or event:gsub("^CHAT_MSG_", ""):lower()
	hidden[#hidden + 1] = date("%H:%M") .. " [" .. where .. "] " .. Short(author) .. ": " .. tostring(msg)
	if #hidden > KEEP then table.remove(hidden, 1) end
end

local function Filter(_, event, msg, author, ...)
	if not (db and db.on) then return false end
	if not (PUBLIC[event] or (WHISPER[event] and db.whispers)) then return false end
	if Letters(msg) < db.min and Letters(author) == 0 then return false end
	local channel = select(2, ...)
	local lineID, guid = select(9, ...)
	if Known(author, guid) then return false end
	if not (lineID and lineID == lastLine) then
		lastLine = lineID
		count = count + 1
		Keep(event, channel, author, msg)
	end
	return true
end

if ChatFrame_AddMessageEventFilter then
	for e in pairs(PUBLIC) do ChatFrame_AddMessageEventFilter(e, Filter) end
	for e in pairs(WHISPER) do ChatFrame_AddMessageEventFilter(e, Filter) end
end

local function GuildInvite(inviter, guild)
	if not (db and db.on and db.invites) then return end
	if Letters(guild) == 0 and Letters(inviter) == 0 then return end
	if DeclineGuild then DeclineGuild() end
	-- The game's popup may come after us on the same event.
	if StaticPopup_Hide then
		StaticPopup_Hide("GUILD_INVITE")
		if C_Timer then C_Timer.After(0, function() StaticPopup_Hide("GUILD_INVITE") end) end
	end
	count = count + 1
	Keep("guild invite", nil, inviter, tostring(guild))
	Say("|cff999999declined a guild invite from " .. Short(inviter) .. " <" .. tostring(guild) .. ">.|r")
end

local function OnOff(v) return v and "|cff40ff40on|r" or "|cffff4040off|r" end

local function Status()
	Say("filter " .. OnOff(db.on) .. ", hidden this session: " .. count
		.. ", hides from " .. db.min .. " Cyrillic letters"
		.. ", whispers " .. OnOff(db.whispers) .. ", guild invites " .. OnOff(db.invites) .. ".")
	Say("|cff999999/cyr on, off, show, min <1-50>, whispers, invites|r")
end

SLASH_CHATFILTER1 = "/cyr"
SLASH_CHATFILTER2 = "/chatfilter"
SlashCmdList.CHATFILTER = function(text)
	if not db then return end
	local cmd, arg = (text or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
	if cmd == "on" or cmd == "off" then
		db.on = cmd == "on"
		Say("filter " .. OnOff(db.on) .. ".")
	elseif cmd == "show" then
		if #hidden == 0 then Say("nothing hidden yet.") return end
		Say("the last " .. #hidden .. " hidden:")
		for _, s in ipairs(hidden) do
			DEFAULT_CHAT_FRAME:AddMessage("|cff999999" .. s .. "|r")
		end
	elseif cmd == "min" then
		local n = tonumber(arg)
		if n and n >= 1 and n <= 50 then
			db.min = math.floor(n)
			Say("hides from " .. db.min .. " Cyrillic letters.")
		else
			Say("/cyr min <1-50>: Cyrillic letters in a line before it is hidden.")
		end
	elseif cmd == "whispers" then
		db.whispers = not db.whispers
		Say("whispers " .. OnOff(db.whispers) .. ".")
	elseif cmd == "invites" then
		db.invites = not db.invites
		Say("declining Cyrillic guild invites " .. OnOff(db.invites) .. ".")
	else
		Status()
	end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
pcall(f.RegisterEvent, f, "GUILD_INVITE_REQUEST")
f:SetScript("OnEvent", function(_, event, a1, a2)
	if event == "ADDON_LOADED" and a1 == ADDON then
		if type(ChatFilterDB) ~= "table" then ChatFilterDB = {} end
		db = ChatFilterDB
		for k, v in pairs(DEFAULTS) do
			if db[k] == nil then db[k] = v end
		end
	elseif event == "PLAYER_LOGIN" then
		-- Once per account: say it is there and how to reach it.
		if db and not db.told then
			db.told = true
			Say("Cyrillic in public chat is hidden. /cyr for options, /cyr show for what was hidden.")
		end
	elseif event == "GUILD_INVITE_REQUEST" then
		GuildInvite(a1, a2)
	end
end)
