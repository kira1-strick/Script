--[[
    ===================================================================
    REDZ STYLE BLOX FRUITS FINDER & SERVER HOPPER - MAIN ENTRY LOADER (v2.4)
    ===================================================================
    - Repository: slam27893-del/Script
    - Executor: Delta Mobile (Android / iOS) & PC Compatible
    - Loads src/** modules; falls back to standalone bundle.lua if any fail.
    - Re-execution safe: cancels threads, disconnects listeners, cleans
      DeltaFloatBtn loop, shuts down Hop listener & old GUI before boot.
    - Auto-starts AutoHop if Config.AutoHop == true; guards Session.Alive
      after yielding Detector.ScanAll() calls.
]]

local REPO_BASE = "https://raw.githubusercontent.com/slam27893-del/Script/main"
local Players = game:GetService("Players")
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
        local lp = Players.LocalPlayer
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

local function shutdownPrevious()
    local previous = ENV[GLOBAL_SESSION_KEY]
    if type(previous) ~= "table" then
        destroyOldGuis()
        return false
    end

    pcall(function()
        if type(previous.Destroy) == "function" then
            previous.Destroy(previous)
        else
            if type(previous.Hop) == "table" then
                if type(previous.Hop.Destroy) == "function" then
                    previous.Hop.Destroy()
                elseif type(previous.Hop.StopAutoHop) == "function" then
                    previous.Hop.StopAutoHop()
                end
            end
            if type(previous.Threads) == "table" then
                for _, thread in ipairs(previous.Threads) do
                    pcall(task.cancel, thread)
                end
            end
            if type(previous.Connections) == "table" then
                for _, connection in ipairs(previous.Connections) do
                    pcall(function() connection:Disconnect() end)
                end
            end
            if previous.ScreenGui then
                pcall(function() previous.ScreenGui:Destroy() end)
            end
        end
    end)

    destroyOldGuis()
    return true
end

local Session = {
    Kind = "modular",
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
            warn("[MainLoader] Thread error: " .. tostring(err))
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
    print("[MainLoader] Previous instance shut down cleanly.")
end

local function loadModule(relPath)
    local url = REPO_BASE .. "/" .. relPath
    local success, content = pcall(function() return game:HttpGet(url) end)
    if success and type(content) == "string" and #content > 10 then
        local chunk, err = loadstring(content)
        if chunk then
            local okRun, mod = pcall(chunk)
            if okRun then
                return mod
            end
            warn("[MainLoader] Runtime error in " .. relPath .. ": " .. tostring(mod))
        else
            warn("[MainLoader] Syntax error in " .. relPath .. ": " .. tostring(err))
        end
    else
        warn("[MainLoader] Could not fetch " .. relPath .. ", falling back...")
    end
    return nil
end

local StartBundle

local function Start()
    print("[DeltaBlox] Bootstrapping Blox Fruits Finder v2.4...")

    local Constants = loadModule("src/core/constants.lua")
    local Utils = loadModule("src/core/utils.lua")
    local Config = loadModule("src/config.lua")
    local Detector = loadModule("src/modules/detector.lua")
    local Hop = loadModule("src/modules/hop.lua")
    local Notifier = loadModule("src/modules/notifier.lua")
    local UI = loadModule("src/modules/ui.lua")

    if Constants and Utils and Config and Detector and Hop and Notifier and UI then
        local wasRestart = shutdownPrevious()
        ENV[GLOBAL_SESSION_KEY] = Session
        Session.Hop = Hop

        if Utils.SnapshotConfig and Utils.SetDefaultConfig then
            Utils.SetDefaultConfig(Utils.SnapshotConfig(Config))
        end
        if Utils.LoadConfig then
            Utils.LoadConfig(Config)
        end
        if Utils.CleanupRootDuplicates then
            local cleanup = Utils.CleanupRootDuplicates()
            if cleanup and ( #cleanup.Migrated > 0 or #cleanup.DeletedDuplicates > 0 ) then
                Utils.Notify(
                    "Storage Cleaned",
                    string.format("Folder %s/: %d moved, %d root dup(s) deleted.",
                        tostring(cleanup.Folder or "DeltaBloxFruits"), #cleanup.Migrated, #cleanup.DeletedDuplicates),
                    4
                )
            end
        end

        Utils.Notify("Delta Blox Fruits", "Modules loaded (v2.4)!", 3)
        local uiInstance = UI.Create(Config, Constants, Utils, Detector, Hop, Notifier, function()
            Session.Destroy()
        end)
        if not uiInstance then
            warn("[MainLoader] UI failed to initialize, falling back to bundle.lua...")
            Session.Destroy()
            return StartBundle()
        end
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

        if wasRestart then
            Utils.Notify("Restarted ✅", "Previous instance removed, v2.4 running.", 4)
        end
        print("[MainLoader] Modular initialization complete.")
    else
        StartBundle()
    end
end

StartBundle = function()
    warn("[MainLoader] Modular load incomplete, executing bundle.lua...")
    local ok, bundleCode = pcall(function()
        return game:HttpGet(REPO_BASE .. "/bundle.lua")
    end)
    if ok and type(bundleCode) == "string" and #bundleCode > 10 then
        local chunk, err = loadstring(bundleCode)
        if chunk then
            chunk()
        else
            error("[MainLoader] bundle.lua syntax error: " .. tostring(err))
        end
    else
        error("[MainLoader] Failed to download bundle.lua!")
    end
end

Start()
