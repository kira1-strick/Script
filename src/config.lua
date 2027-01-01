--[[
    Blox Fruits Server Finder - User Configuration (v2.6.4 Optimized + Auto Pick Team)
    Edit directly or toggle in real-time via the UI.
    Settings are persisted inside executor workspace folder:
      DeltaBloxFruits/DeltaBlox_Config.json
    Any duplicate root DeltaBlox_Config.json / DeltaBlox_HopCache.json is migrated
    (if needed) and removed automatically so the copy inside DeltaBloxFruits/ is main.
]]

local Config = {
    -- Internal Config Schema Version (backward-compatible with v2.6.3; upgrades from < 29)
    ConfigVersion = 29,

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

    -- Alert / Behavior / Full AFK / UI Settings
    AutoTeam = "Off",               -- "Off" | "Marines" | "Pirates" (Full AFK auto pick team)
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