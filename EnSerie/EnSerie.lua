-- En série: while a batch craft runs, shows "<item> X sur Y · m:ss" above the player's cast bar.
-- The batch size comes from a hook on C_TradeSkillUI.CraftRecipe (the profession window and other addons
-- all go through it); the time left is the current cast's end plus one cast duration per craft still to go.

local isFrench = GetLocale() == "frFR"
local OF = isFrench and "sur" or "of"

local batch -- { recipeID, name, total, done, castSeconds, castEnd }

-- a small vanilla-style plate: dark tooltip background, gold-tinted border, the item in gold on the left,
-- "X sur Y · m:ss" in white on the right, and a slim bar for the whole batch's progress underneath
local plate = CreateFrame("Frame", "EnSeriePlate", UIParent, "BackdropTemplate")
plate:SetHeight(40)
plate:SetFrameStrata("HIGH")
plate:SetBackdrop({
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
plate:SetBackdropColor(0, 0, 0, 0.85)
plate:SetBackdropBorderColor(1, 0.82, 0, 1)
plate:Hide()

local detail = plate:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
detail:SetPoint("TOPRIGHT", -10, -8)

local title = plate:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("TOPLEFT", 10, -8)
title:SetPoint("RIGHT", detail, "LEFT", -8, 0)
title:SetJustifyH("LEFT")
title:SetWordWrap(false)

local progress = CreateFrame("StatusBar", nil, plate)
progress:SetPoint("BOTTOMLEFT", 9, 8)
progress:SetPoint("BOTTOMRIGHT", -9, 8)
progress:SetHeight(8)
progress:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
progress:SetStatusBarColor(1, 0.7, 0)
progress:SetMinMaxValues(0, 1)
local progressBg = progress:CreateTexture(nil, "BACKGROUND")
progressBg:SetAllPoints()
progressBg:SetColorTexture(0.15, 0.1, 0, 0.8)

local function anchorPlate()
	local bar = PlayerCastingBarFrame or CastingBarFrame
	plate:ClearAllPoints()
	if bar and bar:GetWidth() > 0 then
		plate:SetWidth(math.max(bar:GetWidth() + 24, 240))
		plate:SetPoint("BOTTOM", bar, "TOP", 0, 12)
	else
		plate:SetWidth(240)
		plate:SetPoint("CENTER", UIParent, "CENTER", 0, -150)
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
	plate:Hide()
end

local function refresh()
	if not batch then return end
	title:SetText(batch.name)
	local parts = {}
	if batch.total > 1 then -- "1 sur 1" says nothing: a single craft gets the name and the time only
		parts[#parts + 1] = string.format("%d %s %d", math.min(batch.done + 1, batch.total), OF, batch.total)
	end
	local left
	if batch.castSeconds and batch.castEnd then
		left = math.max(0, batch.castEnd - GetTime()) + batch.castSeconds * (batch.total - batch.done - 1)
	elseif batch.castSeconds then -- between two crafts
		left = batch.castSeconds * (batch.total - batch.done)
	end
	if left then
		parts[#parts + 1] = formatTime(left)
		progress:SetValue(1 - left / (batch.castSeconds * batch.total))
	else
		progress:SetValue(batch.done / batch.total)
	end
	detail:SetText(table.concat(parts, "  ·  "))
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
		if count < 1 then stop() return end
		batch = { recipeID = recipeID, name = outputName(recipeID), total = count, done = 0 }
		anchorPlate()
		refresh()
		plate:Show()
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
		batch.castSpellID = castSpellID
		idleSince = nil
		refresh()
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		if spellID ~= batch.recipeID and spellID ~= batch.castSpellID then return end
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
	refresh()
end)
