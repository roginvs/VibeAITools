-- VibeProf - Planner
-- Reads the profession skill, bags and cached bank, works out the current step,
-- remaining crafts and what still has to be bought. Pure logic, no frames.

local VP = _G.VibeProf
local P = {}
VP.Planner = P

-- Expected skill points per craft by difficulty colour.
P.GAIN = { orange = 1, medium = 0.5, easy = 0.25, trivial = 0 }
local COLOUR_BY_TRADE = { optimal = "orange", medium = "medium", easy = "easy", trivial = "trivial" }

-- Inventory -----------------------------------------------------------------

local BANK_CONTAINER = -1

local function scanBags(includeBank)
  local counts = {}
  local function scan(bag)
    local slots = VP.Safe(GetContainerNumSlots, bag) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      if link then
        local id = tonumber((link:match("item:(%d+)")))
        local _, count = VP.Safe(GetContainerItemInfo, bag, slot)
        if id then counts[id] = (counts[id] or 0) + (tonumber(count) or 1) end
      end
    end
    return slots
  end
  for bag = 0, (NUM_BAG_SLOTS or 4) do scan(bag) end
  if includeBank then
    local main = scan(BANK_CONTAINER)
    if (main or 0) > 0 then
      for bag = (NUM_BAG_SLOTS or 4) + 1, (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 7) do scan(bag) end
      return counts, true
    end
    return counts, false
  end
  return counts, false
end
P.ScanBags = scanBags

function P.BankIsOpen()
  if VP.bankOpen then return true end
  if BankFrame and BankFrame.IsShown and BankFrame:IsShown() then return true end
  return false
end

-- Snapshot the bank into SavedVariables while it is open.
function P.SnapshotBank()
  if not P.BankIsOpen() then return false end
  local db = VP.InitDB()
  local counts = {}
  local main = VP.Safe(GetContainerNumSlots, BANK_CONTAINER) or 0
  if main <= 0 then return false end
  local function scan(bag)
    local slots = VP.Safe(GetContainerNumSlots, bag) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      if link then
        local id = tonumber((link:match("item:(%d+)")))
        local _, count = VP.Safe(GetContainerItemInfo, bag, slot)
        if id then counts[id] = (counts[id] or 0) + (tonumber(count) or 1) end
      end
    end
  end
  scan(BANK_CONTAINER)
  for bag = (NUM_BAG_SLOTS or 4) + 1, (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 7) do scan(bag) end
  db.bank = { updatedAt = time(), items = counts }
  return true
end

-- Read-only fallback: VibeExport remembers this character's bank too.
function P.ImportBank()
  local ext = _G.VibeExportDB
  local b = type(ext) == "table" and ext.bank or nil
  if type(b) ~= "table" or type(b.main) ~= "table" then return false end
  local at = tonumber(b.updatedAt)
  if not at or at <= 0 then return false end
  local db = VP.InitDB()
  if db.bank and (tonumber(db.bank.updatedAt) or 0) >= at then return false end
  local counts = {}
  for _, list in ipairs({ b.main, type(b.bagItems) == "table" and b.bagItems or {} }) do
    for _, item in ipairs(list) do
      if type(item) == "table" then
        local id = tonumber(item.itemID)
        local n = tonumber(item.count) or 1
        if id and id > 0 and id == math.floor(id) and n > 0 then
          counts[id] = (counts[id] or 0) + math.floor(n)
        end
      end
    end
  end
  db.bank = { updatedAt = at, items = counts }
  return true
end

-- Returns bags, bank, total (itemID -> count). Bank is the live bank if open, else the cache.
function P.GetInventory()
  local db = VP.InitDB()
  local bags = scanBags(false)
  local bank = {}
  if P.BankIsOpen() then
    P.SnapshotBank()
  else
    P.ImportBank()
  end
  if db.bank and type(db.bank.items) == "table" then bank = db.bank.items end
  local total = {}
  for id, n in pairs(bags) do total[id] = (total[id] or 0) + n end
  for id, n in pairs(bank) do total[id] = (total[id] or 0) + n end
  local storedMail = VP.Mail and VP.Mail.Counts() or {}
  local mail = {}
  for id, n in pairs(storedMail) do mail[id] = n end
  -- Attachments already removed from the inbox but not yet visible in bags.
  for id, n in pairs(mail) do
    if (tonumber(n) or 0) > 0 then total[id] = (total[id] or 0) + n end
  end
  return bags, bank, total, mail
end

-- Profession skill ----------------------------------------------------------

