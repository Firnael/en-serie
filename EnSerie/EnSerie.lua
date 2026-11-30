-- En série: while a batch craft runs, shows "X sur Y · m:ss" under the player's cast bar (the cast bar
-- already names the item).
-- The batch size comes from a hook on C_TradeSkillUI.CraftRecipe (the profession window and other addons
-- all go through it); the time left is the current cast's end plus one cast duration per craft still to go.

local isFrench = GetLocale() == "frFR"
local OF = isFrench and "sur" or "of"

local batch -- { recipeID, total, done, castSeconds, castEnd }

-- "X sur Y · m:ss" as a second line of the box under the cast bar that holds the spell name: while it shows,
-- the plate covers that box with one twice as tall (same texture, same font, same width), hides the original
-- and writes the name back in its place, so both lines share a single background
local plate = CreateFrame("Frame", "EnSeriePlate", UIParent)
plate:SetHeight(18)
plate:SetFrameStrata("HIGH")
plate:Hide()

-- the box, in three slices: top and bottom edges keep the size they have in the cast bar's box, only the
-- middle stretches, so the borders don't look stretched
local slices = {}
for i = 1, 3 do
	slices[i] = plate:CreateTexture(nil, "BACKGROUND")
	slices[i]:SetColorTexture(0, 0, 0, 0.6) -- fallback when the cast bar has no text box to copy
end
slices[1]:SetPoint("TOPLEFT")
slices[1]:SetPoint("TOPRIGHT")
slices[3]:SetPoint("BOTTOMLEFT")
slices[3]:SetPoint("BOTTOMRIGHT")
slices[2]:SetPoint("TOPLEFT", slices[1], "BOTTOMLEFT")
slices[2]:SetPoint("BOTTOMRIGHT", slices[3], "TOPRIGHT")

local lineHeight = 18 -- height of one line: the part of the cast bar's name box that shows under the bar

local function sizeSlices(boxHeight) -- the cast bar's name box's full height, its edges' reference
	slices[1]:SetHeight(boxHeight / 3)
	slices[3]:SetHeight(boxHeight / 3)
end
sizeSlices(lineHeight)

local name = plate:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") -- the cast bar's, copied
name:Hide()

local detail = plate:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
detail:SetPoint("CENTER")

-- the whole batch's progress: a hairline along the bottom edge of the box, inside its border, in the
-- trade skill cast bar's blue, muted so the cast bar above stays the thing to look at
local progress = CreateFrame("StatusBar", nil, plate)
progress:SetPoint("BOTTOMLEFT", 5, 3)
progress:SetPoint("BOTTOMRIGHT", -5, 3)
progress:SetHeight(2)
progress:SetMinMaxValues(0, 1)
progress:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
progress:SetStatusBarColor(0.35, 0.65, 1, 0.75)
local track = progress:CreateTexture(nil, "BACKGROUND")
track:SetAllPoints()
track:SetColorTexture(0, 0, 0, 0.5)
progress:Hide()

-- when a batch ends, for whatever reason, the plate fades out instead of vanishing
local fade = plate:CreateAnimationGroup()
local fadeAlpha = fade:CreateAnimation("Alpha")
fadeAlpha:SetFromAlpha(1)
fadeAlpha:SetToAlpha(0)
fadeAlpha:SetDuration(0.5)
fade:SetScript("OnFinished", function()
	plate:Hide()
	plate:SetAlpha(1)
end)

local CAST_TEXT_BOX = "ui-castingbar-textbox" -- the default cast bar's name box, if it can't be read off the bar

local castBar -- the bar whose name box the plate stands in for, when it has one
local merged -- true when the plate covers the cast bar's name box instead of sitting on its own

-- the cast bar's name box and name, hidden while the plate draws them itself
local function hideBarName()
	if not merged then return end
	castBar.TextBorder:SetAlpha(0)
	if castBar.Text then castBar.Text:SetAlpha(0) end
end

local function restoreBarName()
	if not castBar then return end
	if castBar.TextBorder then castBar.TextBorder:SetAlpha(1) end
	if castBar.Text then castBar.Text:SetAlpha(1) end
end

plate:SetScript("OnShow", hideBarName)
plate:SetScript("OnHide", restoreBarName)

