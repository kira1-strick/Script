--[[
    Blox Fruits UI Module - Redz Hub Style (Delta Mobile v2.5 Patched)
    - Folder-isolated Config (DeltaBloxFruits/DeltaBlox_Config.json) + Inspect Remotes button
    - gethui() -> CoreGui -> PlayerGui safe parenting chain
    - 3-state Fruit Filter cycler (RareOnly -> MythicalOnly -> All) synced with NotifyAllFruits
    - Non-blocking Scan Now with debounce & live-instance position TP resolution
    - Mirage / Kitsune Island TP card when position/instance exists
    - Clear Hop Cache & Unload Script buttons + live Players.MaxPlayers counter
    - Narrow-phone responsive sidebar truncation, auto-sized helpCard, clipped TextBox
    - Full connection tracking & clean Destroy() (0 ghost listeners on re-execute)
]]

local Players = game:GetService("Players")

local UI = {}

local CoreGui = nil
pcall(function()
    CoreGui = game:GetService("CoreGui")
end)

local GUI_NAME = "DeltaBloxFruitsFinder"

local function isInstance(value)
    if value == nil then return false end
    local ok, name = pcall(function() return value.Name end)
    return ok and type(name) == "string"
end

function UI.GetGuiParents()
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

    add(CoreGui)

    local okPlayer, playerGui = pcall(function()
        local localPlayer = Players.LocalPlayer
        if not localPlayer then return nil end
        return localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 10)
    end)
    if okPlayer then add(playerGui) end

    return parents
end

function UI.ParentScreenGui(gui)
    for _, candidate in ipairs(UI.GetGuiParents()) do
        local ok = pcall(function() gui.Parent = candidate end)
        if ok and gui.Parent == candidate then
            return candidate
        end
    end

    local ok = pcall(function()
        local localPlayer = Players.LocalPlayer
        local pg = localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 10)
        gui.Parent = pg
    end)
    if ok and gui.Parent then
        return gui.Parent
    end
    return nil
end

function UI.DestroyOldGuis()
    for _, parent in ipairs(UI.GetGuiParents()) do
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

