-- VibeProf - UI
-- Draggable launcher button, compact main window.
-- Purchases, crafts and learning only happen from hardware clicks.

local VP = _G.VibeProf
local UI = {}
VP.UI = UI

local BUTTON_SIZE = 32
-- Default: just left of VibeExport's bottom-right button (-20, 40).
local DEFAULT_BUTTON = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -62, y = 40 }

local function applyPos(frame, saved, def)
  frame:ClearAllPoints()
  if type(saved) == "table" and saved.point and tonumber(saved.x) and tonumber(saved.y) then
    local ok = pcall(frame.SetPoint, frame, saved.point, UIParent, saved.relPoint or saved.point, saved.x, saved.y)
    if ok then return end
    frame:ClearAllPoints()
  end
  frame:SetPoint(def.point, UIParent, def.relPoint, def.x, def.y)
end

local function savePos(frame, key)
  local db = VP.InitDB()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  if point and x and y then
    db[key] = { point = point, relPoint = relPoint or point, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  end
end

local function backdrop(f, alpha)
  f:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropColor(0, 0, 0, alpha or 0.9)
end

-- Decision ------------------------------------------------------------------
-- Computes what the left click does now and what the label says.

local function buyListSorted(plan, list)
  local out = {}
  for id, n in pairs(list or {}) do
    if n > 0 then table.insert(out, { id = id, count = n }) end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end
UI.SortedList = buyListSorted

-- Next item to buy for the current step: first missing item (by list order).
function UI.NextBuy(plan)
  if not plan or not plan.current then return nil end
  local list = buyListSorted(plan, plan.buyNow)
  return list[1]
end

function UI.Decide(plan)
  local prof = plan.prof
  local P = VP.Planner
  local A = VP.Auction
  local C = VP.Craft
  local d = { click = "window" }

  if plan.state == "learn" then
    if C.TrainerOpen() then
      local i, label = C.NextTrainerService(plan)
      if i then
        d.click = "learn"; d.label = "ЛКМ: выучить " .. tostring(label)
      else
        d.label = "У тренера: выучить " .. prof.name
      end
    else
      d.label = "Иди " .. prof.trainerText .. ": выучить " .. prof.name
    end
    d.todo = "Выучи " .. prof.name .. " " .. prof.trainerText .. "."
    return d
  end

  if plan.state == "done" then
    local f = prof.finish
    d.label = "Ювелирка " .. prof.target .. ": " .. (f and f.quest or "готово")
    d.todo = f and f.text or "Цель достигнута."
    return d
  end

  if plan.rankNeeded then
    local r = plan.rankNeeded
    if C.TrainerOpen() then
      local i = C.NextTrainerService(plan)
      if i then d.click = "learn"; d.label = "ЛКМ: выучить " .. r.name
      else d.label = "У тренера: выучить " .. r.name end
    else
      d.label = "Иди " .. prof.trainerText .. ": выучить " .. r.name
    end
    d.todo = "Навык " .. plan.skill .. "/" .. plan.maxRank .. ": выучи ранг " .. r.name .. " " .. prof.trainerText .. "."
    return d
  end

  local step = plan.current
  local part = plan.part
  local buy = UI.NextBuy(plan)

  if buy then
    local name = P.ItemName(prof, buy.id)
    if A.IsOpen() then
      local kind = A.NextClickKind(buy.id)
      if kind == "buy" then
        local lot = A.results[1]
        d.click = "buy"
        local prefix = A.confirm and "ЛКМ: подтвердить покупку " or "ЛКМ: купить "
        d.label = prefix .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. " (" .. VP.Money(lot.unit) .. "/шт)"
      else
        d.click = "search"
        d.label = "ЛКМ: найти " .. name .. " x" .. buy.count
      end
    else
      d.label = "Иди к аукционеру: купить " .. name .. " x" .. buy.count
    end
    d.todo = "Купи " .. name .. " x" .. buy.count .. "."
    if part then d.todo = d.todo .. " Потом сделай " .. part.recipe.name .. " x" .. part.crafts .. "." end
    return d
  end

  -- Nothing to buy: craft.
  local spell, needed = C.TargetRecipe(plan)
  local recipe = spell and prof.recipes[spell]
  if recipe then
    local known = P.KnowsRecipe(prof, spell)
    if not known and recipe.source ~= "auto" then
      local verify = known == nil and not C.TrainerOpen()
      if verify then
        d.verifyRecipe = true
        d.label = "Открой окно ювелирного дела (проверить рецепты)"
      elseif C.TrainerOpen() and recipe.source == "trainer" then
        local i = C.NextTrainerService(plan)
        if i then d.click = "learn"; d.label = "ЛКМ: выучить " .. recipe.name
        else d.label = "Открой окно профессии: сделать " .. recipe.name end
      elseif recipe.source == "trainer" then
        d.label = "Иди " .. prof.trainerText .. ": выучить " .. recipe.name
      else
        d.label = "Нужен рецепт: " .. recipe.name
      end
      d.todo = "Рецепт " .. recipe.name .. ": " .. (recipe.designWhere or ("выучи " .. prof.trainerText)) .. "."
      if verify then
        d.todo = "Открой окно ювелирного дела (проверить рецепты): " .. recipe.name .. "."
      end
      if C.TradeSkillOpen(prof) then
        -- Check only the visible recipe list.
        local idx = C.FindRecipe(spell)
        if idx then
          d.click = "craft"
          d.label = "ЛКМ: сделать " .. recipe.name .. " x" .. tostring(needed)
          d.todo = "Сделай " .. recipe.name .. " x" .. tostring(needed) .. " (до навыка " .. tostring(part and part.to or step.step.to) .. ")."
        end
      end
      return d
    end
    if C.TradeSkillOpen(prof) then
      d.click = "craft"
      d.label = "ЛКМ: сделать " .. recipe.name .. " x" .. tostring(needed)
    else
      d.label = "Открой окно профессии: сделать " .. recipe.name .. " x" .. tostring(needed)
    end
    d.todo = "Сделай " .. recipe.name .. " x" .. tostring(needed) .. " (до навыка " .. tostring(step.step.to) .. ")."
    return d
  end

  d.label = "VibeProf"
  d.todo = ""
  return d
end

-- Refresh -------------------------------------------------------------------

local function fmtHave(plan, id)
  local b = plan.bags[id] or 0
  local k = plan.bank[id] or 0
  local m = plan.mail and plan.mail[id] or 0
  local s = tostring(b)
  if k > 0 then s = s .. "+" .. k .. "б" end
  if m > 0 then s = s .. ", на почте: " .. m end
  return s
end

-- Priority of the next action:
-- 1. Act on the window that is open: mailbox, vendor, trainer, auction house, profession.
-- 2. Collect mail that is waiting.
-- 3. Learn a missing rank or recipe.
-- 4. Buy missing materials.
-- 5. Open the Jewelcrafting window and craft.
-- Selling happens only at a vendor. The "go" message names one next place.
local function mailForStep(plan)
  local n, estimated = 0, false
  if plan.current and plan.current.gross then
    for id, c in pairs(plan.mail or {}) do
      if (plan.current.gross[id] or 0) > 0 then
        n = n + c
        if VP.Mail.IsEstimate(id) then estimated = true end
      end
    end
  end
  return n, estimated
end

local function mailCoversStep(plan)
  if not plan.current or not plan.current.gross then return false end
  local missingBags = false
  for id, need in pairs(plan.current.gross) do
    local have = (plan.bags[id] or 0) + (plan.bank[id] or 0) - ((plan.prof.reserve or {})[id] or 0)
    if have < need and (plan.mail[id] or 0) > 0 then missingBags = true end
  end
  return missingBags and UI.NextBuy(plan) == nil
end

-- Item whose purchase is hidden only by an unverified mail estimate.
function UI.EstimateBuy(plan)
  if not plan or not plan.current or not plan.current.gross then return nil end
  if UI.NextBuy(plan) then return nil end
  local best
  for id, need in pairs(plan.current.gross) do
    local mail = plan.mail and plan.mail[id] or 0
    local transit = plan.transit and plan.transit[id] or 0
    if transit > 0 and not plan.prof.crafted[id] then
      local have = (plan.bags[id] or 0) + (plan.bank[id] or 0) - ((plan.prof.reserve or {})[id] or 0)
      if have + mail < need and have + mail + transit >= need and (not best or id < best.id) then
        best = { id = id, count = need - have - mail }
      end
    end
  end
  return best
end

local function ahDecision(plan, buy)
  local prof = plan.prof
  local A = VP.Auction
  local name = VP.Planner.ItemName(prof, buy.id)
  local d = { click = "search", buy = buy }
  local kind = A.NextClickKind(buy.id)
  if kind == "buy" then
    local lot = A.results[1]
    d.click = "buy"
    local prefix = A.confirm and "ЛКМ: подтвердить покупку " or "ЛКМ: купить "
    d.label = prefix .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. " (" .. VP.Money(lot.unit) .. "/шт)"
  else
    d.label = "ЛКМ: найти " .. name .. " x" .. buy.count
  end
  d.todo = "Купи " .. name .. " x" .. buy.count .. "."
  return d
end

function UI.MailDecision(d, plan)
  local M = VP.Mail
  if not M then return d end
  local A, C = VP.Auction, VP.Craft
  local prof = plan.prof

  -- 1. Open contexts.
  if M.IsOpen() then
    if M.OpenAllRunning and M.OpenAllRunning() then
      local done, total = M.OpenAllProgress()
      local text = "Забираю почту: " .. tostring(done) .. "/" .. tostring(total)
      return { click = "mail", label = text .. ". ЛКМ: остановить", todo = text .. "." }
    end
    local n, hidden = M.OpenAllCount and M.OpenAllCount() or 0, 0
    if M.OpenAllCount then n, hidden = M.OpenAllCount() end
    if n > 0 or hidden > 0 then
      return { click = "mail", label = "ЛКМ: забрать всю почту (" .. (n + hidden) .. " писем)",
        todo = "Забери всю почту левым кликом. Повторный клик останавливает." }
    end
  end
  if d.click == "sell" then return d end
  if C.TrainerOpen() and (d.click == "learn" or plan.state == "learn" or plan.rankNeeded) then return d end

  if A.IsOpen() and plan.state == "level" and not plan.rankNeeded then
    if M.HasPending() then
      return { click = "wait", label = "Жду подтверждения покупки", todo = "Жду подтверждения покупки на аукционе." }
    end
    local buy = UI.NextBuy(plan)
    if buy then return d end
    local est = UI.EstimateBuy(plan)
    if est then
      local name = VP.Planner.ItemName(prof, est.id)
      if M.buyOverride == est.id then
        local nd = ahDecision(plan, est)
        nd.estimateOverride = true
        return nd
      end
      return { click = "estimate", buy = est,
        label = "В пути: " .. name .. ". ЛКМ ещё раз: всё равно купить",
        todo = "По оценке " .. name .. " на почте. Зайди на почту и проверь. Если письма нет, нажми ещё раз, чтобы купить." }
    end
    return d
  end

  -- 2. Mail waiting elsewhere.
  local n, estimated = mailForStep(plan)
  if n > 0 and not M.IsOpen() and plan.state ~= "learn" then
    if d.click == "craft" then
      local spell = C.TargetRecipe(plan)
      local recipe = spell and prof.recipes[spell]
      local can = recipe ~= nil
      if recipe then
        for _, rg in ipairs(recipe.reagents) do
          local have = (plan.bags[rg[1]] or 0) - ((prof.reserve or {})[rg[1]] or 0)
          if have < rg[2] then can = false end
        end
      end
      if can then return d end
    end
    local buy = UI.NextBuy(plan)
    if mailCoversStep(plan) or (not buy and n > 0 and d.click ~= "learn" and not plan.rankNeeded) then
      if estimated then
        return { click = "window", label = "На почте (оценка) - проверь почтовый ящик (" .. n .. " шт.)",
          todo = "По оценке на почте материалов: " .. n .. " шт. Открой почтовый ящик и проверь." }
      end
      return { click = "window", label = "Забери с почты (" .. n .. " шт.)",
        todo = "Забери с почты материалы: " .. n .. " шт." }
    end
    if buy and not plan.rankNeeded and d.click ~= "learn" then
      local name = VP.Planner.ItemName(prof, buy.id)
      return { click = "window", label = "Забери с почты (" .. n .. " шт.)",
        todo = "Забери с почты материалы: " .. n .. " шт. Потом купи " .. name .. " x" .. buy.count .. "." }
    end
  end

  -- 3-5. Learning, buying and crafting are already decided in this order by UI.Decide.
  return d
end

-- Mark decisions whose left click should open the Jewelcrafting window.
function UI.MarkOpenJC(d, plan)
  if not d or not plan then return d end
  local C = VP.Craft
  if C.TradeSkillOpen(plan.prof) then return d end
  if d.click ~= "window" then return d end
  local label = d.label or ""
  if d.verifyRecipe or label:find("Открой окно профессии", 1, true) or label:find("Открой окно ювелирного дела", 1, true) then
    d.openJC = true
    if not label:find("^ЛКМ:", 1) then
      d.label = "ЛКМ: открыть ювелирное дело" .. (d.verifyRecipe and " (проверить рецепты)" or "")
      if not d.verifyRecipe and plan.part then
        d.label = d.label .. ": сделать " .. plan.part.recipe.name
      end
    end
  end
  return d
end

-- Bag space: warn when the next craft or mail collection would not fit.
function UI.SpaceDecision(d, plan)
  local SP = VP.Space
  if not SP or not d or not plan then return d end
  if d.click == "sell" then return d end
  local prof = plan.prof
  local problem = false

  if d.click == "craft" then
    local spell, needed = VP.Craft.TargetRecipe(plan)
    local recipe = spell and prof.recipes[spell]
    if recipe then
      local fit = SP.CraftLimit(prof, recipe, math.max(needed or 1, 1))
      if fit == 0 then problem = true end
    end
  elseif d.click == "mail" then
    local e = VP.Mail.NextAttachment()
    if e and SP.SlotsFor(e.id, e.count) > (SP.FreeSlots(prof, e.id) or math.huge) then
      problem = true
    end
  elseif VP.Mail and VP.Mail.bagsFull and (plan.mailTotal or 0) > 0 then
    problem = true
  end
  if VP.Mail and VP.Mail.bagsFull and not problem then
    -- Clear the flag once there is room again.
    local free = SP.FreeSlots(prof, nil)
    if free and free > 0 then VP.Mail.bagsFull = nil end
  end
  if not problem then return d end

  local n, value = plan.sellItems or 0, plan.sellValue or 0
  local text = "Мало места в сумках: продай вещи от прокачки торговцу"
  if n > 0 then text = text .. " (" .. n .. " шт., ~" .. VP.Money(value) .. ")" end
  return { click = "window", space = true, label = text, todo = text .. "." }
end

-- Next 2-3 actions after the current one, in priority order.
function UI.NextActions(d, plan)
  local out = {}
  if not plan or not plan.current then return out end
  local prof = plan.prof
  local function add(s) if #out < 3 then out[#out + 1] = s end end

  local mailN = 0
  if plan.current.gross then
    for id, c in pairs(plan.mail or {}) do
      if (plan.current.gross[id] or 0) > 0 then mailN = mailN + c end
    end
  end
  if mailN > 0 and not (d and d.click == "mail") then
    add("забрать почту " .. mailN .. " шт.")
  end

  if plan.rankNeeded and not (d and d.click == "learn") then
    add("выучить " .. prof.name .. ": " .. plan.rankNeeded.name .. " (тренер)")
  end

  local buys = UI.SortedList(plan, plan.buyNow)
  for _, b in ipairs(buys) do
    if not (d and d.buy and d.buy.id == b.id) then
      add("купить " .. VP.Planner.ItemName(prof, b.id) .. " x" .. b.count)
    elseif d and (d.click == "search" or d.click == "buy") then
      -- current action is this purchase
    end
  end

  if plan.extraCrafts then
    for id, n in pairs(plan.extraCrafts) do
      if n > 0 then
        local spell = prof.crafted[id]
        local r = spell and prof.recipes[spell]
        if r then add("сделать " .. r.name .. " x" .. n) end
      end
    end
  end

  if plan.current then
    for _, part in ipairs(plan.current.parts) do
      if part.crafts > 0 and not (d and d.click == "craft") then
        local known = VP.Planner.KnowsRecipe(prof, part.spell)
        if known == false and part.recipe.source == "trainer" then
          add("выучить " .. part.recipe.name .. " (тренер)")
        end
        add("сделать " .. part.recipe.name .. " x" .. part.crafts)
      end
    end
  end
  if plan.next then
    local names = {}
    for _, part in ipairs(plan.next.parts) do names[#names + 1] = part.recipe.name .. " x" .. part.crafts end
    add("дальше по плану: " .. table.concat(names, " + "))
  end
  return out
end

function VP.Refresh()
  if not VP.IsActive() then return end
  local db = VP.InitDB()
  local prof = VP.professions[db.prof] or VP.professions.jc
  if VP.Craft.TradeSkillOpen(prof) then VP.Planner.CacheTradeSkill(prof) end
  if VP.Recipes and VP.Craft.TrainerOpen() then VP.Recipes.ScanTrainer(false) end
  local plan = VP.Planner.Build(prof.key)
  VP.plan = plan

  -- AH results
  VP.Auction.CheckTimeout()
  local buy = UI.NextBuy(plan)
  if not buy and VP.Auction.IsOpen() then
    local est = UI.EstimateBuy and UI.EstimateBuy(plan)
    if est and VP.Mail.buyOverride == est.id then buy = est end
  end
  if buy and VP.Auction.IsOpen() then
    if VP.Auction.itemID ~= buy.id then
      VP.Auction.results = nil
    end
    VP.Auction.CollectResults(prof, buy.count)
  end

  local d = UI.Decide(plan)
  -- At a vendor: left click sells finished leveling products.
  plan.sellList, plan.sellItems, plan.sellValue, plan.sellStacks = VP.Sell.BuildList(plan)
  if VP.Sell.IsOpen() and plan.sellStacks > 0 then
    d = { click = "sell", todo = d.todo,
      label = "ЛКМ: продать " .. plan.sellItems .. " вещей от прокачки (~" .. VP.Money(plan.sellValue) .. ")" }
    if plan.sellStacks > VP.Sell.MAX_PER_CLICK then
      d.label = d.label .. ", за раз до " .. VP.Sell.MAX_PER_CLICK .. " стопок"
    end
  end
  VP.Auction.CheckTimeout()
  d = UI.MailDecision(d, plan)
  d = UI.MarkOpenJC(d, plan)
  d = UI.SpaceDecision(d, plan)
  d.nextActions = UI.NextActions(d, plan)
  VP.decision = d
  UI.UpdateLauncher(d, plan)
  UI.UpdateSecure(d, plan)
  if UI.window and UI.window:IsShown() then UI.UpdateWindow(d, plan) end
  if UI.RefreshLauncherTooltip then UI.RefreshLauncherTooltip() end
end

-- Perform the decided action. Only called from OnClick handlers.
-- Temporary on-screen hint. Left-click never opens the main window.
function UI.ShowHint(text)
  text = VP.Clean(text or "VibeProf")
  if not UI.hint then
    local f = CreateFrame("Frame", "VibeProfHint", UIParent)
    f:SetSize(600, 80)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("CENTER", f, "CENTER", 0, 0)
    fs:SetWidth(600)
    fs:SetJustifyH("CENTER")
    fs:SetTextColor(1, 0.82, 0)
    f.text = fs
    f:SetScript("OnUpdate", function(self, elapsed)
      self.remaining = (self.remaining or 0) - (elapsed or 0)
      if self.remaining <= 0 or not VP.IsActive() then self:Hide() end
    end)
    UI.hint = f
  end
  local f = UI.hint
  f.text:SetText(text)
  f.remaining = 2.5
  f:Show()
end

function UI.Perform(d)
  if not VP.IsActive() then return end
  local plan = VP.plan
  if not d or not plan then UI.ShowHint("VibeProf: сейчас нет доступного действия"); return end
  local prof = plan.prof
  local msg
  if d.click == "search" then
    local buy = d.buy or UI.NextBuy(plan)
    if buy then VP.Auction.Search(prof, buy.id) end
  elseif d.click == "buy" then
    local buy = d.buy or UI.NextBuy(plan)
    VP.Auction.Buy(prof, buy and buy.count or nil)
  elseif d.click == "estimate" then
    VP.Mail.buyOverride = d.buy and d.buy.id or nil
    UI.ShowHint(d.label)
  elseif d.click == "craft" then
    msg = VP.Craft.DoCraft(plan)
  elseif d.click == "learn" then
    msg = VP.Craft.Learn(plan)
  elseif d.click == "sell" then
    msg = VP.Sell.Sell(plan)
  elseif d.click == "mail" then
    msg = VP.Mail.ToggleOpenAll()
  elseif d.click == "wait" then
    UI.ShowHint(d.label or "Жду подтверждения покупки")
  else
    local text = d.label or d.todo or "VibeProf"
    if plan and UI.LauncherText then text = UI.LauncherText(d, plan) end
    UI.ShowHint(text)
  end
  if msg then VP.Print(msg) end
  VP.RequestUpdate()
end

local function utf8chars(s)
  local out = {}
  for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
  return out
end

-- Shared details for the launcher tooltip and the main window.
function UI.ContextLines(d, plan)
  local out = {}
  if not plan then return out end
  local A = VP.Auction
  if A.IsOpen() then
    local buy = UI.NextBuy(plan)
    if buy then
      local name = VP.Planner.ItemName(plan.prof, buy.id)
      out[#out + 1] = "Аукцион: " .. name .. ", ещё нужно " .. buy.count .. " шт."
      if A.itemID == buy.id and A.results and A.results[1] then
        local lot = A.results[1]
        out[#out + 1] = "Текущий лот: " .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. " (" .. VP.Money(lot.unit) .. "/шт)"
      end
      local cap = A.Cap(plan.prof, buy.id)
      local pct = VP.InitDB().capPercent or 130
      if cap then
        out[#out + 1] = "Потолок цены (" .. pct .. "%): " .. VP.Money(cap) .. "/шт"
      else
        out[#out + 1] = "Потолок цены: нет цены Аукционатора, покупка с подтверждением"
      end
    else
      out[#out + 1] = "Аукцион: для этого шага докупать ничего не нужно"
    end
    if A.status then out[#out + 1] = A.status end
    out[#out + 1] = "Потрачено на аукционе за сессию: " .. VP.Money(A.spent)
  end
  return out
end

-- Launcher ------------------------------------------------------------------

function UI.CreateButton()
  if UI.button then return UI.button end
  local db = VP.InitDB()
  local btn = CreateFrame("Button", "VibeProfButton", UIParent, "SecureActionButtonTemplate")
  btn:SetSize(BUTTON_SIZE, BUTTON_SIZE)
  btn:SetFrameStrata("MEDIUM")
  btn:SetMovable(true)
  btn:SetClampedToScreen(true)
  btn:EnableMouse(true)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")

  local icon = btn:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Gem_02")
  icon:SetSize(BUTTON_SIZE - 8, BUTTON_SIZE - 8)
  icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(BUTTON_SIZE + 20, BUTTON_SIZE + 20)
  border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  btn.icon = icon
  btn.border = border

  btn:SetScript("OnDragStart", function(self) self:StartMoving() end)
  btn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePos(self, "button")
    self.justDragged = true
  end)
  -- PostClick keeps the secure template's own click handler intact.
  btn:SetScript("PostClick", function(self, mouseButton)
    if self.justDragged then self.justDragged = nil; return end
    local ok, err = pcall(function()
      if mouseButton == "RightButton" then
        UI.ToggleWindow()
      elseif self.secureOpen and VP.decision and VP.decision.openJC then
        -- The secure attribute opens the profession window.
        return
      else
        UI.Perform(VP.decision)
      end
    end)
    if not ok then
      VP.RecordError("клик", err)
      VP.Print("|cffff4040Ошибка клика:|r " .. tostring(err))
    end
  end)
  btn:SetScript("OnEnter", function(self)
    self.hovered = true
    if VP.IsActive() then VP.Refresh() end
    UI.ShowLauncherTooltip(self)
  end)
  btn:SetScript("OnLeave", function(self)
    if UI.HideLauncherTooltip then UI.HideLauncherTooltip() end
    self.hovered = false
    GameTooltip:Hide()
  end)
  btn:SetScript("OnHide", function(self)
    if UI.HideLauncherTooltip and self.hovered then UI.HideLauncherTooltip() end
    self.hovered = false
  end)

  applyPos(btn, db.button, DEFAULT_BUTTON)
  UI.button = btn
  UI.UpdateLauncher(VP.decision, VP.plan)
  return btn
end

function UI.LauncherText(d, plan)
  local text = d and d.label or "VibeProf"
  local trainer, rest = text:match("^(Иди к тренеру ювелиров) %(Даларан, Тимоти Джонс%): (.+)$")
  if trainer then return trainer .. " (Даларан)\n" .. rest end
  local A = VP.Auction
  if not plan then return text end
  if d and (d.click == "search" or d.click == "buy") and A.IsOpen() then
    local buy = UI.NextBuy(plan)
    if buy and A.itemID == buy.id then
      local info = A.scanInfo
      local o = info and info.over
      if not (A.results and #A.results > 0) and o then
        local cmd = o.needPercent <= 1000 and ("/vibeprof cap " .. o.needPercent) or "выше максимума /vibeprof cap 1000"
        return "Дешевле всего: " .. VP.Money(o.unit) .. "/шт\nНа " .. VP.Money(o.excess) .. " выше потолка (+" .. o.excessPercent .. "%)\n" .. cmd
      end
      if d.click == "buy" and A.results and A.results[1] then
        local lot = A.results[1]
        local prefix = A.confirm and "ЛКМ: подтвердить " or "ЛКМ: купить "
        return prefix .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. "\n" .. lot.name .. ", " .. VP.Money(lot.unit) .. "/шт\nЕщё нужно " .. buy.count .. " шт."
      end
      if A.status and not A.waiting and not A.lastSearchOK then
        return text .. "\n" .. A.status
      end
    end
    if VP.Auction.spent > 0 and d.click == "search" then
      return text .. "\nПотрачено: " .. VP.Money(A.spent)
    end
  end
  if d and d.click == "sell" and plan.sellList and #plan.sellList > 0 then
    local first = plan.sellList[1]
    local second = first.name .. " x" .. first.count
    if #plan.sellList > 1 then second = second .. " и ещё " .. (#plan.sellList - 1) end
    return "ЛКМ: продать " .. plan.sellItems .. " вещей от прокачки\n~" .. VP.Money(plan.sellValue) .. ": " .. second
  end
  return text
end

function UI.HasAction(d)
  local c = d and d.click
  return c == "search" or c == "buy" or c == "craft" or c == "learn" or c == "sell" or c == "mail"
    or (d and d.openJC) or c == "estimate"
end

-- Secure attributes: left click opens Jewelcrafting only when that is the next action.
function UI.UpdateSecure(d, plan)
  local btn = UI.button
  if not btn or not btn.SetAttribute then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if VP.InCombat() then return end
  local want = d and d.openJC and VP.IsActive()
  if want then
    local name = VP.Safe(GetSpellInfo, 25229)
    if type(name) ~= "string" or name == "" then
      name = (plan and plan.prof and plan.prof.name) or "Ювелирное дело"
    end
    if btn.secureOpen and btn.secureSpell == name then return end
    btn:SetAttribute("type1", "spell")
    btn:SetAttribute("spell1", name)
    btn.secureOpen = true
    btn.secureSpell = name
  elseif btn.secureOpen or btn:GetAttribute("type1") ~= nil then
    btn:SetAttribute("type1", nil)
    btn:SetAttribute("spell1", nil)
    btn.secureOpen = false
    btn.secureSpell = nil
  end
end

function UI.UpdateLauncher(d, plan)
  local btn = UI.button
  if not btn then return end
  local available = UI.HasAction(d)
  btn.actionAvailable = available
  if available then
    btn.icon:SetAlpha(1)
    if btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
    btn.border:SetAlpha(1)
    btn.border:SetVertexColor(1, 0.88, 0.4)
  else
    btn.icon:SetAlpha(0.55)
    if btn.icon.SetDesaturated then btn.icon:SetDesaturated(true) end
    btn.border:SetAlpha(0.65)
    btn.border:SetVertexColor(0.65, 0.65, 0.65)
  end
end

-- Main window ---------------------------------------------------------------

local function makeButton(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 90, h or 22)
  b:SetText(text)
  return b
end

function UI.CreateWindow()
  if UI.window then return UI.window end
  local db = VP.InitDB()
  local f = CreateFrame("Frame", "VibeProfFrame", UIParent)
  f:SetSize(560, 560)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self, "window") end)
  backdrop(f, 0.95)
  applyPos(f, db.window, { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 })

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
  title:SetText("|cffffb347VibeProf|r")
  f.title = title

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)

  local scroll = CreateFrame("ScrollFrame", "VibeProfScrollFrame", f)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -30)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 50)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(536, 480)
  scroll:SetScrollChild(child)
  scroll:EnableMouseWheel(true)
  f.scroll = scroll
  f.child = child
  f.offset = 0
  scroll:SetScript("OnMouseWheel", function(self, delta)
    UI.ScrollWindow((f.offset or 0) - (delta or 0) * 42)
  end)

  local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 36)
  hint:SetText("")
  f.scrollHint = hint

  local body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  body:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
  body:SetWidth(536)
  body:SetJustifyH("LEFT")
  body:SetJustifyV("TOP")
  f.body = body
  f.blocks = { body }
  f.grid = {}

  local act = makeButton(f, "Действие", 150, 22)
  act:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 10)
  act:SetScript("OnClick", function()
    local ok, err = pcall(UI.Perform, VP.decision)
    if not ok then VP.RecordError("клик", err); VP.Print("|cffff4040Ошибка клика:|r " .. tostring(err)) end
  end)
  f.act = act

  local alt = makeButton(f, "Другой рецепт", 120, 22)
  alt:SetPoint("LEFT", act, "RIGHT", 6, 0)
  alt:SetScript("OnClick", function()
    local ok, err = pcall(function()
    local plan = VP.plan
    if plan and plan.current and #plan.current.step.options > 1 then
      VP.Planner.CycleOption(plan.prof, plan.current.step.id)
      VP.Refresh()
    end
    end)
    if not ok then VP.RecordError("клик", err) end
  end)
  f.alt = alt

  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "VibeProfFrame") end
  UI.window = f
  return f
end

local function stepName(sp)
  local names = {}
  for _, p in ipairs(sp.parts) do table.insert(names, p.recipe.name) end
  return table.concat(names, " + ")
end

local CONTENT_W = 536
local COLS = {
  { title = "Материал", x = 0,   w = 210, align = "LEFT" },
  { title = "нужно",    x = 210, w = 46,  align = "CENTER" },
  { title = "есть",     x = 256, w = 42,  align = "CENTER" },
  { title = "на почте", x = 298, w = 68,  align = "CENTER" },
  { title = "купить",   x = 366, w = 56,  align = "CENTER" },
  { title = "цена/шт",  x = 424, w = 112, align = "LEFT" },
}

local function tableRows(plan, total)
  local out = {}
  if not VP.Tooltip then return out end
  for _, r in ipairs(VP.Tooltip.MaterialRows(plan, total)) do
    if not r.crafted then out[#out + 1] = r end
  end
  return out
end

function UI.ScrollWindow(offset)
  local f = UI.window
  if not f then return end
  local max = math.max(0, (f.contentHeight or 0) - (f.viewHeight or 480))
  offset = math.max(0, math.min(max, tonumber(offset) or 0))
  f.offset = offset
  f.scroll:SetVerticalScroll(offset)
end

local function heightOf(fs, text)
  local h = fs.GetStringHeight and fs:GetStringHeight()
  if type(h) == "number" and h > 0 then return h end
  local width = fs._w or CONTENT_W
  local lines = 0
  for line in ((text or "") .. "\n"):gmatch("(.-)\n") do
    local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local n = #utf8chars(plain)
    lines = lines + math.max(1, math.ceil(n * 6 / math.max(20, width)))
  end
  return lines * 13
end

local function layoutWindow(f, content, tables)
  local y = 0
  local blocks, cells = 0, 0

  local function textBlock(text)
    text = VP.Clean(text):gsub("^\n+", ""):gsub("\n+$", "")
    if text == "" then return end
    blocks = blocks + 1
    local fs = f.blocks[blocks]
    if not fs then
      fs = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetJustifyH("LEFT")
      fs:SetJustifyV("TOP")
      fs:SetWidth(CONTENT_W)
      f.blocks[blocks] = fs
    end
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -y)
    fs:SetWidth(CONTENT_W)
    fs._w = CONTENT_W
    fs:SetText(text)
    fs:Show()
    y = y + heightOf(fs, text) + 10
  end

  local function tableRow(values)
    local rowH = 13
    for c, spec in ipairs(COLS) do
      cells = cells + 1
      local fs = f.grid[cells]
      if not fs then
        fs = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.grid[cells] = fs
      end
      local value = VP.Clean(values[c] or "")
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", f.child, "TOPLEFT", spec.x, -y)
      fs:SetWidth(spec.w - 3)
      fs._w = spec.w - 3
      fs:SetJustifyH(spec.align)
      fs:SetJustifyV("TOP")
      fs:SetText(value)
      fs:Show()
      rowH = math.max(rowH, heightOf(fs, value))
    end
    f.renderedRows = f.renderedRows + 1
    y = y + rowH + 3
  end

  f.renderedRows = 0
  local plain = {}
  local pos = 1
  while pos <= #content do
    local a, b, key = content:find("\1(%w+)\1", pos)
    local chunk = content:sub(pos, a and (a - 1) or #content)
    textBlock(chunk)
    plain[#plain + 1] = chunk
    if not a then break end
    local t = tables[key]
    if t then
      local header = {}
      for c, spec in ipairs(COLS) do header[c] = "|cffffd100" .. spec.title .. "|r" end
      if #t.rows > 0 then
        -- Keep the heading directly attached to its table.
        y = math.max(0, y - 7)
        tableRow(header)
        for _, r in ipairs(t.rows) do
          local c = VP.Tooltip.RowColor(r)
          local function v(x) return c .. tostring(x) .. "|r" end
          local price = r.price and (VP.Money(r.price)) or "цена ?"
          tableRow({ v(r.name), v(r.need), v(r.have), v(r.mail) .. ((r.transit or 0) > 0 and (" + " .. r.transit .. " в пути") or ""), v(r.buy), price })
          plain[#plain + 1] = VP.Tooltip.RowText(r, true) .. "\n"
        end
        local sum, unknown = 0, false
        for _, r in ipairs(t.rows) do
          if r.buy > 0 then
            if r.price then sum = sum + r.price * r.buy else unknown = true end
          end
        end
        local foot = "  Примерно: " .. VP.Money(sum) .. (unknown and " + ?" or "")
        textBlock(foot)
        plain[#plain + 1] = foot .. "\n"
      else
        textBlock("  ничего")
        plain[#plain + 1] = "  ничего\n"
      end
    end
    pos = b + 1
  end
  for i = blocks + 1, #f.blocks do f.blocks[i]:Hide() end
  for i = cells + 1, #f.grid do f.grid[i]:Hide() end
  f.fullText = VP.Clean(table.concat(plain))

  local screenH = UIParent:GetHeight()
  if type(screenH) ~= "number" or screenH <= 0 then screenH = 700 end
  local maxH = math.max(300, math.min(700, screenH - 60))
  local desired = y + 80
  local winH = math.min(maxH, math.max(260, desired))
  f:SetHeight(winH)
  f.contentHeight = y
  f.viewHeight = winH - 80
  f.child:SetHeight(math.max(1, y))
  UI.ScrollWindow(f.offset or 0)
  f.scrollHint:SetText(y > f.viewHeight and "Колесо мыши: прокрутка" or "")
end

function UI.UpdateWindow(d, plan)
  local f = UI.window
  if not f then return end
  local prof = plan.prof
  local s = ""
  if plan.learned then
    s = s .. prof.name .. ": |cffffffff" .. plan.skill .. "/" .. plan.maxRank .. "|r\n"
  else
    s = s .. prof.name .. ": |cffffffffне изучено|r\n"
  end
  if plan.current then
    local st = plan.current
    s = s .. "Шаг " .. st.index .. ": навык " .. st.step.from .. "-" .. st.step.to .. ", " .. stepName(st)
    if #st.step.options > 1 then
      s = s .. "  |cffaaaaaa(вариант " .. st.optionIndex .. "/" .. #st.step.options .. (st.reason == "manual" and ", выбран" or ", авто") .. ")|r"
    end
    s = s .. "\n"
  end
  s = s .. "\n|cffffd100Сейчас:|r " .. (d.todo or "") .. "\n"
  if VP.Auction.IsOpen() then
    local ctx = UI.ContextLines(d, plan)
    for i, l in ipairs(ctx) do
      s = s .. (i == 1 and "|cffffd100" .. l .. "|r" or "  " .. l) .. "\n"
    end
    if d and d.click == "search" and VP.Auction.scanInfo and VP.Auction.scanInfo.over then
      s = s .. "  " .. UI.LauncherText(d, plan):gsub("\n", "\n  ") .. "\n"
    end
  elseif VP.Auction.status then
    s = s .. "|cffffd100Аукцион:|r " .. VP.Auction.status .. "\n"
  end
  local tables = {
    now = { rows = tableRows(plan, false) },
    total = { rows = tableRows(plan, true) },
  }
  s = s .. "\n|cffffd100Материалы для этого шага|r\n\1now\1"
  s = s .. "\n|cffffd100Материалы до " .. prof.target .. "|r\n\1total\1"
  if plan.extraCrafts then
    for id, n in pairs(plan.extraCrafts) do
      if n > 0 then s = s .. "Дополнительно сделать: " .. VP.Planner.ItemName(prof, id) .. " x" .. n .. "\n" end
    end
  end
  if plan.next then
    s = s .. "\n|cffffd100Дальше:|r шаг " .. plan.next.index .. " (" .. plan.next.step.from .. "-" .. plan.next.step.to .. "): " .. stepName(plan.next) .. "\n"
  end
  if (prof.tool) and (plan.owned[prof.tool] or 0) == 0 then
    s = s .. "\n|cffff4040Нет предмета:|r " .. VP.Planner.ItemName(prof, prof.tool) .. " (продаёт торговец товаров для ювелиров)\n"
  end
  if plan.bankCachedAt then
    s = s .. "\n|cff888888Есть = сумки + банк. Банк учтён по последнему открытию.|r"
  else
    s = s .. "\n|cff888888Банк ещё не открывался: вещи в банке не учтены.|r"
  end
  s = s .. "\n|cffffd100Можно продать торговцу|r (готовые вещи от прокачки):\n"
  if plan.sellList and #plan.sellList > 0 then
    for _, e in ipairs(plan.sellList) do
      s = s .. "  " .. e.name .. " x" .. e.count .. "  " .. VP.Money(e.total) .. "\n"
    end
    s = s .. "  Всего: " .. plan.sellItems .. " шт. примерно за " .. VP.Money(plan.sellValue) .. "\n"
  else
    s = s .. "  ничего\n"
  end
  if VP.Spend then
    local t = VP.Spend.Totals()
    s = s .. "\n\n|cffffd100Деньги|r\n"
    s = s .. "Золото: " .. VP.MoneyFull(VP.Safe(GetMoney) or 0) .. "\n"
    s = s .. "Потрачено на покупки: " .. VP.MoneyFull(t.purchases) .. "\n"
    s = s .. "Потрачено на обучение: " .. VP.MoneyFull(t.training) .. "\n"
    s = s .. "Получено от продаж: " .. VP.MoneyFull(t.sales) .. "\n"
    s = s .. "|cffffd100Итого на прокачку: " .. VP.MoneyFull(t.net) .. "|r\n"
    local profSteps = prof.steps or {}
    local any = false
    for _, st in ipairs(profSteps) do
      local e = t.steps[st.id]
      if type(e) == "table" and ((e.purchases or 0) + (e.training or 0) + (e.sales or 0)) > 0 then
        if not any then s = s .. "По шагам:\n"; any = true end
        local names = {}
        for _, o in ipairs(st.options) do
          for _, part in ipairs(o.parts) do
            local r = prof.recipes[part[1]]
            if r then names[#names + 1] = r.name end
          end
          if #st.options > 1 then break end
        end
        local net = (e.purchases or 0) + (e.training or 0) - (e.sales or 0)
        s = s .. "  " .. st.from .. "-" .. st.to .. " " .. table.concat(names, " / ") .. ": " .. VP.MoneyFull(net) .. "\n"
      end
    end
    local other = t.steps.other
    if type(other) == "table" and ((other.purchases or 0) + (other.training or 0) + (other.sales or 0)) > 0 then
      local net = (other.purchases or 0) + (other.training or 0) - (other.sales or 0)
      s = s .. "  без шага: " .. VP.MoneyFull(net) .. "\n"
    end
  end
  if VP.Auction.spent > 0 then
    s = s .. "\n|cff888888Потрачено на аукционе: " .. VP.Money(VP.Auction.spent) .. "|r"
  end
  if plan.bankCachedAt and time and time() - plan.bankCachedAt > 7 * 86400 then
    s = s .. "\n|cffffd100банк: давно не открывали|r"
  end
  if VP.lastError then
    s = s .. "\n|cffff4040Последняя ошибка:|r " .. tostring(VP.lastError)
  end
  layoutWindow(f, s, tables)
  local action = VP.Clean((d.label or ""):gsub("^ЛКМ: ", ""):gsub("\n", " "))
  local ac = utf8chars(action)
  if #ac > 20 then
    for i = #ac, 21, -1 do ac[i] = nil end
    action = table.concat(ac) .. "..."
  end
  f.act:SetText(d.click == "window" and "Подсказка" or action)
  if plan.current and #plan.current.step.options > 1 then f.alt:Show() else f.alt:Hide() end
end

function UI.ShowWindow()
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  f:Show()
  VP.Refresh()
end

function UI.ToggleWindow()
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  if f:IsShown() then f:Hide() else UI.ShowWindow() end
end

-- State ---------------------------------------------------------------------

function UI.ApplyState()
  local db = VP.InitDB()
  local active = VP.IsActive()
  if not active then
    if UI.hint then UI.hint:Hide() end
    if UI.button then
      if UI.HideLauncherTooltip and UI.button.hovered then UI.HideLauncherTooltip() end
      UI.button.hovered = false
      UI.button:Hide()
    end
    if UI.window then UI.window:Hide() end
    return
  end
  if not UI.button then
    if VP.InCombat() then return end
    UI.CreateButton()
  end
  if db.hidden then UI.button:Hide() else UI.button:Show() end
  VP.RequestUpdate()
end

function UI.ResetPositions()
  local db = VP.InitDB()
  db.button = nil
  db.window = nil
  db.hidden = false
  if UI.button then applyPos(UI.button, nil, DEFAULT_BUTTON) end
  if UI.window then applyPos(UI.window, nil, { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 }) end
  -- Last resort: drop session state that could otherwise stick.
  if VP.Auction and VP.Auction.ClearSession then VP.Auction.ClearSession() end
  if VP.Mail then
    VP.Mail.buyOverride = nil
    if VP.Mail.DiscardPending then VP.Mail.DiscardPending() end
    VP.InitDB().mailBuys = {}
    VP.InitDB().mail = {}
  end
  VP.lastError = nil
  VP.RequestUpdate()
end

function UI.Init()
  if VP.InCombat() then return end
  UI.CreateButton()
  UI.CreateWindow()
  UI.ApplyState()
  VP.RequestUpdate()
end
