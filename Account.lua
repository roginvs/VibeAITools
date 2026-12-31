-- VibeProf - account-wide data: enchanting mats Булкодевка still needs.
-- VibeProfAccountDB.enchNeeds = { char = name, realm = , needs = { [itemID] = count }, at = }

local VP = _G.VibeProf
local AC = {}
VP.Account = AC

AC.OWL = "Булкодевка"

local function adb()
  if type(VibeProfAccountDB) ~= "table" then VibeProfAccountDB = {} end
  return VibeProfAccountDB
end

local function me()
  return VP.Safe(UnitName, "player") or ""
end

-- Called on the owl while the enchanting tab is active: record remaining needs.
function AC.RecordEnchNeeds(plan)
  if me() ~= AC.OWL or not plan or not plan.enchMode then return end
  local prof = plan.prof
  local needs = {}
  local skill = plan.skill or 0
  -- Sum reagents of all remaining route steps, rough count by step length.
  for _, step in ipairs(prof.steps) do
    if step.to > skill then
      local r = prof.recipes[step.spell]
      local span = math.max(0, step.to - math.max(skill, step.from))
      local crafts = (step.kind == "craft") and 1 or math.max(1, math.ceil(span / 0.75))
      for _, rg in ipairs(r.reagents) do needs[rg[1]] = (needs[rg[1]] or 0) + rg[2] * crafts end
    end
  end
  for id, n in pairs(needs) do
    local have = (plan.bags[id] or 0) + (plan.bank[id] or 0) + (plan.mail[id] or 0)
    needs[id] = math.max(0, n - have)
    if needs[id] == 0 then needs[id] = nil end
  end
  local a = adb()
  a.enchNeeds = { char = me(), needs = needs, at = time and time() or 0 }
end

-- Mats reserved for the owl (only on other characters).
function AC.ReservedForOwl(id)
  if me() == AC.OWL then return false end
  local a = adb()
  local e = a.enchNeeds
  return type(e) == "table" and type(e.needs) == "table" and (tonumber(e.needs[id]) or 0) > 0
end

-- Reserved stacks in bags on this character.
function AC.ReservedStacks()
  local out = {}
  if me() == AC.OWL then return out end
  VP.Inventory.EachSlot(function(bag, slot, id, count, locked)
    if AC.ReservedForOwl(id) and not (locked and locked ~= 0) then
      out[#out + 1] = { bag = bag, slot = slot, id = id, count = count }
    end
  end)
  return out
end

function AC.MailOpen()
  return MailFrame and MailFrame.IsShown and MailFrame:IsShown() and true or false
end

-- Decision at an open mailbox: send reserved mats to the owl.
function AC.SendDecision()
  if not AC.MailOpen() or me() == AC.OWL then return nil end
  local stacks = AC.ReservedStacks()
  if #stacks == 0 then return nil end
  local names = {}
  for i, s in ipairs(stacks) do
    if i > 3 then break end
    names[#names + 1] = VP.Planner.ItemName(VP.professions.ench, s.id) .. " x" .. s.count
  end
  local text = "отправить сове (" .. AC.OWL .. "): " .. table.concat(names, ", ") .. " (ЛКМ)"
  return { click = "sendowl", stacks = stacks, label = text, todo = text }
end

function AC.SendToOwl(stacks)
  if not VP.IsActive() then return "Дождись окончания боя." end
  if not AC.MailOpen() then return "Открой почтовый ящик, вкладку «Отправка письма»." end
  if not SendMail then return "Отправка почты недоступна." end
  local d = VP.InitDB()
  if not AC.confirmArmed then
    AC.confirmArmed = true
    return "Подтверди отправку материалов сове (" .. AC.OWL .. "): нажми ЛКМ ещё раз."
  end
  AC.confirmArmed = nil
  if ClearSendMail then ClearSendMail() end
  local attached = 0
  for _, s in ipairs(stacks or {}) do
    if attached >= 12 then break end
    local link = VP.Safe(GetContainerItemLink, s.bag, s.slot)
    if VP.Inventory.ItemID(link) == s.id and PickupContainerItem and ClickSendMailItemButton then
      PickupContainerItem(s.bag, s.slot)
      ClickSendMailItemButton(attached + 1)
      attached = attached + 1
    end
  end
  if attached == 0 then return "Не удалось вложить материалы: открой вкладку «Отправка письма» и нажми ЛКМ ещё раз." end
  SendMail(AC.OWL, "Материалы для наложения чар", "")
  return "Отправлено сове: стопок " .. attached .. "."
end
