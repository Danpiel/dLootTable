-- The addon's text. The English is the key itself: L["Loot"] is "Loot" until a locale file (ruRU.lua)
-- gives it in the player's language.

local _, ns = ...

ns.L = setmetatable({}, {
	__index = function(_, key)
		return key
	end,
})
