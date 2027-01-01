-- VibeExport - BankCache
-- The 3.3.5 client only exposes bank contents while the bank window is open.
-- We snapshot the bank (main bank slots + bank bags) into VibeAIToolsExportDB.bank
-- whenever the bank is opened/updated/closed, so exports can include it later.

local VE = _G.VibeExport
local Bank = {}
VE.Bank = Bank

Bank.isOpen = false

local BANK_CONTAINER = BANK_CONTAINER or -1
local NUM_BANKGENERIC_SLOTS = NUM_BANKGENERIC_SLOTS or 28
local NUM_BANKBAGSLOTS = NUM_BANKBAGSLOTS or 7

-- Scan one container and return a list of slot entries.
local function scanContainer(bag)
  local items = {}
  local slots = VE.Safe(GetContainerNumSlots, bag) or 0
  for slot = 1, slots do
    local link = VE.Safe(GetContainerItemLink, bag, slot)
    if link then
      local _, count = VE.Safe(GetContainerItemInfo, bag, slot)
      local p = VE.ParseItemLink(link)
      table.insert(items, {
        bag = bag,
        slot = slot,
        link = link,
        itemID = p and p.itemID or nil,
        count = tonumber(count) or 1,
      })
    end
  end
  return items, slots
end
Bank.ScanContainer = scanContainer

-- Returns true if the bank data seems readable (bank frame open).
function Bank.IsReadable()
  if Bank.isOpen then return true end
  if BankFrame and BankFrame.IsShown and BankFrame:IsShown() then return true end
  return false
end

function Bank.Snapshot()
  if not Bank.IsReadable() then return false end
  local db = VE.InitDB()

  local mainItems, mainSlots = scanContainer(BANK_CONTAINER)
  -- Sanity: if the bank reports zero slots, the data is not available; keep old cache.
  if (mainSlots or 0) <= 0 then
    return false
  end

  local bags = {}
  local bagItems = {}
  for bag = NUM_BAG_SLOTS and (NUM_BAG_SLOTS + 1) or 5, (NUM_BAG_SLOTS or 4) + NUM_BANKBAGSLOTS do
    local invID = VE.Safe(ContainerIDToInventoryID, bag)
    local bagLink = invID and VE.Safe(GetInventoryItemLink, "player", invID) or nil
    local slots = VE.Safe(GetContainerNumSlots, bag) or 0
    local bagInfo = { bag = bag, slots = slots }
    if bagLink then
      local p = VE.ParseItemLink(bagLink)
      local info = VE.GetItemInfoSafe(bagLink)
      bagInfo.itemID = p and p.itemID or nil
      bagInfo.name = (info and info.name) or (p and p.name) or nil
    end
    table.insert(bags, bagInfo)
    local items = scanContainer(bag)
    for _, it in ipairs(items) do
      table.insert(bagItems, it)
    end
  end

  db.bank = {
    updatedAt = time(),
    mainSlots = mainSlots,
    main = mainItems,
    bags = bags,
    bagItems = bagItems,
  }
  return true
end

local pending = false
local function scheduleSnapshot()
  -- Defer slightly so the client has finished updating container contents.
  pending = true
  Bank.timer = 0
  Bank.frame:Show()
end

Bank.frame = CreateFrame("Frame", "VibeExportBankFrame")
Bank.frame:Hide()
Bank.frame:SetScript("OnUpdate", function(self, elapsed)
  if not pending then self:Hide(); return end
  Bank.timer = (Bank.timer or 0) + elapsed
  if Bank.timer >= 0.2 then
    pending = false
    self:Hide()
    if Bank.IsReadable() then
      pcall(Bank.Snapshot)
    end
  end
end)

function Bank.Init()
  -- nothing needed; events below
end

VE.On("BANKFRAME_OPENED", function()
  Bank.isOpen = true
  scheduleSnapshot()
end)

VE.On("BANKFRAME_CLOSED", function()
  if Bank.isOpen then
    pcall(Bank.Snapshot)
  end
  Bank.isOpen = false
end)

VE.On("PLAYERBANKSLOTS_CHANGED", function()
  if Bank.IsReadable() then scheduleSnapshot() end
end)

VE.On("PLAYERBANKBAGSLOTS_CHANGED", function()
  if Bank.IsReadable() then scheduleSnapshot() end
end)

VE.On("BAG_UPDATE", function(_, bag)
  if Bank.IsReadable() and bag and (bag == BANK_CONTAINER or bag >= 5) then
    scheduleSnapshot()
  end
end)

VE.On("PLAYER_LOGOUT", function()
  if Bank.IsReadable() then pcall(Bank.Snapshot) end
end)

for _, ev in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
  "PLAYERBANKBAGSLOTS_CHANGED", "BAG_UPDATE", "PLAYER_LOGOUT" }) do
  pcall(VE.eventFrame.RegisterEvent, VE.eventFrame, ev)
end
