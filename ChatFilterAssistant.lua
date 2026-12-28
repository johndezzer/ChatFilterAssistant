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

-- The look of the options (user, 2026-12-28), the same block in each of John
-- Dezzer's addons: a deep blue ground, frames of bronze with a bright gold line
-- inside a window's, one quiet colour for every line inside, gold names, white words on
-- the buttons. Drawn here of plain colours and the game's own pictures.
local BRONZE, RIM = { 0.57, 0.35, 0.09 }, { 0.76, 0.54, 0.16 }   -- frames; a window's inner line
local DIM = { 0.12, 0.22, 0.25 }   -- every line inside a window (user, 2026-12-28: frames gold, lines of one colour)
local LINE = DIM                   -- under a name
local GOLD, WHITE, GREY = { 1, 0.80, 0.39 }, { 0.90, 0.92, 0.92 }, { 0.65, 0.72, 0.74 }
local Look = { BRONZE = BRONZE, RIM = RIM, LINE = LINE, DIM = DIM, GOLD = GOLD, WHITE = WHITE, GREY = GREY,
	MID = { 0.40, 0.26, 0.08 },          -- a quieter frame: what is not chosen, fields
	GROUND = { 0.020, 0.071, 0.098 },    -- a window
	GLASS = 0.94,                        -- how solid it is: the world a little through it
	CARD = { 0.035, 0.098, 0.129 },      -- what lies on it
	BUTTON = { 0.055, 0.106, 0.141 },
	PICKED = { 0.090, 0.157, 0.188 },    -- the chosen tab
	WELL = { 0.012, 0.027, 0.031 },      -- a field to write in, a bar's bed
	LIGHT = { 0.35, 0.75, 0.85 } }       -- under the mouse, nearly see-through
local function Paint(t, c, alpha) t:SetColorTexture(c[1], c[2], c[3], alpha or 1) end
Look.Paint = Paint
-- Our own words in the game's rounder letters. Not where the game's language
-- is not in Latin ones: its own font stays there, and wherever this one fails.
local ROUND = not ({ ruRU = true, koKR = true, zhCN = true, zhTW = true })[GetLocale()] and "Fonts\\2002.TTF"
function Look.Font(fs, size)
	local face, old, flags = fs:GetFont()
	if not (ROUND and face) then return end
	local ok, set = pcall(fs.SetFont, fs, ROUND, size or old, flags or "")
	if not ok or set == false then fs:SetFont(face, old, flags or "") end
end
-- A heading is larger than what stands under it (user, 2026-12-28): a window's
-- name 16, the heads of its tables and parts 14, their rows 12. One font for all
-- the addons; Look.Big makes a text one, its colour and side as they were.
Look.HEAD = _G.JohnDezzerHeadFont
if not Look.HEAD then
	Look.HEAD = CreateFont("JohnDezzerHeadFont")
	Look.HEAD:CopyFontObject(GameFontNormal)
	local face, _, flags = GameFontNormal:GetFont()
	Look.HEAD:SetFont(face, 14, flags or "")
end
function Look.Big(fs)
	local side, r, g, b, a = fs:GetJustifyH(), fs:GetTextColor()
	fs:SetFontObject(Look.HEAD)
	fs:SetJustifyH(side)
	fs:SetTextColor(r, g, b, a)
	return fs
