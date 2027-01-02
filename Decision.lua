-- VibeAITools - decision: what the left click does now and what the label says
local VP = _G.VibeProf
local UI = VP.UI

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

-- Bulk mode is shopping while it is on, the skill is below the target and something is missing.
function UI.BulkShopping(plan)
  if not plan or not plan.bulk or not plan.current then return false end
  if (plan.skill or 0) >= plan.bulk.target then return false end
  for _, n in pairs(plan.bulk.buy) do if n > 0 then return true end end
  return false
end

function UI.BulkNext(plan)
  local prof = plan.prof
  local current = plan.buyNow or {}
  local A = VP.Auction
  local ahOpen = A and A.IsOpen and A.IsOpen()
  local best
  for id, n in pairs(plan.bulk.buy) do
    if n > 0 then
      local unavail = (ahOpen and A.IsUnavailable and A.IsUnavailable(id)) and 1 or 0
      local rank = (current[id] or 0) > 0 and 0 or 1
      if not best or unavail < best.unavail
          or (unavail == best.unavail and (rank < best.rank or (rank == best.rank and id < best.id))) then
        best = { id = id, count = n, rank = rank, unavail = unavail }
      end
    end
  end
  if best then return { id = best.id, count = best.count } end
  return nil
end

-- Next item to buy for the current step: first missing item (by list order).
function UI.NextBuy(plan)
  if plan and plan.enchMode then
    local d = VP.decision
    if d and d.buy then return d.buy end
    return nil
  end
  if not plan or not plan.current then return nil end
  if UI.BulkShopping(plan) then return UI.BulkNext(plan) end
  local part = plan.part
  local design = part and part.recipe and part.recipe.design
  if design and plan.buyNow and (plan.buyNow[design] or 0) > 0
      and not VP.Planner.KnowsRecipe(plan.prof, part.spell) then
    return { id = design, count = plan.buyNow[design] }
  end
  local list = buyListSorted(plan, plan.buyNow)
  local A = VP.Auction
  if A and A.IsOpen and A.IsOpen() and A.IsUnavailable then
    for _, item in ipairs(list) do
      if not A.IsUnavailable(item.id) then return item end
    end
  end
  return list[1]
end

function UI._count(t, id) return tonumber(t and t[id]) or 0 end

local function acquired(plan, id)
  local prof = plan.prof
  local name = VP.Planner.ItemName(prof, id)
  if UI._count(plan.bags, id) > 0 then
    return "ЛКМ: выучи " .. name .. " x1 из сумок"
  elseif UI._count(plan.bank, id) > 0 then
    return "Иди в банк: забери " .. name .. " x1, затем выучи его левым кликом по VibeAITools"
  elseif UI._count(plan.mail, id) > UI._count(plan.transit, id) then
    return "Иди на почту: забери " .. name .. " x1"
  elseif UI._count(plan.transit, id) > 0 then
    return "Дождись письма в пути: " .. name .. " x1, затем иди на почту: забери " .. name .. " x1"
  elseif UI._count(plan.mail, id) > 0 then
    return "Иди на почту: забери " .. name .. " x1"
  end
end

function UI.FindDesign(id)
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local found = type(link) == "string" and tonumber((link:match("item:(%d+)")))
      if found == id then
        local _, _, locked = VP.Safe(GetContainerItemInfo, bag, slot)
        if not locked then return bag, slot end
      end
    end
  end
end

local function setDesignUse(d, plan, spell, recipe)
  local id = recipe.design
  if not id or UI._count(plan.bags, id) == 0 or VP.Planner.KnowsRecipe(plan.prof, spell) then return end
  local bag, slot = UI.FindDesign(id)
  d.designRecipe = recipe
  d.needsRecipe = true
  if bag then
    d.click = "design"
    d.useDesign = { id = id, spell = spell, bag = bag, slot = slot }
    d.instruction = acquired(plan, id)
  else
    d.click = "window"
    d.designLocked = id
    d.instruction = "Слот с предметом " .. VP.Planner.ItemName(plan.prof, id)
      .. " сейчас заблокирован (предмет в курсоре или перемещается). Жди: аддон повторит попытку сам, когда слот освободится"
  end
  d.label, d.todo = d.instruction, d.instruction
end

function UI._designDecision(d, plan, spell, recipe)
  local prof, P, A = plan.prof, VP.Planner, VP.Auction
  d.needsRecipe = true
  d.designRecipe = recipe
  local id = recipe.design
  local have = id and acquired(plan, id)
  if have then
    d.click = "window"
    d.instruction = have
    setDesignUse(d, plan, spell, recipe)
    if UI._count(plan.bags, id) > 0 then return d end
  elseif id then
    local name = recipe.name
    if A.IsOpen() and (UI._count(plan.buyNow, id) > 0) then
      local buy = { id = id, count = plan.buyNow[id] }
      d.buy = buy
      if A.NextClickKind(id) == "buy" then
        local lot = A.results[1]
        d.click = "buy"
        local prefix = A.confirm and "подтверди покупку эскиза: " or "купи эскиз: "
        d.instruction = "На аукционе: " .. prefix .. name .. " x1 за " .. VP.Money(lot.buyout) .. " (ЛКМ)"
      else
        d.click = "search"
        d.instruction = "На аукционе: купи эскиз: " .. name .. " x1 (ЛКМ: найди лот)"
      end
    elseif id then
      -- No planned purchase and nothing owned should not happen; recover by allowing the purchase.
      d.click = "window"
      if A.IsOpen() then
        d.click = "search"
        d.buy = { id = id, count = 1 }
        d.instruction = "На аукционе: купи эскиз: " .. name .. " x1 (ЛКМ: найди лот)"
      else
        d.instruction = "Иди к аукционеру: купи эскиз: " .. name .. " x1"
      end
    end
  else
    d.instruction = "Иди " .. prof.trainerText .. ": спроси, где взять рецепт " .. recipe.name
  end
  d.label = d.instruction
  d.todo = d.instruction .. "."
  if recipe.designVendor then d.todo = d.todo .. " " .. recipe.designVendor .. "." end
  return d
end

local function questInLog(title)
  local n = tonumber((VP.Safe(GetNumQuestLogEntries))) or 0
  for i = 1, n do
    local name, _, _, _, isHeader = VP.Safe(GetQuestLogTitle, i)
    if name == title and not isHeader then return true, complete end
  end
  return false
end

function UI._finishDecision(d, plan)
  local prof, P = plan.prof, VP.Planner
  local f = prof.finish
  d.click = "window"
  local text, nxt
  if not f then
    text = "Заверши прокачку: " .. prof.name .. " достиг " .. prof.target .. ". Продай готовые изделия торговцу"
    nxt = { "иди к любому торговцу и продай готовые изделия" }
  else
    local e = f.eye
    local r = e and prof.recipes[e.recipe]
    local tokens = UI._count(plan.owned, f.token)
    local chal = UI._count(plan.owned, f.questItem)
    local inLog = questInLog(f.quest)
    local daily = "Иди к Тимоти Джонсу (Даларан): возьми ежедневное задание ювелира и выполни его"
    if e and r and P.KnowsRecipe(prof, e.recipe) then
      local gems = UI._count(plan.bags, e.gem)
      if gems > 0 then
        if VP.Craft.TradeSkillOpen(prof) then
          text = "В окне ювелирного дела: сделай " .. r.name .. " x" .. math.min(gems, e.count)
        else
          text = "Открой окно ювелирного дела: сделай " .. r.name .. " x" .. math.min(gems, e.count)
          d.verifyRecipe = true
        end
      elseif UI._count(plan.bank, e.gem) > 0 then
        text = "Иди в банк: забери " .. P.ItemName(prof, e.gem) .. " x" .. UI._count(plan.bank, e.gem)
      else
        text = daily .. ", чтобы получить " .. P.ItemName(prof, e.gem)
      end
      nxt = { "сделай " .. r.name .. " (можно до " .. e.count .. ")", "выполни ежедневные задания ювелира в Даларане" }
    elseif e and r and acquired(plan, e.design) then
      text = acquired(plan, e.design)
      nxt = { "сделай " .. r.name, daily }
      if UI._count(plan.bags, e.design) > 0 then
        setDesignUse(d, plan, e.recipe, r)
        text = d.instruction
      end
    else
      if e and tokens >= 2 then
        text = "Иди к Тиффани Картье (Даларан): купи " .. P.ItemName(prof, e.design) .. " x1 за 2 " .. P.ItemName(prof, f.token)
      elseif inLog or chal > 0 then
        if chal > 0 then
          text = "Иди к Тимоти Джонсу (Даларан): " .. (inLog and "сдай" or "возьми и сдай") .. " квест " .. f.quest .. " (Кальцедоний x1)"
        else
          text = "Иди к аукционеру: купи Кальцедоний x1 для квеста " .. f.quest
        end
      else
        text = "Иди к Тимоти Джонсу (Даларан): возьми квест " .. f.quest .. " или ежедневное задание ювелира (знаков: " .. tokens .. "/2)"
      end
      nxt = {
        "собери 2 " .. P.ItemName(prof, f.token) .. " за ежедневные задания ювелира в Даларане (сейчас " .. tokens .. "/2)",
        "купи " .. (e and P.ItemName(prof, e.design) or "эскиз") .. " x1 у Тиффани Картье в Даларане",
        "сделай " .. (r and r.name or "огранку") .. " из ока дракона",
      }
      if e and tokens >= 2 then table.remove(nxt, 1) end
    end
  end
  if prof.milestone then
    local done = prof.name .. " прокачано до " .. prof.target
    d.label = done .. "\n" .. text
    d.instruction, d.todo = done .. ". " .. text, done .. ". " .. text
  else
    d.label, d.instruction, d.todo = text, text, text
  end
  d.finishActions = nxt
  return d
end

function UI.Milestone(plan)
  if not plan or not plan.learned or not plan.prof then return nil end
  local m = plan.prof.milestone
  if m and (plan.skill or 0) >= m.skill then return m.text end
end
UI.DesignDecision = UI._designDecision
UI.FinishDecision = UI._finishDecision
-- Materials may be owned but stored outside the bags.
function UI.MissingMaterial(plan, recipe)
  local prof, P = plan.prof, VP.Planner
  for _, rg in ipairs(recipe.reagents or {}) do
    local id, per = rg[1], rg[2]
    local have = math.max(0, UI._count(plan.bags, id) - ((prof.reserve or {})[id] or 0))
    if have < per then
      local lack = per - have
      local name = P.ItemName(prof, id)
      if UI._count(plan.bank, id) >= lack then
        return "Иди в банк: забери " .. name .. " x" .. UI._count(plan.bank, id) .. " для рецепта " .. recipe.name
      elseif UI._count(plan.transit, id) > 0 then
        local left = VP.Mail and VP.Mail.TransitRemaining and VP.Mail.TransitRemaining(id)
        return "Дождись доставки: " .. name .. " x" .. UI._count(plan.transit, id) .. ", затем проверь почтовый ящик"
          .. (left and (" (ожидание ещё ~" .. VP.Mail.FormatRemaining(left) .. ")") or "")
      elseif UI._count(plan.mail, id) > 0 then
        return "Иди к почтовому ящику: забери " .. name .. " x" .. UI._count(plan.mail, id)
      elseif prof.crafted and prof.crafted[id] then
        local sub = prof.recipes[prof.crafted[id]]
        return "Открой окно ювелирного дела: сделай " .. sub.name .. " x" .. lack .. " для рецепта " .. recipe.name
      else
        return "Иди к аукционеру: купи " .. name .. " x" .. lack .. " для рецепта " .. recipe.name
      end
    end
  end
  return nil
end