local resultConnections = {}
local function clearResultConnections()
    for _, conn in ipairs(resultConnections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(resultConnections)
end

local function resolveFruitFilterMode(Config)
    if Config.NotifyAllFruits or Config.FruitFilter == "All" then
        return "All"
    elseif Config.FruitFilter == "MythicalOnly" or Config.MinFruitRarity == 5 then
        return "MythicalOnly"
    end
    return "RareOnly"
end

local function applyFruitFilterMode(Config, mode)
    if mode == "All" then
        Config.FruitFilter = "All"
        Config.MinFruitRarity = 1
        Config.NotifyAllFruits = true
    elseif mode == "MythicalOnly" then
        Config.FruitFilter = "MythicalOnly"
        Config.MinFruitRarity = 5
        Config.NotifyAllFruits = false
    else
        Config.FruitFilter = "RareOnly"
        Config.MinFruitRarity = 4
        Config.NotifyAllFruits = false
    end
end

local function resolveLiveTargetPosition(targetInstance, fallbackPos, Utils, checkAlive)
    if targetInstance then
        local okParent, parent = pcall(function() return targetInstance.Parent end)
        if not okParent or parent == nil then
            return nil, "gone"
        end
        if checkAlive then
            local okAlive, dead = pcall(function()
                local hum = targetInstance:FindFirstChildOfClass("Humanoid")
                return hum and hum.Health <= 0
            end)
            if okAlive and dead then
                return nil, "dead"
            end
        end
        local livePos = Utils and Utils.GetInstancePosition and Utils.GetInstancePosition(targetInstance) or nil
        if typeof(livePos) == "Vector3" then
            return livePos, nil
        end
    end
    if typeof(fallbackPos) == "Vector3" then
        return fallbackPos, nil
    end
    return nil, "nopos"
end

function UI.Create(Config, Constants, Utils, Detector, Hop, Notifier, onUnload)
    UI.DestroyOldGuis()
    clearResultConnections()

    local connections = {}
    local function trackConn(conn)
        if conn then connections[#connections + 1] = conn end
        return conn
    end

    local ScreenGui = Instance.new("ScreenGui")
    ScreenGui.Name = GUI_NAME
    ScreenGui.ResetOnSpawn = false
    ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    ScreenGui.DisplayOrder = 999999
    ScreenGui.IgnoreGuiInset = true
    ScreenGui.Enabled = true

    pcall(function() ScreenGui.ClipToDeviceSafeArea = false end)
    pcall(function() ScreenGui.OnTopOfCoreBlur = true end)

    local parent = UI.ParentScreenGui(ScreenGui)
    if not parent then
        warn("[DeltaBlox UI] Could not parent the ScreenGui in any GUI container!")
        return nil
    end

    local viewport = Utils.GetViewport()
    local BASE_W, BASE_H = 440, 295
    local fitScale = 1
    if viewport.X > 40 and viewport.Y > 40 then
        fitScale = math.min(1, (viewport.X - 16) / BASE_W, (viewport.Y - 16) / BASE_H)
    end
    if fitScale < 0.7 then fitScale = 0.7 end

    local WIN_W = math.floor(BASE_W * fitScale)
    local WIN_H = math.floor(BASE_H * fitScale)
    local startX = math.max(8, math.floor((viewport.X - WIN_W) / 2))
    local startY = math.max(8, math.floor((viewport.Y - WIN_H) / 2))

    local C_BG = Color3.fromRGB(17, 18, 24)
    local C_TOPBAR = Color3.fromRGB(23, 24, 32)
    local C_CARD = Color3.fromRGB(26, 28, 38)
    local C_ACCENT = Color3.fromRGB(255, 51, 85)
    local C_TEXT = Color3.fromRGB(240, 240, 245)
    local C_TEXT_MUTED = Color3.fromRGB(150, 155, 170)
    local C_GREEN = Color3.fromRGB(46, 204, 113)
    local C_GRAY = Color3.fromRGB(60, 65, 80)

    -- 1. Floating Toggle Button (52x52, multitouch-safe draggable)
    local FloatButton = Instance.new("ImageButton")
    FloatButton.Name = "DeltaFloatBtn"
    FloatButton.Size = UDim2.new(0, 52, 0, 52)
    FloatButton.Position = UDim2.new(0, 15, 0.35, 0)
    FloatButton.BackgroundColor3 = C_BG
    FloatButton.BorderSizePixel = 0
    FloatButton.AutoButtonColor = false
    FloatButton.Active = true
    FloatButton.ZIndex = 1000
    FloatButton.Parent = ScreenGui

    Instance.new("UICorner", FloatButton).CornerRadius = UDim.new(0, 26)
    local FloatStroke = Instance.new("UIStroke")
    FloatStroke.Color = C_ACCENT
    FloatStroke.Thickness = 2
    FloatStroke.Parent = FloatButton

    local FloatIcon = Instance.new("TextLabel")
    FloatIcon.Name = "Icon"
    FloatIcon.Size = UDim2.new(1, 0, 1, 0)
    FloatIcon.BackgroundTransparency = 1
    FloatIcon.Font = Enum.Font.GothamBold
    FloatIcon.Text = "🍎"
    FloatIcon.TextSize = 26
    FloatIcon.TextColor3 = Color3.fromRGB(255, 255, 255)
    FloatIcon.ZIndex = 1001
    FloatIcon.Parent = FloatButton

    local floatDrag = Utils.MakeDraggable(FloatButton, FloatButton, true)

    -- 2. Main Window
    local MainFrame = Instance.new("Frame")
    MainFrame.Name = "MainFrame"
    MainFrame.Size = UDim2.new(0, WIN_W, 0, WIN_H)
    MainFrame.Position = UDim2.new(0, startX, 0, startY)
    MainFrame.BackgroundColor3 = C_BG
    MainFrame.BorderSizePixel = 0
    MainFrame.ClipsDescendants = true
    MainFrame.Visible = true
    MainFrame.Active = true
    MainFrame.ZIndex = 900
    MainFrame.Parent = ScreenGui

    Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 10)
    local MainStroke = Instance.new("UIStroke")
    MainStroke.Color = Color3.fromRGB(40, 42, 55)
    MainStroke.Thickness = 1.5
    MainStroke.Parent = MainFrame

    -- Header / TopBar
    local TopBar = Instance.new("Frame")
    TopBar.Name = "TopBar"
    TopBar.Size = UDim2.new(1, 0, 0, 38)
    TopBar.BackgroundColor3 = C_TOPBAR
    TopBar.BorderSizePixel = 0
    TopBar.Active = true
    TopBar.Parent = MainFrame
    Instance.new("UICorner", TopBar).CornerRadius = UDim.new(0, 10)

    local mainDrag = Utils.MakeDraggable(TopBar, MainFrame, true)

    local TitleDot = Instance.new("Frame")
    TitleDot.Size = UDim2.new(0, 8, 0, 8)
    TitleDot.Position = UDim2.new(0, 10, 0.5, -4)
    TitleDot.BackgroundColor3 = C_ACCENT
    TitleDot.BorderSizePixel = 0
    TitleDot.Parent = TopBar
    Instance.new("UICorner", TitleDot).CornerRadius = UDim.new(1, 0)

    local Title = Instance.new("TextLabel")
    Title.Size = UDim2.new(1, -64, 1, 0)
    Title.Position = UDim2.new(0, 24, 0, 0)
    Title.BackgroundTransparency = 1
    Title.Font = Enum.Font.GothamBold
    Title.Text = "REDZ STYLE • BLOX FRUITS FINDER v2.5"
    Title.TextColor3 = C_TEXT
    Title.TextSize = 12
    Title.TextTruncate = Enum.TextTruncate.AtEnd
    Title.TextXAlignment = Enum.TextXAlignment.Left
    Title.Parent = TopBar

    local CloseBtn = Instance.new("TextButton")
    CloseBtn.Size = UDim2.new(0, 28, 0, 28)
    CloseBtn.Position = UDim2.new(1, -34, 0.5, -14)
    CloseBtn.BackgroundColor3 = Color3.fromRGB(35, 38, 50)
    CloseBtn.Font = Enum.Font.GothamBold
    CloseBtn.Text = "✕"
    CloseBtn.TextColor3 = C_TEXT_MUTED
    CloseBtn.TextSize = 13
    CloseBtn.Parent = TopBar
    Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 6)

    trackConn(CloseBtn.MouseButton1Click:Connect(function()
        MainFrame.Visible = false
        Utils.Notify("Delta Blox Fruits", "UI hidden. Tap 🍎 to show it again.", 3)
    end))

    trackConn(FloatButton.MouseButton1Click:Connect(function()
        if floatDrag.WasDragged then
            floatDrag.WasDragged = false
            return
        end
        MainFrame.Visible = not MainFrame.Visible
    end))

    -- Status Bar (live Players.MaxPlayers)
    local InfoBar = Instance.new("Frame")
    InfoBar.Size = UDim2.new(1, -20, 0, 24)
    InfoBar.Position = UDim2.new(0, 10, 0, 42)
    InfoBar.BackgroundColor3 = C_CARD
    InfoBar.BorderSizePixel = 0
    InfoBar.Parent = MainFrame
    Instance.new("UICorner", InfoBar).CornerRadius = UDim.new(0, 5)

    local InfoText = Instance.new("TextLabel")
    InfoText.Size = UDim2.new(1, -16, 1, 0)
    InfoText.Position = UDim2.new(0, 8, 0, 0)
    InfoText.BackgroundTransparency = 1
    InfoText.Font = Enum.Font.GothamMedium
    InfoText.TextColor3 = C_TEXT_MUTED
    InfoText.TextSize = 11
    InfoText.TextTruncate = Enum.TextTruncate.AtEnd
    InfoText.TextXAlignment = Enum.TextXAlignment.Left
    InfoText.Parent = InfoBar

    local function refreshInfoBar()
        local cap = Utils.GetMaxPlayers and Utils.GetMaxPlayers() or 12
        InfoText.Text = string.format("🌊 Sea %d | 👥 %d/%d | 🆔 %s",
            Utils.GetCurrentSea(), #Players:GetPlayers(), cap, string.sub(tostring(game.JobId), 1, 10) .. "...")
    end
    refreshInfoBar()

    trackConn(Players.PlayerAdded:Connect(refreshInfoBar))
    trackConn(Players.PlayerRemoving:Connect(function()
        task.defer(refreshInfoBar)
    end))

    -- Sidebar & Content
    local SIDEBAR_W = math.max(94, math.floor(WIN_W * 0.27))

    local TabContainer = Instance.new("Frame")
    TabContainer.Size = UDim2.new(0, SIDEBAR_W, 1, -74)
    TabContainer.Position = UDim2.new(0, 10, 0, 70)
    TabContainer.BackgroundColor3 = C_TOPBAR
    TabContainer.BorderSizePixel = 0
    TabContainer.Parent = MainFrame
    Instance.new("UICorner", TabContainer).CornerRadius = UDim.new(0, 6)

    local ContentContainer = Instance.new("Frame")
    ContentContainer.Size = UDim2.new(1, -(SIDEBAR_W + 25), 1, -74)
    ContentContainer.Position = UDim2.new(0, SIDEBAR_W + 15, 0, 70)
    ContentContainer.BackgroundTransparency = 1
    ContentContainer.Parent = MainFrame

    local tabButtons = {}

    local function createTab(id)
        local page = Instance.new("ScrollingFrame")
        page.Name = id .. "Page"
        page.Size = UDim2.new(1, 0, 1, 0)
        page.BackgroundTransparency = 1
        page.BorderSizePixel = 0
        page.ScrollBarThickness = 4
        page.ScrollBarImageColor3 = C_ACCENT
        page.Visible = false
        page.CanvasSize = UDim2.new(0, 0, 0, 0)
        page.AutomaticCanvasSize = Enum.AutomaticSize.Y
        page.Parent = ContentContainer

        local layout = Instance.new("UIListLayout")
        layout.SortOrder = Enum.SortOrder.LayoutOrder
        layout.Padding = UDim.new(0, 6)
        layout.Parent = page

        local padding = Instance.new("UIPadding")
        padding.PaddingTop = UDim.new(0, 2)
        padding.PaddingBottom = UDim.new(0, 10)
        padding.PaddingRight = UDim.new(0, 4)
        padding.Parent = page

        return page
    end

    local tabHopper = createTab("Hopper")
    local tabFilters = createTab("Filters")
    local tabWebhook = createTab("Webhook")
    local tabLive = createTab("Live")

    local tabList = {
        { id = "Hopper", label = "🌐 Hopper", page = tabHopper },
        { id = "Filters", label = "🔍 Filters", page = tabFilters },
        { id = "Webhook", label = "📡 Webhook", page = tabWebhook },
        { id = "Live", label = "📋 Live Scan", page = tabLive },
    }

    local function switchTab(activeId)
        for _, item in ipairs(tabList) do
            local isActive = (item.id == activeId)
            item.page.Visible = isActive
            local btn = tabButtons[item.id]
            if btn then
                btn.BackgroundColor3 = isActive and C_ACCENT or Color3.fromRGB(24, 26, 34)
                btn.TextColor3 = isActive and Color3.fromRGB(255, 255, 255) or C_TEXT_MUTED
            end
        end
    end

    local tabLayout = Instance.new("UIListLayout")
    tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
    tabLayout.Padding = UDim.new(0, 4)
    tabLayout.Parent = TabContainer

    local tabPad = Instance.new("UIPadding")
    tabPad.PaddingTop = UDim.new(0, 6)
    tabPad.PaddingLeft = UDim.new(0, 6)
    tabPad.PaddingRight = UDim.new(0, 6)
    tabPad.Parent = TabContainer

    for idx, item in ipairs(tabList) do
        local btn = Instance.new("TextButton")
        btn.Name = item.id .. "Btn"
        btn.Size = UDim2.new(1, 0, 0, 34)
        btn.BackgroundColor3 = (idx == 1) and C_ACCENT or Color3.fromRGB(24, 26, 34)
        btn.BorderSizePixel = 0
        btn.Font = Enum.Font.GothamMedium
        btn.Text = item.label
        btn.TextColor3 = (idx == 1) and Color3.fromRGB(255, 255, 255) or C_TEXT_MUTED
        btn.TextSize = (fitScale < 0.85) and 11 or 12
        btn.TextTruncate = Enum.TextTruncate.AtEnd
        btn.Parent = TabContainer
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

        tabButtons[item.id] = btn
        trackConn(btn.MouseButton1Click:Connect(function()
            switchTab(item.id)
        end))
    end

    local function createToggle(parentPage, text, defaultVal, callback)
        local frame = Instance.new("Frame")
        frame.Size = UDim2.new(1, 0, 0, 36)
        frame.BackgroundColor3 = C_CARD
        frame.BorderSizePixel = 0
        frame.Parent = parentPage
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 6)

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -56, 1, 0)
        label.Position = UDim2.new(0, 10, 0, 0)
        label.BackgroundTransparency = 1
        label.Font = Enum.Font.Gotham
        label.Text = text
        label.TextColor3 = C_TEXT
        label.TextSize = 11
        label.TextTruncate = Enum.TextTruncate.AtEnd
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Parent = frame

        local toggleBtn = Instance.new("TextButton")
        toggleBtn.Size = UDim2.new(0, 38, 0, 22)
        toggleBtn.Position = UDim2.new(1, -44, 0.5, -11)
        toggleBtn.BackgroundColor3 = defaultVal and C_GREEN or C_GRAY
        toggleBtn.BorderSizePixel = 0
        toggleBtn.Font = Enum.Font.GothamBold
        toggleBtn.Text = defaultVal and "ON" or "OFF"
        toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        toggleBtn.TextSize = 10
        toggleBtn.Parent = frame
        Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 11)

        local state = defaultVal
        local function setVisual(newVal)
            state = newVal
            toggleBtn.BackgroundColor3 = state and C_GREEN or C_GRAY
            toggleBtn.Text = state and "ON" or "OFF"
        end

        trackConn(toggleBtn.MouseButton1Click:Connect(function()
            setVisual(not state)
            if callback then callback(state) end
        end))

        return frame, setVisual
    end

    local function createButton(parentPage, text, color, callback)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, 0, 0, 34)
        btn.BackgroundColor3 = color or C_CARD
        btn.BorderSizePixel = 0
        btn.Font = Enum.Font.GothamMedium
        btn.Text = text
        btn.TextColor3 = Color3.fromRGB(255, 255, 255)
        btn.TextSize = 12
        btn.TextTruncate = Enum.TextTruncate.AtEnd
        btn.Parent = parentPage
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

        trackConn(btn.MouseButton1Click:Connect(function()
            if callback then callback() end
        end))
        return btn
    end

    local function saveConfig()
        if Utils and Utils.SaveConfig then
            Utils.SaveConfig(Config)
        end
    end

    -- ==========================================
    -- TAB 1: HOPPER
    -- ==========================================
    local _, setHopToggleUI
    _, setHopToggleUI = createToggle(tabHopper, "🚀 Auto Hop Between Servers", Config.AutoHop, function(val)
        Config.AutoHop = val
        saveConfig()
        if val then
            Hop.StartAutoHop(game.PlaceId, Config, Utils, function()
                local res = Detector.ScanAll(Config, Constants, Utils)
                if not ScreenGui.Parent then return res end
                UI.HandleScanResults(res, Config, Constants, Utils, Notifier)
                UI.RenderLiveResults(tabLive, res, Config, Constants, Utils)
                return res
            end, function()
                if ScreenGui.Parent then
                    setHopToggleUI(false)
                end
            end)
        else
            Hop.StopAutoHop()
        end
    end)

    local _, setStayToggleUI = createToggle(tabHopper, "🛑 Auto Stay on Rare Find", Config.AutoStayOnFind, function(val)
        Config.AutoStayOnFind = val
        saveConfig()
    end)

    local _, setAutoTpToggleUI = createToggle(tabHopper, "⚡ Auto Teleport to Spawned Fruit", Config.AutoTeleport, function(val)
        Config.AutoTeleport = val
        saveConfig()
    end)

    local _, setFallbackToggleUI = createToggle(tabHopper, "🎲 Fallback Random Hop (Anti-429)", Config.FallbackRandomTeleport ~= false, function(val)
        Config.FallbackRandomTeleport = val
        saveConfig()
    end)

    local _, setDirectRandomToggleUI = createToggle(tabHopper, "⚡ Direct Random Hop (Skip API)", Config.DirectRandomHop == true, function(val)
        Config.DirectRandomHop = val
        saveConfig()
        if val then
            Utils.Notify("Hopper", "Direct mode: skipping Roblox API.", 3)
        else
            Utils.Notify("Hopper", "Smart mode: API + pool + random fallback.", 3)
        end
    end)

    createButton(tabHopper, "⏩ Hop to Next Server", C_ACCENT, function()
        task.spawn(function()
            Hop.HopOnce(game.PlaceId, Config, Utils)
        end)
    end)

    createButton(tabHopper, "📋 Copy Join Code (JobId)", Color3.fromRGB(40, 45, 60), function()
        if Utils.SetClipboard(Utils.GetJoinScript(game.PlaceId, game.JobId)) then
            Utils.Notify("Copied!", "Join script copied to clipboard.", 4)
        else
            Utils.Notify("Clipboard Error", "Executor does not support clipboard copy.", 4)
        end
    end)

    createButton(tabHopper, "📱 Copy Mobile Deep Link", Color3.fromRGB(40, 45, 60), function()
        if Utils.SetClipboard(Utils.GetMobileJoinLink(game.PlaceId, game.JobId)) then
            Utils.Notify("Copied!", "Mobile deep link copied.", 4)
        else
            Utils.Notify("Clipboard Error", "Executor does not support clipboard copy.", 4)
        end
    end)

    createButton(tabHopper, "🧹 Clear Hop Cache", Color3.fromRGB(55, 60, 78), function()
        if Hop.ClearCache then
            Hop.ClearCache(Utils)
        end
        Utils.Notify("Cache Cleared", "Visited server history reset.", 3)
    end)

    local function sortButtonText()
        return (Config.ServerSortOrder == "Desc")
            and "📊 Server Sort: High-Pop (Desc)"
            or "📊 Server Sort: Low-Pop (Asc)"
    end

    local sortBtn
    sortBtn = createButton(tabHopper, sortButtonText(), Color3.fromRGB(52, 73, 94), function()
        Config.ServerSortOrder = (Config.ServerSortOrder == "Asc") and "Desc" or "Asc"
        sortBtn.Text = sortButtonText()
        saveConfig()
        Utils.Notify("Hopper", "Sort order: " .. Config.ServerSortOrder, 3)
    end)

    local resetConfigHandler = nil
    createButton(tabHopper, "💾 Reset Saved Config", Color3.fromRGB(85, 65, 45), function()
        if resetConfigHandler then
            resetConfigHandler()
        end
    end)

    local uiInstance

    createButton(tabHopper, "⛔ Unload Script", Color3.fromRGB(115, 38, 48), function()
        Utils.Notify("Delta Blox Fruits", "Unloading script cleanly...", 2)
        if type(onUnload) == "function" then
            pcall(onUnload)
        else
            pcall(Hop.Destroy)
            if uiInstance and uiInstance.Destroy then
                pcall(uiInstance.Destroy)
            end
        end
    end)

    -- ==========================================
    -- TAB 2: FILTERS
    -- ==========================================
    local filterOrder = { "RareOnly", "MythicalOnly", "All" }
    local filterLabels = {
        RareOnly = "🍇 Fruit Filter: Rare (Leg & Myth)",
        MythicalOnly = "🍇 Fruit Filter: Mythical Only",
        All = "🍇 Fruit Filter: All Fruits",
    }
    local filterColors = {
        RareOnly = Color3.fromRGB(130, 75, 165),
        MythicalOnly = Color3.fromRGB(205, 115, 35),
        All = Color3.fromRGB(46, 134, 193),
    }

    local currentMode = resolveFruitFilterMode(Config)
    applyFruitFilterMode(Config, currentMode)

    local filterBtn
    filterBtn = createButton(tabFilters, filterLabels[currentMode], filterColors[currentMode], function()
        local nextIdx = 1
        for i, m in ipairs(filterOrder) do
            if m == currentMode then
                nextIdx = (i % #filterOrder) + 1
                break
            end
        end
        currentMode = filterOrder[nextIdx]
        applyFruitFilterMode(Config, currentMode)
        filterBtn.Text = filterLabels[currentMode]
        filterBtn.BackgroundColor3 = filterColors[currentMode]
        saveConfig()
        Utils.Notify("Filter", "Fruit filter: " .. currentMode, 3)
    end)

    local _, setBossToggleUI = createToggle(tabFilters, "👑 Detect Normal Island Bosses", Config.DetectBosses, function(val)
        Config.DetectBosses = val
        saveConfig()
    end)

    local _, setRaidToggleUI = createToggle(tabFilters, "🔥 Detect Raid & Special Bosses", Config.DetectRaidBosses, function(val)
        Config.DetectRaidBosses = val
        saveConfig()
    end)

    local _, setEliteToggleUI = createToggle(tabFilters, "⚔️ Detect Elite Pirates (Sea 3)", Config.DetectEliteBosses, function(val)
        Config.DetectEliteBosses = val
        saveConfig()
    end)

    local _, setMirageToggleUI = createToggle(tabFilters, "🏝️ Detect Mirage & Kitsune Island", Config.DetectMirageIsland, function(val)
        Config.DetectMirageIsland = val
        saveConfig()
    end)

    local _, setMoonToggleUI = createToggle(tabFilters, "🌕 Detect Full Moon (9709149431)", Config.DetectFullMoon, function(val)
        Config.DetectFullMoon = val
        saveConfig()
    end)

    local _, setDealerToggleUI = createToggle(tabFilters, "🗡️ Detect Sword Dealer (Sea 2)", Config.DetectSwordDealer, function(val)
        Config.DetectSwordDealer = val
        saveConfig()
    end)

    local _, setRemoteToggleUI = createToggle(tabFilters, "📡 Read-Only Elite Progress (Sea 3)", Config.UseRemoteCheck, function(val)
        Config.UseRemoteCheck = val
        saveConfig()
    end)

    local _, setSoundToggleUI = createToggle(tabFilters, "🔔 Sound Alert on Detection", Config.SoundAlert, function(val)
        Config.SoundAlert = val
        saveConfig()
    end)

    createButton(tabFilters, "🔍 Inspect Remotes (Read-Only)", Color3.fromRGB(48, 60, 82), function()
        if not (Detector and Detector.InspectRemotes) then
            Utils.Notify("Remote Inspector", "Inspector module unavailable.", 3)
            return
        end
        local info, report = Detector.InspectRemotes(Utils)
        if report then
            print(report)
            local copied = Utils.SetClipboard and Utils.SetClipboard(report) or false
            local commTxt = (info and info.CommFFound) and "Found" or "Missing"
            local rCount = (info and info.RemotesCount) or 0
            local nCount = (info and info.NetCount) or 0
            Utils.Notify(
                "Remote Report (Read-Only)",
                string.format("CommF_: %s | Remotes: %d | Net: %d%s", commTxt, rCount, nCount, copied and " (Copied)" or " (Check Console)"),
                5
            )
        else
            Utils.Notify("Remote Inspector", tostring(info or "Failed"), 3)
        end
    end)

    -- ==========================================
    -- TAB 3: WEBHOOK
    -- ==========================================
    local webhookBoxContainer = Instance.new("Frame")
    webhookBoxContainer.Size = UDim2.new(1, 0, 0, 42)
    webhookBoxContainer.BackgroundColor3 = C_CARD
    webhookBoxContainer.BorderSizePixel = 0
    webhookBoxContainer.ClipsDescendants = true
    webhookBoxContainer.Parent = tabWebhook
    Instance.new("UICorner", webhookBoxContainer).CornerRadius = UDim.new(0, 6)

    local webhookBox = Instance.new("TextBox")
    webhookBox.Size = UDim2.new(1, -16, 1, -10)
    webhookBox.Position = UDim2.new(0, 8, 0, 5)
    webhookBox.BackgroundTransparency = 1
    webhookBox.Font = Enum.Font.Gotham
    webhookBox.PlaceholderText = "Paste Discord Webhook URL..."
    webhookBox.PlaceholderColor3 = C_TEXT_MUTED
    webhookBox.Text = Config.WebhookURL or ""
    webhookBox.TextColor3 = C_TEXT
    webhookBox.TextSize = 11
    webhookBox.TextXAlignment = Enum.TextXAlignment.Left
    webhookBox.ClearTextOnFocus = false
    webhookBox.Parent = webhookBoxContainer

    local _, setWebhookToggleUI
    _, setWebhookToggleUI = createToggle(tabWebhook, "📡 Enable Discord Notifications", Config.WebhookEnabled, function(val)
        Config.WebhookEnabled = val
        saveConfig()
    end)

    trackConn(webhookBox.FocusLost:Connect(function()
        local cleaned = Utils.Trim and Utils.Trim(webhookBox.Text) or tostring(webhookBox.Text or "")
        webhookBox.Text = cleaned
        Config.WebhookURL = cleaned
        if Notifier.IsValidWebhookURL and Notifier.IsValidWebhookURL(cleaned, Utils) then
            Config.WebhookEnabled = true
            setWebhookToggleUI(true)
        end
        saveConfig()
    end))

    createButton(tabWebhook, "🧪 Send Test Webhook", Color3.fromRGB(46, 117, 89), function()
        local cleaned = Utils.Trim and Utils.Trim(webhookBox.Text) or tostring(webhookBox.Text or "")
        webhookBox.Text = cleaned
        Config.WebhookURL = cleaned
        saveConfig()
        if cleaned == "" or (Notifier.IsValidWebhookURL and not Notifier.IsValidWebhookURL(cleaned, Utils)) then
            Utils.Notify("Error", "Enter a valid Discord Webhook URL first!", 4)
            return
        end
        Utils.Notify("Sending...", "Sending test embed to Discord...", 3)
        task.spawn(function()
            local ok, err = Notifier.TestWebhook(cleaned, Utils)
            if not ScreenGui.Parent then return end
            if ok then
                Utils.Notify("Success! 🎉", "Test webhook sent!", 5)
            else
                Utils.Notify("Failed", tostring(err), 5)
            end
        end)
    end)

    local helpCard = Instance.new("Frame")
    helpCard.Size = UDim2.new(1, 0, 0, 0)
    helpCard.AutomaticSize = Enum.AutomaticSize.Y
    helpCard.BackgroundColor3 = Color3.fromRGB(22, 23, 30)
    helpCard.BorderSizePixel = 0
    helpCard.Parent = tabWebhook
    Instance.new("UICorner", helpCard).CornerRadius = UDim.new(0, 6)

    local helpPad = Instance.new("UIPadding")
    helpPad.PaddingTop = UDim.new(0, 8)
    helpPad.PaddingBottom = UDim.new(0, 8)
    helpPad.PaddingLeft = UDim.new(0, 8)
    helpPad.PaddingRight = UDim.new(0, 8)
    helpPad.Parent = helpCard

    local helpLabel = Instance.new("TextLabel")
    helpLabel.Size = UDim2.new(1, 0, 0, 0)
    helpLabel.AutomaticSize = Enum.AutomaticSize.Y
    helpLabel.BackgroundTransparency = 1
    helpLabel.Font = Enum.Font.Gotham
    helpLabel.Text = "💡 Discord Webhook Setup:\n1. Edit Channel -> Integrations -> Webhooks -> New Webhook.\n2. Copy Webhook URL, paste above, then tap Test."
    helpLabel.TextColor3 = C_TEXT_MUTED
    helpLabel.TextSize = 10
    helpLabel.TextWrapped = true
    helpLabel.TextXAlignment = Enum.TextXAlignment.Left
    helpLabel.TextYAlignment = Enum.TextYAlignment.Top
    helpLabel.Parent = helpCard

    resetConfigHandler = function()
        if Utils and Utils.ResetConfig then
            Utils.ResetConfig(Config)
        end
        if not Config.AutoHop then
            Hop.StopAutoHop()
        end
        setHopToggleUI(Config.AutoHop)
        setStayToggleUI(Config.AutoStayOnFind)
        setAutoTpToggleUI(Config.AutoTeleport)
        setFallbackToggleUI(Config.FallbackRandomTeleport ~= false)
        setDirectRandomToggleUI(Config.DirectRandomHop == true)
        setBossToggleUI(Config.DetectBosses)
        setRaidToggleUI(Config.DetectRaidBosses)
        setEliteToggleUI(Config.DetectEliteBosses)
        setMirageToggleUI(Config.DetectMirageIsland)
        setMoonToggleUI(Config.DetectFullMoon)
        setDealerToggleUI(Config.DetectSwordDealer)
        setRemoteToggleUI(Config.UseRemoteCheck)
        setSoundToggleUI(Config.SoundAlert)
        setWebhookToggleUI(Config.WebhookEnabled)
        webhookBox.Text = Config.WebhookURL or ""
        currentMode = resolveFruitFilterMode(Config)
        applyFruitFilterMode(Config, currentMode)
        filterBtn.Text = filterLabels[currentMode]
        filterBtn.BackgroundColor3 = filterColors[currentMode]
        sortBtn.Text = sortButtonText()
        Utils.Notify("Config Reset", "Defaults restored & DeltaBloxFruits/ config cleared.", 4)
    end

    -- ==========================================
    -- TAB 4: LIVE SCAN (non-blocking + debounce)
    -- ==========================================
    local isScanning = false
    local scanNowBtn
    scanNowBtn = createButton(tabLive, "🔄 Scan Current Server Now", C_ACCENT, function()
        if isScanning then return end
        isScanning = true
        scanNowBtn.Text = "⏳ Scanning..."
        Utils.Notify("Scanning...", "Scanning current server...", 2)
        Notifier.ResetCooldowns()

        task.spawn(function()
            local ok, res = pcall(function()
                return Detector.ScanAll(Config, Constants, Utils)
            end)
            isScanning = false
            if not ScreenGui.Parent then return end
            scanNowBtn.Text = "🔄 Scan Current Server Now"
            if ok and res then
                UI.HandleScanResults(res, Config, Constants, Utils, Notifier)
                UI.RenderLiveResults(tabLive, res, Config, Constants, Utils)
            else
                warn("[DeltaBlox UI] Scan failed: " .. tostring(res))
                Utils.Notify("Scan Error", tostring(res), 4)
            end
        end)
    end)
    scanNowBtn.LayoutOrder = 1

    local resultsContainer = Instance.new("Frame")
    resultsContainer.Name = "ResultsContainer"
    resultsContainer.Size = UDim2.new(1, 0, 0, 0)
    resultsContainer.AutomaticSize = Enum.AutomaticSize.Y
    resultsContainer.BackgroundTransparency = 1
    resultsContainer.LayoutOrder = 2
    resultsContainer.Parent = tabLive

    local resLayout = Instance.new("UIListLayout")
    resLayout.SortOrder = Enum.SortOrder.LayoutOrder
    resLayout.Padding = UDim.new(0, 6)
    resLayout.Parent = resultsContainer

    switchTab("Hopper")

    local dragControllers = { floatDrag, mainDrag }

    uiInstance = {
        ScreenGui = ScreenGui,
        MainFrame = MainFrame,
        ResultsContainer = resultsContainer,
        TabLive = tabLive,
        SetHopToggleUI = setHopToggleUI,
        SetWebhookToggleUI = setWebhookToggleUI,
        ParentContainer = parent,
        DragControllers = dragControllers,
    }

    function uiInstance.Destroy()
        clearResultConnections()
        for _, conn in ipairs(connections) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(connections)
        for _, controller in ipairs(dragControllers) do
            pcall(function() controller.Destroy() end)
        end
        table.clear(dragControllers)
        if ScreenGui then
            pcall(function() ScreenGui:Destroy() end)
        end
    end

    return uiInstance
end

function UI.RenderLiveResults(tabLive, scanResult, Config, Constants, Utils)
    if not tabLive or not tabLive.Parent or not scanResult then return end
    local container = tabLive:FindFirstChild("ResultsContainer")
    if not container then return end

    clearResultConnections()
    for _, child in ipairs(container:GetChildren()) do
        if child:IsA("Frame") then child:Destroy() end
    end

    local C_CARD = Color3.fromRGB(26, 28, 38)
    local C_TEXT = Color3.fromRGB(240, 240, 245)
    local C_TEXT_MUTED = Color3.fromRGB(150, 155, 170)
    local C_ACCENT = Color3.fromRGB(255, 51, 85)
    local itemCount = 0

    local function addTeleportCard(titleText, descText, btnText, btnColor, targetInstance, fallbackPos, yOffset, notifyMsg, checkAlive)
        local canTP = (targetInstance ~= nil) or (typeof(fallbackPos) == "Vector3")
        itemCount = itemCount + 1
        local itemFrame = Instance.new("Frame")
        itemFrame.Size = UDim2.new(1, 0, 0, 50)
        itemFrame.BackgroundColor3 = C_CARD
        itemFrame.BorderSizePixel = 0
        itemFrame.LayoutOrder = itemCount
        itemFrame.ClipsDescendants = true
        itemFrame.Parent = container
        Instance.new("UICorner", itemFrame).CornerRadius = UDim.new(0, 6)

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, canTP and -110 or -16, 0, 22)
        title.Position = UDim2.new(0, 8, 0, 4)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.Text = titleText
        title.TextColor3 = C_TEXT
        title.TextSize = 11
        title.TextTruncate = Enum.TextTruncate.AtEnd
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = itemFrame

        local desc = Instance.new("TextLabel")
        desc.Size = UDim2.new(1, canTP and -110 or -16, 0, 18)
        desc.Position = UDim2.new(0, 8, 0, 26)
        desc.BackgroundTransparency = 1
        desc.Font = Enum.Font.Gotham
        desc.Text = descText
        desc.TextColor3 = C_TEXT_MUTED
        desc.TextSize = 10
        desc.TextTruncate = Enum.TextTruncate.AtEnd
        desc.TextXAlignment = Enum.TextXAlignment.Left
        desc.Parent = itemFrame

        if canTP then
            local tpBtn = Instance.new("TextButton")
            tpBtn.Size = UDim2.new(0, 94, 0, 32)
            tpBtn.Position = UDim2.new(1, -100, 0.5, -16)
            tpBtn.BackgroundColor3 = btnColor
            tpBtn.BorderSizePixel = 0
            tpBtn.Font = Enum.Font.GothamMedium
            tpBtn.Text = btnText
            tpBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
            tpBtn.TextSize = 10
            tpBtn.TextTruncate = Enum.TextTruncate.AtEnd
            tpBtn.Parent = itemFrame
            Instance.new("UICorner", tpBtn).CornerRadius = UDim.new(0, 6)

            resultConnections[#resultConnections + 1] = tpBtn.MouseButton1Click:Connect(function()
                local livePos, reason = resolveLiveTargetPosition(targetInstance, fallbackPos, Utils, checkAlive)
                if not livePos then
                    if reason == "dead" then
                        Utils.Notify("Target Gone", "Boss has been defeated.", 3)
                    elseif reason == "gone" then
                        Utils.Notify("Target Gone", "Target despawned or was picked up.", 3)
                    else
                        Utils.Notify("Teleport Error", "Target position unavailable.", 3)
                    end
                    return
                end
                pcall(function()
                    local char = Players.LocalPlayer.Character
                    local hrp = char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart)
                    if hrp then
                        hrp.CFrame = CFrame.new(livePos + Vector3.new(0, yOffset or 3, 0))
                        Utils.Notify("Teleport", notifyMsg, 3)
                    end
                end)
            end)
        end
    end

    local function addInfoCard(text, bgColor, textColor)
        itemCount = itemCount + 1
        local itemFrame = Instance.new("Frame")
        itemFrame.Size = UDim2.new(1, 0, 0, 40)
        itemFrame.BackgroundColor3 = bgColor
        itemFrame.BorderSizePixel = 0
        itemFrame.LayoutOrder = itemCount
        itemFrame.Parent = container
        Instance.new("UICorner", itemFrame).CornerRadius = UDim.new(0, 6)

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -16, 1, 0)
        title.Position = UDim2.new(0, 8, 0, 0)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.Text = text
        title.TextColor3 = textColor
        title.TextSize = 11
        title.TextWrapped = true
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = itemFrame
    end

    for _, fruit in ipairs(scanResult.Fruits or {}) do
        local priceText = (Utils and Utils.FormatNumber and fruit.Price)
            and (" • $" .. Utils.FormatNumber(fruit.Price)) or ""
        addTeleportCard(
            "🍇 " .. fruit.Name,
            fruit.RarityName .. priceText .. " | " .. tostring(fruit.Distance or 0) .. "m",
            "TP Fruit ⚡", C_ACCENT, fruit.Instance, fruit.Position, 3, "Teleported to " .. fruit.Name .. "!", false
        )
    end

    for _, boss in ipairs(scanResult.Bosses or {}) do
        addTeleportCard(
            "👑 " .. boss.Name,
            "Type: " .. boss.Type .. " | HP: " .. tostring(boss.HealthPercent) .. "% | " .. tostring(boss.Distance or 0) .. "m",
            "TP Boss ⚔️", Color3.fromRGB(155, 89, 182), boss.Instance, boss.Position, 10, "Teleported to " .. boss.Name .. "!", true
        )
    end

    if scanResult.Mirage and scanResult.Mirage.Found then
        local name = scanResult.Mirage.Name or "Mirage Island"
        local distTxt = (scanResult.Mirage.Distance and scanResult.Mirage.Distance > 0)
            and (" | " .. tostring(scanResult.Mirage.Distance) .. "m") or ""
        if scanResult.Mirage.Position or scanResult.Mirage.Instance then
            local tpColor = (scanResult.Mirage.Type == "Kitsune")
                and Color3.fromRGB(41, 128, 185)
                or Color3.fromRGB(0, 168, 168)
            addTeleportCard(
                "🏝️ " .. name,
                "Event island active" .. distTxt,
                "TP Island 🏝️", tpColor, scanResult.Mirage.Instance, scanResult.Mirage.Position, 35, "Teleported to " .. name .. "!", false
            )
        else
            addInfoCard("🏝️ " .. name .. " is active in this server!", Color3.fromRGB(20, 45, 50), Color3.fromRGB(0, 255, 240))
        end
    end

    if scanResult.FullMoon and scanResult.FullMoon.IsFullMoon then
        addInfoCard("🌕 " .. (scanResult.FullMoon.Description or "Full Moon Active!"), Color3.fromRGB(50, 45, 20), Color3.fromRGB(255, 215, 0))
    end

    if scanResult.SwordDealer and scanResult.SwordDealer.Found then
        local distTxt = (scanResult.SwordDealer.Distance and scanResult.SwordDealer.Distance > 0)
            and (" | " .. tostring(scanResult.SwordDealer.Distance) .. "m") or ""
        addTeleportCard(
            "🗡️ Legendary Sword Dealer",
            "Sea 2 • Saishi / Oroshi / Shizu" .. distTxt,
            "TP Dealer ⚔️", Color3.fromRGB(26, 188, 156), scanResult.SwordDealer.Instance, scanResult.SwordDealer.Location, 5, "Teleported to Legendary Sword Dealer!", false
        )
    end

    if scanResult.EliteProgress then
        addInfoCard("📌 Elite Hunter Progress: " .. tostring(scanResult.EliteProgress), Color3.fromRGB(32, 30, 48), C_TEXT)
    end

    if itemCount == 0 then
        addInfoCard("No matching targets in this server.", C_CARD, C_TEXT_MUTED)
    end
