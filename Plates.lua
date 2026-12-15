local _, ns = ...

-- FFXIV-style enemy nameplates in XIVTarget's look (FrogLib's Gauge): the name centred on its own row,
-- level and health under the gauge's ends (or over: belowBar), the cast a thinner line underneath; your
-- target stands out, the others dim. FrogLib's Plates engine takes the plates over (Blizzard's cast bar and
-- debuffs kept and moved round ours, as FrogPlates does); values secret in combat only go to widgets.
-- Party plates (plate.friend, "Party plates" on): your party and raid members in the same look, in FFXIV's
-- party green or their class colour. No cast line or debuffs on them, as FFXIV shows party casts in its
-- party list, not over heads; Blizzard's cast bar and buffs stay put out of sight, so a plate goes back to
-- Blizzard cleanly when its player leaves your group. No threat, quest "!", execute, tapped grey or combo
-- points either: those are about enemies.
-- Friendly names (plate.nameOnly, "Friendly names" on): every other friendly plate, NPC or player, as
-- its name alone in our font, where the gauge would be, and its raid mark. No gauge or other text. With
-- "With a health bar" on (friendBar) they're drawn as party plates are instead (see Bare).

local Plates = {}
ns.Plates = Plates

local Engine = FrogLib.Plates
local Combo = FrogLib.Combo
local combo -- your combo points: one row, on your target's plate (rogues; druids in cat form)
local Color, Unit, Icons = FrogLib.Color, FrogLib.Unit, FrogLib.Icons
local QUEST_ICON = "Interface\\GossipFrame\\AvailableQuestIcon" -- the yellow "!"
-- Rares and elites: Blizzard's own nameplate icons (a silver star for a rare, a silver dragon for a
-- rare elite, a gold one for an elite or a boss).
local RANK = {
    rare = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Star",
    rareelite = "nameplates-icon-elite-silver",
    elite = "nameplates-icon-elite-gold",
    worldboss = "nameplates-icon-elite-gold",
}

-- "reaction": plain hostile red / neutral yellow, tapped grey, players in their class colour (in battlegrounds too,
-- where the game hides it: hidden, see UpdateColour).
local REACTION = {
    tapped = { r = 0.55, g = 0.55, b = 0.55 }, class = true, hidden = true,
    hostile = { r = 0.90, g = 0.32, b = 0.25 }, neutral = { r = 0.95, g = 0.85, b = 0.35 },
    friendly = { r = 0.95, g = 0.85, b = 0.35 }, fallback = { r = 0.90, g = 0.32, b = 0.25 },
}

-- The text "by hostility" (textColor "reaction"): hostile red, neutral yellow, a little lighter
-- than the gauge's so it reads over the world; tapped grey comes first (see Tapped).
local HOSTILITY = {
    hostile = { r = 1, g = 0.45, b = 0.38 }, neutral = { r = 1, g = 0.9, b = 0.45 },
    friendly = { r = 0.55, g = 0.9, b = 0.55 }, fallback = { r = 1, g = 0.45, b = 0.38 },
}
-- A friendly name's (friendColor "reaction"): players in their class colour, the rest by hostility.
local FRIENDLY = {
    class = true, hostile = HOSTILITY.hostile, neutral = HOSTILITY.neutral,
    friendly = HOSTILITY.friendly, fallback = HOSTILITY.friendly,
}

-- Someone else got the first hit (tapGrey): its loot and credit aren't yours. May be secret in
-- combat; then it isn't grey.
local function Tapped(unit)
    return ns.db.tapGrey and FrogLib.Safe(UnitIsTapDenied(unit)) == true
end

-- Tapped grey first, then threat (while you're on its list and threat colours are on), then
-- FFXIV's colours or the plain reaction ones; true after r, g, b for a player's hidden class colour (secret).
local function Colour(unit)
    local db = ns.db
    if Tapped(unit) then
        local tapped = db.colors.tapped
        return tapped.r, tapped.g, tapped.b
    end
    if db.threat then
        local r, g, b = Engine.ThreatColour(unit, db.colors, db.role)
        if r then return r, g, b end
    end
    if db.colorMode == "xiv" then return Color.XIVUnit(unit) end
    return Color.Unit(unit, REACTION)
end

-- A party plate's (and a friendly one's with a health bar): FFXIV's party green (XIVPlayer's HP colour,
-- colors.party), or a player's class colour (NPCs have classes too, but stay green).
local function PartyColour(unit)
    local db = ns.db
    if db.partyColor == "class" and FrogLib.Safe(UnitIsPlayer(unit)) == true then
        local _, class = UnitClass(unit)
        local r, g, b = Color.Class(class)
        if r then return r, g, b end
    end
    local party = db.colors.party
    return party.r, party.g, party.b
