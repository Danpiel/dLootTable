-- The look, two of them, switched in the settings (the switch takes at once, no reload):
--   * the game's own: its templates as they come (the window's frame, tabs, buttons, search box,
--     check boxes), with slim scroll bars in its colours;
--   * flat: dark panels with thin borders, a line under the chosen tab, slim scroll bars. With
--     EllesmereUI it's in EllesmereUI's colours, accent and font, and follows their changes;
--     without, the same dark greys with EllesmereUI's default accent (LibDanpielUI's palette).
-- Flat is the default unless explicitly disabled.
--
-- Every frame of ours is painted by its kind (Skin:Apply) and painted again when the look changes.
-- The flat look puts textures of its own over a template's and only fades the template's art
-- (alpha), so going back is fading it in again. EllesmereUI is only read from (its colours, font and
-- "looks changed" callback, through its skin API where it gives them), each read in a pcall: a
-- change there must not break the addon.

local _, ns = ...

local Skin = { items = {}, looks = {}, fonts = setmetatable({}, { __mode = "k" }) }
ns.Skin = Skin

local WHITE = "Interface\\Buttons\\WHITE8X8"
local GOLD = { 1, 0.82, 0 }
local eui = _G.EllesmereUI

-- What we made on each frame: its flat textures, the template art we fade, its state.
local state = setmetatable({}, { __mode = "k" })
local function State(frame)
	local d = state[frame]
	if not d then
		d = {}
		state[frame] = d
	end
	return d
end

------------------------------------------------------------------------
-- Which look, and its colours
------------------------------------------------------------------------

function Skin:HasEllesmere()
	return type(eui) == "table"
end

function Skin:Flat()
	local flat = ns.db and ns.db.flat
	if flat == nil then
		return true
	end
	return flat and true or false
end

local function Try(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b, c, d = pcall(fn, ...)
	if ok then
		return a, b, c, d
	end
end

-- EllesmereUI's accent: through its skin API, else its global (it changes in place with its theme).
local function EllesmereAccent()
	local S = Skin.S
	local r, g, b = Try(S and S.GetAccentColor)
	if type(r) == "number" then
		return r, g, b
	end
	local c = Skin:HasEllesmere() and rawget(eui, "ELLESMERE_GREEN")
	if type(c) == "table" and type(c.r) == "number" then
		return c.r, c.g, c.b
	end
end

-- The accent: EllesmereUI's in the flat look, else the game's gold.
function Skin:Accent()
	if self:Flat() then
		local r, g, b = EllesmereAccent()
		if r then
			return r, g, b
		end
		return unpack(ns.DanpielUI.accent)
	end
	return GOLD[1], GOLD[2], GOLD[3]
end

function Skin:AccentHex()
	local r, g, b = self:Accent()
	return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

local FLAT = ns.DanpielUI.style

function Skin:Color(key)
	local c = FLAT[key]
	if key == "window" then
		local db = rawget(_G, "EllesmereUIDB")
		local own = type(db) == "table" and db.blizzWindowModernDefault
		if type(own) == "table" and type(own.r) == "number" then
			return own.r, own.g or own.r, own.b or own.r, own.a or 0.97
		end
	elseif key == "fill" then
		local r, g, b, a = Try(self.S and self.S.GetPanelColor)
		if type(r) == "number" then
			return r, g, b, a or 0.92
		end
	end
	return c[1], c[2], c[3], c[4]
end

-- EllesmereUI's font in the flat look: path, outline flags (nil: the game's fonts stay).
local function FlatFont()
	if not Skin:Flat() or not Skin:HasEllesmere() then
		return nil
	end
	local path, flags = Try(Skin.S and Skin.S.GetFont)
	if type(path) ~= "string" then
		path = Try(rawget(eui, "GetFontPath"), "blizzardSkin")
		flags = Try(rawget(eui, "GetFontOutlineFlag"), "blizzardSkin")
	end
	if type(path) ~= "string" or path == "" then
		return nil
	end
	return path, type(flags) == "string" and flags or ""
end

