-- HotbarCycle: tap a controller button (default RB / LB) to move one hotbar slot right / left,
-- while holding it still does what the game normally does (throw, hot pouch).
--
-- The tap/hold split happens in the bundled xinput1_3.dll, which sits between the game and
-- the controller. This script:
--   * tells the DLL when the player is in gameplay (outside gameplay it passes the buttons
--     through untouched, so menu tabs and build mode keep working), and
--   * equips the next / previous non-empty slot of the current hotbar page when the DLL reports
--     a tap. The game's own slot keys (HotSlot1..N) are native-only, so this reproduces them:
--     find the slot holding the equipped item, step along the page (wrapping), and equip that
--     slot's item with UEquipmentComponent::ServerEquipItem.

local UEHelpers = require("UEHelpers")

local VERSION = "2.1.1"
local TAG = "[HotbarCycle] "
local PLAYER_CLASS_PATH = "/Script/Maine.SurvivalPlayerCharacter"
local TAPS_ENV = "HOTBARCYCLE_TAPS"

-- Paths: this file is <mod>/Scripts/main.lua.
local scriptPath = debug.getinfo(1, "S").source:gsub("^@", "")
local modDir = scriptPath:match("^(.*)[/\\]Scripts[/\\][^/\\]+$") or "ue4ss/Mods/HotbarCycle"
local FLAG_PATH = modDir .. "/gameplay.flag"
local CONFIG_PATH = modDir .. "/config.ini"

local function readIni(path)
    local values = {}
    local f = io.open(path, "r")
    if not f then return values end
    for line in f:lines() do
        local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
        if k then values[k] = v end
    end
    f:close()
    return values
end

local cfg = readIni(CONFIG_PATH)
local IGNORE_IN_BUILD = cfg.IgnoreInBuildMode ~= "0"
local DEBUG = cfg.Debug == "1"

local function debugLog(fmt, ...)
    if DEBUG then print(TAG .. string.format(fmt, ...) .. "\n") end
end

-- ---------------------------------------------------------------------------------------
-- Finding the local player. UEHelpers.GetPlayerController() scans every object (FindAllOf),
-- so the controller is cached and looked up again only when it becomes invalid, at most once
-- per LOOKUP_INTERVAL_TICKS. The pawn's class check reruns only when the pawn changes.

local LOOKUP_INTERVAL_TICKS = 60
local cachedPC = nil
local ticksUntilLookup = 0
local playerClass = nil
local lastPawnAddress = nil
local lastPawnIsPlayer = false

local function getController()
    if cachedPC and cachedPC:IsValid() then return cachedPC end
    cachedPC = nil

    if ticksUntilLookup > 0 then
        ticksUntilLookup = ticksUntilLookup - 1
        return nil
    end
    ticksUntilLookup = LOOKUP_INTERVAL_TICKS

    local pc = UEHelpers.GetPlayerController()
    if pc and pc:IsValid() then cachedPC = pc end
    return cachedPC
end

local function isPlayerPawn(pawn)
    local address = pawn:GetAddress()
    if address == lastPawnAddress then return lastPawnIsPlayer end

    if not playerClass or not playerClass:IsValid() then
        playerClass = StaticFindObject(PLAYER_CLASS_PATH)
        if not playerClass or not playerClass:IsValid() then return false end
    end
    lastPawnAddress = address
    lastPawnIsPlayer = pawn:IsA(playerClass)
    return lastPawnIsPlayer
end

local function getLocalPawn()
    local pc = getController()
    if not pc then return nil end
    local pawn = pc.Pawn
    if not pawn or not pawn:IsValid() or not isPlayerPawn(pawn) then return nil end
    return pawn
end

local function inGameplay(pawn)
    if not pawn then return false end
    if pawn.bPlayerBusyInMenu then return false end
    if IGNORE_IN_BUILD and pawn.bPlayerInBuildMode then return false end
    return true
end

-- ---------------------------------------------------------------------------------------
-- Talking to the DLL.

local flagSet = false

local function setGameplayFlag(on)
    if on == flagSet then return end
    if on then
        local f = io.open(FLAG_PATH, "w")
        if f then f:close() end
    else
        os.remove(FLAG_PATH)
    end
    flagSet = on
end

