--[[
    Blox Fruits Server Finder - User Configuration (v2.4 Patched)
    Edit directly or toggle in real-time via the UI.
    Settings are persisted inside executor workspace folder:
      DeltaBloxFruits/DeltaBlox_Config.json
    Any duplicate root DeltaBlox_Config.json / DeltaBlox_HopCache.json is migrated
    (if needed) and removed automatically so the copy inside DeltaBloxFruits/ is main.
]]

local Config = {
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
    -- Disabled by default to avoid extra remote calls / network load.
    -- When enabled, ONLY executes read-only ("EliteHunter", "Progress") in Sea 3,
    -- once per server JobId (including negative caching on nil/error/timeout), with timeout.
    -- Never calls unverified/mutating remotes (e.g., sword dealer buy/check args).
    UseRemoteCheck = false,
    RemoteTimeoutSeconds = 3,   -- Prevent hanging InvokeServer from freezing scan/AutoHop (1..10s)

    -- Server Hopper Settings (v2.4 Error 773 Fix)
    AutoHop = false,
    HopDelay = 8,               -- Seconds to wait before hopping (supports fractional/0)
    MaxServerPlayers = 10,      -- Leaves buffer slots on 12-player servers (capped at maxPlayers - 1)
    MinServerPlayers = 4,       -- Skips low/closing servers more likely to throw Error 773
    ServerSortOrder = "Desc",   -- "Desc" (active public servers first) or "Asc" (low-pop first)
    ExcludeFullGames = true,    -- Sends excludeFullGames=true to Roblox Games v1 API
    HopMaxPages = 7,            -- Games v1 pagination cap (~700 servers at limit=100)
    ServerPoolTTLSeconds = 30,  -- Shorter TTL keeps server list fresh to reduce stale 773 errors
    HopCacheTTLSeconds = 1800,  -- Expire visited JobId cache entries after 30 minutes
    RestrictedTTLSeconds = 600, -- Blacklist JobIds returning Error 773 / Unauthorized for 10 min

    -- Alert / Behavior Settings
    AutoStayOnFind = true,
    AutoTeleport = false,
    SoundAlert = true,
    NotifyInGame = true,
    AlertCooldownSeconds = 120, -- Anti-spam cooldown per target inside the same server JobId

    -- Internal Cache (never persisted to DeltaBlox_Config.json)
    VisitedJobIds = {},
}

return Config
