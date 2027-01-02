dofile("tests/mock.lua")
date = os.date

local spells = {
  [54428] = "Святая клятва",
  [62124] = "Длань возмездия",
}
function GetSpellInfo(id) return spells[id] end
function UnitLevel() return 80 end
function GetNumTalentGroups() return 2 end
local active = 1
function GetActiveTalentGroup() return active end
function GetNumTalentTabs() return 3 end
function GetTalentTabInfo(tab, _, _, group)
  local names = { "Свет", "Защита", "Воздаяние" }
  local points = { [1] = { 51, 20, 0 }, [2] = { 0, 51, 20 } }
  return names[tab], nil, points[group][tab]
end
function GetActionBarPage() return 1 end
function GetBonusBarOffset() return 0 end

local bars = {
  [1] = { [61] = 54428 },
  [2] = { [61] = 62124 },
}
function GetActionInfo(slot)
  local id = bars[active] and bars[active][slot]
  if id then return "spell", id, "spell" end
end
function HasAction(slot)
  return bars[active] and bars[active][slot] ~= nil
end
function GetBindingKey(command)
  if command == "MULTIACTIONBAR1BUTTON1" then return "Q" end
end

MOCK.load()
assert(VibeExport.ActionBars.Capture(), "holy bars captured")
active = 2
assert(VibeExport.ActionBars.Capture(), "prot bars captured")

local data = VibeExport.ActionBars.Collect()
assert(data.specs[1] and not data.specs[1].missing, "spec 1 remembered")
assert(data.specs[2] and not data.specs[2].missing, "spec 2 remembered")
assert(data.specs[1].bars[6].slots[1].name == "Святая клятва", "holy Q spell")
assert(data.specs[2].bars[6].slots[1].name == "Длань возмездия", "prot Q spell")
assert(data.specs[1].bars[6].slots[1].keys[1] == "Q", "Q binding stored")

local text = VibeExport.Formatter.Format({
  overview = {}, stats = {}, equipment = {}, talents = { specs = {} },
  glyphs = { specs = {} }, skills = {}, recipes = {}, currencies = { list = {} },
  bags = { items = {}, bags = {}, keyring = {} }, bank = { cached = false },
  reputations = {}, lockouts = {}, actionBars = data,
})
assert(text:find("## 12. Action Bars", 1, true), "action bar section written")
assert(text:find("Святая клятва", 1, true), "holy spell in export")
assert(text:find("Длань возмездия", 1, true), "prot spell in export")
assert(text:find("- Q: Святая клятва", 1, true), "holy key line")
assert(text:find("- Q: Длань возмездия", 1, true), "prot key line")

-- A blank read must not erase the remembered spec.
bars[2] = {}
assert(not VibeExport.ActionBars.Capture(), "empty capture refused")
assert(VibeExport.ActionBars.Collect().specs[2].bars[6].slots[1].name == "Длань возмездия", "prot snapshot kept")

print("OK: action bars remembered per spec and written to export")
