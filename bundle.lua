--[[
    ===================================================================
    REDZ STYLE BLOX FRUITS FINDER & SERVER HOPPER (DELTA MOBILE v2.6.2)
    ===================================================================
    - Auto-bundled standalone from src/** (zero external module fetch)
    - Target Executor: Delta Mobile (Android / iOS) & PC Compatible
    - Patch v2.2 - v2.4:
      * Exact-first + gated substring fruit matching, void TP guard, Sea/HP boss checks
      * Mirage/Kitsune TP card, BoolValue Full Moon fix, Sea 2 LSD check, 3-state filter
      * Folder-isolated storage (DeltaBloxFruits/), Error 773 blacklist, multitouch drag
      * Read-only CommF_ ("EliteHunter", "Progress") + Remote Inspector
    - Patch v2.5:
      * Persistent HopCache v2 (visited + 773 restricted + 60-server pool + 429 cooldown)
      * Auto-upgrade legacy (< v2.5) DeltaBlox_Config.json + normalized HttpRequest
    - Patch v2.6 (Hybrid Fast-Hop & Auto-Store):
      * ReplicatedStorage.__ServerBrowser primary source (0 HTTP requests)
      * Auto-store picked fruit via CommF_ ("StoreFruit") + SkipFullFruit (never drops)
      * FastScanDelay + EmptyServerHopDelay + FullStorageAction ("Hop" / "Stop")
    - Patch v2.6.1 (Zero-429 Guarantee & Speed Fix):
      * UseGamesApiFallback = false by default (__ServerBrowser -> random matchmaking, 0% HTTP 429)
      * UI toggle to opt-in Games V1 API fallback + v2.6.1 title & ConfigVersion = 27 auto-upgrade
      * Faster hopping: BrowserMaxPagesPerFetch = 3 (early stop), TELEPORT_LOCK_SECONDS = 6s,
        FastScanDelay = 0.8s, EmptyServerHopDelay = 0.1s, check InvokeServer("teleport") return
      * HandleScanResults: 0.6s polling (0.1s steps) for picked fruit tool; clears HasTarget when
        all fruits are stored and/or skipped (no other targets) so AutoHop leaves immediately
    - Patch v2.6.2 (GUI Upgrade + Verified __ServerBrowser + Anti-773):
      * Enlarged mobile-first UI (540x352 Large <-> 448x298 Compact toggle on TopBar & Hopper tab)
      * Animated sliding pill toggles (full-row tappable) + Segmented toggle bars
      * Verified __ServerBrowser:InvokeServer("list") & non-blocking ("teleport", jobId)
      * Live telemetry card (pool, matching count, cache age, ms) + Refresh Pool + Stop Hop button
      * FallbackRandomTeleport = false & DirectRandomHop = false defaults (anti-Error 773)
      * ConfigVersion = 28 auto-upgrade + persisted browserList cache
]]

-----------------------------------------------------------------------
-- SECTION 0: RE-EXECUTION HANDLING (DELTA MOBILE RESTART SAFE)
-----------------------------------------------------------------------
local GLOBAL_SESSION_KEY = "__DeltaBloxFruitsFinderSession"
local GUI_NAME = "DeltaBloxFruitsFinder"

local function getExecutorEnv()
    if type(getgenv) == "function" then
        local ok, env = pcall(getgenv)
        if ok and type(env) == "table" then return env end
    end
    if type(_G) == "table" then return _G end
    return {}
end

local ENV = getExecutorEnv()

local function isInstance(value)
    if value == nil then return false end
    local ok, name = pcall(function() return value.Name end)
    return ok and type(name) == "string"
end

local function getGuiParents()
    local parents = {}
    local seen = {}
    local function add(obj)
        if obj == nil or seen[obj] then return end
        seen[obj] = true
        if isInstance(obj) and type(obj.FindFirstChild) == "function" then
            parents[#parents + 1] = obj
        end
    end

    if type(gethui) == "function" then
        local ok, hidden = pcall(gethui)
        if ok then add(hidden) end
    end

    local okCore, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if okCore then add(coreGui) end

    local okPlayer, playerGui = pcall(function()
        local lp = game:GetService("Players").LocalPlayer
        if not lp then return nil end
        return lp:FindFirstChild("PlayerGui") or lp:WaitForChild("PlayerGui", 10)
    end)
    if okPlayer then add(playerGui) end

    return parents
end

local function destroyOldGuis()
    for _, parent in ipairs(getGuiParents()) do
        local guard = 0
        local target = parent:FindFirstChild(GUI_NAME, true)
        while target and guard < 8 do
            guard = guard + 1
            pcall(function() target:Destroy() end)
            target = parent:FindFirstChild(GUI_NAME, true)
        end

        local floatGuard = 0
        local floatLeftover = parent:FindFirstChild("DeltaFloatBtn", true)
        while floatLeftover and floatGuard < 8 do
            floatGuard = floatGuard + 1
            pcall(function() floatLeftover:Destroy() end)
            floatLeftover = parent:FindFirstChild("DeltaFloatBtn", true)
        end
    end
end

local Session = {
    Kind = "bundle",
    GuiName = GUI_NAME,
    Alive = true,
    Cleaned = false,
    Threads = {},
    Connections = {},
    ScreenGui = nil,
    UI = nil,
    Hop = nil,
}

function Session.TrackThread(thread)
    if thread ~= nil then
        Session.Threads[#Session.Threads + 1] = thread
    end
    return thread
end

function Session.TrackConnection(connection)
    if connection ~= nil then
        Session.Connections[#Session.Connections + 1] = connection
    end
    return connection
end

function Session.Spawn(fn, arg1, arg2)
    local thread = task.spawn(function()
        if not Session.Alive then return end
        local ok, err = pcall(fn, arg1, arg2)
        if not ok then
            warn("[DeltaBlox] Thread error: " .. tostring(err))
        end
    end)
    return Session.TrackThread(thread)
end

function Session.Destroy()
    if Session.Cleaned then return end
    Session.Cleaned = true
    Session.Alive = false

    for _, thread in ipairs(Session.Threads) do
        pcall(function()
            if coroutine.status(thread) ~= "dead" then
                task.cancel(thread)
            end
        end)
    end
    table.clear(Session.Threads)

    for _, connection in ipairs(Session.Connections) do
        pcall(function() connection:Disconnect() end)
    end
    table.clear(Session.Connections)

    if Session.Hop then
        if type(Session.Hop.Destroy) == "function" then
            pcall(Session.Hop.Destroy)
        elseif type(Session.Hop.StopAutoHop) == "function" then
            pcall(Session.Hop.StopAutoHop)
        end
    end

    if Session.UI and type(Session.UI.Destroy) == "function" then
        pcall(Session.UI.Destroy, Session.UI)
    end
    if Session.ScreenGui then
        pcall(function() Session.ScreenGui:Destroy() end)
    end
    Session.ScreenGui = nil

    if ENV[GLOBAL_SESSION_KEY] == Session then
        ENV[GLOBAL_SESSION_KEY] = nil
    end

    destroyOldGuis()
    print("[DeltaBlox] Previous instance shut down cleanly.")
end

local WAS_RESTART = false
local previousSession = ENV[GLOBAL_SESSION_KEY]
if type(previousSession) == "table" then
    WAS_RESTART = true
    pcall(function()
        if type(previousSession.Destroy) == "function" then
            previousSession.Destroy(previousSession)
        else
            if type(previousSession.Hop) == "table" and type(previousSession.Hop.Destroy) == "function" then
                previousSession.Hop.Destroy()
            elseif type(previousSession.StopAutoHop) == "function" then
                previousSession.StopAutoHop()
            end
            if type(previousSession.Threads) == "table" then
                for _, thread in ipairs(previousSession.Threads) do
                    pcall(task.cancel, thread)
                end
            end
            if type(previousSession.Connections) == "table" then
                for _, connection in ipairs(previousSession.Connections) do
                    pcall(function() connection:Disconnect() end)
                end
            end
            if previousSession.ScreenGui then
                pcall(function() previousSession.ScreenGui:Destroy() end)
            end
        end
    end)
end

destroyOldGuis()
ENV[GLOBAL_SESSION_KEY] = Session
ENV.DeltaBloxFruitsFinderLoaded = true

-----------------------------------------------------------------------
-- SECTION 1..7: MODULES (CLOSURE-SCOPED, ZERO DRIFT)
-----------------------------------------------------------------------
local Constants = (function()
-- src/core/constants.lua
--[[
    Blox Fruits Constants & Database (v2.4 - Updated Dec 2026)
    Reflects Update 28-30 fruit reworks/renames (Blade, Eagle, Creation,
    Lightning, Tiger, Magnet), updated prices/rarities, renamed LSD swords
    (Saishi, Oroshi, Shizu), and Sea 1-3 boss additions/renames.
]]

local Constants = {}

Constants.PlaceIds = {
    Sea1 = 2753915549,
    Sea2 = 4442272183,
    Sea3 = 7449423635,
}

Constants.SeaNames = {
    [2753915549] = "Sea 1 (First Sea)",
    [4442272183] = "Sea 2 (Second Sea)",
    [7449423635] = "Sea 3 (Third Sea)",
}

Constants.Rarities = {
    Common = 1,
    Uncommon = 2,
    Rare = 3,
    Legendary = 4,
    Mythical = 5,
}

Constants.RarityNames = {
    [1] = "Common",
    [2] = "Uncommon",
    [3] = "Rare",
    [4] = "Legendary",
    [5] = "Mythical",
}

Constants.RarityColors = {
    [1] = 0x808080, -- Gray
    [2] = 0x2ECC71, -- Green
    [3] = 0x3498DB, -- Blue
    [4] = 0x9B59B6, -- Purple
    [5] = 0xE67E22, -- Orange / Mythical Gold
}

Constants.SpecialColors = {
    Mirage = 0x00FFFF,      -- Cyan
    Kitsune = 0x4FC3F7,     -- Light Azure
    FullMoon = 0xF1C40F,    -- Golden Yellow
    Boss = 0xE74C3C,        -- Red
    Elite = 0xFF007F,       -- Deep Pink
    SwordDealer = 0x1ABC9C, -- Teal
}

-- All 42 available Blox Fruits (verified Dec 2026)
Constants.Fruits = {
    -- Mythical (5) - 14 fruits
    ["Dragon"] = { Rarity = 5, Price = 15000000, English = "Dragon" },
    ["Control"] = { Rarity = 5, Price = 9000000, English = "Control" },
    ["Kitsune"] = { Rarity = 5, Price = 8000000, English = "Kitsune" },
    ["Magnet"] = { Rarity = 5, Price = 6000000, English = "Magnet" },
    ["Venom"] = { Rarity = 5, Price = 6000000, English = "Venom" },
    ["Tiger"] = { Rarity = 5, Price = 5000000, English = "Tiger" },
    ["Yeti"] = { Rarity = 5, Price = 5000000, English = "Yeti" },
    ["Spirit"] = { Rarity = 5, Price = 3400000, English = "Spirit" },
    ["Gas"] = { Rarity = 5, Price = 3200000, English = "Gas" },
    ["Shadow"] = { Rarity = 5, Price = 2900000, English = "Shadow" },
    ["Dough"] = { Rarity = 5, Price = 2800000, English = "Dough" },
    ["Mammoth"] = { Rarity = 5, Price = 2700000, English = "Mammoth" },
    ["T-Rex"] = { Rarity = 5, Price = 2700000, English = "T-Rex" },
    ["Gravity"] = { Rarity = 5, Price = 2500000, English = "Gravity" },

    -- Legendary (4) - 11 fruits
    ["Blizzard"] = { Rarity = 4, Price = 2400000, English = "Blizzard" },
    ["Pain"] = { Rarity = 4, Price = 2300000, English = "Pain" },
    ["Lightning"] = { Rarity = 4, Price = 2100000, English = "Lightning" },
    ["Portal"] = { Rarity = 4, Price = 1900000, English = "Portal" },
    ["Phoenix"] = { Rarity = 4, Price = 1800000, English = "Phoenix" },
    ["Sound"] = { Rarity = 4, Price = 1700000, English = "Sound" },
    ["Spider"] = { Rarity = 4, Price = 1500000, English = "Spider" },
    ["Creation"] = { Rarity = 4, Price = 1400000, English = "Creation" },
    ["Love"] = { Rarity = 4, Price = 1300000, English = "Love" },
    ["Buddha"] = { Rarity = 4, Price = 1200000, English = "Buddha" },
    ["Quake"] = { Rarity = 4, Price = 1000000, English = "Quake" },

    -- Rare (3) - 4 fruits
    ["Magma"] = { Rarity = 3, Price = 960000, English = "Magma" },
    ["Ghost"] = { Rarity = 3, Price = 940000, English = "Ghost" },
    ["Rubber"] = { Rarity = 3, Price = 750000, English = "Rubber" },
    ["Light"] = { Rarity = 3, Price = 650000, English = "Light" },

    -- Uncommon (2) - 6 fruits
    ["Diamond"] = { Rarity = 2, Price = 600000, English = "Diamond" },
    ["Eagle"] = { Rarity = 2, Price = 550000, English = "Eagle" },
    ["Dark"] = { Rarity = 2, Price = 500000, English = "Dark" },
    ["Sand"] = { Rarity = 2, Price = 420000, English = "Sand" },
    ["Ice"] = { Rarity = 2, Price = 350000, English = "Ice" },
    ["Flame"] = { Rarity = 2, Price = 250000, English = "Flame" },

    -- Common (1) - 7 fruits
    ["Spike"] = { Rarity = 1, Price = 180000, English = "Spike" },
    ["Smoke"] = { Rarity = 1, Price = 100000, English = "Smoke" },
    ["Bomb"] = { Rarity = 1, Price = 80000, English = "Bomb" },
    ["Spring"] = { Rarity = 1, Price = 60000, English = "Spring" },
    ["Blade"] = { Rarity = 1, Price = 30000, English = "Blade" },
    ["Spin"] = { Rarity = 1, Price = 7500, English = "Spin" },
    ["Rocket"] = { Rarity = 1, Price = 5000, English = "Rocket" },
}

-- Normalized (lowercase, no spaces/punctuation) alias mapping for legacy workspace names
Constants.FruitAliases = {
    ["chop"] = "Blade",
    ["falcon"] = "Eagle",
    ["barrier"] = "Creation",
    ["rumble"] = "Lightning",
    ["leopard"] = "Tiger",
    ["eastdragon"] = "Dragon",
    ["westdragon"] = "Dragon",
    ["dragoneast"] = "Dragon",
    ["dragonwest"] = "Dragon",
    ["trex"] = "T-Rex",
    ["door"] = "Portal",
    ["kilo"] = "Rocket",
}

-- Elite Pirates (Sea 3)
Constants.EliteBosses = {
    ["Urban"] = { Sea = 3, Title = "Urban the Elite Pirate", English = "Urban" },
    ["Deandre"] = { Sea = 3, Title = "Deandre the Elite Pirate", English = "Deandre" },
    ["Diablo"] = { Sea = 3, Title = "Diablo the Elite Pirate", English = "Diablo" },
}

-- Special / Raid / Island Bosses (includes legacy + renamed names through Update 30/31)
Constants.SpecialBosses = {
    -- Sea 3
    ["rip_indra"] = { Sea = 3, Tier = "Raid", English = "rip_indra" },
    ["rip_indra (True Form)"] = { Sea = 3, Tier = "Raid", English = "rip_indra (True Form)" },
    ["rip_indra True Form"] = { Sea = 3, Tier = "Raid", English = "rip_indra True Form" },
    ["Dough King"] = { Sea = 3, Tier = "Raid", English = "Dough King" },
    ["Tyrant of the Skies"] = { Sea = 3, Tier = "Raid", English = "Tyrant of the Skies" },
    ["Cake Prince"] = { Sea = 3, Tier = "Special", English = "Cake Prince" },
    ["Soul Reaper"] = { Sea = 3, Tier = "Special", English = "Soul Reaper" },
    ["Heaven's Guardian"] = { Sea = 3, Tier = "Boss", English = "Heaven's Guardian" },
    ["Cake Queen"] = { Sea = 3, Tier = "Boss", English = "Cake Queen" },
    ["Beautiful Pirate"] = { Sea = 3, Tier = "Boss", English = "Beautiful Pirate" },
    ["Captain Elephant"] = { Sea = 3, Tier = "Boss", English = "Captain Elephant" },
    ["Stone"] = { Sea = 3, Tier = "Boss", English = "Stone" },
    ["Island Empress"] = { Sea = 3, Tier = "Boss", English = "Island Empress" },
    ["Kilo Admiral"] = { Sea = 3, Tier = "Boss", English = "Kilo Admiral" },

    -- Sea 2
    ["Darkbeard"] = { Sea = 2, Tier = "Raid", English = "Darkbeard" },
    ["Order"] = { Sea = 2, Tier = "Raid", English = "Order" },
    ["Cursed Captain"] = { Sea = 2, Tier = "Special", English = "Cursed Captain" },
    ["Don Swan"] = { Sea = 2, Tier = "Boss", English = "Don Swan" },
    ["Tide Keeper"] = { Sea = 2, Tier = "Boss", English = "Tide Keeper" },
    ["Awakened Ice Admiral"] = { Sea = 2, Tier = "Boss", English = "Awakened Ice Admiral" },
    ["Smoke Admiral"] = { Sea = 2, Tier = "Boss", English = "Smoke Admiral" },
    ["Orbitus"] = { Sea = 2, Tier = "Boss", English = "Orbitus" },
    ["Fajita"] = { Sea = 2, Tier = "Boss", English = "Orbitus (legacy Fajita)" },
    ["Jeremy"] = { Sea = 2, Tier = "Boss", English = "Jeremy" },
    ["Diamond"] = { Sea = 2, Tier = "Boss", English = "Diamond" },

    -- Sea 1
    ["Greybeard"] = { Sea = 1, Tier = "Raid", English = "Greybeard" },
    ["Saber Expert"] = { Sea = 1, Tier = "Special", English = "Saber Expert" },
    ["The Saw"] = { Sea = 1, Tier = "Special", English = "The Saw" },
    ["The Gorilla King"] = { Sea = 1, Tier = "Boss", English = "The Gorilla King" },
    ["Bobby"] = { Sea = 1, Tier = "Boss", English = "Bobby" },
    ["Yeti"] = { Sea = 1, Tier = "Boss", English = "Yeti" },
    ["Mob Leader"] = { Sea = 1, Tier = "Boss", English = "Mob Leader" },
    ["Vice Admiral"] = { Sea = 1, Tier = "Boss", English = "Vice Admiral" },
    ["Warden"] = { Sea = 1, Tier = "Boss", English = "Warden" },
    ["Ice Admiral"] = { Sea = 1, Tier = "Boss", English = "Ice Admiral" },
    ["Magma General"] = { Sea = 1, Tier = "Boss", English = "Magma General" },
    ["Magma Admiral"] = { Sea = 1, Tier = "Boss", English = "Magma General (legacy Magma Admiral)" },
    ["Fishman Lord"] = { Sea = 1, Tier = "Boss", English = "Fishman Lord" },
    ["Sky Warlord"] = { Sea = 1, Tier = "Boss", English = "Sky Warlord" },
    ["Wysper"] = { Sea = 1, Tier = "Boss", English = "Sky Warlord (legacy Wysper)" },
    ["Lightning God"] = { Sea = 1, Tier = "Boss", English = "Lightning God" },
    ["Thunder God"] = { Sea = 1, Tier = "Boss", English = "Lightning God (legacy Thunder God)" },
    ["Cyborg"] = { Sea = 1, Tier = "Boss", English = "Cyborg" },
    -- Note: Chief Warden & Swan were removed in Update 30 (kept out of default list)
}

-- Verified Full Moon texture asset ID used by Blox Fruits Lighting.Sky.MoonTextureId
Constants.VerifiedFullMoonId = "9709149431"
-- Unverified alt ID retained from original repo (only used if Config.StrictFullMoon = false)
Constants.LegacyFullMoonIds = { "9709149431", "9709149052" }

return Constants
end)()

local Utils = (function()
-- src/core/utils.lua
--[[
    Blox Fruits Utils - Mobile / Delta Optimized (v2.6.2 Patched)
    Handles HTTP requests, clipboard, multitouch-safe dragging, notifications,
    audio, formatting helpers, viewport helper, and safe read-only CommF_ lookup.
]]

local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Utils = {}

-- String Trim Helper
function Utils.Trim(str)
    if str == nil then return "" end
    return (tostring(str):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Number Formatting with Thousands Commas (e.g., 15000000 -> "15,000,000")
function Utils.FormatNumber(n)
    local num = math.floor(tonumber(n) or 0)
    local sign = num < 0 and "-" or ""
    local s = tostring(math.abs(num))
    local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    formatted = formatted:gsub("^,", "")
    return sign .. formatted
end

-- Live MaxPlayers Helper (fallback 12)
function Utils.GetMaxPlayers()
    local ok, maxP = pcall(function()
        return Players.MaxPlayers
    end)
    if ok and type(maxP) == "number" and maxP > 0 then
        return maxP
    end
    return 12
end

-- Delta Mobile Compatible HTTP Request Wrapper (normalized + HttpGet fallback)
local function normalizeHttpResponse(raw)
    if type(raw) ~= "table" then
        return raw
    end
    local status = raw.StatusCode
    if status == nil then status = raw.status_code end
    if status == nil then status = raw.Status end
    local body = raw.Body
    if body == nil then body = raw.body end
    local headers = raw.Headers
    if headers == nil then headers = raw.headers end
    local success = raw.Success
    if success == nil then success = raw.success end
    if success == nil and type(status) == "number" then
        success = (status >= 200 and status < 300)
    end
    return {
        Success = success,
        StatusCode = tonumber(status),
        Body = body,
        Headers = headers,
    }
end

function Utils.HttpRequest(options)
    local requestFn = (syn and syn.request)
        or (http and http.request)
        or http_request
        or request
        or (fluxus and fluxus.request)

    if requestFn then
        local success, response = pcall(function()
            return requestFn(options)
        end)

        if not success then
            warn("[DeltaUtils] HTTP Request failed: " .. tostring(response))
            return nil, response
        end

        return normalizeHttpResponse(response)
    end

    -- Fallback to game:HttpGet strictly for GET requests if executor lacks request()
    local method = options and options.Method and string.upper(tostring(options.Method)) or "GET"
    local url = options and options.Url
    if method == "GET" and type(url) == "string" and url ~= "" then
        local okGet, body = pcall(function()
            return game:HttpGet(url)
        end)
        if okGet and type(body) == "string" then
            return {
                Success = true,
                StatusCode = 200,
                Body = body,
                Headers = {},
            }
        end
        return nil, tostring(body or "HttpGet failed")
    end

    warn("[DeltaUtils] No compatible HTTP request function found in executor!")
    return nil, "No HTTP function"
end

-- Delta Mobile Compatible Clipboard Helper
function Utils.SetClipboard(text)
    local clipFn = setclipboard or toclipboard or (syn and syn.write_clipboard)
    if clipFn then
        local ok = pcall(function()
            clipFn(tostring(text))
        end)
        return ok
    end
    warn("[DeltaUtils] Clipboard function not supported!")
    return false
end

-- In-Game Native Notification
function Utils.Notify(title, message, duration)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = title or "Delta Blox Fruits",
            Text = message or "",
            Duration = duration or 6,
        })
    end)
end

-- Play Sound Alert (auto-cleans after 3 seconds)
function Utils.PlayAlertSound()
    pcall(function()
        local sound = Instance.new("Sound")
        sound.SoundId = "rbxassetid://4590662766"
        sound.Volume = 1
        sound.Parent = SoundService
        sound:Play()
        task.delay(3, function()
            if sound and sound.Parent then
                sound:Destroy()
            end
        end)
    end)
end

-- JSON Serialization Helpers
function Utils.JsonEncode(tbl)
    local success, res = pcall(function()
        return HttpService:JSONEncode(tbl)
    end)
    return success and res or "{}"
end

function Utils.JsonDecode(str)
    local success, res = pcall(function()
        return HttpService:JSONDecode(str)
    end)
    return success and res or nil
end

-- Current Sea Detection (1, 2, or 3; 0 if unknown)
function Utils.GetCurrentSea()
    local placeId = game.PlaceId
    if placeId == 2753915549 then
        return 1
    elseif placeId == 4442272183 then
        return 2
    elseif placeId == 7449423635 then
        return 3
    end
    return 0
end

-- Safe lookup for Blox Fruits CommF_ RemoteFunction (read-only helper)
-- Returns (commInstance, pathLabel) - callers reading 1 value remain compatible.
function Utils.GetCommF()
    local ok, comm, path = pcall(function()
        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        if remotes then
            local found = remotes:FindFirstChild("CommF_")
            if found then
                return found, "ReplicatedStorage.Remotes.CommF_"
            end
        end
        return nil, nil
    end)
    if ok and comm and comm:IsA("RemoteFunction") then
        return comm, path
    end
    return nil, nil
end

-- Strictly read-only remote discovery (NEVER invokes/fires any remote)
-- Lists children of ReplicatedStorage.Remotes and ReplicatedStorage.Modules.Net (if present)
function Utils.InspectRemotes(maxPerFolder)
    local cap = math.max(10, math.min(120, math.floor(tonumber(maxPerFolder) or 60)))
    local info = {
        PlaceId = game.PlaceId,
        JobId = tostring(game.JobId or ""),
        Sea = Utils.GetCurrentSea(),
        CommFFound = false,
        CommFClass = nil,
        CommFPath = nil,
        RemotesFolderFound = false,
        RemotesCount = 0,
        Remotes = {},
        RemotesTruncated = false,
        NetFolderFound = false,
        NetCount = 0,
        NetRemotes = {},
        NetTruncated = false,
    }

    pcall(function()
        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        if remotes then
            info.RemotesFolderFound = true
            local children = remotes:GetChildren()
            info.RemotesCount = #children
            table.sort(children, function(a, b) return a.Name < b.Name end)
            for i, child in ipairs(children) do
                if child.Name == "CommF_" then
                    info.CommFFound = true
                    info.CommFClass = child.ClassName
                    info.CommFPath = "ReplicatedStorage.Remotes.CommF_"
                end
                if i <= cap then
                    info.Remotes[#info.Remotes + 1] = child.Name .. " (" .. child.ClassName .. ")"
                else
                    info.RemotesTruncated = true
                end
            end
        end
    end)

    pcall(function()
        local modules = ReplicatedStorage:FindFirstChild("Modules")
        local net = modules and modules:FindFirstChild("Net")
        if net then
            info.NetFolderFound = true
            local children = net:GetChildren()
            info.NetCount = #children
            table.sort(children, function(a, b) return a.Name < b.Name end)
            for i, child in ipairs(children) do
                if i <= cap then
                    info.NetRemotes[#info.NetRemotes + 1] = child.Name .. " (" .. child.ClassName .. ")"
                else
                    info.NetTruncated = true
                end
            end
        end
    end)

    return info
end

-- Live Instance Position Resolver (BasePart, Model, or Tool)
function Utils.GetInstancePosition(obj)
    if not obj then return nil end
    local ok, pos = pcall(function()
        if not obj.Parent then return nil end
        if obj:IsA("BasePart") then
            return obj.Position
        end
        if obj:IsA("Tool") then
            local handle = obj:FindFirstChild("Handle") or obj:FindFirstChildWhichIsA("BasePart")
            return handle and handle.Position or nil
        end
        if obj:IsA("Model") then
            local part = obj:FindFirstChild("HumanoidRootPart")
                or obj:FindFirstChild("Handle")
                or obj:FindFirstChild("Head")
                or obj.PrimaryPart
                or obj:FindFirstChildWhichIsA("BasePart")
            return part and part.Position or nil
        end
        return nil
    end)
    if ok and typeof(pos) == "Vector3" then
        return pos
    end
    return nil
end

-- Teleport Code Generator
function Utils.GetJoinScript(placeId, jobId)
    return string.format('game:GetService("TeleportService"):TeleportToPlaceInstance(%s, "%s", game.Players.LocalPlayer)', tostring(placeId), tostring(jobId))
end

-- Roblox Mobile Deep Link
function Utils.GetMobileJoinLink(placeId, jobId)
    return string.format("roblox://experiences/start?placeId=%s&gameInstanceId=%s", tostring(placeId), tostring(jobId))
end

-- Viewport size helper (typeof(camSize) == "Vector2")
function Utils.GetViewport()
    local ok, camSize = pcall(function()
        local cam = workspace.CurrentCamera
        return cam and cam.ViewportSize
    end)
    if ok and typeof(camSize) == "Vector2" and camSize.X > 0 and camSize.Y > 0 then
        return camSize
    end
    return Vector2.new(1280, 720)
end

local function clampNumber(value, minValue, maxValue)
    if value < minValue then return minValue end
    if value > maxValue then return maxValue end
    return value
end

-- Mobile & PC Touch/Mouse Dragging Controller
-- Tracks activeInput immediately & listens on UserInputService.InputEnded so fast drags never stick.
function Utils.MakeDraggable(handle, target, keepInsideScreen)
    if keepInsideScreen == nil then
        keepInsideScreen = true
    end

    local controller = {
        Dragging = false,
        WasDragged = false,
    }

    local dragging = false
    local moved = false
    local activeInput = nil
    local dragInput = nil
    local dragStart = nil
    local startOffset = nil
    local connections = {}

    local function track(connection)
        connections[#connections + 1] = connection
        return connection
    end

    local function isDragInput(input)
        return input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch
    end

    local function parentOrigin()
        local parent = target.Parent
        if parent and parent.AbsolutePosition then
            return parent.AbsolutePosition
        end
        return Vector2.new(0, 0)
    end

    local function applyPosition(absX, absY)
        local parent = target.Parent
        local parentSize = parent and parent.AbsoluteSize
        if not parentSize or parentSize.X <= 0 or parentSize.Y <= 0 then
            parentSize = Utils.GetViewport()
        end

        local size = target.AbsoluteSize or Vector2.new(0, 0)
        if keepInsideScreen then
            local maxX = math.max(0, parentSize.X - size.X)
            local maxY = math.max(0, parentSize.Y - size.Y)
            absX = clampNumber(absX, 0, maxX)
            absY = clampNumber(absY, 0, maxY)
        end

        target.Position = UDim2.new(0, math.floor(absX), 0, math.floor(absY))
    end

    local function beginDrag(input)
        dragging = true
        moved = false
        activeInput = input
        dragInput = input
        controller.Dragging = true
        controller.WasDragged = false
        dragStart = input.Position
        startOffset = target.AbsolutePosition - parentOrigin()
    end

    local function endDrag()
        dragging = false
        activeInput = nil
        dragInput = nil
        controller.Dragging = false
        controller.WasDragged = moved
    end

    track(handle.InputBegan:Connect(function(input)
        if not dragging and isDragInput(input) then
            beginDrag(input)
        end
    end))

    track(handle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or (input.UserInputType == Enum.UserInputType.Touch and input == activeInput) then
            dragInput = input
        end
    end))

    track(UserInputService.InputEnded:Connect(function(input)
        if not dragging then return end
        local isSameTouch = (activeInput and activeInput.UserInputType == Enum.UserInputType.Touch and input == activeInput)
        local isMouseUp = (activeInput and activeInput.UserInputType == Enum.UserInputType.MouseButton1
            and input.UserInputType == Enum.UserInputType.MouseButton1)
        if input == activeInput or isSameTouch or isMouseUp then
            endDrag()
        end
    end))

    track(UserInputService.InputChanged:Connect(function(input)
        if not dragging or not dragStart or not startOffset then return end
        local isTrackedTouch = (activeInput and activeInput.UserInputType == Enum.UserInputType.Touch and input == activeInput)
        local isMouseMove = (activeInput and activeInput.UserInputType == Enum.UserInputType.MouseButton1
            and input.UserInputType == Enum.UserInputType.MouseMovement)
        if isTrackedTouch or isMouseMove or input == dragInput then
            local delta = input.Position - dragStart
            if math.abs(delta.X) > 3 or math.abs(delta.Y) > 3 then
                moved = true
            end
            applyPosition(startOffset.X + delta.X, startOffset.Y + delta.Y)
        end
    end))

    function controller.Destroy()
        for _, connection in ipairs(connections) do
            pcall(function()
                connection:Disconnect()
            end)
        end
        table.clear(connections)
        dragging = false
        activeInput = nil
        dragInput = nil
        controller.Dragging = false
    end

    return controller
end

-- ==========================================
-- WORKSPACE FOLDER ISOLATION & DEDUPLICATION
-- ==========================================
local DATA_FOLDER = "DeltaBloxFruits"
local CONFIG_FILE_NAME = "DeltaBlox_Config.json"
local HOP_CACHE_FILE_NAME = "DeltaBlox_HopCache.json"
local MANAGED_FILES = { CONFIG_FILE_NAME, HOP_CACHE_FILE_NAME }

local storageStats = {
    Folder = DATA_FOLDER,
    FolderReady = false,
    Migrated = {},
    DeletedDuplicates = {},
    LastCleanupAt = 0,
}

local function safeIsFolder(path)
    if type(isfolder) ~= "function" then return false, false end
    local ok, exists = pcall(isfolder, path)
    return ok, (ok and exists == true)
end

local function safeMakeFolder(path)
    if type(makefolder) ~= "function" then return false end
    local ok = pcall(makefolder, path)
    return ok
end

local function safeIsFile(path)
    if type(isfile) ~= "function" then return false, false end
    local ok, exists = pcall(isfile, path)
    return ok, (ok and exists == true)
end

local function safeReadFile(path)
    if type(readfile) ~= "function" then return nil end
    local ok, content = pcall(readfile, path)
    if ok and type(content) == "string" then
        return content
    end
    return nil
end

local function safeWriteFile(path, content)
    if type(writefile) ~= "function" then return false end
    local ok = pcall(writefile, path, content)
    return ok
end

local function safeDelFile(path)
    if type(delfile) ~= "function" then return false end
    local ok = pcall(delfile, path)
    return ok
end

local function hasPathSeparator(p)
    local s = tostring(p or "")
    return s:find("/", 1, true) ~= nil or s:find("\\", 1, true) ~= nil
end

local function extractBaseName(path)
    local s = tostring(path or ""):gsub("\\", "/")
    return s:match("([^/]+)$") or s
end

local function appendUnique(list, item)
    for _, v in ipairs(list) do
        if v == item then return end
    end
    list[#list + 1] = item
end

function Utils.GetDataFolder()
    return DATA_FOLDER
end

function Utils.GetManagedFiles()
    local copy = {}
    for i, name in ipairs(MANAGED_FILES) do
        copy[i] = name
    end
    return copy
end

function Utils.EnsureDataFolder()
    local canCheck, exists = safeIsFolder(DATA_FOLDER)
    if canCheck and exists then
        storageStats.FolderReady = true
        return true
    end

    if type(makefolder) == "function" then
        safeMakeFolder(DATA_FOLDER)
        local recheckOk, nowExists = safeIsFolder(DATA_FOLDER)
        if recheckOk then
            storageStats.FolderReady = nowExists
            return nowExists
        end
        -- Executor supports makefolder but not isfolder
        storageStats.FolderReady = true
        return true
    end

    storageStats.FolderReady = false
    return false
end

function Utils.GetDataFilePath(fileName)
    local target = tostring(fileName or CONFIG_FILE_NAME)
    if hasPathSeparator(target) then
        return target
    end
    if Utils.EnsureDataFolder() then
        return DATA_FOLDER .. "/" .. target
    end
    return target
end

-- Resolves a workspace JSON filename to DeltaBloxFruits/<fileName>.
-- Deduplication rules:
--   1. Both inside folder and root exist -> keep inside copy as main, destroy root copy.
--   2. Only root exists -> copy into folder, verify write succeeded, then destroy root copy.
--   3. Only inside exists / neither -> return inside path directly.
function Utils.ResolveDataFile(fileName)
    local target = tostring(fileName or CONFIG_FILE_NAME)
    if hasPathSeparator(target) then
        return target, "custom"
    end

    if not Utils.EnsureDataFolder() then
        return target, "no_folder_support"
    end

    local insidePath = DATA_FOLDER .. "/" .. target
    local rootPath = target
    local _, insideExists = safeIsFile(insidePath)
    local _, rootExists = safeIsFile(rootPath)

    if insideExists and rootExists then
        if safeDelFile(rootPath) then
            appendUnique(storageStats.DeletedDuplicates, rootPath)
            print("[DeltaBlox] Destroyed duplicate root file: " .. rootPath .. " (keeping " .. insidePath .. ")")
        else
            warn("[DeltaBlox] Failed to delete duplicate root file: " .. rootPath)
        end
        return insidePath, "deduped"
    elseif (not insideExists) and rootExists then
        local content = safeReadFile(rootPath)
        if content ~= nil and safeWriteFile(insidePath, content) then
            local canCheckInside, written = safeIsFile(insidePath)
            local writtenOk = (not canCheckInside) or written
            local verifyContent = safeReadFile(insidePath)
            if writtenOk and (verifyContent == nil or #verifyContent == #content) then
                if safeDelFile(rootPath) then
                    appendUnique(storageStats.Migrated, target)
                    print("[DeltaBlox] Migrated " .. rootPath .. " -> " .. insidePath .. " and removed root copy.")
                end
                return insidePath, "migrated"
            end
        end
        warn("[DeltaBlox] Migration failed for " .. rootPath .. "; using root copy safely until write succeeds.")
        return rootPath, "migration_failed"
    end

    return insidePath, insideExists and "inside" or "new"
end

-- Cleans duplicate JSON files at workspace root that also exist inside DeltaBloxFruits/.
-- Safe: only deletes a root file when an exact matching managed filename OR exact matching
-- .json filename exists inside DeltaBloxFruits/ (never touches unrelated scripts' files).
function Utils.CleanupRootDuplicates(extraFileNames)
    local result = {
        Folder = DATA_FOLDER,
        FolderReady = Utils.EnsureDataFolder(),
        Migrated = {},
        DeletedDuplicates = {},
    }
    if not result.FolderReady then
        return result
    end

    local candidates = {}
    local seen = {}
    local function addCandidate(name)
        local base = extractBaseName(name)
        if base == "" or base:find("%.%.", 1, true) then return end
        if not seen[base] then
            seen[base] = true
            candidates[#candidates + 1] = base
        end
    end

    for _, name in ipairs(MANAGED_FILES) do
        addCandidate(name)
    end
    if type(extraFileNames) == "table" then
        for _, name in ipairs(extraFileNames) do
            addCandidate(name)
        end
    end

    -- Also catch any extra *.json placed inside DeltaBloxFruits/ that has an identical duplicate at root
    if type(listfiles) == "function" then
        local okList, entries = pcall(listfiles, DATA_FOLDER)
        if okList and type(entries) == "table" then
            for _, entry in ipairs(entries) do
                local base = extractBaseName(entry)
                if base:lower():sub(-5) == ".json" and base ~= "" and not base:find("%.%.", 1, true) then
                    local insidePath = DATA_FOLDER .. "/" .. base
                    local _, insideOk = safeIsFile(insidePath)
                    local _, rootOk = safeIsFile(base)
                    if insideOk and rootOk then
                        addCandidate(base)
                    end
                end
            end
        end
    end

    for _, base in ipairs(candidates) do
        local _, status = Utils.ResolveDataFile(base)
        if status == "migrated" then
            result.Migrated[#result.Migrated + 1] = base
        elseif status == "deduped" then
            result.DeletedDuplicates[#result.DeletedDuplicates + 1] = base
        end
    end

    storageStats.LastCleanupAt = os.time()
    return result
end

function Utils.GetStorageStatus()
    local migCopy = {}
    for i, v in ipairs(storageStats.Migrated) do migCopy[i] = v end
    local delCopy = {}
    for i, v in ipairs(storageStats.DeletedDuplicates) do delCopy[i] = v end
    return {
        Folder = DATA_FOLDER,
        FolderReady = storageStats.FolderReady,
        ConfigPath = Utils.GetDataFilePath(CONFIG_FILE_NAME),
        HopCachePath = Utils.GetDataFilePath(HOP_CACHE_FILE_NAME),
        Migrated = migCopy,
        DeletedDuplicates = delCopy,
        LastCleanupAt = storageStats.LastCleanupAt,
    }
end

-- ==========================================
-- CONFIG PERSISTENCE (DeltaBloxFruits/DeltaBlox_Config.json)
-- ==========================================
local DEFAULT_CONFIG_SNAPSHOT = nil
local CONFIG_SCHEMA_VERSION = 28
local CONFIG_KEYS = {
    "ConfigVersion",
    "WebhookURL",
    "WebhookEnabled",
    "FruitFilter",
    "MinFruitRarity",
    "NotifyAllFruits",
    "DetectBosses",
    "DetectEliteBosses",
    "DetectRaidBosses",
    "DetectMirageIsland",
    "DetectFullMoon",
    "StrictFullMoon",
    "DetectSwordDealer",
    "UseRemoteCheck",
    "RemoteTimeoutSeconds",
    "AutoHop",
    "HopDelay",
    "MaxServerPlayers",
    "MinServerPlayers",
    "ServerSortOrder",
    "ExcludeFullGames",
    "HopMaxPages",
    "ServerPoolTTLSeconds",
    "HopCacheTTLSeconds",
    "RestrictedTTLSeconds",
    "FallbackRandomTeleport",
    "DirectRandomHop",
    "UseGamesApiFallback",
    "UseHybridHop",
    "PreferServerBrowser",
    "HopMode",
    "HopRegion",
    "BrowserCacheTTLSeconds",
    "BrowserListCooldownSeconds",
    "BrowserTpWaitSeconds",
    "BrowserMaxTries",
    "BrowserMaxPagesPerFetch",
    "BrowserTotalPages",
    "BrowserCooldownSeconds",
    "FastScanDelay",
    "EmptyServerHopDelay",
    "AutoStoreFruit",
    "MaxStoreRetries",
    "StoreRetryDelay",
    "SkipFullFruit",
    "FullStorageAction",
    "AutoStayOnFind",
    "AutoTeleport",
    "SoundAlert",
    "NotifyInGame",
    "AlertCooldownSeconds",
    "LargeUI",
}

local function isFiniteNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

function Utils.SnapshotConfig(Config)
    local snap = {}
    if type(Config) ~= "table" then return snap end
    for _, k in ipairs(CONFIG_KEYS) do
        local v = Config[k]
        local t = type(v)
        if t == "boolean" or t == "string" or isFiniteNumber(v) then
            snap[k] = v
        end
    end
    return snap
end

function Utils.SetDefaultConfig(snapshot)
    if type(snapshot) == "table" then
        DEFAULT_CONFIG_SNAPSHOT = snapshot
    end
end

function Utils.SanitizeConfig(Config)
    if type(Config) ~= "table" then return Config end

    Config.WebhookURL = Utils.Trim(Config.WebhookURL or "")

    if Config.FruitFilter ~= "RareOnly" and Config.FruitFilter ~= "MythicalOnly" and Config.FruitFilter ~= "All" then
        Config.FruitFilter = "RareOnly"
    end
    if Config.FruitFilter == "All" then
        Config.MinFruitRarity = 1
        Config.NotifyAllFruits = true
    elseif Config.FruitFilter == "MythicalOnly" then
        Config.MinFruitRarity = 5
        Config.NotifyAllFruits = false
    else
        Config.FruitFilter = "RareOnly"
        Config.MinFruitRarity = 4
        Config.NotifyAllFruits = false
    end

    if not isFiniteNumber(Config.ConfigVersion) or Config.ConfigVersion < CONFIG_SCHEMA_VERSION then
        Config.ConfigVersion = CONFIG_SCHEMA_VERSION
    else
        Config.ConfigVersion = math.floor(Config.ConfigVersion)
    end

    if Config.ServerSortOrder ~= "Asc" and Config.ServerSortOrder ~= "Desc" then
        Config.ServerSortOrder = "Asc"
    end

    if not isFiniteNumber(Config.HopDelay) or Config.HopDelay < 0 then
        Config.HopDelay = 12
    end

    if not isFiniteNumber(Config.MinServerPlayers) or Config.MinServerPlayers < 1 then
        Config.MinServerPlayers = 2
    else
        Config.MinServerPlayers = math.floor(Config.MinServerPlayers)
    end

    if not isFiniteNumber(Config.MaxServerPlayers) or Config.MaxServerPlayers < Config.MinServerPlayers then
        Config.MaxServerPlayers = math.max(11, Config.MinServerPlayers)
    else
        Config.MaxServerPlayers = math.floor(Config.MaxServerPlayers)
    end

    if not isFiniteNumber(Config.HopMaxPages) then
        Config.HopMaxPages = 2
    else
        Config.HopMaxPages = math.max(1, math.min(5, math.floor(Config.HopMaxPages)))
    end

    if not isFiniteNumber(Config.ServerPoolTTLSeconds) then
        Config.ServerPoolTTLSeconds = 180
    else
        Config.ServerPoolTTLSeconds = math.max(10, math.min(600, math.floor(Config.ServerPoolTTLSeconds)))
    end

    if type(Config.FallbackRandomTeleport) ~= "boolean" then
        Config.FallbackRandomTeleport = true
    end

    if type(Config.DirectRandomHop) ~= "boolean" then
        Config.DirectRandomHop = false
    end

    if type(Config.UseGamesApiFallback) ~= "boolean" then
        Config.UseGamesApiFallback = false
    end

    if type(Config.UseHybridHop) ~= "boolean" then
        Config.UseHybridHop = true
    end

    if type(Config.PreferServerBrowser) ~= "boolean" then
        Config.PreferServerBrowser = true
    end

    if not isFiniteNumber(Config.BrowserMaxPagesPerFetch) then
        Config.BrowserMaxPagesPerFetch = 3
    else
        Config.BrowserMaxPagesPerFetch = math.max(1, math.min(20, math.floor(Config.BrowserMaxPagesPerFetch)))
    end

    if not isFiniteNumber(Config.BrowserTotalPages) then
        Config.BrowserTotalPages = 100
    else
        Config.BrowserTotalPages = math.max(10, math.min(200, math.floor(Config.BrowserTotalPages)))
    end

    if not isFiniteNumber(Config.BrowserCooldownSeconds) then
        Config.BrowserCooldownSeconds = 180
    else
        Config.BrowserCooldownSeconds = math.max(30, math.min(900, math.floor(Config.BrowserCooldownSeconds)))
    end

    if not isFiniteNumber(Config.FastScanDelay) or Config.FastScanDelay < 0 then
        Config.FastScanDelay = 0.8
    else
        Config.FastScanDelay = math.min(10, Config.FastScanDelay)
    end

    if not isFiniteNumber(Config.EmptyServerHopDelay) or Config.EmptyServerHopDelay < 0 then
        Config.EmptyServerHopDelay = 0.1
    else
        Config.EmptyServerHopDelay = math.min(30, Config.EmptyServerHopDelay)
    end

    if type(Config.AutoStoreFruit) ~= "boolean" then
        Config.AutoStoreFruit = true
    end

    if not isFiniteNumber(Config.MaxStoreRetries) then
        Config.MaxStoreRetries = 2
    else
        Config.MaxStoreRetries = math.max(1, math.min(5, math.floor(Config.MaxStoreRetries)))
    end

    if not isFiniteNumber(Config.StoreRetryDelay) or Config.StoreRetryDelay < 0.05 then
        Config.StoreRetryDelay = 0.3
    else
        Config.StoreRetryDelay = math.min(3, Config.StoreRetryDelay)
    end

    if type(Config.SkipFullFruit) ~= "boolean" then
        Config.SkipFullFruit = true
    end

    if Config.FullStorageAction ~= "Hop" and Config.FullStorageAction ~= "Stop" then
        Config.FullStorageAction = "Hop"
    end

    if not isFiniteNumber(Config.HopCacheTTLSeconds) or Config.HopCacheTTLSeconds < 60 then
        Config.HopCacheTTLSeconds = 1800
    end

    if not isFiniteNumber(Config.RestrictedTTLSeconds) then
        Config.RestrictedTTLSeconds = 600
    else
        Config.RestrictedTTLSeconds = math.max(60, math.min(3600, math.floor(Config.RestrictedTTLSeconds)))
    end

    if not isFiniteNumber(Config.RemoteTimeoutSeconds) then
        Config.RemoteTimeoutSeconds = 3
    else
        Config.RemoteTimeoutSeconds = math.max(1, math.min(10, math.floor(Config.RemoteTimeoutSeconds)))
    end

    if not isFiniteNumber(Config.AlertCooldownSeconds) or Config.AlertCooldownSeconds < 0 then
        Config.AlertCooldownSeconds = 120
    end

    if Config.HopMode ~= "Random" and Config.HopMode ~= "LowPop" and Config.HopMode ~= "LowBounty" then
        Config.HopMode = "Random"
    end

    if Config.HopRegion ~= "All" and Config.HopRegion ~= "SG" and Config.HopRegion ~= "Asia" then
        Config.HopRegion = "All"
    end

    if not isFiniteNumber(Config.BrowserCacheTTLSeconds) then
        Config.BrowserCacheTTLSeconds = 120
    else
        Config.BrowserCacheTTLSeconds = math.max(30, math.min(600, math.floor(Config.BrowserCacheTTLSeconds)))
    end

    if not isFiniteNumber(Config.BrowserListCooldownSeconds) then
        Config.BrowserListCooldownSeconds = 5
    else
        Config.BrowserListCooldownSeconds = math.max(2, math.min(30, math.floor(Config.BrowserListCooldownSeconds)))
    end

    if not isFiniteNumber(Config.BrowserTpWaitSeconds) then
        Config.BrowserTpWaitSeconds = 8
    else
        Config.BrowserTpWaitSeconds = math.max(4, math.min(20, math.floor(Config.BrowserTpWaitSeconds)))
    end

    if not isFiniteNumber(Config.BrowserMaxTries) then
        Config.BrowserMaxTries = 3
    else
        Config.BrowserMaxTries = math.max(1, math.min(5, math.floor(Config.BrowserMaxTries)))
    end

    if type(Config.LargeUI) ~= "boolean" then
        Config.LargeUI = true
    end

    return Config
end

function Utils.LoadConfig(Config, fileName)
    if type(Config) ~= "table" then return false end
    local rawName = fileName or CONFIG_FILE_NAME
    if type(readfile) ~= "function" or type(isfile) ~= "function" then
        Utils.SanitizeConfig(Config)
        return false
    end

    local targetFile = Utils.ResolveDataFile(rawName)
    local loaded = false
    local loadedVersion = 0
    local okCheck, exists = safeIsFile(targetFile)
    if okCheck and exists then
        pcall(function()
            local content = readfile(targetFile)
            local data = Utils.JsonDecode(content)
            if type(data) == "table" then
                loadedVersion = tonumber(data.ConfigVersion) or 0
                for _, k in ipairs(CONFIG_KEYS) do
                    local val = data[k]
                    if val ~= nil and type(val) == type(Config[k]) then
                        if type(val) ~= "number" or isFiniteNumber(val) then
                            Config[k] = val
                        end
                    end
                end
                loaded = true
            end
        end)
    end

    local needsUpgradeSave = false
    if loaded and loadedVersion < 25 then
        -- One-time upgrade from legacy (< v2.5) aggressive hopper settings that trigger HTTP 429
        Config.ServerSortOrder = "Asc"
        Config.HopMaxPages = math.min(tonumber(Config.HopMaxPages) or 2, 2)
        Config.ServerPoolTTLSeconds = math.max(tonumber(Config.ServerPoolTTLSeconds) or 180, 180)
        Config.HopDelay = math.max(tonumber(Config.HopDelay) or 12, 12)
        Config.MinServerPlayers = math.min(tonumber(Config.MinServerPlayers) or 2, 2)
        Config.MaxServerPlayers = math.max(tonumber(Config.MaxServerPlayers) or 11, 11)
        Config.FallbackRandomTeleport = true
        Config.DirectRandomHop = false
        needsUpgradeSave = true
        print("[DeltaBlox] Upgraded hopper config -> v2.5 (anti-429 + random fallback).")
    end
    if loaded and loadedVersion < 26 then
        -- One-time upgrade to v2.6 (hybrid __ServerBrowser + fast empty-server hop + skip full fruit)
        if type(Config.UseHybridHop) ~= "boolean" then Config.UseHybridHop = true end
        if type(Config.PreferServerBrowser) ~= "boolean" then Config.PreferServerBrowser = true end
        if not isFiniteNumber(Config.FastScanDelay) then Config.FastScanDelay = 0.8 end
        if not isFiniteNumber(Config.EmptyServerHopDelay) then Config.EmptyServerHopDelay = 0.1 end
        if type(Config.AutoStoreFruit) ~= "boolean" then Config.AutoStoreFruit = true end
        if type(Config.SkipFullFruit) ~= "boolean" then Config.SkipFullFruit = true end
        if Config.FullStorageAction ~= "Hop" and Config.FullStorageAction ~= "Stop" then
            Config.FullStorageAction = "Hop"
        end
        Config.ConfigVersion = 26
        needsUpgradeSave = true
        print("[DeltaBlox] Upgraded hopper config -> v2.6 (hybrid + fast empty hop + skip full fruit).")
    end
    if loaded and loadedVersion < 27 then
        -- One-time upgrade to v2.6.1 (0% HTTP 429 default + faster lock/scan/hop timings)
        Config.UseGamesApiFallback = false
        Config.BrowserMaxPagesPerFetch = math.min(tonumber(Config.BrowserMaxPagesPerFetch) or 3, 3)
        Config.FastScanDelay = math.min(tonumber(Config.FastScanDelay) or 0.8, 0.8)
        Config.EmptyServerHopDelay = math.min(tonumber(Config.EmptyServerHopDelay) or 0.1, 0.1)
        Config.ConfigVersion = 27
        needsUpgradeSave = true
        print("[DeltaBlox] Upgraded hopper config -> v2.6.1 (zero-429 default + fast hop).")
    end
    if loaded and loadedVersion < CONFIG_SCHEMA_VERSION then
        -- One-time upgrade to v2.6.2 (anti-773 defaults + __ServerBrowser filters + LargeUI)
        Config.UseHybridHop = true
        Config.PreferServerBrowser = true
        Config.FallbackRandomTeleport = false
        Config.DirectRandomHop = false
        Config.UseGamesApiFallback = false
        if Config.HopMode ~= "Random" and Config.HopMode ~= "LowPop" and Config.HopMode ~= "LowBounty" then
            Config.HopMode = "Random"
        end
        if Config.HopRegion ~= "All" and Config.HopRegion ~= "SG" and Config.HopRegion ~= "Asia" then
            Config.HopRegion = "All"
        end
        if type(Config.LargeUI) ~= "boolean" then
            Config.LargeUI = true
        end
        Config.ConfigVersion = CONFIG_SCHEMA_VERSION
        needsUpgradeSave = true
        print("[DeltaBlox] Upgraded hopper config -> v2.6.2 (anti-773 + ServerBrowser + LargeUI).")
    end

    Utils.SanitizeConfig(Config)
    if needsUpgradeSave and type(writefile) == "function" then
        Utils.SaveConfig(Config, rawName)
    end
    return loaded
end

function Utils.SaveConfig(Config, fileName)
    if type(Config) ~= "table" or type(writefile) ~= "function" then
        return false
    end
    local rawName = fileName or CONFIG_FILE_NAME
    Utils.SanitizeConfig(Config)
    local payload = Utils.SnapshotConfig(Config)
    local targetFile = Utils.GetDataFilePath(rawName)
    local ok = safeWriteFile(targetFile, Utils.JsonEncode(payload))

    -- If saving inside DATA_FOLDER succeeded, destroy any stray root duplicate
    if ok and (not hasPathSeparator(rawName)) and targetFile ~= rawName then
        local _, rootExists = safeIsFile(rawName)
        if rootExists and safeDelFile(rawName) then
            appendUnique(storageStats.DeletedDuplicates, rawName)
            print("[DeltaBlox] Destroyed stray root duplicate on save: " .. rawName)
        end
    end
    return ok
end

function Utils.ResetConfig(Config, defaults, fileName)
    if type(Config) ~= "table" then return false end
    local src = defaults or DEFAULT_CONFIG_SNAPSHOT
    if type(src) == "table" then
        for _, k in ipairs(CONFIG_KEYS) do
            if src[k] ~= nil then
                Config[k] = src[k]
            end
        end
    end
    Utils.SanitizeConfig(Config)

    local rawName = fileName or CONFIG_FILE_NAME
    local targetFile = Utils.GetDataFilePath(rawName)
    if type(delfile) == "function" and type(isfile) == "function" then
        local _, existsInside = safeIsFile(targetFile)
        if existsInside then
            safeDelFile(targetFile)
        end
        if (not hasPathSeparator(rawName)) and targetFile ~= rawName then
            local _, existsRoot = safeIsFile(rawName)
            if existsRoot then
                safeDelFile(rawName)
            end
        end
    else
        Utils.SaveConfig(Config, rawName)
    end
    return true
end

return Utils
end)()

local Config = (function()
-- src/config.lua
--[[
    Blox Fruits Server Finder - User Configuration (v2.6.2 __ServerBrowser + UI Upgrade)
    Edit directly or toggle in real-time via the UI.
    Settings are persisted inside executor workspace folder:
      DeltaBloxFruits/DeltaBlox_Config.json
    Any duplicate root DeltaBlox_Config.json / DeltaBlox_HopCache.json is migrated
    (if needed) and removed automatically so the copy inside DeltaBloxFruits/ is main.
]]

local Config = {
    -- Internal Config Schema Version (triggers one-time v2.6.2 upgrade from < 28)
    ConfigVersion = 28,

    -- Discord Webhook Settings
    WebhookURL = "",
    WebhookEnabled = false,

    -- Fruit Scan Filter
    -- Options: "RareOnly" (Legendary & Mythical), "MythicalOnly", "All"
    FruitFilter = "RareOnly",
    MinFruitRarity = 4, -- 4 = Legendary & Mythical, 5 = Mythical only, 1 = All
    NotifyAllFruits = false,

    -- Boss Detectors
    DetectBosses = true,       -- Regular island bosses (Tier = "Boss")
    DetectEliteBosses = true,  -- Sea 3 Elite Pirates (Urban, Deandre, Diablo)
    DetectRaidBosses = true,   -- Raid & Special bosses (rip_indra, Dough King, Darkbeard, Tyrant of the Skies, etc.)

    -- World Event Detectors
    DetectMirageIsland = false, -- Mirage Island & Kitsune Island
    DetectFullMoon = false,     -- Full Moon texture check (strict verified ID by default)
    StrictFullMoon = true,      -- true = only match verified ID 9709149431 (avoids unverified alt ID)
    DetectSwordDealer = true,   -- Sea 2 Legendary Sword Dealer (Saishi, Oroshi, Shizu)

    -- Optional Read-Only Remote Check (CommF_)
    UseRemoteCheck = false,
    RemoteTimeoutSeconds = 3,   -- Prevent hanging InvokeServer from freezing scan/AutoHop (1..10s)

    -- Server Hopper Settings (v2.6.2 Anti-773 & Anti-429)
    AutoHop = false,
    HopDelay = 12,                  -- Seconds to wait before hopping when holding a target
    MaxServerPlayers = 10,          -- <=3, <=6, <=8, <=10, or 11 (Any < 12)
    MinServerPlayers = 2,           -- Used by Games API fallback
    ServerSortOrder = "Asc",        -- "Asc" or "Desc" (Games API fallback only)
    ExcludeFullGames = true,        -- Sends excludeFullGames=true to Roblox Games v1 API
    HopMaxPages = 2,                -- Max API pages per refresh (prevents HTTP 429 burst)
    ServerPoolTTLSeconds = 180,     -- Reuse cached API servers across hops for 3 min
    HopCacheTTLSeconds = 1800,      -- Expire visited JobId cache entries after 30 minutes
    RestrictedTTLSeconds = 600,     -- Blacklist JobIds returning Error 773 / Unauthorized for 10 min
    FallbackRandomTeleport = false, -- Default false (prevents Error 773 from client TeleportService)
    DirectRandomHop = false,        -- Default false (matchmaking can trigger Error 773)
    UseGamesApiFallback = false,    -- Default false (0% HTTP 429); true = optional fallback

    -- Verified __ServerBrowser Settings (v2.6.2)
    UseHybridHop = true,            -- true = try __ServerBrowser("list") + ("teleport") first
    PreferServerBrowser = true,     -- Primary source: ReplicatedStorage.__ServerBrowser (0 HTTP)
    HopMode = "Random",             -- "Random" | "LowPop" | "LowBounty"
    HopRegion = "All",              -- "All" | "SG" | "Asia"
    BrowserCacheTTLSeconds = 120,   -- Reuse __ServerBrowser list across hops (seconds)
    BrowserListCooldownSeconds = 5, -- Min cooldown between InvokeServer("list") calls
    BrowserTpWaitSeconds = 8,       -- Wait timeout per candidate teleport
    BrowserMaxTries = 3,            -- Max candidates attempted per HopOnce
    BrowserMaxPagesPerFetch = 3,    -- Legacy compatibility
    BrowserTotalPages = 100,        -- Legacy compatibility
    BrowserCooldownSeconds = 180,   -- Legacy compatibility
    FastScanDelay = 0.8,            -- Short settle delay after join before first scan
    EmptyServerHopDelay = 0.1,      -- Fast hop delay when server has no target / all fruits handled

    -- Auto-Store & Full Storage Handling
    AutoStoreFruit = true,          -- Try CommF_ StoreFruit after AutoTeleport picks up a fruit tool
    MaxStoreRetries = 2,            -- Max StoreFruit retry attempts before treating storage as full
    StoreRetryDelay = 0.3,          -- Seconds between StoreFruit attempts
    SkipFullFruit = true,           -- Skip full fruits (never drop) and continue/hop immediately
    FullStorageAction = "Hop",      -- "Hop" (skip & continue hopping) or "Stop" (halt AutoHop)

    -- Alert / Behavior / UI Settings
    AutoStayOnFind = true,
    AutoTeleport = false,
    SoundAlert = true,
    NotifyInGame = true,
    AlertCooldownSeconds = 120,     -- Anti-spam cooldown per target inside the same server JobId
    LargeUI = true,                 -- true = 540x352 Large mobile UI, false = Compact 448x298

    -- Internal Cache (never persisted to DeltaBlox_Config.json)
    VisitedJobIds = {},
}

return Config
end)()

local Detector = (function()
-- src/modules/detector.lua
--[[
    Blox Fruits Detector Module (v2.4 Patched)
    - Exact-first + gated substring fruit matching (prevents Door/IceCastle/ControlPanel/non-fruit false positives)
    - Inspects fruit attributes (OriginalName/FruitName) & only Tool/Model/BasePart direct children
    - No Vector3.new(0,0,0) void fallback on fruits/bosses
    - Proper boss Sea check, [Lv. ...] suffix stripping, rip_indra True Form variants, min 1% HP while alive
    - Mirage Island & Kitsune Island across _WorldOrigin.Locations, Workspace.Map, and Workspace (returns Instance + Distance)
    - Full Moon BoolValue .Value == true fix + verified ID 9709149431
    - Strict Sea 2 "Legendary Sword Dealer" check (never matches ordinary sword dealers)
    - Hardened read-only CommF_ ("EliteHunter", "Progress") with Sea 3 guard, timeout,
      negative caching per JobId, safe table formatting, and read-only Remote Inspector
]]

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")

local Detector = {}

local remoteCache = {
    JobId = nil,
    Attempted = false,
    EliteProgress = nil,
    Status = "idle",
    CheckedAt = 0,
}
local remoteCallSeq = 0

local function formatRemoteValue(val, Utils)
    local t = type(val)
    if t == "string" then
        local trimmed = (Utils and Utils.Trim and Utils.Trim(val)) or val
        return trimmed ~= "" and trimmed or nil
    elseif t == "number" or t == "boolean" then
        return tostring(val)
    elseif t == "table" then
        local encoded = Utils and Utils.JsonEncode and Utils.JsonEncode(val) or nil
        if type(encoded) == "string" and encoded ~= "{}" then
            if #encoded > 120 then
                return string.sub(encoded, 1, 117) .. "..."
            end
            return encoded
        end
        local parts = {}
        local count = 0
        for k, v in pairs(val) do
            count = count + 1
            if count > 6 then
                parts[#parts + 1] = "..."
                break
            end
            parts[#parts + 1] = tostring(k) .. "=" .. tostring(v)
        end
        return (#parts > 0) and ("{" .. table.concat(parts, ", ") .. "}") or "empty table"
    end
    return tostring(val)
end

function Detector.ResetRemoteCache()
    remoteCallSeq = remoteCallSeq + 1
    remoteCache.JobId = nil
    remoteCache.Attempted = false
    remoteCache.EliteProgress = nil
    remoteCache.Status = "idle"
    remoteCache.CheckedAt = 0
end

local cachedFruitIndex = nil
local cachedFruitsRef = nil

local function getSeaFallback(Utils)
    if Utils and Utils.GetCurrentSea then
        return Utils.GetCurrentSea()
    end
    local pid = game.PlaceId
    if pid == 2753915549 then return 1
    elseif pid == 4442272183 then return 2
    elseif pid == 7449423635 then return 3
    end
    return 0
end

local function normalizeKey(str)
    if not str then return "" end
    local s = tostring(str):lower()
    s = s:gsub("fruit", "")
    s = s:gsub("[%s%-_%.,%(%)]+", "")
    return s
end

local function stripBossSuffix(str)
    if not str then return "" end
    local s = tostring(str)
    s = s:gsub("%s*%[.-%]%s*$", "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

local function buildFruitIndex(Constants)
    if cachedFruitIndex and cachedFruitsRef == Constants.Fruits then
        return cachedFruitIndex
    end

    local exact = {}
    local sortedKeys = {}

    for fruitName, data in pairs(Constants.Fruits) do
        local norm = normalizeKey(fruitName)
        exact[norm] = { Name = fruitName, Data = data }
        sortedKeys[#sortedKeys + 1] = { Norm = norm, Name = fruitName, Data = data }
    end

    if Constants.FruitAliases then
        for alias, targetName in pairs(Constants.FruitAliases) do
            local targetData = Constants.Fruits[targetName]
            if targetData then
                local normAlias = normalizeKey(alias)
                exact[normAlias] = { Name = targetName, Data = targetData }
                sortedKeys[#sortedKeys + 1] = { Norm = normAlias, Name = targetName, Data = targetData }
            end
        end
    end

    table.sort(sortedKeys, function(a, b)
        return #a.Norm > #b.Norm
    end)

    cachedFruitsRef = Constants.Fruits
    cachedFruitIndex = { Exact = exact, Sorted = sortedKeys }
    return cachedFruitIndex
end

-- Exact match + legacy doubled name (e.g. "Dark-Dark"); substring only when allowSubstring == true
local function findFruitData(rawName, Constants, allowSubstring)
    local norm = normalizeKey(rawName)
    if #norm < 3 then
        return nil, nil
    end

    local index = buildFruitIndex(Constants)
    local exactHit = index.Exact[norm]
    if exactHit then
        return exactHit.Name, exactHit.Data
    end

    -- Handle Blox Fruits legacy doubled names like "Dark-Dark" -> "darkdark"
    if #norm >= 6 and (#norm % 2 == 0) then
        local halfLen = #norm / 2
        local firstHalf = string.sub(norm, 1, halfLen)
        local secondHalf = string.sub(norm, halfLen + 1)
        if firstHalf == secondHalf and index.Exact[firstHalf] then
            local hit = index.Exact[firstHalf]
            return hit.Name, hit.Data
        end
    end

    if allowSubstring then
        for _, entry in ipairs(index.Sorted) do
            if #entry.Norm >= 3 and string.find(norm, entry.Norm, 1, true) then
                return entry.Name, entry.Data
            end
        end
    end

    return nil, nil
end

local function getPlayerPos()
    local player = Players.LocalPlayer
    local char = player and player.Character
    local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head"))
    return root and root.Position or nil
end

-- 1. Scan for Spawned Fruits in Workspace root
function Detector.ScanFruits(Config, Constants)
    local foundFruits = {}
    local myPos = getPlayerPos()
    local seen = {}

    pcall(function()
        for _, obj in ipairs(Workspace:GetChildren()) do
            if not seen[obj] and (obj:IsA("Tool") or obj:IsA("Model")) then
                local isCharacter = (Players:GetPlayerFromCharacter(obj) ~= nil)
                    or (obj:FindFirstChildOfClass("Humanoid") ~= nil)

                if not isCharacter then
                    local rawName = obj.Name
                    local lowerRaw = rawName:lower()
                    local isToolObj = obj:IsA("Tool")
                    local hasFruitWord = (lowerRaw:find("fruit", 1, true) ~= nil)
                    local looksLikeWeapon = (lowerRaw:find("sword", 1, true) ~= nil)
                        or (lowerRaw:find("dark blade", 1, true) ~= nil)
                        or (lowerRaw:find("katana", 1, true) ~= nil)
                        or (lowerRaw:find("cutlass", 1, true) ~= nil)

                    local allowSub = hasFruitWord or (isToolObj and not looksLikeWeapon)
                    local fruitBase, fruitData = nil, nil

                    if not looksLikeWeapon then
                        fruitBase, fruitData = findFruitData(rawName, Constants, allowSub)
                    end

                    -- Check common Blox Fruits attributes for spawned fruits
                    if not fruitData then
                        local attrName = obj:GetAttribute("OriginalName") or obj:GetAttribute("FruitName")
                        if type(attrName) == "string" and #attrName >= 3 then
                            local attrHasFruit = attrName:lower():find("fruit", 1, true) ~= nil
                            fruitBase, fruitData = findFruitData(attrName, Constants, attrHasFruit or hasFruitWord)
                        end
                    end

                    -- Inspect direct Tool/Model/BasePart children only for fruit wrappers / Handle models
                    if not fruitData and (hasFruitWord or obj:FindFirstChild("Handle")) then
                        for _, child in ipairs(obj:GetChildren()) do
                            if child:IsA("Tool") or child:IsA("Model") or child:IsA("BasePart") then
                                local cLower = child.Name:lower()
                                local cAllowSub = (cLower:find("fruit", 1, true) ~= nil)
                                    or (hasFruitWord and child:IsA("Tool"))
                                fruitBase, fruitData = findFruitData(child.Name, Constants, cAllowSub)
                                if fruitData then break end
                            end
                        end
                    end

                    if fruitData then
                        seen[obj] = true
                        local handle = obj:FindFirstChild("Handle") or obj:FindFirstChildWhichIsA("BasePart")
                        local pos = handle and handle.Position or nil
                        local dist = (myPos and pos) and math.floor((myPos - pos).Magnitude) or 0

                        local rarity = fruitData.Rarity or 1
                        local isIncluded = false
                        if Config.FruitFilter == "All" or Config.NotifyAllFruits then
                            isIncluded = true
                        elseif Config.FruitFilter == "MythicalOnly" then
                            isIncluded = (rarity == 5)
                        else
                            isIncluded = (rarity >= (Config.MinFruitRarity or 4))
                        end

                        if isIncluded then
                            foundFruits[#foundFruits + 1] = {
                                Name = fruitBase .. " Fruit",
                                BaseName = fruitBase,
                                English = fruitData.English or fruitBase,
                                Rarity = rarity,
                                RarityName = Constants.RarityNames[rarity] or "Unknown",
                                Price = fruitData.Price or 0,
                                Instance = obj,
                                Position = pos,
                                Distance = dist,
                            }
                        end
                    end
                end
            end
        end
    end)

    table.sort(foundFruits, function(a, b)
        if a.Rarity ~= b.Rarity then
            return a.Rarity > b.Rarity
        end
        return (a.Distance or 0) < (b.Distance or 0)
    end)

    return foundFruits
end

-- 2. Scan for Active Bosses (respects Sea, [Lv. ...] suffix, tiers, and min 1% HP while alive)
function Detector.ScanBosses(Config, Constants, Utils)
    local foundBosses = {}
    local myPos = getPlayerPos()
    local currentSea = getSeaFallback(Utils)
    local seen = {}

    local function lookupBoss(rawName)
        local cleanName = stripBossSuffix(rawName)
        local eliteInfo = Constants.EliteBosses[rawName] or Constants.EliteBosses[cleanName]
        local bossInfo = Constants.SpecialBosses[rawName] or Constants.SpecialBosses[cleanName]
        local matchedName = (eliteInfo and (Constants.EliteBosses[rawName] and rawName or cleanName))
            or (bossInfo and (Constants.SpecialBosses[rawName] and rawName or cleanName))
            or rawName
        return eliteInfo, bossInfo, matchedName
    end

    local function inspectEnemy(npc)
        if seen[npc] or not npc:IsA("Model") then return end
        if Players:GetPlayerFromCharacter(npc) then return end

        local humanoid = npc:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 then return end

        local eliteInfo, bossInfo, matchedName = lookupBoss(npc.Name)
        if not eliteInfo and not bossInfo then return end

        local rootPart = npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChild("Head") or npc.PrimaryPart
        local pos = rootPart and rootPart.Position or nil
        local dist = (myPos and pos) and math.floor((myPos - pos).Magnitude) or 0
        local maxHp = math.max(humanoid.MaxHealth or 1, 1)
        local rawPct = math.floor((humanoid.Health / maxHp) * 100)
        local hpPercent = math.clamp(rawPct, humanoid.Health > 0 and 1 or 0, 100)

        if eliteInfo and Config.DetectEliteBosses then
            local seaMatch = (not eliteInfo.Sea) or currentSea == 0 or eliteInfo.Sea == currentSea
            if seaMatch then
                seen[npc] = true
                foundBosses[#foundBosses + 1] = {
                    Name = matchedName,
                    Type = "Elite",
                    English = eliteInfo.English or matchedName,
                    Title = eliteInfo.Title or matchedName,
                    Health = math.floor(humanoid.Health),
                    MaxHealth = math.floor(maxHp),
                    HealthPercent = hpPercent,
                    Position = pos,
                    Distance = dist,
                    Instance = npc,
                }
                return
            end
        end

        if bossInfo then
            local seaMatch = (not bossInfo.Sea) or currentSea == 0 or bossInfo.Sea == currentSea
            local tier = bossInfo.Tier or "Boss"
            local isRaidOrSpecial = (tier == "Raid" or tier == "Special")
            local wantThis = seaMatch and (
                (isRaidOrSpecial and Config.DetectRaidBosses)
                or ((not isRaidOrSpecial) and Config.DetectBosses)
            )

            if wantThis then
                seen[npc] = true
                foundBosses[#foundBosses + 1] = {
                    Name = matchedName,
                    Type = tier,
                    English = bossInfo.English or matchedName,
                    Title = matchedName,
                    Health = math.floor(humanoid.Health),
                    MaxHealth = math.floor(maxHp),
                    HealthPercent = hpPercent,
                    Position = pos,
                    Distance = dist,
                    Instance = npc,
                }
            end
        end
    end

    pcall(function()
        local enemiesFolder = Workspace:FindFirstChild("Enemies")
        if enemiesFolder then
            for _, enemy in ipairs(enemiesFolder:GetChildren()) do
                inspectEnemy(enemy)
            end
        end

        local npcsFolder = Workspace:FindFirstChild("NPCs")
        if npcsFolder then
            for _, npc in ipairs(npcsFolder:GetChildren()) do
                inspectEnemy(npc)
            end
        end

        for _, model in ipairs(Workspace:GetChildren()) do
            if model:IsA("Model") and not seen[model] then
                local eliteInfo, bossInfo = lookupBoss(model.Name)
                if eliteInfo or bossInfo then
                    inspectEnemy(model)
                end
            end
        end
    end)

    local tierWeight = { Raid = 1, Elite = 2, Special = 3, Boss = 4 }
    table.sort(foundBosses, function(a, b)
        local wa = tierWeight[a.Type] or 5
        local wb = tierWeight[b.Type] or 5
        if wa ~= wb then return wa < wb end
        return (a.Distance or 0) < (b.Distance or 0)
    end)

    return foundBosses
end

-- 3. Scan for Mirage Island & Kitsune Island
function Detector.ScanMirageIsland()
    local result = { Found = false, Name = nil, Type = nil, Position = nil, Distance = 0, Instance = nil }
    local myPos = getPlayerPos()

    pcall(function()
        local function checkObject(obj)
            if not (obj:IsA("BasePart") or obj:IsA("Model") or obj:IsA("Folder")) then return false end
            if Players:GetPlayerFromCharacter(obj) then return false end

            local lower = obj.Name:lower()
            local friendly, typ = nil, nil
            if lower:find("mirage", 1, true) then
                friendly, typ = "Mirage Island", "Mirage"
            elseif lower:find("kitsune island", 1, true) or lower:find("kitsuneisland", 1, true) then
                friendly, typ = "Kitsune Island", "Kitsune"
            end
            if not friendly then return false end

            local part = obj:IsA("BasePart") and obj
                or ((obj:IsA("Model") and (obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")))
                    or obj:FindFirstChildWhichIsA("BasePart", true))
                or nil
            local pos = part and part.Position or nil

            result.Found = true
            result.Name = friendly
            result.Type = typ
            result.Position = pos
            result.Distance = (myPos and pos) and math.floor((myPos - pos).Magnitude) or 0
            result.Instance = part or obj
            return true
        end

        local worldOrigin = Workspace:FindFirstChild("_WorldOrigin")
        local locations = worldOrigin and worldOrigin:FindFirstChild("Locations")
        if locations then
            for _, loc in ipairs(locations:GetChildren()) do
                if checkObject(loc) then return end
            end
        end

        local mapFolder = Workspace:FindFirstChild("Map")
        if mapFolder then
            for _, child in ipairs(mapFolder:GetChildren()) do
                if checkObject(child) then return end
            end
        end

        for _, child in ipairs(Workspace:GetChildren()) do
            if checkObject(child) then return end
        end
    end)

    return result
end

-- 4. Scan for Full Moon (verified MoonTextureId 9709149431 + strict BoolValue check)
function Detector.ScanFullMoon(Constants, Config)
    local result = {
        IsFullMoon = false,
        MoonPercent = 0,
        ClockTime = Lighting.ClockTime,
        Description = "No Full Moon",
        TextureId = "",
    }

    pcall(function()
        local sky = Lighting:FindFirstChildOfClass("Sky")
        if sky and sky.MoonTextureId then
            local texId = tostring(sky.MoonTextureId)
            result.TextureId = texId

            if Config and Config.StrictFullMoon == false then
                for _, id in ipairs(Constants.LegacyFullMoonIds or { "9709149431" }) do
                    if string.find(texId, id, 1, true) then
                        result.IsFullMoon = true
                        result.MoonPercent = 100
                        result.Description = "Full Moon Match (ID " .. id .. ")"
                        return
                    end
                end
            else
                local verifiedId = Constants.VerifiedFullMoonId or "9709149431"
                if string.find(texId, verifiedId, 1, true) then
                    result.IsFullMoon = true
                    result.MoonPercent = 100
                    result.Description = "Full Moon (Verified 9709149431)"
                    return
                end
            end
        end

        local fullMoonTag = Lighting:FindFirstChild("FullMoon")
        if fullMoonTag == nil then
            fullMoonTag = Lighting:GetAttribute("FullMoon")
        end
        if fullMoonTag == true
            or (typeof(fullMoonTag) == "Instance" and fullMoonTag:IsA("BoolValue") and fullMoonTag.Value == true) then
            result.IsFullMoon = true
            result.MoonPercent = 100
            result.Description = "Full Moon Attribute Active"
            return
        end

        local moonPhaseObj = Lighting:FindFirstChild("MoonPhase")
        if moonPhaseObj and moonPhaseObj:IsA("ValueBase") then
            local raw = tonumber(moonPhaseObj.Value)
            if raw then
                if raw > 1 and raw <= 100 then
                    result.MoonPercent = math.floor(raw)
                    if raw >= 95 then
                        result.IsFullMoon = true
                        result.Description = string.format("Full Moon (%d%%)", result.MoonPercent)
                    end
                elseif raw > 0 and raw <= 1 then
                    result.MoonPercent = math.floor(raw * 100)
                    if raw >= 0.95 then
                        result.IsFullMoon = true
                        result.Description = string.format("Full Moon (%d%%)", result.MoonPercent)
                    end
                end
            end
        end
    end)

    return result
end

-- 5. Scan for Legendary Sword Dealer (strictly Sea 2 or unknown sea, exact phrasing only)
function Detector.ScanLegendarySwordDealer(Utils)
    local result = { Found = false, Location = nil, Distance = 0, Instance = nil }

    local currentSea = getSeaFallback(Utils)
    if currentSea ~= 0 and currentSea ~= 2 then
        return result
    end

    local myPos = getPlayerPos()

    pcall(function()
        local function checkFolder(folder)
            if not folder then return false end
            for _, npc in ipairs(folder:GetChildren()) do
                if npc:IsA("Model") and not Players:GetPlayerFromCharacter(npc) then
                    local lower = npc.Name:lower()
                    if npc.Name == "Legendary Sword Dealer"
                        or lower:find("legendary sword dealer", 1, true) then
                        result.Found = true
                        local hrp = npc:FindFirstChild("HumanoidRootPart")
                            or npc:FindFirstChild("Head")
                            or (npc:IsA("Model") and npc.PrimaryPart)
                        local pos = hrp and hrp.Position or nil
                        result.Location = pos
                        result.Distance = (myPos and pos) and math.floor((myPos - pos).Magnitude) or 0
                        result.Instance = npc
                        return true
                    end
                end
            end
            return false
        end

        if checkFolder(Workspace:FindFirstChild("NPCs")) then return end
        checkFolder(Workspace)
    end)

    return result
end

-- 6. Optional read-only CommF_ check (strictly EliteHunter Progress in Sea 3; never buys swords)
--    Hardened: Sea 3 check, timeout guard, negative cache per JobId, safe formatting.
function Detector.GetEliteProgressSafe(Config, Utils, forceRefresh)
    if not (Config and Config.UseRemoteCheck) then
        return nil
    end

    local currentJobId = tostring(game.JobId or "")
    if remoteCache.JobId ~= currentJobId then
        remoteCallSeq = remoteCallSeq + 1
        remoteCache.JobId = currentJobId
        remoteCache.Attempted = false
        remoteCache.EliteProgress = nil
        remoteCache.Status = "idle"
        remoteCache.CheckedAt = 0
    end

    if remoteCache.Attempted and not forceRefresh then
        return remoteCache.EliteProgress
    end

    local currentSea = getSeaFallback(Utils)
    if currentSea ~= 3 then
        remoteCache.Attempted = true
        remoteCache.EliteProgress = nil
        remoteCache.Status = "sea_not_3"
        remoteCache.CheckedAt = os.time()
        return nil
    end

    local comm = Utils and Utils.GetCommF and Utils.GetCommF() or nil
    if not comm then
        remoteCache.Attempted = true
        remoteCache.EliteProgress = nil
        remoteCache.Status = "commf_missing"
        remoteCache.CheckedAt = os.time()
        return nil
    end

    local timeout = math.max(1, math.min(10, tonumber(Config.RemoteTimeoutSeconds) or 3))
    local myCallSeq = remoteCallSeq + 1
    remoteCallSeq = myCallSeq
    remoteCache.Attempted = true
    remoteCache.CheckedAt = os.time()

    local done = false
    local callOk = false
    local callRes = nil

    task.spawn(function()
        local ok, res = pcall(function()
            return comm:InvokeServer("EliteHunter", "Progress")
        end)
        callOk = ok
        callRes = res
        done = true
    end)

    local deadline = os.clock() + timeout
    while (not done) and os.clock() < deadline do
        task.wait(0.1)
    end

    if myCallSeq ~= remoteCallSeq or tostring(game.JobId or "") ~= currentJobId then
        return nil
    end

    if not done then
        remoteCache.EliteProgress = nil
        remoteCache.Status = "timeout"
        warn("[DeltaDetector] CommF_ EliteHunter Progress timed out after " .. tostring(timeout) .. "s (cached for this server).")
        return nil
    end

    if callOk and callRes ~= nil then
        local formatted = formatRemoteValue(callRes, Utils)
        remoteCache.EliteProgress = formatted
        remoteCache.Status = formatted and "ok" or "empty"
        return remoteCache.EliteProgress
    end

    remoteCache.EliteProgress = nil
    remoteCache.Status = callOk and "nil_response" or ("error: " .. tostring(callRes))
    return nil
end

function Detector.GetRemoteStatus()
    return {
        JobId = remoteCache.JobId,
        Attempted = remoteCache.Attempted,
        Status = remoteCache.Status,
        Value = remoteCache.EliteProgress,
        CheckedAt = remoteCache.CheckedAt,
    }
end

-- Read-only remote diagnostic report (NEVER fires/invokes mutating remotes)
function Detector.InspectRemotes(Utils)
    if not (Utils and Utils.InspectRemotes) then
        return nil, "Utils.InspectRemotes unavailable."
    end

    local info = Utils.InspectRemotes(60)
    local rState = Detector.GetRemoteStatus()
    local lines = {
        "=== DeltaBlox Read-Only Remote Report (v2.4) ===",
        string.format("PlaceId: %s | Sea: %d | JobId: %s", tostring(info.PlaceId), info.Sea, info.JobId),
        string.format("CommF_: %s (%s)", info.CommFFound and "FOUND" or "MISSING", tostring(info.CommFClass or "n/a")),
        string.format("EliteHunter Cache: status=%s | value=%s", tostring(rState.Status), tostring(rState.Value or "nil")),
        string.format("ReplicatedStorage.Remotes: %s (%d items)", info.RemotesFolderFound and "YES" or "NO", info.RemotesCount),
    }

    if #info.Remotes > 0 then
        lines[#lines + 1] = "  " .. table.concat(info.Remotes, ", ") .. (info.RemotesTruncated and " ... (truncated)" or "")
    end

    lines[#lines + 1] = string.format("ReplicatedStorage.Modules.Net: %s (%d items)", info.NetFolderFound and "YES" or "NO", info.NetCount)
    if #info.NetRemotes > 0 then
        lines[#lines + 1] = "  " .. table.concat(info.NetRemotes, ", ") .. (info.NetTruncated and " ... (truncated)" or "")
    end

    lines[#lines + 1] = "Note: Pure read-only inspection (0 FireServer/InvokeServer calls fired)."
    return info, table.concat(lines, "\n")
end

-- Comprehensive scan aggregator
function Detector.ScanAll(Config, Constants, Utils)
    local scanData = {
        Fruits = Detector.ScanFruits(Config, Constants),
        Bosses = Detector.ScanBosses(Config, Constants, Utils),
        Mirage = Config.DetectMirageIsland and Detector.ScanMirageIsland() or { Found = false },
        FullMoon = Config.DetectFullMoon and Detector.ScanFullMoon(Constants, Config) or { IsFullMoon = false },
        SwordDealer = Config.DetectSwordDealer and Detector.ScanLegendarySwordDealer(Utils) or { Found = false },
        EliteProgress = Detector.GetEliteProgressSafe(Config, Utils),
        Timestamp = os.time(),
    }

    scanData.HasTarget = (#scanData.Fruits > 0)
        or (#scanData.Bosses > 0)
        or (scanData.Mirage.Found == true)
        or (scanData.FullMoon.IsFullMoon == true)
        or (scanData.SwordDealer.Found == true)

    return scanData
end

return Detector
end)()

local Hop = (function()
-- src/modules/hop.lua
--[[
    Blox Fruits Server Hopper Module (v2.6.2 Verified __ServerBrowser + Anti-773)
    - Fixes stuck HTTP 429 loops on Delta Mobile / shared Wi-Fi / ISP CGNAT IPs:
      1. Persistent DeltaBlox_HopCache.json v2 (saves visited, Error 773 restricted
         blacklist, remaining serverPool, and active HTTP 429 cooldown across hops).
      2. Two-tier candidate selection from each single API page (preferred range on
         top + all other valid non-full servers as backup, 0 extra HTTP requests).
      3. Exponential 429 backoff (max(Retry-After, 10s -> 20s -> 40s -> 60s)),
         max 2 pages/fetch (default Asc), 2.5s inter-page delay, 180s pool TTL.
      4. Automatic fallback to TeleportService:Teleport(placeId, player) when API
         returns HTTP 429, network error, or empty pool (zero HTTP calls).
      5. Optional DirectRandomHop mode to skip games.roblox.com API completely.
    - Error 773 fix preserved: TeleportInitFailed classification, 10m restrictedJobIds
      blacklist persisted across hops, isTeleporting lock (6s), single-owner AutoHop loop.
    - Note: queue_on_teleport intentionally omitted (handled via Delta Auto Execute).
]]

local TeleportService = game:GetService("TeleportService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Hop = {}
local isHoppingActive = false
local isTeleporting = false
local teleportStartedAt = 0
local lastAttemptedJobId = nil
local currentHopThread = nil
local visitedServers = {}
local restrictedJobIds = {}
local historyLoaded = false
local historyFileName = "DeltaBlox_HopCache.json"
local MAX_CACHE_ENTRIES = 500
local MAX_PERSISTED_POOL = 60
local TELEPORT_LOCK_SECONDS = 6
local NOTIFY_MIN_INTERVAL = 6

local serverPool = {}
local serverPoolUpdatedAt = 0
local serverPoolSavedEpoch = 0
local serverPoolMeta = ""
local savedCursor = nil
local savedCursorAt = 0
local CURSOR_TTL_SECONDS = 120

local rateLimitUntil = 0
local rateLimitUntilEpoch = 0
local nextHopAllowedAt = 0
local consecutive429 = 0
local lastNotifyAt = {}
local browserPageCursor = math.random(1, 90)
local browserDisabledUntil = 0

local unpackFn = table.unpack or unpack
local browserRef = nil
local browserList = {}       -- { { id = "...", c = 4, b = 123456, r = "Singapore" }, ... }
local browserFetchedAt = 0   -- os.time()
local browserPlaceId = ""
local lastListCallAt = 0     -- os.clock()
local lastBrowserTpAt = 0    -- os.clock()
local lastFetchMs = 0
local lastStatusText = "Idle"
local lastStatusKind = "info"
local statusListener = nil
local isHopOnceRunning = false
local stopHopReq = false
local lastTpFailedFlag = false
local MAX_PERSISTED_BROWSER = 150

local ASIA_KEYS = {
    "singapore", "hong kong", "japan", "tokyo", "osaka",
    "india", "mumbai", "korea", "seoul", "taiwan",
    "indonesia", "jakarta", "malaysia", "philippines",
    "thailand", "vietnam",
}

local function setStatus(msg, kind)
    lastStatusText = tostring(msg or "")
    lastStatusKind = tostring(kind or "info")
    if statusListener then
        pcall(statusListener, lastStatusText, lastStatusKind)
    end
end

function Hop.SetStatusListener(fn)
    statusListener = (type(fn) == "function") and fn or nil
end

function Hop.IsHopOnceRunning()
    return isHopOnceRunning
end

function Hop.StopHopOnce()
    stopHopReq = true
    setStatus("Stopping hop...", "warn")
end

local function matchRegion(regionStr, filterMode)
    if not filterMode or filterMode == "All" then return true end
    local r = string.lower(tostring(regionStr or ""))
    if r == "" then return false end
    if filterMode == "SG" then
        return r:find("singapore", 1, true) ~= nil or r == "sg"
    elseif filterMode == "Asia" then
        for _, key in ipairs(ASIA_KEYS) do
            if r:find(key, 1, true) then return true end
        end
        return false
    end
    return true
end

local lastPlaceId = nil
local lastConfig = nil
local lastUtils = nil
local teleportFailConn = nil

local function getHistoryPath(Utils, forResolve)
    if Utils then
        if forResolve and type(Utils.ResolveDataFile) == "function" then
            return Utils.ResolveDataFile(historyFileName)
        elseif type(Utils.GetDataFilePath) == "function" then
            return Utils.GetDataFilePath(historyFileName)
        end
    end
    return historyFileName
end

local function notify(Utils, key, title, message, duration)
    if not (Utils and type(Utils.Notify) == "function") then return end
    local now = os.clock()
    local last = lastNotifyAt[key]
    if last and (now - last) < NOTIFY_MIN_INTERVAL then
        return
    end
    lastNotifyAt[key] = now
    Utils.Notify(title, message, duration or 4)
end

local function getCacheTTL(Config)
    local ttl = Config and tonumber(Config.HopCacheTTLSeconds)
    if ttl and ttl > 0 then
        return ttl
    end
    return 1800
end

local function getRestrictedTTL(Config)
    local ttl = Config and tonumber(Config.RestrictedTTLSeconds)
    if ttl and ttl >= 60 then
        return ttl
    end
    return 600
end

local function getPoolTTL(Config)
    local ttl = Config and tonumber(Config.ServerPoolTTLSeconds)
    if ttl and ttl >= 10 then
        return ttl
    end
    return 180
end

local function canUseRandomFallback(Config)
    if not Config then return false end
    return (Config.FallbackRandomTeleport == true) or (Config.DirectRandomHop == true)
end

local function clearPool(resetCursor)
    table.clear(serverPool)
    serverPoolUpdatedAt = 0
    serverPoolSavedEpoch = 0
    serverPoolMeta = ""
    if resetCursor then
        savedCursor = nil
        savedCursorAt = 0
    end
end

local function pruneRestricted(ttl)
    local now = os.time()
    for id, ts in pairs(restrictedJobIds) do
        if type(ts) ~= "number" or (now - ts) > ttl then
            restrictedJobIds[id] = nil
        end
    end
end

local function pruneVisited(ttl)
    local now = os.time()
    local entries = {}
    for k, v in pairs(visitedServers) do
        if type(v) == "number" and (now - v) <= ttl then
            entries[#entries + 1] = { Id = k, Time = v }
        else
            visitedServers[k] = nil
        end
    end

    if #entries > MAX_CACHE_ENTRIES then
        table.sort(entries, function(a, b) return a.Time > b.Time end)
        for i = MAX_CACHE_ENTRIES + 1, #entries do
            visitedServers[entries[i].Id] = nil
        end
    end
end

local function isTeleportLocked()
    if not isTeleporting then return false end
    if (os.clock() - teleportStartedAt) >= TELEPORT_LOCK_SECONDS then
        isTeleporting = false
        lastAttemptedJobId = nil
        return false
    end
    return true
end

local function buildPoolMeta(placeId, Config)
    local sortOrder = (Config and Config.ServerSortOrder == "Desc") and "Desc" or "Asc"
    local excludeFull = (not Config or Config.ExcludeFullGames ~= false) and "true" or "false"
    local hybridTag = (Config and Config.UseHybridHop ~= false and Config.PreferServerBrowser ~= false) and "hybrid" or "api"
    return table.concat({ tostring(placeId or game.PlaceId), sortOrder, excludeFull, hybridTag }, "|")
end

local function buildPersistedPoolSnapshot()
    local snap = {}
    local total = #serverPool
    if total == 0 then return snap end
    -- Take from the end so LIFO-preferred servers survive across server hops
    local startIdx = math.max(1, total - MAX_PERSISTED_POOL + 1)
    for i = startIdx, total do
        local entry = serverPool[i]
        if entry and type(entry.id) == "string" and entry.id ~= "" then
            snap[#snap + 1] = {
                id = entry.id,
                playing = tonumber(entry.playing) or 0,
                maxPlayers = tonumber(entry.maxPlayers) or 12,
                tier = tonumber(entry.tier) or 2,
                source = (entry.source == "browser") and "browser" or "api",
            }
        end
    end
    return snap
end

local function loadHistory(Utils, Config)
    local now = os.time()
    local ttl = getCacheTTL(Config)
    local restrictedTTL = getRestrictedTTL(Config)
    local poolTTL = getPoolTTL(Config)
    local expectedMeta = buildPoolMeta(lastPlaceId or game.PlaceId, Config)

    if type(readfile) == "function" and type(isfile) == "function" then
        local path = getHistoryPath(Utils, true)
        local okExists, exists = pcall(isfile, path)
        if okExists and exists then
            pcall(function()
                local content = readfile(path)
                local data = Utils.JsonDecode(content)
                if type(data) ~= "table" then return end

                if data.version == 2 or type(data.visited) == "table" then
                    if type(data.visited) == "table" then
                        for k, v in pairs(data.visited) do
                            if type(k) == "string" and type(v) == "number" and (now - v) <= ttl then
                                visitedServers[k] = v
                            end
                        end
                    end
                    if type(data.restricted) == "table" then
                        for k, v in pairs(data.restricted) do
                            if type(k) == "string" and type(v) == "number" and (now - v) <= restrictedTTL then
                                restrictedJobIds[k] = v
                            end
                        end
                    end
                    if type(data.rateLimitUntilEpoch) == "number" and data.rateLimitUntilEpoch > now then
                        local rem = math.min(120, data.rateLimitUntilEpoch - now)
                        rateLimitUntilEpoch = now + rem
                        rateLimitUntil = math.max(rateLimitUntil, os.clock() + rem)
                    end
                    local savedAt = tonumber(data.poolSavedAt) or 0
                    if type(data.pool) == "table"
                        and data.poolMeta == expectedMeta
                        and savedAt > 0
                        and (now - savedAt) <= poolTTL then
                        table.clear(serverPool)
                        for _, entry in ipairs(data.pool) do
                            if type(entry) == "table" and type(entry.id) == "string" and entry.id ~= "" then
                                if entry.id ~= game.JobId and not visitedServers[entry.id] and not restrictedJobIds[entry.id] then
                                    serverPool[#serverPool + 1] = {
                                        id = entry.id,
                                        playing = tonumber(entry.playing) or 0,
                                        maxPlayers = tonumber(entry.maxPlayers) or 12,
                                        tier = tonumber(entry.tier) or 2,
                                        source = (entry.source == "browser") and "browser" or "api",
                                    }
                                end
                            end
                        end
                        if #serverPool > 0 then
                            serverPoolMeta = expectedMeta
                            serverPoolSavedEpoch = savedAt
                            serverPoolUpdatedAt = os.clock() - math.max(0, now - savedAt)
                        end
                    end
                else
                    -- Legacy v2.4 flat map { [jobId] = timestamp }
                    for k, v in pairs(data) do
                        if type(k) == "string" and type(v) == "number" and (now - v) <= ttl then
                            visitedServers[k] = v
                        end
                    end
                end
            end)
        end
    end

    -- Also restore persisted __ServerBrowser list if fresh for current placeId
    if type(readfile) == "function" and type(isfile) == "function" then
        local path = getHistoryPath(Utils, true)
        local okExists, exists = pcall(isfile, path)
        if okExists and exists then
            pcall(function()
                local data = Utils.JsonDecode(readfile(path))
                if type(data) ~= "table" then return end
                local bTTL = (Config and tonumber(Config.BrowserCacheTTLSeconds)) or 120
                local bAt = tonumber(data.browserFetchedAt) or 0
                if tostring(data.browserPlaceId or "") == tostring(lastPlaceId or game.PlaceId)
                    and type(data.browserList) == "table"
                    and bAt > 0 and (now - bAt) >= 0 and (now - bAt) <= bTTL then
                    local restored = {}
                    for _, entry in ipairs(data.browserList) do
                        if type(entry) == "table" and type(entry.id) == "string" and entry.id ~= "" then
                            restored[#restored + 1] = {
                                id = entry.id,
                                c = tonumber(entry.c) or 99,
                                b = tonumber(entry.b) or 0,
                                r = tostring(entry.r or ""),
                            }
                        end
                    end
                    if #restored > 0 then
                        browserList = restored
                        browserFetchedAt = bAt
                        browserPlaceId = tostring(lastPlaceId or game.PlaceId)
                    end
                end
            end)
        end
    end

    pruneVisited(ttl)
    pruneRestricted(restrictedTTL)
    if game.JobId and game.JobId ~= "" then
        visitedServers[game.JobId] = now
    end
    historyLoaded = true
end

local function ensureHistoryLoaded(Utils, Config)
    if not historyLoaded then
        loadHistory(Utils, Config)
    end
end

local function saveHistory(Utils)
    if type(writefile) == "function" and Utils then
        local path = getHistoryPath(Utils, false)
        local bSnap = {}
        local bLimit = math.min(#browserList, MAX_PERSISTED_BROWSER)
        for i = 1, bLimit do
            local entry = browserList[i]
            if entry and type(entry.id) == "string" and entry.id ~= "" then
                bSnap[#bSnap + 1] = {
                    id = entry.id,
                    c = tonumber(entry.c) or 0,
                    b = tonumber(entry.b) or 0,
                    r = tostring(entry.r or ""),
                }
            end
        end
        local payload = {
            version = 2,
            visited = visitedServers,
            restricted = restrictedJobIds,
            pool = buildPersistedPoolSnapshot(),
            poolMeta = serverPoolMeta,
            poolSavedAt = serverPoolSavedEpoch,
            rateLimitUntilEpoch = rateLimitUntilEpoch,
            browserList = bSnap,
            browserFetchedAt = browserFetchedAt,
            browserPlaceId = browserPlaceId,
        }
        local ok = pcall(function()
            writefile(path, Utils.JsonEncode(payload))
        end)
        -- Clean up any stray root duplicate after successful folder write
        if ok and path ~= historyFileName and type(isfile) == "function" and type(delfile) == "function" then
            local okRoot, rootExists = pcall(isfile, historyFileName)
            if okRoot and rootExists then
                pcall(delfile, historyFileName)
            end
        end
    end
end

local function waitInterruptible(seconds)
    local deadline = os.clock() + math.max(0, tonumber(seconds) or 0)
    while isHoppingActive and os.clock() < deadline do
        task.wait(0.25)
    end
end

local function smartWait(seconds)
    if isHoppingActive then
        waitInterruptible(seconds)
    else
        task.wait(math.max(0, tonumber(seconds) or 0))
    end
end

local function extractRetryAfter(headers)
    if type(headers) ~= "table" then return nil end
    for k, v in pairs(headers) do
        if string.lower(tostring(k)) == "retry-after" then
            local sec = tonumber(v)
            if sec and sec > 0 then
                return math.max(5, math.min(60, math.ceil(sec)))
            end
        end
    end
    return nil
end

local function shuffleList(list)
    for i = #list, 2, -1 do
        local j = math.random(1, i)
        list[i], list[j] = list[j], list[i]
    end
end

local function popFromPool(Config, currentMeta)
    if serverPoolMeta ~= currentMeta then
        clearPool(true)
        return nil
    end
    if #serverPool == 0 or (os.clock() - serverPoolUpdatedAt) > getPoolTTL(Config) then
        clearPool(false)
        return nil
    end

    pruneRestricted(getRestrictedTTL(Config))
    while #serverPool > 0 do
        local entry = table.remove(serverPool)
        if entry and entry.id and entry.id ~= game.JobId
            and not visitedServers[entry.id]
            and not restrictedJobIds[entry.id] then
            return entry.id, entry
        end
    end
    return nil
end

local function classifyTeleportFailure(teleportResult, errorMessage)
    local msg = string.lower(tostring(errorMessage or ""))
    local resName = ""
    pcall(function()
        if teleportResult then
            resName = string.lower(tostring(teleportResult.Name or teleportResult))
        end
    end)

    if resName == "unauthorized"
        or msg:find("773", 1, true)
        or msg:find("restricted", 1, true)
        or msg:find("unauthorized", 1, true)
        or msg:find("cannot join", 1, true) then
        return "restricted"
    end

    if resName == "flooded"
        or msg:find("flood", 1, true)
        or msg:find("too many", 1, true) then
        return "flooded"
    end

    if resName == "isteleporting"
        or msg:find("already teleporting", 1, true) then
        return "in_progress"
    end

    if resName == "gamefull"
        or resName == "gameended"
        or resName == "gamenotfound"
        or msg:find("full", 1, true)
        or msg:find("ended", 1, true)
        or msg:find("not found", 1, true) then
        return "unavailable"
    end

    return "other"
end

function Hop.GetPoolCount()
    return #serverPool
end

local function getEligibleBrowserServers(Config)
    local maxCapCfg = math.max(1, math.min(11, math.floor(tonumber(Config and Config.MaxServerPlayers) or 10)))
    local regionFilter = (Config and Config.HopRegion) or "All"
    local eligible = {}
    local curJob = tostring(game.JobId or "")
    for _, entry in ipairs(browserList) do
        local id = entry.id
        local cnt = tonumber(entry.c) or 0
        if id ~= "" and id ~= curJob
            and not visitedServers[id]
            and not restrictedJobIds[id]
            and cnt >= 1 and cnt <= maxCapCfg and cnt < 12
            and matchRegion(entry.r, regionFilter) then
            eligible[#eligible + 1] = entry
        end
    end
    return eligible
end

local function pickBrowserCandidate(list, Config)
    if #list == 0 then return nil end
    local mode = (Config and Config.HopMode) or "Random"
    if mode == "LowPop" then
        table.sort(list, function(a, b)
            if a.c ~= b.c then return a.c < b.c end
            return (a.b or 0) < (b.b or 0)
        end)
        return list[1]
    elseif mode == "LowBounty" then
        table.sort(list, function(a, b)
            if (a.b or 0) ~= (b.b or 0) then return (a.b or 0) < (b.b or 0) end
            return a.c < b.c
        end)
        return list[1]
    end
    return list[math.random(1, #list)]
end

function Hop.GetEligibleCount(Config)
    pruneVisited(getCacheTTL(Config))
    pruneRestricted(getRestrictedTTL(Config))
    return #getEligibleBrowserServers(Config or lastConfig)
end

function Hop.GetStatus()
    local restrictedCount = 0
    for _ in pairs(restrictedJobIds) do restrictedCount = restrictedCount + 1 end
    local visitedCount = 0
    for _ in pairs(visitedServers) do visitedCount = visitedCount + 1 end
    local eligibleCount = #getEligibleBrowserServers(lastConfig)
    local cacheAge = (browserFetchedAt > 0) and math.max(0, os.time() - browserFetchedAt) or -1
    return {
        IsHopping = isHoppingActive,
        IsHopOnceRunning = isHopOnceRunning,
        IsTeleporting = isTeleportLocked(),
        PoolCount = #serverPool,
        BrowserCount = #browserList,
        EligibleCount = eligibleCount,
        CacheAge = cacheAge,
        LastMs = lastFetchMs,
        LastTarget = lastAttemptedJobId,
        LastStatus = lastStatusText,
        LastStatusKind = lastStatusKind,
        RestrictedCount = restrictedCount,
        VisitedCount = visitedCount,
        RateLimitLeft = math.max(0, math.ceil(rateLimitUntil - os.clock())),
        CooldownLeft = math.max(0, math.ceil(nextHopAllowedAt - os.clock())),
        HistoryPath = getHistoryPath(lastUtils, false),
    }
end

function Hop.ClearCache(Utils)
    stopHopReq = true
    table.clear(visitedServers)
    table.clear(restrictedJobIds)
    table.clear(browserList)
    browserFetchedAt = 0
    browserPlaceId = ""
    lastListCallAt = 0
    clearPool(true)
    rateLimitUntil = 0
    rateLimitUntilEpoch = 0
    nextHopAllowedAt = 0
    consecutive429 = 0
    browserDisabledUntil = 0
    setStatus("Cache cleared", "info")
    if game.JobId and game.JobId ~= "" then
        visitedServers[game.JobId] = os.time()
    end
    historyLoaded = true

    if type(delfile) == "function" and type(isfile) == "function" then
        local path = getHistoryPath(Utils, false)
        local okInside, existsInside = pcall(isfile, path)
        if okInside and existsInside then
            pcall(delfile, path)
        end
        if path ~= historyFileName then
            local okRoot, existsRoot = pcall(isfile, historyFileName)
            if okRoot and existsRoot then
                pcall(delfile, historyFileName)
            end
        end
        return true
    end

    saveHistory(Utils)
    return true
end

local function fetchServerList(placeId, Config, Utils, cursor)
    local sortOrder = (Config and Config.ServerSortOrder == "Desc") and "Desc" or "Asc"
    local excludeFull = (not Config or Config.ExcludeFullGames ~= false) and "true" or "false"

    local url = string.format(
        "https://games.roblox.com/v1/games/%s/servers/Public?sortOrder=%s&excludeFullGames=%s&limit=100",
        tostring(placeId), sortOrder, excludeFull
    )
    if cursor and cursor ~= "" then
        url = url .. "&cursor=" .. HttpService:UrlEncode(tostring(cursor))
    end

    local response, err = Utils.HttpRequest({
        Url = url,
        Method = "GET",
        Headers = { ["Content-Type"] = "application/json" },
    })

    if not response then
        return nil, err or "Empty response", nil, nil
    end

    local status = tonumber(response.StatusCode)
    if status == 429 then
        local retryAfter = extractRetryAfter(response.Headers)
        return nil, "Rate limited (HTTP 429)", 429, retryAfter
    end
    if (response.Success == false) or (status and (status < 200 or status >= 300)) then
        return nil, "HTTP " .. tostring(status or "Error"), status, nil
    end
    if not response.Body then
        return nil, "Empty response body", status, nil
    end

    local data = Utils.JsonDecode(response.Body)
    if not data or type(data.data) ~= "table" then
        return nil, "Invalid JSON received from Roblox API", status, nil
    end

    return data, nil, status, nil
end

local function getServerBrowserRemote()
    if browserRef and browserRef.Parent then
        return browserRef
    end
    local remote = ReplicatedStorage:FindFirstChild("__ServerBrowser")
    if remote and remote:IsA("RemoteFunction") then
        browserRef = remote
        return remote
    end
    if remote then
        local ok, isFn = pcall(function() return type(remote.InvokeServer) == "function" end)
        if ok and isFn then
            browserRef = remote
            return remote
        end
    end
    for _, inst in ipairs(ReplicatedStorage:GetDescendants()) do
        if inst:IsA("RemoteFunction") and string.find(string.lower(inst.Name), "serverbrowser", 1, true) then
            browserRef = inst
            return inst
        end
    end
    return nil
end

local function invokeWithTimeout(remote, timeoutSec, ...)
    local n = select("#", ...)
    local args = { ... }
    local done = false
    local okCall, resCall = false, nil
    task.spawn(function()
        okCall, resCall = pcall(function()
            return remote:InvokeServer(unpackFn(args, 1, n))
        end)
        done = true
    end)
    local deadline = os.clock() + math.max(1, tonumber(timeoutSec) or 5.5)
    while not done and os.clock() < deadline do
        if stopHopReq then return false, "stopped" end
        task.wait(0.05)
    end
    if not done then
        return false, "timeout"
    end
    return okCall, resCall
end

local function fetchBrowserListInternal(Config, Utils, forceRefresh)
    local ttl = (Config and tonumber(Config.BrowserCacheTTLSeconds)) or 120
    local listCd = (Config and tonumber(Config.BrowserListCooldownSeconds)) or 5
    local age = os.time() - browserFetchedAt
    if (not forceRefresh) and #browserList > 0 and age >= 0 and age <= ttl
        and browserPlaceId == tostring(lastPlaceId or game.PlaceId) then
        return true, #browserList
    end

    local browser = getServerBrowserRemote()
    if not browser then
        browserDisabledUntil = os.clock() + 15
        setStatus("__ServerBrowser tidak ditemukan", "err")
        return false, "__ServerBrowser unavailable"
    end

    local waitSteps = { 0, listCd, listCd + 1, listCd + 3 }
    for idx, stepWait in ipairs(waitSteps) do
        if stopHopReq then return false, "stopped" end
        local needWait = math.max(stepWait, (lastListCallAt > 0) and ((lastListCallAt + listCd) - os.clock()) or 0)
        if needWait > 0.05 then
            setStatus(string.format("Cooldown list %.1fs [%d/%d]...", needWait, idx, #waitSteps), "warn")
            local endAt = os.clock() + needWait
            while (not stopHopReq) and os.clock() < endAt do
                task.wait(0.15)
            end
            if stopHopReq then return false, "stopped" end
        end

        setStatus(string.format("Fetch list [%d/%d]...", idx, #waitSteps), "info")
        local t0 = os.clock()
        lastListCallAt = t0
        local ok, result = invokeWithTimeout(browser, 5.5, "list")
        lastFetchMs = math.floor((os.clock() - t0) * 1000)

        if ok and type(result) == "table" then
            local parsed = {}
            for srvId, info in pairs(result) do
                if type(srvId) == "string" and #srvId >= 8 and type(info) == "table" then
                    parsed[#parsed + 1] = {
                        id = srvId,
                        c = tonumber(info.Count or info.playing or info.Players or info.playerCount) or 99,
                        b = tonumber(info.Bounty or info.bounty) or 0,
                        r = tostring(info.Region or info.region or "?"),
                    }
                end
            end
            if #parsed > 0 then
                browserList = parsed
                browserFetchedAt = os.time()
                browserPlaceId = tostring(lastPlaceId or game.PlaceId)
                saveHistory(Utils or lastUtils)
                local elig = #getEligibleBrowserServers(Config)
                setStatus(string.format("OK %d srv (%d cocok, %dms)", #parsed, elig, lastFetchMs), "ok")
                return true, #parsed
            end
        end
    end

    setStatus("Gagal fetch __ServerBrowser (list nil)", "err")
    return false, "browser list empty"
end

function Hop.RefreshBrowserPool(placeId, Config, Utils, force)
    lastPlaceId = tonumber(placeId) or game.PlaceId
    lastConfig = Config or lastConfig
    lastUtils = Utils or lastUtils
    ensureHistoryLoaded(lastUtils, lastConfig)
    stopHopReq = false
    return fetchBrowserListInternal(lastConfig, lastUtils, force ~= false)
end

local function doBrowserHopSequence(Config, Utils)
    local browser = getServerBrowserRemote()
    if not browser then
        setStatus("__ServerBrowser tidak ditemukan", "err")
        return false, "__ServerBrowser unavailable"
    end

    local okList, listErr = fetchBrowserListInternal(Config, Utils, false)
    if not okList then
        return false, listErr
    end

    local maxTries = math.max(1, math.min(5, math.floor(tonumber(Config and Config.BrowserMaxTries) or 3)))
    local tpWait = math.max(4, math.min(20, tonumber(Config and Config.BrowserTpWaitSeconds) or 8))

    for tryIdx = 1, maxTries do
        if stopHopReq then
            setStatus("Hop dibatalkan", "warn")
            return false, "stopped"
        end

        pruneVisited(getCacheTTL(Config))
        pruneRestricted(getRestrictedTTL(Config))
        local eligible = getEligibleBrowserServers(Config)
        if #eligible == 0 then
            setStatus("0 server cocok filter, refresh list...", "warn")
            local okRef = fetchBrowserListInternal(Config, Utils, true)
            if not okRef then break end
            eligible = getEligibleBrowserServers(Config)
            if #eligible == 0 then
                setStatus("Tidak ada server cocok filter!", "err")
                return false, "No matching browser server"
            end
        end

        local cand = pickBrowserCandidate(eligible, Config)
        if not cand then break end

        local sinceTp = os.clock() - lastBrowserTpAt
        if lastBrowserTpAt > 0 and sinceTp < 2.0 then
            local endWait = os.clock() + (2.0 - sinceTp)
            while (not stopHopReq) and os.clock() < endWait do
                task.wait(0.1)
            end
            if stopHopReq then return false, "stopped" end
        end

        visitedServers[cand.id] = os.time()
        saveHistory(Utils)

        isTeleporting = true
        teleportStartedAt = os.clock()
        lastAttemptedJobId = cand.id
        lastTpFailedFlag = false
        lastBrowserTpAt = os.clock()

        local shortId = string.sub(cand.id, 1, 8)
        setStatus(string.format("[%d/%d] TP -> %s (%d/12 %s)", tryIdx, maxTries, shortId, cand.c, cand.r ~= "" and cand.r or "?"), "info")
        notify(Utils, "tp_go", "Delta Hopper", string.format("TP -> %s (%d/12)", shortId, cand.c), 3)

        local invDone = false
        local invOk, invRes = false, nil
        task.spawn(function()
            invOk, invRes = pcall(function()
                return browser:InvokeServer("teleport", cand.id)
            end)
            invDone = true
        end)

        local deadline = os.clock() + tpWait
        local failedNow = false
        while os.clock() < deadline do
            if stopHopReq then
                isTeleporting = false
                lastAttemptedJobId = nil
                setStatus("Hop dibatalkan", "warn")
                return false, "stopped"
            end
            if lastTpFailedFlag then
                failedNow = true
                break
            end
            if invDone then
                if (not invOk) or invRes == false then
                    failedNow = true
                    break
                end
                if type(invRes) == "string" then
                    local low = string.lower(invRes)
                    if low:find("fail", 1, true)
                        or low:find("full", 1, true)
                        or low:find("error", 1, true)
                        or low:find("cooldown", 1, true) then
                        failedNow = true
                        break
                    end
                end
            end
            task.wait(0.2)
        end

        isTeleporting = false
        if stopHopReq then
            lastAttemptedJobId = nil
            setStatus("Hop dibatalkan", "warn")
            return false, "stopped"
        end
        if failedNow then
            setStatus(string.format("%s gagal/penuh, coba lain...", shortId), "warn")
        else
            setStatus(string.format("Belum pindah dari %s, coba lain...", shortId), "warn")
        end
    end

    lastAttemptedJobId = nil
    setStatus("Semua percobaan gagal, tunggu cooldown", "err")
    return false, "exhausted"
end

function Hop.FindNextServer(placeId, Config, Utils)
    lastPlaceId = placeId or lastPlaceId or game.PlaceId
    ensureHistoryLoaded(Utils, Config)
    pruneVisited(getCacheTTL(Config))
    pruneRestricted(getRestrictedTTL(Config))

    local currentMeta = buildPoolMeta(lastPlaceId, Config)
    local pooledId, pooledSrv = popFromPool(Config, currentMeta)
    if pooledId then
        return pooledId, pooledSrv
    end

    -- 1. Verified __ServerBrowser is executed via doBrowserHopSequence() inside HopOnce().
    -- 2. Optional Games V1 API fallback (disabled by default -> 0% HTTP 429)
    if not (Config and Config.UseGamesApiFallback == true) then
        return nil, "Browser unavailable - random hop"
    end

    local cooldownLeft = rateLimitUntil - os.clock()
    if cooldownLeft > 0 then
        return nil, string.format("Rate limited (cooldown %ds)", math.ceil(cooldownLeft))
    end

    local reqMax = tonumber(Config.MaxServerPlayers) or 11
    local reqMin = tonumber(Config.MinServerPlayers) or 2
    local maxAttempts = math.max(1, math.min(5, math.floor(tonumber(Config.HopMaxPages) or 2)))
    local attempts = 0
    local non429Errors = 0
    local wrappedAround = false

    while attempts < maxAttempts do
        attempts = attempts + 1
        local cursor = nil
        if savedCursor and savedCursor ~= "" and (os.clock() - savedCursorAt) <= CURSOR_TTL_SECONDS then
            cursor = savedCursor
        else
            savedCursor = nil
        end

        local serverData, errMsg, status, retryAfter = fetchServerList(lastPlaceId, Config, Utils, cursor)
        if not serverData then
            if status == 429 then
                consecutive429 = consecutive429 + 1
                local expBackoff = math.min(60, 10 * (2 ^ math.max(0, consecutive429 - 1)))
                local waitSec = math.max(retryAfter or 0, expBackoff)
                rateLimitUntil = os.clock() + waitSec
                rateLimitUntilEpoch = os.time() + waitSec
                saveHistory(Utils)
                return nil, string.format("Rate limited (HTTP 429) - wait %ds", math.ceil(waitSec))
            end

            non429Errors = non429Errors + 1
            if non429Errors >= 2 or attempts >= maxAttempts then
                return nil, errMsg or "Network error fetching server list"
            end
            smartWait(2.0)
        else
            consecutive429 = 0
            rateLimitUntil = 0
            rateLimitUntilEpoch = 0
            non429Errors = 0

            local nextCursor = serverData.nextPageCursor
            if nextCursor and nextCursor ~= "" then
                savedCursor = nextCursor
                savedCursorAt = os.clock()
            else
                savedCursor = nil
                savedCursorAt = 0
            end

            -- Two-tier extraction from the SAME single page (0 extra HTTP calls)
            local preferred = {}
            local fallback = {}
            local seen = {}
            for _, srv in ipairs(serverData.data) do
                local srvId = srv.id
                local playing = tonumber(srv.playing) or 0
                local maxCap = tonumber(srv.maxPlayers) or 12
                local allowedMax = math.min(reqMax, maxCap - 1)

                if srvId and srvId ~= "" and srvId ~= game.JobId
                    and not visitedServers[srvId]
                    and not restrictedJobIds[srvId]
                    and not seen[srvId]
                    and playing >= 1 and playing < maxCap then
                    seen[srvId] = true
                    if playing >= reqMin and playing <= allowedMax then
                        preferred[#preferred + 1] = {
                            id = srvId,
                            playing = playing,
                            maxPlayers = maxCap,
                            tier = 1,
                            source = "api",
                        }
                    else
                        fallback[#fallback + 1] = {
                            id = srvId,
                            playing = playing,
                            maxPlayers = maxCap,
                            tier = 2,
                            source = "api",
                        }
                    end
                end
            end

            if #preferred > 0 or #fallback > 0 then
                shuffleList(fallback)
                shuffleList(preferred)
                table.clear(serverPool)
                -- Put fallback first, then preferred on top (table.remove pops LIFO)
                for _, e in ipairs(fallback) do
                    serverPool[#serverPool + 1] = e
                end
                for _, e in ipairs(preferred) do
                    serverPool[#serverPool + 1] = e
                end
                serverPoolUpdatedAt = os.clock()
                serverPoolSavedEpoch = os.time()
                serverPoolMeta = currentMeta
                local chosen = table.remove(serverPool)
                saveHistory(Utils)
                return chosen.id, chosen
            end

            if not nextCursor or nextCursor == "" then
                if #serverData.data > 0 and not wrappedAround then
                    wrappedAround = true
                    table.clear(visitedServers)
                    clearPool(true)
                    -- Intentionally keep restrictedJobIds (Error 773 blacklist) intact until TTL expires
                    if game.JobId and game.JobId ~= "" then
                        visitedServers[game.JobId] = os.time()
                    end
                    saveHistory(Utils)
                    if attempts < maxAttempts then
                        smartWait(2.5)
                    end
                else
                    break
                end
            elseif attempts < maxAttempts then
                smartWait(2.5)
            end
        end
    end

    return nil, "No available server found"
end

local function ensureFailListener()
    if teleportFailConn then return end
    teleportFailConn = TeleportService.TeleportInitFailed:Connect(function(failedPlayer, teleportResult, errorMessage)
        if failedPlayer and failedPlayer ~= Players.LocalPlayer then return end

        local badId = lastAttemptedJobId
        lastTpFailedFlag = true
        isTeleporting = false
        lastAttemptedJobId = nil

        local kind = classifyTeleportFailure(teleportResult, errorMessage)
        warn(string.format("[DeltaHopper] Teleport failed (%s): %s | JobId=%s", kind, tostring(errorMessage), tostring(badId)))

        local nowClock = os.clock()
        local nowEpoch = os.time()

        if kind == "restricted" then
            if badId then
                restrictedJobIds[badId] = nowEpoch
                visitedServers[badId] = nowEpoch
                saveHistory(lastUtils)
                notify(lastUtils, "tp_773", "Delta Hopper", "Server restricted (Error 773) - blacklisted & skipping.", 4)
            else
                notify(lastUtils, "tp_773_rand", "Delta Hopper", "Random hop blocked (Error 773) - retrying.", 4)
            end
            nextHopAllowedAt = math.max(nextHopAllowedAt, nowClock + 2)
        elseif kind == "flooded" then
            nextHopAllowedAt = math.max(nextHopAllowedAt, nowClock + 15)
            notify(lastUtils, "tp_flood", "Delta Hopper", "Teleport flooded - cooling down 15s.", 5)
        elseif kind == "in_progress" then
            nextHopAllowedAt = math.max(nextHopAllowedAt, nowClock + 3)
        elseif kind == "unavailable" then
            if badId then
                visitedServers[badId] = nowEpoch
                saveHistory(lastUtils)
            end
            nextHopAllowedAt = math.max(nextHopAllowedAt, nowClock + 2)
            notify(lastUtils, "tp_unavail", "Delta Hopper", "Target server full/closed - trying another.", 3)
        else
            nextHopAllowedAt = math.max(nextHopAllowedAt, nowClock + 4)
            notify(lastUtils, "tp_other", "Delta Hopper", "Teleport failed - retrying next server.", 3)
        end
    end)
end

function Hop.TeleportToJobId(placeId, targetJobId, Utils, source)
    local targetPlaceId = tonumber(placeId) or game.PlaceId
    local player = Players.LocalPlayer
    if not player then return false, "Missing LocalPlayer" end
    if isTeleportLocked() then return false, "Teleport already in progress" end

    ensureFailListener()
    lastPlaceId = targetPlaceId
    lastUtils = Utils or lastUtils

    isTeleporting = true
    teleportStartedAt = os.clock()
    lastAttemptedJobId = targetJobId

    visitedServers[targetJobId] = os.time()
    pruneVisited(getCacheTTL(lastConfig))
    pruneRestricted(getRestrictedTTL(lastConfig))
    saveHistory(lastUtils)

    local viaBrowser = (source == "browser")
    local label = viaBrowser and "Browser hop: " or "Switching to server: "
    notify(lastUtils, "tp_go", "Delta Hopper", label .. string.sub(tostring(targetJobId), 1, 8) .. "...", 4)

    if viaBrowser then
        local browser = getServerBrowserRemote()
        if browser then
            local okBrowser, resBrowser = pcall(function()
                return browser:InvokeServer("teleport", targetJobId)
            end)
            if okBrowser and resBrowser ~= false then
                return true
            end
            if not (lastConfig and lastConfig.FallbackRandomTeleport == true) then
                isTeleporting = false
                lastAttemptedJobId = nil
                return false, "Browser teleport rejected"
            end
            warn("[DeltaHopper] __ServerBrowser teleport rejected; falling back to TeleportToPlaceInstance.")
        end
    end

    local success, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(targetPlaceId, targetJobId, player)
    end)

    if not success then
        isTeleporting = false
        lastAttemptedJobId = nil
        warn("[DeltaHopper] Teleport exception: " .. tostring(err))
        return false, err
    end
    return true
end

function Hop.TeleportToRandomServer(placeId, Utils, reason)
    local targetPlaceId = tonumber(placeId) or game.PlaceId
    local player = Players.LocalPlayer
    if not player then return false, "Missing LocalPlayer" end
    if isTeleportLocked() then return false, "Teleport already in progress" end

    ensureFailListener()
    lastPlaceId = targetPlaceId
    lastUtils = Utils or lastUtils

    isTeleporting = true
    teleportStartedAt = os.clock()
    -- nil so TeleportInitFailed won't blacklist an unknown random JobId
    lastAttemptedJobId = nil

    if game.JobId and game.JobId ~= "" then
        visitedServers[game.JobId] = os.time()
    end
    pruneVisited(getCacheTTL(lastConfig))
    pruneRestricted(getRestrictedTTL(lastConfig))
    saveHistory(lastUtils)

    local reasonStr = tostring(reason or "")
    local msg
    if reasonStr == "direct" then
        msg = "Direct random hop (Roblox matchmaking)..."
    elseif reasonStr:find("429", 1, true) or reasonStr:lower():find("rate limit", 1, true) then
        msg = "API 429 - hopping via Roblox matchmaking..."
    elseif reasonStr:lower():find("browser", 1, true) then
        msg = "Browser skipped - hopping via Roblox matchmaking..."
    else
        msg = "Fallback: hopping via Roblox matchmaking..."
    end
    notify(lastUtils, "tp_random", "Delta Hopper", msg, 4)

    local success, err = pcall(function()
        TeleportService:Teleport(targetPlaceId, player)
    end)

    if not success then
        isTeleporting = false
        lastAttemptedJobId = nil
        warn("[DeltaHopper] Random teleport exception: " .. tostring(err))
        return false, err
    end
    return true
end

function Hop.HopOnce(placeId, Config, Utils)
    lastPlaceId = tonumber(placeId) or game.PlaceId
    lastConfig = Config or lastConfig
    lastUtils = Utils or lastUtils

    if not lastConfig or not lastUtils then
        return false, "Missing Config or Utils"
    end
    if isHopOnceRunning then
        return false, "Hop already running"
    end

    ensureHistoryLoaded(lastUtils, lastConfig)
    ensureFailListener()
    if isTeleportLocked() then
        return false, "Teleport already in progress"
    end

    local waitLeft = nextHopAllowedAt - os.clock()
    if waitLeft > 0 then
        setStatus(string.format("Cooldown %ds...", math.ceil(waitLeft)), "warn")
        notify(lastUtils, "tp_wait", "Delta Hopper", string.format("Cooling down (%ds) before next hop...", math.ceil(waitLeft)), 3)
        return false, string.format("Cooldown %ds", math.ceil(waitLeft))
    end

    stopHopReq = false
    isHopOnceRunning = true
    local ok, res = false, nil

    local runOk, runErr = pcall(function()
        if lastConfig.DirectRandomHop == true then
            setStatus("Direct random matchmaking...", "warn")
            ok, res = Hop.TeleportToRandomServer(lastPlaceId, lastUtils, "direct")
            return
        end

        if lastConfig.UseHybridHop ~= false and lastConfig.PreferServerBrowser ~= false then
            ok, res = doBrowserHopSequence(lastConfig, lastUtils)
            if ok or res == "stopped" then
                return
            end
        end

        if lastConfig.UseGamesApiFallback == true then
            setStatus("Fallback Games V1 API...", "warn")
            local targetId, srvOrErr = Hop.FindNextServer(lastPlaceId, lastConfig, lastUtils)
            if targetId then
                local source = (type(srvOrErr) == "table") and srvOrErr.source or "api"
                ok, res = Hop.TeleportToJobId(lastPlaceId, targetId, lastUtils, source)
                return
            end
            res = srvOrErr
        end

        if lastConfig.FallbackRandomTeleport == true then
            setStatus("Fallback TeleportService (Risk 773)...", "warn")
            ok, res = Hop.TeleportToRandomServer(lastPlaceId, lastUtils, res)
        end
    end)

    isHopOnceRunning = false
    if not runOk then
        setStatus("Hop error: " .. tostring(runErr), "err")
        return false, runErr
    end
    return ok, res
end

function Hop.StartAutoHop(placeId, Config, Utils, scanCallback, onStopCallback)
    if isHoppingActive then return end
    isHoppingActive = true
    lastPlaceId = tonumber(placeId) or game.PlaceId
    lastConfig = Config
    lastUtils = Utils
    ensureHistoryLoaded(Utils, Config)
    ensureFailListener()

    currentHopThread = task.spawn(function()
        local isFirstScan = true
        while isHoppingActive do
            if isFirstScan then
                isFirstScan = false
                local settle = tonumber(Config.FastScanDelay)
                if settle == nil then settle = 0.8 end
                if settle > 0 then
                    waitInterruptible(settle)
                    if not isHoppingActive then break end
                end
            end

            local scanResult = nil
            if scanCallback then
                local okScan, resOrErr = pcall(scanCallback)
                if okScan then
                    scanResult = resOrErr
                else
                    warn("[DeltaHopper] Scan callback error: " .. tostring(resOrErr))
                end
            end

            if not isHoppingActive then break end

            if scanResult and scanResult.StopReason == "full_storage" then
                isHoppingActive = false
                Config.AutoHop = false
                if Utils and Utils.SaveConfig then
                    Utils.SaveConfig(Config)
                end
                if onStopCallback then
                    pcall(onStopCallback, "full_storage")
                end
                notify(Utils, "storage_full_stop", "Storage Full", "Auto Hop stopped (FullStorageAction=Stop).", 8)
                break
            end

            if scanResult and scanResult.HasTarget and Config.AutoStayOnFind then
                isHoppingActive = false
                Config.AutoHop = false
                if Utils and Utils.SaveConfig then
                    Utils.SaveConfig(Config)
                end
                if onStopCallback then
                    pcall(onStopCallback, "found")
                end
                Utils.PlayAlertSound()
                notify(Utils, "rare_found", "Rare Find! 🎯", "Target found. Auto Hop stopped to hold this server.", 8)
                break
            end

            local hasTarget = (scanResult and scanResult.HasTarget == true)
            local hopWait
            if not hasTarget then
                local fastDelay = tonumber(Config.EmptyServerHopDelay)
                if fastDelay == nil then fastDelay = 0.1 end
                hopWait = fastDelay
            else
                hopWait = tonumber(Config.HopDelay) or 12
            end
            waitInterruptible(hopWait)
            if not isHoppingActive then break end

            local coolLeft = nextHopAllowedAt - os.clock()
            if not canUseRandomFallback(Config) then
                coolLeft = math.max(coolLeft, rateLimitUntil - os.clock())
            end
            if coolLeft > 0 then
                waitInterruptible(coolLeft)
                if not isHoppingActive then break end
            end

            if isTeleportLocked() then
                waitInterruptible(1)
            else
                local ok = Hop.HopOnce(lastPlaceId, Config, Utils)
                if not ok then
                    local waitSec = math.max(2, nextHopAllowedAt - os.clock())
                    if not canUseRandomFallback(Config) then
                        waitSec = math.max(waitSec, rateLimitUntil - os.clock())
                    end
                    waitInterruptible(waitSec)
                else
                    -- Wait up to TELEPORT_LOCK_SECONDS; wakes early if TeleportInitFailed releases lock
                    local deadline = os.clock() + TELEPORT_LOCK_SECONDS
                    while isHoppingActive and isTeleportLocked() and os.clock() < deadline do
                        task.wait(0.15)
                    end
                end
            end
        end
    end)
end

function Hop.StopAutoHop()
    isHoppingActive = false
    stopHopReq = true
    if currentHopThread then
        pcall(task.cancel, currentHopThread)
        currentHopThread = nil
    end
end

function Hop.IsHopping()
    return isHoppingActive
end

function Hop.Destroy()
    Hop.StopAutoHop()
    isHopOnceRunning = false
    isTeleporting = false
    lastAttemptedJobId = nil
    statusListener = nil
    if teleportFailConn then
        pcall(function() teleportFailConn:Disconnect() end)
        teleportFailConn = nil
    end
end

return Hop
end)()

local Notifier = (function()
-- src/modules/notifier.lua
--[[
    Blox Fruits Notifier Module (v2.4 Patched)
    - Validates trimmed Discord Webhook URL (hostname + /api/webhooks/<id>/<token>)
    - Checks HTTP response.StatusCode (200..299) & response.Success (detects 400/404/429)
    - Uses Utils.FormatNumber for Beli/HP & live Utils.GetMaxPlayers()
    - Anti-spam cooldown per JobId::TargetKey
]]

local Players = game:GetService("Players")

local Notifier = {}

local sentCache = {}

local function trimStr(val, Utils)
    if Utils and Utils.Trim then
        return Utils.Trim(val)
    end
    return tostring(val or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function fmtNum(val, Utils)
    if Utils and Utils.FormatNumber then
        return Utils.FormatNumber(val)
    end
    return tostring(val or 0)
end

local function maxPlayers(Utils)
    if Utils and Utils.GetMaxPlayers then
        return Utils.GetMaxPlayers()
    end
    return 12
end

function Notifier.IsValidWebhookURL(webhookUrl, Utils)
    local url = trimStr(webhookUrl, Utils)
    if url == "" then return false, url end
    local lower = url:lower()
    local host = lower:match("^https://([^/%?]+)")
    if not host then return false, url end
    local validHost = (host == "discord.com"
        or host == "discordapp.com"
        or host == "canary.discord.com"
        or host == "ptb.discord.com"
        or host == "canary.discordapp.com"
        or host == "ptb.discordapp.com")
    if not validHost then return false, url end
    if not lower:match("^https://[^/]+/api/webhooks/%d+/[^/%s]+") then
        return false, url
    end
    return true, url
end

local function canNotify(key, cooldownSeconds)
    local now = os.time()
    local cd = tonumber(cooldownSeconds) or 120
    local cacheKey = tostring(game.JobId) .. "::" .. tostring(key)
    local last = sentCache[cacheKey]
    if last and (now - last) < cd then
        return false
    end
    sentCache[cacheKey] = now
    return true
end

function Notifier.ResetCooldowns()
    table.clear(sentCache)
end

local function sendWebhook(webhookUrl, payload, Utils)
    local valid, url = Notifier.IsValidWebhookURL(webhookUrl, Utils)
    if not valid then
        return false, "Invalid or empty Discord Webhook URL"
    end

    local body = Utils.JsonEncode(payload)
    local response, err = Utils.HttpRequest({
        Url = url,
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = body,
    })

    if not response then
        warn("[Notifier] Failed to send webhook: " .. tostring(err))
        return false, err
    end

    local status = tonumber(response.StatusCode)
    if (response.Success == false) or (status and (status < 200 or status >= 300)) then
        local msg = (status == 429) and "Rate limited (HTTP 429)" or ("HTTP " .. tostring(status or "Error"))
        warn("[Notifier] Discord rejected webhook: " .. msg)
        return false, msg
    end

    return true
end

function Notifier.TestWebhook(webhookUrl, Utils)
    local payload = {
        username = "Delta Blox Fruits Finder",
        embeds = {
            {
                title = "✅ Webhook Connection Test Successful!",
                description = "Delta is connected to your Discord server and ready for alerts.",
                color = 0x2ECC71,
                fields = {
                    { name = "🎮 Place ID", value = string.format("`%s`", tostring(game.PlaceId)), inline = true },
                    { name = "🆔 Server Job ID", value = string.format("`%s`", tostring(game.JobId)), inline = true },
                },
                footer = { text = "Delta Blox Fruits Finder • v2.4" },
                timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
            }
        }
    }
    return sendWebhook(webhookUrl, payload, Utils)
end

function Notifier.NotifyFruit(fruit, Config, Constants, Utils)
    if not canNotify("fruit::" .. tostring(fruit.BaseName or fruit.Name), Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or ("Sea " .. tostring(Utils.GetCurrentSea()))
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local playerCount = #Players:GetPlayers()
    local cap = maxPlayers(Utils)
    local color = Constants.RarityColors[fruit.Rarity] or 0xE67E22

    if Config.NotifyInGame then
        Utils.Notify("🍎 Spawned Fruit: " .. fruit.Name, "Rarity: " .. fruit.RarityName .. " | " .. tostring(fruit.Distance or 0) .. "m", 7)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Fruit Finder",
            content = "@everyone 🚨 **A fruit matching your filter spawned!**",
            embeds = {
                {
                    title = string.format("🍇 Fruit: %s", fruit.Name),
                    description = string.format("**Rarity:** `%s` (Tier %d/5)\n**Price:** $%s Beli\n**Distance:** %d m",
                        fruit.RarityName, fruit.Rarity, fmtNum(fruit.Price, Utils), fruit.Distance or 0),
                    color = color,
                    fields = {
                        { name = "🌊 Sea", value = seaName, inline = true },
                        { name = "👥 Players", value = string.format("%d / %d", playerCount, cap), inline = true },
                        { name = "🆔 Server JobId", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

function Notifier.NotifyBoss(boss, Config, Constants, Utils)
    if not canNotify("boss::" .. tostring(boss.Name), Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or ("Sea " .. tostring(Utils.GetCurrentSea()))
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local playerCount = #Players:GetPlayers()
    local cap = maxPlayers(Utils)
    local color = (boss.Type == "Elite") and Constants.SpecialColors.Elite or Constants.SpecialColors.Boss

    if Config.NotifyInGame then
        Utils.Notify("👑 Boss: " .. boss.Name, "Type: " .. boss.Type .. " | HP: " .. tostring(boss.HealthPercent) .. "%", 6)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Boss Finder",
            content = "⚔️ **An active boss has been detected!**",
            embeds = {
                {
                    title = string.format("👑 Boss: %s", boss.Name),
                    description = string.format("**Type:** `%s`\n**Health:** %s / %s (%d%%)\n**Distance:** %d m",
                        boss.Type, fmtNum(boss.Health, Utils), fmtNum(boss.MaxHealth, Utils), boss.HealthPercent, boss.Distance or 0),
                    color = color,
                    fields = {
                        { name = "🌊 Sea", value = seaName, inline = true },
                        { name = "👥 Players", value = string.format("%d / %d", playerCount, cap), inline = true },
                        { name = "🆔 Server JobId", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

function Notifier.NotifyMirage(mirageData, Config, Constants, Utils)
    local eventName = (mirageData and mirageData.Name) or "Mirage Island"
    if not canNotify("event::" .. eventName, Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or "Sea 3"
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local color = (mirageData and mirageData.Type == "Kitsune")
        and Constants.SpecialColors.Kitsune
        or Constants.SpecialColors.Mirage
    local distText = (mirageData and mirageData.Distance and mirageData.Distance > 0)
        and (" (" .. tostring(mirageData.Distance) .. "m)") or ""

    if Config.NotifyInGame then
        Utils.Notify("🏝️ " .. eventName .. "!", eventName .. " detected" .. distText .. "!", 10)
    end
    if Config.SoundAlert then Utils.PlayAlertSound() end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Event Finder",
            content = "@everyone 🏝️ **Rare Event: " .. eventName .. " appeared!**",
            embeds = {
                {
                    title = "🏝️ " .. eventName .. " is active!",
                    description = "Event island detected on the current server map." .. distText,
                    color = color,
                    fields = {
                        { name = "🌊 Sea", value = seaName, inline = true },
                        { name = "🆔 Job ID", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

function Notifier.NotifyFullMoon(moonData, Config, Constants, Utils)
    if not canNotify("event::FullMoon", Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or "Blox Fruits"
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local desc = (moonData and moonData.Description) or "Full Moon Active"

    if Config.NotifyInGame then
        Utils.Notify("🌕 Full Moon!", desc, 10)
    end
    if Config.SoundAlert then Utils.PlayAlertSound() end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Event Finder",
            content = "🌕 **" .. desc .. " in this server!**",
            embeds = {
                {
                    title = "🌕 " .. desc,
                    description = "Ready for Race V4 trials and Mirage resonance!",
                    color = Constants.SpecialColors.FullMoon,
                    fields = {
                        { name = "🌊 Sea", value = seaName, inline = true },
                        { name = "🆔 Job ID", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

function Notifier.NotifySwordDealer(dealerData, Config, Constants, Utils)
    if not canNotify("event::SwordDealer", Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local distText = (dealerData and dealerData.Distance and dealerData.Distance > 0)
        and (" (" .. tostring(dealerData.Distance) .. "m)") or ""

    if Config.NotifyInGame then
        Utils.Notify("⚔️ Legendary Sword Dealer!", "Available in Sea 2 (Saishi / Oroshi / Shizu)" .. distText, 8)
    end
    if Config.SoundAlert then Utils.PlayAlertSound() end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Event Finder",
            content = "⚔️ **Legendary Sword Dealer is in this server (Sea 2)!**",
            embeds = {
                {
                    title = "⚔️ Legendary Sword Dealer detected",
                    description = "Sells one of the legendary swords: **Saishi, Oroshi, or Shizu** (2,000,000 Beli)." .. distText,
                    color = Constants.SpecialColors.SwordDealer,
                    fields = {
                        { name = "🆔 Job ID", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

return Notifier
end)()

local UI = (function()
-- src/modules/ui.lua
--[[
    Blox Fruits UI Module - Redz Hub Style (Delta Mobile v2.6.2 Upgraded)
    - Enlarged mobile-first layout: Large 540x352 (default) <-> Compact 448x298 toggle
    - Animated sliding pill toggles (entire row tappable for thumbs)
    - Segmented toggle bars (Hop Mode, Region, Player Cap, Fruit Filter, Full Storage, API Sort)
    - Live __ServerBrowser telemetry card + Refresh Pool + Hop/Stop button
    - Floating 56x56 button with live AutoHop indicator dot
    - Full connection tracking & clean Destroy() (0 ghost listeners on re-execute)
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local UI = {}

local CoreGui = nil
pcall(function()
    CoreGui = game:GetService("CoreGui")
end)

local GUI_NAME = "DeltaBloxFruitsFinder"

local function isInstance(value)
    if value == nil then return false end
    local ok, name = pcall(function() return value.Name end)
    return ok and type(name) == "string"
end

function UI.GetGuiParents()
    local parents = {}
    local seen = {}

    local function add(obj)
        if obj == nil or seen[obj] then return end
        seen[obj] = true
        if isInstance(obj) and type(obj.FindFirstChild) == "function" then
            parents[#parents + 1] = obj
        end
    end

    if type(gethui) == "function" then
        local ok, hidden = pcall(gethui)
        if ok then add(hidden) end
    end

    add(CoreGui)

    local okPlayer, playerGui = pcall(function()
        local localPlayer = Players.LocalPlayer
        if not localPlayer then return nil end
        return localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 10)
    end)
    if okPlayer then add(playerGui) end

    return parents
end

function UI.ParentScreenGui(gui)
    for _, candidate in ipairs(UI.GetGuiParents()) do
        local ok = pcall(function() gui.Parent = candidate end)
        if ok and gui.Parent == candidate then
            return candidate
        end
    end

    local ok = pcall(function()
        local localPlayer = Players.LocalPlayer
        local pg = localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 10)
        gui.Parent = pg
    end)
    if ok and gui.Parent then
        return gui.Parent
    end
    return nil
end

function UI.DestroyOldGuis()
    for _, parent in ipairs(UI.GetGuiParents()) do
        local guard = 0
        local target = parent:FindFirstChild(GUI_NAME, true)
        while target and guard < 8 do
            guard = guard + 1
            pcall(function() target:Destroy() end)
            target = parent:FindFirstChild(GUI_NAME, true)
        end

        local floatGuard = 0
        local floatLeftover = parent:FindFirstChild("DeltaFloatBtn", true)
        while floatLeftover and floatGuard < 8 do
            floatGuard = floatGuard + 1
            pcall(function() floatLeftover:Destroy() end)
            floatLeftover = parent:FindFirstChild("DeltaFloatBtn", true)
        end
    end
end

local resultConnections = {}
local function clearResultConnections()
    for _, conn in ipairs(resultConnections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(resultConnections)
end

local function resolveFruitFilterMode(Config)
    if Config.NotifyAllFruits or Config.FruitFilter == "All" then
        return "All"
    elseif Config.FruitFilter == "MythicalOnly" or Config.MinFruitRarity == 5 then
        return "MythicalOnly"
    end
    return "RareOnly"
end

local function applyFruitFilterMode(Config, mode)
    if mode == "All" then
        Config.FruitFilter = "All"
        Config.MinFruitRarity = 1
        Config.NotifyAllFruits = true
    elseif mode == "MythicalOnly" then
        Config.FruitFilter = "MythicalOnly"
        Config.MinFruitRarity = 5
        Config.NotifyAllFruits = false
    else
        Config.FruitFilter = "RareOnly"
        Config.MinFruitRarity = 4
        Config.NotifyAllFruits = false
    end
end

local function resolveLiveTargetPosition(targetInstance, fallbackPos, Utils, checkAlive)
    if targetInstance then
        local okParent, parent = pcall(function() return targetInstance.Parent end)
        if not okParent or parent == nil then
            return nil, "gone"
        end
        if checkAlive then
            local okAlive, dead = pcall(function()
                local hum = targetInstance:FindFirstChildOfClass("Humanoid")
                return hum and hum.Health <= 0
            end)
            if okAlive and dead then
                return nil, "dead"
            end
        end
        local livePos = Utils and Utils.GetInstancePosition and Utils.GetInstancePosition(targetInstance) or nil
        if typeof(livePos) == "Vector3" then
            return livePos, nil
        end
    end
    if typeof(fallbackPos) == "Vector3" then
        return fallbackPos, nil
    end
    return nil, "nopos"
end

local function addStroke(inst, color, thickness)
    local stroke = Instance.new("UIStroke")
    stroke.Color = color
    stroke.Thickness = thickness or 1
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = inst
    return stroke
end

function UI.Create(Config, Constants, Utils, Detector, Hop, Notifier, onUnload)
    UI.DestroyOldGuis()
    clearResultConnections()

    if Config.LargeUI == nil then
        Config.LargeUI = true
    end

    local connections = {}
    local function trackConn(conn)
        if conn then connections[#connections + 1] = conn end
        return conn
    end

    local ScreenGui = Instance.new("ScreenGui")
    ScreenGui.Name = GUI_NAME
    ScreenGui.ResetOnSpawn = false
    ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    ScreenGui.DisplayOrder = 999999
    ScreenGui.IgnoreGuiInset = true
    ScreenGui.Enabled = true

    pcall(function() ScreenGui.ClipToDeviceSafeArea = false end)
    pcall(function() ScreenGui.OnTopOfCoreBlur = true end)

    local parent = UI.ParentScreenGui(ScreenGui)
    if not parent then
        warn("[DeltaBlox UI] Could not parent the ScreenGui in any GUI container!")
        return nil
    end

    local C_BG = Color3.fromRGB(16, 17, 23)
    local C_TOPBAR = Color3.fromRGB(22, 24, 33)
    local C_CARD = Color3.fromRGB(26, 29, 40)
    local C_CARD_DARK = Color3.fromRGB(20, 22, 30)
    local C_STROKE = Color3.fromRGB(43, 47, 64)
    local C_ACCENT = Color3.fromRGB(255, 51, 85)
    local C_TEXT = Color3.fromRGB(242, 244, 248)
    local C_TEXT_MUTED = Color3.fromRGB(150, 157, 174)
    local C_GREEN = Color3.fromRGB(46, 204, 113)
    local C_AMBER = Color3.fromRGB(241, 196, 15)
    local C_RED = Color3.fromRGB(231, 76, 60)
    local C_GRAY = Color3.fromRGB(54, 60, 79)
    local C_BTN_SEC = Color3.fromRGB(42, 47, 64)

    local function computeWindowMetrics(isLarge)
        local vp = Utils.GetViewport()
        local baseW = isLarge and 540 or 448
        local baseH = isLarge and 352 or 298
        local scale = 1
        if vp.X > 40 and vp.Y > 40 then
            scale = math.min(1.06, (vp.X - 18) / baseW, (vp.Y - 18) / baseH)
        end
        if scale < 0.68 then scale = 0.68 end
        local w = math.floor(baseW * scale)
        local h = math.floor(baseH * scale)
        local sx = math.max(8, math.floor((vp.X - w) / 2))
        local sy = math.max(8, math.floor((vp.Y - h) / 2))
        return w, h, sx, sy, scale
    end

    local WIN_W, WIN_H, startX, startY = computeWindowMetrics(Config.LargeUI ~= false)

    -- 1. Floating Toggle Button (56x56 + AutoHop status dot)
    local FloatButton = Instance.new("ImageButton")
    FloatButton.Name = "DeltaFloatBtn"
    FloatButton.Size = UDim2.new(0, 56, 0, 56)
    FloatButton.Position = UDim2.new(0, 14, 0.35, 0)
    FloatButton.BackgroundColor3 = C_BG
    FloatButton.BorderSizePixel = 0
    FloatButton.AutoButtonColor = false
    FloatButton.Active = true
    FloatButton.ZIndex = 1000
    FloatButton.Parent = ScreenGui
    Instance.new("UICorner", FloatButton).CornerRadius = UDim.new(0, 28)
    addStroke(FloatButton, C_ACCENT, 2)

    local FloatIcon = Instance.new("TextLabel")
    FloatIcon.Name = "Icon"
    FloatIcon.Size = UDim2.new(1, 0, 1, 0)
    FloatIcon.BackgroundTransparency = 1
    FloatIcon.Font = Enum.Font.GothamBold
    FloatIcon.Text = "🍎"
    FloatIcon.TextSize = 27
    FloatIcon.TextColor3 = Color3.fromRGB(255, 255, 255)
    FloatIcon.ZIndex = 1001
    FloatIcon.Parent = FloatButton

    local FloatStatusDot = Instance.new("Frame")
    FloatStatusDot.Name = "StatusDot"
    FloatStatusDot.Size = UDim2.new(0, 14, 0, 14)
    FloatStatusDot.Position = UDim2.new(1, -13, 1, -13)
    FloatStatusDot.BackgroundColor3 = Config.AutoHop and C_GREEN or C_GRAY
    FloatStatusDot.BorderSizePixel = 0
    FloatStatusDot.ZIndex = 1002
    FloatStatusDot.Parent = FloatButton
    Instance.new("UICorner", FloatStatusDot).CornerRadius = UDim.new(1, 0)
    addStroke(FloatStatusDot, C_BG, 2)

    local floatDrag = Utils.MakeDraggable(FloatButton, FloatButton, true)

    -- 2. Main Window
    local MainFrame = Instance.new("Frame")
    MainFrame.Name = "MainFrame"
    MainFrame.Size = UDim2.new(0, WIN_W, 0, WIN_H)
    MainFrame.Position = UDim2.new(0, startX, 0, startY)
    MainFrame.BackgroundColor3 = C_BG
    MainFrame.BorderSizePixel = 0
    MainFrame.ClipsDescendants = true
    MainFrame.Visible = true
    MainFrame.Active = true
    MainFrame.ZIndex = 900
    MainFrame.Parent = ScreenGui
    Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 12)
    addStroke(MainFrame, C_STROKE, 1.5)

    -- TopBar (42px)
    local TopBar = Instance.new("Frame")
    TopBar.Name = "TopBar"
    TopBar.Size = UDim2.new(1, 0, 0, 42)
    TopBar.BackgroundColor3 = C_TOPBAR
    TopBar.BorderSizePixel = 0
    TopBar.Active = true
    TopBar.Parent = MainFrame
    Instance.new("UICorner", TopBar).CornerRadius = UDim.new(0, 12)

    local TopBarBottomFill = Instance.new("Frame")
    TopBarBottomFill.Size = UDim2.new(1, 0, 0, 10)
    TopBarBottomFill.Position = UDim2.new(0, 0, 1, -10)
    TopBarBottomFill.BackgroundColor3 = C_TOPBAR
    TopBarBottomFill.BorderSizePixel = 0
    TopBarBottomFill.Parent = TopBar

    local TopDivider = Instance.new("Frame")
    TopDivider.Size = UDim2.new(1, 0, 0, 1)
    TopDivider.Position = UDim2.new(0, 0, 1, -1)
    TopDivider.BackgroundColor3 = C_STROKE
    TopDivider.BorderSizePixel = 0
    TopDivider.Parent = TopBar

    local mainDrag = Utils.MakeDraggable(TopBar, MainFrame, true)

    local TitleDot = Instance.new("Frame")
    TitleDot.Size = UDim2.new(0, 9, 0, 9)
    TitleDot.Position = UDim2.new(0, 12, 0.5, -4)
    TitleDot.BackgroundColor3 = C_ACCENT
    TitleDot.BorderSizePixel = 0
    TitleDot.Parent = TopBar
    Instance.new("UICorner", TitleDot).CornerRadius = UDim.new(1, 0)

    local Title = Instance.new("TextLabel")
    Title.Size = UDim2.new(1, -148, 1, 0)
    Title.Position = UDim2.new(0, 28, 0, 0)
    Title.BackgroundTransparency = 1
    Title.Font = Enum.Font.GothamBold
    Title.Text = "REDZ STYLE • BLOX FRUITS v2.6.2"
    Title.TextColor3 = C_TEXT
    Title.TextSize = 13
    Title.TextTruncate = Enum.TextTruncate.AtEnd
    Title.TextXAlignment = Enum.TextXAlignment.Left
    Title.Parent = TopBar

    local SizeBtn = Instance.new("TextButton")
    SizeBtn.Size = UDim2.new(0, 38, 0, 28)
    SizeBtn.Position = UDim2.new(1, -112, 0.5, -14)
    SizeBtn.BackgroundColor3 = Color3.fromRGB(35, 39, 54)
    SizeBtn.BorderSizePixel = 0
    SizeBtn.Font = Enum.Font.GothamBold
    SizeBtn.Text = (Config.LargeUI ~= false) and "⤡ M" or "⤢ L"
    SizeBtn.TextColor3 = C_TEXT
    SizeBtn.TextSize = 11
    SizeBtn.Parent = TopBar
    Instance.new("UICorner", SizeBtn).CornerRadius = UDim.new(0, 7)

    local MinBtn = Instance.new("TextButton")
    MinBtn.Size = UDim2.new(0, 30, 0, 28)
    MinBtn.Position = UDim2.new(1, -70, 0.5, -14)
    MinBtn.BackgroundColor3 = Color3.fromRGB(35, 39, 54)
    MinBtn.BorderSizePixel = 0
    MinBtn.Font = Enum.Font.GothamBold
    MinBtn.Text = "—"
    MinBtn.TextColor3 = C_TEXT_MUTED
    MinBtn.TextSize = 13
    MinBtn.Parent = TopBar
    Instance.new("UICorner", MinBtn).CornerRadius = UDim.new(0, 7)

    local CloseBtn = Instance.new("TextButton")
    CloseBtn.Size = UDim2.new(0, 30, 0, 28)
    CloseBtn.Position = UDim2.new(1, -36, 0.5, -14)
    CloseBtn.BackgroundColor3 = Color3.fromRGB(48, 30, 38)
    CloseBtn.BorderSizePixel = 0
    CloseBtn.Font = Enum.Font.GothamBold
    CloseBtn.Text = "✕"
    CloseBtn.TextColor3 = C_ACCENT
    CloseBtn.TextSize = 13
    CloseBtn.Parent = TopBar
    Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 7)

    local function hideToFloat()
        MainFrame.Visible = false
        Utils.Notify("Delta Blox Fruits", "UI disembunyikan. Tap 🍎 untuk membuka lagi.", 3)
    end
    trackConn(MinBtn.MouseButton1Click:Connect(hideToFloat))
    trackConn(CloseBtn.MouseButton1Click:Connect(hideToFloat))

    trackConn(FloatButton.MouseButton1Click:Connect(function()
        if floatDrag.WasDragged then
            floatDrag.WasDragged = false
            return
        end
        MainFrame.Visible = not MainFrame.Visible
    end))

    -- Status / InfoBar (28px)
    local InfoBar = Instance.new("Frame")
    InfoBar.Size = UDim2.new(1, -20, 0, 28)
    InfoBar.Position = UDim2.new(0, 10, 0, 48)
    InfoBar.BackgroundColor3 = C_CARD_DARK
    InfoBar.BorderSizePixel = 0
    InfoBar.Parent = MainFrame
    Instance.new("UICorner", InfoBar).CornerRadius = UDim.new(0, 7)
    addStroke(InfoBar, C_STROKE, 1)

    local InfoText = Instance.new("TextLabel")
    InfoText.Size = UDim2.new(1, -16, 1, 0)
    InfoText.Position = UDim2.new(0, 8, 0, 0)
    InfoText.BackgroundTransparency = 1
    InfoText.Font = Enum.Font.GothamMedium
    InfoText.TextColor3 = C_TEXT_MUTED
    InfoText.TextSize = 11
    InfoText.TextTruncate = Enum.TextTruncate.AtEnd
    InfoText.TextXAlignment = Enum.TextXAlignment.Left
    InfoText.Parent = InfoBar

    local function refreshInfoBar()
        local cap = Utils.GetMaxPlayers and Utils.GetMaxPlayers() or 12
        local poolInfo = ""
        if Hop and Hop.GetStatus then
            local st = Hop.GetStatus()
            local total = st.BrowserCount or st.PoolCount or 0
            if total > 0 then
                poolInfo = string.format(" | 🌐 %d srv (%d cocok)", total, st.EligibleCount or 0)
            end
        end
        InfoText.Text = string.format("🌊 Sea %d | 👥 %d/%d | 🆔 %s%s",
            Utils.GetCurrentSea(), #Players:GetPlayers(), cap, string.sub(tostring(game.JobId), 1, 8), poolInfo)
    end
    refreshInfoBar()

    trackConn(Players.PlayerAdded:Connect(refreshInfoBar))
    trackConn(Players.PlayerRemoving:Connect(function()
        task.defer(refreshInfoBar)
    end))

    local SIDEBAR_W = math.max(92, math.min(130, math.floor(WIN_W * 0.23)))

    local TabContainer = Instance.new("Frame")
    TabContainer.Size = UDim2.new(0, SIDEBAR_W, 1, -90)
    TabContainer.Position = UDim2.new(0, 10, 0, 82)
    TabContainer.BackgroundColor3 = C_TOPBAR
    TabContainer.BorderSizePixel = 0
    TabContainer.Parent = MainFrame
    Instance.new("UICorner", TabContainer).CornerRadius = UDim.new(0, 8)
    addStroke(TabContainer, C_STROKE, 1)

    local ContentContainer = Instance.new("Frame")
    ContentContainer.Size = UDim2.new(1, -(SIDEBAR_W + 26), 1, -90)
    ContentContainer.Position = UDim2.new(0, SIDEBAR_W + 16, 0, 82)
    ContentContainer.BackgroundTransparency = 1
    ContentContainer.Parent = MainFrame

    local tabButtons = {}
    local pageOrderCounter = {}

    local function nextOrder(page)
        local n = (pageOrderCounter[page] or 0) + 1
        pageOrderCounter[page] = n
        return n
    end

    local function createTab(id)
        local page = Instance.new("ScrollingFrame")
        page.Name = id .. "Page"
        page.Size = UDim2.new(1, 0, 1, 0)
        page.BackgroundTransparency = 1
        page.BorderSizePixel = 0
        page.ScrollBarThickness = 5
        page.ScrollBarImageColor3 = C_ACCENT
        page.Visible = false
        page.CanvasSize = UDim2.new(0, 0, 0, 0)
        page.AutomaticCanvasSize = Enum.AutomaticSize.Y
        page.Parent = ContentContainer

        local layout = Instance.new("UIListLayout")
        layout.SortOrder = Enum.SortOrder.LayoutOrder
        layout.Padding = UDim.new(0, 6)
        layout.Parent = page

        local padding = Instance.new("UIPadding")
        padding.PaddingTop = UDim.new(0, 2)
        padding.PaddingBottom = UDim.new(0, 12)
        padding.PaddingRight = UDim.new(0, 6)
        padding.Parent = page

        return page
    end

    local tabHopper = createTab("Hopper")
    local tabFilters = createTab("Filters")
    local tabWebhook = createTab("Webhook")
    local tabLive = createTab("Live")

    local tabList = {
        { id = "Hopper", label = "🌐 Hopper", page = tabHopper },
        { id = "Filters", label = "🔍 Filters", page = tabFilters },
        { id = "Webhook", label = "📡 Webhook", page = tabWebhook },
        { id = "Live", label = "📋 Live Scan", page = tabLive },
    }

    local function switchTab(activeId)
        for _, item in ipairs(tabList) do
            local isActive = (item.id == activeId)
            item.page.Visible = isActive
            local btn = tabButtons[item.id]
            if btn then
                btn.BackgroundColor3 = isActive and C_ACCENT or Color3.fromRGB(28, 31, 42)
                btn.TextColor3 = isActive and Color3.fromRGB(255, 255, 255) or C_TEXT_MUTED
            end
        end
    end

    local tabLayout = Instance.new("UIListLayout")
    tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
    tabLayout.Padding = UDim.new(0, 5)
    tabLayout.Parent = TabContainer

    local tabPad = Instance.new("UIPadding")
    tabPad.PaddingTop = UDim.new(0, 7)
    tabPad.PaddingLeft = UDim.new(0, 7)
    tabPad.PaddingRight = UDim.new(0, 7)
    tabPad.Parent = TabContainer

    for idx, item in ipairs(tabList) do
        local btn = Instance.new("TextButton")
        btn.Name = item.id .. "Btn"
        btn.LayoutOrder = idx
        btn.Size = UDim2.new(1, 0, 0, 38)
        btn.BackgroundColor3 = (idx == 1) and C_ACCENT or Color3.fromRGB(28, 31, 42)
        btn.BorderSizePixel = 0
        btn.Font = Enum.Font.GothamBold
        btn.Text = item.label
        btn.TextColor3 = (idx == 1) and Color3.fromRGB(255, 255, 255) or C_TEXT_MUTED
        btn.TextSize = 12
        btn.TextTruncate = Enum.TextTruncate.AtEnd
        btn.Parent = TabContainer
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)

        tabButtons[item.id] = btn
        trackConn(btn.MouseButton1Click:Connect(function()
            switchTab(item.id)
        end))
    end

    -- ==========================================
    -- UI COMPONENT HELPERS
    -- ==========================================
    local function createSectionHeader(parentPage, text)
        local lbl = Instance.new("TextLabel")
        lbl.LayoutOrder = nextOrder(parentPage)
        lbl.Size = UDim2.new(1, 0, 0, 18)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.GothamBold
        lbl.Text = text
        lbl.TextColor3 = C_ACCENT
        lbl.TextSize = 10
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = parentPage
        return lbl
    end

    local function createToggle(parentPage, text, subText, defaultVal, callback)
        local hasSub = (type(subText) == "string" and subText ~= "")
        local rowH = hasSub and 46 or 38

        local frame = Instance.new("TextButton")
        frame.LayoutOrder = nextOrder(parentPage)
        frame.Size = UDim2.new(1, 0, 0, rowH)
        frame.BackgroundColor3 = C_CARD
        frame.BorderSizePixel = 0
        frame.AutoButtonColor = false
        frame.Text = ""
        frame.Parent = parentPage
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
        local rowStroke = addStroke(frame, C_STROKE, 1)

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -68, 0, 18)
        label.Position = hasSub and UDim2.new(0, 11, 0, 6) or UDim2.new(0, 11, 0.5, -9)
        label.BackgroundTransparency = 1
        label.Font = Enum.Font.GothamMedium
        label.Text = text
        label.TextColor3 = C_TEXT
        label.TextSize = 12
        label.TextTruncate = Enum.TextTruncate.AtEnd
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Parent = frame

        if hasSub then
            local sub = Instance.new("TextLabel")
            sub.Size = UDim2.new(1, -68, 0, 14)
            sub.Position = UDim2.new(0, 11, 0, 25)
            sub.BackgroundTransparency = 1
            sub.Font = Enum.Font.Gotham
            sub.Text = subText
            sub.TextColor3 = C_TEXT_MUTED
            sub.TextSize = 10
            sub.TextTruncate = Enum.TextTruncate.AtEnd
            sub.TextXAlignment = Enum.TextXAlignment.Left
            sub.Parent = frame
        end

        local track = Instance.new("Frame")
        track.Size = UDim2.new(0, 48, 0, 24)
        track.Position = UDim2.new(1, -58, 0.5, -12)
        track.BackgroundColor3 = defaultVal and C_GREEN or C_GRAY
        track.BorderSizePixel = 0
        track.Parent = frame
        Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

        local knob = Instance.new("Frame")
        knob.Size = UDim2.new(0, 18, 0, 18)
        knob.Position = defaultVal and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9)
        knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        knob.BorderSizePixel = 0
        knob.Parent = track
        Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

        local state = (defaultVal == true)
        local function setVisual(newVal, instant)
            state = (newVal == true)
            local targetTrack = state and C_GREEN or C_GRAY
            local targetPos = state and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9)
            rowStroke.Color = state and Color3.fromRGB(46, 120, 82) or C_STROKE
            if instant then
                track.BackgroundColor3 = targetTrack
                knob.Position = targetPos
            else
                local ok = pcall(function()
                    local ti = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                    TweenService:Create(track, ti, { BackgroundColor3 = targetTrack }):Play()
                    TweenService:Create(knob, ti, { Position = targetPos }):Play()
                end)
                if not ok then
                    track.BackgroundColor3 = targetTrack
                    knob.Position = targetPos
                end
            end
        end

        setVisual(state, true)

        trackConn(frame.MouseButton1Click:Connect(function()
            setVisual(not state, false)
            if callback then callback(state) end
        end))

        return frame, function(v) setVisual(v, false) end
    end

    local function createSegmented(parentPage, titleText, options, initialVal, onSelect)
        local container = Instance.new("Frame")
        container.LayoutOrder = nextOrder(parentPage)
        container.Size = UDim2.new(1, 0, 0, 56)
        container.BackgroundColor3 = C_CARD
        container.BorderSizePixel = 0
        container.Parent = parentPage
        Instance.new("UICorner", container).CornerRadius = UDim.new(0, 8)
        addStroke(container, C_STROKE, 1)

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -20, 0, 16)
        lbl.Position = UDim2.new(0, 10, 0, 5)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.GothamMedium
        lbl.Text = titleText
        lbl.TextColor3 = C_TEXT_MUTED
        lbl.TextSize = 10
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = container

        local bar = Instance.new("Frame")
        bar.Size = UDim2.new(1, -16, 0, 28)
        bar.Position = UDim2.new(0, 8, 0, 22)
        bar.BackgroundColor3 = C_CARD_DARK
        bar.BorderSizePixel = 0
        bar.Parent = container
        Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 6)

        local grid = Instance.new("UIListLayout")
        grid.FillDirection = Enum.FillDirection.Horizontal
        grid.SortOrder = Enum.SortOrder.LayoutOrder
        grid.Padding = UDim.new(0, 3)
        grid.Parent = bar

        local pad = Instance.new("UIPadding")
        pad.PaddingLeft = UDim.new(0, 3)
        pad.PaddingRight = UDim.new(0, 3)
        pad.PaddingTop = UDim.new(0, 3)
        pad.PaddingBottom = UDim.new(0, 3)
        pad.Parent = bar

        local btns = {}
        local count = #options
        local function paint(activeVal)
            for _, opt in ipairs(options) do
                local b = btns[opt.value]
                if b then
                    local active = (opt.value == activeVal)
                    b.BackgroundColor3 = active and (opt.color or C_ACCENT) or Color3.fromRGB(30, 33, 45)
                    b.TextColor3 = active and Color3.fromRGB(255, 255, 255) or C_TEXT_MUTED
                    b.Font = active and Enum.Font.GothamBold or Enum.Font.GothamMedium
                end
            end
        end

        for i, opt in ipairs(options) do
            local b = Instance.new("TextButton")
            b.LayoutOrder = i
            b.Size = UDim2.new(1 / count, -3, 1, 0)
            b.BackgroundColor3 = Color3.fromRGB(30, 33, 45)
            b.BorderSizePixel = 0
            b.Text = opt.label
            b.TextSize = 11
            b.TextTruncate = Enum.TextTruncate.AtEnd
            b.Parent = bar
            Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
            btns[opt.value] = b

            trackConn(b.MouseButton1Click:Connect(function()
                paint(opt.value)
                if onSelect then onSelect(opt.value) end
            end))
        end

        paint(initialVal)
        return container, paint
    end

    local function createButton(parentPage, text, color, callback, height)
        local btn = Instance.new("TextButton")
        btn.LayoutOrder = nextOrder(parentPage)
        btn.Size = UDim2.new(1, 0, 0, height or 36)
        btn.BackgroundColor3 = color or C_BTN_SEC
        btn.BorderSizePixel = 0
        btn.Font = Enum.Font.GothamBold
        btn.Text = text
        btn.TextColor3 = Color3.fromRGB(255, 255, 255)
        btn.TextSize = 12
        btn.TextTruncate = Enum.TextTruncate.AtEnd
        btn.Parent = parentPage
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)
        trackConn(btn.MouseButton1Click:Connect(function()
            if callback then callback() end
        end))
        return btn
    end

    local function createButtonRow(parentPage, leftDef, rightDef)
        local row = Instance.new("Frame")
        row.LayoutOrder = nextOrder(parentPage)
        row.Size = UDim2.new(1, 0, 0, 36)
        row.BackgroundTransparency = 1
        row.Parent = parentPage

        local lBtn = Instance.new("TextButton")
        lBtn.Size = UDim2.new(0.5, -3, 1, 0)
        lBtn.Position = UDim2.new(0, 0, 0, 0)
        lBtn.BackgroundColor3 = leftDef.color or C_BTN_SEC
        lBtn.BorderSizePixel = 0
        lBtn.Font = Enum.Font.GothamBold
        lBtn.Text = leftDef.text
        lBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        lBtn.TextSize = 11
        lBtn.TextTruncate = Enum.TextTruncate.AtEnd
        lBtn.Parent = row
        Instance.new("UICorner", lBtn).CornerRadius = UDim.new(0, 8)
        trackConn(lBtn.MouseButton1Click:Connect(function()
            if leftDef.callback then leftDef.callback() end
        end))

        local rBtn = Instance.new("TextButton")
        rBtn.Size = UDim2.new(0.5, -3, 1, 0)
        rBtn.Position = UDim2.new(0.5, 3, 0, 0)
        rBtn.BackgroundColor3 = rightDef.color or C_BTN_SEC
        rBtn.BorderSizePixel = 0
        rBtn.Font = Enum.Font.GothamBold
        rBtn.Text = rightDef.text
        rBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        rBtn.TextSize = 11
        rBtn.TextTruncate = Enum.TextTruncate.AtEnd
        rBtn.Parent = row
        Instance.new("UICorner", rBtn).CornerRadius = UDim.new(0, 8)
        trackConn(rBtn.MouseButton1Click:Connect(function()
            if rightDef.callback then rightDef.callback() end
        end))

        return lBtn, rBtn
    end

    local function saveConfig()
        if Utils and Utils.SaveConfig then
            Utils.SaveConfig(Config)
        end
    end

    local setLargeUIToggleUI = nil
    local function applyWindowSize(isLarge, notifyUser, skipToggleSync)
        Config.LargeUI = (isLarge == true)
        WIN_W, WIN_H, startX, startY = computeWindowMetrics(Config.LargeUI)
        MainFrame.Size = UDim2.new(0, WIN_W, 0, WIN_H)
        MainFrame.Position = UDim2.new(0, startX, 0, startY)

        SIDEBAR_W = math.max(92, math.min(130, math.floor(WIN_W * 0.23)))
        TabContainer.Size = UDim2.new(0, SIDEBAR_W, 1, -90)
        ContentContainer.Size = UDim2.new(1, -(SIDEBAR_W + 26), 1, -90)
        ContentContainer.Position = UDim2.new(0, SIDEBAR_W + 16, 0, 82)

        SizeBtn.Text = Config.LargeUI and "⤡ M" or "⤢ L"
        if (not skipToggleSync) and setLargeUIToggleUI then
            setLargeUIToggleUI(Config.LargeUI)
        end
        saveConfig()
        if notifyUser then
            Utils.Notify("UI Size", Config.LargeUI and "Large UI aktif (540x352)." or "Compact UI aktif (448x298).", 2)
        end
    end

    trackConn(SizeBtn.MouseButton1Click:Connect(function()
        applyWindowSize(not (Config.LargeUI ~= false), true, false)
    end))

    -- ==========================================
    -- TAB 1: HOPPER
    -- ==========================================
    createSectionHeader(tabHopper, "⚡ SERVERBROWSER HOP (ANTI-773)")

    local telemetryCard = Instance.new("Frame")
    telemetryCard.LayoutOrder = nextOrder(tabHopper)
    telemetryCard.Size = UDim2.new(1, 0, 0, 46)
    telemetryCard.BackgroundColor3 = C_CARD_DARK
    telemetryCard.BorderSizePixel = 0
    telemetryCard.Parent = tabHopper
    Instance.new("UICorner", telemetryCard).CornerRadius = UDim.new(0, 8)
    addStroke(telemetryCard, C_STROKE, 1)

    local statusLine = Instance.new("TextLabel")
    statusLine.Size = UDim2.new(1, -18, 0, 18)
    statusLine.Position = UDim2.new(0, 9, 0, 5)
    statusLine.BackgroundTransparency = 1
    statusLine.Font = Enum.Font.GothamBold
    statusLine.Text = "Status: Idle"
    statusLine.TextColor3 = C_TEXT
    statusLine.TextSize = 11
    statusLine.TextTruncate = Enum.TextTruncate.AtEnd
    statusLine.TextXAlignment = Enum.TextXAlignment.Left
    statusLine.Parent = telemetryCard

    local metaLine = Instance.new("TextLabel")
    metaLine.Size = UDim2.new(1, -18, 0, 16)
    metaLine.Position = UDim2.new(0, 9, 0, 24)
    metaLine.BackgroundTransparency = 1
    metaLine.Font = Enum.Font.Gotham
    metaLine.Text = "Pool: 0 srv | Cocok: 0 | Cache: -"
    metaLine.TextColor3 = C_TEXT_MUTED
    metaLine.TextSize = 10
    metaLine.TextTruncate = Enum.TextTruncate.AtEnd
    metaLine.TextXAlignment = Enum.TextXAlignment.Left
    metaLine.Parent = telemetryCard

    local function updateTelemetry(overrideMsg, overrideKind)
        local kind = overrideKind
        local msg = overrideMsg
        local browserCount, eligibleCount, cacheAge, lastMs = 0, 0, -1, 0
        if Hop and Hop.GetStatus then
            local st = Hop.GetStatus()
            browserCount = st.BrowserCount or st.PoolCount or 0
            eligibleCount = st.EligibleCount or (Hop.GetEligibleCount and Hop.GetEligibleCount(Config)) or 0
            cacheAge = st.CacheAge or -1
            lastMs = st.LastMs or 0
            msg = msg or st.LastStatus or "Idle"
            kind = kind or st.LastStatusKind or "info"
        end
        statusLine.Text = tostring(msg or "Idle")
        if kind == "ok" then
            statusLine.TextColor3 = C_GREEN
        elseif kind == "warn" then
            statusLine.TextColor3 = C_AMBER
        elseif kind == "err" then
            statusLine.TextColor3 = C_RED
        else
            statusLine.TextColor3 = C_TEXT
        end
        local ageTxt = (cacheAge >= 0) and (tostring(cacheAge) .. "s") or "-"
        local msTxt = (lastMs > 0) and (tostring(lastMs) .. "ms") or "-"
        metaLine.Text = string.format("Pool: %d srv | Cocok: %d | Cache: %s | %s", browserCount, eligibleCount, ageTxt, msTxt)
        refreshInfoBar()
    end

    if Hop and Hop.SetStatusListener then
        Hop.SetStatusListener(function(msg, kind)
            if ScreenGui.Parent then
                updateTelemetry(msg, kind)
            end
        end)
    end

    local hopBtn, refreshBtn
    hopBtn, refreshBtn = createButtonRow(tabHopper, {
        text = "⏩ Hop Next Server",
        color = C_ACCENT,
        callback = function()
            if Hop and Hop.IsHopOnceRunning and Hop.IsHopOnceRunning() then
                if Hop.StopHopOnce then Hop.StopHopOnce() end
                return
            end
            hopBtn.Text = "⏹ Stop Hop"
            hopBtn.BackgroundColor3 = Color3.fromRGB(165, 42, 52)
            task.spawn(function()
                Hop.HopOnce(game.PlaceId, Config, Utils)
                if ScreenGui.Parent then
                    hopBtn.Text = "⏩ Hop Next Server"
                    hopBtn.BackgroundColor3 = C_ACCENT
                    updateTelemetry()
                end
            end)
        end,
    }, {
        text = "🔄 Refresh Pool",
        color = Color3.fromRGB(48, 86, 130),
        callback = function()
            if not (Hop and Hop.RefreshBrowserPool) then
                Utils.Notify("Hopper", "Update hop.lua ke v2.6.2 untuk Refresh Pool.", 3)
                return
            end
            refreshBtn.Text = "⏳ Fetching..."
            task.spawn(function()
                Hop.RefreshBrowserPool(game.PlaceId, Config, Utils, true)
                if ScreenGui.Parent then
                    refreshBtn.Text = "🔄 Refresh Pool"
                    updateTelemetry()
                end
            end)
        end,
    })

    createSectionHeader(tabHopper, "🎯 HOP FILTER & MODE")

    local _, setModeSeg = createSegmented(tabHopper, "Hop Mode", {
        { label = "Random", value = "Random", color = C_ACCENT },
        { label = "LowPop", value = "LowPop", color = Color3.fromRGB(46, 134, 193) },
        { label = "LowBounty", value = "LowBounty", color = Color3.fromRGB(142, 68, 173) },
    }, Config.HopMode or "Random", function(val)
        Config.HopMode = val
        saveConfig()
        updateTelemetry()
    end)

    local _, setRegionSeg = createSegmented(tabHopper, "Region Filter", {
        { label = "All", value = "All", color = C_ACCENT },
        { label = "SG", value = "SG", color = Color3.fromRGB(39, 174, 96) },
        { label = "Asia", value = "Asia", color = Color3.fromRGB(211, 135, 35) },
    }, Config.HopRegion or "All", function(val)
        Config.HopRegion = val
        saveConfig()
        updateTelemetry()
    end)

    local function capToVal(num)
        local n = tonumber(num) or 10
        if n <= 3 then return 3
        elseif n <= 6 then return 6
        elseif n <= 8 then return 8
        elseif n <= 10 then return 10
        else return 11 end
    end

    local _, setCapSeg = createSegmented(tabHopper, "Player Cap", {
        { label = "<=3", value = 3, color = Color3.fromRGB(39, 174, 96) },
        { label = "<=6", value = 6, color = Color3.fromRGB(46, 134, 193) },
        { label = "<=8", value = 8, color = Color3.fromRGB(142, 68, 173) },
        { label = "<=10", value = 10, color = Color3.fromRGB(211, 135, 35) },
        { label = "Any", value = 11, color = C_ACCENT },
    }, capToVal(Config.MaxServerPlayers), function(val)
        Config.MaxServerPlayers = val
        saveConfig()
        updateTelemetry()
    end)

    createSectionHeader(tabHopper, "⚙️ AUTOMATION & STORAGE")

    local _, setHopToggleUI
    _, setHopToggleUI = createToggle(tabHopper, "🚀 Auto Hop Between Servers", "Scan otomatis & pindah via __ServerBrowser", Config.AutoHop, function(val)
        Config.AutoHop = val
        FloatStatusDot.BackgroundColor3 = val and C_GREEN or C_GRAY
        saveConfig()
        if val then
            Hop.StartAutoHop(game.PlaceId, Config, Utils, function()
                local res = Detector.ScanAll(Config, Constants, Utils)
                if not ScreenGui.Parent then return res end
                UI.HandleScanResults(res, Config, Constants, Utils, Notifier)
                UI.RenderLiveResults(tabLive, res, Config, Constants, Utils)
                return res
            end, function()
                if ScreenGui.Parent then
                    setHopToggleUI(false)
                    FloatStatusDot.BackgroundColor3 = C_GRAY
                end
            end)
        else
            Hop.StopAutoHop()
        end
    end)

    local _, setStayToggleUI = createToggle(tabHopper, "🛑 Auto Stay on Rare Find", "Hentikan AutoHop saat target ditemukan", Config.AutoStayOnFind, function(val)
        Config.AutoStayOnFind = val
        saveConfig()
    end)

    local _, setAutoTpToggleUI = createToggle(tabHopper, "⚡ Auto Teleport to Spawned Fruit", nil, Config.AutoTeleport, function(val)
        Config.AutoTeleport = val
        saveConfig()
    end)

    local _, setAutoStoreToggleUI = createToggle(tabHopper, "🎒 Auto Store Picked Fruit", "CommF_ StoreFruit (max 2x retry)", Config.AutoStoreFruit ~= false, function(val)
        Config.AutoStoreFruit = val
        saveConfig()
    end)

    local _, setSkipFullToggleUI = createToggle(tabHopper, "🚫 Skip Full Fruit (Never Drop)", "Jangan pernah buang buah jika tas penuh", Config.SkipFullFruit ~= false, function(val)
        Config.SkipFullFruit = val
        saveConfig()
    end)

    local _, setFullActionSeg = createSegmented(tabHopper, "Full Storage Action", {
        { label = "Skip & Hop", value = "Hop", color = C_GREEN },
        { label = "Stop Hop", value = "Stop", color = C_RED },
    }, (Config.FullStorageAction == "Stop") and "Stop" or "Hop", function(val)
        Config.FullStorageAction = val
        saveConfig()
    end)

    createSectionHeader(tabHopper, "🛡️ ADVANCED & DISPLAY")

    local _, setPreferBrowserToggleUI = createToggle(tabHopper, "🔌 Prefer __ServerBrowser", "Sumber utama 0 HTTP & anti-773", Config.PreferServerBrowser ~= false, function(val)
        Config.PreferServerBrowser = val
        saveConfig()
    end)

    _, setLargeUIToggleUI = createToggle(tabHopper, "📐 Large UI Mode", "ON = 540x352 | OFF = Compact 448x298", Config.LargeUI ~= false, function(val)
        applyWindowSize(val, false, true)
    end)

    local _, setFallbackToggleUI = createToggle(tabHopper, "🎲 Client TP Fallback (Risk 773)", "Default OFF agar tidak memicu Error 773", Config.FallbackRandomTeleport == true, function(val)
        Config.FallbackRandomTeleport = val
        saveConfig()
    end)

    local _, setDirectRandomToggleUI = createToggle(tabHopper, "⚡ Direct Random Hop (Risk 773)", "Lewati __ServerBrowser (matchmaking)", Config.DirectRandomHop == true, function(val)
        Config.DirectRandomHop = val
        saveConfig()
    end)

    local _, setGamesApiToggleUI = createToggle(tabHopper, "🌐 Games V1 API Fallback (Risk 429)", "Default OFF agar bebas HTTP 429", Config.UseGamesApiFallback == true, function(val)
        Config.UseGamesApiFallback = val
        saveConfig()
    end)

    local _, setSortSeg = createSegmented(tabHopper, "Games API Sort (Fallback Only)", {
        { label = "Low-Pop (Asc)", value = "Asc", color = Color3.fromRGB(52, 115, 165) },
        { label = "High-Pop (Desc)", value = "Desc", color = Color3.fromRGB(130, 82, 165) },
    }, (Config.ServerSortOrder == "Desc") and "Desc" or "Asc", function(val)
        Config.ServerSortOrder = val
        saveConfig()
    end)

    createSectionHeader(tabHopper, "🧰 UTILITIES")

    createButtonRow(tabHopper, {
        text = "📋 Copy JobId",
        color = C_BTN_SEC,
        callback = function()
            if Utils.SetClipboard(Utils.GetJoinScript(game.PlaceId, game.JobId)) then
                Utils.Notify("Copied!", "Join script disalin ke clipboard.", 3)
            else
                Utils.Notify("Clipboard Error", "Executor tidak mendukung clipboard.", 3)
            end
        end,
    }, {
        text = "📱 Mobile Link",
        color = C_BTN_SEC,
        callback = function()
            if Utils.SetClipboard(Utils.GetMobileJoinLink(game.PlaceId, game.JobId)) then
                Utils.Notify("Copied!", "Mobile deep link disalin.", 3)
            else
                Utils.Notify("Clipboard Error", "Executor tidak mendukung clipboard.", 3)
            end
        end,
    })

    local resetConfigHandler = nil
    createButtonRow(tabHopper, {
        text = "🧹 Clear Hop Cache",
        color = Color3.fromRGB(55, 62, 82),
        callback = function()
            if Hop.ClearCache then
                Hop.ClearCache(Utils)
            end
            updateTelemetry("Cache & history dibersihkan", "ok")
            Utils.Notify("Cache Cleared", "Riwayat server dikosongkan.", 3)
        end,
    }, {
        text = "💾 Reset Config",
        color = Color3.fromRGB(98, 72, 46),
        callback = function()
            if resetConfigHandler then
                resetConfigHandler()
            end
        end,
    })

    local uiInstance
    createButton(tabHopper, "⛔ Unload Script", Color3.fromRGB(128, 38, 48), function()
        Utils.Notify("Delta Blox Fruits", "Menutup script dengan bersih...", 2)
        if type(onUnload) == "function" then
            pcall(onUnload)
        else
            pcall(Hop.Destroy)
            if uiInstance and uiInstance.Destroy then
                pcall(uiInstance.Destroy)
            end
        end
    end, 36)

    -- ==========================================
    -- TAB 2: FILTERS
    -- ==========================================
    createSectionHeader(tabFilters, "🍇 FRUIT RARITY FILTER")

    local currentMode = resolveFruitFilterMode(Config)
    applyFruitFilterMode(Config, currentMode)

    local _, setFruitSeg = createSegmented(tabFilters, "Filter Buah Aktif", {
        { label = "Rare (Leg+Myth)", value = "RareOnly", color = Color3.fromRGB(130, 75, 165) },
        { label = "Mythical Only", value = "MythicalOnly", color = Color3.fromRGB(205, 115, 35) },
        { label = "All Fruits", value = "All", color = Color3.fromRGB(46, 134, 193) },
    }, currentMode, function(val)
        currentMode = val
        applyFruitFilterMode(Config, val)
        saveConfig()
        Utils.Notify("Filter", "Fruit filter: " .. val, 2)
    end)

    createSectionHeader(tabFilters, "👑 BOSS & WORLD EVENTS")

    local _, setBossToggleUI = createToggle(tabFilters, "👑 Normal Island Bosses", nil, Config.DetectBosses, function(val)
        Config.DetectBosses = val
        saveConfig()
    end)

    local _, setRaidToggleUI = createToggle(tabFilters, "🔥 Raid & Special Bosses", nil, Config.DetectRaidBosses, function(val)
        Config.DetectRaidBosses = val
        saveConfig()
    end)

    local _, setEliteToggleUI = createToggle(tabFilters, "⚔️ Elite Pirates (Sea 3)", nil, Config.DetectEliteBosses, function(val)
        Config.DetectEliteBosses = val
        saveConfig()
    end)

    local _, setMirageToggleUI = createToggle(tabFilters, "🏝️ Mirage & Kitsune Island", nil, Config.DetectMirageIsland, function(val)
        Config.DetectMirageIsland = val
        saveConfig()
    end)

    local _, setMoonToggleUI = createToggle(tabFilters, "🌕 Full Moon (9709149431)", nil, Config.DetectFullMoon, function(val)
        Config.DetectFullMoon = val
        saveConfig()
    end)

    local _, setDealerToggleUI = createToggle(tabFilters, "🗡️ Sword Dealer (Sea 2)", nil, Config.DetectSwordDealer, function(val)
        Config.DetectSwordDealer = val
        saveConfig()
    end)

    createSectionHeader(tabFilters, "📡 ALERTS & REMOTE CHECK")

    local _, setRemoteToggleUI = createToggle(tabFilters, "📡 Read-Only Elite Progress", "Cek CommF_ sekali per server (Sea 3)", Config.UseRemoteCheck, function(val)
        Config.UseRemoteCheck = val
        saveConfig()
    end)

    local _, setSoundToggleUI = createToggle(tabFilters, "🔔 Sound Alert on Detection", nil, Config.SoundAlert, function(val)
        Config.SoundAlert = val
        saveConfig()
    end)

    local _, setNotifyToggleUI = createToggle(tabFilters, "💬 In-Game Notifications", "Tampilkan popup notifikasi Roblox", Config.NotifyInGame ~= false, function(val)
        Config.NotifyInGame = val
        saveConfig()
    end)

    createButton(tabFilters, "🔍 Inspect Remotes (Read-Only)", Color3.fromRGB(48, 60, 82), function()
        if not (Detector and Detector.InspectRemotes) then
            Utils.Notify("Remote Inspector", "Modul inspector tidak tersedia.", 3)
            return
        end
        local info, report = Detector.InspectRemotes(Utils)
        if report then
            print(report)
            local copied = Utils.SetClipboard and Utils.SetClipboard(report) or false
            local commTxt = (info and info.CommFFound) and "Found" or "Missing"
            local rCount = (info and info.RemotesCount) or 0
            local nCount = (info and info.NetCount) or 0
            Utils.Notify(
                "Remote Report (Read-Only)",
                string.format("CommF_: %s | Remotes: %d | Net: %d%s", commTxt, rCount, nCount, copied and " (Copied)" or " (Check Console)"),
                5
            )
        else
            Utils.Notify("Remote Inspector", tostring(info or "Failed"), 3)
        end
    end, 36)

    -- ==========================================
    -- TAB 3: WEBHOOK
    -- ==========================================
    createSectionHeader(tabWebhook, "🔗 DISCORD WEBHOOK")

    local webhookBoxContainer = Instance.new("Frame")
    webhookBoxContainer.LayoutOrder = nextOrder(tabWebhook)
    webhookBoxContainer.Size = UDim2.new(1, 0, 0, 46)
    webhookBoxContainer.BackgroundColor3 = C_CARD
    webhookBoxContainer.BorderSizePixel = 0
    webhookBoxContainer.ClipsDescendants = true
    webhookBoxContainer.Parent = tabWebhook
    Instance.new("UICorner", webhookBoxContainer).CornerRadius = UDim.new(0, 8)
    addStroke(webhookBoxContainer, C_STROKE, 1)

    local webhookBox = Instance.new("TextBox")
    webhookBox.Size = UDim2.new(1, -20, 1, -10)
    webhookBox.Position = UDim2.new(0, 10, 0, 5)
    webhookBox.BackgroundTransparency = 1
    webhookBox.Font = Enum.Font.Gotham
    webhookBox.PlaceholderText = "Paste Discord Webhook URL..."
    webhookBox.PlaceholderColor3 = C_TEXT_MUTED
    webhookBox.Text = Config.WebhookURL or ""
    webhookBox.TextColor3 = C_TEXT
    webhookBox.TextSize = 12
    webhookBox.TextXAlignment = Enum.TextXAlignment.Left
    webhookBox.ClearTextOnFocus = false
    webhookBox.Parent = webhookBoxContainer

    local _, setWebhookToggleUI
    _, setWebhookToggleUI = createToggle(tabWebhook, "📡 Enable Discord Notifications", "Kirim embed otomatis saat rare ditemukan", Config.WebhookEnabled, function(val)
        Config.WebhookEnabled = val
        saveConfig()
    end)

    trackConn(webhookBox.FocusLost:Connect(function()
        local cleaned = Utils.Trim and Utils.Trim(webhookBox.Text) or tostring(webhookBox.Text or "")
        webhookBox.Text = cleaned
        Config.WebhookURL = cleaned
        if Notifier.IsValidWebhookURL and Notifier.IsValidWebhookURL(cleaned, Utils) then
            Config.WebhookEnabled = true
            setWebhookToggleUI(true)
        end
        saveConfig()
    end))

    createButton(tabWebhook, "🧪 Send Test Webhook", Color3.fromRGB(46, 128, 92), function()
        local cleaned = Utils.Trim and Utils.Trim(webhookBox.Text) or tostring(webhookBox.Text or "")
        webhookBox.Text = cleaned
        Config.WebhookURL = cleaned
        saveConfig()
        if cleaned == "" or (Notifier.IsValidWebhookURL and not Notifier.IsValidWebhookURL(cleaned, Utils)) then
            Utils.Notify("Error", "Masukkan URL Discord Webhook yang valid dulu!", 4)
            return
        end
        Utils.Notify("Sending...", "Mengirim test embed ke Discord...", 3)
        task.spawn(function()
            local ok, err = Notifier.TestWebhook(cleaned, Utils)
            if not ScreenGui.Parent then return end
            if ok then
                Utils.Notify("Success! 🎉", "Test webhook terkirim!", 5)
            else
                Utils.Notify("Failed", tostring(err), 5)
            end
        end)
    end, 38)

    local helpCard = Instance.new("Frame")
    helpCard.LayoutOrder = nextOrder(tabWebhook)
    helpCard.Size = UDim2.new(1, 0, 0, 0)
    helpCard.AutomaticSize = Enum.AutomaticSize.Y
    helpCard.BackgroundColor3 = C_CARD_DARK
    helpCard.BorderSizePixel = 0
    helpCard.Parent = tabWebhook
    Instance.new("UICorner", helpCard).CornerRadius = UDim.new(0, 8)
    addStroke(helpCard, C_STROKE, 1)

    local helpPad = Instance.new("UIPadding")
    helpPad.PaddingTop = UDim.new(0, 10)
    helpPad.PaddingBottom = UDim.new(0, 10)
    helpPad.PaddingLeft = UDim.new(0, 10)
    helpPad.PaddingRight = UDim.new(0, 10)
    helpPad.Parent = helpCard

    local helpLabel = Instance.new("TextLabel")
    helpLabel.Size = UDim2.new(1, 0, 0, 0)
    helpLabel.AutomaticSize = Enum.AutomaticSize.Y
    helpLabel.BackgroundTransparency = 1
    helpLabel.Font = Enum.Font.Gotham
    helpLabel.Text = "💡 Setup Discord Webhook:\n1. Edit Channel -> Integrations -> Webhooks -> New Webhook.\n2. Salin URL, tempel di kotak atas, lalu tap Send Test Webhook."
    helpLabel.TextColor3 = C_TEXT_MUTED
    helpLabel.TextSize = 11
    helpLabel.TextWrapped = true
    helpLabel.TextXAlignment = Enum.TextXAlignment.Left
    helpLabel.TextYAlignment = Enum.TextYAlignment.Top
    helpLabel.Parent = helpCard

    resetConfigHandler = function()
        if Utils and Utils.ResetConfig then
            Utils.ResetConfig(Config)
        end
        if not Config.AutoHop then
            Hop.StopAutoHop()
        end
        FloatStatusDot.BackgroundColor3 = Config.AutoHop and C_GREEN or C_GRAY
        setHopToggleUI(Config.AutoHop)
        setStayToggleUI(Config.AutoStayOnFind)
        setAutoTpToggleUI(Config.AutoTeleport)
        setAutoStoreToggleUI(Config.AutoStoreFruit ~= false)
        setSkipFullToggleUI(Config.SkipFullFruit ~= false)
        setFullActionSeg((Config.FullStorageAction == "Stop") and "Stop" or "Hop")
        setPreferBrowserToggleUI(Config.PreferServerBrowser ~= false)
        setFallbackToggleUI(Config.FallbackRandomTeleport == true)
        setDirectRandomToggleUI(Config.DirectRandomHop == true)
        setGamesApiToggleUI(Config.UseGamesApiFallback == true)
        setSortSeg((Config.ServerSortOrder == "Desc") and "Desc" or "Asc")
        setModeSeg(Config.HopMode or "Random")
        setRegionSeg(Config.HopRegion or "All")
        setCapSeg(capToVal(Config.MaxServerPlayers))
        setBossToggleUI(Config.DetectBosses)
        setRaidToggleUI(Config.DetectRaidBosses)
        setEliteToggleUI(Config.DetectEliteBosses)
        setMirageToggleUI(Config.DetectMirageIsland)
        setMoonToggleUI(Config.DetectFullMoon)
        setDealerToggleUI(Config.DetectSwordDealer)
        setRemoteToggleUI(Config.UseRemoteCheck)
        setSoundToggleUI(Config.SoundAlert)
        setNotifyToggleUI(Config.NotifyInGame ~= false)
        setWebhookToggleUI(Config.WebhookEnabled)
        webhookBox.Text = Config.WebhookURL or ""
        currentMode = resolveFruitFilterMode(Config)
        applyFruitFilterMode(Config, currentMode)
        setFruitSeg(currentMode)
        applyWindowSize(Config.LargeUI ~= false, false, false)
        updateTelemetry("Config di-reset ke default v2.6.2", "ok")
        Utils.Notify("Config Reset", "Pengaturan default dikembalikan.", 3)
    end

    -- ==========================================
    -- TAB 4: LIVE SCAN
    -- ==========================================
    local isScanning = false
    local scanNowBtn
    scanNowBtn = createButton(tabLive, "🔄 Scan Current Server Now", C_ACCENT, function()
        if isScanning then return end
        isScanning = true
        scanNowBtn.Text = "⏳ Scanning..."
        Utils.Notify("Scanning...", "Memindai server saat ini...", 2)
        Notifier.ResetCooldowns()

        task.spawn(function()
            local ok, res = pcall(function()
                return Detector.ScanAll(Config, Constants, Utils)
            end)
            isScanning = false
            if not ScreenGui.Parent then return end
            scanNowBtn.Text = "🔄 Scan Current Server Now"
            if ok and res then
                UI.HandleScanResults(res, Config, Constants, Utils, Notifier)
                UI.RenderLiveResults(tabLive, res, Config, Constants, Utils)
            else
                warn("[DeltaBlox UI] Scan failed: " .. tostring(res))
                Utils.Notify("Scan Error", tostring(res), 4)
            end
        end)
    end, 38)

    local resultsContainer = Instance.new("Frame")
    resultsContainer.Name = "ResultsContainer"
    resultsContainer.LayoutOrder = nextOrder(tabLive)
    resultsContainer.Size = UDim2.new(1, 0, 0, 0)
    resultsContainer.AutomaticSize = Enum.AutomaticSize.Y
    resultsContainer.BackgroundTransparency = 1
    resultsContainer.Parent = tabLive

    local resLayout = Instance.new("UIListLayout")
    resLayout.SortOrder = Enum.SortOrder.LayoutOrder
    resLayout.Padding = UDim.new(0, 6)
    resLayout.Parent = resultsContainer

    updateTelemetry()
    switchTab("Hopper")

    local dragControllers = { floatDrag, mainDrag }

    uiInstance = {
        ScreenGui = ScreenGui,
        MainFrame = MainFrame,
        ResultsContainer = resultsContainer,
        TabLive = tabLive,
        SetHopToggleUI = function(v)
            setHopToggleUI(v)
            FloatStatusDot.BackgroundColor3 = v and C_GREEN or C_GRAY
        end,
        SetWebhookToggleUI = setWebhookToggleUI,
        ParentContainer = parent,
        DragControllers = dragControllers,
    }

    function uiInstance.Destroy()
        if Hop and Hop.SetStatusListener then
            pcall(Hop.SetStatusListener, nil)
        end
        clearResultConnections()
        for _, conn in ipairs(connections) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(connections)
        for _, controller in ipairs(dragControllers) do
            pcall(function() controller.Destroy() end)
        end
        table.clear(dragControllers)
        if ScreenGui then
            pcall(function() ScreenGui:Destroy() end)
        end
    end

    return uiInstance
end

function UI.RenderLiveResults(tabLive, scanResult, Config, Constants, Utils)
    if not tabLive or not tabLive.Parent or not scanResult then return end
    local container = tabLive:FindFirstChild("ResultsContainer")
    if not container then return end

    clearResultConnections()
    for _, child in ipairs(container:GetChildren()) do
        if child:IsA("Frame") then child:Destroy() end
    end

    local C_CARD = Color3.fromRGB(26, 29, 40)
    local C_STROKE = Color3.fromRGB(43, 47, 64)
    local C_TEXT = Color3.fromRGB(242, 244, 248)
    local C_TEXT_MUTED = Color3.fromRGB(150, 157, 174)
    local C_ACCENT = Color3.fromRGB(255, 51, 85)
    local itemCount = 0

    local function addTeleportCard(titleText, descText, btnText, btnColor, targetInstance, fallbackPos, yOffset, notifyMsg, checkAlive)
        local canTP = (targetInstance ~= nil) or (typeof(fallbackPos) == "Vector3")
        itemCount = itemCount + 1
        local itemFrame = Instance.new("Frame")
        itemFrame.Size = UDim2.new(1, 0, 0, 58)
        itemFrame.BackgroundColor3 = C_CARD
        itemFrame.BorderSizePixel = 0
        itemFrame.LayoutOrder = itemCount
        itemFrame.ClipsDescendants = true
        itemFrame.Parent = container
        Instance.new("UICorner", itemFrame).CornerRadius = UDim.new(0, 8)
        addStroke(itemFrame, C_STROKE, 1)

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, canTP and -118 or -20, 0, 22)
        title.Position = UDim2.new(0, 10, 0, 7)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.Text = titleText
        title.TextColor3 = C_TEXT
        title.TextSize = 12
        title.TextTruncate = Enum.TextTruncate.AtEnd
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = itemFrame

        local desc = Instance.new("TextLabel")
        desc.Size = UDim2.new(1, canTP and -118 or -20, 0, 18)
        desc.Position = UDim2.new(0, 10, 0, 31)
        desc.BackgroundTransparency = 1
        desc.Font = Enum.Font.Gotham
        desc.Text = descText
        desc.TextColor3 = C_TEXT_MUTED
        desc.TextSize = 11
        desc.TextTruncate = Enum.TextTruncate.AtEnd
        desc.TextXAlignment = Enum.TextXAlignment.Left
        desc.Parent = itemFrame

        if canTP then
            local tpBtn = Instance.new("TextButton")
            tpBtn.Size = UDim2.new(0, 100, 0, 36)
            tpBtn.Position = UDim2.new(1, -108, 0.5, -18)
            tpBtn.BackgroundColor3 = btnColor
            tpBtn.BorderSizePixel = 0
            tpBtn.Font = Enum.Font.GothamBold
            tpBtn.Text = btnText
            tpBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
            tpBtn.TextSize = 11
            tpBtn.TextTruncate = Enum.TextTruncate.AtEnd
            tpBtn.Parent = itemFrame
            Instance.new("UICorner", tpBtn).CornerRadius = UDim.new(0, 7)

            resultConnections[#resultConnections + 1] = tpBtn.MouseButton1Click:Connect(function()
                local livePos, reason = resolveLiveTargetPosition(targetInstance, fallbackPos, Utils, checkAlive)
                if not livePos then
                    if reason == "dead" then
                        Utils.Notify("Target Gone", "Boss sudah dikalahkan.", 3)
                    elseif reason == "gone" then
                        Utils.Notify("Target Gone", "Target sudah despawn atau diambil.", 3)
                    else
                        Utils.Notify("Teleport Error", "Posisi target tidak tersedia.", 3)
                    end
                    return
                end
                pcall(function()
                    local char = Players.LocalPlayer.Character
                    local hrp = char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart)
                    if hrp then
                        hrp.CFrame = CFrame.new(livePos + Vector3.new(0, yOffset or 3, 0))
                        Utils.Notify("Teleport", notifyMsg, 3)
                    end
                end)
            end)
        end
    end

    local function addInfoCard(text, bgColor, textColor)
        itemCount = itemCount + 1
        local itemFrame = Instance.new("Frame")
        itemFrame.Size = UDim2.new(1, 0, 0, 44)
        itemFrame.BackgroundColor3 = bgColor
        itemFrame.BorderSizePixel = 0
        itemFrame.LayoutOrder = itemCount
        itemFrame.Parent = container
        Instance.new("UICorner", itemFrame).CornerRadius = UDim.new(0, 8)
        addStroke(itemFrame, C_STROKE, 1)

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -20, 1, 0)
        title.Position = UDim2.new(0, 10, 0, 0)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.Text = text
        title.TextColor3 = textColor
        title.TextSize = 11
        title.TextWrapped = true
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = itemFrame
    end

    for _, fruit in ipairs(scanResult.Fruits or {}) do
        local priceText = (Utils and Utils.FormatNumber and fruit.Price)
            and (" • $" .. Utils.FormatNumber(fruit.Price)) or ""
        addTeleportCard(
            "🍇 " .. fruit.Name,
            fruit.RarityName .. priceText .. " | " .. tostring(fruit.Distance or 0) .. "m",
            "TP Fruit ⚡", C_ACCENT, fruit.Instance, fruit.Position, 3, "Teleported to " .. fruit.Name .. "!", false
        )
    end

    for _, boss in ipairs(scanResult.Bosses or {}) do
        addTeleportCard(
            "👑 " .. boss.Name,
            "Type: " .. boss.Type .. " | HP: " .. tostring(boss.HealthPercent) .. "% | " .. tostring(boss.Distance or 0) .. "m",
            "TP Boss ⚔️", Color3.fromRGB(155, 89, 182), boss.Instance, boss.Position, 10, "Teleported to " .. boss.Name .. "!", true
        )
    end

    if scanResult.Mirage and scanResult.Mirage.Found then
        local name = scanResult.Mirage.Name or "Mirage Island"
        local distTxt = (scanResult.Mirage.Distance and scanResult.Mirage.Distance > 0)
            and (" | " .. tostring(scanResult.Mirage.Distance) .. "m") or ""
        if scanResult.Mirage.Position or scanResult.Mirage.Instance then
            local tpColor = (scanResult.Mirage.Type == "Kitsune")
                and Color3.fromRGB(41, 128, 185)
                or Color3.fromRGB(0, 168, 168)
            addTeleportCard(
                "🏝️ " .. name,
                "Event island active" .. distTxt,
                "TP Island 🏝️", tpColor, scanResult.Mirage.Instance, scanResult.Mirage.Position, 35, "Teleported to " .. name .. "!", false
            )
        else
            addInfoCard("🏝️ " .. name .. " aktif di server ini!", Color3.fromRGB(20, 45, 50), Color3.fromRGB(0, 255, 240))
        end
    end

    if scanResult.FullMoon and scanResult.FullMoon.IsFullMoon then
        addInfoCard("🌕 " .. (scanResult.FullMoon.Description or "Full Moon Active!"), Color3.fromRGB(50, 45, 20), Color3.fromRGB(255, 215, 0))
    end

    if scanResult.SwordDealer and scanResult.SwordDealer.Found then
        local distTxt = (scanResult.SwordDealer.Distance and scanResult.SwordDealer.Distance > 0)
            and (" | " .. tostring(scanResult.SwordDealer.Distance) .. "m") or ""
        addTeleportCard(
            "🗡️ Legendary Sword Dealer",
            "Sea 2 • Saishi / Oroshi / Shizu" .. distTxt,
            "TP Dealer ⚔️", Color3.fromRGB(26, 188, 156), scanResult.SwordDealer.Instance, scanResult.SwordDealer.Location, 5, "Teleported to Legendary Sword Dealer!", false
        )
    end

    if scanResult.EliteProgress then
        addInfoCard("📌 Elite Hunter Progress: " .. tostring(scanResult.EliteProgress), Color3.fromRGB(32, 30, 48), C_TEXT)
    end

    if itemCount == 0 then
        addInfoCard("Tidak ada target cocok di server ini.", C_CARD, C_TEXT_MUTED)
    end
end

local skippedFruitJobId = nil
local skippedFruitKeys = {}

local function normalizeFruitKey(rawName)
    local s = string.lower(tostring(rawName or ""))
    s = s:gsub("%s*fruit$", "")
    s = s:gsub("%s+", "")
    local dashPos = string.find(s, "-", 1, true)
    if dashPos then
        s = string.sub(s, 1, dashPos - 1)
    end
    return s
end

local function isFruitToolObj(inst)
    if not inst or not inst:IsA("Tool") then return false end
    local orig = inst:GetAttribute("OriginalName")
    if type(orig) == "string" and orig ~= "" then return true end
    return string.find(string.lower(tostring(inst.Name or "")), "fruit", 1, true) ~= nil
end

local function snapshotFruitTools()
    local map = {}
    local lp = Players.LocalPlayer
    if not lp then return map end
    for _, container in ipairs({ lp:FindFirstChildOfClass("Backpack"), lp.Character }) do
        if container then
            for _, child in ipairs(container:GetChildren()) do
                if isFruitToolObj(child) then map[child] = true end
            end
        end
    end
    return map
end

local function findNewFruitTool(beforeMap)
    local lp = Players.LocalPlayer
    if not lp then return nil end
    for _, container in ipairs({ lp:FindFirstChildOfClass("Backpack"), lp.Character }) do
        if container then
            for _, child in ipairs(container:GetChildren()) do
                if isFruitToolObj(child) and not beforeMap[child] then return child end
            end
        end
    end
    return nil
end

local function isFruitToolHeld(tool)
    local lp = Players.LocalPlayer
    if not (lp and tool and tool.Parent) then return false end
    return tool.Parent == lp.Character or tool.Parent == lp:FindFirstChildOfClass("Backpack")
end

local function tryStorePickedFruit(tool, Config)
    if not (tool and tool:IsA("Tool")) then return "missing", nil end
    local origName = tool:GetAttribute("OriginalName")
    if type(origName) ~= "string" or origName == "" then
        local base = tostring(tool.Name or ""):gsub("%s*Fruit$", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if base == "" then return "missing", tool.Name end
        origName = base .. "-" .. base
    end

    local rs = game:GetService("ReplicatedStorage")
    local remotes = rs:FindFirstChild("Remotes")
    local commF = remotes and remotes:FindFirstChild("CommF_")
    if not commF then return "full", origName end

    local retries = math.max(1, math.floor(tonumber(Config.MaxStoreRetries) or 2))
    local retryDelay = math.max(0.05, tonumber(Config.StoreRetryDelay) or 0.3)

    for _ = 1, retries do
        if not isFruitToolHeld(tool) then
            return "stored", origName
        end
        local ok, res = pcall(function()
            return commF:InvokeServer("StoreFruit", origName, tool)
        end)
        task.wait(retryDelay)
        local char = Players.LocalPlayer and Players.LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if (ok and res == true) or (hum and hum.Health > 0 and not isFruitToolHeld(tool)) then
            return "stored", origName
        end
    end
    return "full", origName
end

function UI.HandleScanResults(scanResult, Config, Constants, Utils, Notifier)
    if not scanResult then return end

    local jobId = tostring(game.JobId or "")
    if skippedFruitJobId ~= jobId then
        skippedFruitJobId = jobId
        table.clear(skippedFruitKeys)
    end

    local fruits = scanResult.Fruits or {}
    local skipFull = (Config.SkipFullFruit ~= false)
    local allHandled = (#fruits > 0)
    local storedCount = 0
    local skippedCount = 0

    for _, fruit in ipairs(fruits) do
        local fKey = normalizeFruitKey(fruit.OriginalName or fruit.Name or (fruit.Instance and fruit.Instance.Name))
        local alreadySkipped = (fKey ~= "" and skippedFruitKeys[fKey] == true)

        if alreadySkipped then
            skippedCount = skippedCount + 1
        else
            Notifier.NotifyFruit(fruit, Config, Constants, Utils)
            local handledThisFruit = false

            if Config.AutoTeleport then
                local livePos = resolveLiveTargetPosition(fruit.Instance, fruit.Position, Utils, false)
                if livePos then
                    local beforeTools = snapshotFruitTools()
                    local ok = pcall(function()
                        local char = Players.LocalPlayer.Character
                        local hrp = char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart)
                        if hrp then
                            hrp.CFrame = CFrame.new(livePos + Vector3.new(0, 3, 0))
                        end
                    end)
                    if ok and Config.AutoStoreFruit ~= false then
                        local picked = nil
                        for _ = 1, 6 do
                            task.wait(0.1)
                            picked = findNewFruitTool(beforeTools)
                            if picked then break end
                        end
                        if picked then
                            local status, storedName = tryStorePickedFruit(picked, Config)
                            if status == "stored" then
                                storedCount = storedCount + 1
                                handledThisFruit = true
                                if Utils and Utils.Notify then
                                    Utils.Notify("Fruit Stored", "Stored: " .. tostring(storedName), 4)
                                end
                            elseif status == "full" then
                                if Config.FullStorageAction == "Stop" then
                                    scanResult.StopReason = "full_storage"
                                    scanResult.HasTarget = true
                                    return
                                elseif skipFull then
                                    if fKey ~= "" then skippedFruitKeys[fKey] = true end
                                    skippedCount = skippedCount + 1
                                    handledThisFruit = true
                                    if Utils and Utils.Notify then
                                        Utils.Notify("Storage Full - Skip", "Skipped " .. tostring(storedName) .. " (tidak di-drop), lanjut hop.", 4)
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if not handledThisFruit then
                allHandled = false
            end
        end
    end

    local hasOtherTargets = (#(scanResult.Bosses or {}) > 0)
        or (scanResult.Mirage and scanResult.Mirage.Found == true)
        or (scanResult.FullMoon and scanResult.FullMoon.IsFullMoon == true)
        or (scanResult.SwordDealer and scanResult.SwordDealer.Found == true)

    if Config.AutoTeleport and #fruits > 0 and not hasOtherTargets and allHandled and (storedCount > 0 or (skipFull and skippedCount > 0)) then
        scanResult.HasTarget = false
        if storedCount == 0 and skippedCount > 0 then
            scanResult.AllFruitsSkipped = true
        else
            scanResult.AllFruitsHandled = true
        end
    end

    for _, boss in ipairs(scanResult.Bosses or {}) do
        Notifier.NotifyBoss(boss, Config, Constants, Utils)
    end

    if scanResult.Mirage and scanResult.Mirage.Found then
        Notifier.NotifyMirage(scanResult.Mirage, Config, Constants, Utils)
    end

    if scanResult.FullMoon and scanResult.FullMoon.IsFullMoon then
        Notifier.NotifyFullMoon(scanResult.FullMoon, Config, Constants, Utils)
    end

    if scanResult.SwordDealer and scanResult.SwordDealer.Found then
        Notifier.NotifySwordDealer(scanResult.SwordDealer, Config, Constants, Utils)
    end
end

return UI
end)()

-----------------------------------------------------------------------
-- SECTION 8: STARTUP & INITIALIZATION (AUTO-BUNDLED v2.6.2)
-----------------------------------------------------------------------
if Utils.SnapshotConfig and Utils.SetDefaultConfig then
    Utils.SetDefaultConfig(Utils.SnapshotConfig(Config))
end
if Utils.LoadConfig then
    Utils.LoadConfig(Config)
end
if Utils.CleanupRootDuplicates then
    local cleanup = Utils.CleanupRootDuplicates()
    if cleanup and (#cleanup.Migrated > 0 or #cleanup.DeletedDuplicates > 0) then
        Utils.Notify(
            "Storage Cleaned",
            string.format("Folder %s/: %d moved, %d root dup(s) deleted.",
                tostring(cleanup.Folder or "DeltaBloxFruits"), #cleanup.Migrated, #cleanup.DeletedDuplicates),
            4
        )
    end
end

Session.Hop = Hop
local uiInstance = UI.Create(Config, Constants, Utils, Detector, Hop, Notifier, function()
    Session.Destroy()
end)

if uiInstance then
    Session.UI = uiInstance
    Session.ScreenGui = uiInstance.ScreenGui

    if Config.AutoHop then
        Hop.StartAutoHop(game.PlaceId, Config, Utils, function()
            local res = Detector.ScanAll(Config, Constants, Utils)
            if not Session.Alive then return res end
            UI.HandleScanResults(res, Config, Constants, Utils, Notifier)
            if uiInstance.TabLive and uiInstance.TabLive.Parent then
                UI.RenderLiveResults(uiInstance.TabLive, res, Config, Constants, Utils)
            end
            return res
        end, function()
            if Session.Alive and uiInstance.SetHopToggleUI then
                uiInstance.SetHopToggleUI(false)
            end
        end)
    else
        Session.Spawn(function()
            task.wait(2)
            if not Session.Alive then return end
            local res = Detector.ScanAll(Config, Constants, Utils)
            if not Session.Alive then return end
            UI.HandleScanResults(res, Config, Constants, Utils, Notifier)
            if uiInstance.TabLive and uiInstance.TabLive.Parent then
                UI.RenderLiveResults(uiInstance.TabLive, res, Config, Constants, Utils)
            end
        end)
    end

    if WAS_RESTART then
        Utils.Notify("Restarted ✅", "Previous instance removed, v2.6.2 running.", 4)
    else
        Utils.Notify("Delta Blox Fruits", "Standalone bundle loaded (v2.6.2)!", 3)
    end
    print("[DeltaBlox] Standalone bundle v2.6.2 ready. Storage: " .. tostring(Utils.GetDataFolder and Utils.GetDataFolder() or "DeltaBloxFruits"))
else
    warn("[DeltaBlox] UI failed to initialize.")
end
