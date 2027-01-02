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
      local iid = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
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
          local iid = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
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


-- Automatic storage of jewelcrafting items in the bag holding the profession tool.
do
local B = {}
VP.Bags = B
B.THROTTLE = 0.15

local frame = CreateFrame("Frame", "VibeProfBagsUpdater", UIParent)
B.frame = frame
frame:Hide()
local elapsedTotal = 0
local function now()
  if GetTime then return GetTime() end
  return elapsedTotal
end
local function yes(v) return v ~= nil and v ~= false and v ~= 0 end

local function profession()
  local db = VP.InitDB()
  return VP.Modes.Profession()
end

function B.Enabled()
  return VP.InitDB().autoBags ~= false
end

function B.EvictEnabled()
  return VP.InitDB().autoBagsEvict == true
end

local function isProfBag(bag)
  if not bag or bag == 0 or not GetContainerNumFreeSlots then return false end
  local _, family = VP.Safe(GetContainerNumFreeSlots, bag)
  return (tonumber(family) or 0) ~= 0
end
B.IsProfessionBag = isProfBag

local EXTRA = {
  [20815] = true, [36923] = true, [42225] = true, [42154] = true, [41596] = true,
}
function B.Items(prof)
  prof = prof or profession()
  local set = {}
  if not prof then return set end
  for id in pairs(prof.items or {}) do set[id] = true end
  for _, r in pairs(prof.recipes or {}) do
    if r.item then set[r.item] = true end
    if r.design then set[r.design] = true end
    for _, rg in ipairs(r.reagents or {}) do set[rg[1]] = true end
  end
  for id in pairs(prof.vendorReagents or {}) do set[id] = true end
  for id in pairs(prof.protectedItems or {}) do set[id] = true end
  for id in pairs(prof.reserve or {}) do set[id] = true end
  for id in pairs(prof.crafted or {}) do set[id] = true end
  if prof.finish then
    local f = prof.finish
    if f.questItem then set[f.questItem] = true end
    if f.token then set[f.token] = true end
    if f.eye then
      if f.eye.design then set[f.eye.design] = true end
      if f.eye.gem then set[f.eye.gem] = true end
    end
  end
  if prof.key == "jc" then
    for id in pairs(EXTRA) do set[id] = true end
    if VP.Sell and VP.Sell.Protected then
      for id in pairs(VP.Sell.Protected(prof)) do set[id] = true end
    end
  end
  if prof.tool then set[prof.tool] = true end
  -- Never move enchanting items (dusts, rods, vellums) into the jewelcrafting bag.
  local ench = VP.professions and VP.professions.ench
  if prof.key == "jc" and ench then
    for id in pairs(ench.items or {}) do set[id] = nil end
    for _, r in pairs(ench.recipes or {}) do
      if r.item then set[r.item] = nil end
      for _, rg in ipairs(r.reagents or {}) do set[rg[1]] = nil end
    end
    for _, r in ipairs(ench.rods or {}) do set[r.item] = nil end
    for _, t in pairs(ench.vellum or {}) do for _, id in pairs(t) do set[id] = nil end end
  end
  return set
end

-- 0.13.14: The highest-tier runed rod marks the enchanting bag; other rods follow it.
local ENCH_RODS = {
  [6217] = true, [6218] = true, [6338] = true, [6339] = true,
  [11128] = true, [11130] = true, [11144] = true, [11145] = true,
  [16206] = true, [16207] = true, [25843] = true, [22461] = true,
  [25844] = true, [22462] = true, [25845] = true, [22463] = true,
  [41741] = true, [44451] = true, [41745] = true, [44452] = true,
}
local ROD_RANK = {
  [6218] = 1,   -- Runed Copper Rod
  [6339] = 2,   -- Runed Silver Rod
  [11130] = 3,  -- Runed Golden Rod
  [11145] = 4,  -- Runed Truesilver Rod
  [16207] = 5,  -- Runed Arcanite Rod
  [22461] = 6,  -- Runed Fel Iron Rod
  [22462] = 7,  -- Runed Adamantite Rod
  [22463] = 8,  -- Runed Eternium Rod
  [44451] = 9,  -- Runed Cobalt Rod
  [44452] = 10, -- Runed Titanium Rod
}

