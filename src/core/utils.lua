--[[
    Blox Fruits Utils - Mobile / Delta Optimized (v2.3 Patched)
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

-- Delta Mobile Compatible HTTP Request Wrapper
function Utils.HttpRequest(options)
    local requestFn = (syn and syn.request)
        or (http and http.request)
        or http_request
        or request
        or (fluxus and fluxus.request)

    if not requestFn then
        warn("[DeltaUtils] No compatible HTTP request function found in executor!")
        return nil, "No HTTP function"
    end

    local success, response = pcall(function()
        return requestFn(options)
    end)

    if not success then
        warn("[DeltaUtils] HTTP Request failed: " .. tostring(response))
        return nil, response
    end

    return response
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
function Utils.GetCommF()
    local ok, comm = pcall(function()
        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        return remotes and remotes:FindFirstChild("CommF_")
    end)
    if ok and comm and comm:IsA("RemoteFunction") then
        return comm
    end
    return nil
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
-- CONFIG PERSISTENCE (DeltaBlox_Config.json)
-- ==========================================
local CONFIG_FILE_NAME = "DeltaBlox_Config.json"
local DEFAULT_CONFIG_SNAPSHOT = nil
local CONFIG_KEYS = {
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
    "AutoHop",
    "HopDelay",
    "MaxServerPlayers",
    "MinServerPlayers",
    "ServerSortOrder",
    "ExcludeFullGames",
    "HopMaxPages",
    "ServerPoolTTLSeconds",
    "HopCacheTTLSeconds",
    "AutoStayOnFind",
    "AutoTeleport",
    "SoundAlert",
    "NotifyInGame",
    "AlertCooldownSeconds",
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

    if Config.ServerSortOrder ~= "Asc" and Config.ServerSortOrder ~= "Desc" then
        Config.ServerSortOrder = "Asc"
    end

    if not isFiniteNumber(Config.HopDelay) or Config.HopDelay < 0 then
        Config.HopDelay = 8
    end

    if not isFiniteNumber(Config.MinServerPlayers) or Config.MinServerPlayers < 1 then
        Config.MinServerPlayers = 2
    else
        Config.MinServerPlayers = math.floor(Config.MinServerPlayers)
    end

    if not isFiniteNumber(Config.MaxServerPlayers) or Config.MaxServerPlayers < Config.MinServerPlayers then
        Config.MaxServerPlayers = math.max(9, Config.MinServerPlayers)
    else
        Config.MaxServerPlayers = math.floor(Config.MaxServerPlayers)
    end

    if not isFiniteNumber(Config.HopMaxPages) then
        Config.HopMaxPages = 7
    else
        Config.HopMaxPages = math.max(1, math.min(7, math.floor(Config.HopMaxPages)))
    end

    if not isFiniteNumber(Config.ServerPoolTTLSeconds) then
        Config.ServerPoolTTLSeconds = 45
    else
        Config.ServerPoolTTLSeconds = math.max(10, math.min(180, math.floor(Config.ServerPoolTTLSeconds)))
    end

    if not isFiniteNumber(Config.HopCacheTTLSeconds) or Config.HopCacheTTLSeconds < 60 then
        Config.HopCacheTTLSeconds = 1800
    end

    if not isFiniteNumber(Config.AlertCooldownSeconds) or Config.AlertCooldownSeconds < 0 then
        Config.AlertCooldownSeconds = 120
    end

    return Config
end

function Utils.LoadConfig(Config, fileName)
    if type(Config) ~= "table" then return false end
    local targetFile = fileName or CONFIG_FILE_NAME
    if type(readfile) ~= "function" or type(isfile) ~= "function" then
        Utils.SanitizeConfig(Config)
        return false
    end

    local loaded = false
    local okCheck, exists = pcall(isfile, targetFile)
    if okCheck and exists then
        pcall(function()
            local content = readfile(targetFile)
            local data = Utils.JsonDecode(content)
            if type(data) == "table" then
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

    Utils.SanitizeConfig(Config)
    return loaded
end

function Utils.SaveConfig(Config, fileName)
    if type(Config) ~= "table" or type(writefile) ~= "function" then
        return false
    end
    local targetFile = fileName or CONFIG_FILE_NAME
    Utils.SanitizeConfig(Config)
    local payload = Utils.SnapshotConfig(Config)
    local ok = pcall(function()
        writefile(targetFile, Utils.JsonEncode(payload))
    end)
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

    local targetFile = fileName or CONFIG_FILE_NAME
    if type(delfile) == "function" and type(isfile) == "function" then
        local okCheck, exists = pcall(isfile, targetFile)
        if okCheck and exists then
            pcall(delfile, targetFile)
        end
    else
        Utils.SaveConfig(Config, targetFile)
    end
    return true
end

return Utils
