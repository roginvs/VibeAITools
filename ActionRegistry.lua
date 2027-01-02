-- Реестр действий: новая фича регистрирует выполнение и (при необходимости)
-- secure-макрос в своём модуле. UI и обработчик ЛКМ больше менять не нужно.
local VP = _G.VibeProf
local A = { byId = {}, families = {} }
VP.Actions = A

function A.Register(id, spec)
  assert(type(id) == "string" and id ~= "", "action id required")
  assert(type(spec) == "table" and type(spec.perform) == "function", "action perform required")
  assert(not A.byId[id], "duplicate action: " .. id)
  A.byId[id] = spec
end

-- Адаптер старых групп действий. Новые действия регистрируются точными ID.
function A.RegisterFamily(flag, prefix, spec)
  A.families[#A.families + 1] = { flag = flag, prefix = prefix, spec = spec }
end

function A.Get(d)
  if not d or type(d.click) ~= "string" then return nil end
  if A.byId[d.click] then return A.byId[d.click] end
  for _, family in ipairs(A.families) do
    if d[family.flag] and d.click:sub(1, #family.prefix) == family.prefix then return family.spec end
  end
end

function A.Allowed(spec)
  if spec.mode and VP.Modes.Current() ~= spec.mode then return false end
  return VP.IsActive() and VP.Modes.Allowed()
end

function A.HasAction(d)
  local spec = A.Get(d)
  return spec ~= nil and spec.actionable ~= false
end

function A.Perform(d, plan)
  local spec = A.Get(d)
  if not spec then return false end
  if not A.Allowed(spec) then return true, "Действие устарело или сейчас недоступно: обнови подсказку" end
  return true, spec.perform(d, plan)
end

function A.Macro(d, plan)
  local spec = A.Get(d)
  if VP.Safe(UnitCastingInfo, "player") or VP.Safe(UnitChannelInfo, "player") then return nil end
  if spec and spec.macro and A.Allowed(spec) then return spec.macro(d, plan) end
end

function A.Arm(d)
  -- Снять прежнее подтверждение даже при переходе к другому виду действия.
  for _, family in ipairs(A.families) do
    if family.spec.arm then family.spec.arm(nil) end
  end
  local spec = A.Get(d)
  if spec and spec.arm then spec.arm(d) end
end