end

-- A friendly plate outside your group shown as its name alone; with friendBar it's a party plate's look.
local function Bare(plate) return plate.nameOnly and not ns.db.friendBar end

-- How far above the gauge the text over it sits.
local function Lift(db) return db.style == "framed" and 4 or 2 end
-- Each text's size (db.texts[key].size; 0: the shared size, the cast's for the cast's texts)
-- and its nudge (x right, y up).
local function Size(db, key)
    local size = db.texts[key].size
    if size and size > 0 then return size end
    return (key == "castName" or key == "castTime") and db.castTextSize or db.textSize
end
local function Nudge(db, key)
    local settings = db.texts[key]
    return settings.x or 0, settings.y or 0
end
-- The name's row, and the level and health's (the taller of the two).
local function NameRow(db) return Size(db, "name") + 4 end
local function DetailRow(db) return math.max(Size(db, "left"), Size(db, "right")) + 4 end
-- How far the text over the gauge reaches: the name's row, and the level and health's unless
-- they're under it.
local function TextOver(db)
    return (db.nameRow and NameRow(db) or 0) + (db.belowBar and 0 or DetailRow(db))
end
-- Your combo points sit right under your target's gauge: this much room there, 0 elsewhere.
local function ComboRoom(plate) return plate and plate.comboRoom or 0 end
-- How far under the gauge the cast line starts: past the combo points, and the level and health
-- when they're there.
local function CastDrop(db, plate)
    return db.castGap + ComboRoom(plate) + (db.belowBar and (Lift(db) + DetailRow(db)) or 0)
end
-- How far before the gauge's left end crowd control sits (the threat text has the right end): past the target
-- chevron, the raid mark's room, and the rare / elite icon's when it's beside the gauge rather than after the name.
local function ControlGap(db)
    local gap = 8 + db.textSize
    if db.raidMarks then gap = gap + db.markSize end
    if not db.nameRow and db.rankIcon ~= "off" then gap = gap + 4 + db.rankSize end
    return gap
end

local function Text(parent, justify)
    local text = FrogLib.Text.Shadowed(parent)
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    return text
end

------------------------------------------------------------------------------
-- Building (plate: the engine's frame over Blizzard's, with plate.base and plate.slot)
------------------------------------------------------------------------------

local function Create(plate)
    local gauge = FrogLib.Gauge.New(plate)
    plate.gauge, plate.bar = gauge, gauge.bar
    -- Execute range: the fill again in the execute colour, over it (see UpdateExecute).
    plate.execute = gauge.bar:CreateTexture(nil, "ARTWORK", nil, 6)
    plate.execute:Hide()
    local words = CreateFrame("Frame", nil, plate)
    words:SetAllPoints(gauge.bar)
    words:SetFrameLevel(gauge.bar:GetFrameLevel() + 4)
    plate.name = Text(words, "CENTER")
    plate.left = Text(words, "LEFT")
    plate.right = Text(words, "RIGHT")
    plate.threat = Text(words, "LEFT")
    -- The raid mark: an icon written into text, since which mark it is can be secret in combat.
    plate.mark = words:CreateFontString(nil, "OVERLAY")
    plate.mark:SetFont(STANDARD_TEXT_FONT, 12, "")
    plate.mark:Hide()
    plate.quest = words:CreateTexture(nil, "OVERLAY")
    plate.quest:SetTexture(QUEST_ICON)
    plate.quest:Hide()
    plate.rank = words:CreateTexture(nil, "OVERLAY")
    plate.rank:Hide()
    -- Your target: gold chevrons either side of the gauge, as FFXIV links a target.
    plate.chevronLeft = Text(words, "RIGHT")
    plate.chevronLeft:SetText(">")
    plate.chevronRight = Text(words, "LEFT")
    plate.chevronRight:SetText("<")
    plate.chevronLeft:Hide()
    plate.chevronRight:Hide()
    -- Where a click on the plate lands (the engine hands it to the game, see skin.clickArea): an empty region round
    -- the gauge and its name, placed in Layout.
    plate.click = plate:CreateTexture()
    -- Where crowd control ends, before the gauge (placed in Layout): an empty region of ours, so Blizzard's list
    -- held to it follows this plate's scale.
    plate.controlSpot = plate:CreateTexture()
    plate.controlSpot:SetSize(1, 1)
end

