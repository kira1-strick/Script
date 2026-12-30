--[[
    Blox Fruits Server Hopper Module (v2.6 Hybrid Fast-Hop Patch)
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
      blacklist persisted across hops, isTeleporting lock (12s), single-owner AutoHop loop.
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
local TELEPORT_LOCK_SECONDS = 12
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
    if not Config then return true end
    return (Config.FallbackRandomTeleport ~= false) or (Config.DirectRandomHop == true)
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
        local payload = {
            version = 2,
            visited = visitedServers,
            restricted = restrictedJobIds,
            pool = buildPersistedPoolSnapshot(),
            poolMeta = serverPoolMeta,
            poolSavedAt = serverPoolSavedEpoch,
            rateLimitUntilEpoch = rateLimitUntilEpoch,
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

function Hop.GetStatus()
    local restrictedCount = 0
    for _ in pairs(restrictedJobIds) do restrictedCount = restrictedCount + 1 end
    local visitedCount = 0
    for _ in pairs(visitedServers) do visitedCount = visitedCount + 1 end
    return {
        IsHopping = isHoppingActive,
        IsTeleporting = isTeleportLocked(),
        PoolCount = #serverPool,
        RestrictedCount = restrictedCount,
        VisitedCount = visitedCount,
        RateLimitLeft = math.max(0, math.ceil(rateLimitUntil - os.clock())),
        HistoryPath = getHistoryPath(lastUtils, false),
    }
end

function Hop.ClearCache(Utils)
    table.clear(visitedServers)
    table.clear(restrictedJobIds)
    clearPool(true)
    rateLimitUntil = 0
    rateLimitUntilEpoch = 0
    nextHopAllowedAt = 0
    consecutive429 = 0
    browserDisabledUntil = 0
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
    local remote = ReplicatedStorage:FindFirstChild("__ServerBrowser")
    if remote and remote:IsA("RemoteFunction") then
        return remote
    end
    if remote then
        local ok, isFn = pcall(function() return type(remote.InvokeServer) == "function" end)
        if ok and isFn then return remote end
    end
    return nil
end

local function fetchFromServerBrowser(placeId, Config, Utils, currentMeta)
    if os.clock() < browserDisabledUntil then
        return nil, "Browser cooldown"
    end

    local browser = getServerBrowserRemote()
    if not browser then
        local cd = (Config and tonumber(Config.BrowserCooldownSeconds)) or 180
        browserDisabledUntil = os.clock() + cd
        return nil, "__ServerBrowser unavailable"
    end

    local reqMax = (Config and tonumber(Config.MaxServerPlayers)) or 11
    local reqMin = (Config and tonumber(Config.MinServerPlayers)) or 2
    local maxPages = math.max(1, math.min(20, math.floor((Config and tonumber(Config.BrowserMaxPagesPerFetch)) or 6)))
    local totalPages = math.max(10, math.min(200, math.floor((Config and tonumber(Config.BrowserTotalPages)) or 100)))

    local preferred = {}
    local fallback = {}
    local seen = {}
    local anyTable = false

    for _ = 1, maxPages do
        local page = browserPageCursor
        browserPageCursor = (page % totalPages) + 1

        local ok, result = pcall(function()
            return browser:InvokeServer(page)
        end)

        if ok and type(result) == "table" then
            anyTable = true
            for srvId, info in pairs(result) do
                if type(srvId) == "string" and srvId ~= "" and srvId ~= game.JobId
                    and not visitedServers[srvId]
                    and not restrictedJobIds[srvId]
                    and not seen[srvId] then
                    local playing = 0
                    local maxCap = 12
                    if type(info) == "table" then
                        playing = tonumber(info.Count or info.playing or info.Players) or 0
                        maxCap = tonumber(info.MaxPlayers or info.maxPlayers) or 12
                    end
                    local allowedMax = math.min(reqMax, maxCap - 1)
                    if playing >= 1 and playing < maxCap then
                        seen[srvId] = true
                        local entry = {
                            id = srvId,
                            playing = playing,
                            maxPlayers = maxCap,
                            tier = (playing >= reqMin and playing <= allowedMax) and 1 or 2,
                            source = "browser",
                        }
                        if entry.tier == 1 then
                            preferred[#preferred + 1] = entry
                        else
                            fallback[#fallback + 1] = entry
                        end
                    end
                end
            end
        elseif not ok then
            break
        end

        if (#preferred + #fallback) >= 20 then
            break
        end
    end

    if not anyTable then
        local cd = (Config and tonumber(Config.BrowserCooldownSeconds)) or 180
        browserDisabledUntil = os.clock() + cd
        return nil, "__ServerBrowser error"
    end

    if #preferred > 0 or #fallback > 0 then
        shuffleList(fallback)
        shuffleList(preferred)
        table.clear(serverPool)
        for _, e in ipairs(fallback) do serverPool[#serverPool + 1] = e end
        for _, e in ipairs(preferred) do serverPool[#serverPool + 1] = e end
        serverPoolUpdatedAt = os.clock()
        serverPoolSavedEpoch = os.time()
        serverPoolMeta = currentMeta
        local chosen = table.remove(serverPool)
        saveHistory(Utils)
        return chosen.id, chosen
    end

    return nil, "No browser server matched"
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

    -- 1. Hybrid Primary: Blox Fruits internal __ServerBrowser (0 HTTP requests)
    if Config and Config.UseHybridHop ~= false and Config.PreferServerBrowser ~= false then
        local browserId, browserSrv = fetchFromServerBrowser(lastPlaceId, Config, Utils, currentMeta)
        if browserId then
            return browserId, browserSrv
        end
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
            local okBrowser = pcall(function()
                browser:InvokeServer("teleport", targetJobId)
            end)
            if okBrowser then
                return true
            end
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

    ensureHistoryLoaded(lastUtils, lastConfig)
    ensureFailListener()
    if isTeleportLocked() then
        return false, "Teleport already in progress"
    end

    local waitLeft = nextHopAllowedAt - os.clock()
    if waitLeft > 0 then
        notify(lastUtils, "tp_wait", "Delta Hopper", string.format("Cooling down (%ds) before next hop...", math.ceil(waitLeft)), 3)
        return false, string.format("Cooldown %ds", math.ceil(waitLeft))
    end

    if lastConfig.DirectRandomHop == true then
        return Hop.TeleportToRandomServer(lastPlaceId, lastUtils, "direct")
    end

    local targetId, srvOrErr = Hop.FindNextServer(lastPlaceId, lastConfig, lastUtils)
    if targetId then
        local source = (type(srvOrErr) == "table") and srvOrErr.source or "api"
        return Hop.TeleportToJobId(lastPlaceId, targetId, lastUtils, source)
    end
    local errMsg = srvOrErr

    if lastConfig.FallbackRandomTeleport ~= false then
        return Hop.TeleportToRandomServer(lastPlaceId, lastUtils, errMsg)
    end

    notify(lastUtils, "hop_err", "Delta Hopper", tostring(errMsg or "No available server found."), 4)
    return false, errMsg or "No server found"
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
                if settle == nil then settle = 1.0 end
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
                if fastDelay == nil then fastDelay = 0.15 end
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
                        task.wait(0.25)
                    end
                end
            end
        end
    end)
end

function Hop.StopAutoHop()
    isHoppingActive = false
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
    isTeleporting = false
    lastAttemptedJobId = nil
    if teleportFailConn then
        pcall(function() teleportFailConn:Disconnect() end)
        teleportFailConn = nil
    end
end

return Hop