function UI.Decide(plan)
  local prof = plan.prof
  local P = VP.Planner
  local A = VP.Auction
  local C = VP.Craft
  local d = { click = "window" }

  if plan.state == "learn" and not plan.learned then
    d.done = true
    d.label = "У персонажа нет ювелирного дела"
    d.todo = d.label
    return d
  elseif plan.state == "learn" then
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
    return UI._finishDecision(d, plan)
  end

  if not plan.rankNeeded and plan.skill and plan.maxRank and plan.maxRank > 0 and plan.skill >= plan.maxRank and plan.skill < prof.target then
    d.instruction = "Иди " .. prof.trainerText .. ": спроси, как повысить предел навыка " .. plan.skill .. "/" .. plan.maxRank
    d.label, d.todo = d.instruction, d.instruction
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

  -- Learn any unlearned design already in the bags, whether bought at the AH or from an NPC.
  local ownedDesigns = {}
  if part and part.recipe.design then ownedDesigns[part.spell] = part.recipe end
  for spell, recipe in pairs(prof.recipes) do
    if recipe.design then ownedDesigns[spell] = recipe end
  end
  local order = {}
  for spell in pairs(ownedDesigns) do order[#order + 1] = spell end
  table.sort(order, function(a, b)
    local current = part and part.spell
    if (a == current) ~= (b == current) then return a == current end
    return a < b
  end)
  for _, spell in ipairs(order) do
    local recipe = ownedDesigns[spell]
    local req = recipe.colours and recipe.colours[1] or 0
    if UI._count(plan.bags, recipe.design) > 0 and not P.KnowsRecipe(prof, spell)
        and ((part and part.spell == spell) or (plan.skill or 0) >= req) then
      setDesignUse(d, plan, spell, recipe)
      return d
    end
  end

  -- Obtain or learn the current recipe before buying its materials.
  if part and part.crafts > 0 then
    local recipe = part.recipe
    local known = P.KnowsRecipe(prof, part.spell)
    local visible = C.TradeSkillOpen(prof) and C.FindRecipe(part.spell)
    if not known and recipe.source ~= "auto" and not visible then
      if recipe.source == "design" then
        return UI._designDecision(d, plan, part.spell, recipe)
      end
      if known == false and recipe.source ~= "trainer" then
        return UI._designDecision(d, plan, part.spell, recipe)
      end
    end
  end

  if part and part.crafts > 0 and part.recipe.source == "trainer"
      and P.KnowsRecipe(prof, part.spell) == false
      and not (C.TradeSkillOpen(prof) and C.FindRecipe(part.spell)) then
    if C.TrainerOpen() then
      local i, label = C.NextTrainerService(plan)
      if i then
        d.click = "learn"
        d.label = "У тренера ювелиров: нажми ЛКМ, чтобы выучить " .. tostring(label)
      else
        local req = part.recipe.colours and part.recipe.colours[1] or 0
        if plan.skill < req then
          d.label = "Дождись навыка " .. req .. ", затем иди " .. prof.trainerText .. ": выучи " .. part.recipe.name
        else
          d.label = "Закрой окно этого тренера и иди " .. prof.trainerText .. ": выучи " .. part.recipe.name
        end
      end
    else
      d.label = "Иди " .. prof.trainerText .. ": выучи " .. part.recipe.name
    end
    d.needsRecipe = true
    d.instruction = d.label
    d.todo = d.label
    return d
  end

  -- At the trainer, learn what is available now, including the next rank.
  if C.TrainerOpen() then
    local i, label = C.NextTrainerService(plan)
    if i then
      d.click = "learn"
      d.label = "У тренера ювелиров: нажми ЛКМ, чтобы выучить " .. tostring(label)
      d.todo = d.label
      return d
    end
  end

  if buy then
    local name = P.ItemName(prof, buy.id)
    if A.IsOpen() then
      local kind = A.NextClickKind(buy.id)
      if kind == "buy" then
        local lot = A.results[1]
        d.click = "buy"
        local prefix = A.confirm and "ЛКМ: подтвердить покупку " or "ЛКМ: купить "
        d.label = prefix .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. " (" .. VP.Money(lot.unit) .. "/шт)"
      elseif kind == "unavailable" then
        local u = A.UnavailableInfo(buy.id)
        local text = (u and u.status) or ("На аукционе нет предмета: " .. name)
        d.click = "unavailable"
        d.buy = buy
        d.unavailable = u
        d.label = text
        d.instruction = text
        d.todo = text
        return d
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
        d.needsRecipe = true
      else
        d.needsRecipe = true
        if C.TradeSkillOpen(prof) and C.FindRecipe(spell) then
          d.label = "Открой окно профессии: сделать " .. recipe.name
        else
          return UI._designDecision(d, plan, spell, recipe)
        end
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
    local missing = UI.MissingMaterial(plan, recipe)
    if missing then
      d.click = "window"
      d.instruction = missing
      d.label, d.todo = missing, missing
      return d
    end
    if (needed or 0) <= 0 then
      d.click = "window"
      d.verifyRecipe = not C.TradeSkillOpen(prof)
      d.instruction = "Открой окно ювелирного дела: проверь навык " .. tostring(plan.skill)
        .. " и выбери следующий рецепт, шаг завершён"
      if C.TradeSkillOpen(prof) then
        d.instruction = "Проверь фильтры и поиск в окне ювелирного дела, затем выбери рецепт для навыка " .. tostring(plan.skill)
      end
      d.label, d.todo = d.instruction, d.instruction
      return d
    end
    if C.TradeSkillOpen(prof) then
      d.click = "craft"
      d.label = "ЛКМ: сделать " .. recipe.name .. " x" .. tostring(needed)
      if not C.FindRecipe(spell) then
        d.instruction = "В окне ювелирного дела: раскрой разделы и сбрось фильтры и поиск, чтобы увидеть " .. recipe.name
        d.click = "window"
        d.label, d.todo = d.instruction, d.instruction
        return d
      end
    else
      d.label = "Открой окно профессии: сделать " .. recipe.name .. " x" .. tostring(needed)
    end
    d.todo = "Сделай " .. recipe.name .. " x" .. tostring(needed) .. " (до навыка " .. tostring(step.step.to) .. ")."
    return d
  end

  d.instruction = "Открой окно ювелирного дела: проверь навык " .. tostring(plan.skill or 0)
    .. " и рецепты, текущий шаг завершён"
  if plan.next and plan.next.parts[1] then
    d.instruction = "Открой окно ювелирного дела: заверши текущий шаг и перейди к рецепту " .. plan.next.parts[1].recipe.name
  end
  d.verifyRecipe = true
  d.label = d.instruction
  d.todo = d.instruction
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

-- Items the player can mark as missing from the window.
function UI.RebuyItem(plan)
  if not plan or not plan.current then return nil end
  local est = UI.EstimateBuy(plan)
  if est then return est end
  local transit = {}
  for id, n in pairs(plan.transit or {}) do transit[id] = n end
  for _, p in ipairs(VP.InitDB().mailPending or {}) do
    transit[p.id] = (transit[p.id] or 0) + (tonumber(p.count) or 0)
  end
  local ids = {}
  for id, n in pairs(plan.current.gross or {}) do
    if (transit[id] or 0) > 0 then ids[#ids + 1] = id end
  end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local have = (plan.bags[id] or 0) + (plan.bank[id] or 0) + ((plan.mail or {})[id] or 0)
    if have < (plan.current.gross[id] or 0) then
      return { id = id, count = transit[id] }
    end
  end
  return nil
end

function UI.ConfirmMissingMail(plan, est)
  if not StaticPopupDialogs or not StaticPopup_Show then return end
  local id = est.id
  local name = VP.Planner.ItemName(plan.prof, id)
  local n = (plan.transit and plan.transit[id]) or 0
  for _, p in ipairs(VP.InitDB().mailPending or {}) do
    if p.id == id then n = n + (tonumber(p.count) or 0) end
  end
  StaticPopupDialogs["VIBEPROF_MISSING_MAIL"] = {
    text = "%s",
    button1 = "Письма нет, сбросить",
    button2 = "Отмена",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function()
      if not VP.IsActive() then return end
      VP.Mail.ForgetMissing(id)
      VP.Refresh()
    end,
  }
  VP.UI.ShowConfirmPopup("VIBEPROF_MISSING_MAIL",
    name .. ": не учитывать " .. n .. " шт. в пути.\nСначала проверь почтовый ящик. Если письмо всё же придёт, получится лишний предмет.\nСейчас ничего не покупается.")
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
  elseif kind == "unavailable" then
    local u = A.UnavailableInfo(buy.id)
    local text = (u and u.status) or ("На аукционе нет предмета: " .. name)
    d.click = "unavailable"
    d.unavailable = u
    d.label = text
    d.instruction = text
    d.todo = text
    return d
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
      return { click = "mail", label = text, todo = text .. "." }
    end
    local n, hidden = M.OpenAllCount and M.OpenAllCount() or 0, 0
    if M.OpenAllCount then n, hidden = M.OpenAllCount() end
    if n > 0 or hidden > 0 then
      return { click = "mail", label = "ЛКМ: забрать всю почту (" .. (n + hidden) .. " " .. VP.Plural(n + hidden, "письмо", "письма", "писем") .. ")",
        todo = "Забери всю почту левым кликом." }
    end
    if M.autoTake then
      return { click = "mail", label = "Забираю почту...", todo = "Забираю почту." }
    end
    -- Mailbox is open: the first click always tries to take mail.
    return { click = "mail", label = "ЛКМ: забрать всю почту", todo = "Забери всю почту левым кликом." }
  end
  if d.click == "sell" then return d end
  if d.click == "design" then return d end
  if C.TrainerOpen() and (d.click == "learn" or plan.state == "learn" or plan.rankNeeded) then return d end

  if A.IsOpen() and plan.state == "level" and not plan.rankNeeded then
    if M.HasPending() then
      return { click = "wait", label = "Жду подтверждения покупки", todo = "Жду подтверждения покупки на аукционе." }
    end
    local buy = UI.NextBuy(plan)
    if buy then return d end
    local est = UI.EstimateBuy(plan)
    if est and M.buyOverride == est.id then
      local nd = ahDecision(plan, est)
      nd.estimateOverride = true
      return nd
    end
    local mailCount = mailForStep(plan)
    if est or mailCount > 0 then
      local canCraft = false
      if d.click == "craft" then
        local spell = C.TargetRecipe(plan)
        local recipe = spell and prof.recipes[spell]
        if recipe then
          canCraft = true
          for _, rg in ipairs(recipe.reagents) do
            if (plan.bags[rg[1]] or 0) - ((prof.reserve or {})[rg[1]] or 0) < rg[2] then canCraft = false end
          end
        end
      end
      if not canCraft then
        local ids, list = {}, {}
        local gross = plan.current and plan.current.gross or {}
        for id, c in pairs(plan.mail or {}) do
          if c > 0 and (gross[id] or 0) > 0 then ids[#ids + 1] = id end
        end
        for id, c in pairs(plan.transit or {}) do
          if c > 0 and (gross[id] or 0) > 0 and (plan.mail[id] or 0) <= 0 then ids[#ids + 1] = id end
        end
        table.sort(ids, function(x, y)
          local design = plan.part and plan.part.recipe.design
          if (x == design) ~= (y == design) then return x == design end
          return x < y
        end)
        for i, id in ipairs(ids) do
          if i > 2 then break end
          local c = (plan.mail[id] or 0) + (plan.transit[id] or 0)
          list[#list + 1] = VP.Planner.ItemName(prof, id) .. " x" .. c
        end
        if #ids > 2 then list[#list + 1] = "ещё " .. (#ids - 2) .. " " .. VP.Plural(#ids - 2, "вид", "вида", "видов") end
        local text = "Иди на почту / забери покупки"
        local detail = text
        if #list > 0 then detail = text .. ": " .. table.concat(list, ", ") end
        detail = detail .. ". На этом шаге больше ничего покупать не нужно."
        return { click = "window", mailItems = math.max(mailCount, 1), label = text, instruction = detail, todo = detail,
          designRecipe = d.designRecipe, needsRecipe = d.needsRecipe }
      end
    end
    return d
  end

  -- 2. Mail waiting elsewhere.
  local n, estimated = mailForStep(plan)
  if d.designRecipe and d.designRecipe.design
      and UI._count(plan.bags, d.designRecipe.design) == 0
      and UI._count(plan.bank, d.designRecipe.design) == 0
      and UI._count(plan.mail, d.designRecipe.design) > 0 then
    return d
  end
  if d.designRecipe and d.designRecipe.design and UI._count(plan.bags, d.designRecipe.design) > 0 then
    return d
  end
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
    local ids, inbox, transit = {}, {}, {}
    for id, c in pairs(plan.mail or {}) do
      if c > 0 and plan.current and plan.current.gross and (plan.current.gross[id] or 0) > 0 then ids[#ids + 1] = id end
    end
    table.sort(ids, function(x, y)
      local design = plan.part and plan.part.recipe.design
      if (x == design) ~= (y == design) then return x == design end
      return x < y
    end)
    for _, id in ipairs(ids) do
      local c = plan.mail[id] or 0
      local t = math.min(c, (plan.transit and plan.transit[id]) or 0)
      local name = VP.Planner.ItemName(prof, id)
      if c - t > 0 then inbox[#inbox + 1] = name .. " x" .. (c - t) end
      if t > 0 then transit[#transit + 1] = name .. " x" .. t end
    end
    local function short(list)
      if #list <= 2 then return table.concat(list, ", ") end
      return list[1] .. ", " .. list[2] .. " и ещё " .. (#list - 2) .. " " .. VP.Plural(#list - 2, "вид", "вида", "видов")
    end
    local text
    if #inbox > 0 then
      text = "Иди к почтовому ящику: забери " .. short(inbox)
    else
      text = "Дождись доставки: " .. short(transit) .. ", затем проверь почтовый ящик"
    end
    local function decision()
      local md = { click = "window", mailItems = n, label = text, instruction = text, todo = text }
      if d.designRecipe then md.designRecipe = d.designRecipe; md.needsRecipe = true end
      return md
    end
    local buy = UI.NextBuy(plan)
    if mailCoversStep(plan) or (not buy and n > 0 and d.click ~= "learn" and not plan.rankNeeded) then
      local md = decision()
      local text = "Иди на почту / забери покупки"
      md.instruction = text .. ". " .. md.label
      md.label, md.todo = text, md.instruction
      return md
    end
    if buy and not plan.rankNeeded and d.click ~= "learn" then
      local md = decision()
      md.instruction = md.instruction .. ". Потом купи на аукционе " .. VP.Planner.ItemName(prof, buy.id) .. " x" .. buy.count
      md.label, md.todo = md.instruction, md.instruction
      return md
    end
  end

  -- 3-5. Learning, buying and crafting are already decided in this order by UI.Decide.
  return d
end

-- After all AH-destined surplus is posted, buy what is needed before crafting or anything else.
local function afterPosting(d, plan)
  local A = VP.Auction
  if not plan or not A.IsOpen() then return d end
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() then return d end
  if d and (d.click == "search" or d.click == "buy" or d.click == "wait") then return d end
  local buy = UI.NextBuy(plan)
  if buy then
    local other = not d or d.click == "craft" or d.click == "design" or d.openJC
      or (d.click == "window" and (d.needsRecipe or d.verifyRecipe or d.designLocked or d.space))
    if other then
      if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then
        return { click = "wait", label = "Жду подтверждения покупки", todo = "Жду подтверждения покупки на аукционе." }
      end
      return ahDecision(plan, buy)
    end
  end
  return d
end

local function postDecision(d, plan)
  local A = VP.Auction
  if not A.IsOpen() or not plan or not VP.Sell.AHEnabled() then return nil end
  if A.CheckPosting() then
    return { click = "wait", waitPost = true, label = "Выставляю " .. tostring(A.posting.stacks or 1) .. " лот(ов)", todo = "Выставляю лот." }
  end
  local ah = VP.Sell.SellFirst() and VP.Sell.AllAHStacks(plan) or VP.Sell.Surplus(plan)
  local beforeIlliquid = #ah
  if VP.SellRules and VP.SellRules.Postable then ah = VP.SellRules.Postable(ah) end
  if #ah == 0 and beforeIlliquid > 0 then return nil end
  if #ah == 0 then
    local locked = VP.Sell.LockedAH and VP.Sell.LockedAH(plan)
    if locked then
      local text = "Жду, пока освободится предмет для аукциона: " .. tostring(locked)
      return { click = "wait", waitSell = true, label = text, todo = text }
    end
    return nil
  end

  -- Post whole surplus stacks first; split only when no whole stack remains.
  local whole, splittable = {}, {}
  for _, o in ipairs(ah) do
    if not o.partial then whole[#whole + 1] = o
    elseif VP.Sell.SplitDestination(plan.prof, o.id, o.bag) then splittable[#splittable + 1] = o end
  end
  for _, o in ipairs(splittable) do whole[#whole + 1] = o end
  if A.pendingPost then
    for i, o in ipairs(whole) do
      if o.id == A.pendingPost then
        local first = table.remove(whole, i)
        table.insert(whole, 1, first)
        break
      end
    end
  end
  if #whole == 0 then
    local text = VP.Sell.NoSplitSpace(ah[1])
    return { click = "window", splitBlocked = true, label = text, instruction = text, todo = text }
  end

  local totals = {}
  for _, o in ipairs(ah) do totals[o.id] = (totals[o.id] or 0) + (o.sell or o.count or 0) end
  local st, S
  for _, o in ipairs(whole) do
    local scan = A.sell
    if scan and scan.id == o.id and scan.scanned and A.SellScanFresh and not A.SellScanFresh(scan) then
      scan = nil
      if A.sell and A.sell.id == o.id then A.sell = nil end
    end
    if (not scan or scan.id ~= o.id or not (scan.scanned or scan.waiting or scan.queued))
        and A.CachedSellScan and A.CachedSellScan(o.id) then
      local c = A.CachedSellScan(o.id)
      scan = { id = o.id, scanned = true, lowestUnit = c.lowestUnit, scannedAt = c.at }
    elseif scan and scan.id ~= o.id then
      scan = nil
      if A.CachedSellScan and A.CachedSellScan(o.id) then
        local c = A.CachedSellScan(o.id)
        scan = { id = o.id, scanned = true, lowestUnit = c.lowestUnit, scannedAt = c.at }
      end
    end
    local rejected = false
    if scan and scan.scanned and scan.lowestUnit and scan.lowestUnit > 0 and o.rawEarn then
      -- Raw gems are sold whenever the auction gives more than the vendor.
      rejected = (scan.lowestUnit * 0.95) <= (tonumber(o.vendor) or 0)
      if not rejected and A.SellFloorAboveMarket then
        rejected = A.SellFloorAboveMarket(plan.prof, { id = o.id, count = totals[o.id], vendor = o.vendor })
      end
    elseif scan and scan.scanned and scan.lowestUnit and scan.lowestUnit > 0 then
      rejected = VP.Sell.Where(plan.prof, o.id, totals[o.id], o.vendor, scan.lowestUnit) ~= "ah"
      if not rejected and A.SellFloorAboveMarket then
        rejected = A.SellFloorAboveMarket(plan.prof, { id = o.id, count = totals[o.id], vendor = o.vendor })
      end
    end
    if not rejected and VP.Earn and VP.Earn.On() and VP.Earn.DepositAffordable then
      rejected = not VP.Earn.DepositAffordable(o)
    end
    if not rejected then
      st, S = o, scan
      break
    end
  end
  -- Items whose live price is better at a vendor are no longer AH-destined.
  if not st then return nil end
  if S then A.sell = S end

  if S and (S.waiting or S.queued) then
    return { click = "wait", waitSell = true, label = "Ищу цену продажи: " .. tostring(st.name), todo = "Ищу цену продажи." }
  end

  -- A queued buy search must not start before posting is finished.
  if A.queued then
    A.queued = nil
    A.queuedPage = nil
    if not A.waiting then A.mode = nil end
  end

  if S and S.scanned then
    if st.partial then
      return { click = "post", sell = st,
        label = "ЛКМ: отделить излишек " .. st.name .. " x" .. st.sell,
        todo = "Нажми ЛКМ: отделить излишек " .. st.name .. " x" .. st.sell .. " для аукциона." }
    end
    local unit, reason = A.ChooseSellUnit(plan.prof, st)
    local why = reason and (", " .. reason) or ""
    local n = st.sell or st.count
    if not (A.singleOnly and A.singleOnly[st.id]) then
      n = 0
      for _, o in ipairs(ah) do
        if o.id == st.id and not o.partial then n = n + (o.sell or o.count or 0) end
      end
      if n <= 0 then n = st.sell or st.count end
    end
    local depositNote = ""
    if GetMoney and A.FitDeposit then
      local full = n
      local have = GetMoney()
      local function dep(k) return VP.Sell.Deposit(st.id, k, st.vendor) end
      if have and dep(n) > have then
        local maxStack = VP.Space and VP.Space.StackSize(st.id) or st.count or 1
        local stackSize = math.min(maxStack, n)
        local single = A.singleOnly and A.singleOnly[st.id]
        if single then stackSize = math.min(st.count or 1, n) end
        local _, _, fitted = A.FitDeposit(n, stackSize, maxStack, have, dep, single)
        if fitted > 0 then
          n = fitted
          depositNote = ". На залог за все " .. full .. " шт. не хватает золота, выставляю " .. fitted
        end
      end
    end
    local buyout = unit * n
    local lots = ""
    if depositNote == "" and n > (st.sell or st.count) and (st.count or 1) == 1 then
      lots = ", " .. n .. " " .. VP.Plural(n, "лот", "лота", "лотов")
    end
    return { click = "post", sell = st,
      label = "ЛКМ: выставить " .. st.name .. " x" .. n .. " за " .. VP.Money(buyout) .. " (" .. VP.Money(unit) .. "/шт" .. lots .. why .. ")" .. (st.sellWhy and ("; " .. st.sellWhy) or "") .. depositNote,
      todo = "Выстави на аукцион " .. st.name .. " x" .. n .. " по " .. VP.Money(unit) .. "/шт" .. why .. depositNote .. "." }
  end
  if A.waiting then
    local text = "Жду ответа аукциона, затем выставлю " .. tostring(st.name)
    return { click = "wait", waitSell = true, label = text, todo = text }
  end
  local n = totals[st.id] or st.sell or st.count
  if A.singleOnly and A.singleOnly[st.id] then n = st.sell or st.count end
  return { click = "sellscan", sell = st,
    label = "ЛКМ: узнать цену для продажи " .. st.name .. " x" .. n .. (st.sellWhy and ("; " .. st.sellWhy) or ""),
    todo = "Узнай цену на аукционе, затем выставь " .. st.name .. " x" .. n .. "." }
end

-- VibeAITools 0.12.4: earning mode sells first and never offers an unaffordable purchase.
do
local E = VP.Earn
local function money()
  return tonumber((VP.Safe(GetMoney)))
end

function E.DepositAffordable(o)
  local m = money()
  if not m or not o then return true end
  -- Post as many units as the gold allows; require a deposit for at least one.
  return m >= VP.Sell.Deposit(o.id, 1, o.vendor)
end

local function unitPrice(prof, id)
  local p = E.BuyPrice(prof, id)
  if not p and VP.Prices and VP.Prices.ByName then p = VP.Prices.ByName(VP.Planner.ItemName(prof, id)) end
  if not p then
    -- Vendor cooking reagents: same fallback as cooking earning.
    local _, _, _, _, _, _, _, _, _, _, v = VP.Safe(GetItemInfo, id)
    v = tonumber(v)
    if v and v > 0 then p = v * 4 end
  end
  return tonumber(p)
end

function E.PurchaseCost(d, plan)
  if not d then return nil end
  local b
  if d.click == "buy" or d.click == "search" then b = d.buy
  elseif d.click == "window" then b = d.plannedBuy end
  if not b or not b.id then return nil end
  local prof = plan.prof
  local n = math.max(1, tonumber(b.count) or 1)
  local A = VP.Auction
  local price = unitPrice(prof, b.id)
  local cost = price and math.ceil(price * n) or nil
  if A.IsOpen() and A.itemID == b.id and A.results and A.results[1] then
    local lot = A.results[1]
    local buyout = tonumber(lot.buyout)
    local lc = math.max(1, tonumber(lot.count) or 1)
    if buyout and buyout > 0 then
      if lc >= n then cost = buyout
      else cost = math.ceil(buyout + (n - lc) * (price or (buyout / lc))) end
      if d.click == "buy" then cost = math.max(cost or 0, buyout) end
    end
  end

  -- Include the other missing jewelcrafting daily gem, which must also be bought.
  if d.daily and d.activeDaily and VP.Daily then
    local qid = VP.Daily.ActiveQuest()
    local q = qid and VP.JCDaily.quests[qid]
    if q then
      for _, g in ipairs(q.gems or {}) do
        if g ~= b.id and VP.Daily.Need(g) > 0 then
          local p = unitPrice(prof, g)
          if p then cost = (cost or 0) + math.ceil(p * VP.Daily.Need(g)) end
        end
      end
    end
  end

  local deposit = 0
  if not d.daily then
    local product = b.product or b.id
    if not b.product then
      local rows = plan.earn and plan.earn.planned or {}
      for _, row in ipairs(rows) do
        if row.cut and row.cut.gem == b.id then product = row.cut.item; break end
      end
    end
    deposit = VP.Sell.Deposit(product, n)
  end
  return (cost or 0) + deposit, deposit, cost ~= nil
end

function E.Funds(d, plan)
  local m = money()
  if not m then return nil end
  local cost, deposit, known = E.PurchaseCost(d, plan)
  if not cost then return nil end
  if m < cost or (m <= 0 and not known) then
    return { need = cost, have = m, known = known, deposit = deposit }
  end
  return nil
end

VP.CheckFunds = E.Funds

local function saleName(st)
  return tostring(st.name or VP.Planner.ItemName(VP.professions.jc, st.id)) .. " x" .. tostring(st.sell or st.count or 1)
end

local function isSale(d)
  local c = d and d.click
  return c == "post" or c == "sellscan" or c == "sell" or c == "earnvendor" or c == "repost" or c == "repostpost"
end

local function vendorDecision(plan)
  local stacks, value, names = {}, 0, {}
  local list, _, count, total = VP.Sell.VendorList(plan)
  for _, e in ipairs(list) do
    stacks[#stacks + 1] = e
    names[#names + 1] = tostring(e.name) .. " x" .. tostring(e.count)
  end
  value = total or 0
  if (count or 0) > 0 then
    local text
    if VP.Sell.IsOpen() then
      text = "ЛКМ: продать торговцу " .. table.concat(names, ", ") .. " (~" .. VP.Money(value) .. ")"
      return { click = "sell", earn = true, label = text, todo = text }
    end
    local namesShort = table.concat(names, ", ")
    text = "Иди к любому торговцу: продай " .. namesShort .. " (~" .. VP.Money(value) .. ")"
    return { click = "window", earn = true, earnSell = true, label = text, todo = text }
  end
  local ev = E.VendorStacks(plan.prof)
  if VP.SellRules then ev = VP.SellRules.Filter(ev, true) end
  local valid = {}
  for _, s in ipairs(ev) do
    if not s.locked then valid[#valid + 1] = s; names[#names + 1] = saleName(s) end
  end
  if #valid > 0 then
    local text = (VP.Sell.IsOpen() and "ЛКМ: продать торговцу " or "Иди к любому торговцу: продай ") .. table.concat(names, ", ")
    return { click = VP.Sell.IsOpen() and "earnvendor" or "window", earn = true, earnSell = true, vendorStacks = valid, label = text, todo = text }
  end
  return nil
end

local function findSale(plan, post)
  local A = VP.Auction
  local ahOpen = A.IsOpen()
  if VP.Sell.IsOpen() then
    local v = vendorDecision(plan)
    if v then return v end
  end

  local ah = VP.Sell.AllAHStacks(plan)
  if VP.SellRules and VP.SellRules.Postable then ah = VP.SellRules.Postable(ah) end
  local depositBlocked
  if #ah > 0 then
    local affordable = {}
    for _, s in ipairs(ah) do
      if E.DepositAffordable(s) then affordable[#affordable + 1] = s end
    end
    if #affordable == 0 then depositBlocked = ah
    elseif ahOpen then
      local p = post(nil, plan)
      if p then
        p.earn = true
        return p
      end
    else
      local s = affordable[1]
      local text = "Иди к аукционеру: выставить на продажу " .. saleName(s)
      if #affordable > 1 then text = text .. " и ещё " .. (#affordable - 1) .. " " .. VP.Plural(#affordable - 1, "стопку", "стопки", "стопок") end
      return { click = "window", earn = true, earnSell = true, label = text, todo = text }
    end
  end

  local v = vendorDecision(plan)
  if v then
    -- At the auction house, vendor-only items still give immediate money when needed.
    if not ahOpen or VP.Sell.IsOpen() or UI.earnNeedsMoney then
      if depositBlocked then
        local copy = {}
        for k, val in pairs(v) do copy[k] = val end
        local s = depositBlocked[1]
        copy.label = "Не хватает золота на залог даже за " .. tostring(s.name or VP.Planner.ItemName(plan.prof, s.id))
          .. " x1 (нужно " .. VP.Money(VP.Sell.Deposit(s.id, 1, s.vendor)) .. "). " .. tostring(v.label or "")
        copy.todo = copy.label
        return copy
      end
      return v
    end
  end

  -- No gold even for an auction deposit: one surplus stack can be sold directly to a vendor.
  if depositBlocked then
    local best, bestValue
    for _, s in ipairs(depositBlocked) do
      if not s.partial and (tonumber(s.vendor) or VP.Sell.VendorPrice(s.id)) > 0 then
        local value = (VP.Planner.Price(plan.prof, s.id) or 0) * (s.count or 1)
        if not best or value < bestValue then best, bestValue = s, value end
      end
    end
    if best then
      local st = {}
      for k, val in pairs(best) do st[k] = val end
      st.earnFallback = true
      st.name = st.name or VP.Planner.ItemName(plan.prof, st.id)
      local text = "Не хватает золота на залог аукциона даже за " .. tostring(best.name or VP.Planner.ItemName(plan.prof, best.id)) .. " x1. "
        .. (VP.Sell.IsOpen() and "ЛКМ: продать торговцу " or "Иди к любому торговцу и продай ")
        .. saleName(st) .. ", чтобы получить золото"
      return { click = VP.Sell.IsOpen() and "earnvendor" or "window", earn = true, earnSell = true,
        vendorStacks = { st }, label = text, todo = text }
    end
  end
  return nil
end

-- Earning priority: the first rule that returns an action wins.
UI.EarnRules = {
  { name = "sell", run = function(ctx)
    local d, plan = ctx.d, ctx.plan
    local sale
    UI.earnNeedsMoney = ctx.funds ~= nil
    if ctx.funds or (VP.Sell.SellFirst() and not ctx.atNPC) then
      if isSale(d) then
        sale = d
        if d.sell and (d.click == "post" or d.click == "sellscan") and not E.DepositAffordable(d.sell) then
          sale = findSale(plan, ctx.post)
        end
      else
        sale = findSale(plan, ctx.post)
      end
    elseif isSale(d) then
      sale = d
    end
    UI.earnNeedsMoney = nil
    ctx.sale = sale
    return sale
  end },
  { name = "emblems", run = function(ctx)
    -- Away from the emblem vendor, emblems are only a secondary hint.
    local e = VP.Emblem and VP.Emblem.Decide and VP.Sell.IsOpen() and VP.Emblem.Decide(ctx.plan) or nil
    if e and (e.click == "emblemgem" or e.click == "emblemexchange") then
      e.emblemStep = true
      return e
    end
    return nil
  end },
  { name = "buy", run = function(ctx)
    local A = VP.Auction
    if ctx.funds then
      if A.IsOpen() and (A.queued or A.waiting or A.resultsReady) and A.mode ~= "post" then
        A.StopScan()
      end
      local text = "добудь ресурсы или собери деньги с почты, затем возвращайся к покупке"
      return { click = "window", earn = true, label = text, todo = text }
    end
    return ctx.d
  end },
}

-- 0.13.23: at the open auction house, posting and buying precede trips to NPCs.
function UI.AHPriority(d, plan, underlying)
  local A = VP.Auction
  if not d or not plan or not A.IsOpen() then return d end
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() then return d end
  if VP.InCombat and VP.InCombat() then return d end
  if VP.Start and VP.Start.On() then return d end
  local earn = VP.Earn and VP.Earn.On()
  local c = d.click
  local protected = d.space or d.mailFull or d.splitBlocked or d.dialog
    or (c == "wait" and (d.waitPost or d.waitSell or VP.Sell.SplitStatus()))
  local posting = c == "post" or c == "sellscan" or c == "repostpost" or (c == "wait" and (d.waitPost or d.waitSell))
  local buying = c == "buy" or c == "search"
  local away = c == "window" or c == "dailyaccept" or c == "dailyturnin" or d.daily or d.cookDaily or d.mailFirst
  if away and (posting or buying) and not (d.daily or d.cookDaily) then away = false end

  local chosen
  if not protected then
    if earn then
      if not posting and VP.Sell.SellFirst() and VP.Sell.AHEnabled() and (away or buying or c == "craft") then
        local p = findSale(plan, postDecision)
        if p and (p.click == "post" or p.click == "sellscan" or p.waitPost or p.waitSell) then chosen = p end
      end
      if not chosen and not posting then
        local base = away or c == "craft" or (buying and (d.daily or d.cookDaily))
        if base then
          local buy, funds = VP.Earn.AHBuy(plan)
          if buy then
            chosen = buy
            if buying and (d.daily or d.cookDaily) and (d.buy and buy.buy and d.buy.id == buy.buy.id) then chosen = nil end
          elseif funds and not d.noGold then
            plan.ahNoGold = funds
          end
        end
      end
    elseif away then
      local u = underlying
      if u and not u.daily and (u.click == "post" or u.click == "sellscan" or u.click == "buy" or u.click == "search") then
        chosen = u
      end
    end
  end

  if chosen and chosen ~= d then
    local copy = {}
    for k, v in pairs(chosen) do copy[k] = v end
    local later = d.label or d.todo
    if d.dailyAction then later = d.dailyAction end
    if later and later ~= "" and not (buying and (d.daily or d.cookDaily)) then
      copy.ahLater = tostring(later)
    end
    if d.daily or d.cookDaily then
      if d.cookDaily then copy.optionalCookDaily = d else copy.optionalDaily = d end
    else
      copy.optionalDaily = copy.optionalDaily or d.optionalDaily
      copy.optionalCookDaily = copy.optionalCookDaily or d.optionalCookDaily
    end
    d = copy
  end

  if d.click ~= "buy" and d.click ~= "search" then
    local reason
    if earn then
      if plan.ahNoGold then
        reason = "не хватает золота"
      else
        reason = VP.Earn.NoBuyReason(plan, d)
      end
    else
      if d.space or d.mailFull or d.splitBlocked then reason = "текущее действие заблокировано: " .. tostring(d.label or d.todo or "")
      elseif VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then reason = "подтверждается предыдущая покупка"
      elseif d.click == "unavailable" then reason = tostring(d.label or "на аукционе нет подходящих лотов")
      elseif d.noGold or d.depositBlocked then reason = "не хватает золота"
      elseif next(plan.mail or {}) or next(plan.transit or {}) then reason = "ожидание или получение покупок с почты"
      elseif d.click == "post" or d.click == "sellscan" or d.waitPost then reason = "сначала выставляю товары на продажу"
      else reason = "для текущего шага сейчас нечего покупать на аукционе" end
    end
    if reason then
      local copy = {}
      for k, v in pairs(d) do copy[k] = v end
      d = copy
      d.ahNoBuy = "Не покупаю: " .. reason
    end
  end
  return d
end

function UI.EarnPriority(d, plan, post)
  if not d then return d end
  local A = VP.Auction
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() then return d end
  if d.click == "mail" or d.click == "sendowl" then return d end
  if VP.InCombat and VP.InCombat() then return d end

  local funds = E.Funds(d, plan)
  -- Selling replaced the planned purchase earlier in the refresh: still explain why gold is missing.
  if not funds and isSale(d) and plan.earnUnderlying then
    funds = E.Funds(plan.earnUnderlying, plan)
  end
  -- Keep an in-progress posting or splitting operation.
  local protectedWait = d.click == "wait" and (d.waitPost or d.waitSell or VP.Sell.SplitStatus())
  if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() and not isSale(d) then
    return d
  end

  local ctx = {
    d = d, plan = plan, post = post, funds = funds,
    atNPC = VP.Daily and d.daily and (d.click == "dailyaccept" or d.click == "dailyturnin" or d.click == "dailycombine"),
  }
  local result
  if protectedWait then
    result = d
  else
    for _, rule in ipairs(UI.EarnRules) do
      result = rule.run(ctx)
      if result then break end
    end
  end
  result = result or d
  local sale = ctx.sale

  if result ~= d then
    local copy = {}
    for k, v in pairs(result) do copy[k] = v end
    result = copy
    if d.daily and not d.dailySkipped and not funds then
      local old = {}
      for k, v in pairs(d) do old[k] = v end
      result.optionalDaily = old
    elseif d.optionalDaily then
      result.optionalDaily = d.optionalDaily
    end
  end

  if funds then
    if result == d then
      local copy = {}
      for k, v in pairs(d) do copy[k] = v end
      result = copy
    end
    local need = funds.known and VP.Money(funds.need) or "цена неизвестна"
    local prefix = "не хватает золота: нужно " .. need .. ", есть " .. VP.Money(funds.have) .. " — "
    if sale then
      local st = sale.sell
      local what = st and saleName(st) or tostring(sale.label or "излишки")
      result.label = prefix .. "сначала продаю " .. what .. ". " .. tostring(sale.label or "")
    elseif result.emblemStep then
      result.label = prefix .. "сначала продаю: продавать нечего, обмениваю эмблемы. " .. tostring(result.label or "")
    else
      local waiting, names = false, {}
      if VP.SellRules and VP.Earn and VP.Earn.HasIlliquid and VP.Earn.HasIlliquid() then
        for _, st in ipairs(VP.SellRules.AllPostCandidates(plan)) do
          if VP.SellRules.IlliquidBlock(st.id) == "ask" then
            waiting = true
            names[#names + 1] = tostring(st.name or VP.SellRules.ItemLabel(st.id))
          end
        end
      end
      if waiting then
        result.label = prefix .. "жду твоего решения по неликвиду: " .. table.concat(names, ", ")
          .. (A.IsOpen() and ". Выбери действие в окне рядом с VibeAITools. " or ". Иди к аукционеру и выбери, что с ним делать. ")
          .. tostring(result.label or "")
      else
        result.label = prefix .. "сначала продаю: продавать нечего. " .. tostring(result.label or "")
      end
    end
    if result.optionalDaily and E.Funds(result.optionalDaily, plan) then result.optionalDaily = nil end
    result.todo = result.label
    result.instruction = nil
    result.noGold = true
    result.earn = true
    result.activeDaily = nil
  end

  if result ~= d and d.cookDaily and not d.dailySkipped and not funds then
    result.optionalCookDaily = d
    if result.optionalDaily and result.optionalDaily.cookDaily then result.optionalDaily = nil end
    if d.optionalDaily and not result.optionalDaily then result.optionalDaily = d.optionalDaily end
  elseif result ~= d and d.optionalCookDaily then
    result.optionalCookDaily = d.optionalCookDaily
  end
  if funds and result.optionalCookDaily and E.Funds(result.optionalCookDaily, plan) then
    result.optionalCookDaily = nil
  end

  if VP.Emblem and not result.emblemStep and result.click ~= "emblemgem" and result.click ~= "emblemexchange" then
    local hint = VP.Emblem.Hint(plan)
    if result.optionalEmblem or hint then
      if result == d then
        local copy = {}
        for k, v in pairs(result) do copy[k] = v end
        result = copy
      end
      result.optionalEmblem = hint
    end
  end
  return result
end
end

-- At the auction house: post all AH-destined surplus, then buy, then craft or do anything else.
-- A sale-price scan is finished before any purchase, including daily reagents.
function UI.PendingScannedPost(d, plan)
  local A = VP.Auction
  if not plan or not A.IsOpen() or not A.pendingPost or not VP.Sell.AHEnabled() then return nil end
  if not ((VP.Earn and VP.Earn.On()) or VP.Sell.SellFirst()) then return nil end
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() then return nil end
  if d and (d.click == "mail" or d.click == "sendowl") then return nil end
  if VP.InCombat and VP.InCombat() then return nil end
  local splitting = VP.Sell.SplitStatus and VP.Sell.SplitStatus()
  if splitting then
    return { click = "wait", waitSell = true, label = splitting, todo = splitting }
  end
  local p = postDecision(d, plan)
  if p and (p.waitPost or (p.sell and p.sell.id == A.pendingPost)) then
    if VP.Earn and VP.Earn.On() then p.earn = true end
    return p
  end
  A.pendingPost = nil
  return nil
end

function UI.ApplyPendingScannedPost(d, plan)
  local p = UI.PendingScannedPost(d, plan)
  if p then
    if d and d.daily and not d.dailySkipped then
      if d.cookDaily then p.optionalCookDaily = d else p.optionalDaily = d end
    elseif d then
      p.optionalDaily = p.optionalDaily or d.optionalDaily
      p.optionalCookDaily = p.optionalCookDaily or d.optionalCookDaily
    end
    if d and d.optionalEmblem then p.optionalEmblem = d.optionalEmblem end
    return p
  end
  if d and (d.daily or d.cookDaily) and (d.click == "buy" or d.click == "search" or d.plannedBuy) then
    local b = d.buy or d.plannedBuy
    if b and VP.Earn and VP.Earn.PurchaseCost then
      local cost, _, known = VP.Earn.PurchaseCost(d, plan)
      local msg = known and VP.Auction.DailyDepositBlock(b.id, cost, plan, true)
      if msg then
        return { click = "window", label = msg, todo = msg, instruction = msg, depositBlocked = true }
      end
    end
  end
  return d
end

function UI.SellDecision(d, plan)
  if not VP.Auction.IsOpen() or not plan then return d end
  if not VP.Sell.SellFirst() and d and d.click ~= "window" and d.click ~= "unavailable" and not d.done then
    return afterPosting(d, plan)
  end
  return postDecision(d, plan) or afterPosting(d, plan)
end

-- When the primary decision requires going elsewhere (d.click == "window"),
-- pick the first doable action at the currently open place (main or optional).
function UI.LocalDecision(d, plan)
  if not d or not plan or d.click ~= "window" then return d end
  if d.space or d.useDesign or d.waitSell or d.designLocked then return d end
  if plan.state ~= "level" or plan.rankNeeded then return d end

  local prof = plan.prof
  local C = VP.Craft

  if C.TrainerOpen() then
    local i, label = C.NextTrainerService(plan)
    if i then
      return {
        click = "learn",
        label = "ЛКМ: выучить " .. tostring(label),
        todo = "Выучи " .. tostring(label) .. ".",
      }
    end
  end

  if C.TradeSkillOpen(prof) and not d.needsRecipe then
    local spell, needed = C.TargetRecipe(plan)
    local recipe = spell and prof.recipes[spell]
    if recipe and (needed or 0) > 0 and not UI.MissingMaterial(plan, recipe) then
      local idx = C.FindRecipe(spell)
      if idx then
        return {
          click = "craft",
          label = "ЛКМ: сделать " .. recipe.name .. " x" .. tostring(needed),
          todo = "Сделай " .. recipe.name .. " x" .. tostring(needed) .. ".",
        }
      end
    end
  end

  if VP.Auction.IsOpen() and not (VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending()) then
    local buy = UI.NextBuy(plan)
    if buy then return ahDecision(plan, buy) end
  end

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

local function craftIntent(d)
  if not d then return false end
  if d.click == "craft" or d.openJC then return true end
  if d.click ~= "window" or d.space then return false end
  local text = tostring(d.label or "") .. " " .. tostring(d.instruction or "") .. " " .. tostring(d.todo or "")
  if text:find("сделать", 1, true) or text:find("сделай", 1, true) then return true end
  if d.verifyRecipe and text:find("ювелирного дела", 1, true) then return true end
  return false
end

local function slotsForNextCraft(plan)
  local spell = VP.Craft.TargetRecipe(plan)
  local recipe = spell and plan.prof.recipes[spell]
  if not recipe or not VP.Space then return 1 end
  return VP.Space.SlotsFor(recipe.item, 1) or 1
end

-- Bag space: warn when the next craft or mail collection would not fit.
function UI.SpaceDecision(d, plan)
  local SP = VP.Space
  if not SP or not d or not plan then return d end
  if d.click == "sell" then return d end

  local free = VP.Sell and VP.Sell.FreeSlots and VP.Sell.FreeSlots() or nil
  local need = slotsForNextCraft(plan)
  local low = free ~= nil and (free <= 3 or free < need)
  local noRoom = free ~= nil and free <= 0
  if (low and craftIntent(d)) or (noRoom and (d.click == "craft" or d.openJC or craftIntent(d))) then
    -- At the auction house, posting AH surplus frees space and stays the action.
    if VP.Auction.IsOpen() and (d.click == "sellscan" or d.click == "post" or d.click == "wait") then
      return d
    end
    local text = VP.Sell.FullBagsText(plan, free ~= nil and free <= 0 or (VP.Mail and VP.Mail.bagsFull and true or false))
    return { click = "window", space = true, label = text, instruction = text, todo = text .. ".", openJC = nil }
  end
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

  local full = (free ~= nil and free <= 0) or (VP.Mail and VP.Mail.bagsFull and true or false)
  local text = VP.Sell.FullBagsText(plan, full)
  return { click = "window", space = true, label = text, instruction = text, todo = text .. "." }
end

-- Next 2-3 actions after the current one, in priority order.
local function baseNextActions(d, plan)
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

function UI.RankReminder(plan)
  local r = plan and plan.rankReminder
  if not r then return nil end
  local prof = plan.prof
  if plan.skill >= r.req then
    return "Иди " .. prof.trainerText .. ": выучи " .. r.name .. ", чтобы поднять предел с " .. plan.maxRank .. " до " .. r.max
  end
  if plan.current and plan.current.step and plan.current.step.to <= r.req then return nil end
  return "На навыке " .. r.req .. " иди " .. prof.trainerText .. ": выучи " .. r.name .. ", чтобы поднять предел с " .. plan.maxRank .. " до " .. r.max
end

function UI.NextActionsBase(d, plan)
  if not plan then return {} end
  local prof, P = plan.prof, VP.Planner
  local out = {}
  if plan.state == "done" then
    local f = d and d.finishActions
    if not f then f = UI._finishDecision({ click = "window" }, plan).finishActions end
    for i = 1, math.min(3, #f) do out[i] = f[i] end
    return out
  end
  if plan.state == "learn" then
    return { "выучи профессию у Тимоти Джонса в Даларане", "купи материалы для первого шага на аукционе" }
  end

  if d and (d.needsRecipe or d.designRecipe) then
    local part = plan.part
    local r = d.designRecipe
    local spell = r and nil or (part and part.spell)
    if r then
      for s2, rr in pairs(prof.recipes) do if rr == r then spell = s2 end end
    end
    if part and r and part.recipe ~= r then
      -- An intermediate recipe: still describe the current step below.
    end
    if r then
      local id = r.design
      if id and UI._count(plan.bags, id) == 0 then
        if UI._count(plan.buyNow, id) > 0 or not (UI._count(plan.owned, id) > 0) then
          out[#out + 1] = "забери " .. P.ItemName(prof, id) .. " x1 из почтового ящика"
        end
        out[#out + 1] = "используй " .. P.ItemName(prof, id) .. " x1 из сумок, чтобы выучить " .. r.name
      end
      local mats = {}
      for _, rg in ipairs(r.reagents) do
        local c = UI._count(plan.buyNow, rg[1])
        if c > 0 then mats[#mats + 1] = P.ItemName(prof, rg[1]) .. " x" .. c end
      end
      -- Include raw materials of crafted intermediates.
      if #mats == 0 then
        for _, b in ipairs(UI.SortedList(plan, plan.buyNow)) do
          if b.id ~= id then mats[#mats + 1] = P.ItemName(prof, b.id) .. " x" .. b.count end
        end
      end
      if #mats > 0 then
        local shown = {}
        for i = 1, math.min(3, #mats) do shown[#shown + 1] = mats[i] end
        out[#out + 1] = "купи на аукционе " .. table.concat(shown, ", ")
      end
      local crafts = part and part.crafts or 1
      out[#out + 1] = "сделай " .. r.name .. " x" .. crafts
      return out
    elseif spell then
      local recipe = prof.recipes[spell]
      out[#out + 1] = "выучи " .. recipe.name .. " (Даларан, Тимоти Джонс)"
      local first = UI.NextBuy(plan)
      if first then out[#out + 1] = "купи на аукционе " .. P.ItemName(prof, first.id) .. " x" .. first.count end
      out[#out + 1] = "сделай " .. recipe.name .. " x" .. (part and part.crafts or 1)
      return out
    end
  end

  out = baseNextActions(d, plan)
  local r = plan.rankReminder
  if r and plan.skill >= r.req and not (d and d.click == "learn") then
    local text = "выучи " .. r.name .. " (Даларан, Тимоти Джонс) до достижения " .. plan.maxRank
    if #out >= 3 then table.remove(out) end
    table.insert(out, 1, text)
  end
  if #out == 0 and plan.current then
    if plan.part then
      out[#out + 1] = "сделай " .. plan.part.recipe.name .. " до навыка " .. plan.part.to
    end
    if plan.next and plan.next.parts[1] then
      out[#out + 1] = "с навыка " .. plan.next.step.from .. " сделай " .. plan.next.parts[1].recipe.name .. " x" .. plan.next.parts[1].crafts
    else
      out[#out + 1] = "достигни навыка " .. prof.target .. " и иди к Тимоти Джонсу в Даларане"
    end
  end
  if #out == 0 then
    out[1] = "открой окно ювелирного дела и проверь навык " .. tostring(plan.skill or 0)
  end
  return out
end


local previousNextActions = UI.NextActionsBase
function UI.NextActions(d, plan)
  if not plan or not plan.prof then return {} end
  local P = VP.Planner
  local tasks = P.Tasks(plan, d)
  local out, seen = {}, {}
  local function add(text, limit)
    limit = limit or 4
    if text and text ~= "" and not seen[text] and #out < limit then
      seen[text] = true
      out[#out + 1] = text
    end
  end

  if plan.state == "done" then
    for _, text in ipairs(previousNextActions(d, plan)) do add(text) end
  elseif plan.state == "learn" then
    add("купи материалы для первого шага (аукцион)")
  else
    local design
    local mainDesign
    for _, t in ipairs(tasks.required) do
      if t.kind == "designbuy" then
        design = d and d.designRecipe or (plan.part and plan.part.recipe)
      end
      if (t.kind == "mail" or t.kind == "bank" or t.kind == "transit") and d and d.designRecipe then
        design = d.designRecipe
      end
    end
    if design and design.design then
      add("выучи " .. design.name .. " по эскизу (сумки)")
      mainDesign = design.design
      -- The design is bought before it can be collected from the mailbox.
      if #tasks.required > 0 and tasks.required[1].kind == "designbuy" then
        out = { "забери " .. tostring(P.ItemName(plan.prof, mainDesign)) .. " x1 (почта)",
                "выучи " .. design.name .. " по эскизу (сумки)" }
        seen = { [out[1]] = true, [out[2]] = true }
      end
      -- Later purchases and crafting follow learning.
      local following = {}
      for _, t in ipairs(tasks.later) do following[#following + 1] = t end
      table.sort(following, function(x, y)
        return (x.kind ~= "craft") and (y.kind == "craft")
      end)
      for _, t in ipairs(following) do
        add(P.TaskText(t))
      end
    else
      for _, t in ipairs(tasks.later) do add(P.TaskText(t)) end
    end

    if plan.current and #out < 2 then
      for _, part in ipairs(plan.current.parts or {}) do
        if part.crafts > 0 and part ~= plan.part then
          add("сделай " .. part.recipe.name .. " x" .. part.crafts .. " (ювелирное дело)", 3)
        end
      end
    end
    if plan.next and plan.next.parts and #plan.next.parts > 0 and #out < 3 then
      local names = {}
      for _, part in ipairs(plan.next.parts) do names[#names + 1] = part.recipe.name .. " x" .. part.crafts end
      add("дальше по плану: " .. table.concat(names, " + "), 3)
    end
    if #out == 0 then
      add("достигни навыка " .. tostring(plan.prof.target) .. " и иди к Тимоти Джонсу в Даларане")
    end
  end

  local optCount = 0
  for _, t in ipairs(tasks.optional) do
    if optCount >= 2 or #out >= 5 then break end
    add("можно заодно: " .. t.action, 5)
    optCount = optCount + 1
  end
  return out
end

-- A locked design slot unlocks without an event we can rely on, so re-check it.
function UI.WatchDesignLock(d)
  if VP.InGroupInstance() then
    if UI.designPoll then UI.designPoll:Hide() end
    return
  end
  if not d or not d.designLocked then
    if UI.designPoll then UI.designPoll:Hide() end
    return
  end
  if not CreateFrame then return end
  if not UI.designPoll then
    local f = CreateFrame("Frame", "VibeAIToolsDesignPoll")
    f.elapsed = 0
    f:SetScript("OnUpdate", function(self, elapsed)
      self.elapsed = (self.elapsed or 0) + (elapsed or 0)
      if self.elapsed < 0.4 then return end
      self.elapsed = 0
      if VP.IsActive() then VP.Refresh() end
    end)
    UI.designPoll = f
  end
  UI.designPoll:Show()
end

-- 0.12.16: hover/tooltip refresh uses the cached decision unless it is older than maxAge.
function VP.RefreshIfStale(maxAge)
  local now = GetTime and GetTime() or 0
  if VP.lastRefreshAt and VP.decision and (now - VP.lastRefreshAt) < (maxAge or 1) then
    VP.hoverSkipped = (VP.hoverSkipped or 0) + 1
    return false
  end
  VP.Refresh()
  return true
end

VP.AH_REFRESH_INTERVAL = 0.25

function VP.RefreshThrottled()
  if not VP.IsActive() then return end
  if VP.Auction and VP.Auction.IsOpen and VP.Auction.IsOpen() and GetTime then
    local now = tonumber((GetTime())) or 0
    local last = VP.lastAHRefreshAt
    if last and now >= last and (now - last) < VP.AH_REFRESH_INTERVAL then
      VP.refreshThrottled = (VP.refreshThrottled or 0) + 1
      if VP.RequestUpdate then VP.RequestUpdate() end
      return
    end
    VP.lastAHRefreshAt = now
  end
  VP.Refresh()
end

function VP.Refresh()
  if not VP.IsActive() then return end
  -- 0.12.17: never re-enter a refresh that is still running (event storms).
  if VP.refreshing then VP.refreshSkipped = (VP.refreshSkipped or 0) + 1; return end
  VP.refreshing = true
  local t0 = VP.Debug and VP.Debug.NowMs and VP.Debug.NowMs() or nil
  local ok, err = pcall(VP.RefreshBody)
  VP.refreshing = false
  if t0 and VP.Debug and VP.Debug.NoteSlow then
    VP.Debug.NoteSlow("Refresh", VP.Debug.NowMs() - t0)
  end
  if not ok then error(err, 0) end
end

function VP.RefreshBody()
  if not VP.IsActive() then return end
  VP.lastRefreshAt = GetTime and GetTime() or 0
  local db = VP.InitDB()
  local blacksmith = VP.Blacksmith and VP.Blacksmith.On()
  local prof = blacksmith and VP.professions.bs or VP.professions[db.prof] or VP.professions.jc
  if VP.Craft.TradeSkillOpen(prof) then VP.Planner.CacheTradeSkill(prof) end
  if VP.Recipes and VP.Craft.TrainerOpen() then VP.Recipes.ScanTrainer(false) end
  local plan = blacksmith and VP.Blacksmith.Build() or VP.Planner.Build(prof.key)
  VP.plan = plan
  -- Keep this character's enchanting reservation fresh on every tab.
  if VP.Account and VP.Account.RecordOwn and not (VP.Enchant and VP.Enchant.On()) then pcall(VP.Account.RecordOwn) end
  if not blacksmith and VP.Planner.BulkOn() and plan.learned and plan.state == "level" then
    plan.bulk = VP.Planner.BulkPlan(plan)
  end
  local milestone = UI.Milestone(plan)
  if milestone then
    if type(db.milestones) ~= "table" then db.milestones = {} end
    local key = prof.key .. ":" .. tostring(prof.milestone.skill)
    if not db.milestones[key] then
      db.milestones[key] = true
      UI.ShowHint(milestone)
      UI.hint.remaining = 6
    end
  end
  local capNow = tonumber(db.capPercent) or 200
  if capNow >= 500 and not db.capHintShown then
    db.capHintShown = true
    UI.ShowHint("Потолок цены сейчас " .. capNow .. "%. Обычная цена больше не сбивается случайными дешёвыми лотами: можно снизить потолок до 200%: ПКМ по кнопке -> Общие")
    if UI.hint then UI.hint.remaining = 8 end
  end

  -- AH results
  VP.Auction.CheckTimeout()
  local buy = UI.NextBuy(plan)
  if not buy and VP.Auction.IsOpen() then
    local est = UI.EstimateBuy and UI.EstimateBuy(plan)
    if est and VP.Mail.buyOverride == est.id then buy = est end
  end
  local otherMode = blacksmith or (VP.Enchant and VP.Enchant.On()) or (VP.Earn and VP.Earn.On())
  local dailyNeed = VP.Daily and VP.Daily.Need and VP.Auction.itemID and VP.Daily.Need(VP.Auction.itemID) or 0
  if dailyNeed <= 0 and VP.Necklace and VP.Necklace.ShopNeed and VP.Auction.itemID then
    dailyNeed = VP.Necklace.ShopNeed(VP.Auction.itemID) or 0
  end
  if not otherMode and dailyNeed <= 0 and not buy and VP.Auction.IsOpen() and (plan.current or plan.state == "done") then
    local A = VP.Auction
    local fallbackDesign = false
    local part = plan.part
    local design = part and part.recipe and part.recipe.design
    -- Rare fallback: the UI lets the user buy a design that is missing but not listed as a purchase.
    if design and A.itemID == design and VP.Planner.KnowsRecipe(prof, part.spell) ~= true
        and (plan.owned[design] or 0) == 0 then
      fallbackDesign = true
    end
    if A.sell and (A.sell.waiting or A.sell.queued or A.sell.scanned) then fallbackDesign = true end
    if not fallbackDesign and (A.waiting or A.queued or A.resultsReady) then
      if VP.Debug then VP.Debug.Add("nothing left to buy, scan cancelled") end
      A.StopScan()
    end
  end
  if not otherMode and VP.Auction.IsOpen() then
    if buy then
      if VP.Auction.itemID ~= buy.id then
        if not (VP.Auction.UseCached and VP.Auction.UseCached(prof, buy.id)) then
          VP.Auction.results = nil
        end
      end
      VP.Auction.CollectResults(prof, buy.count)
      if VP.Auction.IsUnavailable and VP.Auction.IsUnavailable(buy.id) then
        plan = VP.Planner.Build(prof.key)
        VP.plan = plan
      end
    elseif dailyNeed > 0 and VP.Auction.itemID then
      VP.Auction.CollectResults(prof, dailyNeed)
    end
  end

  if VP.Enchant and VP.Enchant.On() and VP.professions.ench and not VP.Planner.GetSkill(VP.professions.ench) then
    local ep = VP.Enchant.Build()
    VP.plan = ep
    local text = "У персонажа нет наложения чар"
    local ed = { click = "window", ench = true, done = true, label = text, todo = text }
    VP.Enchant.CacheTooltip(ep, ed)
    VP.decision = ed
    VP.refreshSeq = (VP.refreshSeq or 0) + 1
    UI.UpdateLauncher(ed, ep)
    UI.UpdateSecure(ed, ep)
    if UI.window and UI.window:IsShown() then UI.UpdateWindow(ed, ep) end
    if UI.RefreshLauncherTooltip then UI.RefreshLauncherTooltip() end
    return
  end
  if VP.Enchant and VP.Enchant.On() then
    local ep = VP.Enchant.Build()
    VP.plan = ep
    if VP.Account then VP.Account.RecordEnchNeeds(ep) end
    if VP.Auction.IsOpen() and VP.Auction.itemID then
      local need = VP.Auction.RemainingNeed(ep.prof, VP.Auction.itemID)
      if need > 0 then VP.Auction.CollectResults(ep.prof, need) end
    end
    local ed = VP.Enchant.Decide(ep)
    if VP.Auction.IsOpen() and VP.Sell.SellFirst() and VP.Sell.AHEnabled()
        and not (VP.Enchant.ScrollBatchHold and VP.Enchant.ScrollBatchHold(ep)) then
      local pd = postDecision(ed, ep)
      if pd then pd.ench = true; ed = pd end
    end
    if VP.Account and ed and ed.click ~= "mail" and not (VP.Enchant.ScrollBatchHold and VP.Enchant.ScrollBatchHold(ep)) then
      local sd = VP.Account.SendDecision()
      if sd and ed.click == "window" then sd.ench = true; ed = sd end
    end
    -- 0.13.29: open mailbox with letters: take mail first, before any enchanting step.
    local M = VP.Mail
    if ed and M and M.IsOpen and M.IsOpen() and ed.click ~= "mail" then
      local n, hidden = 0, 0
      if M.OpenAllCount then n, hidden = M.OpenAllCount() end
      local running = M.OpenAllRunning and M.OpenAllRunning()
      if running or M.autoTake or (tonumber(n) or 0) + (tonumber(hidden) or 0) > 0 then
        local md = UI.MailDecision(ed, ep)
        if md and md.click == "mail" then md.ench = true; ed = md end
      end
    end
    ep.tasks = { required = {}, later = {}, optional = {} }
    if ed and VP.Daily and VP.Daily.Enabled() and VP.Planner.GetSkill(VP.professions.jc) then
      local active = VP.Daily.ActiveQuest()
      local dd = active and VP.Daily.Decide(ep)
      if dd and dd.activeDaily then
        ed.optionalDaily = dd
        local text = dd.dailyAction .. ". " .. dd.dailyReagents
        ep.tasks.optional[1] = { kind = "extra", priority = "optional", action = text, text = text, label = text, available = true }
      end
    end
    if ed and not ed.optionalDaily and VP.Necklace then
      local nd = VP.Necklace.Decide(ep)
      if nd then
        ed.optionalDaily = nd
        ep.tasks.optional[1] = { kind = "extra", priority = "optional", action = nd.label, text = nd.label, label = nd.label, available = true }
      end
    end
    if not (VP.Enchant.ScrollBatchHold and VP.Enchant.ScrollBatchHold(ep)) then
      ed = UI.ApplyPendingScannedPost(ed, ep)
      ed = UI.FinishSales(ed, ep)
    end
    if ed.ench == nil and (ed.illiquidVendor) then ed.ench = true end
    if VP.Auction.pendingPost and (ed.click == "post" or ed.click == "sellscan" or ed.click == "wait") then ed.ench = true end
    ed.nextActions = {}
    VP.Enchant.CacheTooltip(ep, ed)
    VP.decision = ed
    VP.refreshSeq = (VP.refreshSeq or 0) + 1
    UI.UpdateLauncher(ed, ep)
    UI.UpdateSecure(ed, ep)
    if UI.window and UI.window:IsShown() then UI.UpdateWindow(ed, ep) end
    if UI.RefreshLauncherTooltip then UI.RefreshLauncherTooltip() end
    return
  end
  if VP.Blacksmith and VP.Blacksmith.On and VP.Blacksmith.On() then
    local bp = plan
    VP.plan = bp
    if VP.Auction.IsOpen() and VP.Auction.itemID then
      local need = VP.Auction.RemainingNeed(bp.prof, VP.Auction.itemID)
      if need > 0 then VP.Auction.CollectResults(bp.prof, need) end
    end
    local bd = VP.Blacksmith.Decide(bp)
    if VP.Auction.IsOpen() and VP.Sell.SellFirst() and VP.Sell.AHEnabled() then
      local pd = postDecision(bd, bp)
      if pd then pd.bs = true; bd = pd end
    end
    -- mailbox first
    local M = VP.Mail
    if bd and M and M.IsOpen and M.IsOpen() and bd.click ~= "mail" then
      local n, hidden = 0, 0
      if M.OpenAllCount then n, hidden = M.OpenAllCount() end
      local running = M.OpenAllRunning and M.OpenAllRunning()
      if running or M.autoTake or (tonumber(n) or 0) + (tonumber(hidden) or 0) > 0 then
        local md = UI.MailDecision(bd, bp)
        if md and md.click == "mail" then md.bs = true; bd = md end
      end
    end
    bp.tasks = { required = {}, later = {}, optional = {} }
    if bd and VP.Daily and VP.Daily.Enabled() and VP.Planner.GetSkill(VP.professions.jc) then
      local active = VP.Daily.ActiveQuest()
      local dd = active and VP.Daily.Decide(bp)
      if dd and dd.activeDaily then
        bd.optionalDaily = dd
        local text = dd.dailyAction .. ". " .. dd.dailyReagents
        bp.tasks.optional[1] = { kind = "extra", priority = "optional", action = text, text = text, label = text, available = true }
      end
    end
    bd = UI.ApplyPendingScannedPost(bd, bp)
    bd = UI.FinishSales(bd, bp)
    if bd.bs == nil and (bd.illiquidVendor) then bd.bs = true end
    if VP.Auction.pendingPost and (bd.click == "post" or bd.click == "sellscan" or bd.click == "wait") then bd.bs = true end
    bd = UI.SpaceDecision(bd, bp)
    if VP.Bags and VP.Bags.CanOrganizeOnClick(bd) then bd.organize = true end
    if not VP.Blacksmith.CanAct() then bd = VP.Blacksmith.Decide(bp) end
    bd.bs = true
    bd.nextActions = {}
    if VP.Blacksmith.CacheTooltip then VP.Blacksmith.CacheTooltip(bp, bd) end
    VP.decision = bd
    VP.refreshSeq = (VP.refreshSeq or 0) + 1
    UI.UpdateLauncher(bd, bp)
    UI.UpdateSecure(bd, bp)
    if UI.window and UI.window:IsShown() then UI.UpdateWindow(bd, bp) end
    if UI.RefreshLauncherTooltip then UI.RefreshLauncherTooltip() end
    return
  end
  local d = UI.Decide(plan)
  -- At a vendor: left click sells finished leveling products.
  plan.sellList, plan.sellItems, plan.sellValue, plan.sellStacks = VP.Sell.VendorList(plan)
  plan.sellEmergency = nil
  if VP.Sell.IsOpen() and not d.useDesign then
    if plan.sellStacks > 0 then
      d = { click = "sell", todo = d.todo,
        label = "ЛКМ: продать " .. plan.sellItems .. " " .. VP.Plural(plan.sellItems, "вещь", "вещи", "вещей") .. " от прокачки (~" .. VP.Money(plan.sellValue) .. ")" }
      if plan.sellStacks > VP.Sell.MAX_PER_CLICK then
        d.label = d.label .. ", за раз до " .. VP.Sell.MAX_PER_CLICK .. " стопок"
      end
      local whole, split, blocked = false, nil, nil
      for _, e in ipairs(plan.sellList) do
        for _, sl in ipairs(e.slots) do
          if not sl.locked then
            if not sl.partial then whole = true
            elseif VP.Sell.SplitDestination(plan.prof, e.id, sl.bag) then split = split or sl.stack
            else blocked = blocked or sl.stack end
          end
        end
      end
      if not whole and split then
        local text = "Нажми ЛКМ: отделить излишек " .. tostring(split.name) .. " x" .. tostring(split.sell)
        d.label, d.splitText = text, text
      elseif not whole and blocked then
        local text = VP.Sell.NoSplitSpace(blocked)
        d.label, d.splitText, d.splitBlocked = text, text, true
      end
    end
  end
  VP.Auction.CheckTimeout()
  d = UI.MailDecision(d, plan)
  d = UI.SellDecision(d, plan)
  d = UI.LocalDecision(d, plan)
  d = UI.MarkOpenJC(d, plan)
  d = UI.SpaceDecision(d, plan)
  local splitting = VP.Sell.SplitStatus and VP.Sell.SplitStatus()
  if splitting and (VP.Sell.IsOpen() or VP.Auction.IsOpen()) then
    d = { click = "wait", waitSell = true, label = splitting, todo = splitting }
  end
  -- Only idle states: never replace buying, crafting, training, mail or selling.
  if VP.Bags and VP.Bags.CanOrganizeOnClick(d) then
    d.organize = true
  end
  if VP.Earn and VP.Earn.On() then
    plan.earnMode = true
    if VP.Auction.IsOpen() then
      VP.Earn.ScanOwnAuctions()
      if VP.Auction.itemID then
        local eneed = VP.Auction.RemainingNeed(prof, VP.Auction.itemID)
        if eneed > 0 then VP.Auction.CollectResults(prof, eneed) end
      end
    end
    local ed = VP.Earn.Decide(plan)
    plan.earnUnderlying = ed
    if VP.Auction.IsOpen() and VP.Sell.SellFirst() and VP.Sell.AHEnabled() then
      local pd = postDecision(ed, plan)
      if pd then pd.earn = true; ed = pd end
    end
    if ed then d = ed end
    -- 0.10.0: prospecting when cuts are done, repost undercut lots, emblems last.
    if ed and ed.done and VP.ScrollEarn and VP.ScrollEarn.Decide then
      local sd = VP.ScrollEarn.Decide(plan)
      if sd and not sd.done then ed = sd; d = sd end
    end
    if ed and ed.done and VP.Cook and VP.Cook.Decide then
      local cd = VP.Cook.Decide(plan)
      if cd and not cd.done then ed = cd; d = cd end
    end
    if ed and ed.done and VP.Prospect then
      local pd = VP.Prospect.Decide(plan)
      if pd then d = pd end
    end
    -- 0.12.15: hint to buy a cut design for a raw epic gem without a known cut.
    if d and VP.Earn.DesignHint then
      local hint = VP.Earn.DesignHint(plan)
      if hint then
        d.designHint = hint
        d.label = tostring(d.label or "") .. ". " .. hint
      end
    end
    if VP.Repost and d and d.click ~= "post" and d.click ~= "sellscan" and d.click ~= "buy" and d.click ~= "search" then
      local rd = VP.Repost.Decide(plan)
      if rd and (d.done or rd.click == "repostpost") then d = rd end
    end
  end
  local beforeDaily = d
  -- Jewelcrafting dailies.
  -- Earn mode: an active daily is the main action.
  -- Leveling mode: the leveling route is main; the daily is optional unless it is doable here
  -- and the leveling route has nothing to do at this place.
  if VP.Daily and d then
    local dd = VP.Daily.Decide(plan)
    if dd and dd.daily then
      if dd.activeDaily and not dd.dailySkipped then
        local useDaily = false
        if VP.Earn and VP.Earn.On() then
          useDaily = true
        elseif d.click ~= "wait" and d.click ~= "mail" then
          local place = VP.Planner.OpenPlace(plan)
          if dd.dailyTurnIn then
            useDaily = true
          elseif VP.Daily.AtTimothy() and d.click ~= "learn" then
            useDaily = true
          elseif d.done or plan.state == "done" then
            useDaily = true
          elseif place and d.click == "window" and not d.openJC and not d.space and VP.Daily.DoableHere(dd, plan) then
            useDaily = true
          elseif place == "auction" and (dd.click == "search" or dd.click == "buy")
              and d.click ~= "search" and d.click ~= "buy" and d.click ~= "post"
              and d.click ~= "sellscan" and d.click ~= "estimate" and not d.space then
            useDaily = true
          end
        end
        if useDaily then d = dd else d.optionalDaily = dd end
      elseif dd.dailySkipped then
        if d.done then d = dd else d.optionalDaily = dd end
      elseif VP.Modes and VP.Modes.Current() ~= "ench" and (d.done or d.click == "window") then
        if dd.dailyReminder and not d.done then
          d.optionalDaily = dd
        elseif not dd.dailyReminder or d.done or VP.Modes.Current() == "jc" then
          d = dd
        end
      end
    end
  end
  -- Dalaran cooking dailies: earning mode only.
  if VP.CookDaily and d and VP.Earn and VP.Earn.On() then
    local cd = VP.CookDaily.Decide(plan)
    if cd then
      local atNPC = VP.CookDaily.AtNPC()
      local busy = d.click == "wait" or d.click == "mail"
      local jcActive = d.daily and d.activeDaily and not d.dailySkipped and not d.cookDaily
      if cd.dailySkipped then
        if d.done then
          -- Do not block other earning; the skipped daily remains informational only.
        end
      elseif cd.activeDaily then
        if not busy and (not jcActive or atNPC) then
          if jcActive then cd.optionalDaily = d
          elseif d.optionalDaily and d.optionalDaily ~= d then cd.optionalDaily = d.optionalDaily end
          d = cd
        else
          d.optionalCookDaily = cd
        end
      elseif not busy and (atNPC or d.done) then
        d = cd
      elseif not busy and d.daily and d.dailyReminder then
        d.optionalCookDaily = cd
      elseif not busy and d.click == "window" then
        d.optionalCookDaily = cd
      end
    end
  end
  if VP.Account and d and d.click ~= "mail" and d.click ~= "sendowl" then
    local sd = VP.Account.SendDecision()
    if sd then
      if d.click == "window" then d = sd else d.optionalSend = sd end
    end
  end
  if VP.Earn and VP.Earn.On() and d and plan and UI.EarnPriority then
    local preferred = UI.EarnPriority(d, plan, postDecision)
    if preferred then d = preferred end
  end
  d = UI.ApplyPendingScannedPost(d, plan)
  d = UI.FinishSales(d, plan)
  -- 0.13.3: only when the auction house has nothing else to do.
  if VP.Necklace and VP.Necklace.ApplyShop and not (VP.Start and VP.Start.On()) then
    d = VP.Necklace.ApplyShop(d, plan, (VP.Earn and VP.Earn.On()) and beforeDaily or nil)
  end
  -- 0.13.7: earn mode - bought items / auction gold waiting in the mailbox come before
  -- hints to go elsewhere. Purchases in transit are known before the mailbox is opened.
  if VP.Earn and VP.Earn.On() and d and plan and VP.Earn.MailFirst then
    d = VP.Earn.MailFirst(d, plan) or d
  end
  d = UI.AHPriority(d, plan, beforeDaily)
  plan.tasks = VP.Planner.Tasks(plan, d)
  if plan.tasks and plan.tasks.optional then
    if d.optionalDaily then
      local od = d.optionalDaily
      local text = od.dailyAction and (od.dailyAction .. ". " .. od.dailyReagents) or od.label
      table.insert(plan.tasks.optional, 1, { kind = "extra", priority = "optional", action = text, text = text, label = text, available = true })
    end
    local nested = (d.necklace or (d.daily and d.activeDaily)) and d.optionalDaily and d.optionalDaily.optionalDaily
    if nested and (nested.necklace or nested.activeDaily) and nested ~= d then
      local text = nested.dailyAction or nested.label
      table.insert(plan.tasks.optional, { kind = "extra", priority = "optional", action = text, text = text, label = text, available = true })
    end
    if d.optionalCookDaily then
      local od = d.optionalCookDaily
      local text = od.dailyAction and (od.dailyAction .. ". " .. od.dailyReagents) or od.label
      table.insert(plan.tasks.optional, #plan.tasks.optional >= 1 and 2 or 1,
        { kind = "extra", priority = "optional", action = text, text = text, label = text, available = true })
    end
    if d.optionalEmblem then
      local od = d.optionalEmblem
      table.insert(plan.tasks.optional, { kind = "extra", priority = "optional", action = od.label, text = od.label, label = od.label, available = true })
    end
  end
  d.nextActions = UI.NextActions(d, plan)
  -- Earn mode: list earning strategies, not the jewelcrafting leveling route.
  if VP.Earn and VP.Earn.On() then
    local out = {}
    local function addEarn(text)
      if text and text ~= "" and #out < 3 then
        for _, old in ipairs(out) do if old == text then return end end
        out[#out + 1] = text
      end
    end
    if beforeDaily and beforeDaily ~= d then
      addEarn(tostring(beforeDaily.label or beforeDaily.todo or ""))
    end
    local ep = plan.earn
    for _, row in ipairs(ep and ep.planned or {}) do
      addEarn("для заработка: сделай " .. tostring(row.cut.name) .. " x" .. tostring(row.qty) .. " и выставь на аукцион")
    end
    if #out == 0 and not (d.done) then
      addEarn("затем проверь прибыльные огранки и продай готовые камни на аукционе")
    end
    d.nextActions = out
  end
  -- 0.13.0: mode "Начало" is passive.
  if VP.Start and VP.Start.On() then
    d = VP.Start.Decision()
    if plan then plan.tasks = nil end
  end
  VP.decision = d
  VP.refreshSeq = (VP.refreshSeq or 0) + 1
  UI.WatchDesignLock(d)
  UI.UpdateLauncher(d, plan)
  UI.UpdateSecure(d, plan)
  if UI.window and UI.window:IsShown() then UI.UpdateWindow(d, plan) end
  if UI.RefreshLauncherTooltip then UI.RefreshLauncherTooltip() end
end

-- VibeAITools 0.12.14: final adjustments shared by all modes.
function UI.FinishSales(d, plan)
  if not d or not plan then return d end
  local SR, S, A = VP.SellRules, VP.Sell, VP.Auction
  if not SR then return d end
  local busy = d.click == "wait" or d.click == "mail" or d.click == "sendowl"
  local busyMail = VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen()

  -- Illiquid items marked for the vendor must be sellable in every mode, including enchanting.
  local marked = SR.IlliquidVendorStacks(plan)
  if #marked > 0 and not busy and not busyMail then
    local names = {}
    for _, st in ipairs(marked) do
      names[#names + 1] = tostring(st.name or SR.ItemLabel(st.id)) .. " x" .. tostring(st.sell or st.count or 1)
    end
    if S.IsOpen() then
      if d.click ~= "sell" then
        local text = "ЛКМ: продать торговцу " .. table.concat(names, ", ")
        d = { click = "sell", ench = d.ench, earn = d.earn, label = text, todo = text, illiquidVendor = true }
      end
    elseif (d.done or (d.click == "window" and not d.openJC and not d.plannedBuy and not d.daily))
        or (VP.Earn and VP.Earn.On() and not A.IsOpen() and (d.click == "buy" or d.click == "search" or d.plannedBuy))
        or d.noGold then
      if not (d.daily and d.activeDaily) then
        local text = "Иди к любому торговцу: продай неликвид " .. table.concat(names, ", ")
        d = { click = "window", ench = d.ench, earn = d.earn, label = text, todo = text, illiquidVendor = true }
      end
    end
  end

  -- Owned raw gems that are better cut: use them before buying or stopping for lack of gold.
  if VP.Earn and VP.Earn.On() and VP.Earn.RawCutDecision and not busy and not busyMail and not d.rawCut then
    local buying = d.click == "buy" or d.click == "search" or d.plannedBuy or d.noGold
      or d.click == "emblemgem" or d.click == "emblemexchange"
    local idle = d.done or (d.click == "window" and not d.openJC and not d.space and not d.illiquidVendor)
    if (buying or idle) and not (d.daily and d.activeDaily and not d.noGold) and not d.cookDaily then
      local cut = VP.Earn.RawCutDecision(plan)
      if cut then d = cut end
    end
  end

  -- Ask about illiquid items at the auction house; the main action continues with other items.
  local pending, more = nil, 0
  if A.IsOpen() and S.AHEnabled() and VP.Earn and VP.Earn.HasIlliquid and VP.Earn.HasIlliquid() then
    local seen = {}
    for _, st in ipairs(SR.AllPostCandidates(plan)) do
      if not seen[st.id] and SR.IlliquidBlock(st.id) == "ask" then
        seen[st.id] = true
        if not pending then pending = st.id else more = more + 1 end
      end
    end
    local rp = VP.Repost and VP.Repost.pending
    if not pending and rp and SR.IlliquidBlock(rp.id) == "ask" then pending = rp.id end
  end
  if pending then
    if d ~= nil then
      local copy = {}
      for k, v in pairs(d) do copy[k] = v end
      d = copy
      d.illiquidAsk = pending
    end
  end
  VP.illiquidPending = pending
  if UI.UpdateIlliquid then UI.UpdateIlliquid(pending, more) end
  return d
end
