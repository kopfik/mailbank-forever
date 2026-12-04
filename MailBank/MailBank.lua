-- Mail Bank - written entirely by AI (Claude), designed and tested in the game by the maintainer.
-- A window next to the mailbox that shows every item attached to the mails in the inbox,
-- like one big bag. It opens together with the mailbox; the "Mail Bank" tab under the
-- mailbox shows / hides it (remembered).
--   Left click    take that stack
--   Right click   take every stack of that item, one after another
--   Shift click   link it in chat (like in bags)
-- Items from C.O.D. (cash on delivery) and GM mails are shown grey and cannot be taken here,
-- so a click never pays anything.
-- The window grows with the number of items: 8 wide and up to 12 rows, then wider (up to 16),
-- then it scrolls.
-- Stacks are grouped by item type and sorted by name. Taking a stack leaves its
-- place open within the section until the next arrangement. Collect coins takes
-- money from eligible letters, including letters with items still attached.
-- OTHER CHARACTERS. Every time a character looks into its mailbox, the items are remembered.
-- The drop-down in the window's header shows the remembered inbox of another character
-- (view only - as it was when that character last opened its mailbox).
-- AWAY FROM A MAILBOX. /mailbank (or the Mail Bank button in Baganator's bag window) opens the window
-- anywhere; it then shows your inbox as it was when you last opened a mailbox (view only).
-- Drag the title bar to move the window. Mailbox and away positions are remembered separately.
-- /mailbank forget    forgets the remembered inbox of the character chosen in the drop-down
-- /mailbank size 42   sets the icon size (default 42, same as Baganator here)
--
-- The expiry marks, the sender in the tooltip, the money total and the grey C.O.D. / GM items
-- follow the Bankbox addon by Siz.

local COLS_MIN, COLS_MAX = 8, 16   -- items per row: starts at 8, widens up to 16 when 12 rows are not enough
local ROWS_MIN, ROWS_MAX = 4, 12   -- rows shown: at least 4, at most 12 (more = scrolling)
local DEFAULT_SIZE = 42            -- item button size; /mailbank size N changes it
local SIZE, GAP = DEFAULT_SIZE, 4
local EXPIRY_DAYS = 3              -- outline and countdown during the last 72 hours
local MAX_ATTACH = ATTACHMENTS_MAX_RECEIVE or 16

local slots = {}     -- every item in the inbox, see Scan()
local cells = {}     -- what each place of the grid shows: an entry of "slots", or false = empty place
local cellCount = 0  -- how many places were filled when the grid was last put in order
local gridCols = COLS_MIN
local sections, headings, slotGlyphs, mailOrder = {}, {}, {}, {}
local letters = {}   -- inbox order, including letters without attachments
local legacySnapshot = false
local missingInfo = {}
local coinRun, coinStatus
local totalMoney = 0 -- money in the inbox (C.O.D. mails not counted)
local buttons = {}
local filter = ""
local busy = 0       -- > 0: a take was sent to the server, waiting for the inbox to update
local takeSerial = 0 -- number of the last take sent (tells the 3 s timer of each take apart)
local takeAll        -- itemID being taken stack after stack (right click), nil = none
local charKey        -- "Name Surname-Realm" of the character you are on (Forever: first names are not unique)
local viewing        -- nil = your own inbox; "Name-Realm" = the remembered inbox of another character (view only)
local atMailbox = false   -- the mailbox is open (only then can items be taken)
local inboxLoaded = false -- the game has sent the inbox since the mailbox was opened (before that it may be empty)

local function DaysText(days)
	if days <= 0 then return "0m" end
	if days >= 1 then return math.floor(days) .. "d" end
	if days >= 1/24 then return math.floor(days * 24) .. "h" end
	return math.max(1, math.floor(days * 1440)) .. "m"
end

local function AgeText(seconds)
	if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. " min" end
	if seconds < 86400 then return math.floor(seconds / 3600) .. " h" end
	return math.floor(seconds / 86400) .. " d"
end

-- race, sex, class, faction and ruleset of the character you are on (remembered with its inbox, for the drop-down)
local function MyDetails()
	local ruleset
	if C_GameRules and C_GameRules.IsGameRuleActive and Enum.GameRule then -- same as Baganator / Syndicator show it
		local pvp = Enum.GameRule.PvPRuleset and C_GameRules.IsGameRuleActive(Enum.GameRule.PvPRuleset)
		local rp = Enum.GameRule.RPRuleset and C_GameRules.IsGameRuleActive(Enum.GameRule.RPRuleset)
		local hc = Enum.GameRule.HardcoreRuleset and C_GameRules.IsGameRuleActive(Enum.GameRule.HardcoreRuleset)
		ruleset = (pvp and rp and "RPPvP") or (pvp and "PvP") or (rp and "RP") or (hc and "HC") or "PvE"
	end
	return { race = select(2, UnitRace("player")), sex = UnitSex("player"), class = select(2, UnitClass("player")),
		faction = UnitFactionGroup("player"), ruleset = ruleset }
end

-- Character names use class colours, with ruleset and faction in the picker.
local function CharLabel(name, long)
	local d = (name == charKey) and MyDetails() or MailBankDB.chars[name] or {}
	local text = name:match("^[^-]+") or name
	local color = d.class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[d.class]
	if color and color.colorStr then text = "|c" .. color.colorStr .. text .. "|r" end
	if long then
		if d.ruleset then text = text .. "  |cffbfbfbf" .. d.ruleset .. "|r" end
		if d.faction then text = text .. "  |cffbfbfbf" .. d.faction .. "|r" end
	end
	return text
end

local function MoneyText(copper)
	local gold = math.floor(copper / 10000)
	local silver = math.floor(copper / 100) % 100
	local parts = {}
	if gold > 0 then parts[#parts + 1] = "|cffe9c47c" .. gold .. "g|r" end
	if silver > 0 then parts[#parts + 1] = "|cffc7d2db" .. silver .. "s|r" end
	if copper % 100 > 0 or #parts == 0 then parts[#parts + 1] = "|cffd49b72" .. (copper % 100) .. "c|r" end
	return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- WINDOW
---------------------------------------------------------------------------
local window = CreateFrame("Frame", "MailBankWindow", UIParent)
window:Hide()
window:SetToplevel(true)
window:EnableMouse(true)

local function PanelFill(parent, layer, r, g, b, a)
	local texture = parent:CreateTexture(nil, layer)
	texture:SetColorTexture(r, g, b, a or 1)
	return texture
end

local function Control(name, parent, caption)
	local button = CreateFrame("Button", name, parent)
	button.fill = PanelFill(button, "BACKGROUND", 0, 0, 0, 0.54)
	button.fill:SetAllPoints()
	local hover = PanelFill(button, "HIGHLIGHT", 1, 1, 1, 0.12)
	hover:SetAllPoints()
	button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	button.label:SetPoint("CENTER")
	button.label:SetText(caption)
	return button
end

-- Original pictograms share one power-of-two atlas; inset UVs prevent edge bleed.
local function Glyph(texture, index)
	local x, y = index % 8 * 64, math.floor(index / 8) * 64
	texture:SetTexture("Interface\\AddOns\\MailBank\\MailBankGlyphs")
	texture:SetTexCoord((x + 1) / 512, (x + 63) / 512, (y + 1) / 256, (y + 63) / 256)
end

local function ControlGlyph(button, index, size)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(size, size)
	icon:SetPoint("CENTER")
	Glyph(icon, index)
	return icon
end

local background = PanelFill(window, "BACKGROUND", 0, 0, 0, 0.69)
background:SetAllPoints()
local header = PanelFill(window, "BORDER", 0, 0, 0, 0.30)
header:SetPoint("TOPLEFT")
header:SetPoint("TOPRIGHT")
header:SetHeight(77)
local accent = PanelFill(window, "ARTWORK", 0.36, 0.74, 0.66)
accent:SetPoint("TOPLEFT")
accent:SetPoint("TOPRIGHT")
accent:SetHeight(2)
local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -13)
title:SetTextColor(0.94, 0.96, 0.93)
title:SetText("Mail Bank")
local close = Control("MailBankClose", window, "")
close:SetSize(24, 23)
close:SetPoint("TOPRIGHT", -10, -10)
ControlGlyph(close, 25, 16)
close:SetScript("OnClick", function()
	if atMailbox then MailBankDB.closed = true end
	window:Hide()
end)

local modeButtons = {}
for i, mode in ipairs({ "category", "mail" }) do
	local b = Control(i == 1 and "MailBankCategoryView" or "MailBankMailView", window, i == 1 and "Category" or "Mail")
	b:SetSize(i == 1 and 72 or 48, 23)
	b:SetPoint("TOPRIGHT", i == 1 and -90 or -40, -10)
	modeButtons[mode] = b
end

local charDropDown = Control("MailBankCharDropDown", window, "")
charDropDown:SetSize(160, 25)
charDropDown:SetPoint("TOPLEFT", 16, -42)
charDropDown.label:ClearAllPoints()
charDropDown.label:SetPoint("LEFT", 9, 0)
charDropDown.label:SetPoint("RIGHT", -22, 0)
charDropDown.label:SetJustifyH("LEFT")
charDropDown.label:SetWordWrap(false)
local arrow = charDropDown:CreateTexture(nil, "OVERLAY")
arrow:SetPoint("RIGHT", -5, 0)
arrow:SetSize(12, 12)
Glyph(arrow, 26)

local search = CreateFrame("EditBox", "MailBankSearch", window)
search:SetPoint("TOPLEFT", charDropDown, "TOPRIGHT", 8, 0)
search:SetPoint("TOPRIGHT", window, "TOPRIGHT", -16, -42)
search:SetHeight(25)
search:SetAutoFocus(false)
search:SetFontObject(GameFontHighlightSmall)
search:SetTextInsets(9, 23, 0, 0)
local searchFill = PanelFill(search, "BACKGROUND", 0, 0, 0, 0.54)
searchFill:SetAllPoints()
local underline = PanelFill(search, "BORDER", 0.48, 0.64, 0.62, 0.55)
underline:SetPoint("BOTTOMLEFT")
underline:SetPoint("BOTTOMRIGHT")
underline:SetHeight(1)
local hint = search:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
hint:SetPoint("LEFT", 9, 0)
hint:SetText("Search")
local clear = Control("MailBankClearSearch", search, "")
ControlGlyph(clear, 25, 12)
clear:SetSize(20, 21)
clear:SetPoint("RIGHT", -2, 0)
clear:Hide()
clear:SetScript("OnClick", function() search:SetText(""); search:ClearFocus() end)
search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
search:SetScript("OnEditFocusGained", function() underline:SetColorTexture(0.54, 0.84, 0.77, 1) end)
search:SetScript("OnEditFocusLost", function() underline:SetColorTexture(0.48, 0.64, 0.62, 0.55) end)

local footer = PanelFill(window, "BORDER", 0, 0, 0, 0.30)
footer:SetPoint("BOTTOMLEFT")
footer:SetPoint("BOTTOMRIGHT")
footer:SetHeight(63)
local moneyText = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
moneyText:SetPoint("BOTTOMLEFT", 16, 15)
local countText = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
countText:SetPoint("BOTTOMLEFT", 16, 42)
local statusText = window:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
statusText:SetPoint("LEFT", countText, "RIGHT", 12, 0)
statusText:SetPoint("RIGHT", window, "RIGHT", -16, 0)
statusText:SetJustifyH("RIGHT")
statusText:SetTextColor(0.72, 0.81, 0.79)

local coins = CreateFrame("Button", "MailBankCollectCoins", window)
coins:SetSize(122, 26)
coins:SetPoint("BOTTOMRIGHT", -12, 8)
local coinFill = PanelFill(coins, "BACKGROUND", 0.32, 0.25, 0.12)
coinFill:SetAllPoints()
local coinHover = PanelFill(coins, "HIGHLIGHT", 1, 0.86, 0.54, 0.15)
coinHover:SetAllPoints()
local coinLabel = coins:CreateFontString(nil, "OVERLAY", "GameFontNormal")
coinLabel:SetPoint("CENTER")
coinLabel:SetText("Collect coins")
coins:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Collect coins")
	GameTooltip:AddLine("Collects money from this inbox and leaves attached items in the mail.", 1, 1, 1, true)
	GameTooltip:Show()
end)
coins:SetScript("OnLeave", function() GameTooltip:Hide() end)

local scroll = CreateFrame("ScrollFrame", "MailBankScroll", window)
local content = CreateFrame("Frame", nil, scroll)
scroll:SetScrollChild(content)

local scrollBar = CreateFrame("Slider", "MailBankScrollBar", window)
scrollBar:SetOrientation("VERTICAL")
scrollBar:EnableMouse(true)
scrollBar:SetWidth(12)
scrollBar:SetPoint("TOPRIGHT", window, "TOPRIGHT", -9, -85)
scrollBar:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -9, 72)
local track = PanelFill(scrollBar, "BACKGROUND", 1, 1, 1, 0.12)
track:SetWidth(4)
track:SetPoint("TOP")
track:SetPoint("BOTTOM")
scrollBar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
local thumb = scrollBar:GetThumbTexture()
thumb:SetVertexColor(0.58, 0.72, 0.69, 0.92)
scrollBar:SetMinMaxValues(0, 0)
scrollBar:Hide()
scrollBar:SetScript("OnValueChanged", function(_, offset)
	if scroll:GetVerticalScroll() ~= offset then scroll:SetVerticalScroll(offset) end
end)
local function ScrollWheel(_, delta)
	scrollBar:SetValue(scrollBar:GetValue() - delta * (SIZE + GAP))