end

local skippedFruitJobId = nil
local skippedFruitKeys = {}

local function normalizeFruitKey(rawName)
    local s = string.lower(tostring(rawName or ""))
    s = s:gsub("%s*fruit$", "")
    s = s:gsub("%s+", "")
    local dashPos = string.find(s, "-", 1, true)
    if dashPos then
        s = string.sub(s, 1, dashPos - 1)
    end
    return s
end

local function isFruitToolObj(inst)
    if not inst or not inst:IsA("Tool") then return false end
    local orig = inst:GetAttribute("OriginalName")
    if type(orig) == "string" and orig ~= "" then return true end
    return string.find(string.lower(tostring(inst.Name or "")), "fruit", 1, true) ~= nil
end

local function snapshotFruitTools()
    local map = {}
    local lp = Players.LocalPlayer
    if not lp then return map end
    for _, container in ipairs({ lp:FindFirstChildOfClass("Backpack"), lp.Character }) do
        if container then
            for _, child in ipairs(container:GetChildren()) do
                if isFruitToolObj(child) then map[child] = true end
            end
        end
    end
    return map
end

local function findNewFruitTool(beforeMap)
    local lp = Players.LocalPlayer
    if not lp then return nil end
    for _, container in ipairs({ lp:FindFirstChildOfClass("Backpack"), lp.Character }) do
        if container then
            for _, child in ipairs(container:GetChildren()) do
                if isFruitToolObj(child) and not beforeMap[child] then return child end
            end
        end
    end
    return nil
