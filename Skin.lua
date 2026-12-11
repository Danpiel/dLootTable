-- The look. dLootTable's frames are the game's own templates (the window's frame, tabs, buttons,
-- search box, scroll bars), so without EllesmereUI it looks like the game's own windows. With
-- EllesmereUI they are handed to its skinning API (EllesmereUI/SKINNING_API.md), which paints them
-- in the player's theme and keeps them in step with it, accent colour included. Calls into
-- EllesmereUI are wrapped in pcall: a change there must not break the addon.

local _, ns = ...

local Skin = { queue = {}, looks = {} }
ns.Skin = Skin

local GOLD = { 1, 0.82, 0 }

local eui = _G.EllesmereUI
local pending = type(eui) == "table" and type(eui.RegisterSkin) == "function"

-- EllesmereUI skins our frames (it's there, and the player hasn't turned it off for us).
function Skin:Active()
	return self.S ~= nil
end

-- One of EllesmereUI's primitives on a frame (S.Shell, S.Button, S.Tab ...), now or once it's ready.
function Skin:Apply(kind, frame, ...)
	if not frame then
		return
	end
	local S = self.S
	if S then
		local fn = S[kind]
		if type(fn) == "function" then
			local ok, err = pcall(fn, frame, ...)
			if not ok then
				geterrorhandler()(err)
			end
		end
	elseif pending then
		table.insert(self.queue, { kind, frame, ... })
	end
end

function Skin:Font(fontString, r, g, b)
	if self.S then
		self:Apply("Font", fontString, r, g, b)
	end
	return fontString
end

-- The accent: EllesmereUI's, or the game's gold.
function Skin:Accent()
	local S = self.S
	if S and type(S.GetAccentColor) == "function" then
		local ok, r, g, b = pcall(S.GetAccentColor)
		if ok and type(r) == "number" then
			return r, g, b
		end
	end
	return GOLD[1], GOLD[2], GOLD[3]
end

function Skin:AccentHex()
	local r, g, b = self:Accent()
	return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

-- fn() runs when the look changes (EllesmereUI's accent or theme), for what we colour ourselves.
function Skin:OnLooks(fn)
	table.insert(self.looks, fn)
end

local function LooksChanged()
	for _, fn in ipairs(Skin.looks) do
		local ok, err = pcall(fn)
		if not ok then
			geterrorhandler()(err)
		end
	end
end

if pending then
	local ok = pcall(eui.RegisterSkin, "dLootTable", function(S)
		Skin.S = S
		pending = false
		if type(S.OnLooksChanged) == "function" then
			pcall(S.OnLooksChanged, LooksChanged)
		end
		local queue = Skin.queue
		Skin.queue = {}
		for _, job in ipairs(queue) do
			Skin:Apply(unpack(job))
		end
		LooksChanged()
	end)
	if not ok then
		pending = false
	end
	-- (skinning turned off for us: the callback never runs, and the queue is dropped at login)
	ns.On("Login", function()
		C_Timer.After(1, function()
			if not Skin.S then
				pending = false
				Skin.queue = {}
			end
		end)
	end)
end

------------------------------------------------------------------------
-- The window: the game's own frame (ButtonFrameTemplate's nine-slice and its rock background)
------------------------------------------------------------------------

-- Gives `frame` the game's window look; returns the title FontString and the close button.
-- BackdropTemplateMixin on a frame made without the BackdropTemplate template, with the size hook
-- that template has (else the border's pieces are laid out once, at the size of the moment).
local function Backdrop(frame)
	Mixin(frame, BackdropTemplateMixin)
	if frame.OnBackdropSizeChanged then
		frame:HookScript("OnSizeChanged", frame.OnBackdropSizeChanged)
	end
end

function Skin:Window(frame, title)
	local util = _G.NineSliceUtil
	local layout = util and util.GetLayout and util.GetLayout("ButtonFrameTemplateNoPortrait") and "ButtonFrameTemplateNoPortrait"
	local ok, nine = false, nil
	if layout then
		ok, nine = pcall(CreateFrame, "Frame", nil, frame, "NineSlicePanelTemplate")
	end
	if ok and nine and pcall(util.ApplyLayoutByName, nine, layout) then
		nine:SetAllPoints()
		nine:SetFrameLevel(frame:GetFrameLevel())
		frame.nine = nine
		local bg = frame:CreateTexture(nil, "BACKGROUND")
		bg:SetPoint("TOPLEFT", 6, -21)
		bg:SetPoint("BOTTOMRIGHT", -2, 3)
		if bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT") == false then
			bg:SetColorTexture(0.1, 0.09, 0.08, 1)
		end
		bg:SetHorizTile(true)
		bg:SetVertTile(true)
		frame.bg = bg
	else
		Backdrop(frame)
		frame:SetBackdrop({
			bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 32, edgeSize = 24,
			insets = { left = 6, right = 6, top = 6, bottom = 6 },
		})
	end
	local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	text:SetPoint("TOPLEFT", 30, -4)
	text:SetPoint("TOPRIGHT", -30, -4)
	text:SetWordWrap(false)
	text:SetText(title or "")
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetFrameLevel(frame:GetFrameLevel() + 20)
	close:SetPoint("TOPRIGHT", 1, 0)
	close:SetScript("OnClick", function()
		frame:Hide()
	end)
	self:Apply("Shell", frame)
	self:Apply("CloseButton", close)
	self:Font(text)
	-- (EllesmereUI's shell paints its own: our frame art out of its way)
	if pending or self.S then
		local function Fade()
			if Skin.S then
				if frame.nine then
					frame.nine:SetAlpha(0)
				end
				if frame.bg then
					frame.bg:SetAlpha(0)
				end
			end
		end
		Fade()
		self:OnLooks(Fade)
	end
	return text, close
end

-- An inner panel: the game's inset look, or EllesmereUI's panel.
function Skin:Inset(frame)
	if not frame.SetBackdrop then
		Backdrop(frame)
	end
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = false, edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	frame:SetBackdropColor(0, 0, 0, 0.45)
	frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.6)
	local function Paint()
		if Skin.S then
			frame:SetBackdrop(nil)
			Skin:Apply("Panel", frame, { inset = true })
		end
	end
	if self.S then
		Paint()
	elseif pending then
		self:OnLooks(Paint)
	end
end