end
scroll:EnableMouseWheel(true)
scroll:SetScript("OnMouseWheel", ScrollWheel)
scrollBar:EnableMouseWheel(true)
scrollBar:SetScript("OnMouseWheel", ScrollWheel)

-- Section headings and partially filled rows both contribute to the scroll height.
local function Layout(cols, height)
	local shown = math.min(math.max(ROWS_MIN * (SIZE + GAP), height),
		ROWS_MAX * (SIZE + GAP), math.max(110, UIParent:GetHeight() - 170))
	local scrolling = height > shown
	local gridW = cols * (SIZE + GAP) - GAP
	local right = scrolling and 34 or 16
	window:SetSize(math.max(392, 16 + gridW + right), 85 + shown + 72)
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", 16, -85)
	scroll:SetPoint("BOTTOMRIGHT", -right, 72)
	content:SetSize(math.max(gridW, 392 - 16 - right), math.max(height, shown))
	local limit = math.max(0, height - shown)
	local offset = math.min(scroll:GetVerticalScroll(), limit)
	scrollBar:SetMinMaxValues(0, limit)
	if scrolling then thumb:SetSize(6, math.max(20, math.floor(shown * shown / height))) end
	scrollBar:SetValue(offset)
	scroll:SetVerticalScroll(offset)
	scrollBar:SetShown(scrolling)
end

-- Dock beside the mailbox until the player chooses a position for that view.
local draggedPosition
local function Anchor()
	if draggedPosition then return end
	window:ClearAllPoints()
	tDeleteItem(UISpecialFrames, "MailBankWindow")
	if not atMailbox then table.insert(UISpecialFrames, "MailBankWindow") end
	local pos = MailBankDB[atMailbox and "mailboxPos" or "pos"]
	if pos then
		window:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	elseif atMailbox then
		local left = (OpenMailFrame and OpenMailFrame:IsShown()) and OpenMailFrame or MailFrame
		window:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
	else
		window:SetPoint("CENTER", UIParent, "CENTER", 0, 50)
	end
end

window:SetMovable(true)
window:SetClampedToScreen(true)
local dragHandle = CreateFrame("Frame", "MailBankTitleBar", window)
dragHandle:SetPoint("TOPLEFT", 4, -3)
dragHandle:SetPoint("BOTTOMRIGHT", modeButtons.category, "BOTTOMLEFT", -4, -4)
dragHandle:EnableMouse(true)
dragHandle:RegisterForDrag("LeftButton")
dragHandle:SetScript("OnDragStart", function()
	draggedPosition = atMailbox and "mailboxPos" or "pos"
	window:StartMoving()
end)
local function FinishDrag()
	if not draggedPosition then return end
	window:StopMovingOrSizing()
	window:SetUserPlaced(false)
	local x, y = window:GetLeft(), window:GetTop()
	if x and y then
		y = y - UIParent:GetTop()
		x = x - UIParent:GetLeft()
		MailBankDB[draggedPosition] = { "TOPLEFT", "TOPLEFT", x, y }
		window:ClearAllPoints()
		window:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
	end
	draggedPosition = nil
