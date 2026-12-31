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
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropColor(0.05, 0.05, 0.07, alpha or 0.97)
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
  local best
  for id, n in pairs(plan.bulk.buy) do
    if n > 0 then
      local rank = (current[id] or 0) > 0 and 0 or 1
      if not best or rank < best.rank or (rank == best.rank and id < best.id) then
        best = { id = id, count = n, rank = rank }
      end
    end
  end
  if best then return { id = best.id, count = best.count } end
  return nil
end

-- Next item to buy for the current step: first missing item (by list order).
function UI.NextBuy(plan)
  if not plan or not plan.current then return nil end
  if UI.BulkShopping(plan) then return UI.BulkNext(plan) end
  local part = plan.part
  local design = part and part.recipe and part.recipe.design
  if design and plan.buyNow and (plan.buyNow[design] or 0) > 0
      and not VP.Planner.KnowsRecipe(plan.prof, part.spell) then
    return { id = design, count = plan.buyNow[design] }
  end
  local list = buyListSorted(plan, plan.buyNow)
  return list[1]
end

local function count(t, id) return tonumber(t and t[id]) or 0 end

local function acquired(plan, id)
  local prof = plan.prof
  local name = VP.Planner.ItemName(prof, id)
  if count(plan.bags, id) > 0 then
    return "ЛКМ: выучи " .. name .. " x1 из сумок"
  elseif count(plan.bank, id) > 0 then
    return "Иди в банк: забери " .. name .. " x1, затем выучи его левым кликом по VibeProf"
  elseif count(plan.mail, id) > count(plan.transit, id) then
    return "Иди на почту: забери " .. name .. " x1"
  elseif count(plan.transit, id) > 0 then
    return "Дождись письма в пути: " .. name .. " x1, затем иди на почту: забери " .. name .. " x1"
  elseif count(plan.mail, id) > 0 then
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
  if not id or count(plan.bags, id) == 0 or VP.Planner.KnowsRecipe(plan.prof, spell) then return end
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

local function designDecision(d, plan, spell, recipe)
  local prof, P, A = plan.prof, VP.Planner, VP.Auction
  d.needsRecipe = true
  d.designRecipe = recipe
  local id = recipe.design
  local have = id and acquired(plan, id)
  if have then
    d.click = "window"
    d.instruction = have
    setDesignUse(d, plan, spell, recipe)
    if count(plan.bags, id) > 0 then return d end
  elseif id then
    local name = recipe.name
    if A.IsOpen() and (count(plan.buyNow, id) > 0) then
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

local function finishDecision(d, plan)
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
    local tokens = count(plan.owned, f.token)
    local chal = count(plan.owned, f.questItem)
    local inLog = questInLog(f.quest)
    local daily = "Иди к Тимоти Джонсу (Даларан): возьми ежедневное задание ювелира и выполни его"
    if e and r and P.KnowsRecipe(prof, e.recipe) then
      local gems = count(plan.bags, e.gem)
      if gems > 0 then
        if VP.Craft.TradeSkillOpen(prof) then
          text = "В окне ювелирного дела: сделай " .. r.name .. " x" .. math.min(gems, e.count)
        else
          text = "Открой окно ювелирного дела: сделай " .. r.name .. " x" .. math.min(gems, e.count)
          d.verifyRecipe = true
        end
      elseif count(plan.bank, e.gem) > 0 then
        text = "Иди в банк: забери " .. P.ItemName(prof, e.gem) .. " x" .. count(plan.bank, e.gem)
      else
        text = daily .. ", чтобы получить " .. P.ItemName(prof, e.gem)
      end
      nxt = { "сделай " .. r.name .. " (можно до " .. e.count .. ")", "выполни ежедневные задания ювелира в Даларане" }
    elseif e and r and acquired(plan, e.design) then
      text = acquired(plan, e.design)
      nxt = { "сделай " .. r.name, daily }
      if count(plan.bags, e.design) > 0 then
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
UI.DesignDecision = designDecision
UI.FinishDecision = finishDecision
-- Materials may be owned but stored outside the bags.
function UI.MissingMaterial(plan, recipe)
  local prof, P = plan.prof, VP.Planner
  for _, rg in ipairs(recipe.reagents or {}) do
    local id, per = rg[1], rg[2]
    local have = math.max(0, count(plan.bags, id) - ((prof.reserve or {})[id] or 0))
    if have < per then
      local lack = per - have
      local name = P.ItemName(prof, id)
      if count(plan.bank, id) >= lack then
        return "Иди в банк: забери " .. name .. " x" .. count(plan.bank, id) .. " для рецепта " .. recipe.name
      elseif count(plan.transit, id) > 0 then
        local left = VP.Mail and VP.Mail.TransitRemaining and VP.Mail.TransitRemaining(id)
        return "Дождись доставки: " .. name .. " x" .. count(plan.transit, id) .. ", затем проверь почтовый ящик"
          .. (left and (" (ожидание ещё ~" .. VP.Mail.FormatRemaining(left) .. ")") or "")
      elseif count(plan.mail, id) > 0 then
        return "Иди к почтовому ящику: забери " .. name .. " x" .. count(plan.mail, id)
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
    return finishDecision(d, plan)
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
    if count(plan.bags, recipe.design) > 0 and not P.KnowsRecipe(prof, spell)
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
        return designDecision(d, plan, part.spell, recipe)
      end
      if known == false and recipe.source ~= "trainer" then
        return designDecision(d, plan, part.spell, recipe)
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
          return designDecision(d, plan, spell, recipe)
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
      and count(plan.bags, d.designRecipe.design) == 0
      and count(plan.bank, d.designRecipe.design) == 0
      and count(plan.mail, d.designRecipe.design) > 0 then
    return d
  end
  if d.designRecipe and d.designRecipe.design and count(plan.bags, d.designRecipe.design) > 0 then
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
  local ah = VP.Sell.Surplus(plan)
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
    if scan and scan.scanned and scan.lowestUnit and scan.lowestUnit > 0 then
      rejected = VP.Sell.Where(plan.prof, o.id, totals[o.id], o.vendor, scan.lowestUnit) ~= "ah"
      if not rejected and A.SellFloorAboveMarket then
        rejected = A.SellFloorAboveMarket(plan.prof, { id = o.id, count = totals[o.id], vendor = o.vendor })
      end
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
    local buyout = unit * n
    local lots = ""
    if n > (st.sell or st.count) and (st.count or 1) == 1 then
      lots = ", " .. n .. " " .. VP.Plural(n, "лот", "лота", "лотов")
    end
    return { click = "post", sell = st,
      label = "ЛКМ: выставить " .. st.name .. " x" .. n .. " за " .. VP.Money(buyout) .. " (" .. VP.Money(unit) .. "/шт" .. lots .. why .. ")",
      todo = "Выстави на аукцион " .. st.name .. " x" .. n .. " по " .. VP.Money(unit) .. "/шт" .. why .. "." }
  end
  if A.waiting then
    local text = "Жду ответа аукциона, затем выставлю " .. tostring(st.name)
    return { click = "wait", waitSell = true, label = text, todo = text }
  end
  local n = totals[st.id] or st.sell or st.count
  if A.singleOnly and A.singleOnly[st.id] then n = st.sell or st.count end
  return { click = "sellscan", sell = st,
    label = "ЛКМ: узнать цену для продажи " .. st.name .. " x" .. n,
    todo = "Узнай цену на аукционе, затем выставь " .. st.name .. " x" .. n .. "." }
end

-- At the auction house: post all AH-destined surplus, then buy, then craft or do anything else.
function UI.SellDecision(d, plan)
  if not VP.Auction.IsOpen() or not plan then return d end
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

