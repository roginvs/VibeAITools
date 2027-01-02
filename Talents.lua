-- VibeAITools - talents: compact text format, parsing and applying (mode "Начало").
--
-- Format (active talent spec):
--   one line with the tree name (Оружие / Неистовство / Защита ...),
--   then one line with the tiers of that tree:
--     tiers are separated by " / ", ranks inside a tier are separated by spaces,
--     one entry per column (1..4) of the tier, "x" = this column has no talent,
--     the line ends with " /". Tiers after the last tier with points are omitted;
--     a tree without points has only its name line.
--   Example:
--     Защита
--     0 4 2 / 1 1 1 / 0 0 x 4 /
--
-- Applying only adds points (never removes), in tier order, to the active spec.

local VP = _G.VibeProf
local T = {}
VP.Talents = T

local function group()
  return (GetActiveTalentGroup and GetActiveTalentGroup()) or 1
end

-- trees[tab] = { name=, talents = { {index, tier, column, rank, maxRank} }, maxCol=, maxTier= }
function T.Read()
  local g = group()
  local trees = {}
  local n = (GetNumTalentTabs and GetNumTalentTabs()) or 0
  for tab = 1, n do
    local name = GetTalentTabInfo(tab, false, false, g)
    local tree = { tab = tab, name = tostring(name or ("Ветка " .. tab)), talents = {}, at = {}, maxCol = 3, maxTier = 0 }
    for i = 1, (GetNumTalents(tab, false, false, g) or 0) do
      local tname, _, tier, column, rank, maxRank = GetTalentInfo(tab, i, false, false, g)
      tier, column = tonumber(tier) or 1, tonumber(column) or 1
      local t = { index = i, name = tname, tier = tier, column = column, rank = tonumber(rank) or 0, maxRank = tonumber(maxRank) or 0 }
      tree.talents[#tree.talents + 1] = t
      tree.at[tier .. ":" .. column] = t
      if column > tree.maxCol then tree.maxCol = column end
      if tier > tree.maxTier then tree.maxTier = tier end
    end
    trees[#trees + 1] = tree
  end
  return trees
end

function T.Format()
  local out = {}
  for _, tree in ipairs(T.Read()) do
    out[#out + 1] = tree.name
    local last = 0
    for _, t in ipairs(tree.talents) do
      if t.rank > 0 and t.tier > last then last = t.tier end
    end
    if last > 0 then
      local parts = {}
      for tier = 1, last do
        local cells = {}
        local lastCol = 0
        for col = 1, tree.maxCol do if tree.at[tier .. ":" .. col] then lastCol = col end end
        for col = 1, math.max(lastCol, 1) do
          local t = tree.at[tier .. ":" .. col]
          cells[#cells + 1] = t and tostring(t.rank) or "x"
        end
        parts[#parts + 1] = table.concat(cells, " ")
      end
      out[#out + 1] = table.concat(parts, " / ") .. " /"
    end
  end
  return table.concat(out, "\n")
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function norm(s) return trim(tostring(s or "")):lower() end

local function isRankLine(line)
  return line:match("^[xXхХ0-9%s/]+$") ~= nil and line:match("%d") ~= nil or line:match("^[xXхХ%s/]+$") ~= nil
end

-- Returns plan or nil, error. plan = { { tree=, targets = { [talent] = rank } } }
function T.Parse(text)
  local trees = T.Read()
  if #trees == 0 then return nil, "Таланты ещё не загружены" end
  local byName = {}
  for _, tree in ipairs(trees) do byName[norm(tree.name)] = tree end
  local blocks, cur = {}, nil
  for line in (tostring(text or "") .. "\n"):gmatch("(.-)\r?\n") do
    line = trim(line)
    if line ~= "" then
      if isRankLine(line) then
        if not cur then return nil, "Строка с очками без названия ветки: " .. line end
        cur.lines[#cur.lines + 1] = line
      else
        local tree = byName[norm(line)]
        if not tree then
          local names = {}
          for _, t in ipairs(trees) do names[#names + 1] = t.name end
          return nil, "Неизвестная ветка «" .. line .. "». Ветки этого класса: " .. table.concat(names, ", ")
        end
        cur = { tree = tree, lines = {} }
        blocks[#blocks + 1] = cur
      end
    end
  end
  if #blocks == 0 then return nil, "Пусто: вставь таланты в том же формате" end
  local plan, errors = {}, {}
  for _, b in ipairs(blocks) do
    local tree = b.tree
    local targets = {}
    local tierText = table.concat(b.lines, " ")
    local tiers = {}
    for part in (tierText .. "/"):gmatch("(.-)/") do
      part = trim(part)
      if part ~= "" then tiers[#tiers + 1] = part end
    end
    if #tiers > tree.maxTier then
      errors[#errors + 1] = tree.name .. ": слишком много рядов (" .. #tiers .. ", в ветке " .. tree.maxTier .. ")"
    end
    for tier, part in ipairs(tiers) do
      local col = 0
      for tok in part:gmatch("%S+") do
        col = col + 1
        local t = tree.at[tier .. ":" .. col]
        if tok:match("^[xXхХ]$") then
          if t then errors[#errors + 1] = tree.name .. ", ряд " .. tier .. ", столбец " .. col .. ": здесь есть талант, x не подходит" end
        else
          local v = tonumber(tok)
          if not v then
            errors[#errors + 1] = tree.name .. ", ряд " .. tier .. ": непонятно «" .. tok .. "»"
          elseif not t then
            errors[#errors + 1] = tree.name .. ", ряд " .. tier .. ", столбец " .. col .. ": здесь нет таланта (пиши x)"
          elseif v > t.maxRank then
            errors[#errors + 1] = tree.name .. ": " .. tostring(t.name) .. " максимум " .. t.maxRank .. ", указано " .. v
          elseif v < t.rank then
            errors[#errors + 1] = tree.name .. ": " .. tostring(t.name) .. " уже " .. t.rank .. ", указано " .. v .. " (снимать очки нельзя)"
          else
            targets[t] = v
          end
        end
      end
      if col > tree.maxCol then
        errors[#errors + 1] = tree.name .. ", ряд " .. tier .. ": лишние столбцы"
      end
    end
    plan[#plan + 1] = { tree = tree, targets = targets }
  end
  if #errors > 0 then return nil, table.concat(errors, "; ") end
  return plan
end

function T.Unspent()
  local g = group()
  return (GetUnspentTalentPoints and tonumber(GetUnspentTalentPoints(false, false, g))) or 0
end

local function rankNow(tree, t)
  local _, _, _, _, rank = GetTalentInfo(tree.tab, t.index, false, false, group())
  return tonumber(rank) or 0
end

-- Checks tier requirements and prerequisites. Does not learn.
-- Returns ok, err, need, steps.
function T.PlanApply(text)
  local plan, err = T.Parse(text)
  if not plan then return false, err end
  local g = group()
  local steps, need = {}, 0
  local errors = {}
  local same = true
  for _, p in ipairs(plan) do
    local tree = p.tree
    local final = {}
    for _, t in ipairs(tree.talents) do
      final[t] = p.targets[t] or t.rank
      if final[t] ~= t.rank then same = false end
    end
    for _, t in ipairs(tree.talents) do
      local want = final[t]
      if want > t.rank then
        local below = 0
        for _, o in ipairs(tree.talents) do if o.tier < t.tier then below = below + final[o] end end
        if below < (t.tier - 1) * 5 then
          errors[#errors + 1] = tree.name .. ": для " .. tostring(t.name) .. " (ряд " .. t.tier .. ") нужно " .. ((t.tier - 1) * 5) .. " очков в предыдущих рядах, будет " .. below
        end
        if GetTalentPrereqs then
          local ptier, pcol = GetTalentPrereqs(tree.tab, t.index, false, false, g)
          if ptier and pcol then
            local pre = tree.at[ptier .. ":" .. pcol]
            if pre and final[pre] < pre.maxRank then
              errors[#errors + 1] = tree.name .. ": для " .. tostring(t.name) .. " нужен " .. tostring(pre.name) .. " " .. pre.maxRank .. "/" .. pre.maxRank
            end
          end
        end
      end
    end
    for tier = 1, tree.maxTier do
      for col = 1, tree.maxCol do
        local t = tree.at[tier .. ":" .. col]
        if t and p.targets[t] and p.targets[t] > t.rank then
          steps[#steps + 1] = { tree = tree, t = t, from = t.rank, to = p.targets[t] }
          need = need + p.targets[t] - t.rank
        end
      end
    end
  end
  if #errors > 0 then return false, table.concat(errors, "; ") end
  if same or need == 0 then return true, "same", 0, steps end
  local free = T.Unspent()
  if need > free then return false, "Нужно очков: " .. need .. ", свободно: " .. free end
  return true, nil, need, steps
end

-- Button state for the talent box.
-- kind: "same", "bad", "reset", "blocked", "ready"
function T.Inspect(text)
  local plan, err = T.Parse(text)
  if not plan then
    err = tostring(err or "")
    if err:find("снимать", 1, true) then
      return "reset", "Не могу применить этот набор талантов: из-за конфликта нужно сходить сбросить"
    end
    return "bad", "Текст неправильный"
  end
  local ok, why = T.PlanApply(text)
  if not ok then return "blocked", tostring(why) end
  if why == "same" then return "same", "Таланты такие, как сейчас" end
  return "ready", ""
end

-- Learns one point at a time. The client may accept only one LearnTalent
-- until the server confirms it, so a false third result means "call again later".
-- Returns ok, message, pending.
function T.Apply(text)
  if InCombatLockdown and InCombatLockdown() then return false, "В бою таланты не меняются" end
  local ok, err, need, steps = T.PlanApply(text)
  if not ok then return false, err end
  if err == "same" or not need or need == 0 then return true, "Таланты такие, как сейчас" end
  local issued = T._issued
  for _, s in ipairs(steps) do
    local now = rankNow(s.tree, s.t)
    while now < s.to do
      if issued and issued.tab == s.tree.tab and issued.index == s.t.index and now == issued.before then
        return true, "Применяю таланты...", true
      end
      LearnTalent(s.tree.tab, s.t.index)
      local after = rankNow(s.tree, s.t)
      if after <= now then
        T._issued = { tab = s.tree.tab, index = s.t.index, before = now }
        return true, "Применяю таланты...", true
      end
      T._issued = nil
      now = after
    end
  end
  T._issued = nil
  return true, "Таланты применены"
end

function T.ClearIssued()
  T._issued = nil
end
