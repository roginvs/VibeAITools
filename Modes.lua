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
  M.byId[mode.id] = mode
  M.list[#M.list + 1] = mode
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
  if id ~= "jc" and id ~= "ench" and id ~= "bs" then return end
  local jc, ench, bs = VP.professions.jc, VP.professions.ench, VP.professions.bs
  local hasJC = jc and VP.Planner.GetSkill(jc) and true or false
  local hasEnch = ench and VP.Planner.GetSkill(ench) and true or false
  local hasBS = bs and VP.Planner.GetSkill(bs) and true or false
  local function has(k) if k == "jc" then return hasJC end if k == "ench" then return hasEnch end if k == "bs" then return hasBS end return false end
  if has(id) then return end
  local new
  if hasJC then new = "jc" elseif hasEnch then new = "ench" elseif hasBS then new = "bs" else new = "earn" end
  db.tab = new
  db.workMode = (new == "earn") and "earn" or "level"
  if VP.Store and VP.Store.Bind then VP.Store.Bind() end
  if VP.Debug and VP.Debug.Add then
    VP.Debug.Add("вкладка " .. tostring(M.byId[id] and M.byId[id].title or id) .. " недоступна персонажу, выбрана " .. tostring(M.byId[new] and M.byId[new].title or new))
  end
end

function M.Current()
  local db = VP.InitDB()
  if not db.tab and VP.Planner and VP.professions.bs and VP.Planner.GetSkill(VP.professions.bs)
      and not VP.Planner.GetSkill(VP.professions.jc) and not VP.Planner.GetSkill(VP.professions.ench) then
    db.tab = "bs"
    if VP.Store then VP.Store.Bind() end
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
  local bs = VP.professions.bs
  if bs and VP.Planner and VP.Planner.GetSkill(bs) then db.tab = "bs"; return end
  local ench = VP.professions.ench
  local jc = VP.professions.jc
  if ench and jc and VP.Planner and VP.Planner.GetSkill then
    local hasEnch = VP.Planner.GetSkill(ench)
    local hasJC = VP.Planner.GetSkill(jc)
    if hasEnch and not hasJC then db.tab = "ench"; return end
  end
  db.tab = "jc"
end

M.Register({ id = "jc", title = "Ювелирка", prof = "jc" })
M.Register({ id = "earn", title = "Зарабатывание", prof = "jc" })
M.Register({ id = "ench", title = "Наложение чар", prof = "ench",
  tip = "Прокачка наложения чар по маршруту 1-450." })
M.Register({ id = "bs", title = "Кузнечное", prof = "bs",
  tip = "Прокачка кузнечного дела по маршруту 1-450." })