-- Returns learned, rank, maxRank
function P.GetSkill(prof)
  local n = VP.Safe(GetNumSkillLines) or 0
  for i = 1, n do
    local name, isHeader, _, rank, _, _, maxRank = VP.Safe(GetSkillLineInfo, i)
    if name and not isHeader and prof.skillNames[name] then
      return true, tonumber(rank) or 0, tonumber(maxRank) or 0
    end
  end
  return false, 0, 0
end

-- Item names ----------------------------------------------------------------

function P.ItemName(prof, id)
  local name = VP.Safe(GetItemInfo, id)
  if type(name) == "string" and name ~= "" then return name end
  return (prof.items and prof.items[id]) or ("item:" .. tostring(id))
end

-- Prices (Auctionator 3.3.5 price database: name -> copper per unit) -----------

function P.Price(prof, id)
  local db = _G.AUCTIONATOR_PRICE_DATABASE
  if type(db) ~= "table" then return nil end
  local name = P.ItemName(prof, id)
  local realm = VP.Safe(GetRealmName) or ""
  local faction = VP.Safe(UnitFactionGroup, "player") or ""
  local keys = { realm .. "_" .. faction, realm }
  for _, k in ipairs(keys) do
    local t = db[k]
    if type(t) == "table" and type(t[name]) == "number" and t[name] > 0 then return t[name] end
  end
  -- Unknown key layout: look through sub-tables.
  for _, t in pairs(db) do
    if type(t) == "table" and type(t[name]) == "number" and t[name] > 0 then return t[name] end
  end
  return nil
end

-- Known recipes -------------------------------------------------------------

-- Cache recipes visible in the open trade skill window.
function P.CacheTradeSkill(prof)
  if not TradeSkillFrame or not TradeSkillFrame:IsShown() then return end
  if VP.Safe(IsTradeSkillLinked) then return end
  local line = VP.Safe(GetTradeSkillLine)
  if line and not prof.skillNames[line] then return end
  local db = VP.InitDB()
  db.recipes[prof.key] = db.recipes[prof.key] or {}
  local cache = db.recipes[prof.key]
  local n = VP.Safe(GetNumTradeSkills) or 0
  for i = 1, n do
    local _, skillType = VP.Safe(GetTradeSkillInfo, i)
    if skillType ~= "header" and skillType ~= "subheader" then
      local link = VP.Safe(GetTradeSkillRecipeLink, i)
      local spell = type(link) == "string" and (tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)"))))
      if spell then cache[spell] = true end
    end
  end
end

-- true / false / nil (unknown)
function P.KnowsRecipe(prof, spell)
  if VP.Safe(IsSpellKnown, spell) then return true end
  local db = VP.InitDB()
  local cache = db.recipes[prof.key]
  if cache and cache[spell] then return true end
  -- Recipes learned automatically with the profession are known.
  local r = prof.recipes[spell]
  if r and r.source == "auto" then return true end
  return nil
end

-- Difficulty colour ---------------------------------------------------------

function P.ColourAt(recipe, skill)
  local c = recipe.colours
  if skill < c[2] then return "orange" end
  if skill < c[3] then return "medium" end
  if skill < c[4] then return "easy" end
  return "trivial"
end

-- Live colour from the open trade skill window, if available.
function P.LiveColour(prof, spell)
  if not TradeSkillFrame or not TradeSkillFrame:IsShown() then return nil end
  local n = VP.Safe(GetNumTradeSkills) or 0
  for i = 1, n do
    local _, skillType = VP.Safe(GetTradeSkillInfo, i)
    if skillType ~= "header" and skillType ~= "subheader" then
      local link = VP.Safe(GetTradeSkillRecipeLink, i)
      local s = type(link) == "string" and (tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)"))))
      if s == spell then return COLOUR_BY_TRADE[skillType], i end
    end
  end
  return nil
end

-- Expected crafts to go from skill to target with this recipe.
-- liveColour applies only at the starting skill.
function P.CraftsToReach(recipe, skill, target, liveColour)
  local s = skill
  local n = 0
  local guard = 0
  while s < target and guard < 2000 do
    guard = guard + 1
    local colour = P.ColourAt(recipe, math.floor(s + 1e-6))
    if n == 0 and liveColour then colour = liveColour end
    local gain = P.GAIN[colour] or 0
    if gain <= 0 then break end
    s = s + gain
    n = n + 1
  end
  return n, s
end

-- Options -------------------------------------------------------------------

