-- VibeProf - Craft
-- Trade skill and trainer helpers. Crafting and learning happen only from a click handler.

local VP = _G.VibeProf
local C = {}
VP.Craft = C

local function truthy(v) return v ~= nil and v ~= false and v ~= 0 end

function C.TradeSkillOpen(prof)
  if not TradeSkillFrame or not TradeSkillFrame:IsShown() then return false end
  if truthy(VP.Safe(IsTradeSkillLinked)) then return false end
  local line = VP.Safe(GetTradeSkillLine)
  if line and prof and not prof.skillNames[line] then return false end
  return true
end

function C.TrainerOpen()
  return ClassTrainerFrame and ClassTrainerFrame.IsShown and ClassTrainerFrame:IsShown() and true or false
end

-- Find recipe index in the open trade skill window. Returns index, colour, numAvailable
local function findVisible(spell)
  local d = VP.InitDB()
  local prof = VP.professions[d.prof] or VP.professions.jc
  local n = VP.Safe(GetNumTradeSkills) or 0
  for i = 1, n do
    local name, skillType, numAvailable = VP.Safe(GetTradeSkillInfo, i)
    if skillType ~= "header" and skillType ~= "subheader" then
      local link = VP.Safe(GetTradeSkillRecipeLink, i)
      local s = type(link) == "string" and (tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)"))))
      if not s and VP.Recipes and prof and name then
        s = VP.Recipes.TradeSpell(prof, i)
      end
      if s == spell then return i, skillType, tonumber(numAvailable) or 0 end
    end
  end
  return nil
end
C.FindVisible = findVisible

function C.FindRecipe(spell)
  return findVisible(spell)
end

-- How many crafts are still wanted for this recipe in the current plan.
function C.NeededFor(plan, spell)
  if not plan then return 0 end
  if plan.extraCrafts then
    local prof = plan.prof
    for id, n in pairs(plan.extraCrafts) do
      if prof.crafted[id] == spell and n > 0 then return n end
    end
  end
  if plan.current then
    for _, part in ipairs(plan.current.parts) do
      if part.spell == spell then return part.crafts end
    end
  end
  return 0
end

-- The recipe the plan wants to craft now: missing intermediate first, else current part.
function C.TargetRecipe(plan)
  if not plan or not plan.current then return nil end
  local prof = plan.prof
  if plan.extraCrafts then
    for id, n in pairs(plan.extraCrafts) do
      if n > 0 then
        -- Only if its raw reagents are available.
        local spell = prof.crafted[id]
        local r = prof.recipes[spell]
        local ok = true
        for _, rg in ipairs(r.reagents) do
          if (plan.owned[rg[1]] or 0) < rg[2] then ok = false end
        end
        if ok then return spell, n, id end
      end
    end
  end
  if plan.part then return plan.part.spell, plan.part.crafts end
  return nil
end

-- Craft (click handler only). Returns message.
function C.DoCraft(plan)
  local prof = plan.prof
  if not C.TradeSkillOpen(prof) then return "Открой окно ювелирного дела: выбери рецепт и нажми ЛКМ, чтобы начать изготовление." end
  local spell, needed = C.TargetRecipe(plan)
  if not spell then return "Открой окно ювелирного дела: проверь текущий навык и выбери следующий рецепт." end
  local recipe = prof.recipes[spell]
  local result
  local function craftVisible()
    local index, _, available = findVisible(spell)
    if not index then return false end
    local n = math.min(available or 0, math.max(needed or 0, 0))
    if n > 0 and VP.Space then
      local fit = VP.Space.CraftLimit(prof, recipe, n)
      if fit and fit < n then
        n = fit
        if n <= 0 then
          result = "Иди к любому торговцу: продай изделия от прокачки, чтобы освободить место для " .. recipe.name .. "."
          return true
        end
      end
    end
    if n <= 0 then
      if (available or 0) <= 0 then result = "Проверь сумки, банк и почту: возьми материалы для " .. recipe.name .. " x1 или купи их на аукционе."
      else result = "Открой окно ювелирного дела: перейди к следующему рецепту, " .. recipe.name .. " для этого шага больше не нужно." end
      return true
    end
    if SelectTradeSkill and VP.Safe(GetTradeSkillSelectionIndex) ~= index then
      pcall(SelectTradeSkill, index)
    end
    DoTradeSkill(index, n)
    if VP.UI then
      VP.UI.craftBusyUntil = (GetTime and GetTime() or 0) + 4
      VP.UI.craftBusyName = recipe.name .. " x" .. n
    end
    result = "Дождись изготовления в окне ювелирного дела: " .. recipe.name .. " x" .. n .. ", затем нажми ЛКМ по VibeProf."
    return true
  end
  if craftVisible() then return result end
  local known = VP.Planner.KnowsRecipe(prof, spell)
  if known then
    return "Открой раздел или сбрось фильтры и поиск в окне ювелирного дела: там скрыт рецепт " .. recipe.name .. "."
  end
  if recipe.source == "design" and recipe.design then
    return "Иди к аукционеру: купи эскиз: " .. recipe.name .. " x1." .. (recipe.designVendor and (" " .. recipe.designVendor .. ".") or "")
  end
  return "Иди " .. prof.trainerText .. ": выучи " .. recipe.name .. "."
