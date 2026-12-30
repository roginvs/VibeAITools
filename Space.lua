-- VibeProf - Space
-- Free bag slots and how much space crafted outputs or mail attachments need.

local VP = _G.VibeProf
local SP = {}
VP.Space = SP

-- Fallback stack sizes when item info is not cached yet.
local STACK = {
  [20816] = 20, -- Тонкая медная проволока
  [20817] = 20, -- Бронзовая оправа
  [20963] = 20, -- Мифриловая филигрань
  [21752] = 20, -- Ториевая оправа
  [31079] = 20, -- Переменчивый адамантит
}
local GEM_BAG = 512

function SP.StackSize(id)
  local stack = select(8, VP.Safe(GetItemInfo, id))
  stack = tonumber(stack)
  if stack and stack > 0 then return stack end
  return STACK[id] or 1
end

local function isGem(prof, id)
  local _, _, _, _, _, itemType = VP.Safe(GetItemInfo, id)
  if itemType == "Самоцветы" or itemType == "Gem" then return true end
  -- Uncut and cut gems used by the route are gems; bars and settings are not.
  return prof and prof.gems and prof.gems[id] or false
end

-- Free slots usable for item id. Profession bags count only for items they accept.
function SP.FreeSlots(prof, id)
  if not GetContainerNumFreeSlots then return nil end
  local free = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local n, bagType = VP.Safe(GetContainerNumFreeSlots, bag)
    n = tonumber(n) or 0
    bagType = tonumber(bagType) or 0
    if bag == 0 or bagType == 0 then
      free = free + n
    elseif bagType == GEM_BAG and isGem(prof, id) then
      free = free + n
    end
  end
  return free
end

-- Space left in existing stacks of id in bags 0-4.
function SP.PartialSpace(id)
  local stack = SP.StackSize(id)
  if stack <= 1 then return 0 end
  local space = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = VP.Safe(GetContainerNumSlots, bag) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local iid = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
      if iid == id then
        local _, count = VP.Safe(GetContainerItemInfo, bag, slot)
        count = tonumber(count) or 1
        if count < stack then space = space + (stack - count) end
      end
    end
  end
  return space
end

-- Slots needed to store count more of id.
function SP.SlotsFor(id, count)
  if count <= 0 then return 0 end
  local stack = SP.StackSize(id)
  local left = count - SP.PartialSpace(id)
  if left <= 0 then return 0 end
  return math.ceil(left / stack)
end

-- How many of id fit into free slots plus partial stacks.
function SP.Capacity(prof, id)
  local free = SP.FreeSlots(prof, id)
  if not free then return nil end
  return free * SP.StackSize(id) + SP.PartialSpace(id)
end

-- Crafts of recipe that fit, considering output and slots freed by consumed reagents.
-- Returns max crafts, or nil if free slots are unknown.
function SP.CraftLimit(prof, recipe, want)
  local out = recipe.item
  local free = SP.FreeSlots(prof, out)
  if not free then return nil end
  local cap = free * SP.StackSize(out) + SP.PartialSpace(out)
  -- Each craft consumes reagents; if a reagent stack is emptied, a slot is freed.
  -- Conservative estimate: count slots that become empty after the crafts.
  local best = 0
  for n = 1, math.max(want or 1, 1) do
    local freed = 0
    for _, rg in ipairs(recipe.reagents) do
      local id, per = rg[1], rg[2]
      local have = 0
      local stacks = 0
      for bag = 0, (NUM_BAG_SLOTS or 4) do
        local slots = VP.Safe(GetContainerNumSlots, bag) or 0
        for slot = 1, slots do
          local link = VP.Safe(GetContainerItemLink, bag, slot)
          local iid = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
          if iid == id then
            local _, count = VP.Safe(GetContainerItemInfo, bag, slot)
            have = have + (tonumber(count) or 1)
            stacks = stacks + 1
          end
        end
      end
      if have > 0 and have <= per * n then freed = freed + stacks end
    end
    local needSlots = SP.SlotsFor(out, n)
    if needSlots <= free + freed then best = n else break end
  end
  return best, cap
end
