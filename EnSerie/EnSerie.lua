-- En série: while a batch craft runs, shows "<item> X sur Y · m:ss" above the player's cast bar.
-- The batch size comes from a hook on C_TradeSkillUI.CraftRecipe (the profession window and other addons
-- all go through it); the time left is the current cast's end plus one cast duration per craft still to go.

local isFrench = GetLocale() == "frFR"
local OF = isFrench and "sur" or "of"

local batch -- { recipeID, name, total, done, castSeconds, castEnd }

local text = UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
text:Hide()

local function anchorText()
	local bar = PlayerCastingBarFrame or CastingBarFrame
	text:ClearAllPoints()
	if bar then
		text:SetPoint("BOTTOM", bar, "TOP", 0, 14)
	else
		text:SetPoint("CENTER", UIParent, "CENTER", 0, -150)
	end
end

local function formatTime(seconds)
	seconds = math.max(0, math.ceil(seconds))
	if seconds >= 3600 then
		return string.format("%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
	end
	return string.format("%d:%02d", seconds / 60, seconds % 60)
end

local function stop()
	batch = nil
	text:Hide()
end

local function refresh()
	if not batch then return end
	local current = math.min(batch.done + 1, batch.total)
	local line = string.format("%s  %d %s %d", batch.name, current, OF, batch.total)
	if batch.castSeconds and batch.castEnd then
		local left = (batch.castEnd - GetTime()) + batch.castSeconds * (batch.total - batch.done - 1)
		line = line .. "  ·  " .. formatTime(left)
	end
	text:SetText(line)
end

local function outputName(recipeID)
	local T = C_TradeSkillUI
	local schematic = T.GetRecipeSchematic and T.GetRecipeSchematic(recipeID, false)
	local itemID = schematic and schematic.outputItemID
	local name = itemID and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	if name then return name end
	local info = T.GetRecipeInfo and T.GetRecipeInfo(recipeID)
	return (info and info.name) or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(recipeID)) or "?"
end

if C_TradeSkillUI and C_TradeSkillUI.CraftRecipe then
	hooksecurefunc(C_TradeSkillUI, "CraftRecipe", function(recipeID, count)
		count = tonumber(count) or 1
		if count < 2 then stop() return end -- a single craft: the cast bar says it all
		batch = { recipeID = recipeID, name = outputName(recipeID), total = count, done = 0 }
		anchorText()
		refresh()
		text:Show()
	end)
end

local frame = CreateFrame("Frame")
frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")

local idleSince -- after a craft lands, the next one should start almost at once; if not, the batch was stopped

frame:SetScript("OnEvent", function(_, event, _, _, spellID)
	if not batch then return end
	if event == "UNIT_SPELLCAST_START" then
		local name, _, _, startMS, endMS, isTradeSkill, _, _, castSpellID = UnitCastingInfo("player")
		if not name or not isTradeSkill then return end
		batch.castSeconds = (endMS - startMS) / 1000
		batch.castEnd = endMS / 1000
		idleSince = nil
		refresh()
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		if spellID ~= batch.recipeID and not batch.castEnd then return end
		batch.done = batch.done + 1
		batch.castEnd = nil
		if batch.done >= batch.total then stop() return end
		idleSince = GetTime()
		refresh()
	elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
		stop()
	end
end)

frame:SetScript("OnUpdate", function()
	if not batch then return end
	if idleSince and GetTime() - idleSince > 2 then
		idleSince = nil
		stop()
		return
	end
	if batch.castEnd then
		-- between crafts, keep counting down from where the last cast ended
		refresh()
	elseif batch.castSeconds then
		local left = batch.castSeconds * (batch.total - batch.done)
		text:SetText(string.format("%s  %d %s %d  ·  %s", batch.name, batch.done + 1, OF, batch.total, formatTime(left)))
	end
end)
