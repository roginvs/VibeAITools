-- VibeProf 0.12.9: visible but passive in dungeons and raids; clicks wake it.
dofile("tests/mock.lua")
local checks = 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then print("FAIL " .. msg) end
end

local all = {}
local create = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = create(kind, name, parent, template)
  all[#all + 1] = f
  f._children = {}
  f._attrs = {}
  if parent then
    parent._children = parent._children or {}
    parent._children[#parent._children + 1] = f
  end
  function f:GetChildren() return unpack(self._children or {}) end
  function f:SetAttribute(k, v)
    if MOCK.combat then MOCK.combatAttributeChanges = (MOCK.combatAttributeChanges or 0) + 1 end
    self._attrs[k] = v
  end
  function f:GetAttribute(k) return self._attrs[k] end
  return f
end

MOCK.skills = { { name = "Ювелирное дело", rank = 1, max = 75 } }
VibeAIToolsDB = {}
VibeAIToolsAccountDB = {}
MOCK.load()
local VP = VibeProf
local UI = VP.UI
MOCK.fire("PLAYER_ENTERING_WORLD")
MOCK.tick(1)

local refreshes, moves, queries, performed = 0, 0, 0, 0
local refresh = VP.Refresh
VP.Refresh = function(...) refreshes = refreshes + 1; return refresh(...) end
PickupContainerItem = function() moves = moves + 1 end
local query = QueryAuctionItems
QueryAuctionItems = function(...) queries = queries + 1; return query(...) end

local function click(button)
  local b = UI.button
  if b._scripts.PreClick then b._scripts.PreClick(b, button) end
  b._scripts.PostClick(b, button)
end

for _, kind in ipairs({ "party", "raid" }) do
  MOCK.instance = nil
  MOCK.fire("PLAYER_ENTERING_WORLD")
  MOCK.tick(1)
  VP.Refresh() -- queue nothing; leave a pending update to test the transition
  VP.RequestUpdate()

  MOCK.instance = kind
  MOCK.fire("PLAYER_ENTERING_WORLD")
  check(UI.button:IsShown(), kind .. ": launcher shown")
  check(not VP.IsActive(), kind .. ": passive")

  local before, q0 = refreshes, queries
  MOCK.fire("BAG_UPDATE", 0)
  MOCK.fire("AUCTION_HOUSE_SHOW")
  MOCK.fire("TRADE_SKILL_UPDATE")
  VP.RequestUpdate()
  for i = 1, 3 do
    for _, f in ipairs(all) do
      if f._shown and f._scripts.OnUpdate then f._scripts.OnUpdate(f, 3) end
    end
  end
  UI.button._scripts.OnEnter(UI.button)
  UI.button._scripts.OnLeave(UI.button)
  check(refreshes == before, kind .. ": no background refresh or hover refresh")
  check(moves == 0, kind .. ": no background bag moves")
  check(queries == q0, kind .. ": no background auction queries")
  check(not VP.Bags.frame:IsShown(), kind .. ": sorting timer stopped")
  check(not VP.Bags.watchdog:IsShown(), kind .. ": watchdog stopped")
  VP.Bags.Pause(1)
  check(not VP.Bags.frame:IsShown(), kind .. ": bag hook does not restart sorting")

  if UI.window:IsShown() then UI.window:Hide() end
  local perform = UI.Perform
  UI.Perform = function(d)
    performed = performed + 1
    check(VP.IsActive(), kind .. ": active during click")
    return perform(d)
  end
  click("LeftButton")
  UI.Perform = perform
  check(refreshes > before, kind .. ": left click refreshes")
  check(VP.plan ~= nil, kind .. ": fresh plan")
  check(UI.hint and UI.hint:IsShown(), kind .. ": click shows hint")
  if UI.hint then
    UI.hint._scripts.OnUpdate(UI.hint, 1)
    check(UI.hint:IsShown(), kind .. ": hint remains visible")
  end
  check(not VP.IsActive(), kind .. ": passive again after click")

  before = refreshes
  click("RightButton")
  check(UI.window:IsShown(), kind .. ": right click opens window")
  check(refreshes > before, kind .. ": right click refreshes")
  local tab = UI.window.tabs and UI.window.tabs.earn
  check(tab ~= nil, kind .. ": earn tab exists")
  if tab then
    tab._scripts.OnClick(tab, "LeftButton")
    check(VP.Modes.Current() == "earn", kind .. ": options work in instance")
    UI.window.tabs.jc._scripts.OnClick(UI.window.tabs.jc, "LeftButton")
  end

  MOCK.combat = true
  MOCK.combatAttributeChanges = 0
  MOCK.fire("PLAYER_REGEN_DISABLED")
  check(not UI.button:IsShown(), kind .. ": combat hides launcher as before")
  check(not VP.IsActive(), kind .. ": combat inactive")
  before = refreshes
  click("LeftButton")
  click("RightButton")
  check(refreshes == before, kind .. ": combat clicks do not refresh")
  check(not UI.window:IsShown(), kind .. ": combat does not open window")
  check(MOCK.combatAttributeChanges == 0, kind .. ": no secure attribute changes in combat")

  MOCK.combat = false
  MOCK.fire("PLAYER_REGEN_ENABLED")
  check(UI.button:IsShown() and not VP.IsActive(), kind .. ": passive after combat")
end
check(performed == 2, "left click performs one action per instance")

MOCK.instance = nil
MOCK.fire("PLAYER_ENTERING_WORLD")
local before = refreshes
MOCK.tick(1)
check(VP.IsActive() and UI.button:IsShown(), "solo active")
check(refreshes > before, "solo background refresh restored")
check(VP.Bags.watchdog:IsShown(), "solo watchdog restored")
print("passive129: " .. checks .. " checks")