end
dragHandle:SetScript("OnDragStop", FinishDrag)

---------------------------------------------------------------------------
-- READING THE INBOX
---------------------------------------------------------------------------
-- slots[n] = { mail, attach, itemID, name, link, texture, count, quality,
--              sender, daysLeft, wasReturned, cod (copper, nil = none), isGM }
-- While another character is chosen in the drop-down, its remembered items are put there instead.
local function EligibleMoney(money, cod, isGM)
	return money and money > 0 and (not cod or cod == 0) and not isGM
end

local function Scan()
	wipe(slots)
	wipe(letters)
	legacySnapshot = false
	totalMoney = 0
	if viewing or not atMailbox then
		local saved = MailBankDB.chars[viewing or charKey]
		local age = saved and math.max(0, time() - saved.time) / 86400 or 0
		for i, letter in ipairs(saved and saved.letters or {}) do
			letters[i] = { subject = letter.subject, sender = letter.sender, money = letter.money,
				cod = letter.cod, isGM = letter.isGM, daysLeft = letter.daysLeft and math.max(0, letter.daysLeft - age) }
		end
		legacySnapshot = saved and not saved.letters
		for i, item in ipairs(saved and saved.items or {}) do
			local slot = {}
			for k, v in pairs(item) do slot[k] = v end
			slot.saved = true -- cannot be taken
			slot.daysLeft = item.daysLeft and math.max(0, item.daysLeft - age)
			slots[i] = slot
		end
		totalMoney = saved and saved.money or 0
		return
	end
	for mail = 1, GetInboxNumItems() do
		local _, _, sender, subject, money, cod, daysLeft, itemCount, _, wasReturned, _, _, isGM = GetInboxHeaderInfo(mail)
		local isCOD = cod and cod > 0
		letters[mail] = { subject = subject, sender = sender, money = money, cod = isCOD and cod or nil,
			isGM = isGM, daysLeft = daysLeft }
		if EligibleMoney(money, cod, isGM) then totalMoney = totalMoney + money end
		if itemCount and itemCount > 0 then
			for attach = 1, MAX_ATTACH do
				local name, itemID, texture, count, quality = GetInboxItem(mail, attach)
				if texture then
					slots[#slots + 1] = { mail = mail, attach = attach, itemID = itemID, name = name or "",
						link = GetInboxItemLink(mail, attach), texture = texture, count = count, quality = quality,
						sender = sender, daysLeft = daysLeft, wasReturned = wasReturned,
						cod = isCOD and cod or nil, isGM = isGM }
					-- what tells this stack from the others (its place in the inbox changes when mails above are deleted)
					local slot = slots[#slots]
					slot.sig = table.concat({ slot.link or slot.name, count or 0, sender or "", slot.cod or 0,
						wasReturned and 1 or 0, isGM and 1 or 0 }, "|")
				end
			end
		end
	end
	-- remember it, so that other characters can look at it
	if inboxLoaded and charKey and MailBankDB then
		local items = {}
		for i, slot in ipairs(slots) do
			items[i] = { mail = slot.mail, itemID = slot.itemID, name = slot.name, link = slot.link, texture = slot.texture,
				count = slot.count, quality = slot.quality, sender = slot.sender, daysLeft = slot.daysLeft,
				wasReturned = slot.wasReturned, cod = slot.cod, isGM = slot.isGM, sig = slot.sig }
		end
		local saved = MyDetails()
		saved.time, saved.money, saved.items = time(), totalMoney, items
		saved.letters = {}
		for i, letter in ipairs(letters) do saved.letters[i] = letter end
		MailBankDB.chars[charKey] = saved
	end
end

local Refresh -- defined below

-- SEARCH. Everything that can be searched about an item, in lower case: its name, its type
-- (Trade Goods, Cloth, Head...) and the whole text of its tooltip ("Crafting Reagent", "Use: ...").
-- Remembered per item, so the tooltip is read only once.
local searchText = {}
local function SearchText(slot)
	local key = slot.link or slot.name
	if searchText[key] then return searchText[key] end
	local parts, complete = { slot.name }, true
	if slot.link and C_Item and C_Item.GetItemInfo then
		local _, _, _, _, _, itemType, itemSubType, _, equipLoc = C_Item.GetItemInfo(slot.link)
		if itemType then
			parts[#parts + 1] = itemType
			parts[#parts + 1] = itemSubType or ""
			local where = equipLoc and equipLoc ~= "" and _G[equipLoc] -- "Head", "Two-Hand"...
			if type(where) == "string" then parts[#parts + 1] = where end
		else
			complete = false -- the game has not loaded this item yet; try again next time
		end
	end
	if slot.link and C_TooltipInfo and C_TooltipInfo.GetHyperlink then
		local ok, data = pcall(C_TooltipInfo.GetHyperlink, slot.link)
		if ok and data and data.lines then
			for _, line in ipairs(data.lines) do
				if type(line.leftText) == "string" then parts[#parts + 1] = line.leftText end
				if type(line.rightText) == "string" then parts[#parts + 1] = line.rightText end
			end
		else
			complete = false
		end
	end
	-- without colour codes
	local text = table.concat(parts, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower()
	if complete then searchText[key] = text end
	return text
end

-- every word typed in the search box must be somewhere in the item's text
local filterWords = {}
local function Matches(slot, letter)
	if filter == "" then return true end
	local text = slot and SearchText(slot) or ""
	if letter then text = text .. " " .. ((letter.subject or "") .. " " .. (letter.sender or "")):lower() end
	for _, word in ipairs(filterWords) do
		if not text:find(word, 1, true) then return false end
	end
	return true
end

-- Keep the inbox order in cells for Sync. Sections store indices into cells,
-- so a resort never changes which mail or attachment a click takes.
-- Some Classic item records put the original tailoring materials in generic Trade Goods.
local classicCloth = {
	[2589] = true, [2592] = true, [4306] = true, [4338] = true, [14047] = true,
	[14256] = true, [14342] = true, [2996] = true, [2997] = true, [4305] = true,
	[4339] = true, [14048] = true,
}
local weaponGlyph = { [0]=7, [1]=7, [2]=8, [3]=5, [4]=10, [5]=10, [6]=9,
	[7]=3, [8]=3, [10]=9, [13]=29, [15]=3, [16]=3, [18]=8, [19]=4, [20]=6 }
local armorGlyph = { INVTYPE_HEAD=28, INVTYPE_FEET=14, INVTYPE_HAND=29, INVTYPE_LEGS=30,
	INVTYPE_SHIELD=11, INVTYPE_FINGER=15, INVTYPE_NECK=27, INVTYPE_ROBE=13, INVTYPE_CLOAK=13 }
local materialGlyph = { [4]=1, [5]=0, [6]=18, [7]=17, [8]=19, [9]=16 }
local classGlyph = { [0]=2, [1]=21, [3]=1, [5]=16, [6]=8, [9]=22, [11]=21, [12]=20, [13]=31 }
-- Classic quest gems and several generic materials share these inventory textures.
local knownGlyph = { [134128]=1, [132911]=0, [135327]=3, [135469]=4, [135610]=5,
	[134830]=2, [132932]=6, [133916]=19, [133849]=17, [134306]=18 }
local function ItemGroup(slot)
	if classicCloth[slot.itemID] then return "Cloth", 0 end
	local key = slot.itemID or slot.link
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if key and instant then
		local _, class, subclass, equip, _, classID, subID = instant(key)
		local glyph = knownGlyph[slot.texture]
		if classID == 2 then return "Gear", glyph or weaponGlyph[subID] or 3 end
		if classID == 4 then return "Gear", glyph or armorGlyph[equip] or 12 end
		if classID == 7 then
			if subID == 5 then return "Cloth", 0 end
			return subclass or class or "Trade goods", glyph or materialGlyph[subID] or 23
		end
		if class and class ~= "" then
			if classID == 0 and subID == 5 then glyph = glyph or 19 end
			return class, glyph or classGlyph[classID] or 23
		end
		if slot.itemID and not missingInfo[slot.itemID] then
			missingInfo[slot.itemID] = true
			if C_Item and C_Item.RequestLoadItemDataByID then
				C_Item.RequestLoadItemDataByID(slot.itemID)
			end
		end
	end
	return "Other", knownGlyph[slot.texture] or 23
end

-- Materials, consumables, weapons, armor, then other objects.
local glyphOrder = {}
for rank, glyph in ipairs({0, 18, 16, 17, 1, 19, 2, 3, 7, 10, 9, 4, 5, 8, 6,
	11, 12, 13, 28, 29, 30, 14, 15, 27, 21, 22, 20, 31, 23}) do
	glyphOrder[glyph] = rank
end

local function GroupCells()
	wipe(sections)
	wipe(slotGlyphs)
	wipe(mailOrder)
	wipe(missingInfo)
	local groups = {}
	for index = 1, cellCount do
		local slot = cells[index]
		if slot then
			local label, glyph = ItemGroup(slot)
			slotGlyphs[index] = glyph
			mailOrder[#mailOrder + 1] = index
			local group = groups[label]
			if not group then
				group = { label = label }
				groups[label] = group
				sections[#sections + 1] = group
			end
			group[#group + 1] = index
		end
	end
	table.sort(sections, function(a, b)
		if a.label == b.label then return false end
		if a.label == "Other" then return false end
		if b.label == "Other" then return true end
		return a.label < b.label
	end)
	for _, group in ipairs(sections) do
		table.sort(group, function(a, b)
			local first, second = cells[a].name or "", cells[b].name or ""
			if first ~= second then return first < second end
			return a < b
		end)
	end
	-- Flat mail view sorts across every letter. Preserve inbox indices for pickup.
	table.sort(mailOrder, function(a, b)
		if slotGlyphs[a] ~= slotGlyphs[b] then return glyphOrder[slotGlyphs[a]] < glyphOrder[slotGlyphs[b]] end
		local left, right = cells[a], cells[b]
		local nameA, nameB = left.name or "", right.name or ""
		if nameA ~= nameB then return nameA < nameB end
		local idA, idB = left.itemID or 0, right.itemID or 0
		if idA ~= idB then return idA < idB end
		return a < b
	end)
end

local function Arrange()
	wipe(cells)
	for i, slot in ipairs(slots) do cells[i] = slot end
	local n = #slots
	cellCount = n
	-- 8 wide while 12 rows are enough, then wider (up to 16), then more rows that scroll
	gridCols = COLS_MIN
	if n > COLS_MIN * ROWS_MAX then gridCols = math.min(COLS_MAX, math.ceil(n / ROWS_MAX)) end
	GroupCells()
end

-- After the inbox changed while the window is open: every item stays in its place and
-- an item that is gone leaves its place empty. (Run after Scan.)
local function Sync()
	local used, from, waiting = {}, 1, {}
	for i = 1, cellCount do
		local old = cells[i]
		if old and old.taking then
			waiting[#waiting + 1] = i -- being taken right now: decided below
		elseif old then
			-- the inbox keeps its order, so the same item is further on in the new list
			local found
			for j = from, #slots do
				if slots[j].sig == old.sig then found = j break end
			end
			if found then
				cells[i] = slots[found]
				used[found] = true
				from = found + 1
			else
				cells[i] = false
			end
		end
	end
	for j, slot in ipairs(slots) do
		if not used[j] then
			-- still in the inbox: it is an item whose take has not gone through yet ...
			local placed = false
			for k, i in ipairs(waiting) do
				if i and cells[i].sig == slot.sig then
					slot.taking = true
					cells[i] = slot
					waiting[k] = false
					placed = true
					break
				end
			end
			-- ... or something new (a mail arrived): put everything in order again
			if not placed then
				Arrange()
				return
			end
		end
	end
	for _, i in ipairs(waiting) do
		if i then cells[i] = false end -- taken
	end
end

-- reads the inbox again and redraws; stopTaking = a take failed or timed out, nothing is on its way
local function Reread(stopTaking)
	if stopTaking then
		for i = 1, cellCount do
			if cells[i] then cells[i].taking = nil end
		end
	end
	Scan()
	Sync()
	Refresh()
end

-- the game is still busy with the last mail command (a take, the deletion of an emptied mail)
local function MailPending()
	return C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending()
end

-- Only count matching, still-funded letters. Inbox indices can change and
-- auction proceeds can produce several identical headers.
local function CoinLetters(pendingKey)
	local target, targetKey, matching = nil, pendingKey, 0
	for mail = GetInboxNumItems(), 1, -1 do
		local _, _, sender, subject, money, cod, _, _, _, _, _, _, gm = GetInboxHeaderInfo(mail)
		if EligibleMoney(money, cod, gm) then
			local key = (sender or "") .. "\031" .. (subject or "") .. "\031" .. money
			if not targetKey then target, targetKey = mail, key end
			if key == targetKey then matching = matching + 1 end
		end
	end
	return target, targetKey, matching
end

local function StopCoins(message)
	coinRun = nil
	coinStatus = message
	Refresh()
end

local function CollectNext(run)
	if coinRun ~= run then return end
	if not atMailbox or viewing or not window:IsShown() or not inboxLoaded then
		StopCoins()
		return
	end
	-- Wait for the previous letter's money to disappear before issuing another command.
	local waiting = MailPending()
	if not waiting and run.key then
		local _, _, remaining = CoinLetters(run.key)
		waiting = remaining >= run.count
	end
	if not waiting then
		local mail, key, count = CoinLetters()
		if not mail then
			Scan()
			Sync()
			StopCoins("Coins collected")
			return
		end
		run.key, run.count, run.deadline = key, count, GetTime() + 5
		TakeInboxMoney(mail)
	elseif GetTime() >= run.deadline then
		StopCoins("Mailbox busy. Try again.")
		return
	end
	C_Timer.After(0.25, function() CollectNext(run) end)
end

coins:SetScript("OnClick", function()
	if coinRun or busy > 0 or takeAll or not atMailbox or viewing or not inboxLoaded
		or totalMoney <= 0 or not TakeInboxMoney then return end
	coinStatus = nil
	coinRun = { deadline = GetTime() + 5 }
	Refresh()
	CollectNext(coinRun)
end)

-- a take is on its way; if the inbox does not update in 3 s, stop waiting
local function Take(slot)
	coinStatus = nil
	if not inboxLoaded then return end -- the inbox has not come from the server yet: places may be wrong
	-- mails move up when one above is emptied and deleted: make sure this place still holds this item
	if GetInboxItemLink(slot.mail, slot.attach) ~= slot.link then
		takeAll = nil
		Reread(true)
		return
	end
	-- and never from a C.O.D. or GM mail, checked again right now (taking from a C.O.D. mail pays for it)
	local _, _, _, _, _, cod, _, _, _, _, _, _, isGM = GetInboxHeaderInfo(slot.mail)
	if (cod and cod > 0) or isGM then
		takeAll = nil
		Reread(true)
		return
	end
	takeSerial = takeSerial + 1
	local mine = takeSerial
	busy = 1
	slot.taking = true
	TakeInboxItem(slot.mail, slot.attach)
	C_Timer.After(3, function()
		-- still waiting for THIS take (no inbox update since, no newer take): give up
		if busy > 0 and takeSerial == mine then
			busy, takeAll = 0, nil
			Reread(true)
		end
	end)
end

-- right click: take the next stack of the same item, until there is none
local function ContinueTakeAll()
	if not takeAll or busy > 0 or not window:IsShown() then return end
	if MailPending() then
		C_Timer.After(0.2, ContinueTakeAll)
		return
	end
	Scan()
	Sync()
	-- take from the LAST mail first: a mail that is emptied gets deleted and the mails below it
	-- move up, which would make the next take point at the wrong mail
	local best
	for i = 1, cellCount do
		local slot = cells[i]
		if slot and slot.itemID == takeAll and not slot.cod and not slot.isGM and not slot.taking then
			if not best or slot.mail > best.mail or (slot.mail == best.mail and slot.attach > best.attach) then
				best = slot
			end
		end
	end
	if best then
		Refresh()
		Take(best)
		return
	end
	takeAll = nil
	Refresh()
end

---------------------------------------------------------------------------
-- ITEM BUTTONS
---------------------------------------------------------------------------
local function OnClick(self, mouseButton)
	local slot = self.slot
	if not slot then return end
	if IsModifiedClick() then
		HandleModifiedItemClick(slot.link)
		return
	end
	if slot.saved then
		if viewing then
			UIErrorsFrame:AddMessage("This is the remembered inbox of " .. viewing .. ": log in with it to take this.", 1, 0.5, 0.25)
		else
			UIErrorsFrame:AddMessage("Open a mailbox to take this.", 1, 0.5, 0.25)
		end
		return
	end
	if slot.isGM then
		UIErrorsFrame:AddMessage("GM mail: open it in the inbox to take this.", 1, 0.5, 0.25)
		return
	end
	if slot.cod then
		UIErrorsFrame:AddMessage("Cash on delivery: open the mail in the inbox to pay and take it.", 1, 0.5, 0.25)
		return
	end
	if busy > 0 or takeAll or coinRun or MailPending() then return end
	if mouseButton == "RightButton" then takeAll = slot.itemID end
	Take(slot)
end

local function OnEnter(self)
	local slot = self.slot
	if not slot then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if not slot.saved then
		GameTooltip:SetInboxItem(slot.mail, slot.attach)
	elseif slot.link then
		GameTooltip:SetHyperlink(slot.link)
	else
		GameTooltip:SetText(slot.name)
	end
	GameTooltip:AddLine(" ")
	if slot.sender then GameTooltip:AddDoubleLine("From", slot.sender, 0.6, 0.6, 0.6, 1, 1, 1) end
	local r, g, b = 1, 1, 1
	if slot.daysLeft and slot.daysLeft <= EXPIRY_DAYS then r, g, b = 1, 0.25, 0.25 end
	GameTooltip:AddDoubleLine(slot.wasReturned and "Deleted in" or "Expires in", slot.daysLeft and DaysText(slot.daysLeft) or "Unknown", 0.6, 0.6, 0.6, r, g, b)
	if slot.isGM then
		GameTooltip:AddLine("GM mail: open it in the inbox to take this.", 1, 0.5, 0.25, true)
	elseif slot.cod then
		GameTooltip:AddLine("Cash on delivery: " .. MoneyText(slot.cod), 1, 0.5, 0.25)
		GameTooltip:AddLine("Open the mail in the inbox to pay and take it.", 1, 0.5, 0.25, true)
	elseif slot.saved then
		GameTooltip:AddLine("Remembered inbox: log in with this character to take it.", 0.6, 0.6, 0.6, true)
	else
		GameTooltip:AddLine("Left click: take   Right click: take all of these", 0.6, 0.6, 0.6)
	end
	GameTooltip:Show()
end

local function GetButton(i)
	local b = buttons[i]
	if b then return b end
	b = CreateFrame("Button", "MailBankItem" .. i, content)
	b.edge = PanelFill(b, "BACKGROUND", 0.28, 0.33, 0.32)
	b.edge:SetAllPoints()
	local face = PanelFill(b, "BORDER", 0.055, 0.071, 0.074)
	face:SetPoint("TOPLEFT", 1, -1)
	face:SetPoint("BOTTOMRIGHT", -1, 1)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 2, -2)
	b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	b.count:SetPoint("BOTTOMRIGHT", -3, 3)
	local hover = PanelFill(b, "HIGHLIGHT", 0.65, 0.88, 0.81, 0.15)
	hover:SetAllPoints()
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", OnClick)
	b:SetScript("OnEnter", OnEnter)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- red frame: the mail expires soon
	b.expiryFrame = CreateFrame("Frame", nil, b)
	b.expiryFrame:SetAllPoints()
	for i, edge in ipairs({ {"TOPLEFT", "TOPRIGHT"}, {"BOTTOMLEFT", "BOTTOMRIGHT"},
		{"TOPLEFT", "BOTTOMLEFT"}, {"TOPRIGHT", "BOTTOMRIGHT"} }) do
		local strip = PanelFill(b.expiryFrame, "OVERLAY", 1, 0.15, 0.12)
		strip:SetPoint(edge[1])
		strip:SetPoint(edge[2])
		if i <= 2 then
			strip:SetHeight(2)
		else
			strip:SetWidth(2)
		end
	end
	b.expiryFrame:Hide()
	b.expiry = b.expiryFrame:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	b.expiry:SetPoint("TOPLEFT", 2, -2)
	b.expiry:SetTextColor(1, 0.25, 0.25)
	b.searchOverlay = b:CreateTexture(nil, "OVERLAY", nil, 4)
	b.searchOverlay:SetAllPoints()
	b.searchOverlay:SetColorTexture(0, 0, 0, 0.70)
	b.searchOverlay:Hide()
	buttons[i] = b
	return b
end

local function GroupHeading(index)
	if headings[index] then return headings[index] end
	local h = Control("MailBankHeading" .. index, content, "")
	h.fill:SetColorTexture(1, 1, 1, 0.06)
	h.label:ClearAllPoints()
	h.label:SetPoint("TOPLEFT", 19, -4)
	h.label:SetPoint("TOPRIGHT", -6, -4)
	h.label:SetHeight(15)
	h.label:SetJustifyH("LEFT")
	h.label:SetWordWrap(false)
	h.mark = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	h.mark:SetPoint("TOPLEFT", 5, -4)
	h:SetScript("OnClick", function(self)
		if not self.category then return end
		local folded = MailBankDB.collapsed
		folded[self.category] = not folded[self.category] or nil
		Refresh()
	end)
	headings[index] = h
	return h
end

local function DrawStack(number, index, position, y, matches)
	local slot = cells[index]
	local b = GetButton(number)
	local col, row = (position - 1) % gridCols, math.floor((position - 1) / gridCols)
	b:SetSize(SIZE, SIZE)
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", col * (SIZE + GAP), -y - row * (SIZE + GAP))
	b.slot = slot
	local texture = slot.texture
	if not texture and slot.itemID and C_Item and C_Item.GetItemIconByID then
		texture = C_Item.GetItemIconByID(slot.itemID)
	end
	b.icon:SetTexture(texture or 134400)
	b.icon:SetTexCoord(0.0625, 0.9375, 0.0625, 0.9375)
	b.icon:SetDesaturated(not not (slot.cod or slot.isGM))
	b.count:SetText((slot.count or 0) > 1 and slot.count or "")
	local quality = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[slot.quality]
	if quality and slot.quality ~= 1 then
		b.edge:SetColorTexture(quality.r, quality.g, quality.b, 0.85)
	else
		b.edge:SetColorTexture(0.28, 0.33, 0.32, 1)
	end
	local urgent = slot.daysLeft and slot.daysLeft <= EXPIRY_DAYS
	b.expiry:SetText(urgent and DaysText(slot.daysLeft) or "")
	b.expiryFrame:SetShown(not not urgent)
	b.searchOverlay:SetShown(not matches)
	b:Show()
end

local function RenderMail()
	local occupied = {}
	local used = 0
	for _, index in ipairs(mailOrder) do
		local slot = cells[index]
		if slot then
			if slot.mail then occupied[slot.mail] = true end
			if Matches(slot, letters[slot.mail]) then
				used = used + 1
				DrawStack(used, index, used, 0, true)
			end
		end
	end
	local y = math.ceil(used / gridCols) * (SIZE + GAP)
	local titles = 0
	for i, letter in ipairs(letters) do
		if not occupied[i] and Matches(nil, letter) then
			titles = titles + 1
			local h = GroupHeading(titles)
			local parts = { "Mail " .. i }
			if letter.cod then
				parts[#parts + 1] = "C.O.D. " .. MoneyText(letter.cod)
			elseif (letter.money or 0) > 0 then
				parts[#parts + 1] = MoneyText(letter.money)
			end
			if letter.isGM then parts[#parts + 1] = "GM mail" end
			if letter.daysLeft and letter.daysLeft <= EXPIRY_DAYS then
				parts[#parts + 1] = "|cffff655d" .. DaysText(letter.daysLeft) .. " left|r"
			end
			h.category = nil
			h:EnableMouse(false)
			h.mark:SetText("")
			h.label:SetText(table.concat(parts, "   "))
			h:ClearAllPoints()
			h:SetPoint("TOPLEFT", 0, -y)
			h:SetPoint("TOPRIGHT", 0, -y)
			h:SetHeight(22)
			h:Show()
			y = y + 26
		end
	end
	return y, used, titles, used
end

local empty = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
empty:SetPoint("CENTER")
empty:SetTextColor(0.70, 0.76, 0.75)

function Refresh()
	if not window:IsShown() then return end
	local n = #slots
	local mailView = MailBankDB.viewMode == "mail"
	for mode, b in pairs(modeButtons) do
		local active = mode == (mailView and "mail" or "category")
		b.fill:SetColorTexture(0.46, 0.72, 0.67, active and 0.33 or 0.07)
		b.label:SetTextColor(active and 1 or 0.72, active and 1 or 0.75, active and 1 or 0.74)
	end
	local y, used, titles, matching = 0, 0, 0, 0
	if mailView then
		y, used, titles, matching = RenderMail()
	else
		for _, group in ipairs(sections) do
			local live, hits, urgent = 0, 0, 0
			local matched = {}
			for _, index in ipairs(group) do
				local slot = cells[index]
				if slot then
					live = live + 1
					matched[index] = Matches(slot)
					if matched[index] then hits = hits + 1 end
					if slot.daysLeft and slot.daysLeft <= EXPIRY_DAYS then urgent = urgent + 1 end
				end
			end
			matching = matching + hits
			if live > 0 then
				titles = titles + 1
				local h = GroupHeading(titles)
				local collapsed = MailBankDB.collapsed[group.label]
				local quantity = (filter ~= "" and hits .. "/" or "") .. live
				local label = group.label .. "  |cffafbab6" .. quantity .. "|r"
				if urgent > 0 then label = label .. "   |cffff766b" .. urgent .. " expiring|r" end
				h.category = group.label
				h:EnableMouse(true)
				h.label:SetText(label)
				h.mark:SetText(collapsed and "+" or "-")
				h:ClearAllPoints()
				h:SetPoint("TOPLEFT", 0, -y)
				h:SetPoint("TOPRIGHT", 0, -y)
				h:SetHeight(22)
				h:Show()
				y = y + 25
				if not collapsed then
					for position, index in ipairs(group) do
						if cells[index] then
							used = used + 1
							DrawStack(used, index, position, y, matched[index])
						end
					end
					y = y + math.ceil(#group / gridCols) * (SIZE + GAP)
				end
				y = y + 4
			end
		end
	end
	for i = used + 1, #buttons do
		buttons[i].slot = nil
		buttons[i]:Hide()
	end
	for i = titles + 1, #headings do
		headings[i]:Hide()
	end
	Layout(gridCols, y)
	local saved = (viewing or not atMailbox) and MailBankDB.chars[viewing or charKey]
	local message
	if not atMailbox and not saved then message = "Open this character's mailbox once to save its inbox."
	elseif atMailbox and not viewing and not inboxLoaded then message = "Loading inbox..."
	elseif mailView and filter ~= "" and (n > 0 or #letters > 0) then message = "No matching mail"
	elseif mailView and legacySnapshot then message = "Visit this character's mailbox to refresh the saved mail."
	else message = mailView and "No mail" or "No item attachments" end
	empty:SetText(message)
	empty:SetShown(titles == 0 and used == 0)

	local countLabel = n == 1 and " stack" or " stacks"
	countText:SetText((filter == "" and "" or matching .. " / ") .. n .. countLabel)
	if totalMoney > 0 and coinStatus == "Coins collected" then coinStatus = nil end
	if saved then
		statusText:SetText("as of " .. AgeText(time() - saved.time) .. " ago, view only")
	elseif viewing then
		statusText:SetText("No saved inbox")
	else
		statusText:SetText(coinRun and "Collecting coins..." or takeAll and "Taking items..." or coinStatus or "")
	end
	moneyText:SetText(MoneyText(totalMoney))
	local canCollect = atMailbox and inboxLoaded and not viewing and totalMoney > 0
		and not coinRun and not takeAll and busy == 0 and TakeInboxMoney ~= nil
	coins:SetEnabled(not not canCollect)
	coins:SetAlpha(canCollect and 1 or 0.48)

	if GameTooltip:IsShown() then
		local owner = GameTooltip:GetOwner()
		if owner and owner.slot and owner:IsMouseOver() then OnEnter(owner) end
	end
end

search:HookScript("OnTextChanged", function(self)
	local value = self:GetText() or ""
	hint:SetShown(value == "")
	clear:SetShown(value ~= "")
	filter = strtrim(value):lower()
	wipe(filterWords)
	for word in filter:gmatch("%S+") do filterWords[#filterWords + 1] = word end
	Refresh()
end)

-- shows the inbox of the chosen character: your own (live) or a remembered one
local function View(name)
	coinRun, coinStatus = nil, nil
	viewing = (name ~= charKey) and name or nil
	takeAll = nil
	charDropDown.label:SetText(CharLabel(name))
	Scan()
	Arrange()
	Refresh()
end

local picker = CreateFrame("Frame", "MailBankCharacterMenu", window)
picker:Hide()
picker:SetFrameStrata("FULLSCREEN_DIALOG")
picker:SetPoint("TOPLEFT", charDropDown, "BOTTOMLEFT", 0, -2)
picker:SetWidth(240)
picker:EnableMouse(true)
picker:EnableMouseWheel(true)
PanelFill(picker, "BACKGROUND", 0.015, 0.015, 0.015, 0.95):SetAllPoints()
local choices, names, first = {}, {}, 1
local PAGE = 8
local previous = Control(nil, picker, "Previous")
local nextPage = Control(nil, picker, "Next")
previous:SetSize(96, 21)
nextPage:SetSize(96, 21)
previous:SetPoint("BOTTOMLEFT", 4, 3)
nextPage:SetPoint("BOTTOMRIGHT", -4, 3)

local function DrawPicker()
	local visible = math.min(PAGE, #names - first + 1)
	for i = 1, visible do
		local row = choices[i]
		if not row then
			row = Control("MailBankCharacterChoice" .. i, picker, "")
			row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 24)
			row:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 24)
			row:SetHeight(23)
			row.label:ClearAllPoints()
			row.label:SetPoint("LEFT", 7, 0)
			row.label:SetPoint("RIGHT", -7, 0)
			row.label:SetJustifyH("LEFT")
			row.label:SetWordWrap(false)
			row:SetScript("OnClick", function(self)
				picker:Hide()
				View(self.character)
			end)
			choices[i] = row
		end
		row.character = names[first + i - 1]
		row.label:SetText(CharLabel(row.character, true))
		local selected = row.character == (viewing or charKey)
		row.fill:SetColorTexture(0.4, 0.7, 0.6, selected and 0.27 or 0)
		row:Show()
	end
	for i = visible + 1, #choices do choices[i]:Hide() end
	local pages = #names > PAGE
	picker:SetHeight(8 + visible * 24 + (pages and 25 or 0))
	previous:SetShown(pages)
	nextPage:SetShown(pages)
	previous:SetEnabled(first > 1)
	nextPage:SetEnabled(first + PAGE <= #names)
end

local function ChangePage(direction)
	first = math.max(1, math.min(1 + math.floor((#names - 1) / PAGE) * PAGE, first + direction * PAGE))
	DrawPicker()
end
previous:SetScript("OnClick", function() ChangePage(-1) end)
nextPage:SetScript("OnClick", function() ChangePage(1) end)
picker:SetScript("OnMouseWheel", function(_, delta) ChangePage(delta > 0 and -1 or 1) end)
picker:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
picker:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
picker:SetScript("OnEvent", function(self)
	if not self:IsMouseOver() and not charDropDown:IsMouseOver() then self:Hide() end
end)
charDropDown:SetScript("OnClick", function()
	if picker:IsShown() then picker:Hide(); return end
	wipe(names)
	for name in pairs(MailBankDB.chars) do
		if name ~= charKey then names[#names + 1] = name end
	end
	table.sort(names)
	table.insert(names, 1, charKey)
	first = 1
	for i, name in ipairs(names) do
		if name == viewing then first = 1 + math.floor((i - 1) / PAGE) * PAGE end
	end
	DrawPicker()
	picker:Show()
end)

for mode, b in pairs(modeButtons) do
	b:SetScript("OnClick", function()
		MailBankDB.viewMode = mode
		picker:Hide()
		scrollBar:SetValue(0)
		Refresh()
	end)
end

window:SetScript("OnShow", function()
	Anchor()
	viewing = nil -- always starts on your own inbox
	charDropDown.label:SetText(charKey and CharLabel(charKey) or "")
	Scan()
	Arrange() -- opening the window puts the items in order
	Refresh()
end)
window:SetScript("OnHide", function()
	FinishDrag()
	picker:Hide()
	search:ClearFocus()
	coinRun, coinStatus, takeAll = nil, nil, nil
end)

-- shows / hides the window (the tab, the Baganator button and /mailbank)
local function Toggle()
	local open = not window:IsShown()
	if atMailbox then MailBankDB.closed = not open end -- remembered only at the mailbox
	window:SetShown(open)
	PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
end

---------------------------------------------------------------------------
-- BUTTON IN BAGANATOR'S BAG WINDOW (only when Baganator is installed)
---------------------------------------------------------------------------
local bagButton
local function MakeBaganatorButton()
	if bagButton or not (Baganator and Baganator.API and Baganator.API.RegisterRegion) then return end
	-- same template as Baganator's own buttons at the top of the bag window
	bagButton = CreateFrame("Button", "MailBankBaganatorButton", UIParent, "BaganatorTooltipIconButtonTemplate")
	bagButton.tooltipHeader = "Mail Bank"
	bagButton.tooltipText = "Items in your mailbox"
	bagButton.Icon = bagButton:CreateTexture(nil, "ARTWORK")
	bagButton.Icon:SetSize(18, 18)
	bagButton.Icon:SetPoint("CENTER")
	Glyph(bagButton.Icon, 24)
	bagButton:SetScript("OnClick", Toggle)
	-- Baganator moves the button into its window; keep it above the window's border like its own buttons
	hooksecurefunc(bagButton, "SetParent", function(self) self:SetFrameLevel(700) end)
	if Baganator.Skins and Baganator.Skins.AddFrame then
		Baganator.Skins.AddFrame("IconButton", bagButton, { "mailBank" }) -- follows Baganator's skin
	end
	-- "bottom_left" = the row of buttons at the bottom left (Baganator 864 no longer shows "top_left" regions)
	Baganator.API.RegisterRegion("Mail Bank", "MailBank", "backpack", "bottom_left", bagButton)
	-- choosing a character in Baganator's "All Characters" list shows that character's inbox here too (only while open)
	if Baganator.CallbackRegistry then
		Baganator.CallbackRegistry:RegisterCallback("CharacterSelect", function(_, character)
			if not window:IsShown() or type(character) ~= "string" then return end
			local who = character:match("^[^-]+") -- "Name Surname", without the realm (Baganator writes it differently)
			if who == charKey:match("^[^-]+") then View(charKey) return end
			for name in pairs(MailBankDB.chars) do
				if name:match("^[^-]+") == who then View(name) return end
			end
			View(who .. "-" .. (GetRealmName() or "")) -- not remembered: shows an empty inbox with a note
		end, window)
	end
	if Baganator.API.RequestLayoutUpdate then Baganator.API.RequestLayoutUpdate() end
end

---------------------------------------------------------------------------
-- TAB UNDER THE MAILBOX (shows / hides the window)
---------------------------------------------------------------------------
local tab
local function MakeTab()
	if tab or not MailFrame or not MailFrameTab2 then return end
	tab = Control("MailBankTab", MailFrame, "Mail Bank")
	tab:SetSize(88, 25)
	tab:SetPoint("LEFT", MailFrameTab2, "RIGHT", 4, 0)
	local icon = ControlGlyph(tab, 24, 15)
	icon:ClearAllPoints()
	icon:SetPoint("LEFT", 7, 0)
	tab.label:ClearAllPoints()
	tab.label:SetPoint("LEFT", icon, "RIGHT", 5, 0)
	local indicator = PanelFill(tab, "ARTWORK", 0.36, 0.74, 0.66)
	indicator:SetPoint("TOPLEFT")
	indicator:SetPoint("TOPRIGHT")
	indicator:SetHeight(2)
	local function UpdateTab()
		local selected = atMailbox and window:IsShown()
		indicator:SetShown(selected)
		tab.fill:SetColorTexture(0.04, 0.10, 0.09, selected and 0.94 or 0.78)
		tab.label:SetTextColor(selected and 0.8 or 0.88, selected and 0.97 or 0.88, selected and 0.89 or 0.88)
	end
	window:HookScript("OnShow", UpdateTab)
	window:HookScript("OnHide", UpdateTab)
	UpdateTab()
	tab:SetScript("OnClick", Toggle)
	MailFrame:HookScript("OnHide", function()
		atMailbox = false -- the game does not always send MAIL_CLOSED when the mailbox closes
		window:Hide()
	end)
	if OpenMailFrame then
		OpenMailFrame:HookScript("OnShow", Anchor)
		OpenMailFrame:HookScript("OnHide", Anchor)
	end
end

---------------------------------------------------------------------------
-- EVENTS
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("MAIL_SHOW")
events:RegisterEvent("MAIL_CLOSED")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:RegisterEvent("MAIL_FAILED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("UI_ERROR_MESSAGE")
-- error messages that mean a take failed (the texts of the game, in its language)
local TAKE_ERRORS = {}
for _, name in ipairs({ "ERR_INV_FULL", "ERR_ITEM_MAX_COUNT", "ERR_MAIL_DATABASE_ERROR", "ERR_ITEM_UNIQUE_EQUIPPABLE",
	"ERR_ITEM_MAX_LIMIT_CATEGORY_COUNT_EXCEEDED_IS", "ERR_ITEM_MAX_LIMIT_CATEGORY_SOCKETED_EXCEEDED_IS" }) do
	if _G[name] then TAKE_ERRORS[_G[name]] = true end
end
events:SetScript("OnEvent", function(self, event, arg1, ...)
	if event == "ADDON_LOADED" then
		if arg1 == "MailBank" then
			MailBankDB = MailBankDB or {}
			MailBankDB.chars = MailBankDB.chars or {} -- "Name-Realm" -> { time, money, items } as last seen in its mailbox
			local name, surname = UnitName("player")
			local sep = Constants and Constants.CharacterNameSeparatorConsts and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "
			local fullName = (surname and surname ~= "") and (name .. sep .. surname) or name
			local realm = GetRealmName() or ""
			charKey = fullName .. "-" .. realm
			if realm == "" then
				-- since the game update of 2026-11-22 the realm name is empty: take the remembered inbox
				-- with the same name and surname (whatever realm it was saved with)
				for key in pairs(MailBankDB.chars) do
					if key:sub(1, #fullName + 1) == fullName .. "-" and key ~= fullName .. "-" then charKey = key break end
				end
				if charKey ~= fullName .. "-" then MailBankDB.chars[fullName .. "-"] = nil end -- a copy saved without the realm
			else
				-- older versions remembered the inbox under the first name only; drop that (saved again at the next mailbox)
				local old = name .. "-" .. realm
				if old ~= charKey then MailBankDB.chars[old] = nil end
			end
			MailBankDB.collapsed = MailBankDB.collapsed or {}
			SIZE = MailBankDB.size or DEFAULT_SIZE
			MakeBaganatorButton() -- Baganator is loaded before this addon (OptionalDeps in the .toc)
		end
		MakeTab() -- the mailbox may load before or after this addon
		return
	end
	if event == "GET_ITEM_INFO_RECEIVED" then
		if window:IsShown() and missingInfo[arg1] and (...) then
			GroupCells()
			Refresh()
		end
	elseif event == "MAIL_SHOW" then
		MakeTab()
		busy, takeAll = 0, nil
		inboxLoaded = false
		atMailbox = true
		window:Hide() -- if it was open away from the mailbox: open it again next to the mailbox
		if not MailBankDB.closed then window:Show() end
	elseif event == "MAIL_CLOSED" then
		atMailbox = false
		window:Hide()
	elseif event == "MAIL_INBOX_UPDATE" then
		if not atMailbox then return end
		busy = 0
		inboxLoaded = true
		-- read your own inbox (this also remembers it), even when the window is closed or shows another character
		local other = viewing
		viewing = nil
		Scan()
		viewing = other
		if not window:IsShown() or not atMailbox then return end
		if viewing then Scan() end
		Sync()
		Refresh()
		if takeAll then C_Timer.After(0.2, ContinueTakeAll) end
	elseif event == "MAIL_FAILED" or (event == "UI_ERROR_MESSAGE" and busy > 0 and TAKE_ERRORS[(...)]) then
		-- bags full, item unique, ... : stop taking (other error messages of the game are left alone;
		-- UI_ERROR_MESSAGE gives the error type first, its text second)
		if coinRun then StopCoins("Collection stopped. Try again.") end
		if takeAll or busy > 0 then
			busy, takeAll = 0, nil
			Reread(true)
		end
	end
end)

SLASH_MAILBANK1 = "/mailbank"
SlashCmdList.MAILBANK = function(msg)
	if (msg or ""):match("^%s*text") then
		-- for finding out why the search does not find something: what is searched in for each item
		print("Mail Bank: tooltip reading " .. ((C_TooltipInfo and C_TooltipInfo.GetHyperlink) and "available" or "NOT available in this client"))
		for i = 1, math.min(#slots, 3) do
			print(i .. ": " .. SearchText(slots[i]):gsub("\n", " / "))
		end
		return
	end
	if (msg or ""):match("^%s*bag") then
		-- for finding out why the button in Baganator's bag window cannot be seen
		if not bagButton then
			print("Mail Bank: no Baganator button (Baganator " .. ((Baganator and Baganator.API and Baganator.API.RegisterRegion) and "found" or "NOT found") .. ")")
		else
			local parent = bagButton:GetParent()
			print("Mail Bank: Baganator button - in " .. tostring(parent and parent:GetName()) .. ", shown " .. tostring(bagButton:IsVisible())
				.. ", level " .. bagButton:GetFrameLevel() .. ", width " .. math.floor(bagButton:GetWidth()) .. ", placed " .. tostring(bagButton:GetNumPoints() > 0))
		end
		return
	end
	if (msg or ""):match("^%s*forget") then
		if viewing then
			local name = viewing
			MailBankDB.chars[name] = nil
			View(charKey)
			print("Mail Bank: forgot the remembered inbox of " .. name)
		else
			print("Mail Bank: first choose another character in the window's drop-down.")
		end
		return
	end
	if strtrim(msg or "") == "" then
		Toggle()
		return
	end
	local size = tonumber((msg or ""):match("^%s*size%s+(%d+)"))
	if size and size >= 24 and size <= 80 then
		SIZE = size
		MailBankDB.size = size
		if window:IsShown() then Anchor() Refresh() end
		print("Mail Bank: icon size " .. size)
	else
		print("Mail Bank: /mailbank   opens / closes the window (away from a mailbox: view only)")
		print("Mail Bank: /mailbank size N   (24-80, now " .. SIZE .. ", default " .. DEFAULT_SIZE .. ")")
		print("Mail Bank: /mailbank forget   forgets the remembered inbox of the character chosen in the drop-down")
	end
end

---------------------------------------------------------------------------
-- NEW VERSION NOTICE (the same in all of these addons). Every copy of this addon in your guild and
-- in your group (party, raid) tells its version in a hidden addon message (players do not see
-- these). Who hears a newer one than its own gets ONE line in the chat. Who has a newer one and hears an older one tells its
-- version back, so the news reaches also those who log in later. Nothing is downloaded or run:
-- the message is read only as a version number, and the line in the chat is our own text.
-- The version is "## Version" in the .toc: raise it with every release.
---------------------------------------------------------------------------
do
	local ADDON_NAME, TITLE = "MailBank", "Mail Bank"
	local PREFIX = "MailBank"  -- addon message prefix (at most 16 characters)
	local REPO_URL = "https://github.com/kopfik/mailbank-forever"
	local MY_VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "0"
	local toldNewer          -- the newer version was already told in this session
	local lastSameHeard = {} -- channel -> when someone there last told the same version as ours (then we need not tell it)
	local replyQueued = {}   -- channel -> we are about to tell our version back there

	local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end

	-- "1.10" -> { 1, 10 }; nil when it is not a version number
	local function ParseVersion(v)
		if type(v) ~= "string" or Secret(v) or #v > 15 or not v:match("^%d+[%.%d]*$") then return nil end
		local parts = {}
		for n in v:gmatch("%d+") do parts[#parts + 1] = tonumber(n) end
		return parts
	end

	-- -1 = a older than b, 0 = the same, 1 = newer
	local function CompareVersions(a, b)
		for i = 1, math.max(#a, #b) do
			local x, y = a[i] or 0, b[i] or 0
			if x ~= y then return x > y and 1 or -1 end
		end
		return 0
	end

	-- the group you are in: an instance group (dungeon finder, battleground), a raid or a party
	local function GroupChannel()
		if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
		if IsInRaid() then return "RAID" end
		if IsInGroup() then return "PARTY" end
	end

	local CHANNELS = { GUILD = true, PARTY = true, RAID = true, INSTANCE_CHAT = true } -- where we tell our version
	local lastSent = {} -- channel -> when we last told our version there (at most once a minute)
	local function SendVersion(channel)
		if not CHANNELS[channel] or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
		if lastSent[channel] and GetTime() - lastSent[channel] < 60 then return end
		lastSent[channel] = GetTime()
		pcall(C_ChatInfo.SendAddonMessage, PREFIX, "v:" .. MY_VERSION, channel)
	end

	local function OnVersionMessage(text, channel)
		if type(text) ~= "string" or Secret(text) or Secret(channel) then return end
		local theirs, mine = ParseVersion(text:match("^v:(.+)$")), ParseVersion(MY_VERSION)
		if not theirs or not mine then return end
		local cmp = CompareVersions(theirs, mine)
		if cmp > 0 and not toldNewer then
			toldNewer = true
			print(TITLE .. ": a newer version " .. table.concat(theirs, ".") .. " is out (you have " .. MY_VERSION
				.. "). Download it from " .. REPO_URL)
		elseif cmp == 0 then
			lastSameHeard[channel] = GetTime()
		elseif cmp < 0 and CHANNELS[channel] and not replyQueued[channel] and GetTime() - (lastSameHeard[channel] or 0) > 60 then
			-- they have an older one: tell ours back, after a random moment, and only when nobody
			-- else with our version has told it meanwhile (so ten players do not all answer at once)
			replyQueued[channel] = true
			local asked = GetTime()
			C_Timer.After(2 + math.random() * 8, function()
				replyQueued[channel] = nil
				if (lastSameHeard[channel] or 0) < asked then SendVersion(channel) end
			end)
		end
	end

	local versionWatch = CreateFrame("Frame")
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
		versionWatch:RegisterEvent("CHAT_MSG_ADDON")
		versionWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
		versionWatch:RegisterEvent("GROUP_JOINED")
	end
	versionWatch:SetScript("OnEvent", function(self, event, prefix, text, channel)
		if event == "PLAYER_ENTERING_WORLD" then
			-- once after login, when the guild is known
			self:UnregisterEvent("PLAYER_ENTERING_WORLD")
			C_Timer.After(15, function() if IsInGuild() then SendVersion("GUILD") end end)
		elseif event == "GROUP_JOINED" then
			-- joined a party or a raid: tell those in it, a moment later (when the group is known)
			C_Timer.After(5, function() SendVersion(GroupChannel()) end)
		elseif not Secret(prefix) and prefix == PREFIX then
			OnVersionMessage(text, channel)
		end
	end)
end