local function readTaps()
    local v = os.getenv(TAPS_ENV)
    if not v then return nil, nil end
    local n, p = v:match("^(%d+),(%d+)$")
    return tonumber(n), tonumber(p)
end

os.remove(FLAG_PATH)
local seenNext, seenPrev = readTaps()
if not seenNext then
    print(TAG .. "xinput1_3.dll from HotbarCycle is not loaded; copy it next to Maine-Win64-Shipping.exe. Buttons will not be changed.\n")
end

-- ---------------------------------------------------------------------------------------
-- Slot cycling.

-- Hotbar index (0-based) this mod last equipped, and when. Used while a server-side equip
-- hasn't replicated back yet (as a client), so quick repeated taps keep advancing.
local cursor = nil
local cursorTick = -1000
local tickCount = 0
local CURSOR_TRUST_TICKS = 30

local function valid(obj)
    return obj ~= nil and obj:IsValid()
end

local function sameObject(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

-- TArray elements may come back wrapped; unwrap if so.
local function element(array, index)
    local v = array[index]
    if v == nil then return nil end
    local ok, inner = pcall(function() return v:get() end)
    if ok and inner ~= nil then return inner end
    return v
end

local function cycle(pawn, dir)
    local ps = pawn.PlayerState
    local equip = pawn.EquipmentComponent
    if not valid(ps) or not valid(equip) then return end

    local first = ps:GetFirstSlotIndexForCurrentHotBarPage()
    local last = ps:GetLastSlotIndexForCurrentHotBarPage()
    local count = last - first + 1
    if count <= 0 then return end
    local slots = ps.HotBarQuickSlots

    local function itemAt(index)
        local slot = element(slots, index + 1)
        if not valid(slot) then return nil end
        local item = slot.CurrentItem
        if valid(item) then return item end
        return nil
    end

    local function isEquipped(item)
        return sameObject(item, equip.MainHand) or sameObject(item, equip.OffHand)
    end

    -- Where we are: our own recent pick, else the slot holding the main-hand item, else the
    -- off-hand item, else just before the start (or after the end) of the page.
    local current = nil
    if cursor and tickCount - cursorTick <= CURSOR_TRUST_TICKS and cursor >= first and cursor <= last then
        current = cursor
    end
    for _, hand in ipairs({ equip.MainHand, equip.OffHand }) do
        if current then break end
        for i = first, last do
            if sameObject(itemAt(i), hand) then current = i; break end
        end
    end
    if not current then current = dir > 0 and first - 1 or last + 1 end

    for step = 1, count do
        local i = first + ((current - first + dir * step) % count)
        local item = itemAt(i)
        if item and not isEquipped(item) then
            debugLog("dir=%d page=[%d..%d] from=%d -> slot %d (%s)", dir, first, last, current, i, item:GetFullName())
            equip:ServerEquipItem(item, true)
            cursor, cursorTick = i, tickCount
            return
        end
    end
    debugLog("dir=%d page=[%d..%d] from=%d: no other non-empty slot", dir, first, last, current)
end

-- Apply up to a few queued taps (more than that in one frame is noise).
local function applyTaps(pawn, dir, count)
    for _ = 1, math.min(count, 4) do cycle(pawn, dir) end
end

local lastError = nil

local function tick()
    tickCount = tickCount + 1
    local pawn = getLocalPawn()
    local gameplay = inGameplay(pawn)
    setGameplayFlag(gameplay)

    local n, p = readTaps()
    if not n then return end
    seenNext = seenNext or n
    seenPrev = seenPrev or p

    if gameplay then
        if n > seenNext then applyTaps(pawn, 1, n - seenNext) end
        if p > seenPrev then applyTaps(pawn, -1, p - seenPrev) end
    end
    seenNext, seenPrev = n, p
end

local function safeTick()
    local ok, err = pcall(tick)
    if not ok then
        err = tostring(err)
        if err ~= lastError then
            print(TAG .. "error: " .. err .. "\n")
            lastError = err
        end
    end
    return false
end

if EngineTickAvailable then
    LoopInGameThreadAfterFrames(1, safeTick)
else
    LoopInGameThreadWithDelay(10, safeTick)
end

print(string.format("%sv%s loaded (dll=%s, ignoreInBuildMode=%s, mod=%s)\n",
    TAG, VERSION, seenNext and "yes" or "no", tostring(IGNORE_IN_BUILD), modDir))
