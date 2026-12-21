-- Navigation belongs to the standalone browser. OpenMap uses the original folded view.
local _, ns = ...
local B, W, V, T = ns.Browser, ns.Widgets, ns.Views, ns.DanpielUI.Text
local past, future = {}, {}
local function push(stack, value)
	if not value then return end
	if #stack >= 50 then table.remove(stack, 1) end
	stack[#stack + 1] = value
end

local function snapshot()
	if not B.tab or not B.frame then return end
	local view = B.frame.instance
	local page = { tab = B.tab, key = B.key, overlay = B.overlay }
	if B:Provider().instances and view.inst then
		page.boss, page.section = view:Chosen(), view.tab
	end
	return page
end

function B:Remember()
	if self.switching or self.opening or self.travelling or not self.tab then return end
	local p, last = snapshot(), past[#past]
	if last and last.tab == p.tab and last.key == p.key and last.boss == p.boss
		and last.section == p.section and last.overlay == p.overlay then return end
	push(past, p)
	future = {}
end

function B:Travel(forward)
	if self.recipes and not forward then self:Back(); return end
	if self.searchText then self:ClearSearch(); self:ShowSelection(); return end
	local page = table.remove(forward and future or past)
	if not page then return end
	push(forward and past or future, snapshot())
	self.travelling = true
	self:Open(page.tab, page.key)
	local view = self.frame.instance
	if page.boss and view.inst then
		view.chosen[view.inst] = page.boss
		view:SetTab(page.section)
		view.bosses:ScrollTo(function(e) return e.selected end)
	end
	self.overlay = page.overlay
	if self.overlay then self:ShowSelection() end
	self.travelling = nil
end

local function tool(parent, text, width, prev, run)
	local b = W.Button(parent, text, width, run)
	if prev then b:SetPoint("LEFT", prev, "RIGHT", 5, 0)
	else b:SetPoint("TOPLEFT", 12, -61) end
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	return b
end

function B:BuildNavigation()
	local f = self.frame
	ns.db.favorites = ns.db.favorites or {}
	f.previous = tool(f, "<", 28, nil, function() self:Travel(false) end)
	f.nextPage = tool(f, ">", 28, f.previous, function() self:Travel(true) end)
	f.saved = tool(f, T("Favorites", "Избранное", "Favoriten", "Favoris"), 100, f.nextPage, function()
		if self.overlay == "saved" then self:Travel(false) else self:Overlay("saved") end
	end)
	-- (the lists' look, table or grid, is in the settings: the shared window, at dLootTable's page)
	f.settingsButton = tool(f, ns.L["Settings"], 100, f.saved, function()
		self:ToggleSettings()
	end)
	f.search:SetScript("OnEnterPressed", function(box)
		box:ClearFocus()
		if not self.searchText then return end
		for _, e in ipairs(f.page.list.entries or {}) do
			if e.onClick then e.onClick(e, "LeftButton"); break end
		end
	end)
	-- Propagate all keys except the two arrows while viewing loot out of combat.
	if type(f.SetPropagateKeyboardInput) == "function" and type(f.EnableKeyboard) == "function" then
		local keys = CreateFrame("Frame", nil, f)
		keys:RegisterEvent("PLAYER_REGEN_DISABLED")
		keys:RegisterEvent("PLAYER_REGEN_ENABLED")
		local function update()
			keys:Hide()
			if not InCombatLockdown() then
				keys:EnableKeyboard(true)
				keys:SetPropagateKeyboardInput(true)
				keys:Show()
			end
		end
		keys:SetScript("OnEvent", function(_, event)
			if event == "PLAYER_REGEN_DISABLED" then keys:Hide() else update() end
		end)
		update()
		keys:SetScript("OnKeyDown", function(frame, key)
			if InCombatLockdown() then return end
			local v = f.instance
			local use = (key == "LEFT" or key == "RIGHT") and v:IsVisible() and v.tab == "loot" and f:IsMouseOver()
				and not (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus())
				and not IsShiftKeyDown() and not IsControlKeyDown() and not IsAltKeyDown()
			frame:SetPropagateKeyboardInput(not use)
			if use then self:StepBoss(v, key == "LEFT" and -1 or 1) end
		end)
		keys:SetScript("OnKeyUp", function(frame)
			if not InCombatLockdown() then frame:SetPropagateKeyboardInput(true) end
		end)
	end
end

function B:StepBoss(view, step)
	if not view.inst then return end
	local entries = view:BossEntries()
	for i, entry in ipairs(entries) do
		if entry.selected then
			local nextEntry = entries[i + step]
			if nextEntry then
				nextEntry.onClick(nextEntry, "LeftButton")
				view.bosses:ScrollTo(function(e) return e.selected end)
			end
			return
		end
	end
end

local sorts = { T("By group", "По группам", "Nach Gruppen", "Par groupe"), T("Chance", "Шанс", "Chance", "Chance"), T("Level", "Уровень", "Stufe", "Niveau"), T("Name", "Название", "Name", "Nom") }
function B:LootControls(view)
	local bar = CreateFrame("Frame", nil, view)
	view.controls = bar
	bar:SetPoint("TOPRIGHT", -4, -3)
	bar:SetSize(250, 24)
	local prev = W.Button(bar, "<", 26, function() self:StepBoss(view, -1) end)
	prev:SetPoint("TOPRIGHT", -31, 0)
	W.Button(bar, ">", 26, function() self:StepBoss(view, 1) end):SetPoint("LEFT", prev, "RIGHT", 5, 0)
	view.sortIndex, view.typeIndex = 1, 0
	local sort = W.Button(bar, sorts[1], 91, function(button, mouse)
		if mouse == "RightButton" and view.sortIndex > 1 then
			view.reverse = not view.reverse
		else
			view.sortIndex = view.sortIndex % #sorts + 1
			view.reverse = false
		end
		local suffix = view.sortIndex == 1 and "" or ((view.sortIndex == 4) ~= view.reverse and " +" or " -")
		button:SetText(sorts[view.sortIndex] .. suffix)
		view:Refresh(false, true)
	end)
	sort:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	sort:SetPoint("RIGHT", prev, "LEFT", -5, 0)
	local all = T("All types", "Все типы", "Alle Arten", "Tous les types")
	local kind = W.Button(bar, all, 110, function(button, mouse)
		view.typeIndex = (view.typeIndex + (mouse == "RightButton" and -1 or 1)) % (#V.GROUPS + 1)
		local group = V.GROUPS[view.typeIndex]
		button:SetText(group and group[2] or all)
		view:Refresh(false, true)
	end)
	kind:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	kind:SetPoint("RIGHT", sort, "LEFT", -5, 0)
	view.typeButton, view.sortButton = kind, sort
	view.title:SetPoint("TOPRIGHT", -284, -6)
end

function B:FilterLoot(view, items)
	local group = V.GROUPS[view.typeIndex]
	if not group then return items end
	local result = {}
	for _, item in ipairs(items) do
		if item[1] == view.revealItem or V.ItemGroup(item[1]) == group[1] then result[#result + 1] = item end
	end
	return result
end

local function decorate(e)
	local id = e.item
	e.favorite = true
	e.onPlainClick = function() B:Overlay(id) end
	if e.chance == 0 then e.right = "—" end
	return e
end

function B:LootRows(view, items, entries)
	if view.sortIndex == 1 then
		V.GroupedEntries(items, entries)
	else
		local sort = view.sortIndex
		for _, item in ipairs(items) do
			local id = item[1]
			if sort == 2 then item.rank = item[2] ~= 0 and math.abs(item[2]) or nil
			elseif sort == 3 then item.rank = ns.ItemMinLevel(id) or ns.ItemLevel[id]
			else item.rank = W.Fold(ns.ItemName(id)) end
		end
		table.sort(items, function(a, b)
			if a.rank == b.rank then return a[1] < b[1] end
			if not a.rank then return false end
			if not b.rank then return true end
			if (sort == 4) ~= view.reverse then return a.rank < b.rank end
			return a.rank > b.rank
		end)
		for _, item in ipairs(items) do
			entries[#entries + 1] = V.ItemEntry(item[1], item[2], item[3])
		end
	end
	for _, e in ipairs(entries) do if e.item then decorate(e) end end
	return entries
end

function B:ToggleFavorite(id)
	local saved = ns.db.favorites
	saved[id] = not saved[id] or nil
	if self.overlay then self:ShowSelection(true) else self.frame.instance:Refresh(true) end
end

function B:Overlay(key)
	self:Remember()
	self:ClearSearch()
	self.recipes = nil
	self.overlay = key
	self:ShowSelection()
end

function B:ShowOverlay(keep)
	local page = self.frame.page
	self.frame.instance:Hide()
	page:Show()
	local rows = {}
	local saved = self.overlay == "saved"
	page.title:SetText(saved and T("Favorites", "Избранное", "Favoriten", "Favoris") or ns.ItemName(self.overlay))
	page.info:SetText(saved and T("Select an item for its sources", "Выберите предмет, чтобы увидеть источники", "Wähle einen Gegenstand für seine Quellen", "Choisissez un objet pour voir ses sources") or T("Where to find it", "Где добыть", "Wo es zu finden ist", "Où le trouver"))
	if saved then
		for id in pairs(ns.db.favorites) do
			local list = V.Sources(id)
			rows[#rows + 1] = decorate(V.ItemEntry(id, nil, { sub2 = list and list[1] and V.SourceText(list[1]) or "" }))
		end
		table.sort(rows, function(a,b) return a.text < b.text end)
	else
		local id = self.overlay
		for _, source in ipairs(V.Sources(id) or {}) do
			local target = source
			local e = decorate(V.ItemEntry(id, source.chance, { sub2 = V.SourceText(source) }))
			e.onPlainClick = function()
				-- (a creature or chest out in the open world, a vendor, a quest giver: a waypoint; a count of
				-- them: nowhere to go)
				if ns.SourceWaypoint(target) or not ns.SourceTarget(target) then
					return
				end
				self:Open(ns.SourceTarget(target))
				if target.kind == "boss" then
					local view = self.frame.instance
					view.revealItem = id
					self:Refresh()
					view.revealItem = nil
					local list = view.list
					local function match(cell) return cell.item == id end
					list:ScrollTo(match, function() list:Flash(match) end)
				end
			end
			rows[#rows + 1] = e
		end
	end
	if #rows == 0 then
		rows[1] = { kind = "text", text = saved and T("Click a star beside an item.", "Нажмите звезду рядом с предметом.", "Klicke auf den Stern neben einem Gegenstand.", "Cliquez sur l'étoile à côté d'un objet.") or ns.L["Where it comes from isn't known"] }
	end
	page.list:SetEntries(rows, keep)
end
