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

-- Esc > Options > AddOns > Chat Filter (user, 2026-12-10: "where is your
-- addon?"): the same switches as /cyr, and the last hidden lines.
local SHOW_LINES = 12

local function Check(parent, anchor, dy, text, note, key)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, dy)
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", c, "RIGHT", 4, 1)
	label:SetText(text)
	local small = parent:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	small:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
	small:SetText(note)
	c:SetScript("OnClick", function(self)
		if db then db[key] = self:GetChecked() and true or false end
	end)
	c.key, c.label = key, label
	return c
end

local function MakePanel()
	local p = CreateFrame("Frame")
	p:Hide()
	local head = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	head:SetPoint("TOPLEFT", 16, -16)
	head:SetText("Chat Filter")

	-- The whole filter, as /cyr on and off: right away, no reload.
	-- Smaller than the name, tick and words (user, 2026-12-24); the same head
	-- in all of John Dezzer's addons.
	local power = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
	power:SetSize(20, 20)
	power:SetPoint("LEFT", head, "RIGHT", 10, 0)
	local plabel = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	plabel:SetPoint("LEFT", power, "RIGHT", 1, 0)
	local function ShowPower(on)
		power:SetChecked(on)
		plabel:SetText(on and "The addon is |cff66ff66on|r" or "The addon is |cffff6060off|r")
	end
	power:SetScript("OnClick", function(self) if db then db.on = self:GetChecked() and true or false end p.Refresh() end)

	local sub = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -12)
	sub:SetText("Hides public chat written in Cyrillic. Friends, guild and group are never hidden.")

	local checks = {}
	checks[1] = Check(p, sub, -12, "Whispers too",
		"Cyrillic whispers from strangers are hidden as well.", "whispers")
	checks[2] = Check(p, checks[1], -18, "Decline Cyrillic guild invites",
		"Invites from a guild or a player with a Cyrillic name are declined at once.", "invites")

	-- Letters before a line is hidden: - 3 +
	local minLabel = p:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	minLabel:SetPoint("TOPLEFT", checks[2], "BOTTOMLEFT", 4, -26)
	minLabel:SetText("Cyrillic letters in a line before it is hidden:")
	local minus = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	minus:SetSize(24, 22)
	minus:SetPoint("LEFT", minLabel, "RIGHT", 10, 0)
	minus:SetText("-")
	local minText = p:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	minText:SetPoint("LEFT", minus, "RIGHT", 8, 0)
	minText:SetWidth(24)
	local plus = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	plus:SetSize(24, 22)
	plus:SetPoint("LEFT", minText, "RIGHT", 8, 0)
	plus:SetText("+")
	local minNote = p:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	minNote:SetPoint("TOPLEFT", minLabel, "BOTTOMLEFT", 0, -6)
	minNote:SetText("A sender with a Cyrillic name is hidden whatever the line says.")

	local function Step(d)
		if not db then return end
		db.min = math.max(1, math.min(50, (db.min or DEFAULTS.min) + d))
		minText:SetText(db.min)
	end
	minus:SetScript("OnClick", function() Step(-1) end)
	plus:SetScript("OnClick", function() Step(1) end)

	local stats = p:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	stats:SetPoint("TOPLEFT", minNote, "BOTTOMLEFT", 0, -24)
	local list = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	list:SetPoint("TOPLEFT", stats, "BOTTOMLEFT", 0, -8)
	list:SetPoint("RIGHT", p, "RIGHT", -16, 0)
	list:SetJustifyH("LEFT")
	list:SetJustifyV("TOP")

	-- A hidden line as plain text: links to their names, no colours, no
	-- escapes; cut at 110 bytes on a whole UTF-8 letter.
	local function Plain(s)
		s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "||")
		if #s > 110 then
			local cut = 110
			while cut > 1 and s:byte(cut + 1) and s:byte(cut + 1) >= 128 and s:byte(cut + 1) < 192 do
				cut = cut - 1
			end
			s = s:sub(1, cut) .. "..."
		end
		return s
	end

	local shownCount
	local function Refresh()
		if not db then return end
		ShowPower(db.on)
		for _, c in ipairs(checks) do
			c:SetChecked(db[c.key] and true or false)
			c:SetEnabled(db.on)
			c.label:SetFontObject(db.on and "GameFontHighlight" or "GameFontDisable")
		end
		minus:SetEnabled(db.on)
		plus:SetEnabled(db.on)
		minText:SetText(db.min)
		if shownCount == count then return end
		shownCount = count
		stats:SetText("Hidden this session: " .. count
			.. (#hidden > 0 and ("   |cff999999the last " .. math.min(#hidden, SHOW_LINES) .. ", newest first:|r") or ""))
		local lines = {}
		for i = #hidden, math.max(1, #hidden - SHOW_LINES + 1), -1 do
			lines[#lines + 1] = "|cff999999" .. Plain(hidden[i]) .. "|r"
		end
		list:SetText(table.concat(lines, "\n"))
	end
	p.Refresh = Refresh
	p:SetScript("OnShow", function() shownCount = nil Refresh() end)
	local acc = 0
	p:SetScript("OnUpdate", function(_, e)
		acc = acc + e
		if acc > 1 then acc = 0 Refresh() end
	end)

	if Settings and Settings.RegisterCanvasLayoutCategory then
		local cat = Settings.RegisterCanvasLayoutCategory(p, "Chat Filter")
		Settings.RegisterAddOnCategory(cat)
	elseif InterfaceOptions_AddCategory then
		p.name = "Chat Filter"
		InterfaceOptions_AddCategory(p)
	end
end

local okPanel, errPanel = pcall(MakePanel)
if not okPanel then Say("|cffff4040options panel failed:|r " .. tostring(errPanel)) end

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
