-- VibeProf - mode and profession registry
-- Tabs at the top of the right-click window: "Ювелирка", "Зарабатывание", "Наложение чар".
-- A mode names its profession and may replace the decision (decide) and the tooltip.

local VP = _G.VibeProf
local M = {}
VP.Modes = M

M.list = {}
M.byId = {}

function M.Register(mode)
  if M.byId[mode.id] then return end
  if mode.leveling == nil then mode.leveling = mode.id == mode.prof end
  M.byId[mode.id] = mode
  M.list[#M.list + 1] = mode
end

-- Модуль подключает свои функции один раз, вместо правок во всех общих файлах.
function M.Attach(id, handlers)
  local mode = assert(M.byId[id], "unknown mode: " .. tostring(id))
  for key, value in pairs(handlers) do mode[key] = value end
  mode.managed = type(mode.build) == "function" and type(mode.decide) == "function"
  return mode
end

function M.ForProfession(key)
  for _, mode in ipairs(M.list) do
    if mode.leveling and mode.prof == key then return mode end
  end
end

function M.ForDecision(d)
  if not d then return nil end
  if d.mode and M.byId[d.mode] then return M.byId[d.mode] end
  for _, mode in ipairs(M.list) do if mode.flag and d[mode.flag] then return mode end end
end

local function learned(mode)
  local prof = mode and mode.leveling and VP.professions[mode.prof]
  return prof and VP.Planner and VP.Planner.GetSkill(prof)
end

function M.Allowed(mode)
  mode = mode or M.Get()
  return not mode.canAct or mode.canAct()
end

-- SavedVariables owner for the selected tab: db.tab. db.workMode stays in sync
-- ("earn" only for the earning tab) so older checks keep working.
-- 0.12.2: a saved tab for a profession this character does not have is replaced
-- by a tab it can use: the profession it has, otherwise earning.
-- Only when the skill list is loaded (otherwise nothing is changed).
function M.EnsureValidTab()
  if M.tabChecked then return end
  local db = VP.InitDB()
  local id = db.tab
  if not (VP.Planner and VP.Planner.GetSkill and VP.professions) then return end
  if (VP.Safe(GetNumSkillLines) or 0) == 0 then return end
  M.tabChecked = true
  local selected = M.byId[id]
  if not selected or not selected.leveling or learned(selected) then return end
  local new = "earn"
  for _, mode in ipairs(M.list) do
    if learned(mode) then new = mode.id; break end
  end
  db.tab = new
  db.workMode = (new == "earn") and "earn" or "level"
  if VP.Store and VP.Store.Bind then VP.Store.Bind() end
  if VP.Debug and VP.Debug.Add then
    VP.Debug.Add("вкладка " .. tostring(M.byId[id] and M.byId[id].title or id) .. " недоступна персонажу, выбрана " .. tostring(M.byId[new] and M.byId[new].title or new))
  end
end

function M.Current()
  local db = VP.InitDB()
  if not db.tab and VP.Planner and not VP.Planner.GetSkill(VP.professions.jc)
      and not VP.Planner.GetSkill(VP.professions.ench) then
    for _, mode in ipairs(M.list) do
      if learned(mode) then db.tab = mode.id; if VP.Store then VP.Store.Bind() end; break end
    end
  end
  M.EnsureValidTab()
  local id = db.tab
  if not id or not M.byId[id] then
    id = db.workMode == "earn" and "earn" or "jc"
  end
  return id
end

function M.Get(id)
  return M.byId[id or M.Current()]
end

function M.Set(id)
  if not M.byId[id] then return false end
  local db = VP.InitDB()
  db.tab = id
  db.optionsGeneral = false
  db.workMode = (id == "earn") and "earn" or "level"
  if VP.Store then VP.Store.Bind() end
  if VP.Debug then VP.Debug.Add("вкладка: " .. tostring(M.byId[id].title)) end
  VP.RequestUpdate()
  return true
end

function M.Is(id) return M.Current() == id end

-- Profession of the current tab.
function M.Profession()
  local mode = M.Get()
  local key = mode and mode.prof or "jc"
  return VP.professions[key] or VP.professions.jc
end

-- Pick a tab automatically once per character when the saved tab is missing
-- and the character has enchanting but no jewelcrafting.
function M.AutoSelect()
  local db = VP.InitDB()
  if db.tab and M.byId[db.tab] then return end
  if db.workMode == "earn" then db.tab = "earn"; return end
  for _, mode in ipairs(M.list) do
    if learned(mode) then db.tab = mode.id; return end
  end
  db.tab = "jc"
end

M.Register({ id = "jc", title = "Ювелирка", prof = "jc" })
M.Register({ id = "earn", title = "Зарабатывание", prof = "jc" })
M.Register({ id = "ench", title = "Наложение чар", prof = "ench",
  tip = "Прокачка наложения чар по маршруту 1-450." })
