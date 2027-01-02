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
  local ext = VibeAIToolsExportDB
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
  if prof and prof.items and prof.items[id] then return prof.items[id] end
  if VP.professions then
    for _, pr in pairs(VP.professions) do
      if pr.items and pr.items[id] then return pr.items[id] end
    end
  end
  if VP.Earn and VP.Earn.Enchanting and VP.Earn.Enchanting[id] then return VP.Earn.Enchanting[id] end
  if VP.CookDaily and VP.CookDaily.ItemName(id) then return VP.CookDaily.ItemName(id) end
  return "item:" .. tostring(id)
end

-- Prices (Auctionator 3.3.5 price database: name -> copper per unit) -----------

function P.Price(prof, id)
  return VP.Prices.ByID(prof, id)
end

-- Known recipes -------------------------------------------------------------

-- Known recipes: P.CacheTradeSkill and P.KnowsRecipe are defined once, in Recipes.lua.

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
  if not step or type(step.options) ~= "table" or #step.options == 0 then
    if VP.Debug then
      VP.Debug.Add("planner: step without options skipped prof=" .. tostring(prof and prof.key) .. " step=" .. tostring(step and (step.id or step.spell)))
    end
    return nil, nil, "no_options"
  end
  local db = VP.InitDB()
  local choices = db.choices[prof.key] or {}
  local forced = choices[step.id]
  if forced then
    for i, o in ipairs(step.options) do
      if o.id == forced then return o, i, "manual" end
    end
  end
  if #step.options == 1 then return step.options[1], 1, "only" end
  local function ahUnavail(gem)
    return VP.Auction and VP.Auction.IsOpen and VP.Auction.IsOpen()
      and VP.Auction.IsUnavailable and VP.Auction.IsUnavailable(gem)
  end
  if step.pickCheapest then
    -- Prefer a gem the player already owns (unless unavailable at the open AH),
    -- otherwise the cheapest available gem by Auctionator price.
    local bestOwned, bestOwnedN = nil, 0
    for i, o in ipairs(step.options) do
      local gem = prof.recipes[o.parts[1][1]].reagents[1][1]
      if not ahUnavail(gem) then
        local have = (owned and owned[gem]) or 0
        if prof.reserve and prof.reserve[gem] then have = have - prof.reserve[gem] end
        if have > bestOwnedN then bestOwned, bestOwnedN = i, have end
      end
    end
    if bestOwned then return step.options[bestOwned], bestOwned, "owned" end
    local best, bestCost = nil, nil
    for i, o in ipairs(step.options) do
      local gem = prof.recipes[o.parts[1][1]].reagents[1][1]
      if not ahUnavail(gem) then
        local price = P.Price(prof, gem)
        if price and (not bestCost or price < bestCost) then best, bestCost = i, price end
      end
    end
    if best then return step.options[best], best, "price" end
    for i, o in ipairs(step.options) do
      local gem = prof.recipes[o.parts[1][1]].reagents[1][1]
      if not ahUnavail(gem) then return o, i, "available" end
    end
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
  local mode = VP.Modes.ForProfession(prof.key)
  if mode and mode.chooseOption then return mode.chooseOption(prof, step, skill, owned) end
  local chosen, idx, reason = chooseByCost(prof, step, skill, owned)
  if not chosen or type(step.options) ~= "table" or reason == "manual" or #step.options < 2 then
    return chosen, idx, reason
  end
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
  if not step or type(step.options) ~= "table" or #step.options < 2 then return end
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
-- Только инвентарь: без построения чужого маршрута. Один снимок на Refresh.
function P.InventoryPlan()
  if VP.refreshing and VP.refreshInventory then return VP.refreshInventory end
  local plan = {}
  local bags, bank, owned = P.GetInventory()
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

  if VP.refreshing then VP.refreshInventory = plan end
  return plan
end

