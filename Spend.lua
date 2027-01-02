-- VibeProf - Spend
-- Persistent per-character leveling spending: confirmed auction purchases,
-- trainer costs and vendor purchases of plan items, minus vendor sales of
-- leveling products. Nothing here buys, sells or learns anything.

local VP = _G.VibeProf
local SP = {}
VP.Spend = SP

SP.MATCH_WINDOW = 6 -- seconds to match a gold change with a bag change

local function wall() return time and time() or 0 end

local function currentProf()
  local d = VP.InitDB()
  return VP.Modes and VP.Modes.Profession() or VP.professions[d.prof] or VP.professions.jc
end

function SP.StepKey(plan)
  plan = plan or VP.plan
  local step = plan and ((plan.current and plan.current.step) or plan.step)
  if step then
    if type(step.id) == "string" then return step.id end
    if plan.prof and step.from and step.to then return plan.prof.key .. "_" .. step.from .. "_" .. step.to end
  end
  return "other"
end
local stepKey = SP.StepKey

function SP.DB()
  local d = VP.InitDB()
  if type(d.spent) ~= "table" then
    d.spent = { purchases = 0, training = 0, sales = 0, steps = {} }
  end
  local s = d.spent
  s.purchases = tonumber(s.purchases) or 0
  s.training = tonumber(s.training) or 0
  s.sales = tonumber(s.sales) or 0
  if type(s.steps) ~= "table" then s.steps = {} end
  return s
end

local function addStep(s, key, field, amount)
  local e = s.steps[key]
  if type(e) ~= "table" then
    e = { purchases = 0, training = 0, sales = 0 }
    s.steps[key] = e
  end
  e[field] = (tonumber(e[field]) or 0) + amount
end

function SP.Add(field, amount, key, profKey)
  amount = math.floor(tonumber(amount) or 0)
  if amount <= 0 then return end
  local s = profKey and VP.Store and VP.Store.Spent(profKey) or SP.DB()
  s.steps = s.steps or {}
  s[field] = s[field] + amount
  addStep(s, key or stepKey(), field, amount)
  VP.RequestUpdate()
end

-- Confirmed auction purchase (called from the mail confirmation).
-- Profession a bought item belongs to: enchanting if it is an enchanting item, else jewelcrafting.
function SP.ProfForItem(id)
  local mode = VP.Modes.Get()
  local active = mode.leveling and VP.professions[mode.prof]
  if active and id and VP.Mail.IsPlanItem(active, id) then return active.key end
  local ench = VP.professions and VP.professions.ench
  if id and ench then
    if ench.items and ench.items[id] then return "ench" end
    for _, r in pairs(ench.recipes or {}) do
      if r.item == id then return "ench" end
      for _, rg in ipairs(r.reagents or {}) do if rg[1] == id then return "ench" end end
    end
  end
  if VP.Store then return VP.Store.ProfKey() end
  return "jc"
end

-- buyout; profKey/earn recorded when the purchase was made (confirmation may come on another tab).
function SP.AuctionConfirmed(buyout, profKey, earn, step)
  if profKey and VP.Store then
    local amount = math.floor(tonumber(buyout) or 0)
    if amount > 0 then
      local s = VP.Store.Spent(profKey)
      s.purchases = (tonumber(s.purchases) or 0) + amount
      s.steps = s.steps or {}
      addStep(s, step or stepKey(), "purchases", amount)
      VP.RequestUpdate()
    end
  else
    SP.Add("purchases", buyout)
  end
  if earn or (earn == nil and VP.Earn and VP.Earn.On()) then
    local st = VP.Earn.Stats()
    st.spent = (st.spent or 0) + (tonumber(buyout) or 0)
  end
end

function SP.Totals()
  local s = SP.DB()
  return {
    purchases = s.purchases,
    training = s.training,
    sales = s.sales,
    net = s.purchases + s.training - s.sales,
    steps = s.steps,
  }
end

function SP.Reset()
  local d = VP.InitDB()
  if VP.Store then VP.Store.ResetSpent() else d.spent = { purchases = 0, training = 0, sales = 0, steps = {} } end
  SP.trainPending = nil
  SP.moneyDelta = nil
  SP.bagDelta = nil
  VP.RequestUpdate()
end

-- Trainer -------------------------------------------------------------------

-- Called right before BuyTrainerService from the launcher click.
function SP.BeforeLearn(index)
  local cost = VP.Safe(GetTrainerServiceCost, index)
  SP.trainPending = {
    cost = type(cost) == "number" and cost or nil,
    money = VP.Safe(GetMoney),
    at = wall(),
    step = stepKey(),
    prof = VP.Store and VP.Store.ProfKey(),
  }
end

local function trainerOpen()
  return ClassTrainerFrame and ClassTrainerFrame.IsShown and ClassTrainerFrame:IsShown() and true or false
end

local function confirmTraining(amount, key)
  local prof = SP.trainPending and SP.trainPending.prof
  SP.trainPending = nil
  SP.trainerMoney = VP.Safe(GetMoney)
  SP.Add("training", amount, key, prof)
end

function SP.OnMoney(money)
  local p = SP.trainPending
  if p and type(money) == "number" and type(p.money) == "number" then
    local drop = p.money - money
    if drop > 0 and (not p.cost or drop == p.cost) and wall() - p.at <= 30 then
      confirmTraining(drop, p.step)
      return true
    end
  end
  return false