------------------------------------------------------------------------------
-- Casts: Blizzard's cast bar thinned to a line under the gauge (its border, icon and target name out of
-- sight, spell name and time under its ends in our font). Casts you can't interrupt: our fill over
-- Blizzard's in their colour, following Blizzard's own "can't interrupt" state (the engine passes it on).
------------------------------------------------------------------------------

local casts = {} -- Blizzard cast bar -> our fill over it

-- The fill sits on a frame of its own over the cast bar, and that frame is shown or hidden: the game sets it from a
-- secret yes/no (SetAlphaFromBoolean), which draws nothing on a texture (EllesmereUI). The spell name and time sit
-- under the bar, clear of it.
local function CastFill(cast)
    local fill = casts[cast]
    if not fill then
        local holder = CreateFrame("Frame", nil, cast)
        holder:SetAllPoints(cast)
        holder:SetFrameLevel(cast:GetFrameLevel() + 1)
        holder:SetAlpha(0)
        fill = holder:CreateTexture(nil, "ARTWORK", nil, 7)
        fill.holder = holder
        casts[cast] = fill
    end
    return fill
end

function Plates:CastShield(_, cast, shown, ours)
    local db = ns.db
    local on = ours and db.enabled and db.castBar
    if cast.BorderShield then cast.BorderShield:SetAlpha(on and 0 or 1) end
    Engine.AlphaFrom(CastFill(cast).holder, shown, on and db.castColor)
end

local function LayoutCast(plate, db)
    local unitFrame = plate.uf
    local cast = Engine.BlizzardCast(unitFrame)
    if not cast then return end
    cast:SetIgnoreParentAlpha(db.castBar)
    if not db.castBar then return end
    local scale = db.scale or 1
    cast:ClearAllPoints()
    cast:SetPoint("TOPLEFT", plate.bar, "BOTTOMLEFT", 0, -CastDrop(db, plate) * scale)
    cast:SetPoint("TOPRIGHT", plate.bar, "BOTTOMRIGHT", 0, -CastDrop(db, plate) * scale)
    cast:SetHeight(db.castHeight * scale)
    for _, key in ipairs(Engine.CAST_EXTRAS) do
        if cast[key] then cast[key]:SetAlpha(0) end
    end
    if cast.Icon then cast.Icon:SetAlpha(0) end
    if cast.Text then
        local x, y = Nudge(db, "castName")
        ns.Media:SetFont(cast.Text, db.font, Size(db, "castName") * scale, db.outline)
        cast.Text:ClearAllPoints()
        cast.Text:SetPoint("TOPRIGHT", cast, "BOTTOMRIGHT", x * scale, (y - 2) * scale)
        cast.Text:SetJustifyH("RIGHT")
    end
    local time = Engine.CastParts(cast).time
    if time then
        time:SetShown(db.castTime and true or false)
        local x, y = Nudge(db, "castTime")
        ns.Media:SetFont(time, db.font, Size(db, "castTime") * scale, db.outline)
        time:ClearAllPoints()
        time:SetPoint("TOPLEFT", cast, "BOTTOMLEFT", x * scale, (y - 2) * scale)
    end
    local color = db.colors.uninterruptible
    local fill = CastFill(cast)
    Engine.OverFill(fill, cast)
    fill:SetTexture(FrogLib.Media.Usable(db.texture) and db.texture or "Interface\\Buttons\\WHITE8X8")
    fill:SetVertexColor(color.r, color.g, color.b)
    -- The last shield state Blizzard set, put back now the plate is ours. It may be secret, so
    -- it's only handed on, never tested ("seen and last or false" would test it).
    local parts = Engine.CastParts(cast)
    if parts.seen then
        Plates:CastShield(unitFrame, cast, parts.last, true)
    else
        Plates:CastShield(unitFrame, cast, false, true)
    end
end

------------------------------------------------------------------------------
-- Layout
------------------------------------------------------------------------------