-- horizon: optional skill to stop the simulation at (bulk buying).
function P.Build(profKey, horizon)
  local key = profKey or VP.Modes.Profession().key
  local mode = VP.Modes.ForProfession(key)
  if mode and mode.routeBuilder then return mode.routeBuilder(horizon) end
  local prof = VP.professions[key]
  local plan = { prof = prof, steps = {}, buyNow = {}, buyTotal = {}, notes = {} }
  local learned, skill, maxRank = P.GetSkill(prof)
  plan.learned, plan.skill, plan.maxRank = learned, skill, maxRank
  local inventory = P.InventoryPlan()
  for field, value in pairs(inventory) do plan[field] = value end
  local bags, bank, owned = plan.bags, plan.bank, plan.owned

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
    -- At maximum skill the leveling route needs nothing; materials beyond reserves are surplus for earning.
    if VP.SellRules and VP.SellRules.IsEarn() then
      plan.leftover = {}
      for id, n in pairs(owned) do
        local reserve = prof.reserve and tonumber(prof.reserve[id]) or 0
        local rest = (tonumber(n) or 0) - reserve
        if rest > 0 then plan.leftover[id] = rest end
      end
    end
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
      if option and type(option.parts) == "table" then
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

-- Общая глубина закупки: 1 = текущий шаг, 0 = весь оставшийся маршрут.
-- nil сохраняет старую настройку до первого изменения ползунка.
function P.ShoppingCount(prof, skill)
  local count = 0
  for _, step in ipairs(prof.steps or {}) do
    if step.to > (tonumber(skill) or 0) then count = count + 1 end
  end
  return math.max(1, count)
end

function P.SetShoppingSteps(value, prof, skill)
  local d = VP.InitDB()
  local max = P.ShoppingCount(prof, skill)
  value = math.max(1, math.min(max, math.floor((tonumber(value) or 1) + 0.5)))
  d.shoppingSteps = value == max and 0 or value
  d.enchScrollBatch = nil
  if d.bulk then d.bulk.auth = nil end
  VP.RequestUpdate()
end

function P.ShoppingTarget(prof, skill)
  local value = tonumber(VP.InitDB().shoppingSteps)
  if not value then return nil end
  if value <= 0 then return prof.target end
  local count = 0
  for _, step in ipairs(prof.steps or {}) do
    if step.to > (tonumber(skill) or 0) then
      count = count + 1
      if count >= value then return step.to end
    end
  end
  return prof.target
end

-- Target level for bulk buying, clamped to skill+1 .. target.
function P.BulkTarget(prof, skill)
  local db = VP.InitDB()
  local selected = P.ShoppingTarget(prof, skill)
  if selected then return selected end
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
  if db.shoppingSteps ~= nil then return db.shoppingSteps == 0 or db.shoppingSteps > 1 end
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
  return { target = target, buy = list, stepBuy = VP.Shopping.StepNeeds(bp.steps, "buy", list),
    gross = bp.grossTotal or {}, plan = bp }
end

-- Structured candidate tasks: required tasks block progress, optional ones only help.
P.Places = {
  trainer = "тренер ювелиров, Даларан, Тимоти Джонс",
  auction = "аукцион",
  mail = "почта",
  vendor = "торговец",
  bank = "банк",
  jc = "ювелирное дело",
  bags = "сумки",
}

function P.TaskText(t)
  local lead = ""
  if t.action:find("^я ") then
    if t.place == "auction" and not VP.Auction.IsOpen() then lead = "Открой аукцион. "
    elseif t.place == "mail" and not VP.Mail.IsOpen() then lead = "Открой почтовый ящик. "
    elseif t.place == "vendor" and not VP.Sell.IsOpen() then lead = "Открой окно торговца. "
    elseif t.place == "trainer" and not VP.Craft.TrainerOpen() then lead = "Открой окно учителя. "
    elseif t.place == "jc" and not VP.Craft.TradeSkillOpen(VP.professions.jc) then lead = "Открой ювелирное дело. " end
  end
  local action = lead ~= "" and t.action:gsub("^я ", "Я ") or t.action
  return lead .. action .. " (" .. (t.placeName or P.Places[t.place] or "здесь") .. ")"