end
-- One-pixel lines around f, that far inside it; gives a function that colours them.
function Look.Edge(f, inset, color)
	local lines = {}
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local t = f:CreateTexture(nil, "BORDER")
		local flat = side == "TOP" or side == "BOTTOM"
		if flat then t:SetHeight(1) else t:SetWidth(1) end
		t:SetPoint(flat and side .. "LEFT" or "TOP" .. side, (side == "RIGHT") and -inset or inset,
			(side == "BOTTOM") and inset or -inset)
		t:SetPoint(flat and side .. "RIGHT" or "BOTTOM" .. side, (side == "LEFT") and inset or -inset,
			(side == "TOP") and -inset or inset)
		lines[#lines + 1] = t
	end
	local function Color(c) for _, t in ipairs(lines) do Paint(t, c) end end
	Color(color)
	return Color
end
-- The ground with its double frame: a window's, or a card's, quieter. Gives the
-- outer line's colour function.
function Look.Box(f, window)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(f)
	Paint(bg, window and Look.GROUND or Look.CARD, window and Look.GLASS or 1)
	Look.Edge(f, window and 3 or 2, window and RIM or Look.MID)
	return Look.Edge(f, 0, BRONZE)
end
-- Light on what is under the mouse.
function Look.Hover(b, alpha)
	local t = b:CreateTexture(nil, "HIGHLIGHT")
	t:SetAllPoints(b)
	Paint(t, Look.LIGHT, alpha or 0.10)
	return t
end
-- Half seen while it can't be used.
function Look.Dims(b)
	b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
	b:SetScript("OnDisable", function(self) self:SetAlpha(0.5) end)
end
-- A small square with a gold tick.
function Look.Check(parent, size)
	local c = CreateFrame("CheckButton", nil, parent)
	c:SetSize(size, size)
	local bg = c:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(c)
	Paint(bg, Look.WELL)
	Look.Edge(c, 0, BRONZE)
	c:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
	local tick = c:GetCheckedTexture()
	tick:ClearAllPoints()
	tick:SetPoint("CENTER", 0, 1)
	tick:SetSize(size * 1.5, size * 1.5)
	Look.Hover(c, 0.2)
	Look.Dims(c)
	return c
end
-- A small button with a word or a sign on it.
function Look.Button(parent, w, h, text)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(b)
	Paint(bg, Look.BUTTON)
	Look.Edge(b, 2, Look.MID)
	Look.Edge(b, 0, BRONZE)
	b.text = b:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	b.text:SetPoint("CENTER")
	b.text:SetTextColor(unpack(WHITE))
	Look.Font(b.text)
	b:SetFontString(b.text)
	b:SetText(text)
	if b.text:GetStringWidth() > w - 8 then Look.Font(b.text, 10) end
	Look.Hover(b, 0.15)
	Look.Dims(b)
	return b
end
-- The game's close button as a small square with a white cross, that far inside
-- it. Gives a function that shows ours (true) or the game's again (false).
function Look.Close(b, inset)
	local art = CreateFrame("Frame", nil, b)
	art:SetPoint("TOPLEFT", inset or 3, -(inset or 3))
	art:SetPoint("BOTTOMRIGHT", -(inset or 3), inset or 3)
	local bg = art:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(art)
	Paint(bg, Look.BUTTON)
	Look.Edge(art, 0, BRONZE)
	for _, up in ipairs({ 1, -1 }) do
		local l = art:CreateLine(nil, "OVERLAY")
		l:SetThickness(2)
		Paint(l, WHITE)
		l:SetStartPoint("CENTER", art, -4, -4 * up)
		l:SetEndPoint("CENTER", art, 4, 4 * up)
	end
	b:HookScript("OnEnter", function() Paint(bg, Look.LIGHT, 0.35) end)
	b:HookScript("OnLeave", function() Paint(bg, Look.BUTTON) end)
	local function Show(on)
		art:SetShown(on)
		for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
			local t = b[get] and b[get](b)
			if t then t:SetAlpha(on and 0 or 1) end
		end
	end
	Show(true)
	return Show
end
-- A round picture in the ring of the minimap's buttons, whose middle is 16 of
-- 52 from the corner of its file.
function Look.Icon(parent, file)
	local icon = parent:CreateTexture(nil, "ARTWORK")
	icon:SetSize(22, 22)
	icon:SetTexture(file)
	if icon.SetMask then icon:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask") end
	local ring = parent:CreateTexture(nil, "OVERLAY")
	ring:SetSize(52, 52)
	ring:SetPoint("TOPLEFT", icon, "CENTER", -16, 16)
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	return icon
end
-- The page's head: a round icon, the addon's name, by it the tick that turns
-- the addon off, smaller than the name (user, 2026-12-24), under the name one
-- line of words if any, and a line under it all, lower by the addons listed
-- across from the name (NeededList) after the first. Gives the tick, a function
-- that shows its state, and the line, under which the page goes on.
function Look.Head(p, width, iconFile, name, words, needed)
	local down = 54 + 18 * math.max(0, (needed or 0) - 1)
	local icon = Look.Icon(p, iconFile)
	icon:SetPoint("CENTER", p, "TOPLEFT", 32, -down / 2 - 3)
	local head = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	head:SetPoint("LEFT", icon, "CENTER", 25, words and 8 or 0)
	head:SetTextColor(unpack(GOLD))
	Look.Font(head)
	head:SetText(name)
	if words then
		local sub = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		sub:SetPoint("LEFT", icon, "CENTER", 25, -10)
		sub:SetTextColor(unpack(GREY))
		Look.Font(sub)
		sub:SetText(words)
	end
	local power = Look.Check(p, 14)
	power:SetPoint("LEFT", head, "RIGHT", 12, 0)
	local plabel = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	plabel:SetPoint("LEFT", power, "RIGHT", 6, 0)
	plabel:SetTextColor(unpack(WHITE))
	Look.Font(plabel)
	local line = p:CreateTexture(nil, "ARTWORK")
	Paint(line, LINE)
	line:SetSize(width, 1)
	line:SetPoint("TOPLEFT", 16, -down)
	return power, function(on)
		power:SetChecked(on)
		plabel:SetText(on and "The addon is |cff66ff66on|r" or "The addon is |cffff6060off|r")
	end, line
end

-- A card for a setting (user, 2026-12-24), w wide and as high as its picture,
-- at the right of it, pw x ph, the left `right` of the file: a tick (not with
-- noTick), a short name, under them what it does. The whole card is the
-- switch; under the mouse its frame lights up (card.Tip and card.Untip, if
-- set, run too). card.State(on, usable): off, the picture greys out; not
-- usable, all of it.
function Look.Card(parent, w, pw, ph, picture, right, name, words, noTick)
	local PAD = 14
	local room = w - pw - 4 - 2 * PAD
	local card = CreateFrame("Frame", nil, parent)
	card:SetSize(w, ph + 8)
	local Border = Look.Box(card)
	local pic = card:CreateTexture(nil, "ARTWORK")
	pic:SetPoint("TOPRIGHT", -4, -4)
	pic:SetSize(pw, ph)
	pic:SetTexture(picture)
	pic:SetTexCoord(0, right, 0, 1)
	local label = card:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	label:SetJustifyH("LEFT")
	Look.Font(label)
	label:SetText(name)
	local text = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	text:SetWidth(room)
	text:SetJustifyH("LEFT")
	text:SetSpacing(3)
	Look.Font(text)
	text:SetText(words)
	card.words = text
	local check
	if noTick then
		label:SetPoint("TOPLEFT", PAD, -PAD - 2)
		label:SetWidth(room)
		text:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -12)
	else
		check = Look.Check(card, 16)
		check:SetPoint("TOPLEFT", PAD, -PAD)
		label:SetPoint("TOPLEFT", check, "TOPRIGHT", 8, -2)
		label:SetWidth(room - 24)
		text:SetPoint("TOPLEFT", label, "BOTTOMLEFT", -24, -12)
		card.check = check
		card:EnableMouse(true)
		card:SetScript("OnMouseUp", function() if check:IsEnabled() then check:Click() end end)
		for _, f in ipairs({ card, check }) do
			f:SetScript("OnEnter", function() Border(GOLD) if card.Tip then card.Tip() end end)
			f:SetScript("OnLeave", function() Border(BRONZE) if card.Untip then card.Untip() end end)
		end
	end
	function card.State(on, usable)
		if check then
			check:SetChecked(on)
			check:SetEnabled(usable)
		end
		pic:SetDesaturated(not (on and usable))
		pic:SetAlpha((on and usable) and 1 or 0.35)
		local shade = usable and 1 or 0.5
		label:SetTextColor(GOLD[1] * shade, GOLD[2] * shade, GOLD[3] * shade)
		text:SetTextColor(WHITE[1] * shade, WHITE[2] * shade, WHITE[3] * shade)
	end
	return card
