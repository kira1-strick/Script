--[[
    Blox Fruits Utils - Mobile / Delta Optimized (v2.6.4 Optimized)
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

-- ==========================================
-- AUTO PICK TEAM (MARINES / PIRATES - FULL AFK)
-- ==========================================
local teamSelectBusy = false

function Utils.GetSelectedTeam()
    local lp = Players.LocalPlayer
    if not lp then return nil end
    local ok, name = pcall(function()
        return lp.Team and lp.Team.Name or nil
    end)
    if ok and (name == "Marines" or name == "Pirates") then
        return name
    end
    return nil
end

local function isGuiChainVisible(guiObj)
    local curr = guiObj
    while curr do
        local okScreen, isScreen = pcall(function() return curr:IsA("ScreenGui") end)
        if okScreen and isScreen then
            local okEn, en = pcall(function() return curr.Enabled end)
            return okEn and en ~= false
        end
        local okGui, isGui = pcall(function() return curr:IsA("GuiObject") end)
        if okGui and isGui then
            local okVis, vis = pcall(function() return curr.Visible end)
            if not okVis or vis == false then
                return false
            end
        end
        local okP, parent = pcall(function() return curr.Parent end)
        if not okP then break end
        curr = parent
    end
    return false
end

local function findChooseTeamGui()
    local lp = Players.LocalPlayer
    if not lp then return nil end
    local ok, gui = pcall(function()
        local pg = lp:FindFirstChild("PlayerGui")
        local main = pg and pg:FindFirstChild("Main")
        local choose = main and main:FindFirstChild("ChooseTeam")
        if choose and choose:IsA("GuiObject") then
            return choose
        end
        return nil
    end)
    return (ok and gui) or nil
end

function Utils.NeedsTeamSelection()
    local team = Utils.GetSelectedTeam()
    local choose = findChooseTeamGui()
    local chooseVisible = (choose ~= nil) and isGuiChainVisible(choose)
    if not team then return true end
    if chooseVisible then return true end
    return false
end

local function tryClickChooseTeamButton(targetTeam)
    local choose = findChooseTeamGui()
    if not choose or not isGuiChainVisible(choose) then
        return false
    end
    local clicked = false
    pcall(function()
        local container = choose:FindFirstChild("Container")
        local teamFrame = container and container:FindFirstChild(targetTeam)
        if not teamFrame then return end
        local inner = teamFrame:FindFirstChild("Frame")
        local btn = (inner and inner:FindFirstChild("TextButton"))
            or teamFrame:FindFirstChildWhichIsA("TextButton", true)
        if not btn then return end
        if type(firesignal) == "function" then
            pcall(firesignal, btn.Activated)
            pcall(firesignal, btn.MouseButton1Click)
            clicked = true
        elseif type(getconnections) == "function" then
            for _, sigName in ipairs({ "Activated", "MouseButton1Click" }) do
                local okConns, conns = pcall(getconnections, btn[sigName])
                if okConns and type(conns) == "table" then
                    for _, conn in ipairs(conns) do
                        if type(conn.Fire) == "function" then
                            pcall(conn.Fire, conn)
                            clicked = true
                        elseif type(conn.Function) == "function" then
                            pcall(conn.Function)
                            clicked = true
                        end
                    end
                end
            end
        end
    end)
    return clicked
end

local function invokeSetTeamWithTimeout(commF, targetTeam, timeoutSec)
    local done = false
    local callOk = false
    task.spawn(function()
        local ok = pcall(function()
            commF:InvokeServer("SetTeam", targetTeam)
        end)
        callOk = ok
        done = true
    end)
    local deadline = os.clock() + math.max(1, timeoutSec or 3)
    while (not done) and os.clock() < deadline do
        task.wait(0.1)
    end
    return done, callOk
end

function Utils.EnsureTeamSelected(Config, maxWaitSeconds, isCancelled)
    local targetTeam = Config and Config.AutoTeam or "Off"
    if targetTeam ~= "Marines" and targetTeam ~= "Pirates" then
        return false, "disabled"
    end
    if not Utils.NeedsTeamSelection() then
        return true, "already_selected"
    end
    local timeout = math.max(3, math.min(30, tonumber(maxWaitSeconds) or 14))
    if teamSelectBusy then
        local waitEnd = os.clock() + timeout
        while teamSelectBusy and os.clock() < waitEnd do
            if type(isCancelled) == "function" and isCancelled() then
                return false, "cancelled"
            end
            task.wait(0.2)
        end
        if not Utils.NeedsTeamSelection() then
            return true, "already_selected"
        end
        return false, "busy"
    end

    teamSelectBusy = true
    local okRun, resBool, resReason = pcall(function()
        local deadline = os.clock() + timeout

        while os.clock() < deadline do
            local okLoaded, loaded = pcall(function() return game:IsLoaded() end)
            if okLoaded and loaded then break end
            if type(isCancelled) == "function" and isCancelled() then
                return false, "cancelled"
            end
            task.wait(0.2)
        end

        local attempts = 0
        while os.clock() < deadline do
            if type(isCancelled) == "function" and isCancelled() then
                return false, "cancelled"
            end
            local liveTarget = Config and Config.AutoTeam or "Off"
            if liveTarget ~= "Marines" and liveTarget ~= "Pirates" then
                return false, "disabled"
            end
            targetTeam = liveTarget

            if not Utils.NeedsTeamSelection() then
                break
            end

            attempts = attempts + 1
            local comm = Utils.GetCommF()
            if comm then
                local rem = math.max(1.5, math.min(3.5, deadline - os.clock()))
                invokeSetTeamWithTimeout(comm, targetTeam, rem)
            end

            -- Poll briefly so we exit immediately when SetTeam succeeds
            local pollEnd = os.clock() + 0.6
            while os.clock() < pollEnd and Utils.NeedsTeamSelection() do
                if type(isCancelled) == "function" and isCancelled() then
                    return false, "cancelled"
                end
                task.wait(0.15)
            end

            if not Utils.NeedsTeamSelection() then
                break
            end

            -- Fallback: click ChooseTeam UI button if still visible
            if tryClickChooseTeamButton(targetTeam) then
                local btnPollEnd = os.clock() + 0.6
                while os.clock() < btnPollEnd and Utils.NeedsTeamSelection() do
                    if type(isCancelled) == "function" and isCancelled() then
                        return false, "cancelled"
                    end
                    task.wait(0.15)
                end
            end

            if not Utils.NeedsTeamSelection() then
                break
            end
            if attempts >= 8 then
                break
            end
            task.wait(0.25)
        end

        if Utils.NeedsTeamSelection() then
            return false, "timeout"
        end

        -- Wait briefly for Character + HumanoidRootPart so AutoTeleport works right away
        local charDeadline = os.clock() + 4.5
        local lp = Players.LocalPlayer
        while lp and os.clock() < charDeadline do
            if type(isCancelled) == "function" and isCancelled() then
                break
            end
            local char = lp.Character
            local hrp = char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart)
            if hrp then break end
            task.wait(0.2)
        end

        return true, "selected:" .. targetTeam
    end)
    teamSelectBusy = false

    if not okRun then
        return false, tostring(resBool)
    end
    return resBool, resReason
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
local CONFIG_SCHEMA_VERSION = 29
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
    "AutoTeam",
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

    if Config.AutoTeam ~= "Off" and Config.AutoTeam ~= "Marines" and Config.AutoTeam ~= "Pirates" then
        Config.AutoTeam = "Off"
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
    if loaded and loadedVersion < 28 then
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
        Config.ConfigVersion = 28
        needsUpgradeSave = true
        print("[DeltaBlox] Upgraded hopper config -> v2.6.2 (anti-773 + ServerBrowser + LargeUI).")
    end
    if loaded and loadedVersion < CONFIG_SCHEMA_VERSION then
        -- One-time upgrade to v2.6.3 (AutoTeam dropdown for Full AFK)
        if Config.AutoTeam ~= "Off" and Config.AutoTeam ~= "Marines" and Config.AutoTeam ~= "Pirates" then
            Config.AutoTeam = "Off"
        end
        Config.ConfigVersion = CONFIG_SCHEMA_VERSION
        needsUpgradeSave = true
        print("[DeltaBlox] Upgraded config -> v2.6.3 (AutoTeam dropdown).")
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