end

function P.OpenPlace(plan)
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() then return "mail" end
  if VP.Auction and VP.Auction.IsOpen() then return "auction" end
  if VP.Sell and VP.Sell.IsOpen() then return "vendor" end
  if VP.Craft.TrainerOpen() then return "trainer" end
  if P.BankIsOpen() then return "bank" end
  if plan and plan.prof and VP.Craft.TradeSkillOpen(plan.prof) then return "jc" end
  return nil
end

function P.Tasks(plan, d)
  local tasks = { required = {}, optional = {}, later = {}, all = {} }
  if not plan or not plan.prof then return tasks end
  local prof, UI = plan.prof, VP.UI
  local function n(t, id) return tonumber(t and t[id]) or 0 end
  local function name(id) return tostring(P.ItemName(prof, id)) end
  local function short(list, max)
    max = max or 3
    local out = {}
    for i = 1, math.min(max, #list) do out[#out + 1] = list[i] end
    if #list > max then
      local extra = #list - max
      out[#out + 1] = "ещё " .. extra .. " " .. VP.Plural(extra, "вид", "вида", "видов")
    end
    return table.concat(out, ", ")
  end
  local function items(t)
    local ids, out = {}, {}
    for id, c in pairs(t or {}) do if c > 0 then ids[#ids + 1] = id end end
    table.sort(ids, function(a, b) return tonumber(a) < tonumber(b) end)
    for _, id in ipairs(ids) do out[#out + 1] = name(id) .. " x" .. t[id] end
    return out
  end
  local function add(list, kind, place, priority, action, extra)
    local t = { kind = kind, place = place, priority = priority, action = action,
      placeName = P.Places[place] or "здесь", available = list ~= tasks.later }
    for k, v in pairs(extra or {}) do t[k] = v end
    list[#list + 1] = t
    tasks.all[#tasks.all + 1] = t
    return t
  end
  local function req(kind, place, action, extra) return add(tasks.required, kind, place, "required", action, extra) end
  local function later(kind, place, action, extra) return add(tasks.later, kind, place, "required", action, extra) end

  local part = plan.part
  local recipe = part and part.recipe
  local free = VP.Sell and VP.Sell.FreeSlots and VP.Sell.FreeSlots() or nil
  local spaceBlocked = d and (d.space or d.mailFull or d.splitBlocked) and true or false
  local trainer = P.Places.trainer

  local function buyItems()
    local out = {}
    if UI and UI.BulkShopping and UI.BulkShopping(plan) then
      for id, c in pairs(plan.bulk.stepBuy or plan.bulk.buy or {}) do if c > 0 then out[id] = c end end
    else
      for id, c in pairs(plan.buyNow or {}) do if c > 0 then out[id] = c end end
    end
    return out
  end

  if plan.state == "learn" then
    req("train", "trainer", "я выучу " .. tostring(prof.name))
  elseif plan.rankNeeded then
    req("train", "trainer", "я выучу " .. tostring(plan.rankNeeded.name))
  elseif plan.state == "done" then
    -- The finish instructions remain specific to the final quest.
  elseif plan.skill and plan.maxRank and plan.maxRank > 0 and plan.skill >= plan.maxRank and plan.skill < prof.target then
    req("train", "trainer", "повысь предел навыка " .. plan.skill .. "/" .. plan.maxRank)
  elseif plan.current then
    local learnBlocked = false
    local learnRecipe = d and d.designRecipe or nil
    local learnSpell = nil
    if learnRecipe then
      for spell, r in pairs(prof.recipes) do if r == learnRecipe then learnSpell = spell end end
    elseif d and d.useDesign then
      learnBlocked = true
      for _, r in pairs(prof.recipes) do if r.design == d.useDesign.id then learnRecipe = r end end
    elseif recipe and part.crafts > 0 then
      local known = P.KnowsRecipe(prof, part.spell)
      if known == false and recipe.source ~= "auto" then
        local visible = VP.Craft.TradeSkillOpen(prof) and VP.Craft.FindRecipe(part.spell)
        if not visible or recipe.source ~= "trainer" then
          learnRecipe, learnSpell = recipe, part.spell
        end
      end
    end
    if d and d.useDesign then
      local nm = learnRecipe and learnRecipe.name or name(d.useDesign.id)
      req("design", "bags", "я выучу " .. tostring(nm) .. " по эскизу")
      learnBlocked = true
    elseif learnRecipe then
      learnBlocked = true
      local id = learnRecipe.design
      if id then
        if n(plan.bags, id) > 0 then
          req("design", "bags", "я выучу " .. learnRecipe.name .. " по эскизу")
        elseif n(plan.bank, id) > 0 then
          req("bank", "bank", "забери вручную " .. name(id) .. " x1")
        elseif n(plan.mail, id) > 0 then
          req("mail", "mail", "я заберу " .. name(id) .. " x1")
        elseif n(plan.transit, id) > 0 then
          req("transit", "mail", "дождись доставки; на почте я заберу " .. name(id) .. " x1")
        elseif learnRecipe.designVendorBuy then
          req("designbuy", "auction", "я куплю эскиз: " .. learnRecipe.name .. " x1", { placeName = "аукцион или торговец эскизами" })
        else
          req("designbuy", "auction", "я куплю эскиз: " .. learnRecipe.name .. " x1")
        end
      else
        local need = learnRecipe.colours and learnRecipe.colours[1] or 0
        if learnRecipe.source == "trainer" and (plan.skill or 0) < need then
          req("train", "trainer", "дождись навыка " .. need .. " и выучи " .. learnRecipe.name)
        else
          req("train", "trainer", "я выучу " .. learnRecipe.name)
        end
      end
    end
    if not learnBlocked and d and d.click == "learn" and VP.Craft.TrainerOpen() then
      local _, label = VP.Craft.NextTrainerService(plan)
      if label and not (plan.rankReminder and label == plan.rankReminder.name) then
        req("train", "trainer", "я выучу " .. tostring(label))
        learnBlocked = true
      end
    end

    local buys = buyItems()
    local gross = plan.current.gross or {}
    local mail, transit, bank = {}, {}, {}
    for id, need in pairs(gross) do
      if (tonumber(need) or 0) > 0 then
        if n(plan.mail, id) > 0 then mail[id] = n(plan.mail, id) end
        if n(plan.transit, id) > 0 then transit[id] = n(plan.transit, id) end
      end
    end

    local craftSpell, craftCount = VP.Craft.TargetRecipe(plan)
    local craftRecipe = craftSpell and prof.recipes[craftSpell]
    local craftReady = craftRecipe ~= nil and (craftCount or 0) > 0
    if craftRecipe then
      for _, rg in ipairs(craftRecipe.reagents or {}) do
        local have = math.max(0, n(plan.bags, rg[1]) - ((prof.reserve or {})[rg[1]] or 0))
        if have < rg[2] then craftReady = false end
      end
    end
    if recipe then
      for _, rg in ipairs(recipe.reagents or {}) do
        local id, per = rg[1], rg[2]
        local have = math.max(0, n(plan.bags, id) - ((prof.reserve or {})[id] or 0))
        if have < per and n(plan.bank, id) >= per - have then bank[id] = n(plan.bank, id) end
        local subSpell = prof.crafted and prof.crafted[id]
        if have < per and subSpell then
          local sub = prof.recipes[subSpell]
          for _, sr in ipairs(sub.reagents or {}) do
            if n(plan.bank, sr[1]) > 0 and n(plan.bags, sr[1]) < sr[2] then bank[sr[1]] = n(plan.bank, sr[1]) end
          end
        end
      end
    end

    local function transitText()
      local remaining
      for id in pairs(transit) do
        local left = VP.Mail and VP.Mail.TransitRemaining and VP.Mail.TransitRemaining(id)
        if left and (not remaining or left > remaining) then remaining = left end
      end
      return "дождись доставки; на почте я заберу " .. short(items(transit))
        .. (remaining and (", ожидание ещё ~" .. VP.Mail.FormatRemaining(remaining)) or "")
    end

    local function put(kind, place, action)
      if learnBlocked or spaceBlocked then
        -- Preserve independent purchasing and mail as available choices only
        -- when the player is not required to train or free space first.
        return later(kind, place, action)
      end
      return req(kind, place, action)
    end

    if learnBlocked and learnRecipe and learnRecipe.design then
      -- The design itself is already the main learning task.
      local id = learnRecipe.design
      buys[id] = nil
      mail[id] = nil
      transit[id] = nil
    end
    local buyList = items(buys)
    if #buyList > 0 then put("buy", "auction", "я куплю " .. short(buyList)) end
    local mailList = items(mail)
    if #mailList > 0 then put("mail", "mail", "я заберу " .. short(mailList)) end

    local hasIndependent = #buyList > 0 or #mailList > 0
    local bankList = items(bank)
    if #bankList > 0 then
      if hasIndependent and not learnBlocked and not spaceBlocked then
        req("bank", "bank", "забери " .. short(bankList))
      elseif not hasIndependent then
        put("bank", "bank", "забери " .. short(bankList))
      else
        later("bank", "bank", "забери " .. short(bankList))
      end
    end

    if craftRecipe and (craftCount or 0) > 0 then
      local action = "я изготовлю " .. craftRecipe.name .. " x" .. craftCount
      local knownCraft = P.KnowsRecipe(prof, craftSpell)
      if d and d.verifyRecipe then
        action = "проверь, изучен ли рецепт " .. craftRecipe.name
      elseif craftReady and VP.Craft.TradeSkillOpen(prof) and d and d.click == "window"
          and d.instruction and d.instruction:find("фильтры", 1, true) then
        action = "раскрой разделы и сбрось фильтры и поиск, чтобы увидеть " .. craftRecipe.name
      elseif craftReady and not knownCraft and craftRecipe.source ~= "auto" and not (d and d.click == "craft")
          and d and d.click == "window" and not d.instruction then
        action = "проверь, изучен ли рецепт " .. craftRecipe.name
      end
      if spaceBlocked then
        later("craft", "jc", action)
      elseif learnBlocked or hasIndependent or #bankList > 0 then
        if craftReady and not learnBlocked and not spaceBlocked then
          -- Crafting can already start with the materials in the bags.
          req("craft", "jc", action)
        else
          later("craft", "jc", action)
        end
      elseif craftReady then
        req("craft", "jc", action)
      elseif next(transit) then
        req("transit", "mail", transitText())
      else
        local missing = UI and UI.MissingMaterial and UI.MissingMaterial(plan, craftRecipe)
        if d and d.instruction then
          action = tostring(d.instruction)
        elseif missing then
          action = missing
        end
        if action:find("^Дождись ") then action = "дождись" .. action:sub(#"Дождись" + 1) end
        local place = "jc"
        if action:find("банк", 1, true) then place = "bank"
        elseif action:find("почт", 1, true) then place = "mail"
        elseif action:find("аукцион", 1, true) then place = "auction"
        elseif action:find("тренер", 1, true) then place = "trainer" end
        req("craft", place, action)
      end
    end
    if hasIndependent and next(transit) then
      later("transit", "mail", transitText())
    end
  end

  if plan.state == "level" and plan.rankNeeded and plan.current then
    local buys = items(buyItems())
    if #buys > 0 then later("buy", "auction", "я куплю " .. short(buys)) end
    local mail = {}
    for id, need in pairs(plan.current.gross or {}) do
      if (tonumber(need) or 0) > 0 and n(plan.mail, id) > 0 then mail[id] = n(plan.mail, id) end
    end
    if next(mail) then later("mail", "mail", "я заберу " .. short(items(mail))) end
    if part and recipe and part.crafts > 0 then
      later("craft", "jc", "я изготовлю " .. recipe.name .. " x" .. part.crafts)
    end
  end

  -- Optional tasks.
  local optional = {}
  local function opt(kind, place, action, slots)
    optional[#optional + 1] = { kind = kind, place = place, priority = "optional", action = action,
      placeName = P.Places[place], available = true, slots = slots or 0, order = #optional + 1 }
  end
  if VP.Sell then
    local ah = VP.Sell.Surplus(plan)
    local vendor = VP.Sell.VendorList(plan)
    local v, vslots = {}, 0
    for _, e in ipairs(vendor or {}) do
      if (e.count or 0) > 0 then
        v[#v + 1] = tostring(e.name) .. " x" .. tostring(e.count)
        for _, sl in ipairs(e.slots or {}) do if not sl.locked and not sl.partial then vslots = vslots + 1 end end
      end
    end
    local groups, order, aslots = {}, {}, 0
    for _, st in ipairs(ah or {}) do
      if not groups[st.id] then groups[st.id] = 0; order[#order + 1] = st.id end
      groups[st.id] = groups[st.id] + (st.sell or st.count or 0)
      if not st.partial then aslots = aslots + 1 end
    end
    local a = {}
    for _, id in ipairs(order) do a[#a + 1] = name(id) .. " x" .. groups[id] end
    if #v > 0 then opt("vendor", "vendor", "я продам торговцу " .. short(v), vslots) end
    if #a > 0 then opt("post", "auction", "я выставлю на аукционе " .. short(a), aslots) end

    local bankProducts = {}
    local products = VP.Sell.Products(prof)
    local protected = VP.Sell.Protected(prof)
    for id, c in pairs(plan.bank or {}) do
      if (tonumber(c) or 0) > 0 and products[id] and not protected[id] then bankProducts[id] = c end
    end
    local bp = items(bankProducts)
    if #bp > 0 then opt("bank", "bank", "забери из банка изделия на продажу: " .. short(bp), 0) end
  end

  local moneyMail = plan.moneyMail
  if VP.Mail and VP.Mail.MoneyMail then moneyMail = VP.Mail.MoneyMail() end
  if (tonumber(moneyMail) or 0) > 0 and VP.Money then
    opt("moneymail", "mail", "на почте я заберу деньги: " .. VP.Money(moneyMail), 0)
  end
  if d and d.organize then
    opt("organize", "bags", "я разложу ювелирку в сумку с набором", 0)
  end
  local reminder = plan.rankReminder
  if reminder and plan.skill and plan.skill >= reminder.req and not plan.rankNeeded then
    opt("train", "trainer", "я выучу " .. tostring(reminder.name) .. " (тренер ювелиров, Даларан)", 0)
  end

  -- Freeing completely full bags unblocks the remaining work.
  if spaceBlocked then
    local promoted = {}
    for i = #optional, 1, -1 do
      local t = optional[i]
      if t.kind == "vendor" or t.kind == "post" then
        table.remove(optional, i)
        t.priority = "required"
        table.insert(promoted, 1, t)
      end
    end
    for _, t in ipairs(promoted) do
      tasks.required[#tasks.required + 1] = t
      tasks.all[#tasks.all + 1] = t
    end
  end

  local here = P.OpenPlace(plan)
  local mainPlaces = {}
  for _, t in ipairs(tasks.required) do mainPlaces[t.place] = true end
  for _, t in ipairs(optional) do
    local score = 0
    if mainPlaces[t.place] then score = score + 100 end
    if here and here == t.place then score = score + 80 end
    if t.slots > 0 then
      score = score + 20 + math.min(t.slots, 20)
      if free and free <= 5 then score = score + 50 end
    end
    t.score = score
  end
  table.sort(optional, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.order < b.order
  end)
  for _, t in ipairs(optional) do
    tasks.optional[#tasks.optional + 1] = t
    tasks.all[#tasks.all + 1] = t
  end

  -- If the player is already at a place where one required task can be done,
  -- keep all independent alternatives: they can still be done in any order.
  tasks.choice = #tasks.required > 1
  return tasks
end