-- the texture file and its corners (left, right, top, bottom) the cast bar's name box is drawn with
local function boxTexture(border)
	local atlas = border and border.GetAtlas and border:GetAtlas()
	if (not atlas or atlas == "") and not (border and border.GetTexture and border:GetTexture()) then
		atlas = CAST_TEXT_BOX
	end
	if atlas and atlas ~= "" then
		local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
		local file = info and (info.file or info.filename)
		if file then
			return file, info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
		end
		return
	end
	local ulx, uly, _, _, _, _, lrx, lry = border:GetTexCoord()
	return border:GetTexture(), ulx, lrx, uly, lry
end

local styled
local function copyCastBarStyle(bar)
	if styled then return end
	styled = true
	local file, left, right, top, bottom = boxTexture(bar.TextBorder)
	if file then
		local third = (bottom - top) / 3
		for i, slice in ipairs(slices) do
			slice:SetTexture(file)
			slice:SetTexCoord(left, right, top + third * (i - 1), top + third * i)
			slice:SetVertexColor(1, 1, 1, 1)
		end
	end -- else keep the plain dark fallback
	local font = bar.Text and bar.Text:GetFontObject()
	if font then
		detail:SetFontObject(font)
		name:SetFontObject(font)
	elseif bar.Text then
		name:SetFont(bar.Text:GetFont())
	end
end

local function anchorPlate()
	restoreBarName()
	local bar = PlayerCastingBarFrame or CastingBarFrame
	castBar, merged = nil, false
	plate:ClearAllPoints()
	if bar and bar:GetWidth() > 0 then
		castBar = bar
		copyCastBarStyle(bar)
		plate:SetScale(bar:GetEffectiveScale() / UIParent:GetEffectiveScale()) -- follows Edit Mode's bar size
		-- in the bar's layer, just under it: windows then go in front of or behind both at once, and the box's
		-- top, which runs behind the bar like the name box it copies, stays hidden
		plate:SetFrameStrata(bar:GetFrameStrata())
		plate:SetFrameLevel(math.max(0, bar:GetFrameLevel() - 1))
		-- the hairline is a frame of its own: it doesn't follow the plate's layer by itself
		progress:SetFrameStrata(plate:GetFrameStrata())
		progress:SetFrameLevel(plate:GetFrameLevel() + 1)
		-- over the box holding the item name, same width, twice its height: the name on the first line, the
		-- batch on the second; under the bar itself when there's no such box
		local border = bar.TextBorder
		if border and border:IsShown() and border:GetWidth() > 0 then
			local boxHeight = border:GetHeight()
			-- the name box starts behind the bar: only what's below the bar's bottom edge makes a line
			local hidden = 0
			local boxTop, barBottom = border:GetTop(), bar:GetBottom()
			if boxTop and barBottom then
				hidden = math.min(math.max(0, boxTop - barBottom), boxHeight / 2)
			end
			-- and never tighter than the text needs, with some air around it
			local _, fontSize = detail:GetFont()
			lineHeight = math.max(boxHeight - hidden, (fontSize or 12) + 10)
			plate:SetPoint("TOPLEFT", border, "TOPLEFT", 0, 0)
			plate:SetPoint("TOPRIGHT", border, "TOPRIGHT", 0, 0)
			plate:SetHeight(hidden + lineHeight * 2 - 4) -- the two lines a little closer than two full boxes
			merged = true
			-- the middle of the first visible line, where the hidden name sat
			name:ClearAllPoints()
			name:SetPoint("CENTER", plate, "TOP", 0, -(hidden + lineHeight / 2))
			name:SetWidth(border:GetWidth() - 10)
			name:SetWordWrap(false)
			sizeSlices(boxHeight)
		else
			lineHeight = math.max(18, (select(2, detail:GetFont()) or 12) + 10)
			plate:SetPoint("TOP", bar, "BOTTOM", 0, -2)
			plate:SetHeight(lineHeight)
			sizeSlices(lineHeight)
		end
	else
		lineHeight = math.max(18, (select(2, detail:GetFont()) or 12) + 10)
		plate:SetFrameStrata("HIGH")
		progress:SetFrameStrata("HIGH")
		progress:SetFrameLevel(plate:GetFrameLevel() + 1)
		plate:SetPoint("CENTER", UIParent, "CENTER", 0, -150)
		plate:SetHeight(lineHeight)
		sizeSlices(lineHeight)
	end
	name:SetShown(merged)
	if plate:IsShown() then hideBarName() end
