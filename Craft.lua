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

local function expandHeaders()
  if not ExpandTradeSkillSubClass then return end
  for _ = 1, 40 do
    local found = false
    local n = VP.Safe(GetNumTradeSkills) or 0
    for i = 1, n do
      local _, skillType, _, isExpanded = VP.Safe(GetTradeSkillInfo, i)
      if (skillType == "header" or skillType == "subheader") and not isExpanded then
        pcall(ExpandTradeSkillSubClass, i)
        found = true
        break
      end
    end
    if not found then break end
  end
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
      local s = type(link) == "string" and (tonumber(link:match("enchant:(%d+)")) or tonumber(link:match("spell:(%d+)")))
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
  local i, kind, avail = findVisible(spell)
  if i then return i, kind, avail end
  expandHeaders()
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
  if not C.TradeSkillOpen(prof) then return "Окно профессии не открыто." end
  local spell, needed = C.TargetRecipe(plan)
  if not spell then return "Сейчас крафтить нечего." end
  local recipe = prof.recipes[spell]
  local result
  local function craftVisible()
    local index, _, available = findVisible(spell)
    if not index then return false end
    if SelectTradeSkill then pcall(SelectTradeSkill, index) end
    local n = math.min(available or 0, math.max(needed or 0, 0))
    if n > 0 and VP.Space then
      local fit = VP.Space.CraftLimit(prof, recipe, n)
      if fit and fit < n then
        n = fit
        if n <= 0 then
          result = "Мало места в сумках для " .. recipe.name .. "."
          return true
        end
      end
    end
    if n <= 0 then
      if (available or 0) <= 0 then result = "Не хватает материалов для " .. recipe.name .. "."
      else result = "Для этого шага " .. recipe.name .. " больше не нужно." end
      return true
    end
    DoTradeSkill(index, n)
    result = "Делаю: " .. recipe.name .. " x" .. n
    return true
  end
  expandHeaders()
  if craftVisible() then return result end
  -- The recipe may be hidden by the profession window filters.
  if VP.Recipes then
    local found = false
    VP.Recipes.WithAllRecipes(function() found = craftVisible() end)
    if found then return result end
  end
  local where = recipe.source == "design" and (recipe.designWhere or "нужен эскиз") or ("выучи " .. prof.trainerText)
  return "Рецепт " .. recipe.name .. " не найден в окне профессии: " .. where .. "."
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
  if not i then return "У этого тренера сейчас нечего учить по плану." end
  BuyTrainerService(i)
  if VP.Recipes then VP.Recipes.ScanTrainer(true) end
  VP.RequestUpdate()
  return "Учу: " .. tostring(label)
end