function UI.NextActions(d, plan)
  if not plan then return {} end
  local prof, P = plan.prof, VP.Planner
  local out = {}
  if plan.state == "done" then
    local f = d and d.finishActions
    if not f then f = finishDecision({ click = "window" }, plan).finishActions end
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
      if id and count(plan.bags, id) == 0 then
        if count(plan.buyNow, id) > 0 or not (count(plan.owned, id) > 0) then
          out[#out + 1] = "забери " .. P.ItemName(prof, id) .. " x1 из почтового ящика"
        end
        out[#out + 1] = "используй " .. P.ItemName(prof, id) .. " x1 из сумок, чтобы выучить " .. r.name
      end
      local mats = {}
      for _, rg in ipairs(r.reagents) do
        local c = count(plan.buyNow, rg[1])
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


local previousNextActions = UI.NextActions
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
  if not d or not d.designLocked then
    if UI.designPoll then UI.designPoll:Hide() end
    return
  end
  if not CreateFrame then return end
  if not UI.designPoll then
    local f = CreateFrame("Frame", "VibeProfDesignPoll")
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

function VP.Refresh()
  if not VP.IsActive() then return end
  local db = VP.InitDB()
  local prof = VP.professions[db.prof] or VP.professions.jc
  if VP.Craft.TradeSkillOpen(prof) then VP.Planner.CacheTradeSkill(prof) end
  if VP.Recipes and VP.Craft.TrainerOpen() then VP.Recipes.ScanTrainer(false) end
  local plan = VP.Planner.Build(prof.key)
  VP.plan = plan
  if VP.Planner.BulkOn() and plan.learned and plan.state == "level" then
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
    UI.ShowHint("Потолок цены сейчас " .. capNow .. "%. Обычная цена больше не сбивается случайными дешёвыми лотами: можно снизить потолок до 200%: ПКМ по кнопке -> Опции")
    if UI.hint then UI.hint.remaining = 8 end
  end

  -- AH results
  VP.Auction.CheckTimeout()
  local buy = UI.NextBuy(plan)
  if not buy and VP.Auction.IsOpen() then
    local est = UI.EstimateBuy and UI.EstimateBuy(plan)
    if est and VP.Mail.buyOverride == est.id then buy = est end
  end
  if not buy and VP.Auction.IsOpen() and (plan.current or plan.state == "done") then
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
  if buy and VP.Auction.IsOpen() then
    if VP.Auction.itemID ~= buy.id then
      VP.Auction.results = nil
    end
    VP.Auction.CollectResults(prof, buy.count)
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
    if VP.Auction.IsOpen() then VP.Earn.RequestOwnAuctions() end
    local ed = VP.Earn.Decide(plan)
    if ed then d = ed end
    plan.earnMode = true
  end
  plan.tasks = VP.Planner.Tasks(plan, d)
  d.nextActions = UI.NextActions(d, plan)
  VP.decision = d
  UI.WatchDesignLock(d)
  UI.UpdateLauncher(d, plan)
  UI.UpdateSecure(d, plan)
  if UI.window and UI.window:IsShown() then UI.UpdateWindow(d, plan) end
  if UI.RefreshLauncherTooltip then UI.RefreshLauncherTooltip() end
end

-- Perform the decided action. Only called from OnClick handlers.
-- Temporary on-screen hint. Left-click never opens the main window.
-- One explicit instruction shared by the first tooltip line and the on-screen hint.
function UI.PausedInstruction()
  local state = VP.State and VP.State() or "active"
  if state == "instance" then
    return "Выйди из подземелья или рейда, затем нажми ЛКМ по VibeProf, чтобы продолжить прокачку ювелирного дела"
  elseif state == "combat" then
    return "Дождись окончания боя, затем нажми ЛКМ по VibeProf, чтобы продолжить прокачку ювелирного дела"
  end
end

local function auctionInstruction(d, plan)
  local A, P = VP.Auction, VP.Planner
  local buy = d.buy or UI.NextBuy(plan)
  if not buy then
    return "Закрой аукцион и открой окно ювелирного дела: проверь следующий рецепт"
  end
  local prof = plan.prof
  local name = P.ItemName(prof, buy.id)
  local item = name .. " x" .. buy.count
  local design
  for _, r in pairs(prof.recipes) do
    if r.design == buy.id then design = r; break end
  end
  local alternative = design and design.designVendorBuy
  if A.itemID == buy.id then
    local over = A.scanInfo and A.scanInfo.over
    if not (A.results and #A.results > 0) and over then
      local base = "Не покупай " .. item .. " на аукционе (дороже потолка, дешевле всего "
        .. VP.Money(over.unit) .. "/шт): "
      if alternative then return base .. alternative end
      if over.needPercent <= 1000 then
        return base .. "нажми ЛКМ позже, чтобы найти дешевле, или подними потолок до " .. over.needPercent .. "%: ПКМ по кнопке -> Опции"
      end
      return base .. "нажми ЛКМ позже, чтобы найти другой лот"
    end
    local wait = A.WaitState and A.WaitState()
    if wait then
      local page = (VP.Auction.page or 0) + 1
      if VP.Auction.queued then
        return "Ищу " .. tostring(VP.Auction.itemName or item) .. " на аукционе: жду, пока аукцион будет готов"
      end
      if VP.Auction.waiting then
        return "Ищу " .. tostring(VP.Auction.itemName or item) .. " на аукционе, стр. " .. page
      end
      return tostring(wait.why or "Покупка подтверждается")
    end
    if d.click == "buy" and A.results and A.results[1] then
      local lot = A.results[1]
      local money = VP.Safe(GetMoney)
      if type(money) == "number" and money < lot.buyout then
        if alternative then return "Не хватает денег: " .. alternative end
        return "Возьми из банка или заработай ещё " .. VP.Money(lot.buyout - money)
          .. ", затем купи на аукционе " .. lot.name .. " x" .. lot.count
      end
      if A.confirm then
        return "Нажми ЛКМ ещё раз: подтверди покупку на аукционе - " .. (design and ("эскиз: " .. design.name) or lot.name)
          .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
      end
      return "Нажми ЛКМ: купи " .. (design and ("эскиз: " .. design.name) or lot.name)
        .. " x" .. lot.count .. " на аукционе за " .. VP.Money(lot.buyout)
    end
    if A.status and not A.lastSearchOK then
      if A.lastSearchOK == false and A.scanInfo then
        if alternative then return "На аукционе нет лотов: " .. item .. ". " .. alternative end
        return (A.status or ("На аукционе нет лотов с ценой выкупа: " .. name)) .. ". Нажми ЛКМ позже, чтобы искать снова"
      end
      if design then
        return "Нажми ЛКМ: найди на аукционе эскиз: " .. design.name .. " x1"
      end
      return "Нажми ЛКМ: найди на аукционе " .. item .. " ещё раз"
    end
  end
  if design then
    return "Нажми ЛКМ: найди на аукционе эскиз: " .. design.name .. " x1, чтобы купить его"
  end
  return "Нажми ЛКМ: найди на аукционе " .. item .. ", чтобы купить"
end

local function baseInstruction(d, plan)
  local paused = UI.PausedInstruction()
  if paused then return paused end
  if not plan then return "Введи /reload, чтобы перезагрузить VibeProf и построить план ювелирного дела" end
  local prof, P, C = plan.prof, VP.Planner, VP.Craft
  if not d then
    return "Открой окно ювелирного дела: проверь текущий навык и рецепты"
  end

  if d.click == "design" and d.useDesign then
    return "ЛКМ: выучи " .. VP.Planner.ItemName(prof, d.useDesign.id) .. " x1 из сумок"
  end
  if d.space then
    return d.instruction or VP.Sell.FullBagsText(plan)
  end
  if d.click == "sell" then
    if d.splitText then return d.splitText end
    return "Нажми ЛКМ у торговца: продай " .. tostring(plan.sellItems or 0) .. " шт. изделий от прокачки"
  end
  if d.click == "mail" then
    if VP.Mail and VP.Mail.autoTake then return "Забираю почту..." end
    if VP.Mail and VP.Mail.OpenAllRunning and VP.Mail.OpenAllRunning() then
      local done, total = VP.Mail.OpenAllProgress()
      return "Забираю почту: " .. tostring(done) .. "/" .. tostring(total)
    end
    local n, hidden = 0, 0
    if VP.Mail and VP.Mail.OpenAllCount then n, hidden = VP.Mail.OpenAllCount() end
    if (n or 0) + (hidden or 0) <= 0 then return "ЛКМ: забрать всю почту" end
    return "ЛКМ: забрать всю почту (" .. tostring((n or 0) + (hidden or 0)) .. " " .. VP.Plural((n or 0) + (hidden or 0), "письмо", "письма", "писем") .. ")"
  end
  if d.click == "wait" then
    if d.waitSell or d.waitPost then
      return d.label or "Жди: идёт поиск цены продажи"
    end
    local left = VP.Mail and VP.Mail.PendingRemaining and VP.Mail.PendingRemaining() or 0
    left = math.max(0, math.ceil(left))
    return "Покупка подтверждается" .. (left > 0 and (" (" .. left .. " с)") or "")
  end
  if d.click == "estimate" and d.buy then
    for _, recipe in pairs(prof.recipes) do
      if recipe.design == d.buy.id then
        local name = P.ItemName(prof, d.buy.id)
        if count(plan.mail, d.buy.id) > count(plan.transit, d.buy.id) then
          return "Иди на почту: забери " .. name .. " x1"
        end
        return "Дождись письма в пути: " .. name .. " x1, затем иди на почту: забери " .. name
          .. " x1. Если письма нет, нажми ЛКМ ещё раз, чтобы купить снова"
      end
    end
    return "Иди к почтовому ящику: проверь, пришёл ли " .. P.ItemName(prof, d.buy.id) .. " x" .. d.buy.count
      .. ". Если письма нет, нажми ЛКМ ещё раз, чтобы купить на аукционе"
  end
  if (d.click == "search" or d.click == "buy") and VP.Auction.IsOpen() then
    return auctionInstruction(d, plan)
  end
  if d.instruction then return d.instruction end

  if plan.state == "learn" then
    if d.click == "learn" then return "Нажми ЛКМ у тренера ювелиров: выучи " .. prof.name end
    if C.TrainerOpen() then return "Закрой окно этого тренера и иди " .. prof.trainerText .. ": выучи " .. prof.name end
    return "Иди " .. prof.trainerText .. ": выучи " .. prof.name
  end
  if plan.state == "done" then
    return finishDecision({ click = "window" }, plan).instruction
  end

  if d.mailItems then
    return d.todo or ("Иди к почтовому ящику: забери предметы x" .. d.mailItems)
  end

  if plan.rankNeeded and d.click ~= "learn" then
    if C.TrainerOpen() then
      return "Закрой окно этого тренера и иди " .. prof.trainerText .. ": выучи " .. plan.rankNeeded.name
    end
    return "Иди " .. prof.trainerText .. ": выучи " .. plan.rankNeeded.name .. " (навык " .. plan.skill .. "/" .. plan.maxRank .. ")"
  end
  if d.click == "learn" then
    local i, label = C.NextTrainerService(plan)
    if i then return "Нажми ЛКМ у тренера ювелиров: выучи " .. tostring(label) end
    return "Иди " .. prof.trainerText .. ": выучи следующий рецепт ювелирного дела"
  end

  local buy = UI.NextBuy(plan)
  if buy and not d.verifyRecipe and not d.needsRecipe then
    local design
    for _, r in pairs(prof.recipes) do if r.design == buy.id then design = r; break end end
    if design then return "Иди к аукционеру: купи эскиз: " .. design.name .. " x1" end
    return "Иди к аукционеру: купи " .. P.ItemName(prof, buy.id) .. " x" .. buy.count
  end

  local spell, needed = C.TargetRecipe(plan)
  local recipe = spell and prof.recipes[spell]
  if recipe then
    local known = P.KnowsRecipe(prof, spell)
    if known == nil and d.click ~= "craft" then
      if C.TradeSkillOpen(prof) then
        return "В окне ювелирного дела: сбрось фильтры и поиск, чтобы проверить, изучен ли " .. recipe.name
      end
      return "Открой окно ювелирного дела: проверь, изучен ли рецепт " .. recipe.name
    end
    if known == false and d.click ~= "craft" then
      if recipe.source == "design" then
        return designDecision({ click = "window" }, plan, spell, recipe).instruction
      end
      if C.TrainerOpen() then
        return "Закрой окно этого тренера и иди " .. prof.trainerText .. ": выучи " .. recipe.name
      end
      return "Иди " .. prof.trainerText .. ": выучи " .. recipe.name
    end
    if d.click == "craft" then
      return "Нажми ЛКМ в окне ювелирного дела: сделай " .. recipe.name .. " x" .. tostring(needed or 1)
    end
    return "Открой окно ювелирного дела: сделай " .. recipe.name .. " x" .. tostring(needed or 1)
  end
  return "Открой окно ювелирного дела: проверь навык " .. tostring(plan.skill or 0) .. " и выбери следующий рецепт"
end

local function recentGameError()
  if not VP.lastGameError or not VP.lastGameErrorAt then return nil end
  local age = (GetTime and GetTime() or 0) - VP.lastGameErrorAt
  if age < 0 or age > 8 then return nil end
  local msg = VP.lastGameError
  if msg == "Инвентарь полон." or msg == "Inventory is full." or msg == _G.ERR_INV_FULL then
    return VP.Sell.FullBagsText(VP.plan, true)
  end
  local relevant = {
    ["Предмет не найден."] = true,
    ["Item not found."] = true,
    ["Нельзя сделать это сейчас."] = true,
    ["Can't do that right now."] = true,
  }
  if not relevant[msg] and not msg:find("аукцион", 1, true) and not msg:find("Auction", 1, true) then
    return nil
  end
  return "Не получилось: " .. msg
end

local function locationOpen(plan)
  if VP.Auction and VP.Auction.IsOpen() then return "auction" end
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() then return "mail" end
  if VP.Sell and VP.Sell.IsOpen and VP.Sell.IsOpen() then return "merchant" end
  if plan and plan.prof and VP.Craft.TradeSkillOpen(plan.prof) then return "jc" end
  if VP.Craft.TrainerOpen and VP.Craft.TrainerOpen() then return "trainer" end
  return nil
end

local function travelText(text)
  if type(text) ~= "string" then return false end
  return text:find("^Хватит:", 1) ~= nil
    or text:find("^Иди ", 1) ~= nil or text:find("^Закрой ", 1) ~= nil
    or text:find("иди к ", 1, true) ~= nil or text:find("иди на ", 1, true) ~= nil
end

function UI.DoneHere(d, plan, text)
  if not d or not plan then return false end
  if d.click ~= "window" then return false end
  if not locationOpen(plan) then return false end
  return travelText(text)
end

function UI.TaskView(d, plan)
  local P = VP.Planner
  local tasks = P.Tasks(plan, d)
  local view = { tasks = tasks }
  local original = baseInstruction(d, plan)
  local main = {}
  for i, t in ipairs(tasks.required) do
    if i <= 4 then main[#main + 1] = P.TaskText(t) end
  end
  local blocked = d and (d.space or d.mailFull or d.splitBlocked)
  if blocked then
    -- Keep the full-bag and splitting instructions unchanged.
    view.main = tostring(d.instruction or d.label or VP.Sell.FullBagsText(plan))
  elseif plan.state == "done" then
    view.main = "Главное: " .. tostring(original)
  elseif #main > 1 then
    view.main = "Главное (на выбор): " .. table.concat(main, " или ")
  elseif #main == 1 then
    view.main = "Главное: " .. main[1]
  else
    view.main = "Главное: " .. tostring(original or "")
  end

  -- Preserve purchase prices, confirmations and other details of the current click.
  if d and not blocked then
    if d.click == "search" or d.click == "buy" then
      if VP.Auction.IsOpen() then view.here = original end
    elseif d.click == "post" or d.click == "sellscan" then
      view.here = d.label
    elseif d.click == "sell" or d.click == "mail" then
      view.here = original
    elseif d.click == "estimate" or d.click == "wait" or d.designLocked then
      view.here = original
    elseif d.click == "craft" or d.click == "learn" or d.click == "design" then
      view.here = original
    elseif d.click == "window" and original and original:find("^Закрой окно этого тренера") then
      view.here = original
    end
    if view.here and (view.here == view.main or view.main == "Главное: " .. tostring(view.here)) then
      view.here = nil
    end
  end

  local optional = {}
  for _, t in ipairs(tasks.optional) do
    if #optional < 3 then optional[#optional + 1] = t.action end
  end
  if #optional > 0 then view.optional = "Можно заодно: " .. table.concat(optional, "; ") end

  if UI.DoneHere(d, plan, original) then
    view.done = "Хватит: здесь всё сделано"
    -- Do not say everything here is done if an optional task can still be done here.
    local here = P.OpenPlace(plan)
    for _, t in ipairs(tasks.optional) do
      if here and t.place == here then view.done = nil; break end
    end
  end
  if VP.Auction.IsOpen() and d and not blocked
      and d.click ~= "buy" and d.click ~= "search" and d.click ~= "post"
      and d.click ~= "sellscan" and d.click ~= "wait" and d.click ~= "sell" then
    for _, t in ipairs(tasks.optional) do
      if t.kind == "vendor" then view.done = "На аукционе всё"; break end
    end
  end
  return view
end

function UI.Instruction(d, plan)
  local err = recentGameError()
  if err then return err end
  local busy = UI.BusyStatus and UI.BusyStatus(d)
  if busy then return busy end
  if not plan or not d or UI.PausedInstruction() then return baseInstruction(d, plan) end
  if d.earn then
    local lines = { "Главное: " .. tostring(d.label or d.todo or "") }
    return table.concat(lines, "\n")
  end
  local view = UI.TaskView(d, plan)
  local main = view.main
  if view.done then
    if view.done == "На аукционе всё" then
      main = "На аукционе всё. Теперь: " .. main
    else
      main = view.done .. " - теперь " .. main
    end
  end
  local lines = { main }
  local original = baseInstruction(d, plan)
  if view.here and ((d.click == "search" or d.click == "buy") or d.click == "estimate"
      or d.click == "wait" or d.designLocked
      or (d.click == "window" and original and original:find("^Закрой окно этого тренера"))) then
    lines[#lines + 1] = view.here
  end
  if view.optional then lines[#lines + 1] = view.optional end
  return table.concat(lines, "\n")
end

-- Confirmation popups sit next to the launcher, never under it, so spam clicks
-- on the launcher cannot press the confirm button. The original position is restored on hide.
function UI.AnchorPopup(dialog)
  local btn = UI.button
  if not dialog or not btn or type(dialog.SetPoint) ~= "function" or type(btn.GetCenter) ~= "function" then return end
  local cx = btn:GetCenter()
  if not cx then return end
  if not dialog._vpSaved and type(dialog.GetPoint) == "function" then
    local n = 1
    if type(dialog.GetNumPoints) == "function" then n = dialog:GetNumPoints() or 1 end
    local pts = {}
    for i = 1, n do pts[i] = { dialog:GetPoint(i) } end
    dialog._vpSaved = pts
  end
  local screenW = 1920
  if UIParent and type(UIParent.GetWidth) == "function" then screenW = UIParent:GetWidth() or screenW end
  dialog:ClearAllPoints()
  if (screenW - cx) >= cx then
    dialog:SetPoint("LEFT", btn, "RIGHT", 18, 0)
  else
    dialog:SetPoint("RIGHT", btn, "LEFT", -18, 0)
  end
  if type(dialog.SetClampedToScreen) == "function" then dialog:SetClampedToScreen(true) end
end

function UI.RestorePopup(dialog)
  if not dialog or not dialog._vpSaved or type(dialog.SetPoint) ~= "function" then return end
  dialog:ClearAllPoints()
  for _, pt in ipairs(dialog._vpSaved) do
    if pt[1] then dialog:SetPoint(unpack(pt)) end
  end
  dialog._vpSaved = nil
end

function UI.ShowConfirmPopup(which, text)
  if not StaticPopup_Show then return nil end
  local dialog = StaticPopup_Show(which, text)
  local info = StaticPopupDialogs and StaticPopupDialogs[which]
  if info and not info._vpRestore then
    info._vpRestore = true
    local prev = info.OnHide
    info.OnHide = function(self, ...)
      UI.RestorePopup(self or dialog)
      if prev then return prev(self, ...) end
    end
  end
  UI.AnchorPopup(dialog)
  return dialog
end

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
      if self.remaining <= 0 or (not VP.IsActive() and not self.paused) then self:Hide() end
    end)
    UI.hint = f
  end
  local f = UI.hint
  f.text:SetText(text)
  f.remaining = 2.5
  f.paused = not VP.IsActive()
  f:Show()
end

-- A stale launcher decision must not search for or buy an item that is already covered.
local function staleSearch(d)
  if d.click ~= "search" and d.click ~= "buy" then return false end
  local old = VP.plan
  local profKey = VP.InitDB().prof or "jc"
  local fresh = VP.Planner.Build(profKey)
  if VP.Planner.BulkOn() and fresh.learned and fresh.state == "level" then
    fresh.bulk = VP.Planner.BulkPlan(fresh)
  end
  local buy = UI.NextBuy(fresh)
  local want = d.buy or UI.NextBuy(old)
  local est = not buy and UI.EstimateBuy(fresh) or nil
  if est and VP.Mail and VP.Mail.buyOverride == est.id and want and want.id == est.id then return false end
  if buy then
    if not want or buy.id == want.id then return false end
    -- Another still-needed item is allowed (designs).
    if (fresh.buyNow and fresh.buyNow[want.id] or 0) > 0 then return false end
  elseif d.designRecipe and want and want.id == d.designRecipe.design
      and (fresh.owned[want.id] or 0) == 0 then
    return false
  end
  VP.Auction.StopScan()
  VP.Refresh()
  UI.ShowHint(UI.Instruction(VP.decision, VP.plan))
  return true
end

local performAction
function UI.Perform(...)
  local d = ...
  if VP.Bags and VP.IsActive and VP.IsActive() then
    if d and (d.click == "window") and VP.Bags.CanOrganizeOnClick(d) then
      local plan = VP.plan
      local message = plan and UI.Instruction(d, plan) or "Раскладываю ювелирку"
      message = message:gsub(" | ЛКМ: разложить ювелирку в сумку с набором$", "")
      VP.Bags.OnClick(d)
      UI.ShowHint(message)
      VP.RequestUpdate()
      return
    end
    -- Give other launcher actions time to finish using the current bag slots.
    if d and d.click ~= "window" then VP.Bags.Pause(1) end
  end
  return performAction(d)
end

function UI.BusyStatus(d)
  local A = VP.Auction
  local splitting = VP.Sell and VP.Sell.SplitStatus and VP.Sell.SplitStatus()
  if splitting then
    if VP.Sell.splitting or not d or d.click == "sell" or d.click == "post" or d.click == "sellscan" or d.click == "wait" then
      return splitting
    end
  end
  if VP.Mail and VP.Mail.OpenAllRunning and VP.Mail.OpenAllRunning() then
    local done, total = VP.Mail.OpenAllProgress()
    return "Забираю почту: " .. tostring(done) .. "/" .. tostring(total)
  end
  if A and A.posting then
    if A.CheckPosting() then
      return "Выставляю " .. tostring(A.posting.stacks or 1) .. " лот(ов)"
    end
  end
  local casting = false
  if UnitCastingInfo then
    local castName = UnitCastingInfo("player")
    casting = castName ~= nil and castName ~= false
  end
  if UI.craftBusyUntil then
    local now = GetTime and GetTime() or 0
    if casting then
      return "Делаю " .. tostring(UI.craftBusyName or "предмет")
    end
    if now >= UI.craftBusyUntil then UI.craftBusyUntil = nil end
  end
  if A and A.IsOpen() then
    if A.safetyRequest then
      return "Подтверди покупку кнопкой в окне рядом с VibeProf"
    end
    local sell = A.sell
    if sell and (sell.waiting or sell.queued) then
      return "Ищу цену продажи: " .. tostring(sell.name or A.itemName or "")
    end
    -- Posting on the AH does not use the browse throttle, so allow interleaved posting.
    if not (d and d.click == "post") then
      if A.queued then
        return "Ищу " .. tostring(A.itemName or "") .. " на аукционе: жду, пока аукцион будет готов"
      end
      if A.waiting or A.resultsReady then
        return "Ищу " .. tostring(A.itemName or "") .. " на аукционе, стр. " .. tostring((A.page or 0) + 1)
      end
      if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then
        return "Покупка подтверждается"
      end
    end
  end
  return nil
end

performAction = function(d)
  local busy = UI.BusyStatus(d)
  if busy and VP.IsActive() then
    -- Repeated clicks while the addon is busy are absorbed: no cancel, no second action.
    UI.ShowHint(busy)
    return
  end
  if not VP.IsActive() then
    local paused = UI.PausedInstruction()
    if paused then UI.ShowHint(paused) end
    return
  end
  local plan = VP.plan
  if not d or not plan then UI.ShowHint(UI.Instruction(d, plan)); return end
  local prof = plan.prof
  local msg
  if staleSearch(d) then return end
  UI.ShowHint(UI.Instruction(d, plan))
  if (d.click == "search" or d.click == "buy") and VP.Auction.IsOpen() and UI.BulkShopping(plan) then
    if VP.Auction.BulkNeedsConfirm(plan) then
      UI.ShowHint("Подтверди закупку всех реагентов в окне")
      return
    end
  end
  if d.click == "sellscan" then
    local st = d.sell
    if st then VP.Auction.SellScan(prof, st.id) end
    UI.ShowHint(VP.Auction.status or "Ищу цену продажи")
    return
  end
  if d.click == "post" then
    local st = d.sell
    if st then
      local ok, msg = VP.Auction.PostOne(prof, st)
      UI.ShowHint(msg or "")
      VP.Refresh()
    end
    return
  end
  if d.click == "design" then
    local use = d.useDesign
    if use then
      local name = VP.Planner.ItemName(prof, use.id)
      if VP.Planner.KnowsRecipe(prof, use.spell) then
        UI.ShowHint("Открой окно ювелирного дела: " .. prof.recipes[use.spell].name .. " уже изучено")
      else
        local bag, slot = UI.FindDesign(use.id)
        if not bag then
          UI.ShowHint("Проверь сумки, банк и почту: найди " .. name .. " x1, чтобы выучить рецепт")
        else
          UseContainerItem(bag, slot)
          UI.ShowHint("Дождись сообщения об изучении: " .. name .. ", затем нажми ЛКМ по VibeProf")
        end
      end
    end
  elseif d.click == "search" then
    local buy = d.buy or UI.NextBuy(plan)
    if buy then
      local ok = VP.Auction.Search(prof, buy.id)
      local name = VP.Planner.ItemName(prof, buy.id)
      if ok == false then
        UI.ShowHint("Ищу " .. name .. " на аукционе: жду, пока аукцион будет готов")
      else
        UI.ShowHint("Ищу " .. name .. " на аукционе, стр. " .. tostring((VP.Auction.page or 0) + 1))
      end
    end
  elseif d.click == "buy" then
    local buy = d.buy or UI.NextBuy(plan)
    if not buy then
      UI.ShowHint("Нажми ЛКМ ещё раз на аукционе: найди нужные материалы")
    else
      local A = VP.Auction
      local name = VP.Planner.ItemName(prof, buy.id)
      if A.itemID ~= buy.id then
        VP.Refresh()
        UI.ShowHint("Предмет для покупки изменился. Нажми ЛКМ ещё раз: найди на аукционе " .. name)
        return
      end
      local ok = A.Buy(prof, buy.count)
      if ok then
        UI.ShowHint("Куплено: " .. name .. ". Письмо придёт на почту")
      elseif A.safetyRequest then
        UI.ShowHint(A.status)
      elseif A.RemainingNeed(prof, buy.id) <= 0 then
        VP.Refresh()
        UI.ShowHint(VP.Planner.ItemName(prof, buy.id) .. ": покупать больше не нужно. Проверь сумки, банк и почту")
      elseif A.confirm and A.results and A.results[1] then
        local lot = A.results[1]
        UI.ShowHint("Нажми ЛКМ ещё раз: подтверди покупку на аукционе - " .. name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout))
      elseif VP.Mail and VP.Mail.HasPending() then
        local left = VP.Mail.PendingRemaining and VP.Mail.PendingRemaining() or 0
        UI.ShowHint("Покупка подтверждается")
      elseif A.results and #A.results > 0 then
        local lot = A.results[1]
        local money = VP.Safe(GetMoney)
        if type(money) == "number" and money < lot.buyout then
          UI.ShowHint("Возьми из банка или заработай ещё " .. VP.Money(lot.buyout - money) .. ", затем купи на аукционе " .. name .. " x" .. lot.count)
        else
          UI.ShowHint("Проверь новый лот на аукционе и нажми ЛКМ: купи " .. name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout))
        end
      else
        UI.ShowHint("Нажми ЛКМ ещё раз: найди на аукционе " .. name .. " x" .. buy.count)
      end
    end
  elseif d.click == "estimate" then
    VP.Mail.buyOverride = d.buy and d.buy.id or nil
    if d.buy then
      local action = (d.designRecipe and "купи эскиз: " .. d.designRecipe.name) or ("купи " .. VP.Planner.ItemName(prof, d.buy.id))
      UI.ShowHint("Проверь почтовый ящик: " .. VP.Planner.ItemName(prof, d.buy.id) .. " x" .. d.buy.count
        .. ". Если хочешь купить снова, нажми ЛКМ ещё раз и " .. action .. " на аукционе")
    end
  elseif d.click == "craft" then
    if d.earn and d.earnRow then msg = VP.Earn.Craft(plan, d.earnRow) else msg = VP.Craft.DoCraft(plan) end
  elseif d.click == "learn" then
    msg = VP.Craft.Learn(plan)
  elseif d.click == "sell" then
    msg = VP.Sell.Sell(plan)
  elseif d.click == "mail" or (VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() and MailFrame and MailFrame.IsShown and MailFrame:IsShown()) then
    msg = VP.Mail.TakeAllAtMailbox()
  elseif d.click == "wait" then
    UI.ShowHint(UI.Instruction(d, plan))
  else
    UI.ShowHint(UI.Instruction(d, plan))
  end
  if msg then
    VP.Print(msg)
    UI.ShowHint(msg)
  end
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
  -- Before the secure click: if the profession window is already open, do not
  -- cast the profession spell again. A stale spell attribute survives until /reload
  -- if the button was not refreshed after the window opened.
  btn:SetScript("PreClick", function(self, mouseButton)
    self._preClickRan = nil
    self._wasOpenBeforeClick = nil
    if mouseButton ~= "LeftButton" then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if VP.InCombat and VP.InCombat() then return end
    self._preClickRan = true
    if VP.IsActive() then VP.Refresh() end
    local plan = VP.plan
    local prof = plan and plan.prof
    self._wasOpenBeforeClick = prof and VP.Craft.TradeSkillOpen(prof) or false
    local mailOpen = MailFrame and MailFrame.IsShown and MailFrame:IsShown()
    if mailOpen and (self.secureOpen or self.secureDesign or self:GetAttribute("type1") ~= nil) then
      self:SetAttribute("type1", nil)
      self:SetAttribute("spell1", nil)
      self:SetAttribute("item1", nil)
      self.secureOpen = false
      self.secureSpell = nil
      self.secureDesign = nil
      if VP.Debug then VP.Debug.Add("cleared secure attribute while mailbox is open") end
    end
    if self._wasOpenBeforeClick and (self.secureOpen or self:GetAttribute("type1") == "spell") then
      self:SetAttribute("type1", nil)
      self:SetAttribute("spell1", nil)
      self.secureOpen = false
      self.secureSpell = nil
      if VP.Debug then VP.Debug.Add("cleared stale open-profession attribute") end
    end
  end)

  -- PostClick keeps the secure template's own click handler intact.
  btn:SetScript("PostClick", function(self, mouseButton)
    if self.justDragged then self.justDragged = nil; return end
    local ok, err = pcall(function()
      if mouseButton == "RightButton" then
        UI.ToggleWindow()
      elseif self.secureDesign and not (MailFrame and MailFrame.IsShown and MailFrame:IsShown()) then
        local use = self.secureDesign
        local plan = VP.plan
        UI.DesignPending = { id = use.id, spell = use.spell }
        local name = plan and VP.Planner.ItemName(plan.prof, use.id) or "эскиз"
        UI.ShowHint("Дождись сообщения об изучении: " .. name .. ", затем нажми ЛКМ по VibeProf")
        VP.RequestUpdate()
        return
      elseif self.secureOpen and VP.decision and VP.decision.openJC
          and not (MailFrame and MailFrame.IsShown and MailFrame:IsShown())
          and (self._preClickRan and not self._wasOpenBeforeClick
            or (not self._preClickRan and not (VP.plan and VP.Craft.TradeSkillOpen(VP.plan.prof)))) then
        -- The secure attribute opens the profession window.
        local plan = VP.plan
        if plan and plan.part then
          local part = plan.part
          if VP.Planner.KnowsRecipe(plan.prof, part.spell) then
            UI.ShowHint("В окне ювелирного дела: нажми ЛКМ по VibeProf, чтобы сделать " .. part.recipe.name .. " x" .. part.crafts)
          else
            UI.ShowHint("В окне ювелирного дела: проверь, изучен ли рецепт " .. part.recipe.name)
          end
        else
          UI.ShowHint(UI.Instruction(VP.decision, plan))
        end
        return
      else
        if VP.IsActive() then VP.Refresh() end
        local d = VP.decision
        if VP.Debug then
          VP.Debug.Add("клик " .. tostring(mouseButton) .. ": " .. tostring(d and d.click)
            .. (d and d.openJC and " openJC" or "")
            .. " " .. tostring(d and d.label or ""))
        end
        UI.Perform(d)
        if VP.Debug then
          VP.Debug.Add("клик результат: " .. tostring(VP.decision and VP.decision.click)
            .. " " .. tostring(VP.decision and VP.decision.label or ""))
        end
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
        local cmd = o.needPercent <= 1000 and ("Поднять потолок до " .. o.needPercent .. "%: ПКМ по кнопке -> Опции") or "Цена выше максимального потолка 1000%: ПКМ по кнопке -> Опции"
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
    return "ЛКМ: продать " .. plan.sellItems .. " " .. VP.Plural(plan.sellItems, "вещь", "вещи", "вещей") .. " от прокачки\n~" .. VP.Money(plan.sellValue) .. ": " .. second
  end
  return text
end

function UI.HasAction(d)
  local c = d and d.click
  return c == "search" or c == "buy" or c == "craft" or c == "learn" or c == "sell" or c == "mail"
    or (d and d.openJC) or c == "estimate" or c == "design"
end

-- Secure attributes: left click opens Jewelcrafting only when that is the next action.
function UI.UpdateSecure(d, plan)
  local btn = UI.button
  if not btn or not btn.SetAttribute then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if VP.InCombat() then return end

  local use = d and d.click == "design" and d.useDesign and VP.IsActive() and d.useDesign
  if use then
    local bag, slot = UI.FindDesign(use.id)
    if bag then
      btn:SetAttribute("spell1", nil)
      btn:SetAttribute("type1", "item")
      btn:SetAttribute("item1", tostring(bag) .. " " .. tostring(slot))
      btn.secureOpen = false
      btn.secureSpell = nil
      btn.secureDesign = { id = use.id, spell = use.spell, bag = bag, slot = slot }
      return
    end
  end
  if btn.secureDesign or btn:GetAttribute("item1") ~= nil then
    btn:SetAttribute("item1", nil)
    btn:SetAttribute("type1", nil)
    btn.secureDesign = nil
  end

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

function UI.WaitState(d)
  if VP.Mail and VP.Mail.OpenAllRunning and VP.Mail.OpenAllRunning() then
    local done, total = VP.Mail.OpenAllProgress()
    return { left = tostring(done) .. "/" .. tostring(total), why = "забираю почту" }
  end
  local wait = VP.Auction and VP.Auction.WaitState and VP.Auction.WaitState()
  if wait then return wait end
  if d and d.designLocked then
    return { left = "...", why = "слот с эскизом заблокирован" }
  end
  return nil
end

function UI.UpdateLauncher(d, plan)
  local btn = UI.button
  if not btn then return end
  local wait = UI.WaitState(d)
  if wait then
    btn.actionAvailable = false
    btn.waiting = true
    if not btn.waitText then
      local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
      btn.waitText = fs
    end
    btn.waitText:SetText(tostring(wait.left))
    btn.waitText:Show()
    btn.icon:SetAlpha(1)
    if btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
    btn.border:SetAlpha(1)
    local pulse = 0.55 + 0.45 * math.abs(math.sin((GetTime and GetTime() or 0) * 4))
    btn.border:SetVertexColor(1, 0.55 * pulse + 0.25, 0.05)
    if not btn.waitPulse then
      btn.waitPulse = true
      btn:SetScript("OnUpdate", function(self)
        if not self.waiting then
          self.waitPulse = nil
          self:SetScript("OnUpdate", nil)
          return
        end
        local w = UI.WaitState(VP.decision)
        if not w then
          self.waiting = nil
          self.waitPulse = nil
          self:SetScript("OnUpdate", nil)
          if self.waitText then self.waitText:Hide() end
          UI.UpdateLauncher(VP.decision, VP.plan)
          return
        end
        if self.waitText then self.waitText:SetText(tostring(w.left)) end
        local pulse2 = 0.55 + 0.45 * math.abs(math.sin((GetTime and GetTime() or 0) * 4))
        self.border:SetVertexColor(1, 0.45 * pulse2 + 0.2, 0.05)
      end)
    end
    return
  end
  btn.waiting = nil
  if btn.waitPulse then
    btn.waitPulse = nil
    btn:SetScript("OnUpdate", nil)
  end
  if btn.waitText then btn.waitText:Hide() end
  local shown = UI.Instruction(d, plan)
  local done = UI.DoneHere(d, plan, baseInstruction and shown or shown)
  if done and type(shown) == "string" and shown:find("^Хватит:", 1) then
    if not btn.doneFlash then
      btn.doneFlash = (GetTime and GetTime() or 0) + 1.2
    end
  else
    btn.doneFlash = nil
  end
  if btn.doneFlash and (GetTime and GetTime() or 0) < btn.doneFlash then
    btn.icon:SetAlpha(1)
    if btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
    btn.border:SetAlpha(1)
    btn.border:SetVertexColor(0.2, 1, 0.25)
    if not btn.doneFlashTimer then
      btn.doneFlashTimer = true
      btn:SetScript("OnUpdate", function(self)
        if not self.doneFlash or (GetTime and GetTime() or 0) >= self.doneFlash then
          self.doneFlashTimer = nil
          self:SetScript("OnUpdate", nil)
          UI.UpdateLauncher(VP.decision, VP.plan)
        end
      end)
    end
    return
  end
  if btn.doneFlashTimer then
    btn.doneFlashTimer = nil
    btn:SetScript("OnUpdate", nil)
  end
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

UI.WIN_W = 720
UI.PAD = 14
UI.INNER = UI.WIN_W - UI.PAD * 2

function UI.TextWidth(text, px)
  text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local n = 0
  for _ in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
  return n * (px or 7)
end

function UI.ButtonWidth(b)
  local w = UI.TextWidth(b:GetText(), 7)
  local fs = b.GetFontString and b:GetFontString()
  if type(fs) == "table" and fs.GetStringWidth then
    local actual = fs:GetStringWidth()
    if type(actual) == "number" and actual > w then w = actual end
  end
  return math.ceil(w + 24)
end

function UI.Place(widget, parent, x, y, w, h)
  widget:ClearAllPoints()
  widget:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  if w and h then widget:SetSize(w, h)
  elseif w then widget:SetWidth(w) end
end

function UI.FlowButtons(parent, list, y)
  local x, any = 0, false
  for _, b in ipairs(list) do
    if b:IsShown() then
      local w = math.min(UI.INNER, UI.ButtonWidth(b))
      if x > 0 and x + w > UI.INNER then
        x = 0
        y = y + 28
      end
      UI.Place(b, parent, x, y, w, 22)
      x = x + w + 6
      any = true
    end
  end
  if any then return y + 22 end
  return y
end

local function wheelContent(_, delta)
  local f = UI.window
  if not f then return end
  local cur = f.scroll.GetVerticalScroll and f.scroll:GetVerticalScroll()
  if type(cur) ~= "number" then cur = f.offset or 0 end
  UI.ScrollWindow(cur - (delta or 0) * 42)
end
UI.WheelContent = wheelContent

function UI.CreateWindow()
  if UI.window then return UI.window end
  local db = VP.InitDB()
  local f = CreateFrame("Frame", "VibeProfFrame", UIParent)
  f:SetSize(UI.WIN_W, 640)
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

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  UI.Place(close, f, UI.WIN_W - 34, 6, 28, 28)
  f.close = close

  local function headerLine(font)
    local fs = f:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWidth(UI.INNER)
    return fs
  end
  f.headSkill = headerLine("GameFontNormal")
  f.headMoney = headerLine("GameFontHighlightSmall")
  f.headNow = headerLine("GameFontHighlight")
  f.headAuction = headerLine("GameFontHighlightSmall")

  local alt = CreateFrame("Button", nil, f)
  local altText = alt:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  altText:SetPoint("CENTER", alt, "CENTER", 0, 0)
  altText:SetText("|cff66ccff[другой рецепт]|r")
  alt.text = altText
  alt:SetScript("OnClick", function()
    local ok, err = pcall(function()
      local plan = VP.plan
      if VP.IsActive() and plan and plan.current and #plan.current.step.options > 1 then
        VP.Planner.CycleOption(plan.prof, plan.current.step.id)
        VP.Refresh()
      end
    end)
    if not ok then VP.RecordError("клик", err) end
  end)
  alt:Hide()
  f.alt = alt

  local scroll = CreateFrame("ScrollFrame", "VibeProfScrollFrame", f, "UIPanelScrollFrameTemplate")
  scroll:SetSize(668, 160)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", UI.PAD, -120)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(668, 160)
  scroll:SetScrollChild(child)
  scroll:EnableMouseWheel(true)
  f.scroll = scroll
  f.child = child
  f.offset = 0
  f.scrollBar = _G["VibeProfScrollFrameScrollBar"]
  scroll:SetScript("OnMouseWheel", wheelContent)
  if scroll.HookScript then
    scroll:HookScript("OnVerticalScroll", function(_, offset)
      if type(offset) == "number" then f.offset = offset end
    end)
  end

  f.blocks = {}
  f.grid = {}
  f.toggles = {}

  UI.window = f
  UI.CreateOptions(f)

  f:SetScript("OnHide", function()
    if UI.CommitCapEdit then UI.CommitCapEdit() end
    if f.detail then UI.CloseDetail() end
  end)
  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "VibeProfFrame") end
  return f
end

local function stepName(sp)
  local names = {}
  for _, p in ipairs(sp.parts) do table.insert(names, p.recipe.name) end
  return table.concat(names, " + ")
end

UI.PANEL_H = 320
local CONTENT_W = 668
local COLS = {
  { title = "Материал", x = 0,   w = 280, align = "LEFT" },
  { title = "нужно",    x = 280, w = 56,  align = "RIGHT" },
  { title = "есть",     x = 336, w = 52,  align = "RIGHT" },
  { title = "на почте", x = 388, w = 112, align = "RIGHT" },
  { title = "купить",   x = 500, w = 60,  align = "RIGHT" },
  { title = "цена/шт",  x = 560, w = 108, align = "RIGHT" },
}
UI.MATERIAL_COLS = COLS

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
  local max = math.max(0, (f.contentHeight or 0) - (f.viewHeight or 160))
  offset = math.max(0, math.min(max, tonumber(offset) or 0))
  f.offset = offset
  f.scroll:SetVerticalScroll(offset)
  if f.scrollBar then
    f.scrollBar:SetMinMaxValues(0, max)
    f.scrollBar:SetValue(offset)
  end
end

local function heightOf(fs, text)
  local h = fs.GetStringHeight and fs:GetStringHeight()
  local width = fs._w or CONTENT_W
  local lines = 0
  for line in ((text or "") .. "\n"):gmatch("(.-)\n") do
    local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local n = #utf8chars(plain)
    lines = lines + math.max(1, math.ceil(n * 6 / math.max(20, width)))
  end
  if type(h) == "number" and h > 0 then return h end
  return lines * 13
end

local function cellText(f, cells, x, y, w, align, value)
  local fs = f.grid[cells]
  if not fs then
    fs = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.grid[cells] = fs
  end
  value = VP.Clean(value or "")
  UI.Place(fs, f.child, x, y, w)
  fs._w = w
  fs:SetJustifyH(align)
  fs:SetJustifyV("TOP")
  fs:SetText(value)
  fs:Show()
  return heightOf(fs, value)
end

local function toggleButton(f, key, y, text, expanded)
  local b = f.toggles[key]
  if not b then
    b = CreateFrame("Button", nil, f.child)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", b, "LEFT", 0, 0)
    b.text:SetJustifyH("LEFT")
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", UI.WheelContent)
    b:SetScript("OnClick", function(self)
      f.open = f.open or {}
      f.open[self.stateKey] = not self.expanded
      if VP.IsActive() then VP.Refresh() end
    end)
    f.toggles[key] = b
  end
  b.stateKey = f.toggleKey or key
  b.expanded = expanded
  UI.Place(b, f.child, 0, y, CONTENT_W, 18)
  b.text:SetText(VP.Clean((expanded and "|cffffd100[-] " or "|cffffd100[+] ") .. text .. "|r"))
  b:Show()
  return 22
end

function UI.PlaceScroll(f)
  local pad = UI.PAD
  local top = f.scrollTop or 120
  local bottom = pad + (f.optionsHeight or UI.PANEL_H) + 12
  local h = tonumber((f:GetHeight())) or 640
  local view = math.max(1, h - top - bottom)
  UI.Place(f.scroll, f, pad, top, CONTENT_W, view)
  f.viewHeight = view
  if f.detail then
    -- Help and log cover the content area, keeping the same lower boundary.
    local detailTop = f.detailTop or top
    UI.Place(f.detail, f, pad, detailTop, UI.INNER, math.max(1, h - detailTop - bottom))
  end
end

local function layoutWindow(f, content, tables)
  local y = 0
  local blocks, cells = 0, 0
  for _, b in pairs(f.toggles) do b:Hide() end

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
    UI.Place(fs, f.child, 0, y, CONTENT_W)
    fs._w = CONTENT_W
    fs:SetText(text)
    fs:Show()
    y = y + heightOf(fs, text) + 10
  end

  local function tableRow(values)
    local rowH = 13
    for c, spec in ipairs(COLS) do
      cells = cells + 1
      local w = c == 1 and spec.w or (spec.w - 6)
      local x = spec.x
      -- Right-aligned numeric columns end a little before the next column.
      rowH = math.max(rowH, cellText(f, cells, x + (c == 1 and 0 or 6), y, w, spec.align, values[c]))
    end
    f.renderedRows = f.renderedRows + 1
    y = y + rowH + 3
  end

  f.renderedRows = 0
  local plain = { f.headerText or "" }
  local pos = 1
  while pos <= #content do
    local a, b, key = content:find("\1(%w+)\1", pos)
    local chunk = content:sub(pos, a and (a - 1) or #content)
    textBlock(chunk)
    plain[#plain + 1] = chunk
    if not a then break end
    local t = tables[key]
    if t then
      local expanded = true
      if t.title then
        local stateKey = t.stateKey or key
        expanded = t.defaultOpen and true or false
        if f.open and f.open[stateKey] ~= nil then expanded = f.open[stateKey] end
        f.toggleKey = stateKey
        y = y + toggleButton(f, key, y, t.title, expanded)
        f.toggleKey = nil
        plain[#plain + 1] = t.title .. "\n"
      end
      if not expanded then
        y = y + 6
        if t.closedText then
          plain[#plain + 1] = t.closedText .. "\n"
        end
      elseif t.text then
        textBlock(t.text)
        plain[#plain + 1] = t.text .. "\n"
      else
        local header = {}
        for c, spec in ipairs(COLS) do header[c] = "|cffffd100" .. spec.title .. "|r" end
        if #t.rows > 0 then
          tableRow(header)
          for _, r in ipairs(t.rows) do
            local price = r.price and (VP.Money(r.price)) or "цена ?"
            local buyColor = (r.buy or 0) > 0 and "|cffff4040" or "|cff40ff40"
            local mail = tostring(r.mail or 0)
            if (r.transit or 0) > 0 then mail = mail .. " + " .. r.transit .. " в пути" end
            tableRow({
              "|cffffffff" .. tostring(r.name) .. "|r",
              tostring(r.need), tostring(r.have), mail,
              buyColor .. tostring(r.buy) .. "|r",
              price,
            })
            plain[#plain + 1] = VP.Tooltip.RowText(r, true) .. "\n"
          end
          local sum, unknown = 0, false
          for _, r in ipairs(t.rows) do
            if r.buy > 0 then
              if r.price then sum = sum + r.price * r.buy else unknown = true end
            end
          end
          if sum > 0 or unknown then
            local foot = "Примерно: " .. VP.Money(sum) .. (unknown and " + ?" or "")
            cells = cells + 1
            local h = cellText(f, cells, 0, y, CONTENT_W, "RIGHT", "|cffaaaaaa" .. foot .. "|r")
            y = y + h + 10
            plain[#plain + 1] = foot .. "\n"
          else
            y = y + 8
          end
        else
          textBlock("|cffaaaaaaничего|r")
          plain[#plain + 1] = "  ничего\n"
        end
      end
    end
    pos = b + 1
  end
  for i = blocks + 1, #f.blocks do f.blocks[i]:Hide() end
  for i = cells + 1, #f.grid do f.grid[i]:Hide() end
  f.fullText = VP.Clean(table.concat(plain))

  local screenH = tonumber((UIParent:GetHeight())) or 700
  if screenH <= 0 then screenH = 700 end
  local maxH = math.max(420, math.min(780, screenH - 60))
  local chrome = (f.scrollTop or 120) + 12 + (f.optionsHeight or UI.PANEL_H) + UI.PAD
  local desired = math.max(y, 36) + chrome
  if f.detail and f.detail:IsShown() then desired = math.max(desired, 640) end
  local winH = math.min(maxH, math.max(420, desired))
  if winH < chrome + 36 then winH = chrome + 36 end
  f:SetSize(UI.WIN_W, winH)
  f.contentHeight = y
  f.child:SetSize(CONTENT_W, math.max(1, y))
  UI.PlaceScroll(f)
  if f.scroll.UpdateScrollChildRect then f.scroll:UpdateScrollChildRect() end
  UI.ScrollWindow(f.offset or 0)
end

local function putHeader(f, fs, text, y, width)
  text = VP.Clean(text or ""):gsub("\n+$", "")
  if text == "" then
    fs:SetText("")
    fs:Hide()
    return y
  end
  width = width or UI.INNER
  UI.Place(fs, f, UI.PAD, y, width)
  fs._w = width
  fs:SetText(text)
  fs:Show()
  local h = heightOf(fs, text)
  if fs == f.headNow then
    local lines = 0
    for line in (text .. "\n"):gmatch("(.-)\n") do
      local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      local n, row = 0, 1
      for word in plain:gmatch("%S+") do
        local w = #utf8chars(word) * 7
        if n > 0 and n + 7 + w > width then row = row + 1; n = w
        else n = n + (n > 0 and 7 or 0) + w end
      end
      lines = lines + row
    end
    h = math.max(h, lines * 14)
  end
  return y + h
end

function UI.UpdateWindow(d, plan)
  local f = UI.window
  if not f then return end
  UI.RefreshOptions()
  local prof = plan.prof

  if f.rebuy then
    local est = UI.RebuyItem(plan)
    if est and VP.Auction.IsOpen() and VP.Mail and VP.Mail.buyOverride ~= est.id and not VP.Mail.HasPending() then
      f.rebuy:Show()
    else
      f.rebuy:Hide()
    end
  end
  if f.clearTransit then
    local hasTransit = next(plan.transit or {}) ~= nil or #(VP.InitDB().mailPending or {}) > 0
    if hasTransit then f.clearTransit:Show() else f.clearTransit:Hide() end
  end
  if f.mailStop then
    if VP.Mail and VP.Mail.OpenAllRunning() then f.mailStop:Show() else f.mailStop:Hide() end
  end
  UI.LayoutOptions(f)

  -- Fixed header: skill and step, money, current action, auction.
  local skill
  if plan.learned then
    skill = prof.name .. ": |cffffffff" .. tostring(plan.skill or 0) .. "/" .. tostring(plan.maxRank or 0) .. "|r"
  else
    skill = prof.name .. ": |cffffffffне изучено|r"
  end
  f.headSkillTop = "|cffffb347VibeProf|r"
  local first = f.headSkillTop .. "    " .. skill
  if plan.current then
    local st = plan.current
    first = first .. "    Шаг " .. st.index .. " (" .. st.step.from .. "-" .. st.step.to .. "): " .. stepName(st)
    if #st.step.options > 1 then
      first = first .. "  |cffaaaaaa(вариант " .. st.optionIndex .. "/" .. #st.step.options .. (st.reason == "manual" and ", выбран" or ", авто") .. ")|r"
    end
  elseif plan.state == "done" then
    first = first .. "    прокачка завершена"
  end

  local t = VP.Spend and VP.Spend.Totals()
  local second = "Золото: " .. VP.MoneyFull(VP.Safe(GetMoney) or 0)
    .. "    Потрачено на покупки: " .. (t and VP.MoneyFull(t.purchases) or "0")
  if t then
    second = second .. "    |cffffd100Итого на прокачку: " .. VP.MoneyFull(t.net) .. "|r"
  end

  local y = UI.PAD - 2
  y = putHeader(f, f.headSkill, first, y, UI.INNER - 28) + 5
  y = putHeader(f, f.headMoney, second, y) + 10
  f.detailTop = y

  local now = "|cffffd100Сейчас:|r " .. UI.Instruction(d, plan)
  if d.designRecipe and d.designRecipe.designVendor then
    now = now .. "\n" .. d.designRecipe.designVendor
  end
  local nowWidth = UI.INNER
  if plan.current and #plan.current.step.options > 1 then
    local linkW = UI.TextWidth("[другой рецепт]", 7) + 8
    UI.Place(f.alt, f, UI.WIN_W - UI.PAD - linkW, y - 1, linkW, 16)
    f.alt:Show()
    nowWidth = UI.INNER - linkW - 8
  else
    f.alt:Hide()
  end
  y = putHeader(f, f.headNow, now, y, nowWidth) + 5

  local auction = {}
  if VP.Auction.IsOpen() then
    local ctx = UI.ContextLines(d, plan)
    for i, l in ipairs(ctx) do
      if i == 1 then
        auction[#auction + 1] = "|cffffd100" .. l .. "|r"
      else
        auction[#auction + 1] = l
      end
    end
    if d and d.click == "search" and VP.Auction.scanInfo and VP.Auction.scanInfo.over then
      auction[#auction + 1] = UI.LauncherText(d, plan)
    end
  elseif VP.Auction.status then
    auction[#auction + 1] = "|cffffd100Аукцион:|r " .. VP.Auction.status
  end
  local auctionText = ""
  if #auction > 0 then
    auctionText = auction[1]
    local rest = {}
    for i = 2, #auction do
      local line = auction[i]
      -- Zero session spending adds nothing to the header.
      if line ~= ("Потрачено на аукционе за сессию: " .. VP.Money(0)) then
        rest[#rest + 1] = line
      end
    end
    if #rest > 0 then auctionText = auctionText .. "\n" .. table.concat(rest, "   |   ") end
    y = putHeader(f, f.headAuction, auctionText, y) + 5
  else
    putHeader(f, f.headAuction, "", y)
  end
  f.scrollTop = y + 5
  f.headerText = table.concat({ first, second, now, auctionText }, "\n") .. "\n"

  local s = ""
  local milestone = UI.Milestone(plan)
  if milestone then
    s = s .. "|cff40ff40" .. milestone .. "|r\n"
  end
  if plan.state == "done" and plan.prof.milestone then
    s = s .. "|cff40ff40" .. prof.name .. " прокачано до " .. prof.target .. "|r\n"
  end

  local tables = {
    now = { rows = tableRows(plan, false) },
    total = { rows = tableRows(plan, true), title = "Материалы до " .. prof.target, defaultOpen = false, stateKey = "total" },
  }
  if VP.Planner.BulkOn() and plan.bulk and plan.bulk.plan then
    tables.total = {
      rows = tableRows(plan.bulk.plan, true),
      title = "Материалы до " .. tostring(plan.bulk.target),
      defaultOpen = true,
      stateKey = "bulk",
    }
  end
  s = s .. "\n|cffffd100Материалы для этого шага|r\n\1now\1"
  s = s .. "\n\1total\1"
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
  if VP.Spend and t then
    local m = ""
    m = m .. "Потрачено на обучение: " .. VP.MoneyFull(t.training) .. "\n"
    m = m .. "Получено от продаж: " .. VP.MoneyFull(t.sales) .. "\n"
    local profSteps = prof.steps or {}
    local any = false
    for _, st in ipairs(profSteps) do
      local e = t.steps[st.id]
      if type(e) == "table" and ((e.purchases or 0) + (e.training or 0) + (e.sales or 0)) > 0 then
        if not any then m = m .. "По шагам:\n"; any = true end
        local names = {}
        for _, o in ipairs(st.options) do
          for _, part in ipairs(o.parts) do
            local r = prof.recipes[part[1]]
            if r then names[#names + 1] = r.name end
          end
          if #st.options > 1 then break end
        end
        local net = (e.purchases or 0) + (e.training or 0) - (e.sales or 0)
        m = m .. "  " .. st.from .. "-" .. st.to .. " " .. table.concat(names, " / ") .. ": " .. VP.MoneyFull(net) .. "\n"
      end
    end
    local other = t.steps.other
    if type(other) == "table" and ((other.purchases or 0) + (other.training or 0) + (other.sales or 0)) > 0 then
      local net = (other.purchases or 0) + (other.training or 0) - (other.sales or 0)
      m = m .. "  без шага: " .. VP.MoneyFull(net) .. "\n"
    end
    tables.money = { text = m, title = "Подробности о деньгах", defaultOpen = false, stateKey = "money" }
    s = s .. "\n\n\1money\1"
  end
  if VP.Auction.spent > 0 and not VP.Auction.IsOpen() then
    s = s .. "\n|cff888888Потрачено на аукционе за сессию: " .. VP.Money(VP.Auction.spent) .. "|r"
  end
  if plan.bankCachedAt and time and time() - plan.bankCachedAt > 7 * 86400 then
    s = s .. "\n|cffffd100банк: давно не открывали|r"
  end
  if VP.lastError then
    s = s .. "\n|cffff4040Последняя ошибка:|r " .. tostring(VP.lastError)
  end
  layoutWindow(f, s, tables)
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


-- Options section inside the main window (right-click on the launcher).
local function optionsAllowed()
  return VP.IsActive() and true or false
end

-- Debug log and help are shown inside the main window.
UI.HELP_TEXT = table.concat({
  "Как пользоваться VibeProf",
  "",
  "ЛКМ по кнопке - выполнить текущее действие: найти или купить материалы на аукционе, изготовить предмет, выучиться у тренера, забрать почту или продать изделия.",
  "ПКМ по кнопке -> Опции - открыть это окно. Внизу находятся все настройки.",
  "Кнопку и окно можно перетаскивать мышью. Окно закрывается крестиком или клавишей Escape.",
  "Оранжевая рамка с отсчётом означает, что нужно подождать.",
  "",
  "Потолок цены - максимальная цена покупки в процентах от обычной цены (100-1000%, по умолчанию 200%). Обычная цена - медиана сохранённых сканов Аукционатора или цена текущего поиска, если она выше. Случайный очень дешёвый лот её не занижает. Кнопки - и + меняют его на 50, в поле можно ввести своё значение.",
  "Сбросить потраченное - обнулить только счётчик расходов на прокачку.",
  "Вернуть кнопку в угол - вернуть кнопку в правый нижний угол.",
  "Журнал отладки - показать последнюю ошибку и события аддона. Текст можно выделить и скопировать через Ctrl+C.",
  "Полный сброс - после подтверждения вернуть кнопку и окно на место и сбросить состояние аукциона и почты.",
  "Ссылка [другой рецепт] в строке Сейчас - выбрать другой вариант для текущего шага.",
}, "\n")

local function setDetailText(p, text)
  p.text = (text or ""):gsub("|", "||")
  p.updating = true
  p.edit:SetText(p.text)
  p.updating = false
end

function UI.ScrollDetail(offset)
  local f = UI.window
  local p = f and f.detail
  if not p then return end
  local h = tonumber((p.edit:GetHeight())) or 0
  local view = tonumber((p.scroll:GetHeight())) or 0
  local max = math.max(0, h - view)
  offset = math.max(0, math.min(max, tonumber(offset) or 0))
  p.offset = offset
  p.scroll:SetVerticalScroll(offset)
end

function UI.CloseDetail()
  local f = UI.window
  if not f or not f.detail then return end
  f.detail.edit:ClearFocus()
  f.detail:Hide()
  f.detail.kind = nil
  f.scroll:Show()
  if f.optDebug then f.optDebug:SetText("Журнал отладки") end
end

function UI.ShowDetail(kind)
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  f:Show()
  local p = f.detail
  if not p then
    p = CreateFrame("Frame", "VibeProfDetailPanel", f)
    UI.Place(p, f, UI.PAD, f.detailTop or 70, UI.INNER, 200)
    local level = tonumber((f:GetFrameLevel())) or 1
    p:SetFrameLevel(level + 10)
    backdrop(p, 1)
    p:EnableMouse(true)
    f.detail = p

    local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -10)
    p.title = title

    local back = makeButton(p, "Назад", 80, 22)
    back:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -6)
    back:SetScript("OnClick", function()
      if not VP.IsActive() then return end
      UI.CloseDetail()
      VP.Refresh()
    end)
    p.back = back

    local scroll = CreateFrame("ScrollFrame", nil, p)
    scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -36)
    scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -10, 10)
    scroll:EnableMouseWheel(true)
    p.scroll = scroll
    p.offset = 0

    local edit = CreateFrame("EditBox", "VibeProfDetailEdit", scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    local font = _G.ChatFontNormal or _G.GameFontHighlightSmall
    if font then edit:SetFontObject(font) else edit:SetFont("Fonts\\FRIZQT__.TTF", 12, "") end
    edit:SetTextColor(1, 1, 1)
    edit:SetWidth(UI.INNER - 20)
    edit:SetHeight(300)
    edit:EnableMouse(true)
    p.edit = edit
    scroll:SetScrollChild(edit)

    edit:SetScript("OnTextChanged", function(self)
      if p.updating then return end
      if (self:GetText() or "") ~= (p.text or "") then
        p.updating = true
        self:SetText(p.text or "")
        p.updating = false
      end
    end)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnCursorChanged", function(self, x, y, w, h)
      if p.updating or type(y) ~= "number" then return end
      local top = -y
      local bottom = top + (tonumber(h) or 12)
      local view = tonumber((scroll:GetHeight())) or 0
      local offset = p.offset or 0
      if top < offset then UI.ScrollDetail(top)
      elseif view > 0 and bottom > offset + view then UI.ScrollDetail(bottom - view) end
    end)

    local function wheel(_, delta)
      UI.ScrollDetail((p.offset or 0) - (delta or 0) * 42)
    end
    scroll:SetScript("OnMouseWheel", wheel)
    edit:SetScript("OnMouseWheel", wheel)
    p:SetScript("OnMouseWheel", wheel)
    p:EnableMouseWheel(true)
    if edit.EnableMouseWheel then edit:EnableMouseWheel(true) end
    p:SetScript("OnMouseDown", function() edit:SetFocus() end)

    local selectAll = makeButton(p, "Выделить всё", 110, 22)
    selectAll:SetPoint("RIGHT", back, "LEFT", -6, 0)
    selectAll:SetScript("OnClick", function()
      if not VP.IsActive() then return end
      UI.ScrollDetail(0)
      edit:SetFocus()
      edit:HighlightText()
    end)
    p.selectAll = selectAll

    local refresh = makeButton(p, "Обновить", 90, 22)
    refresh:SetPoint("RIGHT", selectAll, "LEFT", -6, 0)
    refresh:SetScript("OnClick", function()
      if VP.IsActive() then UI.ShowDetail(p.kind or "debug") end
    end)
    p.refresh = refresh

  end

  p.kind = kind
  f.scroll:Hide()
  p:Show()
  if kind == "help" then
    p.title:SetText("|cffffd100Справка|r")
    setDetailText(p, UI.HELP_TEXT)
    p.refresh:Hide()
  else
    p.title:SetText("|cffffd100Журнал отладки|r")
    setDetailText(p, VP.Debug and VP.Debug.Report() or "")
    p.refresh:Show()
  end
  local screenH = tonumber((UIParent:GetHeight())) or 700
  local maxH = math.max(420, math.min(780, screenH - 60))
  local want = math.min(maxH, 640)
  if (tonumber((f:GetHeight())) or 0) < want then f:SetHeight(want) end
  UI.PlaceScroll(f)
  p.edit:ClearFocus()
  UI.ScrollDetail(0)
end

local function setCapEdit(edit, value)
  edit.syncing = true
  edit:SetText(value)
  edit.syncing = false
end

local function parseCap(value)
  value = tostring(value or ""):match("^%s*(.-)%s*$")
  if not value:match("^%d+$") then return nil end
  local n = tonumber(value)
  if not n then return nil end
  return math.max(100, math.min(1000, math.floor(n)))
end

local function cancelCapTimer(f)
  if not f then return end
  f.capPending = nil
  if f.capTimer then f.capTimer:SetScript("OnUpdate", nil) end
end

local function saveCap(n)
  if not optionsAllowed() then return end
  if VP.InitDB().capPercent ~= n then
    VP.SetCap(n)
  end
end

function UI.RefreshOptions()
  local f = UI.window
  if not f or not f.optCap then return end
  UI.RefreshSections()
  local db = VP.InitDB()
  f.optCap:SetText("Потолок цены: " .. tostring(db.capPercent or 200) .. "% от обычной цены")
  if f.optEdit and f.optEdit:HasFocus() ~= true and not f.capPending then
    setCapEdit(f.optEdit, tostring(db.capPercent or 200))
  end
  if f.optRaise then
    local A = VP.Auction
    local over = A and A.IsOpen() and A.scanInfo and A.scanInfo.over
    if over and A.itemID and not (A.results and #A.results > 0) and over.needPercent <= 1000
        and over.needPercent > (db.capPercent or 200) then
      f.optRaise.value = over.needPercent
      f.optRaise:SetText("Поднять потолок до " .. tostring(over.needPercent) .. "%")
      f.optRaise:Show()
    else
      f.optRaise.value = nil
      f.optRaise:Hide()
    end
  end
end

function UI.ApplyCapFromOptions(value)
  if not optionsAllowed() then return end
  local f = UI.window
  cancelCapTimer(f)
  local n = tonumber(value)
  if not n or n ~= n then UI.RefreshOptions(); return end
  n = math.max(100, math.min(1000, math.floor(n)))
  saveCap(n)
  if f and f.optEdit then
    f.restoringCap = true
    setCapEdit(f.optEdit, tostring(n))
    f.optEdit:ClearFocus()
    f.restoringCap = false
    setCapEdit(f.optEdit, tostring(n))
  end
  UI.RefreshOptions()
end

-- Save the typed cap without taking focus away (used by the delayed text change).
function UI.SaveCapText(value, normalize)
  local f = UI.window
  if not f or not f.optEdit then return end
  cancelCapTimer(f)
  if not optionsAllowed() then return end
  local n = parseCap(value)
  if n then
    saveCap(n)
    if normalize then setCapEdit(f.optEdit, tostring(n)) end
  elseif normalize then
    setCapEdit(f.optEdit, tostring(VP.InitDB().capPercent or 200))
  end
  UI.RefreshOptions()
end

function UI.CommitCapEdit()
  local f = UI.window
  if not f or not f.optEdit or f.restoringCap then return end
  if f.capDirty or f.capPending then
    f.capDirty = nil
    UI.SaveCapText(f.optEdit:GetText(), true)
  end
end

local function tip(widget, title, text)
  widget:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(title, 1, 0.82, 0)
    if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

local function sectionTitle(parent, text)
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetTexture(1, 0.7, 0.28, 0.35)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetJustifyH("LEFT")
  fs:SetText("|cffffb347" .. text .. "|r")
  fs.line = line
  return fs
end

local function label(parent, text, x, y, width)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  if width then fs:SetWidth(width) end
  fs:SetText(text)
  return fs
end

function UI.CreateOptions(f)
  if f.options then return end
  local box = CreateFrame("Frame", nil, f)
  box:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", UI.PAD, UI.PAD)
  box:SetSize(UI.INNER, UI.PANEL_H)
  f.options = box
  f.sections = {}

  local BH = 22

  -- Режим работы: прокачка / зарабатывание (вверху окна опций)
  local workMode = makeButton(box, "Режим: прокачка", 220, BH)
  workMode:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  workMode:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.workMode = db.workMode == "earn" and "level" or "earn"
    if db.workMode == "earn" then VP.Earn.Stats() end
    VP.Refresh()
  end)
  f.workMode = workMode
  tip(workMode, "Режим", "Прокачка: помощник ведёт по маршруту прокачки. Зарабатывание: купить камни на аукционе, огранить, выставить огранённые камни и материалы наложения чар.")
  local earnMinus = makeButton(box, "-", 24, BH)
  local earnPlus = makeButton(box, "+", 24, BH)
  local earnLimitLabel = label(box, "", 0, 0, 230)
  f.earnMinus, f.earnPlus, f.earnLimitLabel = earnMinus, earnPlus, earnLimitLabel
  earnMinus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.earnLimit = math.max(1, VP.Earn.Limit() - 1)
    VP.Refresh()
  end)
  earnPlus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.earnLimit = math.min(20, VP.Earn.Limit() + 1)
    VP.Refresh()
  end)
  tip(earnPlus, "Лимит на огранку", "Сколько камней одной огранки делать и держать на аукционе. По умолчанию 3.")
  tip(earnMinus, "Лимит на огранку", "Сколько камней одной огранки делать и держать на аукционе. По умолчанию 3.")

  -- Режим
  f.sections[1] = { title = sectionTitle(box, "Режим"), widgets = {} }
  local targetLabel = label(box, "Цель закупки, уровень:", 4, -24, 164)
  f.bulkLabel = targetLabel
  local tminus = makeButton(box, "-", 24, BH)
  tminus:SetPoint("TOPLEFT", box, "TOPLEFT", 158, -20)
  local tedit = CreateFrame("EditBox", "VibeProfBulkEdit", box, "InputBoxTemplate")
  tedit:SetSize(46, 20)
  tedit:SetPoint("LEFT", tminus, "RIGHT", 8, 0)
  tedit:SetAutoFocus(false)
  tedit:SetNumeric(true)
  tedit:SetMaxLetters(3)
  local tplus = makeButton(box, "+", 24, BH)
  tplus:SetPoint("LEFT", tedit, "RIGHT", 8, 0)
  f.bulkMinus = tminus
  f.bulkPlus = tplus
  local mode = makeButton(box, "Режим: по шагам", 230, BH)
  mode:SetPoint("TOPLEFT", box, "TOPLEFT", 300, -20)
  f.bulkEdit = tedit
  f.bulkMode = mode
  tip(tminus, "Цель закупки", "Уменьшить уровень, до которого закупать реагенты.")
  tip(tplus, "Цель закупки", "Увеличить уровень, до которого закупать реагенты.")
  tip(tedit, "Цель закупки", "Уровень от текущего + 1 до 450. По умолчанию следующая веха.")
  tip(mode, "Режим", "Переключить закупку всех реагентов до выбранного уровня или покупку по шагам.")

  local function setTarget(v)
    if not optionsAllowed() then return end
    local plan = VP.plan
    if not plan then return end
    local db = VP.InitDB()
    db.bulk = db.bulk or {}
    local n = tonumber(v)
    if not n then UI.RefreshOptions(); return end
    db.bulk.target = math.floor(n)
    db.bulk.auth = nil
    tedit:ClearFocus()
    VP.Refresh()
  end
  tminus:SetScript("OnClick", function()
    local plan = VP.plan
    setTarget(VP.Planner.BulkTarget(plan.prof, plan.skill) - 5)
  end)
  tplus:SetScript("OnClick", function()
    local plan = VP.plan
    setTarget(VP.Planner.BulkTarget(plan.prof, plan.skill) + 5)
  end)
  tedit:SetScript("OnEnterPressed", function(self) setTarget(self:GetText()) end)
  tedit:SetScript("OnEscapePressed", function(self) self:ClearFocus(); UI.RefreshOptions() end)
  mode:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.bulk = db.bulk or {}
    db.bulk.on = not db.bulk.on
    db.bulk.auth = nil
    VP.Refresh()
  end)
  local modeInfo = label(box, "", 4, -46, 620)
  f.bulkInfo = modeInfo

  -- Покупки
  f.sections[2] = { title = sectionTitle(box, "Покупки"), widgets = {} }
  f.optCap = label(box, "", 4, -90, 250)
  local minus = makeButton(box, "-", 24, BH)
  minus:SetPoint("TOPLEFT", box, "TOPLEFT", 262, -86)
  minus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    UI.CommitCapEdit()
    UI.ApplyCapFromOptions((VP.InitDB().capPercent or 200) - 50)
  end)
  local edit = CreateFrame("EditBox", "VibeProfCapEdit", box, "InputBoxTemplate")
  edit:SetSize(46, 20)
  edit:SetPoint("LEFT", minus, "RIGHT", 8, 0)
  edit:SetAutoFocus(false)
  edit:SetNumeric(true)
  edit:SetMaxLetters(4)
  local timer = CreateFrame("Frame", nil, box)
  f.capTimer = timer
  edit:SetScript("OnTextChanged", function(self)
    if self.syncing then return end
    f.capDirty = true
    cancelCapTimer(f)
    local value = self:GetText()
    if parseCap(value) then
      f.capPending = value
      local elapsed = 0
      timer:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + (dt or 0)
        if elapsed >= 0.5 then
          local pending = f.capPending
          cancelCapTimer(f)
          if pending then UI.SaveCapText(pending, false) end
        end
      end)
    end
  end)
  edit:SetScript("OnEnterPressed", function(self)
    f.capDirty = nil
    cancelCapTimer(f)
    local n = parseCap(self:GetText())
    if n then
      UI.ApplyCapFromOptions(n)
    else
      f.restoringCap = true
      setCapEdit(self, tostring(VP.InitDB().capPercent or 200))
      self:ClearFocus()
      f.restoringCap = false
      UI.RefreshOptions()
    end
  end)
  edit:SetScript("OnEditFocusLost", function(self)
    self:HighlightText(0, 0)
    UI.CommitCapEdit()
  end)
  edit:SetScript("OnEscapePressed", function(self)
    cancelCapTimer(f)
    f.capDirty = nil
    f.restoringCap = true
    setCapEdit(self, tostring(VP.InitDB().capPercent or 200))
    self:ClearFocus()
    f.restoringCap = false
    UI.RefreshOptions()
  end)
  f.optEdit = edit
  f.capMinus = minus
  local plus = makeButton(box, "+", 24, BH)
  plus:SetPoint("LEFT", edit, "RIGHT", 8, 0)
  plus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    UI.CommitCapEdit()
    UI.ApplyCapFromOptions((VP.InitDB().capPercent or 200) + 50)
  end)
  f.capPlus = plus
  local raise = makeButton(box, "Поднять потолок", 170, BH)
  raise:SetPoint("TOPLEFT", box, "TOPLEFT", 462, -86)
  raise:SetScript("OnClick", function(self)
    if not optionsAllowed() or not self.value then return end
    UI.ApplyCapFromOptions(self.value)
  end)
  raise:Hide()
  f.optRaise = raise
  tip(minus, "Потолок цены", "Уменьшить потолок на 50%.")
  tip(plus, "Потолок цены", "Увеличить потолок на 50%.")
  tip(edit, "Потолок цены", "Максимальная цена покупки в процентах от обычной цены, от 100 до 1000. Сохраняется автоматически.")
  tip(raise, "Поднять потолок", "Поднять потолок до цены самого дешёвого найденного лота.")

  f.capInfo = label(box, "Потолок цены - единственный предел: лоты дороже потолка не покупаются.", 4, -112, 620)
  local rebuy = makeButton(box, "Письма нет: купить снова", 210, BH)
  rebuy:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -130)
  rebuy:SetScript("OnClick", function()
    if not VP.IsActive() then return end
    local plan = VP.plan
    local est = plan and UI.RebuyItem(plan)
    if est and VP.Auction.IsOpen() then UI.ConfirmMissingMail(plan, est) end
  end)
  rebuy:Hide()
  f.rebuy = rebuy
  tip(rebuy, "Письма нет", "Если купленное письмо так и не пришло, перестать учитывать его. Сначала проверь почту.")
  local clearTransit = makeButton(box, "Очистить почту в пути", 190, BH)
  clearTransit:SetPoint("TOPLEFT", box, "TOPLEFT", 222, -130)
  clearTransit:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if VP.Mail and VP.Mail.ClearTransit then VP.Mail.ClearTransit() end
    VP.Refresh()
  end)
  clearTransit:Hide()
  f.clearTransit = clearTransit
  tip(clearTransit, "Очистить почту в пути", "Убрать все записи о покупках в пути, если письма не пришли или уже забраны.")
  local reauth = makeButton(box, "Разрешить закупку заново", 210, BH)
  reauth:SetPoint("TOPLEFT", box, "TOPLEFT", 222, -130)
  reauth:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local b = VP.Auction.BulkState()
    b.auth = nil
    VP.Refresh()
  end)
  f.bulkReauth = reauth
  tip(reauth, "Закупка", "Сбросить разрешение на закупку, чтобы снова увидеть сумму и список.")

  -- Продажа
  f.sections[3] = { title = sectionTitle(box, "Продажа"), widgets = {} }
  local sellToggle = makeButton(box, "Продавать излишки на аукционе: вкл", 280, BH)
  sellToggle:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -176)
  sellToggle:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.sellAH = not VP.Sell.AHEnabled()
    VP.Refresh()
  end)
  f.sellToggle = sellToggle
  tip(sellToggle, "Продажа излишков", "Если включено, изделия и лишние материалы выгоднее продать на аукционе. Иначе всё идёт торговцу.")
  local priceMode = makeButton(box, "Цена продажи: быстро продать", 280, BH)
  priceMode:SetPoint("LEFT", sellToggle, "RIGHT", 6, 0)
  priceMode:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.sellPriceMode = VP.Auction.SellPriceMode() == "fast" and "high" or "fast"
    VP.Refresh()
  end)
  f.sellPriceMode = priceMode
  tip(priceMode, "Цена продажи", "Быстро продать: ниже минимальной цены и не выше рынка Аукционатора; если дешёвые лоты сильно дороже рынка, чуть ниже рынка. Дороже: на 1 медяк ниже минимальной цены, как раньше.")
  local sellPreview = label(box, "", 4, -202, 624)
  f.sellPreview = sellPreview
  f.sellCells = {}

  -- Сумки
  f.sections[4] = { title = sectionTitle(box, "Сумки"), widgets = {} }
  local bagToggle = makeButton(box, "Складывать ювелирку в сумку с набором ювелира: вкл", 440, BH)
  bagToggle:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -262)
  bagToggle:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if VP.Bags then VP.Bags.SetEnabled(not VP.Bags.Enabled()) end
    VP.Refresh()
  end)
  f.bagToggle = bagToggle
  tip(bagToggle, "Сумки", "Автоматически перекладывать материалы, изделия и эскизы ювелирного дела в сумку, где лежит Набор ювелира.")
  local bagNow = makeButton(box, "Разложить сейчас", 180, BH)
  bagNow:SetPoint("LEFT", bagToggle, "RIGHT", 6, 0)
  bagNow:SetScript("OnClick", function()
    if not VP.Bags then return end
    local started = VP.Bags.Start(true)
    if started then
      local moves, info = VP.Bags.Plan()
      if #moves > 0 then
        UI.ShowHint("Раскладываю ювелирку в сумку с набором ювелира")
      elseif info and info.reason == "no kit" then
        UI.ShowHint("В сумках нет предмета Набор ювелира")
      elseif not (info and info.full) then
        UI.ShowHint("Нечего перекладывать: вся ювелирка уже в нужной сумке")
      end
    end
    VP.Refresh()
  end)
  f.bagNow = bagNow
  tip(bagNow, "Разложить сейчас", "Переложить ювелирку в сумку с набором ювелира, даже если автоматическое перекладывание выключено.")

  -- Сервис
  f.sections[5] = { title = sectionTitle(box, "Сервис"), widgets = {} }
  local corner = makeButton(box, "Вернуть кнопку в угол", 170, BH)
  corner:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -312)
  corner:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.ReturnButton()
  end)
  tip(corner, "Кнопка", "Вернуть кнопку VibeProf в правый нижний угол.")
  local dbg = makeButton(box, "Журнал отладки", 130, BH)
  dbg:SetPoint("LEFT", corner, "RIGHT", 6, 0)
  dbg:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if f.detail and f.detail:IsShown() and f.detail.kind == "debug" then
      UI.CloseDetail(); VP.Refresh()
    else
      UI.ShowDetail("debug")
    end
  end)
  f.optDebug = dbg
  tip(dbg, "Журнал отладки", "Показать последние события и ошибки. Текст можно выделить и скопировать.")
  local help = makeButton(box, "Справка", 80, BH)
  help:SetPoint("LEFT", dbg, "RIGHT", 6, 0)
  help:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if f.detail and f.detail:IsShown() and f.detail.kind == "help" then
      UI.CloseDetail(); VP.Refresh()
    else
      UI.ShowDetail("help")
    end
  end)
  f.optHelp = help
  tip(help, "Справка", "Как пользоваться аддоном.")
  local spent = makeButton(box, "Сбросить потраченное", 160, BH)
  spent:SetPoint("LEFT", help, "RIGHT", 6, 0)
  spent:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.ResetSpent()
  end)
  tip(spent, "Расходы", "Обнулить только счётчик расходов на прокачку.")
  local reset = makeButton(box, "Полный сброс", 110, BH)
  reset:SetPoint("LEFT", spent, "RIGHT", 6, 0)
  reset:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if StaticPopup_Show then VP.UI.ShowConfirmPopup("VIBEPROF_FULL_RESET") else VP.FullReset() end
  end)
  tip(reset, "Полный сброс", "После подтверждения вернуть кнопку и окно на место и сбросить состояние аукциона и почты.")

  tip(f.alt, "Другой рецепт", "Выбрать другой вариант рецепта для текущего шага.")
  local mailStop = makeButton(box, "Стоп", 100, BH)
  mailStop:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
  mailStop:SetScript("OnClick", function()
    local M = VP.Mail
    if M and M.OpenAllRunning() then
      local done, total = M.OpenAllProgress()
      M.StopOpenAll("cancel", "Забирание почты остановлено: " .. tostring(done) .. "/" .. tostring(total)
        .. ". Нажми ЛКМ у почтового ящика, чтобы продолжить забирать письма.")
    end
    mailStop:Hide()
    if VP.IsActive() then VP.Refresh() end
  end)
  mailStop:Hide()
  f.mailStop = mailStop
  tip(mailStop, "Стоп", "Остановить сбор почты. Закрытие почтового ящика тоже останавливает сбор.")
  f.serviceButtons = { corner, dbg, help, spent, reset }


  if StaticPopupDialogs and not StaticPopupDialogs["VIBEPROF_FULL_RESET"] then
    StaticPopupDialogs["VIBEPROF_FULL_RESET"] = {
      text = "Полный сброс VibeProf: вернуть кнопку и окно на место и сбросить состояние аукциона и почты?",
      button1 = "Да",
      button2 = "Нет",
      OnAccept = function()
        if VP.IsActive() then VP.FullReset() end
      end,
      timeout = 0,
      whileDead = 1,
      hideOnEscape = 1,
    }
  end
  UI.RefreshOptions()
  UI.LayoutOptions(f)
