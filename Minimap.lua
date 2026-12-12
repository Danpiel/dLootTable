-- The button on the minimap's edge: a click opens or closes the window, a right-click its settings,
-- a drag moves it round the edge. Through LibDBIcon when another addon brought it (minimap button
-- bars gather its buttons), else a button of its own drawn as the game's are. Its place and whether it shows: dLootTableDB.minimap, LibDBIcon's own keys.

local addonName, ns = ...
local L = ns.L

local ICON = "Interface\\AddOns\\dLootTable\\Media\\Icon"
ns.ICON = ICON

local button        -- ours, when LibDBIcon isn't there
local icon          -- LibDBIcon, when it is

local function OpenSettings()
	if ns.Browser then
		ns.Browser:ToggleSettings()
	end
end

local function Click(_, mouse)
	if mouse == "RightButton" then
		OpenSettings()
	else
		ns.Toggle()
	end
end

local function Tooltip(tooltip)
	tooltip:AddLine("dLootTable", 1, 0.82, 0)
	tooltip:AddLine(L["Click: open or close"], 0.9, 0.9, 0.9)
	tooltip:AddLine(L["Right-click: settings"], 0.9, 0.9, 0.9)
	tooltip:AddLine(L["Drag: move it round the minimap"], 0.6, 0.6, 0.6)
end

------------------------------------------------------------------------
-- Our own button
------------------------------------------------------------------------

-- Its place on the minimap's edge, a round one or a square one.
local function Place()
	local angle = math.rad(ns.db.minimap.minimapPos or 215)
	local x, y = math.cos(angle), math.sin(angle)
	local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
	if shape == "SQUARE" then
		local m = math.max(math.abs(x), math.abs(y))
		x, y = x / m, y / m
	end
	local radius = (Minimap:GetWidth() / 2) + 5
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

local function Drag(self)
	local cx, cy = Minimap:GetCenter()
	local scale = Minimap:GetEffectiveScale()
	local px, py = GetCursorPosition()
	px, py = px / scale, py / scale
	ns.db.minimap.minimapPos = math.deg(math.atan2(py - cy, px - cx)) % 360
	Place()
end

local function CreateButton()
	button = CreateFrame("Button", "dLootTableMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local back = button:CreateTexture(nil, "BACKGROUND")
	back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	back:SetSize(20, 20)
	back:SetPoint("TOPLEFT", 7, -5)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetTexture(ICON)
	button.icon:SetSize(18, 18)
	button.icon:SetPoint("TOPLEFT", 7, -6)
	button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	if button.icon.SetMask then
		pcall(button.icon.SetMask, button.icon, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
	end
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")
	button:SetScript("OnClick", Click)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		Tooltip(GameTooltip)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", Drag)
		GameTooltip:Hide()
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
	end)
	Place()
end

------------------------------------------------------------------------
-- Shown or not
------------------------------------------------------------------------

function ns.SetMinimapButton(on)
	ns.db.minimap.hide = not on
	if icon then
		if on then
			icon:Show(addonName)
		else
			icon:Hide(addonName)
		end
	elseif button then
		button:SetShown(on)
	end
	ns.Print(("%s: %s"):format(L["Button on the minimap"], on and L["on"] or L["off"]))
	ns.Fire("Settings")
end

ns.On("Login", function()
	local stub = rawget(_G, "LibStub")
	local ldb = stub and stub("LibDataBroker-1.1", true)
	local dbicon = stub and stub("LibDBIcon-1.0", true)
	if ldb and dbicon then
		local launcher = ldb:NewDataObject(addonName, {
			type = "launcher",
			text = "dLootTable",
			icon = ICON,
			OnClick = Click,
			OnTooltipShow = Tooltip,
		})
		if launcher and pcall(dbicon.Register, dbicon, addonName, launcher, ns.db.minimap) then
			icon = dbicon
			return
		end
	end
	if Minimap then
		CreateButton()
		button:SetShown(not ns.db.minimap.hide)
	end
end)
