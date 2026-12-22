-- The building blocks of the views: a list that draws only the rows in sight (loot tables and
-- recipe lists run to hundreds of rows), tabs, buttons and a search box, all of them the game's
-- own templates (Skin.lua hands them to EllesmereUI when it's there).
--
-- A list shows entries: tables with
--   kind      "header" (a section's title, folds), "row" (the default), "text" (wrapping lines),
--             "space" (a gap)
--   text, sub the line and a smaller second line under it; sub2: a third (a taller row);
--             right: text on the right; tag: a short gold word beside it, on the name's line
--             (the slot an item is worn in, or its category)
--   icon      a texture (file ID or path); quality: its border in the item quality's colour
--   portrait  a creature's look (a CreatureDisplayInfo ID): its portrait in the icon's place (the
--             icon shows where the game can't draw it)
--   second    a small icon at the right end, a button of its own: { icon, quality,
--             onEnter(entry, button), onClick(entry, mouseButton, button) } (a recipe's item)
--   cell      side by side with the cells next to it, as many columns as the list's width
--             holds (CELL_W each, three at most): the loot tables' grid
--   col, cols a cell's own column of cols (armour of each kind down its own: leather in the first,
--             mail in the second), when the width holds cols; the cells of a run between headers
--             without one flow under them
--   status    a small texture before the icon (a quest's state); indent: steps to the right
--   buttons   small buttons at the right end, the first the rightmost: { { icon, atlas (instead of the
--             icon, where the game has it), lit, onEnter(entry, button), onClick(entry, button) }, ... }
--   rail      the line of a chain's steps through a row that is no step
--   step      a step's number in a box on a line down the left, through the rows of a chain; railTop,
--             railEnd: the line starts or ends at this row; stepState: "done" (green), "next" (the
--             accent), "gap" (no box: steps left out), else grey
--   folded    a header's fold state (nil: it doesn't fold); selected: drawn as chosen (lit from
--             its left edge; a light sweeps across it when it's newly chosen: selectKey, else its
--             boss, key or text, tells it from the one chosen before)
--   onClick(entry, mouseButton), onEnter(entry, row), height
--   wrap      a row's name in two lines where one doesn't hold it (the row as tall as it needs);
--             wrapRoom: the width its right text takes
-- and anything else the view keeps on it.

local _, ns = ...
local Skin = ns.Skin

local Widgets = {}
ns.Widgets = Widgets

local ROW_H, SUB_H, HEADER_H, SPACE_H, CELL_H = 22, 32, 24, 8, 46
local CELL_W, MAX_COLUMNS, CELL_GAP = 250, 3, 3
local INDENT = 14
local STEP_W, STEP_H = 20, 16 -- (a step's box)
local TAG_W = 90 -- (a tag longer than this ends in "...")
local WHITE = "Interface\\Buttons\\WHITE8X8"
local GLOW_W, SHINE_W = 28, 56 -- (the chosen row's glow off its left edge; the light that sweeps it)

-- The portraits asked for: texture -> { look, still }. The game draws one only once it has the
-- creature's model, and WoW Forever's client fetches many of those from the server when they're first
-- asked for: a portrait asked for once, before its model came, would stay empty. So each is asked for
-- again a few times, while it shows.
local asked = setmetatable({}, { __mode = "k" })
local AGAIN = { 1, 3, 7, 15 } -- (seconds after it was first asked for)
local batch

local function AskAgain(list)
	for texture, want in pairs(list) do
		if asked[texture] == want and texture:IsVisible() and (not want.still or want.still()) then
			local before = texture:GetTexture()
			pcall(SetPortraitTextureFromCreatureDisplayID, texture, want.look)
			if texture:GetTexture() ~= before then
				-- (it stood over an icon, cropped: as below)
				pcall(texture.SetTexCoord, texture, 0, 1, 0, 1)
			end
		end
	end
end

local function Ask(texture, look, still)
	local want = { look = look, still = still }
	asked[texture] = want
	if not (C_Timer and C_Timer.After) then
		return
	end
	if not batch then
		-- (those asked for in one frame go together)
		local list = {}
		batch = list
		C_Timer.After(0, function()
			batch = nil
		end)
		for _, seconds in ipairs(AGAIN) do
			C_Timer.After(seconds, function()
				AskAgain(list)
			end)
		end
	end
	batch[texture] = want
end

-- A creature's portrait on texture, from its look (a CreatureDisplayInfo ID); false where the game
-- can't draw it (no look, or the client lacks the call) or hasn't yet: what the caller puts on the
-- texture instead gives way to the portrait once the game can draw it (still(): whether the texture
-- is that creature's yet, for one that isn't ours).
function Widgets.Portrait(texture, look, still)
	asked[texture] = nil
	if not look or type(SetPortraitTextureFromCreatureDisplayID) ~= "function" then
		return false
	end
	Ask(texture, look, still)
	texture:SetTexture(nil)
	-- (an item icon's crop undone; a masked texture, like a pin's round one, refuses tex coords
	-- with an error and has none to undo)
	pcall(texture.SetTexCoord, texture, 0, 1, 0, 1)
	local ok = pcall(SetPortraitTextureFromCreatureDisplayID, texture, look)
	local drawn = ok and texture:GetTexture()
	return drawn ~= nil and drawn ~= 0 and drawn ~= ""
end
Widgets.SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"

-- A boss's round portrait on a map's pin, a skull under it: seen where the game has no portrait of it,
-- or hasn't drawn it yet.
function Widgets.PinPortrait(pin, look)
	if not pin.skull then
		pin.skull = pin:CreateTexture(nil, "BORDER")
		pin.skull:SetAllPoints()
		pin.skull:SetTexture(Widgets.SKULL)
		pin.portrait = pin:CreateTexture(nil, "ARTWORK")
		pin.portrait:SetAllPoints()
		Widgets.Round(pin.portrait)
	end
	if not Widgets.Portrait(pin.portrait, look) then
		pin.portrait:SetTexture(nil)
	end
end

local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Makes a texture round: a mask texture of its own over it, the game's round portrait mask (as
-- EllesmereUI and OpenMap do; the texture's own SetMask leaves it square in WoW Forever's client).
function Widgets.Round(texture)
	local parent = texture:GetParent()
	if parent and parent.CreateMaskTexture and texture.AddMaskTexture then
		local mask = parent:CreateMaskTexture()
		mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(texture)
		texture:AddMaskTexture(mask)
		return true
	end
	return texture.SetMask and pcall(texture.SetMask, texture, ROUND_MASK) or false
end

------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------

-- A horizontal fade of r, g, b on a white texture: alpha a1 at its left edge, a2 at its right
-- (SetGradient takes colours in today's clients, SetGradientAlpha the numbers in older ones).
local function Fade(texture, r, g, b, a1, a2)
	if CreateColor and texture.SetGradient
		and pcall(texture.SetGradient, texture, "HORIZONTAL", CreateColor(r, g, b, a1), CreateColor(r, g, b, a2))
	then
		return
	end
	if not (texture.SetGradientAlpha and pcall(texture.SetGradientAlpha, texture, "HORIZONTAL", r, g, b, a1, r, g, b, a2)) then
		texture:SetVertexColor(r, g, b, (a1 + a2) / 2)
	end
end

-- An animation group on region that fades it in.
local function FadeIn(region, duration)
	local group = region:CreateAnimationGroup()
	local alpha = group:CreateAnimation("Alpha")
	alpha:SetFromAlpha(0)
	alpha:SetToAlpha(1)
	alpha:SetDuration(duration)
	alpha:SetSmoothing("OUT")
	return group
end

-- The chosen row's look: a fill and a glow from its left edge that fade out to the right, a bright
-- bar on that edge and hairlines above and below it; and the light that sweeps across it, two halves
-- of a soft band (the list's scroll frame clips it to the row's width).
local function CreateSelection(row)
	local function Tex(layer, sub, blend)
		local t = row:CreateTexture(nil, layer, nil, sub)
		t:SetTexture(WHITE)
		if blend then
			t:SetBlendMode(blend)
		end
		t:Hide()
		return t
	end
	local sel = {}
	sel.fill = Tex("BACKGROUND", 1)
	sel.fill:SetAllPoints()
	sel.glow = Tex("BACKGROUND", 2, "ADD")
	sel.glow:SetPoint("TOPLEFT")
	sel.glow:SetPoint("BOTTOMLEFT")
	sel.glow:SetWidth(GLOW_W)
	sel.top = Tex("BORDER", 0)
	sel.top:SetPoint("TOPLEFT")
	sel.top:SetPoint("TOPRIGHT")
	sel.top:SetHeight(1)
	sel.bottom = Tex("BORDER", 0)
	sel.bottom:SetPoint("BOTTOMLEFT")
	sel.bottom:SetPoint("BOTTOMRIGHT")
	sel.bottom:SetHeight(1)
	sel.bar = Tex("BORDER", 1)
	sel.bar:SetPoint("TOPLEFT")
	sel.bar:SetPoint("BOTTOMLEFT")
	sel.bar:SetWidth(3)
	sel.shineR = Tex("BORDER", 2, "ADD")
	sel.shineR:SetPoint("TOPRIGHT", row, "TOPLEFT")
	sel.shineR:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT")
	sel.shineR:SetWidth(SHINE_W / 2)
	sel.shineL = Tex("BORDER", 2, "ADD")
	sel.shineL:SetPoint("TOPRIGHT", sel.shineR, "TOPLEFT")
	sel.shineL:SetPoint("BOTTOMRIGHT", sel.shineR, "BOTTOMLEFT")
	sel.shineL:SetWidth(SHINE_W / 2)
	sel.parts = { sel.fill, sel.glow, sel.top, sel.bottom, sel.bar }
	-- (newly chosen: it all fades in, the bar first, and the light sweeps across once)
	sel.fades = {}
	for i, t in ipairs(sel.parts) do
		sel.fades[i] = FadeIn(t, t == sel.bar and 0.15 or 0.35)
	end
	sel.sweeps = {}
	for i, t in ipairs({ sel.shineL, sel.shineR }) do
		local group = t:CreateAnimationGroup()
		local move = group:CreateAnimation("Translation")
		move:SetDuration(0.6)
		move:SetStartDelay(0.08)
		move:SetSmoothing("IN_OUT")
		group.move = move
		group:SetScript("OnFinished", function()
			t:Hide()
		end)
		group:SetScript("OnStop", function()
			t:Hide()
		end)
		sel.sweeps[i] = group
	end
	return sel
end

-- Draws the chosen look on a row (or takes it off); r, g, b the accent.
local function ShowSelection(row, selected, r, g, b)
	local sel = row.sel
	for _, group in ipairs(sel.sweeps) do
		group:Stop()
	end
	for _, group in ipairs(sel.fades) do
		group:Stop()
	end
	sel.shineL:Hide()
	sel.shineR:Hide()
	for _, t in ipairs(sel.parts) do
		t:SetShown(selected)
	end
	if not selected then
		return
	end
	Fade(sel.fill, r, g, b, 0.32, 0.03)
	Fade(sel.glow, r, g, b, 0.45, 0)
	Fade(sel.top, r, g, b, 0.85, 0)
	Fade(sel.bottom, r, g, b, 0.85, 0)
	sel.bar:SetVertexColor(r, g, b, 1)
	-- (the light: the accent near white)
	local lr, lg, lb = 0.55 + r * 0.45, 0.55 + g * 0.45, 0.55 + b * 0.45
	Fade(sel.shineL, lr, lg, lb, 0, 0.4)
	Fade(sel.shineR, lr, lg, lb, 0.4, 0)
end

-- A newly chosen row's entrance (once it shows: a hidden frame plays no animation).
local function PlaySelection(row, width)
	local sel = row.sel
	for _, group in ipairs(sel.fades) do
		group:Play()
	end
	for i, t in ipairs({ sel.shineL, sel.shineR }) do
		sel.sweeps[i].move:SetOffset(width + SHINE_W, 0)
		t:Show()
		sel.sweeps[i]:Play()
	end
end

-- What tells a chosen entry from the one chosen before (a refresh makes new entry tables).
local function SelectKey(entry)
	return entry.selectKey or entry.boss or entry.key or entry.text
end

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

-- (the small icon at a row's right end: its entry's second)
local function SecondEnter(button)
	local entry = button:GetParent().entry
	if entry and entry.second and entry.second.onEnter then
		entry.second.onEnter(entry, button)
	end
end

local function SecondLeave()
	GameTooltip:Hide()
	if ResetCursor then
		ResetCursor()
	end
end

local function SecondClick(button, mouse)
	local entry = button:GetParent().entry
	if entry and entry.second and entry.second.onClick then
		entry.second.onClick(entry, mouse, button)
	end
end

local function CreateSecond(row)
	local second = CreateFrame("Button", nil, row)
	second:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	second.edge = second:CreateTexture(nil, "ARTWORK", nil, 1)
	second.edge:SetTexture(WHITE)
	second.edge:SetPoint("TOPLEFT", -1, 1)
	second.edge:SetPoint("BOTTOMRIGHT", 1, -1)
	second.icon = second:CreateTexture(nil, "ARTWORK", nil, 2)
	second.icon:SetAllPoints()
	second.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	local hl = second:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.25)
	second:SetScript("OnEnter", SecondEnter)
	second:SetScript("OnLeave", SecondLeave)
	second:SetScript("OnClick", SecondClick)
	second:Hide()
	return second
end

-- (the small buttons at a row's right end: its entry's buttons)
local BUTTON_W = 24

local function RowButtonEnter(button)
	button.edge:SetVertexColor(Skin:Accent())
	local entry = button:GetParent().entry
	if entry and button.def and button.def.onEnter then
		button.def.onEnter(entry, button)
	end
end

local function RowButtonLeave(button)
	button.Paint()
	GameTooltip:Hide()
end

local function RowButtonClick(button)
	local entry = button:GetParent().entry
	if entry and button.def and button.def.onClick then
		GameTooltip:Hide()
		button.def.onClick(entry, button)
	end
end

local function CreateRowButton(row)
	local button = CreateFrame("Button", nil, row)
	button:SetSize(20, 20)
	button:RegisterForClicks("LeftButtonUp")
	button.edge = button:CreateTexture(nil, "ARTWORK", nil, 1)
	button.edge:SetTexture(WHITE)
	button.edge:SetAllPoints()
	button.fill = button:CreateTexture(nil, "ARTWORK", nil, 2)
	button.fill:SetTexture(WHITE)
	button.fill:SetPoint("TOPLEFT", 1, -1)
	button.fill:SetPoint("BOTTOMRIGHT", -1, 1)
	button.fill:SetVertexColor(0.05, 0.06, 0.08, 1)
	button.icon = button:CreateTexture(nil, "ARTWORK", nil, 3)
	button.icon:SetPoint("TOPLEFT", 3, -3)
	button.icon:SetPoint("BOTTOMRIGHT", -3, 3)
	-- (lit: what it opens is open)
	function button.Paint()
		if button.def and button.def.lit then
			button.edge:SetVertexColor(Skin:Accent())
		else
			button.edge:SetVertexColor(1, 1, 1, 0.25)
		end
	end
	button:SetScript("OnEnter", RowButtonEnter)
	button:SetScript("OnLeave", RowButtonLeave)
	button:SetScript("OnClick", RowButtonClick)
	return button
end

-- Draws an entry's buttons, the first pad from the row's right end; returns the room they take.
local function SetRowButtons(row, entry, pad)
	local defs = entry.buttons or {}
	for i, def in ipairs(defs) do
		local button = row.buttons[i]
		if not button then
			button = CreateRowButton(row)
			row.buttons[i] = button
		end
		button.def = def
		button:ClearAllPoints()
		button:SetPoint("RIGHT", -4 - pad - (i - 1) * BUTTON_W, 0)
		local info = def.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(def.atlas)
		if info then
			button.icon:SetAtlas(def.atlas)
		else
			button.icon:SetTexture(def.icon)
			button.icon:SetTexCoord(0, 1, 0, 1)
		end
		button.Paint()
		button:Show()
	end
	for i = #defs + 1, #row.buttons do
		row.buttons[i].def = nil
		row.buttons[i]:Hide()
	end
	return #defs * BUTTON_W
end

local function CreateRow(list)
	local row = CreateFrame("Button", nil, list.child)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.band = row:CreateTexture(nil, "BACKGROUND")
	row.band:SetAllPoints()
	row.band:SetTexture(WHITE)
	row.sel = CreateSelection(row)
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.08)
	row.fold = row:CreateTexture(nil, "ARTWORK")
	row.fold:SetSize(14, 14)
	-- (a chain's step: the line, the box's edge and fill over it, the number)
	row.rail = row:CreateTexture(nil, "ARTWORK", nil, 0)
	row.rail:SetTexture(WHITE)
	row.rail:SetVertexColor(1, 1, 1, 0.25)
	row.rail:SetWidth(1)
	row.stepEdge = row:CreateTexture(nil, "ARTWORK", nil, 1)
	row.stepEdge:SetTexture(WHITE)
	row.stepEdge:SetSize(STEP_W, STEP_H)
	row.stepFill = row:CreateTexture(nil, "ARTWORK", nil, 2)
	row.stepFill:SetTexture(WHITE)
	row.stepFill:SetPoint("TOPLEFT", row.stepEdge, 1, -1)
	row.stepFill:SetPoint("BOTTOMRIGHT", row.stepEdge, -1, 1)
	row.stepFill:SetVertexColor(0.05, 0.06, 0.08, 1)
	row.step = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.step:SetPoint("CENTER", row.stepEdge)
	Skin:Font(row.step)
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
	row.sub2 = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.sub2:SetJustifyH("LEFT")
	row.sub2:SetWordWrap(false)
	row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.right:SetJustifyH("RIGHT")
	row.right:SetWordWrap(false)
	row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	row.tag:SetJustifyH("RIGHT")
	row.tag:SetWordWrap(false)
	row.second = CreateSecond(row)
	row.buttons = {}
	local star = CreateFrame("Button", nil, row)
	row.star = star
	star:SetSize(22, 22)
	star:SetPoint("RIGHT", -2, 0)
	star:SetNormalTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
	star:SetScript("OnEnter", function()
		star:SetAlpha(1)
		GameTooltip:SetOwner(star, "ANCHOR_RIGHT")
		GameTooltip:AddLine(ns.DanpielUI.Text("Toggle favorite", "В избранное / убрать", "Favorit setzen / entfernen", "Ajouter / retirer des favoris"))
		GameTooltip:Show()
	end)
	star:SetScript("OnLeave", function()
		GameTooltip:Hide()
		star:SetAlpha(row.entry and ns.db.favorites[row.entry.item] and 1 or .32)
	end)
	star:SetScript("OnClick", function()
		if row.entry and row.entry.item then ns.Browser:ToggleFavorite(row.entry.item) end
	end)
	row.list = list
	Skin:Font(row.text)
	Skin:Font(row.sub)
	Skin:Font(row.sub2)
	Skin:Font(row.right)
	Skin:Font(row.tag)
	row:SetScript("OnEnter", OnEnter)
	row:SetScript("OnLeave", OnLeave)
	row:SetScript("OnClick", OnClick)
	return row
end

-- A chain's step on a row whose content starts at x: its number and the line through it; returns
-- where the rest of the row starts.
local function SetStep(row, entry, x, r, g, b)
	local shown = entry.step ~= nil
	local gap = entry.stepState == "gap"
	row.rail:SetShown(shown or entry.rail or false)
	row.step:SetShown(shown)
	row.stepEdge:SetShown(shown and not gap)
	row.stepFill:SetShown(shown)
	if not (shown or entry.rail) then
		return x
	end
	row.stepEdge:ClearAllPoints()
	row.stepEdge:SetPoint("LEFT", x, 0)
	local middle = x + STEP_W / 2
	row.rail:ClearAllPoints()
	row.rail:SetPoint("TOP", row, entry.railTop and "LEFT" or "TOPLEFT", middle, 0)
	row.rail:SetPoint("BOTTOM", row, entry.railEnd and "LEFT" or "BOTTOMLEFT", middle, 0)
	if not shown then
		return x + STEP_W + 6
	end
	row.step:SetText(entry.step)
	if entry.stepState == "done" then
		r, g, b = 0.35, 0.75, 0.35
	elseif entry.stepState ~= "next" then
		r, g, b = 0.55, 0.55, 0.55
	end
	row.stepEdge:SetVertexColor(r, g, b, 1)
	row.step:SetTextColor(r, g, b)
	return x + STEP_W + 6
end

local function SetRow(row, entry, width)
	row.entry = entry
	row.star:SetShown(entry.favorite and true or false)
	if entry.favorite then row.star:SetAlpha(ns.db.favorites[entry.item] and 1 or .32) end
	local kind = entry.kind or "row"
	local x = 4 + (entry.indent or 0) * INDENT
	local r, g, b = Skin:Accent()

	row.band:SetShown(kind == "header" or (entry.band or entry.cell) and true or false)
	if kind == "header" then
		row.band:SetVertexColor(r, g, b, 0.14)
	elseif entry.band or entry.cell then
		row.band:SetVertexColor(1, 1, 1, 0.04)
	end
	ShowSelection(row, entry.selected and true or false, r, g, b)
	local fresh = row.list.fresh
	if entry.selected and fresh and fresh[SelectKey(entry)] then
		fresh[SelectKey(entry)] = nil
		row.entrance = width
	else
		row.entrance = nil
	end

	if entry.folded ~= nil then
		row.fold:SetTexture(entry.folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
		row.fold:ClearAllPoints()
		row.fold:SetPoint("LEFT", x, 0)
		row.fold:Show()
		x = x + 18
	else
		row.fold:Hide()
	end

	x = SetStep(row, entry, x, r, g, b)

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
	local tall = entry.sub2 and kind ~= "text"
	if entry.icon then
		local size = tall and 32 or entry.sub and 24 or math.min(18, height - 4)
		if not Widgets.Portrait(row.icon, entry.portrait) then
			row.icon:SetTexture(entry.icon)
			row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		end
		row.icon:SetDesaturated(entry.iconGrey and true or false)
		row.icon:SetSize(size, size)
		row.icon:ClearAllPoints()
		row.icon:SetPoint("LEFT", x + 1, 0)
		row.icon:Show()
		if entry.quality and entry.quality >= 2 then
			local qr, qg, qb = ns.QualityColor(entry.quality)
			row.edge:SetVertexColor(qr, qg, qb, 0.9)
		elseif entry.selected then
			-- (the chosen boss's portrait framed in the accent)
			row.edge:SetVertexColor(r, g, b, 1)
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

	-- the small icon at the right end: in a tall row under the right text, else beside it
	local second = entry.second
	local pad = entry.favorite and 24 or 0
	pad = pad + SetRowButtons(row, entry, pad)
	local secondW = pad
	if second then
		local size = tall and 22 or math.max(12, math.min(22, height - 8))
		local button = row.second
		button:SetSize(size, size)
		button:ClearAllPoints()
		if tall then
			button:SetPoint("BOTTOMRIGHT", -6 - pad, 5)
		else
			button:SetPoint("RIGHT", -6 - pad, 0)
		end
		button.icon:SetTexture(second.icon or 134400)
		if second.quality and second.quality >= 2 then
			local qr, qg, qb = ns.QualityColor(second.quality)
			button.edge:SetVertexColor(qr, qg, qb, 0.9)
		else
			button.edge:SetVertexColor(0, 0, 0, 0.9)
		end
		button:Show()
		secondW = size + 8 + pad
	else
		row.second:Hide()
	end

	row.right:SetText(entry.right or "")
	if entry.rightColor then
		row.right:SetTextColor(unpack(entry.rightColor))
	else
		row.right:SetTextColor(0.8, 0.8, 0.8)
	end
	row.right:ClearAllPoints()
	local rightW = entry.right and (row.right:GetStringWidth() + 10) or 0
	if tall then
		row.right:SetPoint("TOPRIGHT", -6 - pad, -6)
		rightW = rightW + pad
	else
		row.right:SetPoint("RIGHT", -6 - secondW, 0)
		rightW = rightW + secondW
	end

	-- the tag: left of the right text, on the name's line, which gives up its room
	row.tag:ClearAllPoints()
	local tagW = 0
	if entry.tag and entry.tag ~= "" and kind ~= "text" and kind ~= "header" then
		row.tag:SetWidth(TAG_W)
		row.tag:SetText(entry.tag)
		if Skin:Flat() then row.tag:SetTextColor(1, 1, 1, .6) else row.tag:SetTextColor(1, .82, 0) end
		local w = math.min(math.ceil(row.tag:GetStringWidth()) + 2, TAG_W)
		row.tag:SetWidth(w)
		if tall then
			row.tag:SetPoint("TOPRIGHT", -6 - rightW, -6)
		elseif entry.sub then
			row.tag:SetPoint("BOTTOMRIGHT", row, "RIGHT", -6 - rightW, 1)
		else
			row.tag:SetPoint("RIGHT", -6 - rightW, 0)
		end
		row.tag:Show()
		tagW = w + 8
	else
		row.tag:Hide()
	end

	row.text:SetFontObject(kind == "header" and "GameFontNormal" or (entry.font or "GameFontHighlight"))
	Skin:Font(row.text)
	row.text:SetWordWrap(kind == "text" or entry.wrap and true or false)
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
	row.sub2:ClearAllPoints()
	row.sub2:Hide()
	if kind == "text" then
		row.text:SetPoint("TOPLEFT", x, -3)
		row.text:SetPoint("BOTTOMRIGHT", -6 - rightW, 3)
		row.sub:Hide()
	elseif tall then
		-- (three lines from the top: the name, what it is, and more; the right text beside the name,
		-- the small icon beside the two under it)
		row.text:SetPoint("TOPLEFT", x, -5)
		row.text:SetPoint("TOPRIGHT", -6 - rightW - tagW, -5)
		row.sub:SetPoint("TOPLEFT", x, -19)
		row.sub:SetPoint("TOPRIGHT", -6 - secondW, -19)
		row.sub:SetText(entry.sub or "")
		row.sub:Show()
		row.sub2:SetPoint("TOPLEFT", x, -31)
		row.sub2:SetPoint("TOPRIGHT", -6 - secondW, -31)
		row.sub2:SetText(entry.sub2)
		row.sub2:Show()
	elseif entry.sub then
		row.text:SetPoint("BOTTOMLEFT", row, "LEFT", x, 1)
		row.text:SetPoint("BOTTOMRIGHT", row, "RIGHT", -6 - rightW - tagW, 1)
		row.sub:SetPoint("TOPLEFT", row, "LEFT", x, -1)
		row.sub:SetPoint("TOPRIGHT", row, "RIGHT", -6 - rightW, -1)
		row.sub:SetText(entry.sub)
		row.sub:Show()
	else
		row.text:SetPoint("LEFT", x, 0)
		row.text:SetPoint("RIGHT", -6 - rightW - tagW, 0)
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
		-- Shift pages with one row of overlap. Ctrl jumps to either end.
		if IsControlKeyDown and IsControlKeyDown() then
			list:SetScroll(delta > 0 and 0 or list:Range())
		elseif IsShiftKeyDown() then
			list:ScrollBy(-delta * math.max(ROW_H, scroll:GetHeight() - ROW_H))
		else
			list:ScrollBy(-delta * WHEEL)
		end
	end)
	Skin:Apply("ScrollBar", bar)
	return bar
end

-- Every list made, to lay out again when the settings switch between table and grid.
local lists = setmetatable({}, { __mode = "k" })
ns.On("Layout", function()
	for list in pairs(lists) do
		if list.given then
			-- Keep the first visible item in view when the number of rows changes.
			local top = list.scroll:GetVerticalScroll() or 0
			local anchor, offset
			if top > 0 then
				for _, entry in ipairs(list.entries) do
					if entry._y + entry._h > top then
						anchor, offset = entry, top - entry._y
						break
					end
				end
			end
			list:SetEntries(list.given, true)
			if anchor then list:SetScroll(anchor._y + math.min(offset, anchor._h - 1)) end
		end
	end
end)

function Widgets.List(parent)
	local list = setmetatable({ entries = {}, rows = {}, pool = {} }, List)
	lists[list] = true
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
			list:SetEntries(list.given or list.entries, true)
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

function List:ClearAllPoints()
	self.scroll:ClearAllPoints()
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

-- The cells of each run between headers whose cells have their own columns (col of cols, the width
-- holding cols), in the order they're laid out in: line by line, the first of each column, then
-- the second... (a column that has run out leaves its place empty), then those with none. Each gets
-- _col (its place in its line: a line starts at a place not past the last one's) and _cols; the rest
-- flow as many to a line as the width holds.
local function Arrange(entries, columns)
	for _, entry in ipairs(entries) do
		entry._col, entry._cols = nil, nil
	end
	local out, split = {}, false
	local i = 1
	while i <= #entries do
		local entry = entries[i]
		local j = i
		while j <= #entries and entries[j].cell and (entries[j].kind or "row") == "row" do
			j = j + 1
		end
		if j == i then
			out[#out + 1] = entry
			i = i + 1
		else
			local cols = 0
			for k = i, j - 1 do
				cols = math.max(cols, entries[k].col and entries[k].cols or 0)
			end
			if cols >= 2 and cols <= columns then
				split = true
				local byCol, rest, rows = {}, {}, 0
				for c = 1, cols do
					byCol[c] = {}
				end
				for k = i, j - 1 do
					local cell = entries[k]
					local list = cell.col and byCol[cell.col] or rest
					list[#list + 1] = cell
				end
				for c = 1, cols do
					rows = math.max(rows, #byCol[c])
				end
				-- (a line's columns are among the last one's: the ones that haven't run out)
				for r = 1, rows do
					for c = 1, cols do
						local cell = byCol[c][r]
						if cell then
							cell._col, cell._cols = c, cols
							out[#out + 1] = cell
						end
					end
				end
				for k, cell in ipairs(rest) do
					cell._col, cell._cols = (k - 1) % cols + 1, cols
					out[#out + 1] = cell
				end
			else
				for k = i, j - 1 do
					out[#out + 1] = entries[k]
				end
			end
			i = j
		end
	end
	if not split then
		return entries
	end
	return out
end

-- New entries; the list keeps its scroll with keep (a refresh of the same view).
function List:SetEntries(entries, keep)
	entries = entries or {}
	if not keep then
		self.scrollTarget = nil
	end
	local width = self.scroll:GetWidth() or 0
	self.measuredWidth = math.floor(width)
	-- One preference for every item list. Narrow panels still fit one column.
	local columns = 1
	if ns.db and ns.db.gridLoot then
		columns = math.max(1, math.min(MAX_COLUMNS, math.floor(width / CELL_W)))
	end
	self.given = entries
	self.entries = Arrange(entries, columns)
	-- (the entries chosen now that weren't before: their rows' entrance plays when they're drawn)
	local chosen, fresh = {}, nil
	for _, entry in ipairs(entries) do
		if entry.selected then
			local key = SelectKey(entry)
			chosen[key] = true
			if not (self.chosen and self.chosen[key]) then
				fresh = fresh or {}
				fresh[key] = true
			end
		end
	end
	self.chosen, self.fresh = chosen, fresh
	local y = 0
	local line, lineH, lineCols, lineLast = {}, 0, nil, 0
	local function EndLine()
		for _, cell in ipairs(line) do
			cell._h = lineH
		end
		if #line > 0 then
			y = y + lineH
		end
		wipe(line)
		lineH, lineCols, lineLast = 0, nil, 0
	end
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
				height = entry.sub2 and CELL_H or entry.sub and SUB_H or ROW_H
			end
		end
		-- (a long name in two lines where it doesn't fit in one: wrapRoom, the room its right text takes)
		if entry.wrap and kind == "row" and entry.text then
			local room = width - 12 - (entry.indent or 0) * INDENT - (entry.wrapRoom or 0) - (entry.icon and 26 or 0)
			height = math.max(height, TextHeight(entry.text, room, entry.font) + 2)
		end
		if entry.cell and kind == "row" then
			-- (its place in the line: its own column's, else the next; a line of other columns ends)
			local cols = entry._cols or columns
			local col = entry._col
			if col then
				if lineCols ~= cols or col <= lineLast then
					EndLine()
				end
			elseif lineCols == cols and lineLast < cols then
				col = lineLast + 1
			else
				EndLine()
				col = 1
			end
			local cellW = width / cols
			entry._x = math.floor((col - 1) * cellW)
			entry._w = math.floor(col * cellW) - entry._x - (cols > 1 and CELL_GAP or 0)
			entry._y = y
			line[#line + 1] = entry
			lineH = math.max(lineH, height)
			lineCols, lineLast = cols, col
		else
			EndLine()
			entry._x, entry._w = nil, nil
			entry._y, entry._h = y, height
			y = y + height
		end
	end
	EndLine()
	self.columns = columns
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
		row:SetPoint("TOPLEFT", self.child, "TOPLEFT", entry._x or 0, -entry._y)
		row:SetSize(entry._w or width, entry._h)
		SetRow(row, entry, entry._w or width)
		row:Show()
		if row.entrance then
			PlaySelection(row, row.entrance)
			row.entrance = nil
		end
		table.insert(self.rows, row)
	end
	-- (a chosen row out of sight now gets no entrance later, when it's scrolled to)
	self.fresh = nil
end

-- The list's rows fading in (another boss's loot in place of the one before).
function List:FadeIn()
	if not self.fade then
		self.fade = FadeIn(self.child, 0.25)
	end
	self.fade:Stop()
	self.fade:Play()
end

-- Scrolls so the entry for which match(entry) is true is at the top. Again a frame later: the game
-- clamps the scroll to the range it had, and it only learns a list just made taller next frame.
-- done(): then, once it's there (not when another scroll came first).
function List:ScrollTo(match, done)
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
					if done then
						done()
					end
				end
			end)
			return true
		end
	end
	return false
end

-- The light Flash puts over entries: under the rows (their text stays clear), the list's own, so
-- drawing the rows again (a scroll) leaves it be.
local function CreateSpot(list)
	local spot = CreateFrame("Frame", nil, list.child)
	spot:SetFrameLevel(list.child:GetFrameLevel())
	local function Tex(sub, blend)
		local t = spot:CreateTexture(nil, "ARTWORK", nil, sub)
		t:SetTexture(WHITE)
		if blend then
			t:SetBlendMode(blend)
		end
		return t
	end
	spot.fill = Tex(0, "ADD")
	spot.fill:SetAllPoints()
	spot.bar = Tex(2)
	spot.bar:SetPoint("TOPLEFT")
	spot.bar:SetPoint("BOTTOMLEFT")
	spot.bar:SetWidth(3)
	spot.top = Tex(1)
	spot.top:SetPoint("TOPLEFT")
	spot.top:SetPoint("TOPRIGHT")
	spot.top:SetHeight(1)
	spot.bottom = Tex(1)
	spot.bottom:SetPoint("BOTTOMLEFT")
	spot.bottom:SetPoint("BOTTOMRIGHT")
	spot.bottom:SetHeight(1)
	spot.shineR = Tex(3, "ADD")
	spot.shineR:SetPoint("TOPRIGHT", spot, "TOPLEFT")
	spot.shineR:SetWidth(SHINE_W / 2)
	spot.shineL = Tex(3, "ADD")
	spot.shineL:SetPoint("TOPRIGHT", spot.shineR, "TOPLEFT")
	spot.shineL:SetPoint("BOTTOMRIGHT", spot.shineR, "BOTTOMLEFT")
	spot.shineL:SetWidth(SHINE_W / 2)
	-- (in, two pulses, a while lit, out)
	local anim = spot:CreateAnimationGroup()
	local steps = { { 0, 1, 0.2 }, { 1, 0.35, 0.3 }, { 0.35, 1, 0.3 }, { 1, 0.35, 0.3 }, { 0.35, 1, 0.3 }, { 1, 0, 0.9, 0.8 } }
	for order, step in ipairs(steps) do
		local alpha = anim:CreateAnimation("Alpha")
		alpha:SetFromAlpha(step[1])
		alpha:SetToAlpha(step[2])
		alpha:SetDuration(step[3])
		alpha:SetStartDelay(step[4] or 0)
		alpha:SetSmoothing("IN_OUT")
		alpha:SetOrder(order)
	end
	anim:SetScript("OnFinished", function()
		spot:Hide()
	end)
	spot.anim = anim
	spot.sweeps = {}
	for i, t in ipairs({ spot.shineL, spot.shineR }) do
		local group = t:CreateAnimationGroup()
		local move = group:CreateAnimation("Translation")
		move:SetDuration(0.7)
		move:SetStartDelay(0.15)
		move:SetSmoothing("IN_OUT")
		group.move = move
		spot.sweeps[i] = group
	end
	spot:Hide()
	return spot
end

-- Draws the eye to an entry (a boss picked on the map): a light over it that fades in, pulses twice
-- and fades out, a lighter band sweeping across its first row; block: over the entries after it as
-- well, up to the next header (a boss's loot under its name). False where no entry matches.
function List:Flash(match, block)
	local first, last
	for _, entry in ipairs(self.entries) do
		if not first then
			if match(entry) then
				first, last = entry, entry
			end
		elseif block and entry.kind ~= "header" then
			last = entry
		else
			break
		end
	end
	if not first then
		return false
	end
	local spot = self.spot or CreateSpot(self)
	self.spot = spot
	local r, g, b = Skin:Accent()
	Fade(spot.fill, r, g, b, 0.5, 0.12)
	spot.bar:SetVertexColor(r, g, b, 1)
	Fade(spot.top, r, g, b, 0.9, 0.1)
	Fade(spot.bottom, r, g, b, 0.9, 0.1)
	local lr, lg, lb = 0.55 + r * 0.45, 0.55 + g * 0.45, 0.55 + b * 0.45
	Fade(spot.shineL, lr, lg, lb, 0, 0.55)
	Fade(spot.shineR, lr, lg, lb, 0.55, 0)
	local width = self.child:GetWidth()
	spot:ClearAllPoints()
	spot:SetPoint("TOPLEFT", self.child, "TOPLEFT", 0, -first._y)
	spot:SetSize(width, last._y + last._h - first._y)
	spot.shineR:SetHeight(first._h)
	spot.anim:Stop()
	spot:Show()
	spot.anim:Play()
	for _, group in ipairs(spot.sweeps) do
		group:Stop()
		group.move:SetOffset(width + SHINE_W, 0)
		group:Play()
	end
	return true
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
	-- (a tab's name changed: its width with it)
	function tabs.SetLabel(key, text)
		for _, tab in ipairs(tabs) do
			if tab.key == key then
				if tab.Text then
					tab.Text:SetText(text)
					tab:SetWidth(math.max(64, tab.Text:GetStringWidth() + 26))
				else
					tab:SetText(text)
					tab:SetWidth(math.max(80, (tab:GetFontString() and tab:GetFontString():GetStringWidth() or 60) + 20))
				end
			end
		end
	end
	function tabs.SetShown(shown)
		for _, tab in ipairs(tabs) do
			tab:SetShown(shown)
		end
	end
	return tabs
end

-- A drop-down list: entries() gives { { value, text }, ... }, get() the chosen value, set(value) when
-- the player chooses one. list:GenerateMenu() when the entries or the chosen one changed.
function Widgets.Dropdown(parent, width, entries, get, set)
	local list = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	list:SetWidth(width)
	list:SetupMenu(function(_, root)
		for _, entry in ipairs(entries()) do
			root:CreateRadio(entry[2], function()
				return get() == entry[1]
			end, function()
				set(entry[1])
			end, entry[1])
		end
	end)
	Skin:Apply("Dropdown", list)
	return list
end

function Widgets.Button(parent, text, width, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width or 100, 22)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	Skin:Apply("Button", button)
	return button
end

-- A search box; onChange(text) as the player types (text trimmed and folded: Widgets.Fold).
function Widgets.Search(parent, width, hint, onChange)
	local box = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
	box:SetSize(width, 20)
	box:SetAutoFocus(false)
	if box.Instructions and hint then
		box.Instructions:SetText(hint)
	end
	box:HookScript("OnTextChanged", function(self)
		onChange(Widgets.Fold(strtrim(self:GetText() or "")))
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

------------------------------------------------------------------------
-- Search
------------------------------------------------------------------------

-- Text as the search compares it: lower case in the scripts of the game's languages (string.lower
-- knows only A–Z: "Клинок" stayed "Клинок" and "клинок" never found it), ё as е, Latin letters
-- without their accents (épée: epee), colour codes out.
local FOLD = {}
do
	local function Char(code)
		return string.char(0xC0 + math.floor(code / 64), 0x80 + code % 64)
	end
	-- Cyrillic capitals: Ѐ–Џ and А–Я
	for code = 0x400, 0x40F do
		FOLD[Char(code)] = Char(code + 0x50)
	end
	for code = 0x410, 0x42F do
		FOLD[Char(code)] = Char(code + 0x20)
	end
	FOLD[Char(0x401)] = Char(0x435)
	FOLD[Char(0x451)] = Char(0x435)
	-- Latin-1: the accented letters (capitals and small) as the plain one
	local PLAIN = {
		{ 0xC0, 0xC5, "a" }, { 0xC7, 0xC7, "c" }, { 0xC8, 0xCB, "e" }, { 0xCC, 0xCF, "i" }, { 0xD1, 0xD1, "n" },
		{ 0xD2, 0xD6, "o" }, { 0xD8, 0xD8, "o" }, { 0xD9, 0xDC, "u" }, { 0xDD, 0xDD, "y" },
	}
	for _, range in ipairs(PLAIN) do
		for code = range[1], range[2] do
			FOLD[Char(code)] = range[3]
			FOLD[Char(code + 0x20)] = range[3]
		end
	end
	FOLD[Char(0xFF)] = "y"
	for _, code in ipairs({ 0xC6, 0xD0, 0xDE }) do
		FOLD[Char(code)] = Char(code + 0x20)
	end
end

local folded, foldedCount = {}, 0

function Widgets.Fold(text)
	if not text then
		return ""
	end
	text = tostring(text)
	local done = folded[text]
	if done then
		return done
	end
	local result = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower():gsub("[\192-\223][\128-\191]", FOLD)
	if foldedCount > 40000 then
		wipe(folded)
		foldedCount = 0
	end
	folded[text] = result
	foldedCount = foldedCount + 1
	return result
end

-- How many letters text has (not bytes: a Cyrillic letter is two).
function Widgets.Length(text)
	local _, count = tostring(text or ""):gsub("[^\128-\191]", "")
	return count
end

local queries = {}

local function Words(filter)
	local words = queries[filter]
	if not words then
		words = {}
		for word in filter:gmatch("%S+") do
			words[#words + 1] = word
		end
		queries[filter] = words
	end
	return words
end

-- Whether a search (folded: Widgets.Fold) is found in any of the names: every word of it, in any
-- order, anywhere in the name ("пламени перч" finds «Перчатки пламени»).
function Widgets.Matches(filter, ...)
	if not filter or filter == "" then
		return true
	end
	local words = Words(filter)
	for i = 1, select("#", ...) do
		local name = select(i, ...)
		if name then
			name = Widgets.Fold(name)
			local all = true
			for _, word in ipairs(words) do
				if not name:find(word, 1, true) then
					all = false
					break
				end
			end
			if all then
				return true
			end
		end
	end
	return false
end
