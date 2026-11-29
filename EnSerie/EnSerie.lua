-- En série: while a batch craft runs, shows "X sur Y · m:ss" under the player's cast bar (the cast bar
-- already names the item).
-- The batch size comes from a hook on C_TradeSkillUI.CraftRecipe (the profession window and other addons
-- all go through it); the time left is the current cast's end plus one cast duration per craft still to go.

local isFrench = GetLocale() == "frFR"
local OF = isFrench and "sur" or "of"

local batch -- { recipeID, total, done, castSeconds, castEnd }

-- "X sur Y · m:ss" in a small box that copies the one under the cast bar holding the spell name (same
-- texture, same font, same width), stacked right under it so it reads as part of the default UI
local plate = CreateFrame("Frame", "EnSeriePlate", UIParent)
plate:SetHeight(18)
plate:SetFrameStrata("HIGH")
plate:Hide()

local box = plate:CreateTexture(nil, "BACKGROUND")
box:SetAllPoints()
box:SetColorTexture(0, 0, 0, 0.6) -- fallback when the cast bar has no text box to copy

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

local fixedWidth -- true when the plate takes the name box's width instead of its text's

local styled
local function copyCastBarStyle(bar)
	if styled then return end
	styled = true
	local border = bar.TextBorder
	local atlas = border and border.GetAtlas and border:GetAtlas()
	if atlas and atlas ~= "" then
		box:SetAtlas(atlas)
	elseif border and border.GetTexture and border:GetTexture() then
		box:SetTexture(border:GetTexture())
		box:SetTexCoord(border:GetTexCoord())
	elseif C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(CAST_TEXT_BOX) then
		box:SetAtlas(CAST_TEXT_BOX)
	else
		return -- keep the plain dark fallback
	end
	box:SetVertexColor(1, 1, 1, 1)
	local font = bar.Text and bar.Text:GetFontObject()
	if font then detail:SetFontObject(font) end
end

local function anchorPlate()
	local bar = PlayerCastingBarFrame or CastingBarFrame
	plate:ClearAllPoints()
	if bar and bar:GetWidth() > 0 then
		copyCastBarStyle(bar)
		plate:SetScale(bar:GetEffectiveScale() / UIParent:GetEffectiveScale()) -- follows Edit Mode's bar size
		-- right under the box holding the item name, same width and height, so it reads as a second line
		-- of that box; under the bar itself when there's none
		local border = bar.TextBorder
		if border and border:IsShown() and border:GetWidth() > 0 then
			plate:SetPoint("TOPLEFT", border, "BOTTOMLEFT", 0, 0)
			plate:SetPoint("TOPRIGHT", border, "BOTTOMRIGHT", 0, 0)
			plate:SetHeight(border:GetHeight())
			fixedWidth = true
		else
			plate:SetPoint("TOP", bar, "BOTTOM", 0, -2)
			fixedWidth = false
		end
	else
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
	if batch.total > 1 then
		local current = 0
		if batch.castSeconds and batch.castEnd and batch.castSeconds > 0 then
			current = 1 - math.max(0, batch.castEnd - GetTime()) / batch.castSeconds
		end
		progress:SetValue(math.min(1, (batch.done + math.max(0, current)) / batch.total))
		progress:Show()
		detail:SetPoint("CENTER", 0, 1) -- leave the hairline some room
	else
		progress:Hide()
		detail:SetPoint("CENTER")
	end
	if not fixedWidth then
		plate:SetWidth(math.max(detail:GetStringWidth() + 40, 80))
	end
	plate:SetShown(#parts > 0)
end

if C_TradeSkillUI and C_TradeSkillUI.CraftRecipe then
	hooksecurefunc(C_TradeSkillUI, "CraftRecipe", function(recipeID, count)
		count = tonumber(count) or 1
		if count < 1 then stop() return end
		batch = { recipeID = recipeID, total = count, done = 0 }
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