end

-- Trainer: find next service to learn. Returns index, label
function C.NextTrainerService(plan)
  if not C.TrainerOpen() then return nil end
  local prof = plan.prof
  local wanted = {}
  if not plan.learned then
    table.insert(wanted, { name = prof.name, label = prof.name })
  elseif plan.rankNeeded then
    table.insert(wanted, { name = plan.rankNeeded.name, label = plan.rankNeeded.name, rank = true })
  end
  if plan.current then
    for _, part in ipairs(plan.current.parts) do
      if part.crafts > 0 then
        table.insert(wanted, { name = part.recipe.name, label = part.recipe.name })
      end
    end
  end
  if plan.learned and plan.rankReminder and plan.skill >= plan.rankReminder.req then
    table.insert(wanted, { name = plan.rankReminder.name, label = plan.rankReminder.name, rank = true })
  end
  local n = VP.Safe(GetNumTrainerServices) or 0
  for _, w in ipairs(wanted) do
    for i = 1, n do
      local name, rank, category = VP.Safe(GetTrainerServiceInfo, i)
      if name and category == "available" then
        local match = false
        if w.rank then
          match = (rank == w.name) or (name == w.name) or (type(rank) == "string" and rank:find(w.name, 1, true) ~= nil)
          if match and not prof.skillNames[name] and name ~= w.name then match = false end
        else
          match = name == w.name
        end
        if match then
          local already = false
          if plan.current and not w.rank then
            for _, p in ipairs(plan.current.parts) do
              if p.recipe.name == w.name and VP.Planner.KnowsRecipe(prof, p.spell) == true then already = true end
            end
          end
          if not already then return i, w.label end
        end
      end
    end
  end
  return nil
end

function C.Learn(plan)
  local i, label = C.NextTrainerService(plan)
  if not i then return "Закрой окно тренера и открой ювелирное дело или иди " .. plan.prof.trainerText .. ": проверь следующий рецепт." end
  if VP.Spend then VP.Spend.BeforeLearn(i) end
  BuyTrainerService(i)
  if VP.Recipes then VP.Recipes.ScanTrainer(true) end
  VP.RequestUpdate()
  return "Дождись подтверждения обучения у тренера ювелиров: " .. tostring(label) .. ", затем нажми ЛКМ по VibeProf."
end

VP.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit)
  if unit == "player" and VP.UI then VP.UI.craftBusyUntil = nil end
end)
VP.On("UNIT_SPELLCAST_STOP", function(_, unit)
  if unit == "player" and VP.UI then VP.UI.craftBusyUntil = nil end
end)
VP.On("UNIT_SPELLCAST_FAILED", function(_, unit)
  if unit == "player" and VP.UI then VP.UI.craftBusyUntil = nil end
end)
VP.On("UNIT_SPELLCAST_INTERRUPTED", function(_, unit)
  if unit == "player" and VP.UI then VP.UI.craftBusyUntil = nil end
end)