end

local function isFruitToolHeld(tool)
    local lp = Players.LocalPlayer
    if not (lp and tool and tool.Parent) then return false end
    return tool.Parent == lp.Character or tool.Parent == lp:FindFirstChildOfClass("Backpack")
end

local function tryStorePickedFruit(tool, Config)
    if not (tool and tool:IsA("Tool")) then return "missing", nil end
    local origName = tool:GetAttribute("OriginalName")
    if type(origName) ~= "string" or origName == "" then
        local base = tostring(tool.Name or ""):gsub("%s*Fruit$", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if base == "" then return "missing", tool.Name end
        origName = base .. "-" .. base
    end

    local rs = game:GetService("ReplicatedStorage")
    local remotes = rs:FindFirstChild("Remotes")
    local commF = remotes and remotes:FindFirstChild("CommF_")
    if not commF then return "full", origName end

    local retries = math.max(1, math.floor(tonumber(Config.MaxStoreRetries) or 2))
    local retryDelay = math.max(0.05, tonumber(Config.StoreRetryDelay) or 0.3)

    for _ = 1, retries do
        if not isFruitToolHeld(tool) then
            return "stored", origName
        end
        local ok, res = pcall(function()
            return commF:InvokeServer("StoreFruit", origName, tool)
        end)
        task.wait(retryDelay)
        local char = Players.LocalPlayer and Players.LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if (ok and res == true) or (hum and hum.Health > 0 and not isFruitToolHeld(tool)) then
            return "stored", origName
        end
    end
    return "full", origName
end

function UI.HandleScanResults(scanResult, Config, Constants, Utils, Notifier)
    if not scanResult then return end

    local jobId = tostring(game.JobId or "")
    if skippedFruitJobId ~= jobId then
        skippedFruitJobId = jobId
        table.clear(skippedFruitKeys)
    end

    local fruits = scanResult.Fruits or {}
    local skipFull = (Config.SkipFullFruit ~= false)
    local allSkipped = (#fruits > 0)
    local collectedAny = false

    for _, fruit in ipairs(fruits) do
        local fKey = normalizeFruitKey(fruit.OriginalName or fruit.Name or (fruit.Instance and fruit.Instance.Name))
        local alreadySkipped = (fKey ~= "" and skippedFruitKeys[fKey] == true)

        if not alreadySkipped then
            Notifier.NotifyFruit(fruit, Config, Constants, Utils)
            local handledAsSkipped = false

            if Config.AutoTeleport then
                local livePos = resolveLiveTargetPosition(fruit.Instance, fruit.Position, Utils, false)
                if livePos then
                    local beforeTools = snapshotFruitTools()
                    local ok = pcall(function()
                        local char = Players.LocalPlayer.Character
                        local hrp = char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart)
                        if hrp then
                            hrp.CFrame = CFrame.new(livePos + Vector3.new(0, 3, 0))
                        end
                    end)
                    if ok and Config.AutoStoreFruit ~= false then
                        task.wait(0.35)
                        local picked = findNewFruitTool(beforeTools)
                        if picked then
                            local status, storedName = tryStorePickedFruit(picked, Config)
                            if status == "stored" then
                                collectedAny = true
                                if Utils and Utils.Notify then
                                    Utils.Notify("Fruit Stored", "Stored: " .. tostring(storedName), 4)
                                end
                            elseif status == "full" then
                                if Config.FullStorageAction == "Stop" then
                                    scanResult.StopReason = "full_storage"
                                    scanResult.HasTarget = true
                                    return
                                elseif skipFull then
                                    if fKey ~= "" then skippedFruitKeys[fKey] = true end
                                    handledAsSkipped = true
                                    if Utils and Utils.Notify then
                                        Utils.Notify("Storage Full - Skip", "Skipped " .. tostring(storedName) .. " (tidak di-drop), lanjut hop.", 4)
                                    end
                                end
                            end
                        end
                    elseif ok then
                        collectedAny = true
                    end
                end
            end

            if not handledAsSkipped then
                allSkipped = false
            end
        end
    end

    local hasOtherTargets = (#(scanResult.Bosses or {}) > 0)
        or (scanResult.Mirage and scanResult.Mirage.Found == true)
        or (scanResult.FullMoon and scanResult.FullMoon.IsFullMoon == true)
        or (scanResult.SwordDealer and scanResult.SwordDealer.Found == true)

    -- Jika semua buah di server sudah di-skip karena storage full (atau sudah berhasil disimpan semua) dan tidak ada target lain,
    -- turunkan HasTarget agar StartAutoHop langsung hop pakai EmptyServerHopDelay (0.15s) tanpa nyangkut di AutoStayOnFind.
    if Config.AutoTeleport and #fruits > 0 and not hasOtherTargets and ((skipFull and allSkipped) or (collectedAny and not allSkipped and Config.AutoStoreFruit ~= false)) then
        if skipFull and allSkipped then
            scanResult.HasTarget = false
            scanResult.AllFruitsSkipped = true
        end
    end

    for _, boss in ipairs(scanResult.Bosses or {}) do
        Notifier.NotifyBoss(boss, Config, Constants, Utils)
    end

    if scanResult.Mirage and scanResult.Mirage.Found then
        Notifier.NotifyMirage(scanResult.Mirage, Config, Constants, Utils)
    end

    if scanResult.FullMoon and scanResult.FullMoon.IsFullMoon then
        Notifier.NotifyFullMoon(scanResult.FullMoon, Config, Constants, Utils)
    end

    if scanResult.SwordDealer and scanResult.SwordDealer.Found then
        Notifier.NotifySwordDealer(scanResult.SwordDealer, Config, Constants, Utils)
    end
end

return UI