end

-- key: its switch in the saved settings; none: a card with no checkbox.
local CW, GAP = 600, 10
local PW, PH = 400, 208
local CH = PH + 8
local cards = {}
local function Card(parent, pic, name, text, key)
	local card = Look.Card(parent, CW, PW, PH, "Interface\\AddOns\\ChatFilterAssistant\\Media\\Options\\" .. pic,
		984 / 1024, name, text, not key)
	card:SetPoint("TOPLEFT", 0, -#cards * (CH + GAP))
	function card.Refresh() card.State(not key or db[key] and true or false, db.on) end
	if key then
		card.check:SetScript("OnClick", function(self)
			if not db then return end
			db[key] = self:GetChecked() and true or false
			card.Refresh()
		end)
	end
	cards[#cards + 1] = card
	return card
end

local function MakePanel()
	local p = CreateFrame("Frame")
	p:Hide()
	-- The tick: the whole filter, as /cyr on and off, right away, no reload.
	local power, ShowPower, line = Look.Head(p, CW, "Interface\\Icons\\Spell_Holy_Silence", "Chat Filter Assistant",
		"Hides chat in Russian and other Cyrillic. You still see your friends, guild and group.")
	power:SetScript("OnClick", function(self) if db then db.on = self:GetChecked() and true or false end p.Refresh() end)

	-- The cards and the hidden lines scroll under the head.
	local scroll = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", line, "BOTTOMLEFT", 0, -12)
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
	local minus = Look.Button(letters, 22, 22, "-")
	minus:SetPoint("TOPLEFT", letters.words, "BOTTOMLEFT", 0, -14)
	local minText = letters:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	minText:SetPoint("LEFT", minus, "RIGHT", 6, 0)
	minText:SetWidth(28)
	minText:SetTextColor(unpack(WHITE))
	local plus = Look.Button(letters, 22, 22, "+")
	plus:SetPoint("LEFT", minText, "RIGHT", 6, 0)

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
	stats:SetTextColor(unpack(GOLD))
	local under = body:CreateTexture(nil, "ARTWORK")
	under:SetColorTexture(unpack(DIM))
	under:SetSize(CW, 1)
	under:SetPoint("TOPLEFT", stats, "BOTTOMLEFT", 0, -5)
	local list = body:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	list:SetPoint("TOPLEFT", stats, "BOTTOMLEFT", 0, -12)
	list:SetWidth(CW)
	body:SetSize(CW, top + 34)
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
		minText:SetAlpha(db.on and 1 or 0.5)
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
		body:SetHeight(top + 34 + (list:GetStringHeight() or 0))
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
