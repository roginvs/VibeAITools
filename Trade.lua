-- VibeProf - Trade skill window adapter
-- Reading recipe indices from the open profession window.

local VP = _G.VibeProf
local TR = {}
VP.Trade = TR

function TR.IsOpen()
  return TradeSkillFrame and TradeSkillFrame.IsShown and TradeSkillFrame:IsShown() and true or false
end

function TR.SpellFromLink(link)
  if type(link) ~= "string" then return nil end
  return tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)")))
end

-- Call fn(index, spell, name, kind, numAvailable) for each recipe row.
function TR.EachRecipe(fn)
  local n = tonumber((VP.Safe(GetNumTradeSkills))) or 0
  for i = 1, n do
    local name, kind, avail = VP.Safe(GetTradeSkillInfo, i)
    if kind ~= "header" and kind ~= "subheader" then
      fn(i, TR.SpellFromLink(VP.Safe(GetTradeSkillRecipeLink, i)), name, kind, tonumber(avail) or 0)
    end
  end
end

-- Index, colour, available for a spell in the open window.
function TR.FindSpell(spell)
  local found, colour, avail
  TR.EachRecipe(function(i, s, _, kind, a)
    if not found and s == spell then found, colour, avail = i, kind, a end
  end)
  return found, colour, avail
end

-- Index and available by recipe name (fallback when the link has no spell id).
function TR.FindName(recipeName)
  local found, avail
  TR.EachRecipe(function(i, _, name, _, a)
    if not found and name == recipeName then found, avail = i, a end
  end)
  return found, avail
end
