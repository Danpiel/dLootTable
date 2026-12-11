-- The building blocks of the views: a list that draws only the rows in sight (loot tables and
-- recipe lists run to hundreds of rows), tabs, buttons and a search box, all of them the game's
-- own templates (Skin.lua hands them to EllesmereUI when it's there).
--
-- A list shows entries: tables with
--   kind      "header" (a section's title, folds), "row" (the default), "text" (wrapping lines),
--             "space" (a gap)
--   text, sub the line and a smaller second line under it; right: text on the right
--   icon      a texture (file ID or path); quality: its border in the item quality's colour
--   status    a small texture before the icon (a quest's state); indent: steps to the right
--   folded    a header's fold state (nil: it doesn't fold); selected: drawn as chosen
--   onClick(entry, mouseButton), onEnter(entry, row), height
-- and anything else the view keeps on it.

local _, ns = ...
local Skin = ns.Skin

local Widgets = {}
ns.Widgets = Widgets

local ROW_H, SUB_H, HEADER_H, SPACE_H = 22, 32, 24, 8
local INDENT = 14
local WHITE = "Interface\\Buttons\\WHITE8X8"

------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------

local function OnEnter(row)
	local entry = row.entry
	if entry and entry.onEnter then
		entry.onEnter(entry, row)
	end
end

local function OnLeave(row)
	GameTooltip:Hide()
	if ResetCursor then
		ResetCursor()
	end
	local entry = row.entry
	if entry and entry.onLeave then
		entry.onLeave(entry, row)
	end
end

local function OnClick(row, button)
	local entry = row.entry
	if entry and entry.onClick then
		entry.onClick(entry, button, row)
	end
end

local function CreateRow(list)
	local row = CreateFrame("Button", nil, list.child)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.band = row:CreateTexture(nil, "BACKGROUND")
	row.band:SetAllPoints()
	row.band:SetTexture(WHITE)
	row.mark = row:CreateTexture(nil, "BORDER")
	row.mark:SetPoint("TOPLEFT")
	row.mark:SetPoint("BOTTOMLEFT")
	row.mark:SetWidth(2)
	row.mark:SetTexture(WHITE)
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.08)
	row.fold = row:CreateTexture(nil, "ARTWORK")
	row.fold:SetSize(14, 14)
	row.status = row:CreateTexture(nil, "ARTWORK")
	row.status:SetSize(14, 14)
	row.edge = row:CreateTexture(nil, "ARTWORK", nil, 1)
	row.edge:SetTexture(WHITE)
	row.icon = row:CreateTexture(nil, "ARTWORK", nil, 2)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.sub:SetJustifyH("LEFT")
	row.sub:SetWordWrap(false)
	row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.right:SetJustifyH("RIGHT")
	row.right:SetWordWrap(false)
	Skin:Font(row.text)
	Skin:Font(row.sub)
	Skin:Font(row.right)
	row:SetScript("OnEnter", OnEnter)
	row:SetScript("OnLeave", OnLeave)
	row:SetScript("OnClick", OnClick)
	return row
end

local function SetRow(row, entry, width)
	row.entry = entry
	local kind = entry.kind or "row"
	local x = 4 + (entry.indent or 0) * INDENT
	local r, g, b = Skin:Accent()

	row.band:SetShown(kind == "header" or entry.selected or entry.band and true or false)
	if kind == "header" then
		row.band:SetVertexColor(r, g, b, 0.14)
	elseif entry.selected then
		row.band:SetVertexColor(r, g, b, 0.22)
	elseif entry.band then
		row.band:SetVertexColor(1, 1, 1, 0.04)
	end
	row.mark:SetShown(entry.selected and true or false)
	row.mark:SetVertexColor(r, g, b, 1)

	if entry.folded ~= nil then
		row.fold:SetTexture(entry.folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
		row.fold:ClearAllPoints()
		row.fold:SetPoint("LEFT", x, 0)
		row.fold:Show()
		x = x + 18
	else
		row.fold:Hide()
	end

	if entry.status then
		row.status:SetTexture(entry.status)
		row.status:SetDesaturated(entry.statusGrey and true or false)
		row.status:SetAlpha(entry.statusGrey and 0.6 or 1)
		row.status:ClearAllPoints()
		row.status:SetPoint("LEFT", x, 0)
		row.status:Show()
		x = x + 16
	else
		row.status:Hide()
	end

	local height = row:GetHeight()
	if entry.icon then
		local size = entry.sub and 24 or math.min(18, height - 4)
		row.icon:SetTexture(entry.icon)
		row.icon:SetDesaturated(entry.iconGrey and true or false)
		row.icon:SetSize(size, size)
		row.icon:ClearAllPoints()
		row.icon:SetPoint("LEFT", x + 1, 0)
		row.icon:Show()
		if entry.quality and entry.quality >= 2 then
			local qr, qg, qb = ns.QualityColor(entry.quality)
			row.edge:SetVertexColor(qr, qg, qb, 0.9)
		else
			row.edge:SetVertexColor(0, 0, 0, 0.9)
		end
		row.edge:SetSize(size + 2, size + 2)
		row.edge:ClearAllPoints()
		row.edge:SetPoint("CENTER", row.icon)
		row.edge:Show()
		x = x + size + 7
	else
		row.icon:Hide()
		row.edge:Hide()
	end

	row.right:SetText(entry.right or "")
	if entry.rightColor then
		row.right:SetTextColor(unpack(entry.rightColor))
	else
		row.right:SetTextColor(0.8, 0.8, 0.8)
	end
	row.right:ClearAllPoints()
	row.right:SetPoint("RIGHT", -6, 0)
	local rightW = entry.right and (row.right:GetStringWidth() + 10) or 0

	row.text:SetFontObject(kind == "header" and "GameFontNormal" or (entry.font or "GameFontHighlight"))
	Skin:Font(row.text)
	row.text:SetWordWrap(kind == "text")
	row.text:SetText(entry.text or "")
	if entry.textColor then
		row.text:SetTextColor(unpack(entry.textColor))
	elseif kind == "header" then
		row.text:SetTextColor(r, g, b)
	elseif not entry.font then
		row.text:SetTextColor(1, 1, 1)
	end
	row.text:ClearAllPoints()
	row.sub:ClearAllPoints()
	if kind == "text" then
		row.text:SetPoint("TOPLEFT", x, -3)
		row.text:SetPoint("BOTTOMRIGHT", -6 - rightW, 3)
		row.sub:Hide()
	elseif entry.sub then
		row.text:SetPoint("BOTTOMLEFT", row, "LEFT", x, 1)
		row.text:SetPoint("BOTTOMRIGHT", row, "RIGHT", -6 - rightW, 1)
		row.sub:SetPoint("TOPLEFT", row, "LEFT", x, -1)
		row.sub:SetPoint("TOPRIGHT", row, "RIGHT", -6 - rightW, -1)
		row.sub:SetText(entry.sub)
		row.sub:Show()
	else
		row.text:SetPoint("LEFT", x, 0)
		row.text:SetPoint("RIGHT", -6 - rightW, 0)
		row.sub:Hide()
	end
	row:EnableMouse(kind ~= "space")
end

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------

local List = {}
List.__index = List

local measure

-- The height a "text" entry needs at this width.
local function TextHeight(text, width, font)
	if not measure then
		measure = UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		measure:Hide()
	end
	measure:SetFontObject(font or "GameFontHighlight")
	Skin:Font(measure)
	measure:SetWidth(math.max(40, width))
	measure:SetWordWrap(true)
	measure:SetText(text or "")
	return math.ceil(measure:GetStringHeight()) + 8
end

-- The list's scroll bar: a slim track right of the list (BAR_W wide, BAR_GAP from it; give the list
-- that much room) with a thumb to drag; a click on the track pages, the wheel scrolls three rows.
local BAR_W, BAR_GAP = 8, 4
local WHEEL = 3 * ROW_H
Widgets.BAR_ROOM = BAR_W + BAR_GAP + 2

local function Cursor(frame)
	local _, y = GetCursorPosition()
	return y / frame:GetEffectiveScale()
end

local function StopDrag(thumb)
	thumb.dragFrom = nil
	thumb:SetScript("OnUpdate", nil)
end

local function CreateBar(list)
	local scroll = list.scroll
	-- (a child of the scroll frame, as the game's own scroll bars are: it shows and hides with the list)
	local bar = CreateFrame("Button", nil, scroll)
	bar:SetWidth(BAR_W)
	bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", BAR_GAP, 0)
	bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", BAR_GAP, 0)
	bar:SetFrameLevel(scroll:GetFrameLevel() + 2)
	bar:RegisterForClicks("LeftButtonUp")
	bar.track = bar:CreateTexture(nil, "BACKGROUND")
	bar.track:SetAllPoints()
	bar.track:SetTexture(WHITE)
	local thumb = CreateFrame("Button", nil, bar)
	thumb:SetPoint("TOPLEFT")
	thumb:SetPoint("TOPRIGHT")
	thumb:SetHeight(24)
	thumb.tex = thumb:CreateTexture(nil, "ARTWORK")
	thumb.tex:SetTexture(WHITE)
	thumb.lit = thumb:CreateTexture(nil, "HIGHLIGHT")
	thumb.lit:SetTexture(WHITE)
	bar.thumb = thumb
	-- (dragging: the scroll moves as far through its range as the thumb through the track's free part)
	thumb:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then
			return
		end
		self.dragFrom = Cursor(self)
		self.dragValue = scroll:GetVerticalScroll() or 0
		self:SetScript("OnUpdate", function(t)
			local free = bar:GetHeight() - t:GetHeight()
			if not t.dragFrom or free <= 0 then
				return
			end
			list:SetScroll(t.dragValue + (t.dragFrom - Cursor(t)) / free * list:Range())
		end)
	end)
	thumb:SetScript("OnMouseUp", StopDrag)
	thumb:SetScript("OnHide", StopDrag)
	-- (a click on the track: a page towards it)
	bar:SetScript("OnClick", function(self)
		local y = Cursor(self)
		local page = math.max(ROW_H, scroll:GetHeight() - ROW_H)
		if y > (thumb:GetTop() or 0) then
			list:ScrollBy(-page)
		elseif y < (thumb:GetBottom() or 0) then
			list:ScrollBy(page)
		end
	end)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		list:ScrollBy(-delta * WHEEL)
	end)
	Skin:Apply("ScrollBar", bar)
	return bar
end

function Widgets.List(parent)
	local list = setmetatable({ entries = {}, rows = {}, pool = {} }, List)
	local scroll = CreateFrame("ScrollFrame", nil, parent)
	list.scroll = scroll
	list.child = CreateFrame("Frame", nil, scroll)
	list.child:SetSize(1, 1)
	scroll:SetScrollChild(list.child)
	scroll:SetScript("OnVerticalScroll", function()
		list:Layout()
		list:UpdateBar()
	end)
	scroll:SetScript("OnSizeChanged", function(_, width)
		list.child:SetWidth(math.max(1, width or scroll:GetWidth()))
		if list.measuredWidth ~= math.floor(width or 0) then
			list:SetEntries(list.entries, true)
		else
			-- (only taller or shorter: the scroll kept within the new range)
			list:Clamp()
			list:Layout()
			list:UpdateBar()
		end
	end)
	-- (the game's own figure caught up with the list's: the scroll kept within it, as its template does)
	scroll:SetScript("OnScrollRangeChanged", function()
		list:Clamp()
		list:UpdateBar()
	end)
	scroll:SetScript("OnHide", function()
		StopDrag(list.bar.thumb)
	end)
	list.bar = CreateBar(list)
	return list
end

function List:SetPoint(...)
	self.scroll:SetPoint(...)
end

-- How far the list scrolls: its entries' height past what's in sight (the game's own figure is
-- a frame late for a list just filled).
function List:Range()
	return math.max(0, self.child:GetHeight() - (self.scroll:GetHeight() or 0))
end

-- The scroll back within the range, where the list grew shorter or its window taller.
function List:Clamp()
	local range = self:Range()
	if (self.scroll:GetVerticalScroll() or 0) > range then
		self.scroll:SetVerticalScroll(range)
	end
end

function List:SetScroll(value)
	self.scrollTarget = nil
	self.scroll:SetVerticalScroll(math.max(0, math.min(self:Range(), value or 0)))
	self:Layout()
	self:UpdateBar()
end

function List:ScrollBy(delta)
	self:SetScroll((self.scroll:GetVerticalScroll() or 0) + delta)
end

-- The thumb's size and place for the scroll now; no bar when everything is in sight.
function List:UpdateBar()
	local bar = self.bar
	local total, visible = self.child:GetHeight(), self.scroll:GetHeight() or 0
	local range = math.max(0, total - visible)
	if range < 1 or visible <= 0 then
		bar:Hide()
		return
	end
	bar:Show()
	local trackH = bar:GetHeight()
	if not trackH or trackH <= 0 then
		trackH = visible
	end
	local thumbH = math.max(20, math.floor(trackH * visible / total))
	local at = math.min(1, (self.scroll:GetVerticalScroll() or 0) / range)
	local offset = math.floor((trackH - thumbH) * at + 0.5)
	local thumb = bar.thumb
	thumb:SetHeight(thumbH)
	thumb:ClearAllPoints()
	thumb:SetPoint("TOPLEFT", 0, -offset)
	thumb:SetPoint("TOPRIGHT", 0, -offset)
end

function List:SetShown(shown)
	self.scroll:SetShown(shown)
end

-- New entries; the list keeps its scroll with keep (a refresh of the same view).
function List:SetEntries(entries, keep)
	self.entries = entries or {}
	if not keep then
		self.scrollTarget = nil
	end
	local width = self.scroll:GetWidth() or 0
	self.measuredWidth = math.floor(width)
	local y = 0
	for _, entry in ipairs(self.entries) do
		local kind = entry.kind or "row"
		local height = entry.height
		if not height then
			if kind == "header" then
				height = HEADER_H
			elseif kind == "space" then
				height = SPACE_H
			elseif kind == "text" then
				height = TextHeight(entry.text, width - 12 - (entry.indent or 0) * INDENT, entry.font)
			else
				height = entry.sub and SUB_H or ROW_H
			end
		end
		entry._y, entry._h = y, height
		y = y + height
	end
	self.child:SetHeight(math.max(1, y))
	self.child:SetWidth(math.max(1, width))
	if not keep then
		self.scroll:SetVerticalScroll(0)
	else
		local range = math.max(0, y - (self.scroll:GetHeight() or 0))
		if self.scroll:GetVerticalScroll() > range then
			self.scroll:SetVerticalScroll(range)
		end
	end
	self:Layout()
	self:UpdateBar()
end

function List:Layout()
	for _, row in ipairs(self.rows) do
		row:Hide()
		row.entry = nil
		table.insert(self.pool, row)
	end
	wipe(self.rows)
	local entries = self.entries
	if #entries == 0 then
		return
	end
	local top = self.scroll:GetVerticalScroll() or 0
	local bottom = top + (self.scroll:GetHeight() or 0)
	-- (the first entry in sight: a binary search over their tops)
	local lo, hi = 1, #entries
	while lo < hi do
		local mid = math.floor((lo + hi) / 2)
		local e = entries[mid]
		if e._y + e._h <= top then
			lo = mid + 1
		else
			hi = mid
		end
	end
	local width = self.child:GetWidth()
	for i = lo, #entries do
		local entry = entries[i]
		if entry._y > bottom then
			break
		end
		local row = table.remove(self.pool) or CreateRow(self)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", self.child, "TOPLEFT", 0, -entry._y)
		row:SetSize(width, entry._h)
		SetRow(row, entry, width)
		row:Show()
		table.insert(self.rows, row)
	end
end

-- Scrolls so the entry for which match(entry) is true is at the top. Again a frame later: the game
-- clamps the scroll to the range it had, and it only learns a list just made taller next frame.
function List:ScrollTo(match)
	for _, entry in ipairs(self.entries) do
		if match(entry) then
			local function Scroll()
				local range = math.max(0, self.child:GetHeight() - self.scroll:GetHeight())
				self.scroll:SetVerticalScroll(math.min(entry._y, range))
				self:Layout()
				self:UpdateBar()
			end
			Scroll()
			self.scrollTarget = entry
			C_Timer.After(0, function()
				if self.scrollTarget == entry then
					self.scrollTarget = nil
					Scroll()
				end
			end)
			return true
		end
	end
	return false
end

-- Draws the rows in sight again (their entries changed in place).
function List:Redraw()
	self:Layout()
end

------------------------------------------------------------------------
-- Tabs, buttons, search
------------------------------------------------------------------------

-- A row of tabs: defs = { { key, label }, ... }; onSelect(key). Returns the tabs; tabs.Select(key).
function Widgets.Tabs(parent, defs, onSelect)
	local tabs = {}
	local previous
	for i, def in ipairs(defs) do
		local ok, tab = pcall(CreateFrame, "Button", nil, parent, "MinimalTabTemplate")
		if ok and tab and tab.Text then
			tab.Text:SetText(def[2])
			tab:SetWidth(math.max(64, tab.Text:GetStringWidth() + 26))
		else
			tab = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
			tab:SetText(def[2])
			tab:SetSize(math.max(80, (tab:GetFontString() and tab:GetFontString():GetStringWidth() or 60) + 20), 22)
		end
		Skin:Apply("Tab", tab)
		tab.key = def[1]
		if previous then
			tab:SetPoint("LEFT", previous, "RIGHT", 2, 0)
		end
		tab:SetScript("OnClick", function(self)
			if PlaySound and SOUNDKIT then
				PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
			end
			onSelect(self.key)
		end)
		tabs[i] = tab
		previous = tab
	end
	function tabs.Select(key)
		for _, tab in ipairs(tabs) do
			local selected = tab.key == key
			if tab.SetSelected then
				tab:SetSelected(selected)
			elseif selected then
				tab:LockHighlight()
			else
				tab:UnlockHighlight()
			end
			Skin:SelectTab(tab, selected)
		end
	end
	return tabs
end

function Widgets.Button(parent, text, width, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width or 100, 22)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	Skin:Apply("Button", button)
	return button
end

-- A search box; onChange(text) as the player types (text trimmed, lower case).
function Widgets.Search(parent, width, hint, onChange)
	local box = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
	box:SetSize(width, 20)
	box:SetAutoFocus(false)
	if box.Instructions and hint then
		box.Instructions:SetText(hint)
	end
	box:HookScript("OnTextChanged", function(self)
		onChange(strtrim(self:GetText() or ""):lower())
	end)
	box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
	end)
	Skin:Apply("EditBox", box)
	return box
end

function Widgets.Check(parent, label, get, set)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	local text = check.Text or check.text
	if not text then
		text = check:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		text:SetPoint("LEFT", check, "RIGHT", 2, 0)
	end
	text:SetText(label)
	Skin:Font(text)
	check.label = text
	check:SetScript("OnShow", function(self)
		self:SetChecked(get() and true or false)
	end)
	check:SetScript("OnClick", function(self)
		set(self:GetChecked() and true or false)
	end)
	Skin:Apply("Check", check)
	return check
end

-- Whether text (already lower case) is found in any of the names.
function Widgets.Matches(filter, ...)
	if not filter or filter == "" then
		return true
	end
	for i = 1, select("#", ...) do
		local name = select(i, ...)
		if name and tostring(name):lower():find(filter, 1, true) then
			return true
		end
	end
	return false
end
