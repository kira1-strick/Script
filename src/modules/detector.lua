--[[
    Blox Fruits Detector Module (v2.6.4 Optimized)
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

local BOSS_TIER_WEIGHT = { Raid = 1, Elite = 2, Special = 3, Boss = 4 }
local normCache = {}
local normCacheCount = 0
local bossStripCache = {}
local bossStripCacheCount = 0

local function normalizeKey(str)
    if not str then return "" end
    local key = tostring(str)
    local cached = normCache[key]
    if cached ~= nil then return cached end
    local s = key:lower()
    s = s:gsub("fruit", "")
    s = s:gsub("[%s%-_%.,%(%)]+", "")
    if normCacheCount >= 256 then
        normCache = {}
        normCacheCount = 0
    end
    normCache[key] = s
    normCacheCount = normCacheCount + 1
    return s
end

local function stripBossSuffix(str)
    if not str then return "" end
    local key = tostring(str)
    local cached = bossStripCache[key]
    if cached ~= nil then return cached end
    local s = key:gsub("%s*%[.-%]%s*$", "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if bossStripCacheCount >= 256 then
        bossStripCache = {}
        bossStripCacheCount = 0
    end
    bossStripCache[key] = s
    bossStripCacheCount = bossStripCacheCount + 1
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
function Detector.ScanFruits(Config, Constants, wsChildren)
    local foundFruits = {}
    local myPos = getPlayerPos()
    local seen = {}

    pcall(function()
        local children = wsChildren or Workspace:GetChildren()
        for _, obj in ipairs(children) do
            if not seen[obj] then
                local isToolObj = obj:IsA("Tool")
                if isToolObj or obj:IsA("Model") then
                    local isCharacter = (Players:GetPlayerFromCharacter(obj) ~= nil)
                        or (obj:FindFirstChildOfClass("Humanoid") ~= nil)

                    if not isCharacter then
                        local rawName = obj.Name
                        local lowerRaw = rawName:lower()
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

                    local handleObj = nil
                    if not fruitData and not hasFruitWord then
                        handleObj = obj:FindFirstChild("Handle")
                    end

                    -- Inspect direct Tool/Model/BasePart children (Name + OriginalName/FruitName attributes)
                    if not fruitData and (hasFruitWord or handleObj) then
                        for _, child in ipairs(obj:GetChildren()) do
                            if child:IsA("Tool") or child:IsA("Model") or child:IsA("BasePart") then
                                local cLower = child.Name:lower()
                                local cAllowSub = (cLower:find("fruit", 1, true) ~= nil)
                                    or (hasFruitWord and child:IsA("Tool"))
                                fruitBase, fruitData = findFruitData(child.Name, Constants, cAllowSub)
                                if not fruitData then
                                    local cAttr = child:GetAttribute("OriginalName") or child:GetAttribute("FruitName")
                                    if type(cAttr) == "string" and #cAttr >= 3 then
                                        local cAttrHasFruit = cAttr:lower():find("fruit", 1, true) ~= nil
                                        fruitBase, fruitData = findFruitData(cAttr, Constants, cAttrHasFruit or cAllowSub)
                                    end
                                end
                                if fruitData then break end
                            end
                        end
                    end

                    if fruitData then
                        seen[obj] = true
                        local handle = handleObj or obj:FindFirstChild("Handle") or obj:FindFirstChildWhichIsA("BasePart")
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
function Detector.ScanBosses(Config, Constants, Utils, wsChildren)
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

        local children = wsChildren or Workspace:GetChildren()
        for _, model in ipairs(children) do
            if model:IsA("Model") and not seen[model] then
                local eliteInfo, bossInfo = lookupBoss(model.Name)
                if eliteInfo or bossInfo then
                    inspectEnemy(model)
                end
            end
        end
    end)

    table.sort(foundBosses, function(a, b)
        local wa = BOSS_TIER_WEIGHT[a.Type] or 5
        local wb = BOSS_TIER_WEIGHT[b.Type] or 5
        if wa ~= wb then return wa < wb end
        return (a.Distance or 0) < (b.Distance or 0)
    end)

    return foundBosses
end

-- 3. Scan for Mirage Island & Kitsune Island
function Detector.ScanMirageIsland(wsChildren)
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

        local children = wsChildren or Workspace:GetChildren()
        for _, child in ipairs(children) do
            if checkObject(child) then return end
        end
    end)

    return result
end

local function isNightClockTime(clockTime)
    local t = tonumber(clockTime) or 12
    return (t >= 17.5 or t <= 6.5)
end

-- 4. Scan for Full Moon (verified MoonTextureId 9709149431 + strict BoolValue + night guard)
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

    if result.IsFullMoon and not isNightClockTime(result.ClockTime) then
        result.IsFullMoon = false
        result.MoonPercent = 0
        result.Description = string.format("Not Night (ClockTime %.1f)", tonumber(result.ClockTime) or 0)
    end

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
        "=== DeltaBlox Read-Only Remote Report (v2.6.4) ===",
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
    local wsChildren = nil
    pcall(function() wsChildren = Workspace:GetChildren() end)
    local scanData = {
        Fruits = Detector.ScanFruits(Config, Constants, wsChildren),
        Bosses = Detector.ScanBosses(Config, Constants, Utils, wsChildren),
        Mirage = Config.DetectMirageIsland and Detector.ScanMirageIsland(wsChildren) or { Found = false },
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