local function optionCost(prof, step, option, skill)
  -- Rough cost: crafts * raw reagent prices (crafted intermediates priced by their own reagents).
  local total = 0
  local s = math.max(skill, step.from)
  for _, part in ipairs(option.parts) do
    local recipe = prof.recipes[part[1]]
    local n = P.CraftsToReach(recipe, s, part[2])
    s = part[2]
    for _, rg in ipairs(recipe.reagents) do
      local id, cnt = rg[1], rg[2]
      local price = P.Price(prof, id)
      local craftedSpell = prof.crafted[id]
      if craftedSpell then
        local sub = prof.recipes[craftedSpell]
        price = 0
        for _, sr in ipairs(sub.reagents) do
          price = price + (P.Price(prof, sr[1]) or 0) * sr[2]
        end
      end
      if not price then return nil end
      total = total + price * cnt * n
    end
    if recipe.design then
      total = total + (P.Price(prof, recipe.design) or 0)
    end
  end
  return total
end

-- Returns option, index, reason
local function chooseByCost(prof, step, skill, owned)
  local db = VP.InitDB()
  local choices = db.choices[prof.key] or {}
  local forced = choices[step.id]
  if forced then
    for i, o in ipairs(step.options) do
      if o.id == forced then return o, i, "manual" end
    end
  end
  if #step.options == 1 then return step.options[1], 1, "only" end
  if step.pickCheapest then
    -- Prefer a gem the player already owns, otherwise the cheapest by Auctionator price.
    local bestOwned, bestOwnedN = nil, 0
    for i, o in ipairs(step.options) do
      local gem = prof.recipes[o.parts[1][1]].reagents[1][1]
      local have = (owned and owned[gem]) or 0
      if prof.reserve and prof.reserve[gem] then have = have - prof.reserve[gem] end
      if have > bestOwnedN then bestOwned, bestOwnedN = i, have end
    end
    if bestOwned then return step.options[bestOwned], bestOwned, "owned" end
    local best, bestCost = nil, nil
    for i, o in ipairs(step.options) do
      local gem = prof.recipes[o.parts[1][1]].reagents[1][1]
      local price = P.Price(prof, gem)
      if price and (not bestCost or price < bestCost) then best, bestCost = i, price end
    end
    if best then return step.options[best], best, "price" end
  else
    local best, bestCost = nil, nil
    for i, o in ipairs(step.options) do
      local c = optionCost(prof, step, o, skill)
      if c and (not bestCost or c < bestCost) then best, bestCost = i, c end
    end
    if best then return step.options[best], best, "price" end
  end
  return step.options[1], 1, "default"
end