end

-- A learned message while the trainer is open covers learning done by hand.
function SP.OnLearned()
  if not trainerOpen() then return end
  local money = VP.Safe(GetMoney)
  local p = SP.trainPending
  if p and wall() - p.at <= 30 then
    if type(p.cost) == "number" and p.cost > 0 then
      -- Gold drop may arrive later; count the known cost once.
      if type(money) == "number" and type(p.money) == "number" and p.money - money == p.cost then
        confirmTraining(p.cost, p.step)
      elseif type(money) == "number" and type(p.money) == "number" and money == p.money then
        p.learned = true
      else
        confirmTraining(p.cost, p.step)
      end
    end
    return
  end
  -- Manual learning: compare with the gold seen when the trainer window opened.
  if SP.trainerMoney and type(money) == "number" and SP.trainerMoney > money then
    SP.Add("training", SP.trainerMoney - money)
    SP.trainerMoney = money
  end
end

-- Vendor --------------------------------------------------------------------

local function merchantOpen()
  return VP.Sell and VP.Sell.IsOpen()
end

local function bagCounts()
  if VP.Planner and VP.Planner.ScanBags then return (VP.Planner.ScanBags(false)) or {} end
  return {}
end

function SP.SnapshotMerchant()
  SP.merchantMoney = VP.Safe(GetMoney)
  SP.merchantBags = bagCounts()
  SP.moneyDelta = nil
  SP.bagDelta = nil
end

local function planPurchase(prof, id)
  return VP.Mail and VP.Mail.IsPlanItem and VP.Mail.IsPlanItem(prof, id)
end

local function levelingProduct(prof, id)
  return VP.Sell and VP.Sell.Products and VP.Sell.Products(prof)[id] == true
end

local function tryMatch()
  local md, bd = SP.moneyDelta, SP.bagDelta
  if not md or not bd then return end
  if math.abs(md.at - bd.at) > SP.MATCH_WINDOW then return end
  if md.delta < 0 and bd.gainedPlan then
    if bd.prof and VP.Store and bd.prof ~= VP.Store.ProfKey() then
      local s = VP.Store.Spent(bd.prof)
      s.purchases = (tonumber(s.purchases) or 0) + math.floor(-md.delta)
      VP.RequestUpdate()
    else
      SP.Add("purchases", -md.delta, bd.step)
    end
  elseif md.delta > 0 and bd.lostProduct then
    SP.Add("sales", md.delta, bd.step)
  end
  SP.moneyDelta = nil
  SP.bagDelta = nil
end

function SP.OnMerchantMoney(money)
  if not merchantOpen() or type(money) ~= "number" then return end
  local before = SP.merchantMoney
  SP.merchantMoney = money
  if type(before) ~= "number" or before == money then return end
  SP.moneyDelta = { delta = money - before, at = wall() }
  tryMatch()
end

function SP.OnMerchantBags()
  if not merchantOpen() then return end
  local now = bagCounts()
  local before = SP.merchantBags or {}
  SP.merchantBags = now
  local prof = currentProf()
  local gainedPlan, lostProduct, gainedProf = false, false, nil
  local ench = VP.professions.ench
  for id, n in pairs(now) do
    if n > (before[id] or 0) then
      if planPurchase(prof, id) then gainedPlan = true; gainedProf = nil
      elseif ench and SP.ProfForItem(id) == "ench" then gainedPlan = true; gainedProf = "ench" end
    end
  end
  for id, n in pairs(before) do
    if n > (now[id] or 0) and levelingProduct(prof, id) then lostProduct = true end
  end
  if not gainedPlan and not lostProduct then return end
  SP.bagDelta = { gainedPlan = gainedPlan, lostProduct = lostProduct, at = wall(), step = stepKey(), prof = gainedProf }
  tryMatch()
end

-- Events --------------------------------------------------------------------

VP.On("PLAYER_MONEY", function()
  if VP.InGroupInstance() then return end
  local money = VP.Safe(GetMoney)
  if SP.OnMoney(money) then return end
  SP.OnMerchantMoney(money)
end)

VP.On("BAG_UPDATE", function()
  if VP.InGroupInstance() then return end
  SP.OnMerchantBags()
end)

VP.On("MERCHANT_SHOW", function() SP.SnapshotMerchant() end)
VP.On("MERCHANT_UPDATE", function() SP.OnMerchantBags() end)
VP.On("MERCHANT_CLOSED", function()
  SP.merchantMoney = nil
  SP.merchantBags = nil
  SP.moneyDelta = nil
  SP.bagDelta = nil
end)

VP.On("TRAINER_SHOW", function() SP.trainerMoney = VP.Safe(GetMoney) end)
VP.On("TRAINER_CLOSED", function() SP.trainerMoney = nil end)

VP.On("CHAT_MSG_SYSTEM", function(_, msg)
  if VP.InGroupInstance() or type(msg) ~= "string" then return end
  if msg:find("Вы изучили новую способность", 1, true) or msg:find("Вы получили новый рецепт", 1, true)
      or msg:find("You have learned a new spell", 1, true) or msg:find("You have learned how to create", 1, true) then
    SP.OnLearned()
  end
end)

VP.On("PLAYER_ENTERING_WORLD", function()
  SP.DB()
end)
