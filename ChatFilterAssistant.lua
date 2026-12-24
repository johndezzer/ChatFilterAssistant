-- Chat Filter Assistant: hides public chat lines written in Cyrillic, or sent by a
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
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffChat Filter Assistant:|r " .. s) end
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

-- Esc > Options > AddOns > Chat Filter Assistant (user, 2026-12-10: "where is your
-- addon?"): the same switches as /cyr, and the last hidden lines.
local SHOW_LINES = 12

-- A card as wide as the page for each setting, as in all of John Dezzer's
-- addons (user, 2026-12-24): a checkbox, a short name, under them what it
-- does; right of them a picture as high as the card (Media/Options: 984 x 512
-- at the left of a 1024 x 512 file). Off: the picture greys out.
-- key: its switch in the saved settings; none: a card with no checkbox.
local CW, GAP = 600, 10
local PW, PH = 400, 208
local CH = PH + 8
local TW = CW - PW - 16   -- the words' room
local cards = {}
local function Card(parent, pic, name, text, key)
	local card = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	card:SetSize(CW, CH)
	card:SetPoint("TOPLEFT", 0, -#cards * (CH + GAP))
	if card.SetBackdrop then
		card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		card:SetBackdropColor(0.05, 0.04, 0.03, 0.9)
	end
	local function Border(r, g, b, a)
		if card.SetBackdropBorderColor then card:SetBackdropBorderColor(r, g, b, a) end
	end
	Border(0.6, 0.5, 0.3, 0.8)
	local t = card:CreateTexture(nil, "ARTWORK")
	t:SetPoint("TOPRIGHT", -4, -4)
	t:SetSize(PW, PH)
	t:SetTexture("Interface\\AddOns\\ChatFilterAssistant\\Media\\Options\\" .. pic)
	t:SetTexCoord(0, 984 / 1024, 0, 1)
	local c
	local label = card:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetJustifyH("LEFT")
	label:SetText(name)
	local d = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	d:SetWidth(TW - 10)
	d:SetJustifyH("LEFT")
	d:SetSpacing(2)
	d:SetText(text)
	if key then
		c = CreateFrame("CheckButton", nil, card, "UICheckButtonTemplate")
		c:SetSize(26, 26)
		c:SetPoint("TOPLEFT", 4, -6)
		label:SetPoint("TOPLEFT", c, "TOPRIGHT", 2, -7)
		label:SetWidth(TW - 26)
		d:SetPoint("TOPLEFT", label, "BOTTOMLEFT", -20, -10)
	else
		label:SetPoint("TOPLEFT", 12, -13)
		label:SetWidth(TW - 10)
		d:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -10)
	end
	card.text = d
	function card.Refresh()
		local usable = db.on
		local on = usable and (not key or db[key]) and true or false
		if c then
			c:SetChecked(db[key] and true or false)
			c:SetEnabled(usable)
		end
		t:SetDesaturated(not on)
		t:SetAlpha(on and 1 or 0.35)
		local shade = usable and 1 or 0.5
		label:SetTextColor(shade, shade, shade)
		d:SetTextColor(shade, shade, shade)
	end
	if c then
		c:SetScript("OnClick", function(self)
			if not db then return end
			db[key] = self:GetChecked() and true or false
			card.Refresh()
		end)
		-- The whole card is the switch.
		card:EnableMouse(true)
		card:SetScript("OnMouseUp", function() if c:IsEnabled() then c:Click() end end)
		for _, w in ipairs({ card, c }) do
			w:SetScript("OnEnter", function() Border(1, 0.82, 0, 1) end)
			w:SetScript("OnLeave", function() Border(0.6, 0.5, 0.3, 0.8) end)
		end
	end
	cards[#cards + 1] = card
	return card
end

local function MakePanel()
	local p = CreateFrame("Frame")
	p:Hide()
	local head = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	head:SetPoint("TOPLEFT", 16, -16)
	head:SetText("Chat Filter Assistant")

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
	sub:SetText("Hides chat in Russian and other Cyrillic. You still see your friends, guild and group.")

	-- The cards and the hidden lines scroll under the heading.
	local scroll = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -12)
	scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -30, 10)
	local body = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(body)

	Card(body, "whispers", "Hide whispers too",
		"Strangers can't whisper you in Cyrillic. Friends, guild and group still can.", "whispers")
	Card(body, "invites", "No Cyrillic guild invites",
		"Turned down for you, so you don't have to click Decline.", "invites")

	-- Letters before a line is hidden: - 3 +
	local letters = Card(body, "letters", "Let a short word through",
		"A line is hidden once it has this many Cyrillic letters. If the player's name is in Cyrillic, always.")
	local minus = CreateFrame("Button", nil, letters, "UIPanelButtonTemplate")
	minus:SetSize(24, 22)
	minus:SetPoint("TOPLEFT", letters.text, "BOTTOMLEFT", 0, -12)
	minus:SetText("-")
	local minText = letters:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	minText:SetPoint("LEFT", minus, "RIGHT", 8, 0)
	minText:SetWidth(24)
	local plus = CreateFrame("Button", nil, letters, "UIPanelButtonTemplate")
	plus:SetSize(24, 22)
	plus:SetPoint("LEFT", minText, "RIGHT", 8, 0)
	plus:SetText("+")

	local function Step(d)
		if not db then return end
		db.min = math.max(1, math.min(50, (db.min or DEFAULTS.min) + d))
		minText:SetText(db.min)
	end
	minus:SetScript("OnClick", function() Step(-1) end)
	plus:SetScript("OnClick", function() Step(1) end)

	local top = #cards * (CH + GAP) + 6
	local stats = body:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	stats:SetPoint("TOPLEFT", 0, -top)
	local list = body:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	list:SetPoint("TOPLEFT", stats, "BOTTOMLEFT", 0, -8)
	list:SetWidth(CW)
	body:SetSize(CW, top + 30)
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
		for _, card in ipairs(cards) do card.Refresh() end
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
		body:SetHeight(top + 30 + (list:GetStringHeight() or 0))
	end
	p.Refresh = Refresh
	p:SetScript("OnShow", function() shownCount = nil Refresh() end)
	local acc = 0
	p:SetScript("OnUpdate", function(_, e)
		acc = acc + e
		if acc > 1 then acc = 0 Refresh() end
	end)

	if Settings and Settings.RegisterCanvasLayoutCategory then
		local cat = Settings.RegisterCanvasLayoutCategory(p, "Chat Filter Assistant")
		Settings.RegisterAddOnCategory(cat)
	elseif InterfaceOptions_AddCategory then
		p.name = "Chat Filter Assistant"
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
		if type(ChatFilterAssistantDB) ~= "table" then ChatFilterAssistantDB = {} end
		db = ChatFilterAssistantDB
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
