--[[
    Blox Fruits Server Hopper Module (v2.3 Patched)
    - Bug 1 fix: sortOrder=Asc + excludeFullGames=true, 7-page cap, shuffled candidate pool
    - Bug 4 fix: in-memory serverPool cache (45s TTL), Retry-After header + escalating 429 backoff
    - Saves Config.AutoHop = false to DeltaBlox_Config.json when AutoStayOnFind triggers
    - Note: queue_on_teleport intentionally omitted (handled via Delta Auto Execute)
]]

local TeleportService = game:GetService("TeleportService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local Hop = {}
local isHoppingActive = false
local currentHopThread = nil
local retryThread = nil
local retryScheduled = false
local visitedServers = {}
local historyLoaded = false
local historyFileName = "DeltaBlox_HopCache.json"
local MAX_CACHE_ENTRIES = 500

local serverPool = {}
local serverPoolUpdatedAt = 0
local serverPoolMeta = ""
local savedCursor = nil
local savedCursorAt = 0
local CURSOR_TTL_SECONDS = 120

local rateLimitUntil = 0
local consecutive429 = 0

local lastPlaceId = nil
local lastConfig = nil
local lastUtils = nil
local teleportFailConn = nil

local function getCacheTTL(Config)
    local ttl = Config and tonumber(Config.HopCacheTTLSeconds)
    if ttl and ttl > 0 then
        return ttl
    end
    return 1800
end

local function getPoolTTL(Config)
    local ttl = Config and tonumber(Config.ServerPoolTTLSeconds)
    if ttl and ttl >= 10 then
        return ttl
    end
    return 45
end

local function clearPool(resetCursor)
    table.clear(serverPool)
    serverPoolUpdatedAt = 0
    serverPoolMeta = ""
    if resetCursor then
        savedCursor = nil
        savedCursorAt = 0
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

local function loadHistory(Utils, Config)
    local now = os.time()
    local ttl = getCacheTTL(Config)
    if type(readfile) == "function" and type(isfile) == "function" then
        local okExists, exists = pcall(isfile, historyFileName)
        if okExists and exists then
            pcall(function()
                local content = readfile(historyFileName)
                local data = Utils.JsonDecode(content)
                if type(data) == "table" then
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
        pcall(function()
            writefile(historyFileName, Utils.JsonEncode(visitedServers))
        end)
    end
end

local function cancelRetry()
    retryScheduled = false
    if retryThread then
        pcall(task.cancel, retryThread)
        retryThread = nil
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
                return math.max(5, math.min(30, math.ceil(sec)))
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

local function buildPoolMeta(placeId, Config)
    local sortOrder = (Config and Config.ServerSortOrder == "Desc") and "Desc" or "Asc"
    local excludeFull = (not Config or Config.ExcludeFullGames ~= false) and "true" or "false"
    local reqMax = tonumber(Config and Config.MaxServerPlayers) or 9
    local reqMin = tonumber(Config and Config.MinServerPlayers) or 2
    return table.concat({ tostring(placeId), sortOrder, tostring(reqMin), tostring(reqMax), excludeFull }, "|")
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

    while #serverPool > 0 do
        local entry = table.remove(serverPool)
        if entry and entry.id and entry.id ~= game.JobId and not visitedServers[entry.id] then
            return entry.id, entry
        end
    end
    return nil
end

function Hop.GetPoolCount()
    return #serverPool
end

function Hop.ClearCache(Utils)
    table.clear(visitedServers)
    clearPool(true)
    rateLimitUntil = 0
    consecutive429 = 0
    if game.JobId and game.JobId ~= "" then
        visitedServers[game.JobId] = os.time()
    end
    historyLoaded = true
    if type(delfile) == "function" and type(isfile) == "function" then
        local okExists, exists = pcall(isfile, historyFileName)
        if okExists and exists then
            pcall(delfile, historyFileName)
            return true
        end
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

function Hop.FindNextServer(placeId, Config, Utils)
    ensureHistoryLoaded(Utils, Config)
    pruneVisited(getCacheTTL(Config))

    local currentMeta = buildPoolMeta(placeId, Config)
    local pooledId, pooledSrv = popFromPool(Config, currentMeta)
    if pooledId then
        return pooledId, pooledSrv
    end

    local cooldownLeft = rateLimitUntil - os.clock()
    if cooldownLeft > 0 then
        return nil, string.format("Rate limited (cooldown %ds)", math.ceil(cooldownLeft))
    end

    local reqMax = tonumber(Config.MaxServerPlayers) or 9
    local reqMin = tonumber(Config.MinServerPlayers) or 2
    local maxAttempts = math.max(1, math.min(7, math.floor(tonumber(Config.HopMaxPages) or 7)))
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

        local serverData, errMsg, status, retryAfter = fetchServerList(placeId, Config, Utils, cursor)
        if not serverData then
            if status == 429 then
                consecutive429 = consecutive429 + 1
                local waitSec = retryAfter
                if not waitSec then
                    if consecutive429 == 1 then
                        waitSec = 6
                    elseif consecutive429 == 2 then
                        waitSec = 12
                    else
                        waitSec = 20
                    end
                end
                rateLimitUntil = os.clock() + waitSec
                return nil, string.format("Rate limited (HTTP 429) - wait %ds", math.ceil(waitSec))
            end

            non429Errors = non429Errors + 1
            if non429Errors >= 2 then
                return nil, errMsg or "Network error fetching server list"
            end
            smartWait(1.5)
        else
            consecutive429 = 0
            rateLimitUntil = 0
            non429Errors = 0

            local nextCursor = serverData.nextPageCursor
            if nextCursor and nextCursor ~= "" then
                savedCursor = nextCursor
                savedCursorAt = os.clock()
            else
                savedCursor = nil
                savedCursorAt = 0
            end

            local candidates = {}
            local seen = {}
            for _, srv in ipairs(serverData.data) do
                local srvId = srv.id
                local playing = tonumber(srv.playing) or 0
                local maxCap = tonumber(srv.maxPlayers) or 12
                local allowedMax = math.min(reqMax, maxCap - 1)

                if srvId and srvId ~= "" and srvId ~= game.JobId and not visitedServers[srvId] and not seen[srvId] then
                    if playing >= reqMin and playing <= allowedMax and playing < maxCap then
                        seen[srvId] = true
                        candidates[#candidates + 1] = {
                            id = srvId,
                            playing = playing,
                            maxPlayers = maxCap,
                        }
                    end
                end
            end

            if #candidates > 0 then
                shuffleList(candidates)
                serverPool = candidates
                serverPoolUpdatedAt = os.clock()
                serverPoolMeta = currentMeta
                local chosen = table.remove(serverPool)
                return chosen.id, chosen
            end

            if not nextCursor or nextCursor == "" then
                if #serverData.data > 0 and not wrappedAround then
                    wrappedAround = true
                    table.clear(visitedServers)
                    clearPool(true)
                    if game.JobId and game.JobId ~= "" then
                        visitedServers[game.JobId] = os.time()
                    end
                    saveHistory(Utils)
                    smartWait(1.2)
                else
                    break
                end
            else
                smartWait(1.2)
            end
        end
    end

    return nil, "No available server found"
end

function Hop.TeleportToJobId(placeId, targetJobId, Utils)
    local player = Players.LocalPlayer
    if not player then return false, "Missing LocalPlayer" end

    cancelRetry()
    visitedServers[targetJobId] = os.time()
    pruneVisited(getCacheTTL(lastConfig))
    saveHistory(Utils)

    Utils.Notify("Delta Hopper", "Switching to server: " .. string.sub(tostring(targetJobId), 1, 8) .. "...", 4)

    local success, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(placeId, targetJobId, player)
    end)

    if not success then
        warn("[DeltaHopper] Teleport failed: " .. tostring(err))
        return false, err
    end
    return true
end

function Hop.HopOnce(placeId, Config, Utils)
    lastPlaceId = placeId or game.PlaceId
    lastConfig = Config or lastConfig
    lastUtils = Utils or lastUtils

    if not lastConfig or not lastUtils then
        return false, "Missing Config or Utils"
    end

    local targetId, errMsg = Hop.FindNextServer(lastPlaceId, lastConfig, lastUtils)
    if targetId then
        return Hop.TeleportToJobId(lastPlaceId, targetId, lastUtils)
    end

    lastUtils.Notify("Delta Hopper", tostring(errMsg or "No available server found."), 4)
    return false, errMsg or "No server found"
end

local function ensureFailListener()
    if teleportFailConn then return end
    teleportFailConn = TeleportService.TeleportInitFailed:Connect(function(failedPlayer, _, errorMessage)
        if failedPlayer and failedPlayer ~= Players.LocalPlayer then return end
        warn("[DeltaHopper] Teleport Init Failed: " .. tostring(errorMessage))
        if isHoppingActive and not retryScheduled and lastConfig and lastUtils then
            retryScheduled = true
            retryThread = task.delay(2, function()
                retryScheduled = false
                retryThread = nil
                if isHoppingActive and lastConfig and lastUtils then
                    Hop.HopOnce(lastPlaceId or game.PlaceId, lastConfig, lastUtils)
                end
            end)
        end
    end)
end

function Hop.StartAutoHop(placeId, Config, Utils, scanCallback, onStopCallback)
    if isHoppingActive then return end
    isHoppingActive = true
    lastPlaceId = placeId or game.PlaceId
    lastConfig = Config
    lastUtils = Utils
    loadHistory(Utils, Config)
    ensureFailListener()

    currentHopThread = task.spawn(function()
        while isHoppingActive do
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

            if scanResult and scanResult.HasTarget and Config.AutoStayOnFind then
                isHoppingActive = false
                Config.AutoHop = false
                if Utils and Utils.SaveConfig then
                    Utils.SaveConfig(Config)
                end
                cancelRetry()
                if onStopCallback then
                    pcall(onStopCallback, "found")
                end
                Utils.PlayAlertSound()
                Utils.Notify("Rare Find! 🎯", "Target found. Auto Hop stopped to hold this server.", 8)
                break
            end

            waitInterruptible(tonumber(Config.HopDelay) or 8)
            if not isHoppingActive then break end

            local ok = Hop.HopOnce(lastPlaceId, Config, Utils)
            if not ok then
                local cooldownLeft = rateLimitUntil - os.clock()
                waitInterruptible(cooldownLeft > 0 and math.max(3, cooldownLeft) or 3)
            else
                waitInterruptible(15)
            end
        end
    end)
end

function Hop.StopAutoHop()
    isHoppingActive = false
    cancelRetry()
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
    if teleportFailConn then
        pcall(function() teleportFailConn:Disconnect() end)
        teleportFailConn = nil
    end
end

return Hop