local function isEnchRod(id)
  if not id then return false end
  if ENCH_RODS[id] then return true end
  local ench = VP.professions and VP.professions.ench
  if ench and ench.rods then
    for _, r in ipairs(ench.rods) do if r.item == id then return true end end
  end
  return false
end
B.IsEnchRod = isEnchRod

local function isScrollName(name)
  if type(name) ~= "string" then return false end
  return name:sub(1, #"Свиток чар") == "Свиток чар" or name:sub(1, #"Scroll of Enchant") == "Scroll of Enchant"
end

function B.EnchItems()
  local set = {}
  for id in pairs(ENCH_RODS) do set[id] = true end
  local ench = VP.professions and VP.professions.ench
  if ench then
    for id in pairs(ench.items or {}) do set[id] = true end
    for _, r in ipairs(ench.rods or {}) do if r.item then set[r.item] = true end end
    for _, t in pairs(ench.vellum or {}) do for _, id in pairs(t) do set[id] = true end end
    for _, r in pairs(ench.recipes or {}) do
      if r.item then set[r.item] = true end
      for _, rg in ipairs(r.reagents or {}) do set[rg[1]] = true end
    end
    for _, sc in pairs(ench.scrolls or {}) do
      if sc.item then set[sc.item] = true end
      for _, rg in ipairs(sc.reagents or {}) do set[rg[1]] = true end
    end
  end
  if VP.Earn and VP.Earn.Enchanting then
    for id in pairs(VP.Earn.Enchanting) do set[id] = true end
  end
  return set
end

local function isSlotEnch(s, enchSet)
  if not s or not s.id then return false end
  if enchSet[s.id] then return true end
  local name = VP.Safe(GetItemInfo, s.id)
  if not name and s.link then name = s.link:match("%[(.-)%]") end
  return isScrollName(name)
end

local function cursorBusy()
  if CursorHasItem and yes(VP.Safe(CursorHasItem)) then return true end
  if GetCursorInfo then
    local kind = VP.Safe(GetCursorInfo)
    if kind ~= nil then return true end
  end
  if SpellIsTargeting and yes(VP.Safe(SpellIsTargeting)) then return true end
  return false
end
B.CursorBusy = cursorBusy

local function readSlot(bag, slot)
  local texture, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
  local link = VP.Safe(GetContainerItemLink, bag, slot)
  local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
  local s = { bag = bag, slot = slot, id = id, link = type(link) == "string" and link or nil,
    count = tonumber(count) or 0, locked = yes(locked) }
  if id then
    if s.count <= 0 then s.count = 1 end
  elseif (type(link) == "string" and link ~= "") or texture then
    s.occupied = true -- unknown item: never overwrite it
  end
  return s
end

local function empty(s) return s and not s.id and not s.occupied and not s.locked end

local function band(a, b)
  local result, bit = 0, 1
  while a > 0 and b > 0 do
    if a % 2 == 1 and b % 2 == 1 then result = result + bit end
    a, b, bit = math.floor(a / 2), math.floor(b / 2), bit * 2
  end
  return result
end

local function accepts(prof, bag, id)
  if bag == 0 or not GetContainerNumFreeSlots then return true end
  local _, family = VP.Safe(GetContainerNumFreeSlots, bag)
  family = tonumber(family) or 0
  if family == 0 then return true end
  if GetItemFamily then
    local itemFamily = tonumber((VP.Safe(GetItemFamily, id)))
    if itemFamily and itemFamily > 0 then return band(itemFamily, family) ~= 0 end
  end
  local _, _, _, _, _, itemType, subType = VP.Safe(GetItemInfo, id)
  local kind = 0
  if itemType == "Самоцветы" or itemType == "Gem" or (prof and prof.gems and prof.gems[id]) then
    kind = 512
  elseif subType == "Металл и камень" or subType == "Metal & Stone" then kind = 1024
  elseif subType == "Трава" or subType == "Herb" then kind = 32
  elseif subType == "Кожа" or subType == "Leather" then kind = 8
  elseif subType == "Зачаровывание" or subType == "Enchanting" then kind = 64
  elseif subType == "Инженерное дело" or subType == "Parts" or subType == "Devices"
      or subType == "Explosives" then kind = 128
  end
  return kind ~= 0 and band(kind, family) ~= 0
end

local function snapshot()
  local state = { bags = {}, order = {} }
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local n = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    state.bags[bag] = {}
    state.order[#state.order + 1] = bag
    for slot = 1, n do state.bags[bag][slot] = readSlot(bag, slot) end
  end
  return state
end

local function variant(s)
  if not s.link then return tostring(s.id) end
  local v = s.link:match("|H(item:[^|]+)|h") or s.link
  return v
end

local function compatible(a, b)
  return a.id and b.id and a.id == b.id and variant(a) == variant(b)
end

local function nextMoveFor(state, prof, target, belongsFn, keepFn, profKey, avoidBag)
  local sources = {}
  for _, bag in ipairs(state.order) do
    -- Never pull items out of a profession bag (gem/mining/herb/etc., bagType ~= 0).
    if bag ~= target and not isProfBag(bag) then
      for _, s in ipairs(state.bags[bag]) do
        if s.id and belongsFn(s) and accepts(prof, target, s.id) then
          sources[#sources + 1] = s
        end
      end
    end
  end
  local dest = state.bags[target]
  local function move(a, b, kind, amount)
    return { fromBag = a.bag, fromSlot = a.slot, toBag = b.bag, toSlot = b.slot,
      id = a.id, count = a.count, amount = amount or a.count, kind = kind,
      targetBag = target, targetId = b.id, targetCount = b.count, profKey = profKey }
  end

  -- 1. Merge into existing partial stacks first.
  for _, a in ipairs(sources) do
    if not a.locked then
      local stack = SP.StackSize(a.id)
      if stack > 1 then
        local partial
        for _, b in ipairs(dest) do
          if not b.locked and compatible(a, b) and b.count < stack then
            if b.count + a.count <= stack then return move(a, b, "merge"), { target = target } end
            if not partial then partial = b end
          end
        end
        if partial and SplitContainerItem then
          return move(a, partial, "split", stack - partial.count), { target = target }
        end
      end
    end
  end

  -- 2. Then free slots.
  for _, a in ipairs(sources) do
    if not a.locked then
      for _, b in ipairs(dest) do
        if empty(b) then return move(a, b, "move"), { target = target } end
      end
    end
  end

  if #sources == 0 then return nil, { target = target } end

  -- Locked items may be released shortly; do not evict anything while waiting.
  for _, a in ipairs(sources) do
    if a.locked then return nil, { target = target, waiting = true } end
  end
  for _, b in ipairs(dest) do
    if b.locked then return nil, { target = target, waiting = true } end
  end

  -- 3. Make room by moving a non-profession item into a free slot elsewhere.
  -- Never touch profession bags (bagType ~= 0).
  if not B.EvictEnabled() or isProfBag(target) then
    local anyFree = false
    for _, bag in ipairs(state.order) do
      if bag ~= target and not isProfBag(bag) then
        for _, b in ipairs(state.bags[bag]) do
          if empty(b) then anyFree = true; break end
        end
        if anyFree then break end
      end
    end
    if not anyFree then return nil, { target = target, full = true } end
    return nil, { target = target, targetFull = true }
  end
  -- Prefer non-equipment items and preserve equipment as long as possible.
  local candidates = {}
  for _, s in ipairs(dest) do
    if s.id and not keepFn(s) and not s.locked then
      local _, _, _, _, _, itemType, _, _, equipLoc = VP.Safe(GetItemInfo, s.id)
      local gear = itemType == "Доспехи" or itemType == "Armor" or itemType == "Оружие"
        or itemType == "Weapon" or (type(equipLoc) == "string" and equipLoc ~= "")
      candidates[#candidates + 1] = { s = s, priority = gear and 2 or 1 }
    end
  end
  -- Prefer non-profession bags that are not the other profession's kit bag.
  local bagPasses = avoidBag and { false, true } or { true }
  for _, allowAvoid in ipairs(bagPasses) do
    for priority = 1, 2 do
      for _, c in ipairs(candidates) do
        if c.priority == priority then
          for _, bag in ipairs(state.order) do
            if bag ~= target and not isProfBag(bag) and (allowAvoid or bag ~= avoidBag) then
              for _, b in ipairs(state.bags[bag]) do
                if empty(b) and accepts(prof, bag, c.s.id) then
                  return move(c.s, b, "evict"), { target = target }
                end
              end
            end
          end
        end
      end
    end
  end
  return nil, { target = target, full = true }
end

local function nextMove(state, prof, items)
  local jc = VP.professions and VP.professions.jc or prof
  local ench = VP.professions and VP.professions.ench
  local jcTool = jc and jc.tool
  local toolOwners, toolBags, extra = {}, {}, {}
  for _, key in ipairs(VP.profOrder) do
    local registered = VP.professions[key]
    if registered.tool then toolOwners[registered.tool] = registered end
  end
  local jcBag, enchBag, keyRod
  local best = 0
  for _, bag in ipairs(state.order) do
    for _, s in ipairs(state.bags[bag]) do
      if not jcBag and jcTool and s.id == jcTool then jcBag = bag end
      local owner = s.id and toolOwners[s.id]
      if owner and not toolBags[owner.key] then toolBags[owner.key] = bag end
      local rank = s.id and ROD_RANK[s.id] or 0
      if rank > best then best, keyRod, enchBag = rank, s.id, bag end
    end
  end
  -- Before the first runed rod is made, an unruned rod still marks a bag, as before.
  if not enchBag then
    for _, bag in ipairs(state.order) do
      for _, s in ipairs(state.bags[bag]) do
        if not enchBag and isEnchRod(s.id) then keyRod, enchBag = s.id, bag end
      end
    end
  end
  local function isKey(id)
    return id ~= nil and (id == keyRod or toolOwners[id] ~= nil)
  end
  for _, key in ipairs(VP.profOrder) do
    if key ~= "jc" and key ~= "ench" and toolBags[key] then
      extra[#extra + 1] = { prof = VP.professions[key], bag = toolBags[key] }
    end
  end
  if not jcBag and not enchBag and #extra == 0 then return nil, { reason = "no kit" } end

  local jcSet = jcBag and (prof == jc and items or B.Items(jc)) or nil
  local enchSet = enchBag and B.EnchItems() or nil

  if #extra > 0 then
    local targets = {}
    local function group(bag, pr, key, set, enchanted)
      if not bag then return end
      local g = targets[bag]
      if not g then g = { prof = pr, key = key, sets = {} }; targets[bag] = g end
      g.sets[#g.sets + 1] = { items = set, enchanted = enchanted }
    end
    group(jcBag, jc, "jc", jcSet)
    group(enchBag, ench, "ench", enchSet, true)
    for _, entry in ipairs(extra) do group(entry.bag, entry.prof, entry.prof.key, B.Items(entry.prof)) end
    local function matches(g, slot)
      for _, set in ipairs(g.sets) do
        if set.enchanted and isSlotEnch(slot, set.items) or (not set.enchanted and set.items[slot.id]) then return true end
      end
      return false
    end
    local info = {}
    for _, bag in ipairs(state.order) do
      local g = targets[bag]
      if g then
        local function belongs(slot)
          if isKey(slot.id) or not matches(g, slot) then return false end
          -- Shared reagents stay in place; tools in one bag share the union.
          for other, og in pairs(targets) do
            if other ~= bag and matches(og, slot) then return false end
          end
          return true
        end
        local function keep(slot) return isKey(slot.id) or matches(g, slot) end
        local avoid
        for other in pairs(targets) do if other ~= bag then avoid = other; break end end
        local move, why = nextMoveFor(state, g.prof, bag, belongs, keep, g.key, avoid)
        if move then return move, why end
        if not info.target then info = why or info end
      end
    end
    return nil, info
  end

  -- Both JC/EN tools in one bag: the original shared-bag behavior.
  if jcBag and enchBag and jcBag == enchBag then
    local function both(s)
      return not isKey(s.id) and ((jcSet[s.id] == true) or isSlotEnch(s, enchSet))
    end
    local function bothKeep(s)
      return isKey(s.id) or (jcSet[s.id] == true) or isSlotEnch(s, enchSet)
    end
    return nextMoveFor(state, jc, jcBag, both, bothKeep, "jc", nil)
  end

  local bestInfo = {}
  if jcBag then
    local function jcBelongs(s)
      if isKey(s.id) then return false end -- never move the key item
      if not jcSet[s.id] then return false end
      if enchSet and isSlotEnch(s, enchSet) then return false end -- shared item stays put
      return true
    end
    local function jcKeep(s)
      if isKey(s.id) then return true end
      if jcSet[s.id] then return true end
      return false
    end
    local m, info = nextMoveFor(state, jc, jcBag, jcBelongs, jcKeep, "jc", enchBag)
    if m then return m, info end
    bestInfo = info or bestInfo
  end

  if enchBag then
    local function enchBelongs(s)
      if isKey(s.id) then return false end -- never move the key item
      if not isSlotEnch(s, enchSet) then return false end
      if jcSet and jcSet[s.id] then return false end -- shared item stays put
      return true
    end
    local function enchKeep(s)
      if isKey(s.id) then return true end
      if isSlotEnch(s, enchSet) then return true end
      return false
    end
    local m, info = nextMoveFor(state, ench or prof, enchBag, enchBelongs, enchKeep, "ench", jcBag)
    if m then return m, info end
    if not bestInfo.target then bestInfo = info or bestInfo end
  end

  return nil, bestInfo
end

local function apply(state, m)
  local a = state.bags[m.fromBag][m.fromSlot]
  local b = state.bags[m.toBag][m.toSlot]
  if m.kind == "merge" or m.kind == "split" then
    b.count = b.count + m.amount
  else
    state.bags[m.toBag][m.toSlot] = { bag = b.bag, slot = b.slot, id = a.id, link = a.link,
      count = m.amount, locked = false }
  end
  if m.amount >= a.count then
    state.bags[m.fromBag][m.fromSlot] = { bag = a.bag, slot = a.slot, count = 0, locked = false }
  else
    a.count = a.count - m.amount
  end
end

-- Read-only plan: current layout in, ordered list of moves out.
function B.Plan()
  local prof = profession()
  local state = snapshot()
  local items = B.Items(prof)
  local moves, info = {}, {}
  for _ = 1, 300 do
    local m
    m, info = nextMove(state, prof, items)
    if not m then break end
    moves[#moves + 1] = m
    apply(state, m)
  end
  return moves, info
end

function B.NextMove()
  local prof = profession()
  return nextMove(snapshot(), prof, B.Items(prof))
end

local pauseUntil = 0
local lastAction = -100
local inflight
local running, manual = false, false
local failures = 0
local moving = false
local movedInPass = false
B.full = false

function B.Pause(seconds)
  if VP.InGroupInstance() then return end
  local untilTime = now() + (seconds or 0.75)
  if untilTime > pauseUntil then pauseUntil = untilTime end
  if B.Enabled() or manual then
    running = true
    frame:Show()
  end
end

local function blocked()
  if InCombatLockdown and InCombatLockdown() then return "combat" end
  if VP.InCombat and VP.InCombat() then return "combat" end
  if IsInInstance then
    local inside = IsInInstance()
    if yes(inside) then return "instance" end
  end
  if VP.IsActive and not VP.IsActive() then return "inactive" end
  if not VP.Modes.Allowed() then return "group" end
  if not PickupContainerItem then return "api" end
  if cursorBusy() then return "cursor" end
  local M, A = VP.Mail, VP.Auction
  if M and M.OpenAllRunning and M.OpenAllRunning() then return "mail" end
  if M and M.HasPending and M.HasPending() then return "mail" end
  if A then
    if A.buying or A.posting then return "auction" end
    if A.IsOpen and A.IsOpen() then
      -- Price scans do not move items; do not let an abandoned scan stop sorting.
      if A.sell and (A.sell.waiting or A.sell.queued) and A.sell.at
          and now() - A.sell.at < 3 then return "auction" end
    end
  end
  if GetAuctionSellItemInfo and VP.Safe(GetAuctionSellItemInfo) then return "auction" end
  if M and M.IsOpen and M.IsOpen() and GetSendMailItem then
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
      if VP.Safe(GetSendMailItem, i) then return "mail" end
    end
  end
  if TradeFrame and TradeFrame:IsShown() then return "trade" end
  if VP.Planner and VP.Planner.BankIsOpen and VP.Planner.BankIsOpen() then return "bank" end
  if VP.Sell and VP.Sell.HoldSorting and VP.Sell.HoldSorting() then return "selling" end
  if now() < pauseUntil then return "pause" end
  return nil
end
B.Blocked = blocked

local function anyLocked()
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local n = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    for slot = 1, n do
      local _, _, locked = VP.Safe(GetContainerItemInfo, bag, slot)
      if yes(locked) then return true end
    end
  end
  return false
end

local function stop()
  running = false
  manual = false
  frame:Hide()
end

local function warnFull()
  if not B.full then
    B.full = true
    local text = VP.Sell.FullBagsText(VP.plan)
    VP.Print(text)
    if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint(text) end
    if VP.RequestUpdate then VP.RequestUpdate() end
  end
end

local function execute(m)
  if blocked() or anyLocked() then return false end
  local a, b = readSlot(m.fromBag, m.fromSlot), readSlot(m.toBag, m.toSlot)
  if a.id ~= m.id or a.count ~= m.count or a.locked or b.locked then return false end
  if m.kind == "merge" or m.kind == "split" then
    if b.id ~= m.id or b.count ~= m.targetCount or b.count + m.amount > SP.StackSize(m.id) then return false end
  elseif not empty(b) then
    return false
  end

  moving = true
  local ok, err = pcall(function()
    if m.kind == "split" then
      SplitContainerItem(m.fromBag, m.fromSlot, m.amount)
    else
      PickupContainerItem(m.fromBag, m.fromSlot)
    end
  end)
  if not ok then
    moving = false
    error(err, 0)
  end

  local held = cursorBusy()
  if held then
    local kind, cursorId
    if GetCursorInfo then kind, cursorId = VP.Safe(GetCursorInfo) end
    local ours = not GetCursorInfo or (kind == "item" and tonumber(cursorId) == m.id)
    if ours then
      local current = readSlot(m.toBag, m.toSlot)
      local valid
      if m.kind == "merge" or m.kind == "split" then
        valid = current.id == m.id and not current.locked
          and current.count + m.amount <= SP.StackSize(m.id)
      else
        valid = empty(current)
      end
      local unsafe = (VP.InCombat and VP.InCombat()) or false
      if IsInInstance then
        local inside = IsInInstance()
        if yes(inside) then unsafe = true end
      end
      if valid and not unsafe then
        pcall(PickupContainerItem, m.toBag, m.toSlot)
      end
      -- Return only the item this pass picked up.
      if cursorBusy() then
        local k, id
        if GetCursorInfo then k, id = VP.Safe(GetCursorInfo) end
        if not GetCursorInfo or (k == "item" and tonumber(id) == m.id) then
          pcall(PickupContainerItem, m.fromBag, m.fromSlot)
        end
      end
    end
  end
  moving = false
  lastAction = now()
  inflight = { move = m, at = now(), linkA = a.link, linkB = b.link }
  local prof = profession()
  local itemName = (VP.Planner and VP.Planner.ItemName and prof and VP.Planner.ItemName(prof, m.id))
    or (a.link and a.link:match("%[(.-)%]")) or ("#" .. tostring(m.id))
  if VP.Debug and VP.Debug.Add then
    VP.Debug.Add("сумки (" .. tostring(m.kind) .. "): " .. tostring(itemName) .. " x" .. tostring(m.amount)
      .. " (сумка " .. tostring(m.fromBag) .. " -> " .. tostring(m.toBag) .. ")")
  end
  if VP.UI and VP.UI.ShowHint then
    local where = m.profKey == "ench" and "в сумке с жезлом" or m.profKey == "bs" and "в сумке с кузнечным молотом" or "в сумке с набором"
    local whereTo = m.profKey == "ench" and "в сумку с жезлом" or m.profKey == "bs" and "в сумку с кузнечным молотом" or "в сумку с набором"
    if m.kind == "evict" then
      VP.UI.ShowHint("Освобождаю место " .. where .. ": переношу " .. tostring(itemName) .. " x" .. tostring(m.amount))
    else
      VP.UI.ShowHint("Перекладываю " .. whereTo .. ": " .. tostring(itemName) .. " x" .. tostring(m.amount))
    end
  end
  return true
end

local function changed(p)
  local m = p.move
  local a, b = readSlot(m.fromBag, m.fromSlot), readSlot(m.toBag, m.toSlot)
  return a.id ~= m.id or a.count ~= m.count or b.id ~= m.targetId or b.count ~= m.targetCount
end

function B.Tick()
  if not running then return end
  if VP.InGroupInstance() then frame:Hide(); return end
  if not manual and not B.Enabled() then stop(); return end
  local t = now()
  if t - lastAction < B.THROTTLE - 0.000001 then return end

  if inflight then
    local p = inflight
    local a = readSlot(p.move.fromBag, p.move.fromSlot)
    local b = readSlot(p.move.toBag, p.move.toSlot)
    if a.locked or b.locked or anyLocked() then return end
    if not changed(p) then
      if t - p.at < 1.5 then return end
      failures = failures + 1
      inflight = nil
      if failures >= 3 then
        B.failed = true
        B.failedAt = t
        stop()
        if VP.RequestUpdate then VP.RequestUpdate() end
        return
      end
    else
      failures = 0
      inflight = nil
    end
  end

  if blocked() or anyLocked() then return end
  local m, info = B.NextMove()
  if not m then
    if info and info.waiting then return end
    if info and info.full then
      warnFull()
    elseif B.full then
      B.full = false
      if VP.RequestUpdate then VP.RequestUpdate() end
    end
    stop()
    if movedInPass and VP.RequestUpdate then VP.RequestUpdate() end
    movedInPass = false
    return
  end
  if execute(m) then movedInPass = true end
end

-- Start a pass. The window button is an explicit manual pass and also works
-- when automatic sorting is disabled.
function B.Start(isManual)
  if not isManual and VP.InGroupInstance() then return false end
  if not isManual and not B.Enabled() then return false end
  if isManual then
    manual = true
    failures = 0
    B.failed = nil
    -- Respect safety conditions immediately and tell the player why nothing moved.
    local why = blocked()
    if why and why ~= "pause" then
      local messages = {
        combat = "Дождись окончания боя, затем разложи ювелирку",
        instance = "Выйди из подземелья или рейда, затем разложи ювелирку",
        inactive = "Сейчас нельзя перекладывать предметы",
        cursor = "Сначала положи предмет из курсора в сумку",
        mail = "Дождись окончания работы с почтой, затем разложи ювелирку",
        auction = "Дождись окончания операции на аукционе, затем разложи ювелирку",
        bank = "Закрой банк, затем разложи ювелирку",
        trade = "Заверши обмен, затем разложи ювелирку",
        api = "Перекладывание предметов недоступно",
      }
      local msg = messages[why] or "Сейчас нельзя перекладывать предметы"
      if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint(msg) end
      manual = false
      return false, msg
    end
  end
  running = true
  frame:Show()
  return true
end

function B.SetEnabled(on)
  VP.InitDB().autoBags = on and true or false
  if on then
    B.failed = nil
    B.Start(false)
  else
    stop()
    B.full = false
  end
end

function B.SetEvict(on)
  VP.InitDB().autoBagsEvict = on and true or false
  if on and B.Enabled() then
    B.failed = nil
    B.Start(false)
  end
end

-- Only idle launcher states may use this: the click just shows where to go.
function B.CanOrganizeOnClick(d)
  if not d or d.click ~= "window" or d.openJC or d.useDesign then return false end
  if not B.Enabled() or B.failed then return false end
  if blocked() or inflight or anyLocked() then return false end
  return B.NextMove() ~= nil
end

function B.OnClick(d)
  if not B.CanOrganizeOnClick(d) then return false end
  B.Start(false)
  B.Tick()
  return true
end

frame:SetScript("OnUpdate", function(self, elapsed)
  if VP.InGroupInstance() then self:Hide(); return end
  elapsedTotal = elapsedTotal + (elapsed or 0)
  self.acc = (self.acc or 0) + (elapsed or 0)
  if self.acc < B.THROTTLE - 0.000001 then return end
  self.acc = 0
  local ok, err = pcall(B.Tick)
  if not ok then
    stop()
    if VP.RecordError then VP.RecordError("сортировка сумок", err) end
  end
end)

-- Independent watchdog: recover if another addon or the game misses an update.
local watchdog = CreateFrame("Frame", "VibeProfBagsWatchdog", UIParent)
B.watchdog = watchdog
local watchElapsed = 0
watchdog:SetScript("OnUpdate", function(self, elapsed)
  watchElapsed = watchElapsed + (elapsed or 0)
  if watchElapsed < 2 then return end
  watchElapsed = 0
  if running or not B.Enabled() then return end
  local ok, err = pcall(function()
    if blocked() then return end
    if B.failed then
      if now() - (B.failedAt or 0) < 10 then return end
      B.failed = nil
      failures = 0
    end
    if B.NextMove() then
      running = true
      frame:Show()
    elseif B.full then
      B.Start(false)
    end
  end)
  if not ok then
    -- Stop the watchdog too, avoiding repeated error messages.
    watchdog:Hide()
    if VP.RecordError then VP.RecordError("сортировка сумок", err) end
  end
end)
watchdog:Show()

-- BAG_UPDATE also fires when another addon, such as Postal, takes mail.
VP.On("BAG_UPDATE", function(_, bag)
  if VP.InGroupInstance() then return end
  if type(bag) == "number" and (bag < 0 or bag > (NUM_BAG_SLOTS or 4)) then return end
  if not B.Enabled() and not manual then return end
  if not moving and not inflight then
    -- Let a burst of loot or mail from other addons settle.
    local t = now() + 0.5
    if t > pauseUntil then pauseUntil = t end
    if not running then
      failures = 0
      B.failed = nil
    end
  end
  running = true
  frame:Show()
end)

VP.On("ITEM_LOCK_CHANGED", function()
  if VP.InGroupInstance() then return end
  if running then frame:Show() end
end)

for _, ev in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
  "ZONE_CHANGED_NEW_AREA", "MAIL_CLOSED", "MERCHANT_CLOSED", "AUCTION_HOUSE_CLOSED",
  "BANKFRAME_CLOSED", "TRADE_CLOSED", "LOOT_CLOSED" }) do
  VP.On(ev, function()
    if VP.InGroupInstance() then
      manual = false
      frame:Hide()
      if watchdog:IsShown() then
        watchdog.pausedInInstance = true
        watchdog:Hide()
      end
      return
    end
    if watchdog.pausedInInstance then
      watchdog.pausedInInstance = nil
      watchdog:Show()
    end
    if B.Enabled() or manual then
      running = true
      frame:Show()
    end
  end)
end

-- Pause after inventory operations by the player, this addon, or other addons.
if hooksecurefunc then
  for _, name in ipairs({ "UseContainerItem", "PickupContainerItem", "SplitContainerItem",
    "TakeInboxItem", "TakeInboxMoney", "AutoLootMailItem", "BuyMerchantItem",
    "PlaceAuctionBid", "StartAuction", "ClickAuctionSellItemButton",
    "ClickSendMailItemButton", "ClickTradeButton", "PickupMailItem" }) do
    if type(_G[name]) == "function" then
      pcall(hooksecurefunc, name, function()
        if not moving then B.Pause(1) end
      end)
    end
  end
end
end
