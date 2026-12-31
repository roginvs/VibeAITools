-- VibeProf - Inventory adapter
-- Shared bag iteration and item link parsing.

local VP = _G.VibeProf
local INV = {}
VP.Inventory = INV

function INV.ItemID(link)
  if type(link) ~= "string" then return nil end
  return tonumber((link:match("item:(%d+)")))
end

-- Link parts: itemID, enchantID, gem1, gem2, gem3, gem4.
function INV.LinkParts(link)
  if type(link) ~= "string" then return nil end
  local id, ench, g1, g2, g3, g4 = link:match("item:(%d+):(%-?%d*):(%-?%d*):(%-?%d*):(%-?%d*):(%-?%d*)")
  if not id then return INV.ItemID(link) end
  return tonumber(id), tonumber(ench) or 0, tonumber(g1) or 0, tonumber(g2) or 0, tonumber(g3) or 0, tonumber(g4) or 0
end

function INV.BagSlots() return NUM_BAG_SLOTS or 4 end

-- Call fn(bag, slot, id, count, locked, link) for every occupied bag slot.
-- bags: list of bag ids; default player bags 0..4.
function INV.EachSlot(fn, bags)
  bags = bags or {}
  if #bags == 0 then
    for bag = 0, INV.BagSlots() do bags[#bags + 1] = bag end
  end
  for _, bag in ipairs(bags) do
    local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local id = INV.ItemID(link)
      if id then
        local _, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
        fn(bag, slot, id, tonumber(count) or 1, locked, link)
      end
    end
  end
end

-- itemID -> count in player bags.
function INV.BagCounts()
  local counts = {}
  INV.EachSlot(function(_, _, id, count) counts[id] = (counts[id] or 0) + count end)
  return counts
end

function INV.CursorBusy()
  if CursorHasItem and VP.Safe(CursorHasItem) then return true end
  if GetCursorInfo then
    local kind = VP.Safe(GetCursorInfo)
    if kind then return true end
  end
  return false
end
