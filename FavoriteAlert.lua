-- A starred item in reach: said on screen, in chat and with a sound when the player's loot window has
-- it or the group rolls for it. Off with the setting "favoriteAlert".

local _, ns = ...
local L = ns.L

local AGAIN = 30   -- seconds before the same item is announced again (its corpse, then its roll)
local announced = {}

local function Announce(link, format)
	-- (a secret link can only be shown, not read: nothing to compare with the favorites)
	if type(link) ~= "string" or ns.Secret(link) or ns.db.favoriteAlert == false then
		return
	end
	local item = tonumber(link:match("item:(%d+)"))
	if not item or not (ns.db.favorites and ns.db.favorites[item]) then
		return
	end
	local now = time()
	if announced[item] and now - announced[item] < AGAIN then
		return
	end
	announced[item] = now
	local text = format:format(link)
	ns.Print(text)
	local info = ChatTypeInfo and ChatTypeInfo.RAID_WARNING
	if RaidNotice_AddMessage and RaidWarningFrame and info then
		RaidNotice_AddMessage(RaidWarningFrame, text, info)
	end
	if PlaySound then
		PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
	end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, rollID)
	if not ns.db then
		return
	end
	if event == "START_LOOT_ROLL" then
		Announce(GetLootRollItemLink and GetLootRollItemLink(rollID), L["Roll for a favorite: %s"])
	elseif event == "LOOT_OPENED" then
		for slot = 1, GetNumLootItems and GetNumLootItems() or 0 do
			Announce(GetLootSlotLink and GetLootSlotLink(slot), L["Favorite dropped: %s"])
		end
	end
end)
for _, event in ipairs({ "START_LOOT_ROLL", "LOOT_OPENED" }) do
	pcall(frame.RegisterEvent, frame, event)
end