function Plates:Layout(plate)
    local db = ns.db
    Engine.PlaceSlot(plate)
    local gauge, bar = plate.gauge, plate.bar
    bar:ClearAllPoints()
    if db.width > 0 then
        bar:SetPoint("CENTER", plate.slot, "CENTER")
        bar:SetWidth(db.width)
    else
        bar:SetPoint("LEFT", plate.slot, "LEFT")
        bar:SetPoint("RIGHT", plate.slot, "RIGHT")
    end
    -- The game dims a plate whose enemy is behind terrain or far off; without gameFade ours keeps
    -- its own opacity, like the cast bar and debuffs do.
    plate:SetIgnoreParentAlpha(not db.gameFade)
    -- A name plate: the bar hidden, only placed (the name sits where it would be); none of the gauge's styling.
    bar:SetShown(not Bare(plate))
    if Bare(plate) then
        self:LayoutName(plate)
        return
    end
    gauge:SetStyle(db.style)
    plate.gaugeHeight = db.height + (plate.isTarget and 1 or 0) -- your target's a pixel thicker
    gauge:SetHeight(plate.gaugeHeight)
    gauge:SetTexture(db.texture)
    Engine.OverFill(plate.execute, bar)
    plate.execute:SetTexture(db.texture)
    local execute = db.colors.execute
    plate.execute:SetVertexColor(execute.r, execute.g, execute.b)

    -- The name through a font family, so names in other scripts draw.
    ns.Media:SetNameFont(plate.name, db.font, Size(db, "name"), db.outline)
    for _, key in ipairs({ "left", "right", "threat" }) do
        ns.Media:SetFont(plate[key], db.font, Size(db, key), db.outline)
    end
    -- The name's font object resets its colour, and once a hidden class colour has been on it the colour can't be
    -- read back to put back (see UpdateColour): coloured again here, as some layouts (combo room, Blizzard's own
    -- updates) have no colour update after them.
    if plate.unit then self:UpdateColour(plate) end
    local targetColor = db.colors.target
    for _, chevron in ipairs({ plate.chevronLeft, plate.chevronRight }) do
        ns.Media:SetFont(chevron, db.font, db.textSize + 2, db.outline)
        chevron:SetTextColor(targetColor.r, targetColor.g, targetColor.b)
    end
    local lift = Lift(db)
    plate.right:ClearAllPoints()
    local rightX, rightY = Nudge(db, "right")
    if db.belowBar then
        plate.right:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", -1 + rightX, -lift - ComboRoom(plate) + rightY)
    else
        plate.right:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", -1 + rightX, lift + rightY)
    end
    plate.chevronLeft:ClearAllPoints()
    plate.chevronLeft:SetPoint("RIGHT", bar, "LEFT", -4, 0)
    plate.chevronRight:ClearAllPoints()
    plate.chevronRight:SetPoint("LEFT", bar, "RIGHT", 4, 0)
    plate.mark:ClearAllPoints()
    plate.mark:SetPoint("RIGHT", bar, "LEFT", -4 - db.textSize, 0)
    -- The rare / elite icon: right after the name on its own row; otherwise before the gauge,
    -- past the raid mark.
    plate.rank:SetSize(db.rankSize, db.rankSize)
    plate.rank:ClearAllPoints()
    if db.nameRow then
        plate.rank:SetPoint("LEFT", plate.name, "RIGHT", 2, 0)
    else
        plate.rank:SetPoint("RIGHT", bar, "LEFT", -8 - db.textSize - (db.raidMarks and db.markSize or 0), 0)
    end
    plate.threat:ClearAllPoints()
    local threatX, threatY = Nudge(db, "threat")
    plate.threat:SetPoint("LEFT", bar, "RIGHT", 6 + db.textSize + threatX, threatY)
    -- The click area: the gauge's length and a bit past its ends, as Blizzard's goes round its own bar, from the name
    -- on its own row (or a little over the gauge) to a little under it.
    local pad = math.max(6, db.height)
    local click = plate.click
    click:ClearAllPoints()
    click:SetPoint("LEFT", bar, "LEFT", -10, 0)
    click:SetPoint("RIGHT", bar, "RIGHT", 10, 0)
    if db.nameRow then click:SetPoint("TOP", plate.name, "TOP", 0, 2) else click:SetPoint("TOP", bar, "TOP", 0, pad) end
    click:SetPoint("BOTTOM", bar, "BOTTOM", 0, -pad)
    plate.questShown = nil -- the "!" and the text beside it placed again
    self:UpdateQuest(plate)
    if plate.friend then return end

    LayoutCast(plate, db)
    -- Your debuffs over the name (in Blizzard's units, unscaled by the plate), crowd control before the gauge's left
    -- end (at our own region, scaled with the plate).
    local scale = db.scale or 1
    local over = lift + TextOver(db) + 2
    plate.controlSpot:ClearAllPoints()
    plate.controlSpot:SetPoint("RIGHT", bar, "LEFT", -ControlGap(db), 0)
    Engine.PlaceAuras(plate.uf, bar, db.auras and true or false, over * scale, false, nil, plate.controlSpot)
end

-- A friendly name plate: the name alone in its own size, centred where the gauge would be (hidden),
-- the raid mark before it. The enemy parts hidden, in case the plate showed an enemy last.
function Plates:LayoutName(plate)
    local db = ns.db
    plate.looked = nil -- its target look set again (see TargetOne)
    plate.quest:Hide()
    plate.threat:Hide()
    plate.rank:Hide()
    plate.chevronLeft:Hide()
    plate.chevronRight:Hide()
    plate.left:SetText("")
    plate.right:SetText("")
    ns.Media:SetNameFont(plate.name, db.font, Size(db, "friend"), db.outline)
    if plate.unit then self:NameColour(plate) end -- as in Layout: the font object reset it
    local x, y = Nudge(db, "friend")
    plate.name:ClearAllPoints()
    plate.name:SetPoint("CENTER", plate.bar, "CENTER", x, y)
    plate.questShown = nil -- the name moved: placed again if it's an enemy's next
    plate.mark:ClearAllPoints()
    plate.mark:SetPoint("RIGHT", plate.name, "LEFT", -4, 0)
end

------------------------------------------------------------------------------
-- Filling it in
------------------------------------------------------------------------------

local textOptions = {}

function Plates:UpdateText(plate)
    local db = ns.db
    textOptions.levelColor = db.levelColor
    textOptions.classColor = true
    if Bare(plate) then
        Unit.SetText(plate.name, "name", plate.unit, textOptions)
        return
    end
    Unit.SetText(plate.name, db.nameRow and db.text.name or "", plate.unit, textOptions)
    Unit.SetText(plate.left, db.text.left, plate.unit, textOptions)
    Unit.SetText(plate.right, db.text.right, plate.unit, textOptions)
end

function Plates:UpdateHealth(plate)
    plate.gauge:SetValues(UnitHealth(plate.unit), UnitHealthMax(plate.unit), not ns.db.smooth)
    self:UpdateText(plate)
    self:UpdateExecute(plate)
end

function Plates:UpdateExecute(plate)
    local below = not plate.friend and ns.db.execute and Engine.ExecuteBelow()
    if not below then
        plate.execute:Hide()
        return
    end
    plate.execute:SetAlpha(Engine.ExecuteAlpha(plate.unit, below))
    plate.execute:Show()
end

-- The gauge's colour, and the text in a light version of it as FFXIV prints it, by hostility
-- (whatever the gauge shows for threat), or white. Your target's text in the target colour.
-- A class colour the game hides (hidden: battlegrounds) only goes to setters, never tested or lightened: the text
-- takes it as it is.
function Plates:UpdateColour(plate)
    if Bare(plate) then
        self:NameColour(plate)
        return
    end
    local r, g, b, hidden
    if plate.friend then
        r, g, b = PartyColour(plate.unit)
    else
        r, g, b, hidden = Colour(plate.unit)
        if not (hidden or r) then r, g, b = 0.9, 0.32, 0.25 end
    end
    if hidden then
        plate.gauge:SetHiddenColor(r, g, b)
    else
        plate.gauge:SetColor(r, g, b)
    end
    local db = ns.db
    local textR, textG, textB = 1, 1, 1
    if plate.isTarget and db.targetText then
        local target = db.colors.target
        textR, textG, textB = target.r, target.g, target.b
    elseif db.textColor == "reaction" then
        if not plate.friend and Tapped(plate.unit) then
            textR, textG, textB = Color.Lighten(r, g, b, 0.3)
        else
            textR, textG, textB = Color.Unit(plate.unit, HOSTILITY)
        end
    elseif db.textColor == "gauge" then
        if hidden then
            textR, textG, textB = r, g, b
        else
            textR, textG, textB = Color.Lighten(r, g, b, 0.55)
        end
    end
    plate.name:SetTextColor(textR, textG, textB)
    plate.left:SetTextColor(textR, textG, textB)
    plate.right:SetTextColor(textR, textG, textB)
end

-- A friendly name: the target colour on your target, otherwise players in their class colour and the
-- rest by hostility (friendColor "reaction"), or white.
function Plates:NameColour(plate)
    local db = ns.db
    local r, g, b = 1, 1, 1
    if plate.isTarget and db.targetText then
        local target = db.colors.target
        r, g, b = target.r, target.g, target.b
    elseif db.friendColor == "reaction" then
        r, g, b = Color.Unit(plate.unit, FRIENDLY)
    end
    plate.name:SetTextColor(r, g, b)
end

function Plates:UpdateThreat(plate)
    local db = ns.db
    local shown = db.threatText and Engine.ThreatText(plate.threat, plate.unit, db.colors)
    plate.threat:SetShown(shown and true or false)
end

function Plates:UpdateMark(plate)
    local db = ns.db
    plate.mark:SetShown(db.raidMarks and Icons.RaidMark(plate.mark, plate.unit, db.markSize) or false)
end

-- The rare / elite icon (rankIcon: "rare" rares and rare elites, "all" elites too, "off").
function Plates:UpdateRank(plate)
    local mode = ns.db.rankIcon
    local classification = mode ~= "off" and plate.unit and FrogLib.Safe(UnitClassification(plate.unit))
    local atlas = classification and RANK[classification]
    if mode == "rare" and (classification == "elite" or classification == "worldboss") then atlas = nil end
    if atlas then plate.rank:SetAtlas(atlas) end
    -- "None" leaves atlas false: hidden, not the last icon this plate showed.
    plate.rank:SetShown(atlas and true or false)
end

-- A "!" before the level and name when your quests still need this enemy. The level and name sit
-- on their own row above the health (nameRow), as long as they need to be, or beside it.
function Plates:UpdateQuest(plate)
    local db = ns.db
    local shown = plate.unit and not plate.friend and db.questMarker and Engine.OnQuest(plate.unit) or false
    -- Placed only when the "!" comes or goes (or Layout placed the rest again): quest updates come in bursts, for
    -- every plate.
    shown = shown and true or false
    if plate.questShown == shown then return end
    plate.questShown = shown
    local size = Size(db, db.nameRow and "name" or "left") + 4
    local tuck = math.floor(size * 0.3 + 0.5)                     -- how far the "!" tucks under the text
    local shift = shown and math.floor(size * 0.45 + 0.5) or 0    -- the left text moved over for it
    plate.quest:SetSize(size, size)
    plate.quest:SetShown(shown)
    local lift = Lift(db)
    plate.quest:ClearAllPoints()
    plate.left:ClearAllPoints()
    plate.name:ClearAllPoints()
    local leftX, leftY = Nudge(db, "left")
    if db.nameRow then
        -- The name centred over the gauge (a row up when the level and health are over it too),
        -- as wide as it needs, the "!" right before it.
        local nameX, nameY = Nudge(db, "name")
        local up = lift + (db.belowBar and 0 or DetailRow(db))
        plate.name:SetPoint("BOTTOM", plate.bar, "TOP", (shown and math.floor(size * 0.25 + 0.5) or 0) + nameX, up + nameY)
        plate.quest:SetPoint("RIGHT", plate.name, "LEFT", tuck, 0)
        if db.belowBar then
            plate.left:SetPoint("TOPLEFT", plate.bar, "BOTTOMLEFT", 1 + leftX, -lift - ComboRoom(plate) + leftY)
        else
            plate.left:SetPoint("BOTTOMLEFT", plate.bar, "TOPLEFT", 1 + leftX, lift + leftY)
        end
    elseif db.belowBar then
        plate.quest:SetPoint("TOPLEFT", plate.bar, "BOTTOMLEFT", -tuck + leftX, -lift - ComboRoom(plate) + 2 + leftY)
        plate.left:SetPoint("TOPLEFT", plate.bar, "BOTTOMLEFT", shift + 1 + leftX, -lift - ComboRoom(plate) + leftY)
    else
        plate.quest:SetPoint("BOTTOMLEFT", plate.bar, "TOPLEFT", -tuck + leftX, lift - 2 + leftY)
        plate.left:SetPoint("BOTTOMLEFT", plate.bar, "TOPLEFT", shift + 1 + leftX, lift + leftY)
    end
    plate.left:SetPoint("RIGHT", plate.right, "LEFT", -4, 0)
end

-- One plate's look as your target or not (target: your target's plate base, or nil).
function Plates:TargetOne(plate, target)
    local db = ns.db
    local isTarget = target == plate.base
    -- A name plate's look depends only on being your target or dimmed: left alone while neither changed,
    -- so a new target doesn't repaint every name in a city.
    local bare = Bare(plate)
    if bare then
        local look = isTarget and 1 or (target and 2 or 3)
        if plate.looked == look then return isTarget end
        plate.looked = look
    end
    plate.isTarget = isTarget
    -- Your target's gauge a pixel thicker; no gauge, so no chevrons, on a name plate.
    -- Only what changed is written: a new target looks at every plate (a gauge's height lays the whole gauge out).
    local chevrons = isTarget and db.chevrons and not bare
    local height = db.height + (isTarget and 1 or 0)
    if not bare and plate.gaugeHeight ~= height then
        plate.gaugeHeight = height
        plate.gauge:SetHeight(height)
    end
    plate.chevronLeft:SetShown(chevrons)
    plate.chevronRight:SetShown(chevrons)
    local scale = (isTarget and db.targetScale or 1) * (db.scale or 1)
    if plate.scaleShown ~= scale then
        plate.scaleShown = scale
        plate:SetScale(scale)
    end
    local alpha = (target and not isTarget) and db.otherAlpha or 1
    if plate.alphaShown ~= alpha then
        plate.alphaShown = alpha
        plate:SetAlpha(alpha)
    end
    self:UpdateColour(plate)
    return isTarget
end

local targetBase -- your target's plate base, for TargetEach
local function TargetEach(plate) Plates:TargetOne(plate, targetBase) end

function Plates:UpdateTarget()
    targetBase = C_NamePlate.GetNamePlateForUnit("target")
    Engine.Each(TargetEach)
    self:PlaceCombo()
end

-- A plate just come: only its own target look, and the combo row if it's your target's.
function Plates:TargetNew(plate)
    if self:TargetOne(plate, C_NamePlate.GetNamePlateForUnit("target")) then self:PlaceCombo() end
end

------------------------------------------------------------------------------
-- Your combo points: a row of small gauges in the plate's style (FrogLib's Combo, as XIVTarget's)
-- right under your target's gauge, the level, health and cast moving down to make room on that
-- plate. While you have none they're see-through (hideEmpty), the room kept, so nothing jumps.
------------------------------------------------------------------------------

-- The plate PlaceCombo looks for and the room it's given (module locals, so no closures are made per target change).
local comboTarget, comboHere, comboRoom
local function FindComboPlate(plate)
    if plate.base == comboTarget and not plate.friend then comboHere = plate end
end
local function MakeComboRoom(plate)
    local want = (plate == comboHere) and comboRoom or 0
    if (plate.comboRoom or 0) ~= want then
        plate.comboRoom = want
        Plates:Layout(plate)
    end
end
local function StylePip(gauge, pipWidth, pipHeight)
    local db = ns.db
    local color = db.combo.color
    gauge:SetStyle(db.style)
    gauge:SetHeight(pipHeight)
    gauge:SetTexture(db.texture)
    gauge.bar:SetWidth(pipWidth)
    gauge:SetColor(color.r, color.g, color.b)
end

-- The gauge's width as drawn, when it follows the plate (Width 0): measured inside the nameplate it can be secret,
-- and then the game's nameplate width stands in.
local function GaugeWidth(bar)
    local ok, width = pcall(bar.GetWidth, bar)
    if ok and not FrogLib.issecret(width) and type(width) == "number" and width > 0 then return width end
    local sized, plateWidth = pcall(C_NamePlate.GetNamePlateSize)
    if sized and not FrogLib.issecret(plateWidth) and type(plateWidth) == "number" then return plateWidth end
    return 0
end

function Plates:PlaceCombo()
    if not combo then return end
    local db, cfg = ns.db, ns.db.combo
    comboTarget, comboHere = C_NamePlate.GetNamePlateForUnit("target"), nil
    Engine.Each(FindComboPlate)
    local here = comboHere
    local shown = (cfg.enabled and here and db.enabled and combo:Refresh(false)) and true or false
    if not shown then combo.holder:Hide() end
    -- The room: on your target's plate only, and only while the points show.
    comboRoom = shown and (cfg.gap + cfg.height) or 0
    Engine.Each(MakeComboRoom)
    if not shown then return end
    local holder = combo.holder
    holder:SetParent(here)
    holder:SetFrameLevel(here.bar:GetFrameLevel() + 2)
    local width = db.width > 0 and db.width or math.max(20, GaugeWidth(here.bar))
    combo:Layout(width, cfg.height, cfg.spacing, StylePip)
    holder:ClearAllPoints()
    holder:SetPoint("TOPLEFT", here.bar, "BOTTOMLEFT", 0, -cfg.gap)
    combo:Update(false, cfg.hideEmpty)
end

------------------------------------------------------------------------------
-- The skin the engine drives
------------------------------------------------------------------------------

local UPDATES = {
    all = function(plate)
        Plates:UpdateHealth(plate)
        Plates:UpdateColour(plate)
        Plates:UpdateThreat(plate)
        Plates:UpdateMark(plate)
        Plates:UpdateQuest(plate)
        Plates:UpdateRank(plate)
    end,
    health = function(plate) Plates:UpdateHealth(plate) end,
    name = function(plate) Plates:UpdateText(plate) end,
    class = function(plate)
        Plates:UpdateText(plate)
        Plates:UpdateRank(plate)
    end,
    threat = function(plate)
        Plates:UpdateColour(plate)
        Plates:UpdateThreat(plate)
    end,
    mark = function(plate) Plates:UpdateMark(plate) end,
    quest = function(plate) Plates:UpdateQuest(plate) end,
    -- Three times a second in a fight (the engine's, see skin.gapText): the threat gap's text, which drifts with
    -- every hit.
    gap = function(plate) if ns.db.threatText then Plates:UpdateThreat(plate) end end,
    execute = function(plate)
        Plates:UpdateColour(plate)
        Plates:UpdateExecute(plate)
    end,
}

-- A party plate's, and a friendly one's with a health bar (the engine sends them no others): the enemy
-- parts hidden, in case the plate showed an enemy last.
local PARTY_UPDATES = {
    all = function(plate)
        Plates:UpdateHealth(plate)
        Plates:UpdateColour(plate)
        Plates:UpdateMark(plate)
        plate.threat:Hide()
        plate.rank:Hide()
    end,
    health = UPDATES.health,
    name = UPDATES.name,
    -- Its faction or flags: a bar plate's text by hostility (and a player's class come late) again.
    threat = function(plate) Plates:UpdateColour(plate) end,
    mark = UPDATES.mark,
}

-- A friendly name plate's: its name and raid mark (Layout hid the rest). Its colour again as its name
-- (a player's class known late) or its faction or flags ("threat") change.
local function NameAgain(plate)
    Plates:UpdateText(plate)
    Plates:NameColour(plate)
end
local NAME_UPDATES = {
    all = function(plate)
        NameAgain(plate)
        Plates:UpdateMark(plate)
    end,
    name = NameAgain,
    threat = function(plate) Plates:NameColour(plate) end,
    mark = UPDATES.mark,
}

local skin = {
    owner = "XIVPlates",
    enabled = function() return ns.db.enabled end,
    -- (Read by EnmityList: its own threat text on plates stays off while ours shows.)
    threatText = function() return ns.db.enabled and ns.db.threatText and true or false end,
    party = function() return ns.db.party end,
    names = function() return ns.db.names end,
    nameBars = function() return ns.db.friendBar end,
    create = Create,
    layout = function(plate) Plates:Layout(plate) end,
    update = function(plate, what)
        local Update = ((Bare(plate) and NAME_UPDATES) or (plate.friend and PARTY_UPDATES) or UPDATES)[what]
        if Update then Update(plate) end
    end,
    target = function() Plates:UpdateTarget() end,
    targetPlate = function(plate) Plates:TargetNew(plate) end,
    gapText = true,
    -- A gauge plate's click area round our gauge (Width can make it longer or shorter than Blizzard's bar); a name
    -- plate keeps Blizzard's.
    clickArea = function(plate) if not Bare(plate) then return plate.click end end,
    castShield = function(unitFrame, cast, shown, ours) Plates:CastShield(unitFrame, cast, shown, ours) end,
    castFill = function(cast) Engine.OverFill(CastFill(cast), cast) end,
    -- An interrupted cast turns red, which ours mustn't cover; the next cast sets it again.
    castInterrupted = function(cast) CastFill(cast).holder:SetAlpha(0) end,
    -- Given back to Blizzard (a friendly plate next), or a party plate now: its icon back, our fill away.
    release = function(_, cast)
        if cast.Icon then cast.Icon:SetAlpha(1) end
        if casts[cast] then casts[cast].holder:SetAlpha(0) end
    end,
}

function Plates:Refresh()
    local db = ns.db
    -- The game takes these debuff settings in at a reload (FrogLib writes them only then: see Plates.AuraSettings).
    if Engine.AuraSettings({ auras = db.enabled and db.auras, allDebuffs = db.allDebuffs }) then
        ns.Print("type /reload to see the debuff change: the game takes it in at a reload.")
    end
    Engine.Refresh()
end

function Plates:ThreatReport()
    Engine.ThreatReport(ns.Print)
end

function Plates:Init()
    local ok, other = Engine.Register(skin)
    if not ok then
        ns.Print(other .. " is already styling the nameplates; turn one of the two off.")
        return
    end
    if Combo.Has() then
        combo = Combo.NewRow(UIParent, function(_, holder)
            local gauge = FrogLib.Gauge.New(holder)
            return gauge, gauge.bar
        end)
        combo.holder:Hide()
        Combo.Watch(function()
            if combo.holder:IsShown() then combo:Update(false, ns.db.combo.hideEmpty) end
        end, function() Plates:PlaceCombo() end)
    end
    self:Refresh()
end
