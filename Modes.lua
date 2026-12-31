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
function M.Current()
  local db = VP.InitDB()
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
M.Register({ id = "ench", title = "Наложение чар", prof = "ench" })
