--[[
    Blox Fruits Server Finder - User Configuration (v2.6 Hybrid Fast-Hop Patch)
    Edit directly or toggle in real-time via the UI.
    Settings are persisted inside executor workspace folder:
      DeltaBloxFruits/DeltaBlox_Config.json
    Any duplicate root DeltaBlox_Config.json / DeltaBlox_HopCache.json is migrated
    (if needed) and removed automatically so the copy inside DeltaBloxFruits/ is main.
]]

local Config = {
    -- Internal Config Schema Version (triggers one-time v2.6 hybrid/fast-hop upgrade from < 26)
    ConfigVersion = 26,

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

    -- Server Hopper Settings (v2.5 Anti-429 + Random Matchmaking Fallback)
    AutoHop = false,
    HopDelay = 12,               -- Seconds to wait before hopping (supports fractional/0)
    MaxServerPlayers = 11,       -- Capped at maxPlayers - 1 so full servers are still excluded
    MinServerPlayers = 2,        -- Avoids empty page spam while skipping 0-player servers
    ServerSortOrder = "Asc",     -- "Asc" (open servers on page 1) or "Desc" (high-pop first)
    ExcludeFullGames = true,     -- Sends excludeFullGames=true to Roblox Games v1 API
    HopMaxPages = 2,             -- Max API pages per refresh (prevents HTTP 429 burst)
    ServerPoolTTLSeconds = 180,  -- Reuse cached servers across hops for 3 min (1 API call -> up to 60 hops)
    HopCacheTTLSeconds = 1800,   -- Expire visited JobId cache entries after 30 minutes
    RestrictedTTLSeconds = 600,  -- Blacklist JobIds returning Error 773 / Unauthorized for 10 min
    FallbackRandomTeleport = true, -- If API returns HTTP 429/error, hop via TeleportService:Teleport()
    DirectRandomHop = false,     -- true = always skip games.roblox.com API and use Roblox matchmaking

    -- Hybrid Hopper & Fast Empty-Server Hop (v2.6)
    UseHybridHop = true,         -- true = try __ServerBrowser first, then Games v1 API, then random matchmaking
    PreferServerBrowser = true,  -- Primary source: ReplicatedStorage.__ServerBrowser (0 HTTP requests)
    BrowserMaxPagesPerFetch = 6, -- Pages to inspect per refresh from __ServerBrowser
    BrowserTotalPages = 100,     -- Rolling page range for __ServerBrowser (1..100)
    BrowserCooldownSeconds = 180,-- Disable __ServerBrowser temporarily if missing/erroring
    FastScanDelay = 1.0,         -- Short settle delay after join before first scan
    EmptyServerHopDelay = 0.15,  -- Fast hop delay when server has no target / all fruits skipped

    -- Auto-Store & Full Storage Handling (v2.6)
    AutoStoreFruit = true,       -- Try CommF_ StoreFruit after AutoTeleport picks up a fruit tool
    MaxStoreRetries = 2,         -- Max StoreFruit retry attempts before treating storage as full
    StoreRetryDelay = 0.3,       -- Seconds between StoreFruit attempts
    SkipFullFruit = true,        -- Skip full fruits (never drop) and continue/hop immediately
    FullStorageAction = "Hop",   -- "Hop" (skip & continue hopping) or "Stop" (halt AutoHop)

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