-- First recipe of an option that is still relevant at this skill.
local function optionPart(option, skill)
  for i, part in ipairs(option.parts) do
    if skill < part[2] then return part, i end
  end
  return option.parts[#option.parts], #option.parts
end

local function colourAt(prof, spell, skill)
  local live
  local _, current = P.GetSkill(prof)
  if current == skill then live = P.LiveColour(prof, spell) end
  return live or P.ColourAt(prof.recipes[spell], skill)
end

-- If the normal choice needs a design the player does not own, use a known recipe instead.
function P.ChooseOption(prof, step, skill, owned)
  local chosen, idx, reason = chooseByCost(prof, step, skill, owned)
  if reason == "manual" or #step.options < 2 then return chosen, idx, reason end
  local part = optionPart(chosen, skill)
  local r = prof.recipes[part[1]]
  local blocked = r.design and not P.KnowsRecipe(prof, part[1]) and ((owned and owned[r.design]) or 0) == 0
  if not blocked then return chosen, idx, reason end

  local best, bestScore = nil, 0
  for i, o in ipairs(step.options) do
    if i ~= idx then
      local p, pi = optionPart(o, skill)
      local alt = prof.recipes[p[1]]
      local colour = colourAt(prof, p[1], skill)
      local score = 0
      if P.KnowsRecipe(prof, p[1]) == true then
        if colour == "orange" or colour == "medium" then score = 4
        elseif colour == "easy" then score = 2 end
      elseif pi > 1 and alt.source == "trainer" and colour ~= "trivial" then
        -- Continue a known chain: learn its next trainer recipe.
        for j = 1, pi - 1 do
          local prev = o.parts[j][1]
          if P.KnowsRecipe(prof, prev) == true and P.ColourAt(prof.recipes[prev], skill) ~= "trivial" then
            score = 3
          end
        end
      end
      if score > bestScore then best, bestScore = i, score end
    end
  end
  if best then
        return step.options[best], best, "known"
  end
  return chosen, idx, reason
end

function P.CycleOption(prof, stepId)
  local db = VP.InitDB()
  db.choices[prof.key] = db.choices[prof.key] or {}
  local step
  for _, s in ipairs(prof.steps) do if s.id == stepId then step = s end end
  if not step or #step.options < 2 then return end
  local cur = db.choices[prof.key][stepId]
  local idx = 0
  for i, o in ipairs(step.options) do if o.id == cur then idx = i end end
  local nextIdx = idx + 1
  if nextIdx > #step.options then
    db.choices[prof.key][stepId] = nil -- back to automatic
  else
    db.choices[prof.key][stepId] = step.options[nextIdx].id
  end
end

-- Plan ----------------------------------------------------------------------

local function copy(t)
  local r = {}
  for k, v in pairs(t) do r[k] = v end
  return r
end

-- A step belongs to a horizon when it starts before the horizon.
local function s0(step, horizon)
  return (step.from or 0) < horizon
end

-- Simulate the remaining route. Returns a plan table.
-- horizon: optional skill to stop the simulation at (bulk buying).
function P.Build(profKey, horizon)
  local prof = VP.professions[profKey or VP.InitDB().prof or "jc"]
  local plan = { prof = prof, steps = {}, buyNow = {}, buyTotal = {}, notes = {} }
  local learned, skill, maxRank = P.GetSkill(prof)
  plan.learned, plan.skill, plan.maxRank = learned, skill, maxRank
  local bags, bank, owned, mail = P.GetInventory()
  plan.bags, plan.bank, plan.owned = bags, bank, owned
  plan.mail = {}
  plan.mailTotal = 0
  plan.transit = {}
  plan.transitTotal = 0
  local inbox = VP.Mail and VP.Mail.InboxCounts and VP.Mail.InboxCounts() or {}
  local transit = VP.Mail and VP.Mail.TransitPending and VP.Mail.TransitPending() or {}
  for id, n in pairs(inbox) do
    if (tonumber(n) or 0) > 0 then
      plan.mail[id] = n
      plan.mailTotal = plan.mailTotal + n
    end
  end
  for id, n in pairs(transit) do
    if (tonumber(n) or 0) > 0 then
      plan.transit[id] = n
      plan.transitTotal = plan.transitTotal + n
    end
  end
  local db = VP.InitDB()
  plan.bankCachedAt = db.bank and db.bank.updatedAt or nil

  if not learned then
    plan.state = "learn"
    return plan
  end

  -- Rank needed?
  if skill >= maxRank and skill < prof.target then
    for _, r in ipairs(prof.ranks) do
      if r.max > maxRank and skill >= r.req then
        plan.rankNeeded = r
        break
      end
    end
  end

  -- Early reminder: the next rank can be learned before reaching the cap.
  if skill < maxRank and skill < prof.target then
    for _, r in ipairs(prof.ranks) do
      if r.max > maxRank then
        if maxRank < prof.target then plan.rankReminder = r end
        break
      end
    end
  end

  if skill >= prof.target then
    plan.state = "done"
    return plan
  end
  plan.state = "level"
  horizon = tonumber(horizon) or prof.target
  plan.horizon = horizon

  -- Stock available for consumption (reserves removed).
  local stock = copy(owned)
  if prof.reserve then
    for id, n in pairs(prof.reserve) do stock[id] = math.max(0, (stock[id] or 0) - n) end
  end

  -- Pass 1: decide crafts per step and simulate production of intermediates.
  local simSkill = skill
  local produced = {}
  local stepPlans = {}
  for si, step in ipairs(prof.steps) do
    if step.to > skill and s0(step, horizon) then
      local option, oi, reason = P.ChooseOption(prof, step, math.max(skill, step.from), owned)
      local sp = { step = step, index = si, option = option, optionIndex = oi, reason = reason, parts = {}, crafts = 0 }
      local s = math.max(simSkill, step.from)
      for _, part in ipairs(option.parts) do
        local spell = part[1]
        local recipe = prof.recipes[spell]
        local live = nil
        if s == skill then live = P.LiveColour(prof, spell) end
        local partTo = math.min(part[2], horizon)
        local n = 0
        if s < partTo then n = P.CraftsToReach(recipe, s, partTo, live) end
        table.insert(sp.parts, { spell = spell, recipe = recipe, crafts = n, to = partTo, from = s })
        sp.crafts = sp.crafts + n
        if prof.crafted[recipe.item] then
          stock[recipe.item] = (stock[recipe.item] or 0) + n
          produced[recipe.item] = (produced[recipe.item] or 0) + n
        end
        s = math.max(s, partTo)
      end
      simSkill = s
      table.insert(stepPlans, sp)
    end
  end

  -- Pass 2: consume reagents in route order; missing crafted intermediates are crafted extra.
  local buy = {}
  local extraCrafts = {}
  local function need(id, count, buyList, gross)
    if count > 0 then gross[id] = (gross[id] or 0) + count end
    local have = stock[id] or 0
    local use = math.min(have, count)
    stock[id] = have - use
    local missing = count - use
    if missing <= 0 then return end
    local spell = prof.crafted[id]
    if spell then
      extraCrafts[id] = (extraCrafts[id] or 0) + missing
      local r = prof.recipes[spell]
      for _, rg in ipairs(r.reagents) do need(rg[1], rg[2] * missing, buyList, gross) end
    else
      buyList[id] = (buyList[id] or 0) + missing
    end
  end

  for idx, sp in ipairs(stepPlans) do
    sp.buy = {}
    sp.gross = {}
    for _, part in ipairs(sp.parts) do
      for _, rg in ipairs(part.recipe.reagents) do
        need(rg[1], rg[2] * part.crafts, sp.buy, sp.gross)
      end
      -- Design recipe not known: the design has to be obtained.
      local r = part.recipe
      if r.design and part.crafts > 0 and P.KnowsRecipe(prof, part.spell) ~= true and (owned[r.design] or 0) == 0 then
        sp.buy[r.design] = (sp.buy[r.design] or 0) + 1
        sp.gross[r.design] = 1
        sp.designNeeded = r
      elseif r.design and part.crafts > 0 and (owned[r.design] or 0) > 0 and P.KnowsRecipe(prof, part.spell) ~= true then
        sp.gross[r.design] = 1
      end
    end
    for id, n in pairs(sp.buy) do buy[id] = (buy[id] or 0) + n end
    sp.extra = extraCrafts
    table.insert(plan.steps, sp)
  end
  plan.buyTotal = buy
  plan.extraCrafts = extraCrafts
  plan.grossTotal = {}
  for _, sp in ipairs(stepPlans) do
    for id, n in pairs(sp.gross) do plan.grossTotal[id] = (plan.grossTotal[id] or 0) + n end
  end
  -- What stays unused after the simulated route (reserves already removed).
  plan.leftover = {}
  for id, n in pairs(stock) do
    if (tonumber(n) or 0) > 0 then plan.leftover[id] = n end
  end

  -- Current step = first remaining step.
  plan.current = plan.steps[1]
  plan.next = plan.steps[2]
  if plan.current then
    plan.buyNow = plan.current.buy
    -- Current craft part: first part with crafts left.
    for _, part in ipairs(plan.current.parts) do
      if part.crafts > 0 then plan.part = part; break end
    end
    if not plan.part then plan.part = plan.current.parts[#plan.current.parts] end
  end
  return plan
end

-- Bank events: remember the bank even while the addon itself is paused.
VP.On("BANKFRAME_OPENED", function()
  VP.bankOpen = true
  P.SnapshotBank()
  if VP.IsActive() then VP.RequestUpdate() end
end)
VP.On("BANKFRAME_CLOSED", function()
  if VP.bankOpen then P.SnapshotBank() end
  VP.bankOpen = false
  if VP.IsActive() then VP.RequestUpdate() end
end)
for _, ev in ipairs({ "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED", "BAG_UPDATE", "PLAYER_LOGOUT" }) do
  VP.On(ev, function()
    if P.BankIsOpen() then P.SnapshotBank() end
  end)
end

-- Bulk buying ------------------------------------------------------------

P.MILESTONES = { 75, 150, 225, 300, 350, 375, 450 }

function P.NextMilestone(prof, skill)
  skill = tonumber(skill) or 0
  for _, m in ipairs(P.MILESTONES) do
    if m > skill and m <= prof.target then return m end
  end
  return prof.target
end

-- Target level for bulk buying, clamped to skill+1 .. target.
function P.BulkTarget(prof, skill)
  local db = VP.InitDB()
  local t = tonumber(db.bulk and db.bulk.target)
  local lo = math.min(prof.target, (tonumber(skill) or 0) + 1)
  if not t then t = P.NextMilestone(prof, skill) end
  t = math.floor(t)
  if t < lo then t = lo end
  if t > prof.target then t = prof.target end
  return t
end

function P.BulkOn()
  local db = VP.InitDB()
  return type(db.bulk) == "table" and db.bulk.on == true
end

-- Raw materials for the whole route from the current skill to the bulk target.
-- Uses the same recipe choices and subtracts bags, bank, mail and transit.
function P.BulkPlan(plan)
  local prof = plan.prof
  local target = P.BulkTarget(prof, plan.skill)
  local bp = P.Build(prof.key, target)
  local list = {}
  for id, n in pairs(bp.buyTotal or {}) do
    if n > 0 then list[id] = n end
  end
  return { target = target, buy = list, gross = bp.grossTotal or {}, plan = bp }
end