-- A font object like base, in the flat look's font (EllesmereUI's, when it's there) and colour r, g, b.
-- (For button labels: a button sets its label's font object itself as the mouse comes and goes, so
-- the label's look goes on its font objects. Made again on a repaint: what uses them follows.)
local made = {}
local function FlatFontObject(base, r, g, b)
	if type(base) == "string" then
		base = _G[base]
	end
	if not base or not CreateFont then
		return nil
	end
	local key = ("%s:%.2f:%.2f:%.2f"):format(tostring(base), r, g, b)
	local font = made[key]
	if not font then
		made.n = (made.n or 0) + 1
		font = CreateFont("dLootTableFont" .. made.n)
		made[key] = font
	end
	font:CopyFontObject(base)
	local path, flags = FlatFont()
	if path then
		local _, size = base:GetFont()
		pcall(font.SetFont, font, path, size or 12, flags)
	end
	font:SetTextColor(r, g, b)
	return font
end

-- A button's label font objects, as the template set them (to put back in the game's look).
local function LabelFonts(button, d)
	if not d.fonts and button.GetNormalFontObject then
		d.fonts = {
			normal = button:GetNormalFontObject(),
			highlight = button:GetHighlightFontObject(),
			disabled = button:GetDisabledFontObject(),
		}
	end
	return d.fonts or {}
end