end

local function formatTime(seconds)
	seconds = math.max(0, math.ceil(seconds))
	if seconds >= 3600 then
		return string.format("%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
	end
	return string.format("%d:%02d", seconds / 60, seconds % 60)
end

local idleSince -- after a craft lands, the next one should start almost at once; if not, the batch was stopped

local function stop(completed)
	batch = nil
	idleSince = nil
	if plate:IsShown() then
		if not fade:IsPlaying() then
			if completed then progress:SetValue(1) end
			fade:Play()
		end
	end
end

-- another cast takes the bar: the plate goes at once and the bar gets its own name back
local function clear()
	batch = nil
	idleSince = nil
	fade:Stop()
	plate:Hide()
	plate:SetAlpha(1)
	restoreBarName()
end

local function refresh()
	if not batch then return end
	local parts = {}
	if batch.total > 1 then -- "1 sur 1" says nothing: a single craft gets the time only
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
	end
	detail:SetText(table.concat(parts, "  ·  "))
	-- a single craft's progress is already the cast bar's: the hairline is for batches only
	local lift = 0
	if batch.total > 1 then
		local current = 0
		if batch.castSeconds and batch.castEnd and batch.castSeconds > 0 then
			current = 1 - math.max(0, batch.castEnd - GetTime()) / batch.castSeconds
		end
		progress:SetValue(math.min(1, (batch.done + math.max(0, current)) / batch.total))
		progress:Show()
		lift = 3 -- leave the hairline some room
	else
		progress:Hide()
	end
	detail:SetPoint("CENTER", plate, "BOTTOM", 0, lineHeight / 2 + lift) -- middle of the last line
	if not merged then
		plate:SetWidth(math.max(detail:GetStringWidth() + 40, 80))
	end
	plate:SetShown(#parts > 0)
end

if C_TradeSkillUI and C_TradeSkillUI.CraftRecipe then
	hooksecurefunc(C_TradeSkillUI, "CraftRecipe", function(recipeID, count)
		count = tonumber(count) or 1
		if count < 1 then stop() return end
		batch = { recipeID = recipeID, total = count, done = 0 }
		-- the recipe's name until the first cast gives the spell's, the one the cast bar shows
		local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
		name:SetText(info and info.name or "")
		idleSince = GetTime() -- a craft that can't start (bags full, missing reagents...) never sends START
		fade:Stop()
		plate:SetAlpha(1)
		anchorPlate()
		refresh()
	end)
end

local frame = CreateFrame("Frame")
frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED_QUIET", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")

frame:SetScript("OnEvent", function(_, event, _, _, spellID)
	if event == "UNIT_SPELLCAST_CHANNEL_START" then -- never a craft
		clear()
		return
	end
	if event == "UNIT_SPELLCAST_START" then
		local spellName, _, _, startMS, endMS, isTradeSkill, _, _, castSpellID = UnitCastingInfo("player")
		if not batch or not spellName or not isTradeSkill then
			clear()
			return
		end
		name:SetText(spellName)
		anchorPlate() -- the bar is laid out now, so how far its name box runs behind it can be measured
		batch.castSeconds = (endMS - startMS) / 1000
		batch.castEnd = endMS / 1000
		batch.castSpellID = castSpellID
		idleSince = nil
		refresh()
		return
	end
	if not batch then return end
	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		if spellID ~= batch.recipeID and spellID ~= batch.castSpellID then return end
		batch.done = batch.done + 1
		batch.castEnd = nil
		if batch.done >= batch.total then stop(true) return end
		idleSince = GetTime()
		refresh()
	elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
		stop()
	elseif spellID == batch.recipeID or spellID == batch.castSpellID then -- FAILED: bags full, for instance
		-- a second click while the craft is casting also fails ("another action is in progress"): ignore it
		if not UnitCastingInfo("player") then
			stop()
		end
	end
end)

frame:SetScript("OnUpdate", function()
	if not batch then return end
	local now = GetTime()
	-- no next cast within 2 s, or a cast that ended over a second ago without landing nor failing
	if (idleSince and now - idleSince > 2) or (batch.castEnd and now - batch.castEnd > 1) then
		stop()
		return
	end
	refresh()
end)
