-- VibeProf - Prices adapter
-- One reader for Auctionator price databases. Policies (buy cap, fast sale, earning)
-- stay in their modules and call these readers.

local VP = _G.VibeProf
local PR = {}
VP.Prices = PR

local function realmKeys()
  local realm = VP.Safe(GetRealmName) or ""
  local faction = VP.Safe(UnitFactionGroup, "player") or ""
  return { realm .. "_" .. faction, realm }
end
PR.RealmKeys = realmKeys

-- Latest Auctionator price by item name (copper per unit), or nil.
function PR.ByName(name)
  local db = _G.AUCTIONATOR_PRICE_DATABASE
  if type(db) ~= "table" or type(name) ~= "string" then return nil end
  for _, k in ipairs(realmKeys()) do
    local t = db[k]
    if type(t) == "table" and type(t[name]) == "number" and t[name] > 0 then return t[name] end
  end
  for _, t in pairs(db) do
    if type(t) == "table" and type(t[name]) == "number" and t[name] > 0 then return t[name] end
  end
  return nil
end

function PR.ByID(prof, id)
  return PR.ByName(VP.Planner.ItemName(prof, id))
end

-- Auctionator mean-price samples for an item name, or nil.
function PR.MeanSamples(name)
  local db = _G.AUCTIONATOR_MEAN_PRICE_DATABASE
  if type(db) ~= "table" or type(name) ~= "string" then return nil end
  for _, k in ipairs(realmKeys()) do
    local t = db[k]
    if type(t) == "table" and type(t[name]) == "table" then return t[name] end
  end
  for _, t in pairs(db) do
    if type(t) == "table" and type(t[name]) == "table" then return t[name] end
  end
  return nil
end

function PR.Median(values)
  if #values == 0 then return nil end
  table.sort(values)
  local n = #values
  if n % 2 == 1 then return values[(n + 1) / 2] end
  return (values[n / 2] + values[n / 2 + 1]) / 2
end