-- Its label: flat, in our font objects (normal r, g, b; white on hover; disabled dr, dg, db, grey
-- by default), else the template's. Only the font objects the template has: one it hasn't can't be
-- taken off again.
local function Label(button, d, flat, r, g, b, dr, dg, db)
	local fonts = LabelFonts(button, d)
	if not fonts.normal or not button.SetNormalFontObject then
		return
	end
	if flat then
		local normal = FlatFontObject(fonts.normal, r, g, b)
		if not normal then
			return
		end
		button:SetNormalFontObject(normal)
		if fonts.highlight then
			button:SetHighlightFontObject(FlatFontObject(fonts.highlight, 1, 1, 1))
		end
		if fonts.disabled then
			button:SetDisabledFontObject(FlatFontObject(fonts.disabled, dr or 0.5, dg or 0.5, db or 0.5))
		end
		d.flatLabel = true
	elseif d.flatLabel then
		-- (only what the flat look changed goes back: otherwise the label is the template's to set)
		d.flatLabel = nil
		button:SetNormalFontObject(fonts.normal)
		if fonts.highlight then
			button:SetHighlightFontObject(fonts.highlight)
		end
		if fonts.disabled then
			button:SetDisabledFontObject(fonts.disabled)
		end
	end
end

-- A FontString in the look's font (reread: take its font object as it is now, to put back later).
local function ApplyFont(fontString, reread)
	local d = State(fontString)
	if reread or not d.fontObject then
		local object = fontString.GetFontObject and fontString:GetFontObject()
		if object then
			d.fontObject = object
		end
	end
	Skin.fonts[fontString] = true
	local path, flags = FlatFont()
	if path then
		-- (the size it has now: its font object's, or ours at that size)
		local _, size = fontString:GetFont()
		pcall(fontString.SetFont, fontString, path, size or 12, flags)
		d.flatFont = true
	elseif d.flatFont then
		d.flatFont = nil
		if d.fontObject then
			fontString:SetFontObject(d.fontObject)
		end
	end
end

-- A FontString in the look's font, at its own size. Call it again after SetFontObject.
function Skin:Font(fontString, r, g, b)
	if not fontString then
		return fontString
	end
	ApplyFont(fontString, true)
	if r then
		fontString:SetTextColor(r, g, b)
	end
	return fontString
end

------------------------------------------------------------------------
-- Painting
------------------------------------------------------------------------

local function Solid(frame, layer, sublevel)
	local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel)
	t:SetTexture(WHITE)
	return t
end

local function Paint(t, r, g, b, a)
	t:SetVertexColor(r, g, b, a or 1)
end

-- A one-pixel border just inside frame (inset: further in; out: its left edge further out), four
-- textures.
local function Border(frame, inset, out)
	inset = inset or 0
	local x = inset - (out or 0)
	local px = 1
	if PixelUtil and PixelUtil.GetNearestPixelSize and frame.GetEffectiveScale then
		px = PixelUtil.GetNearestPixelSize(1, frame:GetEffectiveScale(), 1) or 1
	end
	local top, bottom, left, right = Solid(frame, "BORDER", 7), Solid(frame, "BORDER", 7), Solid(frame, "BORDER", 7), Solid(frame, "BORDER", 7)
	top:SetPoint("TOPLEFT", x, -inset)
	top:SetPoint("TOPRIGHT", -inset, -inset)
	top:SetHeight(px)
	bottom:SetPoint("BOTTOMLEFT", x, inset)
	bottom:SetPoint("BOTTOMRIGHT", -inset, inset)
	bottom:SetHeight(px)
	left:SetPoint("TOPLEFT", x, -inset)
	left:SetPoint("BOTTOMLEFT", x, inset)
	left:SetWidth(px)
	right:SetPoint("TOPRIGHT", -inset, -inset)
	right:SetPoint("BOTTOMRIGHT", -inset, inset)
	right:SetWidth(px)
	return { top, bottom, left, right }
end

local function PaintBorder(border, r, g, b, a)
	for _, t in ipairs(border) do
		Paint(t, r, g, b, a)
	end
end

local function ShowAll(list, shown)
	for _, t in ipairs(list) do
		t:SetShown(shown)
	end
end

-- The template's own art on frame: its textures from before we painted (keep: ones to leave alone).
local function Art(frame, d, keep)
	if d.art then
		return d.art
	end
	local art = {}
	local function Add(r)
		if r and r.GetObjectType and r:GetObjectType() == "Texture" and not (keep and keep[r]) then
			for _, have in ipairs(art) do
				if have == r then
					return
				end
			end
			art[#art + 1] = r
		end
	end
	if frame.GetRegions then
		for _, r in ipairs({ frame:GetRegions() }) do
			Add(r)
		end
	end
	for _, key in ipairs({ "Left", "Middle", "Right", "Mid", "LeftDisabled", "MiddleDisabled", "RightDisabled" }) do
		Add(rawget(frame, key))
	end
	d.art = art
	return art
end

-- Flat: the art faded (again each time: a template may set its art's alpha as its state changes).
-- Back: each piece at the alpha it had, and only art we faded.
local function FadeArt(d, flat)
	local art = d.art or {}
	if flat then
		if not d.alphas then
			d.alphas = {}
			for i, t in ipairs(art) do
				d.alphas[i] = t:GetAlpha()
			end
		end
		for _, t in ipairs(art) do
			t:SetAlpha(0)
		end
	elseif d.alphas then
		for i, t in ipairs(art) do
			t:SetAlpha(d.alphas[i] or 1)
		end
		d.alphas = nil
	end
end

-- A flat plate on a button: fill, a one-pixel border, a white wash on hover. Square corners, as
-- EllesmereUI draws its own.
local function Plate(frame, d)
	if d.fill then
		return
	end
	d.fill = Solid(frame, "BACKGROUND", -1)
	d.fill:SetAllPoints()
	d.border = Border(frame)
	d.hover = Solid(frame, "HIGHLIGHT")
	d.hover:SetAllPoints()
	Paint(d.hover, 1, 1, 1, 0.06)
end

local function ShowPlate(d, shown)
	d.fill:SetShown(shown)
	ShowAll(d.border, shown)
	d.hover:SetShown(shown)
end

local Kinds = {}

-- A button of UIPanelButtonTemplate (the window's buttons, the map's page buttons).
function Kinds.Button(button, d, flat)
	Art(button, d)
	Plate(button, d)
	FadeArt(d, flat)
	ShowPlate(d, flat)
	if flat then
		Paint(d.fill, Skin:Color("fill"))
		PaintBorder(d.border, Skin:Color("border"))
	end
	Label(button, d, flat, 0.9, 0.9, 0.9)
end

-- A tab (MinimalTabTemplate, or a button where the client has none): flat, a plate whose chosen
-- one is lighter, with the accent underneath and white text.
-- MinimalTabTemplate is 37 high with its art and its label along the bottom (the label 4 up, 6 when
-- chosen): flat, the plate is FLAT_TAB_H high round that label, the game's height back with its
-- look. The tabs stand on their bottom edge (Widgets.Tabs), so the height grows upwards.
local FLAT_TAB_H = 22
function Kinds.Tab(tab, d, flat)
	Art(tab, d)
	Plate(tab, d)
	if flat then
		if not d.height then
			d.height = tab:GetHeight()
		end
		tab:SetHeight(FLAT_TAB_H)
	elseif d.height then
		tab:SetHeight(d.height)
		d.height = nil
	end
	if not d.line then
		d.line = Solid(tab, "ARTWORK", 7)
		d.line:SetPoint("BOTTOMLEFT", 1, 1)
		d.line:SetPoint("BOTTOMRIGHT", -1, 1)
		d.line:SetHeight(2)
	end
	FadeArt(d, flat)
	ShowPlate(d, flat)
	d.line:SetShown(flat and d.selected or false)
	-- The label: through the button's font objects where the template has them (it puts them on its
	-- label itself as the mouse comes and goes, and the chosen tab may be a disabled one: its colour
	-- too), and on the FontString itself where it hasn't.
	local text = tab.Text or (tab.GetFontString and tab:GetFontString())
	local wasFlat = d.flatText
	if flat then
		local r, g, b, a = Skin:Color("fill")
		if d.selected then
			local ar, ag, ab = Skin:Accent()
			r, g, b = r * .8 + ar * .2, g * .8 + ag * .2, b * .8 + ab * .2
		end
		Paint(d.fill, r, g, b, a)
		PaintBorder(d.border, Skin:Color("border"))
		Paint(d.line, Skin:Accent())
		local c = d.selected and 1 or 0.62
		Label(tab, d, true, c, c, c, c, c, c)
		if text then
			if not wasFlat then
				d.textFont = text.GetFontObject and text:GetFontObject()
				d.textColor = { text:GetTextColor() }
			end
			local path, flags = FlatFont()
			if path then
				local _, size = text:GetFont()
				pcall(text.SetFont, text, path, size or 12, flags)
			end
			text:SetTextColor(c, c, c)
		end
		d.flatText = true
	else
		Label(tab, d, false)
		if wasFlat and text then
			if d.textFont then
				text:SetFontObject(d.textFont)
			end
			if d.textColor then
				text:SetTextColor(unpack(d.textColor))
			end
		end
		d.flatText = nil
		-- (back to the game's look: the template shows its own chosen tab again)
		if wasFlat and tab.SetSelected and d.selected ~= nil then
			pcall(tab.SetSelected, tab, d.selected)
		end
	end
end

-- The search box (SearchBoxTemplate): its magnifier and clear button stay.
function Kinds.EditBox(box, d, flat)
	local keep = {}
	for _, key in ipairs({ "searchIcon", "SearchIcon", "Instructions" }) do
		local r = rawget(box, key)
		if r then
			keep[r] = true
		end
	end
	Art(box, d, keep)
	if not d.fill then
		d.fill = Solid(box, "BACKGROUND", -1)
		-- (the template's art reaches 5 past the box's left edge, round the magnifier)
		d.fill:SetPoint("TOPLEFT", -5, 0)
		d.fill:SetPoint("BOTTOMRIGHT", 0, 0)
		d.border = Border(box, 0, 5)
	end
	FadeArt(d, flat)
	d.fill:SetShown(flat)
	ShowAll(d.border, flat)
	if flat then
		Paint(d.fill, Skin:Color("input"))
		PaintBorder(d.border, Skin:Color("border"))
	end
end

-- A drop-down list's button (WowStyle1DropdownTemplate): flat, a search box's plate, its arrow kept.
function Kinds.Dropdown(list, d, flat)
	local arrow, text = rawget(list, "Arrow"), rawget(list, "Text")
	Art(list, d, arrow and { [arrow] = true })
	if not d.fill then
		d.fill = Solid(list, "BACKGROUND", -1)
		d.fill:SetAllPoints()
		d.border = Border(list)
	end
	FadeArt(d, flat)
	d.fill:SetShown(flat)
	ShowAll(d.border, flat)
	if arrow and arrow.SetDesaturated then
		arrow:SetDesaturated(flat)
	end
	if flat then
		Paint(d.fill, Skin:Color("input"))
		PaintBorder(d.border, Skin:Color("border"))
	end
	if text and not d.font then
		d.font = true
		Skin:Font(text)
	end
end

-- A check box (UICheckButtonTemplate): flat, a dark box with the tick in the accent.
function Kinds.Check(check, d, flat)
	local tick = check.GetCheckedTexture and check:GetCheckedTexture()
	local keep = {}
	if tick then
		keep[tick] = true
	end
	local off = check.GetDisabledCheckedTexture and check:GetDisabledCheckedTexture()
	if off then
		keep[off] = true
	end
	Art(check, d, keep)
	if not d.fill then
		d.fill = Solid(check, "BACKGROUND", -1)
		d.fill:SetPoint("TOPLEFT", 4, -4)
		d.fill:SetPoint("BOTTOMRIGHT", -4, 4)
		d.border = Border(check, 4)
	end
	FadeArt(d, flat)
	d.fill:SetShown(flat)
	ShowAll(d.border, flat)
	if flat then
		Paint(d.fill, Skin:Color("input"))
		PaintBorder(d.border, Skin:Color("border"))
	end
	if tick then
		if flat then
			tick:SetVertexColor(Skin:Accent())
		else
			tick:SetVertexColor(1, 1, 1)
		end
	end
end

-- The close button (UIPanelCloseButton): flat, a plain cross.
function Kinds.Close(button, d, flat)
	Art(button, d)
	if not d.cross then
		local cross = button:CreateTexture(nil, "OVERLAY")
		cross:SetSize(12, 12)
		cross:SetPoint("CENTER")
		local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("uitools-icon-close")
		if atlas then
			cross:SetAtlas("uitools-icon-close")
		else
			cross:SetTexture("Interface\\Buttons\\UI-StopButton")
		end
		d.cross = cross
		button:HookScript("OnEnter", function()
			if d.flat then
				d.cross:SetVertexColor(1, 1, 1, 1)
			end
		end)
		button:HookScript("OnLeave", function()
			if d.flat then
				d.cross:SetVertexColor(1, 1, 1, 0.7)
			end
		end)
	end
	FadeArt(d, flat)
	d.cross:SetShown(flat)
	d.cross:SetVertexColor(1, 1, 1, 0.7)
end

-- A panel inside the window: flat, a darker block with a border; the game's look, a tooltip-edged
-- backdrop (opts.popup: the settings box, darker and over the rest).
local INSET = {
	backdrop = { bgFile = WHITE, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = false, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } },
	color = { 0, 0, 0, 0.45 },
	edge = { 0.6, 0.6, 0.6, 0.6 },
}
local POPUP = {
	backdrop = { bgFile = WHITE, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = false, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } },
	color = { 0.06, 0.05, 0.04, 0.97 },
	edge = { 0.7, 0.7, 0.7, 0.9 },
}

local function Backdrop(frame)
	if not frame.SetBackdrop then
		Mixin(frame, BackdropTemplateMixin)
		if frame.OnBackdropSizeChanged then
			-- (the size hook BackdropTemplate has: else the border is laid out once, at the size of the moment)
			frame:HookScript("OnSizeChanged", frame.OnBackdropSizeChanged)
		end
	end
end

function Kinds.Panel(frame, d, flat, opts)
	local look = opts and opts.popup and POPUP or INSET
	Backdrop(frame)
	if not d.fill then
		d.fill = Solid(frame, "BACKGROUND", -1)
		d.fill:SetAllPoints()
		d.border = Border(frame)
	end
	d.fill:SetShown(flat)
	ShowAll(d.border, flat)
	if flat then
		frame:SetBackdrop(nil)
		if opts and opts.popup then
			local r, g, b = Skin:Color("window")
			Paint(d.fill, r, g, b, 0.98)
		else
			Paint(d.fill, Skin:Color("inset"))
		end
		PaintBorder(d.border, Skin:Color("border"))
	else
		frame:SetBackdrop(look.backdrop)
		frame:SetBackdropColor(unpack(look.color))
		frame:SetBackdropBorderColor(unpack(look.edge))
	end
end

-- The window (see Skin:Window): the game's frame and rock, or a flat body with a title strip.
function Kinds.Window(frame, d, flat)
	if not d.fill then
		d.fill = Solid(frame, "BACKGROUND", -2)
		d.fill:SetAllPoints()
		d.bar = Solid(frame, "BACKGROUND", -1)
		d.bar:SetPoint("TOPLEFT", 1, -1)
		d.bar:SetPoint("TOPRIGHT", -1, -1)
		d.bar:SetHeight(22)
		d.rule = Solid(frame, "BORDER", 6)
		d.rule:SetPoint("TOPLEFT", d.bar, "BOTTOMLEFT")
		d.rule:SetPoint("TOPRIGHT", d.bar, "BOTTOMRIGHT")
		d.rule:SetHeight(1)
		d.border = Border(frame)
	end
	if frame.nine then
		frame.nine:SetShown(not flat)
	end
	if frame.rock then
		frame.rock:SetShown(not flat)
	end
	if d.backdrop then
		if flat then
			frame:SetBackdrop(nil)
		else
			frame:SetBackdrop(d.backdrop)
		end
	end
	d.fill:SetShown(flat)
	d.bar:SetShown(flat)
	d.rule:SetShown(flat)
	ShowAll(d.border, flat)
	if flat then
		Paint(d.fill, Skin:Color("window"))
		Paint(d.bar, 0, 0, 0, 0.25)
		PaintBorder(d.border, Skin:Color("border"))
		Paint(d.rule, Skin:Color("border"))
	end
	if frame.titleText then
		if flat then
			frame.titleText:SetTextColor(Skin:Accent())
		else
			frame.titleText:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
		end
	end
end

-- A slim scroll bar of ours (Widgets.List): a track and a thumb. Flat, a faint thumb strip; the
-- game's look, a dark track with a bronze thumb.
function Kinds.ScrollBar(bar, d, flat)
	local track, thumb = bar.track, bar.thumb
	if not track or not thumb then
		return
	end
	thumb.tex:ClearAllPoints()
	if flat then
		Paint(track, 1, 1, 1, 0.03)
		thumb.tex:SetPoint("TOP")
		thumb.tex:SetPoint("BOTTOM")
		thumb.tex:SetWidth(4)
		Paint(thumb.tex, 1, 1, 1, 0.28)
		Paint(thumb.lit, 1, 1, 1, 0.2)
	else
		Paint(track, 0, 0, 0, 0.35)
		thumb.tex:SetPoint("TOPLEFT", 1, 0)
		thumb.tex:SetPoint("BOTTOMRIGHT", -1, 0)
		Paint(thumb.tex, 0.55, 0.45, 0.3, 0.9)
		Paint(thumb.lit, 1, 0.9, 0.7, 0.25)
	end
	thumb.lit:ClearAllPoints()
	thumb.lit:SetAllPoints(thumb.tex)
end

local function PaintItem(item, flat)
	local fn = Kinds[item[1]]
	if fn then
		local d = State(item[2])
		d.flat = flat
		local ok, err = pcall(fn, item[2], d, flat, item[3])
		if not ok then
			geterrorhandler()(err)
		end
	end
end

-- Paints frame as a kind ("Button", "Tab", "EditBox", "Check", "Close", "Panel", "Window",
-- "ScrollBar", "Dropdown"), now and whenever the look changes.
function Skin:Apply(kind, frame, opts)
	if not frame or not Kinds[kind] then
		return frame
	end
	local item = { kind, frame, opts }
	table.insert(self.items, item)
	PaintItem(item, self:Flat())
	return frame
end

-- A tab of ours chosen or not (Widgets.Tabs): its flat look follows.
function Skin:SelectTab(tab, selected)
	local d = State(tab)
	d.selected = selected
	-- (again even when it was chosen already: the template's own SetSelected may have redone its art)
	if d.art then
		PaintItem({ "Tab", tab }, self:Flat())
	end
end

------------------------------------------------------------------------
-- When the look changes
------------------------------------------------------------------------

-- fn() runs when the look changes (the switch, or EllesmereUI's accent or theme), for what the
-- views colour themselves.
function Skin:OnLooks(fn)
	table.insert(self.looks, fn)
end

function Skin:Repaint()
	local flat = self:Flat()
	for _, item in ipairs(self.items) do
		PaintItem(item, flat)
	end
	-- (their font objects as kept: nothing set new ones since, and a FontString in our font may not say)
	for fontString in pairs(self.fonts) do
		ApplyFont(fontString, false)
	end
	for _, fn in ipairs(self.looks) do
		local ok, err = pcall(fn)
		if not ok then
			geterrorhandler()(err)
		end
	end
end

function Skin:SetFlat(flat)
	if ns.db then
		ns.db.flat = flat and true or false
	end
	self:Repaint()
end

-- EllesmereUI's skin API, for its colours, font and its "looks changed": nothing of ours is handed
-- to it (the flat look is our own). If its skinning is off for us, its globals do instead.
if Skin:HasEllesmere() and type(rawget(eui, "RegisterSkin")) == "function" then
	pcall(eui.RegisterSkin, "dLootTable", function(S)
		Skin.S = S
		if type(S.OnLooksChanged) == "function" then
			pcall(S.OnLooksChanged, function()
				Skin:Repaint()
			end)
		end
		Skin:Repaint()
	end)
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------

-- Gives frame the window look (the game's: ButtonFrameTemplate's frame with its rock background);
-- returns the title FontString and the close button.
function Skin:Window(frame, title)
	local util = _G.NineSliceUtil
	local layout = util and util.GetLayout and util.GetLayout("ButtonFrameTemplateNoPortrait") and "ButtonFrameTemplateNoPortrait"
	local ok, nine = false, nil
	if layout then
		ok, nine = pcall(CreateFrame, "Frame", nil, frame, "NineSlicePanelTemplate")
	end
	local d = State(frame)
	if ok and nine and pcall(util.ApplyLayoutByName, nine, layout) then
		nine:SetAllPoints()
		nine:SetFrameLevel(frame:GetFrameLevel())
		frame.nine = nine
		local rock = frame:CreateTexture(nil, "BACKGROUND")
		rock:SetPoint("TOPLEFT", 6, -21)
		rock:SetPoint("BOTTOMRIGHT", -2, 3)
		if rock:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT") == false then
			rock:SetColorTexture(0.1, 0.09, 0.08, 1)
		end
		rock:SetHorizTile(true)
		rock:SetVertTile(true)
		frame.rock = rock
	else
		Backdrop(frame)
		d.backdrop = {
			bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 32, edgeSize = 24,
			insets = { left = 6, right = 6, top = 6, bottom = 6 },
		}
		frame:SetBackdrop(d.backdrop)
	end
	local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	text:SetPoint("TOPLEFT", 30, -4)
	text:SetPoint("TOPRIGHT", -30, -4)
	text:SetWordWrap(false)
	text:SetText(title or "")
	frame.titleText = text
	self:Font(text)
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetFrameLevel(frame:GetFrameLevel() + 20)
	close:SetPoint("TOPRIGHT", 1, 0)
	close:SetScript("OnClick", function()
		frame:Hide()
	end)
	self:Apply("Window", frame)
	self:Apply("Close", close)
	return text, close
end

-- An inner panel of the window.
function Skin:Inset(frame)
	return self:Apply("Panel", frame)
end
