-- What reagents cost: the auction house's price from Auctionator (its API) or, without it,
-- MasterCrafter Forever (its saved prices: it has no API of its own), and what vendors ask (the
-- data's vendors, else what Auctionator or MasterCrafter saw at a merchant). Read when a recipe's
-- page is drawn; nothing is kept.

local _, ns = ...
local L = ns.L

local Prices = {}
ns.Prices = Prices

local CALLER = "dLootTable"
local DAY = 86400
-- (MasterCrafter's own default: the average of what it saw in the last two weeks)
local MASTER_CRAFTER_DAYS = 14

local function AuctionatorAPI()
	local addon = _G.Auctionator
	return type(addon) == "table" and type(addon.API) == "table" and addon.API.v1 or nil
end

-- fn(...) when it's a function that returns a number, else nil (another addon's API: its errors
-- stay out of ours).
local function Number(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, value = pcall(fn, ...)
	if ok and type(value) == "number" then
		return value
	end
	return nil
end

local function MasterCrafter()
	local db = _G.MasterCrafterForeverDB
	return type(db) == "table" and db or nil
end

-- MasterCrafter's own price: the average of its samples of the last two weeks, or its last one;
-- copper and how many days old.
local function MasterCrafterAuction(id)
	local db = MasterCrafter()
	local entry = db and type(db.prices) == "table" and db.prices[id]
	local samples = type(entry) == "table" and type(entry.h) == "table" and entry.h
	if not samples or #samples == 0 then
		return nil
	end
	local now = time()
	local sum, n, newest = 0, 0, nil
	for _, sample in ipairs(samples) do
		if type(sample) == "table" and type(sample.a) == "number" and type(sample.t) == "number"
			and now - sample.t <= MASTER_CRAFTER_DAYS * DAY then
			sum, n = sum + sample.a, n + 1
			newest = math.max(newest or 0, sample.t)
		end
	end
	if n > 0 then
		return sum / n, math.max(0, math.floor((now - newest) / DAY))
	end
	local last = samples[#samples]
	if type(last) == "table" and type(last.a) == "number" and last.a > 0 then
		return last.a, type(last.t) == "number" and math.max(0, math.floor((now - last.t) / DAY)) or nil
	end
	return nil
end

-- Auctionator's price: copper and how many days old (nil when not known).
local function AuctionatorAuction(id)
	local api = AuctionatorAPI()
	local price = api and Number(api.GetAuctionPriceByItemID, CALLER, id)
	if price and price > 0 then
		return price, Number(api.GetAuctionAgeByItemID, CALLER, id)
	end
	return nil
end

-- The auction house's price of an item: copper, where it's from ("Auctionator", "MasterCrafter")
-- and how many days old it is (nil when not known); nil when neither addon has it.
function Prices.Auction(id)
	local price, age = AuctionatorAuction(id)
	if price then
		return price, "Auctionator", age
	end
	price, age = MasterCrafterAuction(id)
	if price and price > 0 then
		return price, "MasterCrafter", age
	end
	return nil
end

local function VendorPrices(id)
	local out = {}
	local price = ns.VendorPrices and ns.VendorPrices[id]
	if price then
		out[#out + 1] = { price, "data" }
	end
	local api = AuctionatorAPI()
	price = api and Number(api.GetVendorPriceByItemID, CALLER, id)
	if price and price > 0 then
		out[#out + 1] = { price, "Auctionator" }
	end
	local db = MasterCrafter()
	price = db and type(db.vendor) == "table" and db.vendor[id]
	if type(price) == "number" and price > 0 then
		out[#out + 1] = { price, "MasterCrafter" }
	end
	return out
end

-- What a vendor asks for an item: copper and where that's known from ("data": EG Link's vendors,
-- "Auctionator", "MasterCrafter"); nil when no vendor is known to sell it.
function Prices.Vendor(id)
	local first = VendorPrices(id)[1]
	if first then
		return first[1], first[2]
	end
	return nil
end

-- Every price known for an item, for its tooltip: { { label, copper, age in days or nil }, ... }.
function Prices.All(id)
	local out = {}
	for _, price in ipairs(VendorPrices(id)) do
		out[#out + 1] = { price[2] == "data" and L["Vendor"] or L["Vendor (%s)"]:format(price[2]), price[1] }
	end
	local price, age = AuctionatorAuction(id)
	if price then
		out[#out + 1] = { "Auctionator", price, age }
	end
	price, age = MasterCrafterAuction(id)
	if price and price > 0 then
		out[#out + 1] = { "MasterCrafter", price, age }
	end
	return out
end

-- A reagent's price as the recipe page counts it: the cheaper of a vendor's and the auction
-- house's. copper, "vendor" or "auction", the price's source, its age in days; nil when neither
-- is known.
function Prices.Reagent(id)
	local vendor, vendorFrom = Prices.Vendor(id)
	local auction, auctionFrom, age = Prices.Auction(id)
	if vendor and (not auction or vendor <= auction) then
		return vendor, "vendor", vendorFrom
	elseif auction then
		return auction, "auction", auctionFrom, age
	end
	return nil
end

-- Which price addons are there: "Auctionator", "MasterCrafter", both ("Auctionator, MasterCrafter")
-- or nil.
function Prices.Addons()
	local names = {}
	if AuctionatorAPI() then
		names[#names + 1] = "Auctionator"
	end
	if MasterCrafter() then
		names[#names + 1] = "MasterCrafter"
	end
	return #names > 0 and table.concat(names, ", ") or nil
end

-- Where a price is from, in a few words: "vendor", "Auctionator, 2 days ago", "MasterCrafter, today".
function Prices.SourceText(kind, from, age)
	if kind == "vendor" then
		return L["vendor"]
	end
	if age == nil then
		return from
	elseif age < 1 then
		return L["%s, today"]:format(from)
	end
	return L["%s, %d d. ago"]:format(from, age)
end