end

UI.SELL_COLS = {
  { title = "Предмет",  x = 0,   w = 280, align = "LEFT" },
  { title = "кол-во",   x = 280, w = 64,  align = "RIGHT" },
  { title = "торговец", x = 344, w = 112, align = "RIGHT" },
  { title = "аукцион",  x = 456, w = 112, align = "RIGHT" },
  { title = "куда",     x = 568, w = 124, align = "RIGHT" },
}

function UI.LayoutOptions(f)
  if not f or not f.serviceButtons then return end
  local box = f.options
  local bulk = VP.Planner.BulkOn()
  local y = 0

  local function show(w, on)
    if on then w:Show() else w:Hide() end
  end

  local function section(i)
    if i > 1 then y = y + 12 end
    local sec = f.sections[i]
    sec.top = y
    UI.Place(sec.title.line, box, 0, y, UI.INNER, 1)
    y = y + 6
    UI.Place(sec.title, box, 0, y, 180)
    y = y + 20
  end

  local function finish(i)
    f.sections[i].bottom = y
  end

  -- Режим
  section(1)
  -- Режим работы
  if f.workMode then
    local ww = math.max(UI.ButtonWidth(f.workMode), 220)
    UI.Place(f.workMode, box, 0, y, ww, 22)
    local earn = VP.Earn and VP.Earn.On()
    show(f.earnLimitLabel, earn)
    show(f.earnMinus, earn)
    show(f.earnPlus, earn)
    if earn then
      local x = ww + 12
      UI.Place(f.earnLimitLabel, box, x, y + 5, 200)
      x = x + 200 + 4
      UI.Place(f.earnMinus, box, x, y, 24, 22)
      UI.Place(f.earnPlus, box, x + 28, y, 24, 22)
    end
    y = y + 22 + 8
  end

  local modeW = UI.ButtonWidth(f.bulkMode)
  UI.Place(f.bulkMode, box, 0, y, modeW, 22)
  show(f.bulkLabel, bulk)
  show(f.bulkMinus, bulk)
  show(f.bulkEdit, bulk)
  show(f.bulkPlus, bulk)
  if bulk then
    local x = modeW + 20
    local lw = UI.TextWidth(f.bulkLabel:GetText(), 7) + 8
    UI.Place(f.bulkLabel, box, x, y + 5, lw)
    x = x + lw + 6
    UI.Place(f.bulkMinus, box, x, y, 24, 22)
    x = x + 24 + 10
    UI.Place(f.bulkEdit, box, x, y + 1, 46, 20)
    x = x + 46 + 10
    UI.Place(f.bulkPlus, box, x, y, 24, 22)
  end
  if f.mailStop:IsShown() then
    local sw = UI.ButtonWidth(f.mailStop)
    if not bulk then
      UI.Place(f.mailStop, box, UI.INNER - sw, y, sw, 22)
    else
      y = y + 28
      UI.Place(f.mailStop, box, 0, y, sw, 22)
    end
  end
  y = y + 22
  if bulk and tostring(f.bulkInfo:GetText() or "") ~= "" then
    y = y + 5
    UI.Place(f.bulkInfo, box, 0, y, UI.INNER)
    f.bulkInfo:Show()
    y = y + 14
  else
    f.bulkInfo:Hide()
  end
  finish(1)

  -- Покупки
  section(2)
  local capW = math.max(UI.TextWidth(f.optCap:GetText(), 7) + 12, 230)
  UI.Place(f.optCap, box, 0, y + 5, capW)
  local x = capW + 8
  UI.Place(f.capMinus, box, x, y, 24, 22)
  x = x + 24 + 10
  UI.Place(f.optEdit, box, x, y + 1, 52, 20)
  x = x + 52 + 10
  UI.Place(f.capPlus, box, x, y, 24, 22)
  x = x + 24 + 12
  if f.optRaise:IsShown() then
    local rw = UI.ButtonWidth(f.optRaise)
    if x + rw > UI.INNER then
      y = y + 28
      x = 0
    end
    UI.Place(f.optRaise, box, x, y, rw, 22)
  end
  y = y + 22 + 5
  UI.Place(f.capInfo, box, 0, y, UI.INNER)
  y = y + 14
  if f.rebuy:IsShown() or (f.clearTransit and f.clearTransit:IsShown()) or f.bulkReauth:IsShown() then
    y = y + 6
    y = UI.FlowButtons(box, { f.rebuy, f.clearTransit, f.bulkReauth }, y)
  end
  finish(2)

  -- Продажа
  section(3)
  y = UI.FlowButtons(box, { f.sellToggle, f.sellPriceMode }, y)
  local rows = f.sellRows or {}
  local used = 0
  if #rows == 0 then
    y = y + 5
    UI.Place(f.sellPreview, box, 0, y, UI.INNER)
    f.sellPreview:SetText("|cffaaaaaaНечего продавать|r")
    f.sellPreview:Show()
    y = y + 14
  else
    f.sellPreview:Hide()
    y = y + 5
    local function row(values)
      for c, spec in ipairs(UI.SELL_COLS) do
        used = used + 1
        local fs = f.sellCells[used]
        if not fs then
          fs = label(box, "", 0, 0, spec.w)
          if fs.SetWordWrap then fs:SetWordWrap(false) end
          f.sellCells[used] = fs
        end
        UI.Place(fs, box, spec.x + (c == 1 and 0 or 8), y, spec.w - (c == 1 and 0 or 8))
        fs:SetJustifyH(spec.align)
        fs:SetText(VP.Clean(values[c] or ""))
        fs:Show()
      end
      y = y + 15
    end
    local head = {}
    for c, spec in ipairs(UI.SELL_COLS) do head[c] = "|cffffd100" .. spec.title .. "|r" end
    row(head)
    local limit = #rows > 3 and 2 or #rows
    for i = 1, limit do row(rows[i]) end
    if #rows > limit then
      row({ "|cffaaaaaa... и ещё " .. tostring(#rows - limit) .. "|r", "", "", "", "" })
    end
  end
  for i = used + 1, #f.sellCells do f.sellCells[i]:Hide() end
  finish(3)

  -- Сумки
  section(4)
  y = UI.FlowButtons(box, { f.bagToggle, f.bagNow }, y)
  finish(4)

  -- Сервис
  section(5)
  y = UI.FlowButtons(box, f.serviceButtons, y)
  finish(5)

  f.optionsHeight = y
  box:ClearAllPoints()
  box:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", UI.PAD, UI.PAD)
  box:SetSize(UI.INNER, y)
end

function UI.PlaceButtonDefault()
  if UI.button then applyPos(UI.button, nil, DEFAULT_BUTTON) end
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

function UI.RefreshSections()
  local f = UI.window
  if not f or not f.bulkMode then return end
  local plan = VP.plan
  local db = VP.InitDB()
  if plan and plan.prof then
    local prof = plan.prof
    local target = VP.Planner.BulkTarget(prof, plan.skill or 0)
    if f.bulkEdit and f.bulkEdit:HasFocus() ~= true then f.bulkEdit:SetText(tostring(target)) end
    local on = VP.Planner.BulkOn()
    f.bulkMode:SetText(on and ("Режим: закупить всё до " .. target) or "Режим: по шагам")
    if f.bulkInfo then
      if on then
        local b = plan.bulk
        local left, kinds = 0, 0
        if b then
          for _, n in pairs(b.buy) do if n > 0 then left = left + n; kinds = kinds + 1 end end
        end
        local auth = VP.Auction.BulkAuthorized(plan) and "закупка разрешена" or "закупка ещё не подтверждена"
        f.bulkInfo:SetText("Закупить всё до " .. target .. ": осталось купить " .. left .. " шт., видов " .. kinds .. ". " .. auth .. ".")
      else
        f.bulkInfo:SetText("Покупка по шагам: на аукционе покупаются материалы только текущего шага.")
      end
    end
  end
  if f.workMode then
    f.workMode:SetText("Режим: " .. ((VP.Earn and VP.Earn.On()) and "зарабатывание" or "прокачка"))
  end
  if f.earnLimitLabel and VP.Earn then
    f.earnLimitLabel:SetText("Лимит на одну огранку: " .. VP.Earn.Limit())
  end
  if f.sellToggle then
    f.sellToggle:SetText("Продавать излишки на аукционе: " .. (VP.Sell.AHEnabled() and "вкл" or "выкл"))
  end
  if f.sellPriceMode then
    f.sellPriceMode:SetText("Цена продажи: " .. (VP.Auction.SellPriceMode() == "high" and "дороже" or "быстро продать"))
  end
  if f.sellPreview and plan then
    local ah, vendor = VP.Sell.Surplus(plan)
    local rows, present = {}, {}
    local function addRows(list, dest)
      local seen = {}
      for _, st in ipairs(list) do
        if not seen[st.id] and st.where ~= "keep" then
          seen[st.id] = true
          present[st.id] = true
          local n = 0
          for _, o in ipairs(list) do if o.id == st.id and o.where ~= "keep" then n = n + (o.sell or o.count or 0) end end
          local ahPrice = st.market or st.ref
          rows[#rows + 1] = {
            st.name, tostring(n),
            VP.Money((st.vendor or 0)),
            ahPrice and VP.Money(ahPrice) or "?",
            dest,
          }
        end
      end
    end
    addRows(ah, "аукцион")
    addRows(vendor, "торговец")
    for _, e in ipairs(plan.sellList or {}) do
      if not present[e.id] then
        present[e.id] = true
        rows[#rows + 1] = { e.name, tostring(e.count), VP.Money(e.price or 0), "?", "торговец" }
      end
    end
    f.sellRows = rows
  end
  if f.bagToggle and VP.Bags then
    f.bagToggle:SetText("Складывать ювелирку в сумку с набором ювелира: " .. (VP.Bags.Enabled() and "вкл" or "выкл"))
  end
  if f.bulkReauth then
    if VP.Planner.BulkOn() then f.bulkReauth:Show() else f.bulkReauth:Hide() end
  end
  if UI.LayoutOptions then UI.LayoutOptions(f) end
end
