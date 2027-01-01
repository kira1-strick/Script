--[[
    Blox Fruits Server Hopper Module (v2.6.4 Optimized + AutoTeam + Anti-773)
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
local lastBrowserMissAt = 0
local BROWSER_MISS_COOLDOWN = 15
local browserList = {}       -- { { id = "...", c = 4, b = 123456, r = "Singapore" }, ... }

local function applyJitter(baseSec, minRatio, maxRatio, minAdd, maxAdd)
    local base = math.max(0, tonumber(baseSec) or 0)
    if base < 0.5 then
        local a = minAdd or 0.05
        local b = maxAdd or 0.25
        return base + a + math.random() * (b - a)
    end
    local lo = minRatio or 0.90
    local hi = maxRatio or 1.15
    return math.max(0.05, base * (lo + math.random() * (hi - lo)))
end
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
        lastBrowserMissAt = 0
        return remote
    end
    if remote then
        local ok, isFn = pcall(function() return type(remote.InvokeServer) == "function" end)
        if ok and isFn then
            browserRef = remote
            lastBrowserMissAt = 0
            return remote
        end
    end
    local now = os.clock()
    if lastBrowserMissAt > 0 and (now - lastBrowserMissAt) < BROWSER_MISS_COOLDOWN then
        return nil
    end
    for _, inst in ipairs(ReplicatedStorage:GetDescendants()) do
        if inst:IsA("RemoteFunction") and string.find(string.lower(inst.Name), "serverbrowser", 1, true) then
            browserRef = inst
            lastBrowserMissAt = 0
            return inst
        end
    end
    lastBrowserMissAt = now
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
            smartWait(applyJitter(2.0, 0.95, 1.15))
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
                        smartWait(applyJitter(2.5, 0.92, 1.15))
                    end
                else
                    break
                end
            elseif attempts < maxAttempts then
                smartWait(applyJitter(2.5, 0.92, 1.15))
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
                if Config.AutoTeam == "Marines" or Config.AutoTeam == "Pirates" then
                    if Utils and Utils.EnsureTeamSelected and Utils.NeedsTeamSelection and Utils.NeedsTeamSelection() then
                        setStatus("Auto pick team: " .. tostring(Config.AutoTeam) .. "...", "info")
                        local okTeam, teamReason = Utils.EnsureTeamSelected(Config, 14, function()
                            return not isHoppingActive
                        end)
                        if not isHoppingActive then break end
                        if okTeam and type(teamReason) == "string" and teamReason:sub(1, 9) == "selected:" then
                            setStatus("Tim dipilih: " .. tostring(Config.AutoTeam), "ok")
                            notify(Utils, "auto_team", "Auto Team ✅", "Tim dipilih: " .. tostring(Config.AutoTeam), 3)
                        elseif not okTeam and teamReason ~= "disabled" and teamReason ~= "cancelled" then
                            setStatus("Auto team timeout (" .. tostring(teamReason) .. ")", "warn")
                        end
                    end
                end
                local settle = tonumber(Config.FastScanDelay)
                if settle == nil then settle = 0.8 end
                if settle > 0 then
                    waitInterruptible(applyJitter(settle, 0.90, 1.18, 0.05, 0.20))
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
                hopWait = applyJitter(fastDelay, 0.95, 1.25, 0.05, 0.25)
            else
                hopWait = applyJitter(tonumber(Config.HopDelay) or 12, 0.90, 1.15)
            end
            waitInterruptible(hopWait)
            if not isHoppingActive then break end

            local coolLeft = nextHopAllowedAt - os.clock()
            if not canUseRandomFallback(Config) then
                coolLeft = math.max(coolLeft, rateLimitUntil - os.clock())
            end
            if coolLeft > 0 then
                waitInterruptible(coolLeft + 0.05 + math.random() * 0.20)
                if not isHoppingActive then break end
            end

            if isTeleportLocked() then
                waitInterruptible(applyJitter(1.0, 0.95, 1.20))
            else
                local ok = Hop.HopOnce(lastPlaceId, Config, Utils)
                if not ok then
                    local waitSec = math.max(2, nextHopAllowedAt - os.clock())
                    if not canUseRandomFallback(Config) then
                        waitSec = math.max(waitSec, rateLimitUntil - os.clock())
                    end
                    waitInterruptible(applyJitter(waitSec, 0.95, 1.12))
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
    browserRef = nil
    lastBrowserMissAt = 0
    statusListener = nil
    if teleportFailConn then
        pcall(function() teleportFailConn:Disconnect() end)
        teleportFailConn = nil
    end
end

return Hop