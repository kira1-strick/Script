--[[
    Blox Fruits UI Module - Redz Hub Style (Delta Mobile v2.6.4 Optimized)
    - Enlarged mobile-first layout: Large 540x352 (default) <-> Compact 448x298 toggle
    - Animated sliding pill toggles (entire row tappable for thumbs)
    - Segmented toggle bars + Expandable dropdown (Auto Pick Team: Off / Marines / Pirates)
    - Live __ServerBrowser telemetry card + Refresh Pool + Hop/Stop button
    - Floating 56x56 button with live AutoHop indicator dot
    - Full connection tracking & clean Destroy() (0 ghost listeners on re-execute)
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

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
        local target = parent:FindFirstChild(GUI_NAME)
        while target and guard < 8 do
            guard = guard + 1
            pcall(function() target:Destroy() end)
            target = parent:FindFirstChild(GUI_NAME)
        end

        local floatGuard = 0
        local floatLeftover = parent:FindFirstChild("DeltaFloatBtn")
        while floatLeftover and floatGuard < 8 do
            floatGuard = floatGuard + 1
            pcall(function() floatLeftover:Destroy() end)
            floatLeftover = parent:FindFirstChild("DeltaFloatBtn")
        end
    end
end

local LIVE_C_CARD = Color3.fromRGB(26, 29, 40)
local LIVE_C_STROKE = Color3.fromRGB(43, 47, 64)
local LIVE_C_TEXT = Color3.fromRGB(242, 244, 248)
local LIVE_C_TEXT_MUTED = Color3.fromRGB(150, 157, 174)
local LIVE_C_ACCENT = Color3.fromRGB(255, 51, 85)
local LIVE_C_WHITE = Color3.fromRGB(255, 255, 255)
local LIVE_C_BOSS = Color3.fromRGB(155, 89, 182)
local LIVE_C_KITSUNE = Color3.fromRGB(41, 128, 185)
local LIVE_C_MIRAGE = Color3.fromRGB(0, 168, 168)
local LIVE_C_MIRAGE_BG = Color3.fromRGB(20, 45, 50)
local LIVE_C_MIRAGE_TXT = Color3.fromRGB(0, 255, 240)
local LIVE_C_MOON_BG = Color3.fromRGB(50, 45, 20)
local LIVE_C_MOON_TXT = Color3.fromRGB(255, 215, 0)
local LIVE_C_DEALER = Color3.fromRGB(26, 188, 156)
local LIVE_C_ELITE_BG = Color3.fromRGB(32, 30, 48)
local TOGGLE_TWEEN_INFO = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local DROPDOWN_TWEEN_INFO = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local DROPDOWN_OPEN_STROKE = Color3.fromRGB(72, 78, 102)

local resultConnections = {}
local tpCardPool = {}
local infoCardPool = {}
local poolContainer = nil

local function clearResultConnections()
    for _, conn in ipairs(resultConnections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(resultConnections)
    for _, slot in ipairs(tpCardPool) do
        slot.Payload = nil
        if slot.Conn then
            pcall(function() slot.Conn:Disconnect() end)
            slot.Conn = nil
        end
    end
    table.clear(tpCardPool)
    table.clear(infoCardPool)
    poolContainer = nil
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

local function addStroke(inst, color, thickness)
    local stroke = Instance.new("UIStroke")
    stroke.Color = color
    stroke.Thickness = thickness or 1
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = inst
    return stroke
end

function UI.Create(Config, Constants, Utils, Detector, Hop, Notifier, onUnload)
    UI.DestroyOldGuis()
    clearResultConnections()

    if Config.LargeUI == nil then
        Config.LargeUI = true
    end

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

    local C_BG = Color3.fromRGB(16, 17, 23)
    local C_TOPBAR = Color3.fromRGB(22, 24, 33)
    local C_CARD = Color3.fromRGB(26, 29, 40)
    local C_CARD_DARK = Color3.fromRGB(20, 22, 30)
    local C_STROKE = Color3.fromRGB(43, 47, 64)
    local C_ACCENT = Color3.fromRGB(255, 51, 85)
    local C_TEXT = Color3.fromRGB(242, 244, 248)
    local C_TEXT_MUTED = Color3.fromRGB(150, 157, 174)
    local C_GREEN = Color3.fromRGB(46, 204, 113)
    local C_AMBER = Color3.fromRGB(241, 196, 15)
    local C_RED = Color3.fromRGB(231, 76, 60)
    local C_GRAY = Color3.fromRGB(54, 60, 79)
    local C_BTN_SEC = Color3.fromRGB(42, 47, 64)

    local function computeWindowMetrics(isLarge)
        local vp = Utils.GetViewport()
        local baseW = isLarge and 540 or 448
        local baseH = isLarge and 352 or 298
        local scale = 1
        if vp.X > 40 and vp.Y > 40 then
            scale = math.min(1.06, (vp.X - 18) / baseW, (vp.Y - 18) / baseH)
        end
        if scale < 0.68 then scale = 0.68 end
        local w = math.floor(baseW * scale)
        local h = math.floor(baseH * scale)
        local sx = math.max(8, math.floor((vp.X - w) / 2))
        local sy = math.max(8, math.floor((vp.Y - h) / 2))
        return w, h, sx, sy, scale
    end

    local WIN_W, WIN_H, startX, startY = computeWindowMetrics(Config.LargeUI ~= false)

    -- 1. Floating Toggle Button (56x56 + AutoHop status dot)
    local FloatButton = Instance.new("ImageButton")
    FloatButton.Name = "DeltaFloatBtn"
    FloatButton.Size = UDim2.new(0, 56, 0, 56)
    FloatButton.Position = UDim2.new(0, 14, 0.35, 0)
    FloatButton.BackgroundColor3 = C_BG
    FloatButton.BorderSizePixel = 0
    FloatButton.AutoButtonColor = false
    FloatButton.Active = true
    FloatButton.ZIndex = 1000
    FloatButton.Parent = ScreenGui
    Instance.new("UICorner", FloatButton).CornerRadius = UDim.new(0, 28)
    addStroke(FloatButton, C_ACCENT, 2)

    local FloatIcon = Instance.new("TextLabel")
    FloatIcon.Name = "Icon"
    FloatIcon.Size = UDim2.new(1, 0, 1, 0)
    FloatIcon.BackgroundTransparency = 1
    FloatIcon.Font = Enum.Font.GothamBold
    FloatIcon.Text = "🍎"
    FloatIcon.TextSize = 27
    FloatIcon.TextColor3 = Color3.fromRGB(255, 255, 255)
    FloatIcon.ZIndex = 1001
    FloatIcon.Parent = FloatButton

    local FloatStatusDot = Instance.new("Frame")
    FloatStatusDot.Name = "StatusDot"
    FloatStatusDot.Size = UDim2.new(0, 14, 0, 14)
    FloatStatusDot.Position = UDim2.new(1, -13, 1, -13)
    FloatStatusDot.BackgroundColor3 = Config.AutoHop and C_GREEN or C_GRAY
    FloatStatusDot.BorderSizePixel = 0
    FloatStatusDot.ZIndex = 1002
    FloatStatusDot.Parent = FloatButton
    Instance.new("UICorner", FloatStatusDot).CornerRadius = UDim.new(1, 0)
    addStroke(FloatStatusDot, C_BG, 2)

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
    Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 12)
    addStroke(MainFrame, C_STROKE, 1.5)

    -- TopBar (42px)
    local TopBar = Instance.new("Frame")
    TopBar.Name = "TopBar"
    TopBar.Size = UDim2.new(1, 0, 0, 42)
    TopBar.BackgroundColor3 = C_TOPBAR
    TopBar.BorderSizePixel = 0
    TopBar.Active = true
    TopBar.Parent = MainFrame
    Instance.new("UICorner", TopBar).CornerRadius = UDim.new(0, 12)

    local TopBarBottomFill = Instance.new("Frame")
    TopBarBottomFill.Size = UDim2.new(1, 0, 0, 10)
    TopBarBottomFill.Position = UDim2.new(0, 0, 1, -10)
    TopBarBottomFill.BackgroundColor3 = C_TOPBAR
    TopBarBottomFill.BorderSizePixel = 0
    TopBarBottomFill.Parent = TopBar

    local TopDivider = Instance.new("Frame")
    TopDivider.Size = UDim2.new(1, 0, 0, 1)
    TopDivider.Position = UDim2.new(0, 0, 1, -1)
    TopDivider.BackgroundColor3 = C_STROKE
    TopDivider.BorderSizePixel = 0
    TopDivider.Parent = TopBar

    local mainDrag = Utils.MakeDraggable(TopBar, MainFrame, true)

    local TitleDot = Instance.new("Frame")
    TitleDot.Size = UDim2.new(0, 9, 0, 9)
    TitleDot.Position = UDim2.new(0, 12, 0.5, -4)
    TitleDot.BackgroundColor3 = C_ACCENT
    TitleDot.BorderSizePixel = 0
    TitleDot.Parent = TopBar
    Instance.new("UICorner", TitleDot).CornerRadius = UDim.new(1, 0)

    local Title = Instance.new("TextLabel")
    Title.Size = UDim2.new(1, -148, 1, 0)
    Title.Position = UDim2.new(0, 28, 0, 0)
    Title.BackgroundTransparency = 1
    Title.Font = Enum.Font.GothamBold
    Title.Text = "REDZ STYLE • BLOX FRUITS v2.6.4"
    Title.TextColor3 = C_TEXT
    Title.TextSize = 13
    Title.TextTruncate = Enum.TextTruncate.AtEnd
    Title.TextXAlignment = Enum.TextXAlignment.Left
    Title.Parent = TopBar

    local SizeBtn = Instance.new("TextButton")
    SizeBtn.Size = UDim2.new(0, 38, 0, 28)
    SizeBtn.Position = UDim2.new(1, -112, 0.5, -14)
    SizeBtn.BackgroundColor3 = Color3.fromRGB(35, 39, 54)
    SizeBtn.BorderSizePixel = 0
    SizeBtn.Font = Enum.Font.GothamBold
    SizeBtn.Text = (Config.LargeUI ~= false) and "⤡ M" or "⤢ L"
    SizeBtn.TextColor3 = C_TEXT
    SizeBtn.TextSize = 11
    SizeBtn.Parent = TopBar
    Instance.new("UICorner", SizeBtn).CornerRadius = UDim.new(0, 7)

    local MinBtn = Instance.new("TextButton")
    MinBtn.Size = UDim2.new(0, 30, 0, 28)
    MinBtn.Position = UDim2.new(1, -70, 0.5, -14)
    MinBtn.BackgroundColor3 = Color3.fromRGB(35, 39, 54)
    MinBtn.BorderSizePixel = 0
    MinBtn.Font = Enum.Font.GothamBold
    MinBtn.Text = "—"
    MinBtn.TextColor3 = C_TEXT_MUTED
    MinBtn.TextSize = 13
    MinBtn.Parent = TopBar
    Instance.new("UICorner", MinBtn).CornerRadius = UDim.new(0, 7)

    local CloseBtn = Instance.new("TextButton")
    CloseBtn.Size = UDim2.new(0, 30, 0, 28)
    CloseBtn.Position = UDim2.new(1, -36, 0.5, -14)
    CloseBtn.BackgroundColor3 = Color3.fromRGB(48, 30, 38)
    CloseBtn.BorderSizePixel = 0
    CloseBtn.Font = Enum.Font.GothamBold
    CloseBtn.Text = "✕"
    CloseBtn.TextColor3 = C_ACCENT
    CloseBtn.TextSize = 13
    CloseBtn.Parent = TopBar
    Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 7)

    local function hideToFloat()
        MainFrame.Visible = false
        Utils.Notify("Delta Blox Fruits", "UI disembunyikan. Tap 🍎 untuk membuka lagi.", 3)
    end
    trackConn(MinBtn.MouseButton1Click:Connect(hideToFloat))
    trackConn(CloseBtn.MouseButton1Click:Connect(hideToFloat))

    trackConn(FloatButton.MouseButton1Click:Connect(function()
        if floatDrag.WasDragged then
            floatDrag.WasDragged = false
            return
        end
        MainFrame.Visible = not MainFrame.Visible
    end))

    -- Status / InfoBar (28px)
    local InfoBar = Instance.new("Frame")
    InfoBar.Size = UDim2.new(1, -20, 0, 28)
    InfoBar.Position = UDim2.new(0, 10, 0, 48)
    InfoBar.BackgroundColor3 = C_CARD_DARK
    InfoBar.BorderSizePixel = 0
    InfoBar.Parent = MainFrame
    Instance.new("UICorner", InfoBar).CornerRadius = UDim.new(0, 7)
    addStroke(InfoBar, C_STROKE, 1)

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

    local lastInfoText = nil
    local function refreshInfoBar()
        local cap = Utils.GetMaxPlayers and Utils.GetMaxPlayers() or 12
        local poolInfo = ""
        if Hop and Hop.GetStatus then
            local st = Hop.GetStatus()
            local total = st.BrowserCount or st.PoolCount or 0
            if total > 0 then
                poolInfo = string.format(" | 🌐 %d srv (%d cocok)", total, st.EligibleCount or 0)
            end
        end
        local nextText = string.format("🌊 Sea %d | 👥 %d/%d | 🆔 %s%s",
            Utils.GetCurrentSea(), #Players:GetPlayers(), cap, string.sub(tostring(game.JobId), 1, 8), poolInfo)
        if nextText ~= lastInfoText then
            lastInfoText = nextText
            InfoText.Text = nextText
        end
    end
    refreshInfoBar()

    trackConn(Players.PlayerAdded:Connect(refreshInfoBar))
    trackConn(Players.PlayerRemoving:Connect(function()
        task.defer(refreshInfoBar)
    end))

    local SIDEBAR_W = math.max(92, math.min(130, math.floor(WIN_W * 0.23)))

    local TabContainer = Instance.new("Frame")
    TabContainer.Size = UDim2.new(0, SIDEBAR_W, 1, -90)
    TabContainer.Position = UDim2.new(0, 10, 0, 82)
    TabContainer.BackgroundColor3 = C_TOPBAR
    TabContainer.BorderSizePixel = 0
    TabContainer.Parent = MainFrame
    Instance.new("UICorner", TabContainer).CornerRadius = UDim.new(0, 8)
    addStroke(TabContainer, C_STROKE, 1)

    local ContentContainer = Instance.new("Frame")
    ContentContainer.Size = UDim2.new(1, -(SIDEBAR_W + 26), 1, -90)
    ContentContainer.Position = UDim2.new(0, SIDEBAR_W + 16, 0, 82)
    ContentContainer.BackgroundTransparency = 1
    ContentContainer.Parent = MainFrame

    local tabButtons = {}
    local pageOrderCounter = {}

    local function nextOrder(page)
        local n = (pageOrderCounter[page] or 0) + 1
        pageOrderCounter[page] = n
        return n
    end

    local function createTab(id)
        local page = Instance.new("ScrollingFrame")
        page.Name = id .. "Page"
        page.Size = UDim2.new(1, 0, 1, 0)
        page.BackgroundTransparency = 1
        page.BorderSizePixel = 0
        page.ScrollBarThickness = 5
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
        padding.PaddingBottom = UDim.new(0, 12)
        padding.PaddingRight = UDim.new(0, 6)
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

    local currentActiveTabId = nil
    local TAB_INACTIVE_BG = Color3.fromRGB(28, 31, 42)
    local TAB_ACTIVE_TXT = Color3.fromRGB(255, 255, 255)
    local function switchTab(activeId)
        if currentActiveTabId == activeId then return end
        currentActiveTabId = activeId
        for _, item in ipairs(tabList) do
            local isActive = (item.id == activeId)
            if item.page.Visible ~= isActive then
                item.page.Visible = isActive
            end
            local btn = tabButtons[item.id]
            if btn then
                local nextBg = isActive and C_ACCENT or TAB_INACTIVE_BG
                local nextTxt = isActive and TAB_ACTIVE_TXT or C_TEXT_MUTED
                if btn.BackgroundColor3 ~= nextBg then btn.BackgroundColor3 = nextBg end
                if btn.TextColor3 ~= nextTxt then btn.TextColor3 = nextTxt end
            end
        end
    end

    local tabLayout = Instance.new("UIListLayout")
    tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
    tabLayout.Padding = UDim.new(0, 5)
    tabLayout.Parent = TabContainer

    local tabPad = Instance.new("UIPadding")
    tabPad.PaddingTop = UDim.new(0, 7)
    tabPad.PaddingLeft = UDim.new(0, 7)
    tabPad.PaddingRight = UDim.new(0, 7)
    tabPad.Parent = TabContainer

    for idx, item in ipairs(tabList) do
        local btn = Instance.new("TextButton")
        btn.Name = item.id .. "Btn"
        btn.LayoutOrder = idx
        btn.Size = UDim2.new(1, 0, 0, 38)
        btn.BackgroundColor3 = (idx == 1) and C_ACCENT or Color3.fromRGB(28, 31, 42)
        btn.BorderSizePixel = 0
        btn.Font = Enum.Font.GothamBold
        btn.Text = item.label
        btn.TextColor3 = (idx == 1) and Color3.fromRGB(255, 255, 255) or C_TEXT_MUTED
        btn.TextSize = 12
        btn.TextTruncate = Enum.TextTruncate.AtEnd
        btn.Parent = TabContainer
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)

        tabButtons[item.id] = btn
        trackConn(btn.MouseButton1Click:Connect(function()
            switchTab(item.id)
        end))
    end

    -- ==========================================
    -- UI COMPONENT HELPERS
    -- ==========================================
    local function createSectionHeader(parentPage, text)
        local lbl = Instance.new("TextLabel")
        lbl.LayoutOrder = nextOrder(parentPage)
        lbl.Size = UDim2.new(1, 0, 0, 18)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.GothamBold
        lbl.Text = text
        lbl.TextColor3 = C_ACCENT
        lbl.TextSize = 10
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = parentPage
        return lbl
    end

    local function createToggle(parentPage, text, subText, defaultVal, callback)
        local hasSub = (type(subText) == "string" and subText ~= "")
        local rowH = hasSub and 46 or 38

        local frame = Instance.new("TextButton")
        frame.LayoutOrder = nextOrder(parentPage)
        frame.Size = UDim2.new(1, 0, 0, rowH)
        frame.BackgroundColor3 = C_CARD
        frame.BorderSizePixel = 0
        frame.AutoButtonColor = false
        frame.Text = ""
        frame.Parent = parentPage
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
        local rowStroke = addStroke(frame, C_STROKE, 1)

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -68, 0, 18)
        label.Position = hasSub and UDim2.new(0, 11, 0, 6) or UDim2.new(0, 11, 0.5, -9)
        label.BackgroundTransparency = 1
        label.Font = Enum.Font.GothamMedium
        label.Text = text
        label.TextColor3 = C_TEXT
        label.TextSize = 12
        label.TextTruncate = Enum.TextTruncate.AtEnd
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Parent = frame

        if hasSub then
            local sub = Instance.new("TextLabel")
            sub.Size = UDim2.new(1, -68, 0, 14)
            sub.Position = UDim2.new(0, 11, 0, 25)
            sub.BackgroundTransparency = 1
            sub.Font = Enum.Font.Gotham
            sub.Text = subText
            sub.TextColor3 = C_TEXT_MUTED
            sub.TextSize = 10
            sub.TextTruncate = Enum.TextTruncate.AtEnd
            sub.TextXAlignment = Enum.TextXAlignment.Left
            sub.Parent = frame
        end

        local track = Instance.new("Frame")
        track.Size = UDim2.new(0, 48, 0, 24)
        track.Position = UDim2.new(1, -58, 0.5, -12)
        track.BackgroundColor3 = defaultVal and C_GREEN or C_GRAY
        track.BorderSizePixel = 0
        track.Parent = frame
        Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

        local knob = Instance.new("Frame")
        knob.Size = UDim2.new(0, 18, 0, 18)
        knob.Position = defaultVal and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9)
        knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        knob.BorderSizePixel = 0
        knob.Parent = track
        Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

        local state = (defaultVal == true)
        local visualInitialized = false
        local TOGGLE_ACTIVE_STROKE = Color3.fromRGB(46, 120, 82)
        local TOGGLE_ON_POS = UDim2.new(1, -21, 0.5, -9)
        local TOGGLE_OFF_POS = UDim2.new(0, 3, 0.5, -9)
        local function setVisual(newVal, instant)
            local nextState = (newVal == true)
            if visualInitialized and state == nextState then return end
            visualInitialized = true
            state = nextState
            local targetTrack = state and C_GREEN or C_GRAY
            local targetPos = state and TOGGLE_ON_POS or TOGGLE_OFF_POS
            local nextStroke = state and TOGGLE_ACTIVE_STROKE or C_STROKE
            if rowStroke.Color ~= nextStroke then rowStroke.Color = nextStroke end
            if instant then
                track.BackgroundColor3 = targetTrack
                knob.Position = targetPos
            else
                local ok = pcall(function()
                    TweenService:Create(track, TOGGLE_TWEEN_INFO, { BackgroundColor3 = targetTrack }):Play()
                    TweenService:Create(knob, TOGGLE_TWEEN_INFO, { Position = targetPos }):Play()
                end)
                if not ok then
                    track.BackgroundColor3 = targetTrack
                    knob.Position = targetPos
                end
            end
        end

        setVisual(state, true)

        trackConn(frame.MouseButton1Click:Connect(function()
            setVisual(not state, false)
            if callback then callback(state) end
        end))

        return frame, function(v) setVisual(v, false) end
    end

    local function createSegmented(parentPage, titleText, options, initialVal, onSelect)
        local container = Instance.new("Frame")
        container.LayoutOrder = nextOrder(parentPage)
        container.Size = UDim2.new(1, 0, 0, 56)
        container.BackgroundColor3 = C_CARD
        container.BorderSizePixel = 0
        container.Parent = parentPage
        Instance.new("UICorner", container).CornerRadius = UDim.new(0, 8)
        addStroke(container, C_STROKE, 1)

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -20, 0, 16)
        lbl.Position = UDim2.new(0, 10, 0, 5)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.GothamMedium
        lbl.Text = titleText
        lbl.TextColor3 = C_TEXT_MUTED
        lbl.TextSize = 10
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = container

        local bar = Instance.new("Frame")
        bar.Size = UDim2.new(1, -16, 0, 28)
        bar.Position = UDim2.new(0, 8, 0, 22)
        bar.BackgroundColor3 = C_CARD_DARK
        bar.BorderSizePixel = 0
        bar.Parent = container
        Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 6)

        local grid = Instance.new("UIListLayout")
        grid.FillDirection = Enum.FillDirection.Horizontal
        grid.SortOrder = Enum.SortOrder.LayoutOrder
        grid.Padding = UDim.new(0, 3)
        grid.Parent = bar

        local pad = Instance.new("UIPadding")
        pad.PaddingLeft = UDim.new(0, 3)
        pad.PaddingRight = UDim.new(0, 3)
        pad.PaddingTop = UDim.new(0, 3)
        pad.PaddingBottom = UDim.new(0, 3)
        pad.Parent = bar

        local btns = {}
        local count = #options
        local lastSegVal = nil
        local SEG_IDLE_BG = Color3.fromRGB(30, 33, 45)
        local SEG_ACTIVE_TXT = Color3.fromRGB(255, 255, 255)
        local function paint(activeVal)
            if lastSegVal == activeVal then return end
            lastSegVal = activeVal
            for _, opt in ipairs(options) do
                local b = btns[opt.value]
                if b then
                    local active = (opt.value == activeVal)
                    local nextBg = active and (opt.color or C_ACCENT) or SEG_IDLE_BG
                    local nextTxt = active and SEG_ACTIVE_TXT or C_TEXT_MUTED
                    local nextFont = active and Enum.Font.GothamBold or Enum.Font.GothamMedium
                    if b.BackgroundColor3 ~= nextBg then b.BackgroundColor3 = nextBg end
                    if b.TextColor3 ~= nextTxt then b.TextColor3 = nextTxt end
                    if b.Font ~= nextFont then b.Font = nextFont end
                end
            end
        end

        for i, opt in ipairs(options) do
            local b = Instance.new("TextButton")
            b.LayoutOrder = i
            b.Size = UDim2.new(1 / count, -3, 1, 0)
            b.BackgroundColor3 = Color3.fromRGB(30, 33, 45)
            b.BorderSizePixel = 0
            b.Text = opt.label
            b.TextSize = 11
            b.TextTruncate = Enum.TextTruncate.AtEnd
            b.Parent = bar
            Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
            btns[opt.value] = b

            trackConn(b.MouseButton1Click:Connect(function()
                paint(opt.value)
                if onSelect then onSelect(opt.value) end
            end))
        end

        paint(initialVal)
        return container, paint
    end

    local function createDropdown(parentPage, titleText, options, initialVal, onSelect)
        local CLOSED_H = 58
        local OPT_H = 30
        local OPT_GAP = 4
        local listH = (#options * OPT_H) + (math.max(0, #options - 1) * OPT_GAP)
        local OPEN_H = CLOSED_H + listH + 8

        local container = Instance.new("Frame")
        container.LayoutOrder = nextOrder(parentPage)
        container.Size = UDim2.new(1, 0, 0, CLOSED_H)
        container.BackgroundColor3 = C_CARD
        container.BorderSizePixel = 0
        container.ClipsDescendants = true
        container.Parent = parentPage
        Instance.new("UICorner", container).CornerRadius = UDim.new(0, 8)
        local cardStroke = addStroke(container, C_STROKE, 1)

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -20, 0, 16)
        lbl.Position = UDim2.new(0, 10, 0, 5)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.GothamMedium
        lbl.Text = titleText
        lbl.TextColor3 = C_TEXT_MUTED
        lbl.TextSize = 10
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = container

        local headerBtn = Instance.new("TextButton")
        headerBtn.Size = UDim2.new(1, -16, 0, 30)
        headerBtn.Position = UDim2.new(0, 8, 0, 22)
        headerBtn.BackgroundColor3 = C_CARD_DARK
        headerBtn.BorderSizePixel = 0
        headerBtn.AutoButtonColor = false
        headerBtn.Text = ""
        headerBtn.Parent = container
        Instance.new("UICorner", headerBtn).CornerRadius = UDim.new(0, 6)
        local headerStroke = addStroke(headerBtn, C_STROKE, 1)

        local dot = Instance.new("Frame")
        dot.Size = UDim2.new(0, 8, 0, 8)
        dot.Position = UDim2.new(0, 10, 0.5, -4)
        dot.BackgroundColor3 = C_GRAY
        dot.BorderSizePixel = 0
        dot.Parent = headerBtn
        Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)

        local selectedLbl = Instance.new("TextLabel")
        selectedLbl.Size = UDim2.new(1, -50, 1, 0)
        selectedLbl.Position = UDim2.new(0, 24, 0, 0)
        selectedLbl.BackgroundTransparency = 1
        selectedLbl.Font = Enum.Font.GothamBold
        selectedLbl.Text = ""
        selectedLbl.TextColor3 = C_TEXT
        selectedLbl.TextSize = 11
        selectedLbl.TextTruncate = Enum.TextTruncate.AtEnd
        selectedLbl.TextXAlignment = Enum.TextXAlignment.Left
        selectedLbl.Parent = headerBtn

        local arrowLbl = Instance.new("TextLabel")
        arrowLbl.Size = UDim2.new(0, 22, 1, 0)
        arrowLbl.Position = UDim2.new(1, -26, 0, 0)
        arrowLbl.BackgroundTransparency = 1
        arrowLbl.Font = Enum.Font.GothamBold
        arrowLbl.Text = "▾"
        arrowLbl.TextColor3 = C_TEXT_MUTED
        arrowLbl.TextSize = 12
        arrowLbl.Parent = headerBtn

        local listFrame = Instance.new("Frame")
        listFrame.Size = UDim2.new(1, -16, 0, listH)
        listFrame.Position = UDim2.new(0, 8, 0, 56)
        listFrame.BackgroundTransparency = 1
        listFrame.Visible = false
        listFrame.Parent = container

        local listLayout = Instance.new("UIListLayout")
        listLayout.SortOrder = Enum.SortOrder.LayoutOrder
        listLayout.Padding = UDim.new(0, OPT_GAP)
        listLayout.Parent = listFrame

        local optRows = {}
        local optByVal = {}
        local isOpen = false
        local openToken = 0
        local currentVal = initialVal

        local function setOpen(openState, instant)
            isOpen = (openState == true)
            openToken = openToken + 1
            local myToken = openToken
            arrowLbl.Text = isOpen and "▴" or "▾"
            headerStroke.Color = isOpen and C_ACCENT or C_STROKE
            cardStroke.Color = isOpen and DROPDOWN_OPEN_STROKE or C_STROKE

            local targetSize = UDim2.new(1, 0, 0, isOpen and OPEN_H or CLOSED_H)
            if isOpen then
                listFrame.Visible = true
            end
            if instant then
                container.Size = targetSize
                if not isOpen then
                    listFrame.Visible = false
                end
            else
                local ok = pcall(function()
                    TweenService:Create(container, DROPDOWN_TWEEN_INFO, { Size = targetSize }):Play()
                end)
                if not ok then
                    container.Size = targetSize
                    if not isOpen then
                        listFrame.Visible = false
                    end
                elseif not isOpen then
                    task.delay(0.17, function()
                        if myToken == openToken and not isOpen and listFrame.Parent then
                            listFrame.Visible = false
                        end
                    end)
                end
            end
        end

        local lastDropdownVal = nil
        local DD_IDLE_BG = Color3.fromRGB(30, 33, 45)
        local DD_WHITE = Color3.fromRGB(255, 255, 255)
        local function paint(activeVal, forceClose)
            local chosen = optByVal[activeVal] or options[1]
            if not chosen then return end
            if lastDropdownVal ~= chosen.value then
                lastDropdownVal = chosen.value
                currentVal = chosen.value
                selectedLbl.Text = chosen.label
                dot.BackgroundColor3 = chosen.color or C_GRAY

                for _, opt in ipairs(options) do
                    local row = optRows[opt.value]
                    if row then
                        local active = (opt.value == currentVal)
                        local nextBg = active and (opt.color or C_ACCENT) or DD_IDLE_BG
                        local nextTxt = active and DD_WHITE or C_TEXT_MUTED
                        local nextFont = active and Enum.Font.GothamBold or Enum.Font.GothamMedium
                        local nextChk = active and "✓" or ""
                        local nextStrk = active and DD_WHITE or C_STROKE
                        local nextTr = active and 0.72 or 0.35
                        if row.btn.BackgroundColor3 ~= nextBg then row.btn.BackgroundColor3 = nextBg end
                        if row.lbl.TextColor3 ~= nextTxt then row.lbl.TextColor3 = nextTxt end
                        if row.lbl.Font ~= nextFont then row.lbl.Font = nextFont end
                        if row.check.Text ~= nextChk then row.check.Text = nextChk end
                        if row.stroke.Color ~= nextStrk then row.stroke.Color = nextStrk end
                        if row.stroke.Transparency ~= nextTr then row.stroke.Transparency = nextTr end
                    end
                end
            end

            if forceClose and isOpen then
                setOpen(false, false)
            end
        end

        for i, opt in ipairs(options) do
            optByVal[opt.value] = opt
            local b = Instance.new("TextButton")
            b.LayoutOrder = i
            b.Size = UDim2.new(1, 0, 0, OPT_H)
            b.BackgroundColor3 = Color3.fromRGB(30, 33, 45)
            b.BorderSizePixel = 0
            b.AutoButtonColor = false
            b.Text = ""
            b.Parent = listFrame
            Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
            local st = addStroke(b, C_STROKE, 1)

            local optLbl = Instance.new("TextLabel")
            optLbl.Size = UDim2.new(1, -34, 1, 0)
            optLbl.Position = UDim2.new(0, 10, 0, 0)
            optLbl.BackgroundTransparency = 1
            optLbl.Font = Enum.Font.GothamMedium
            optLbl.Text = opt.label
            optLbl.TextColor3 = C_TEXT_MUTED
            optLbl.TextSize = 11
            optLbl.TextTruncate = Enum.TextTruncate.AtEnd
            optLbl.TextXAlignment = Enum.TextXAlignment.Left
            optLbl.Parent = b

            local checkLbl = Instance.new("TextLabel")
            checkLbl.Size = UDim2.new(0, 20, 1, 0)
            checkLbl.Position = UDim2.new(1, -24, 0, 0)
            checkLbl.BackgroundTransparency = 1
            checkLbl.Font = Enum.Font.GothamBold
            checkLbl.Text = ""
            checkLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
            checkLbl.TextSize = 12
            checkLbl.Parent = b

            optRows[opt.value] = { btn = b, lbl = optLbl, check = checkLbl, stroke = st }

            trackConn(b.MouseButton1Click:Connect(function()
                paint(opt.value, true)
                if onSelect then onSelect(opt.value) end
            end))
        end

        trackConn(headerBtn.MouseButton1Click:Connect(function()
            setOpen(not isOpen, false)
        end))

        paint(initialVal, false)
        setOpen(false, true)
        return container, paint
    end

    local function createButton(parentPage, text, color, callback, height)
        local btn = Instance.new("TextButton")
        btn.LayoutOrder = nextOrder(parentPage)
        btn.Size = UDim2.new(1, 0, 0, height or 36)
        btn.BackgroundColor3 = color or C_BTN_SEC
        btn.BorderSizePixel = 0
        btn.Font = Enum.Font.GothamBold
        btn.Text = text
        btn.TextColor3 = Color3.fromRGB(255, 255, 255)
        btn.TextSize = 12
        btn.TextTruncate = Enum.TextTruncate.AtEnd
        btn.Parent = parentPage
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)
        trackConn(btn.MouseButton1Click:Connect(function()
            if callback then callback() end
        end))
        return btn
    end

    local function createButtonRow(parentPage, leftDef, rightDef)
        local row = Instance.new("Frame")
        row.LayoutOrder = nextOrder(parentPage)
        row.Size = UDim2.new(1, 0, 0, 36)
        row.BackgroundTransparency = 1
        row.Parent = parentPage

        local lBtn = Instance.new("TextButton")
        lBtn.Size = UDim2.new(0.5, -3, 1, 0)
        lBtn.Position = UDim2.new(0, 0, 0, 0)
        lBtn.BackgroundColor3 = leftDef.color or C_BTN_SEC
        lBtn.BorderSizePixel = 0
        lBtn.Font = Enum.Font.GothamBold
        lBtn.Text = leftDef.text
        lBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        lBtn.TextSize = 11
        lBtn.TextTruncate = Enum.TextTruncate.AtEnd
        lBtn.Parent = row
        Instance.new("UICorner", lBtn).CornerRadius = UDim.new(0, 8)
        trackConn(lBtn.MouseButton1Click:Connect(function()
            if leftDef.callback then leftDef.callback() end
        end))

        local rBtn = Instance.new("TextButton")
        rBtn.Size = UDim2.new(0.5, -3, 1, 0)
        rBtn.Position = UDim2.new(0.5, 3, 0, 0)
        rBtn.BackgroundColor3 = rightDef.color or C_BTN_SEC
        rBtn.BorderSizePixel = 0
        rBtn.Font = Enum.Font.GothamBold
        rBtn.Text = rightDef.text
        rBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        rBtn.TextSize = 11
        rBtn.TextTruncate = Enum.TextTruncate.AtEnd
        rBtn.Parent = row
        Instance.new("UICorner", rBtn).CornerRadius = UDim.new(0, 8)
        trackConn(rBtn.MouseButton1Click:Connect(function()
            if rightDef.callback then rightDef.callback() end
        end))

        return lBtn, rBtn
    end

    local function saveConfig()
        if Utils and Utils.SaveConfig then
            Utils.SaveConfig(Config)
        end
    end

    local setLargeUIToggleUI = nil
    local function applyWindowSize(isLarge, notifyUser, skipToggleSync)
        Config.LargeUI = (isLarge == true)
        WIN_W, WIN_H, startX, startY = computeWindowMetrics(Config.LargeUI)
        MainFrame.Size = UDim2.new(0, WIN_W, 0, WIN_H)
        MainFrame.Position = UDim2.new(0, startX, 0, startY)

        SIDEBAR_W = math.max(92, math.min(130, math.floor(WIN_W * 0.23)))
        TabContainer.Size = UDim2.new(0, SIDEBAR_W, 1, -90)
        ContentContainer.Size = UDim2.new(1, -(SIDEBAR_W + 26), 1, -90)
        ContentContainer.Position = UDim2.new(0, SIDEBAR_W + 16, 0, 82)

        SizeBtn.Text = Config.LargeUI and "⤡ M" or "⤢ L"
        if (not skipToggleSync) and setLargeUIToggleUI then
            setLargeUIToggleUI(Config.LargeUI)
        end
        saveConfig()
        if notifyUser then
            Utils.Notify("UI Size", Config.LargeUI and "Large UI aktif (540x352)." or "Compact UI aktif (448x298).", 2)
        end
    end

    trackConn(SizeBtn.MouseButton1Click:Connect(function()
        applyWindowSize(not (Config.LargeUI ~= false), true, false)
    end))

    -- ==========================================
    -- TAB 1: HOPPER
    -- ==========================================
    createSectionHeader(tabHopper, "⚡ SERVERBROWSER HOP (ANTI-773)")

    local telemetryCard = Instance.new("Frame")
    telemetryCard.LayoutOrder = nextOrder(tabHopper)
    telemetryCard.Size = UDim2.new(1, 0, 0, 46)
    telemetryCard.BackgroundColor3 = C_CARD_DARK
    telemetryCard.BorderSizePixel = 0
    telemetryCard.Parent = tabHopper
    Instance.new("UICorner", telemetryCard).CornerRadius = UDim.new(0, 8)
    addStroke(telemetryCard, C_STROKE, 1)

    local statusLine = Instance.new("TextLabel")
    statusLine.Size = UDim2.new(1, -18, 0, 18)
    statusLine.Position = UDim2.new(0, 9, 0, 5)
    statusLine.BackgroundTransparency = 1
    statusLine.Font = Enum.Font.GothamBold
    statusLine.Text = "Status: Idle"
    statusLine.TextColor3 = C_TEXT
    statusLine.TextSize = 11
    statusLine.TextTruncate = Enum.TextTruncate.AtEnd
    statusLine.TextXAlignment = Enum.TextXAlignment.Left
    statusLine.Parent = telemetryCard

    local metaLine = Instance.new("TextLabel")
    metaLine.Size = UDim2.new(1, -18, 0, 16)
    metaLine.Position = UDim2.new(0, 9, 0, 24)
    metaLine.BackgroundTransparency = 1
    metaLine.Font = Enum.Font.Gotham
    metaLine.Text = "Pool: 0 srv | Cocok: 0 | Cache: -"
    metaLine.TextColor3 = C_TEXT_MUTED
    metaLine.TextSize = 10
    metaLine.TextTruncate = Enum.TextTruncate.AtEnd
    metaLine.TextXAlignment = Enum.TextXAlignment.Left
    metaLine.Parent = telemetryCard

    local lastStatusText, lastStatusColor, lastMetaText = nil, nil, nil
    local function updateTelemetry(overrideMsg, overrideKind)
        local kind = overrideKind
        local msg = overrideMsg
        local browserCount, eligibleCount, cacheAge, lastMs = 0, 0, -1, 0
        if Hop and Hop.GetStatus then
            local st = Hop.GetStatus()
            browserCount = st.BrowserCount or st.PoolCount or 0
            eligibleCount = st.EligibleCount or (Hop.GetEligibleCount and Hop.GetEligibleCount(Config)) or 0
            cacheAge = st.CacheAge or -1
            lastMs = st.LastMs or 0
            msg = msg or st.LastStatus or "Idle"
            kind = kind or st.LastStatusKind or "info"
        end
        local statusTxt = tostring(msg or "Idle")
        if statusTxt ~= lastStatusText then
            lastStatusText = statusTxt
            statusLine.Text = statusTxt
        end
        local statusColor = (kind == "ok" and C_GREEN)
            or (kind == "warn" and C_AMBER)
            or (kind == "err" and C_RED)
            or C_TEXT
        if statusColor ~= lastStatusColor then
            lastStatusColor = statusColor
            statusLine.TextColor3 = statusColor
        end
        local ageTxt = (cacheAge >= 0) and (tostring(cacheAge) .. "s") or "-"
        local msTxt = (lastMs > 0) and (tostring(lastMs) .. "ms") or "-"
        local metaTxt = string.format("Pool: %d srv | Cocok: %d | Cache: %s | %s", browserCount, eligibleCount, ageTxt, msTxt)
        if metaTxt ~= lastMetaText then
            lastMetaText = metaTxt
            metaLine.Text = metaTxt
        end
        refreshInfoBar()
    end

    if Hop and Hop.SetStatusListener then
        Hop.SetStatusListener(function(msg, kind)
            if ScreenGui.Parent then
                updateTelemetry(msg, kind)
            end
        end)
    end

    local hopBtn, refreshBtn
    hopBtn, refreshBtn = createButtonRow(tabHopper, {
        text = "⏩ Hop Next Server",
        color = C_ACCENT,
        callback = function()
            if Hop and Hop.IsHopOnceRunning and Hop.IsHopOnceRunning() then
                if Hop.StopHopOnce then Hop.StopHopOnce() end
                return
            end
            hopBtn.Text = "⏹ Stop Hop"
            hopBtn.BackgroundColor3 = Color3.fromRGB(165, 42, 52)
            task.spawn(function()
                Hop.HopOnce(game.PlaceId, Config, Utils)
                if ScreenGui.Parent then
                    hopBtn.Text = "⏩ Hop Next Server"
                    hopBtn.BackgroundColor3 = C_ACCENT
                    updateTelemetry()
                end
            end)
        end,
    }, {
        text = "🔄 Refresh Pool",
        color = Color3.fromRGB(48, 86, 130),
        callback = function()
            if not (Hop and Hop.RefreshBrowserPool) then
                Utils.Notify("Hopper", "Update hop.lua ke v2.6.2 untuk Refresh Pool.", 3)
                return
            end
            refreshBtn.Text = "⏳ Fetching..."
            task.spawn(function()
                Hop.RefreshBrowserPool(game.PlaceId, Config, Utils, true)
                if ScreenGui.Parent then
                    refreshBtn.Text = "🔄 Refresh Pool"
                    updateTelemetry()
                end
            end)
        end,
    })

    createSectionHeader(tabHopper, "🎯 HOP FILTER & MODE")

    local _, setModeSeg = createSegmented(tabHopper, "Hop Mode", {
        { label = "Random", value = "Random", color = C_ACCENT },
        { label = "LowPop", value = "LowPop", color = Color3.fromRGB(46, 134, 193) },
        { label = "LowBounty", value = "LowBounty", color = Color3.fromRGB(142, 68, 173) },
    }, Config.HopMode or "Random", function(val)
        Config.HopMode = val
        saveConfig()
        updateTelemetry()
    end)

    local _, setRegionSeg = createSegmented(tabHopper, "Region Filter", {
        { label = "All", value = "All", color = C_ACCENT },
        { label = "SG", value = "SG", color = Color3.fromRGB(39, 174, 96) },
        { label = "Asia", value = "Asia", color = Color3.fromRGB(211, 135, 35) },
    }, Config.HopRegion or "All", function(val)
        Config.HopRegion = val
        saveConfig()
        updateTelemetry()
    end)

    local function capToVal(num)
        local n = tonumber(num) or 10
        if n <= 3 then return 3
        elseif n <= 6 then return 6
        elseif n <= 8 then return 8
        elseif n <= 10 then return 10
        else return 11 end
    end

    local _, setCapSeg = createSegmented(tabHopper, "Player Cap", {
        { label = "<=3", value = 3, color = Color3.fromRGB(39, 174, 96) },
        { label = "<=6", value = 6, color = Color3.fromRGB(46, 134, 193) },
        { label = "<=8", value = 8, color = Color3.fromRGB(142, 68, 173) },
        { label = "<=10", value = 10, color = Color3.fromRGB(211, 135, 35) },
        { label = "Any", value = 11, color = C_ACCENT },
    }, capToVal(Config.MaxServerPlayers), function(val)
        Config.MaxServerPlayers = val
        saveConfig()
        updateTelemetry()
    end)

    createSectionHeader(tabHopper, "⚙️ AUTOMATION & STORAGE")

    local _, setHopToggleUI
    _, setHopToggleUI = createToggle(tabHopper, "🚀 Auto Hop Between Servers", "Scan otomatis & pindah via __ServerBrowser", Config.AutoHop, function(val)
        Config.AutoHop = val
        FloatStatusDot.BackgroundColor3 = val and C_GREEN or C_GRAY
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
                    FloatStatusDot.BackgroundColor3 = C_GRAY
                end
            end)
        else
            Hop.StopAutoHop()
        end
    end)

    local _, setStayToggleUI = createToggle(tabHopper, "🛑 Auto Stay on Rare Find", "Hentikan AutoHop saat target ditemukan", Config.AutoStayOnFind, function(val)
        Config.AutoStayOnFind = val
        saveConfig()
    end)

    local _, setAutoTpToggleUI = createToggle(tabHopper, "⚡ Auto Teleport to Spawned Fruit", nil, Config.AutoTeleport, function(val)
        Config.AutoTeleport = val
        saveConfig()
    end)

    local _, setAutoTeamDropdown = createDropdown(tabHopper, "Auto Pick Team (Full AFK)", {
        { label = "Off (Manual)", value = "Off", color = C_GRAY },
        { label = "🛡️ Marines", value = "Marines", color = Color3.fromRGB(41, 128, 185) },
        { label = "🏴‍☠️ Pirates", value = "Pirates", color = Color3.fromRGB(192, 57, 43) },
    }, Config.AutoTeam or "Off", function(val)
        Config.AutoTeam = val
        saveConfig()
        if val == "Off" then
            Utils.Notify("Auto Team", "Dimatikan (pilih tim manual).", 2)
        elseif Utils.NeedsTeamSelection and Utils.NeedsTeamSelection() then
            Utils.Notify("Auto Team", "Memilih tim " .. val .. "...", 2)
            task.spawn(function()
                local ok, reason = Utils.EnsureTeamSelected(Config, 14, function()
                    return not ScreenGui.Parent
                end)
                if ScreenGui.Parent then
                    if ok and type(reason) == "string" and reason:sub(1, 9) == "selected:" then
                        Utils.Notify("Auto Team ✅", "Tim dipilih: " .. val, 3)
                    elseif not ok and reason ~= "disabled" and reason ~= "cancelled" then
                        Utils.Notify("Auto Team", "Belum bisa pilih otomatis (" .. tostring(reason) .. ").", 3)
                    end
                end
            end)
        else
            Utils.Notify("Auto Team", "Diset ke " .. val .. " (aktif saat hop/join berikutnya).", 3)
        end
    end)

    local _, setAutoStoreToggleUI = createToggle(tabHopper, "🎒 Auto Store Picked Fruit", "CommF_ StoreFruit (max 2x retry)", Config.AutoStoreFruit ~= false, function(val)
        Config.AutoStoreFruit = val
        saveConfig()
    end)

    local _, setSkipFullToggleUI = createToggle(tabHopper, "🚫 Skip Full Fruit (Never Drop)", "Jangan pernah buang buah jika tas penuh", Config.SkipFullFruit ~= false, function(val)
        Config.SkipFullFruit = val
        saveConfig()
    end)

    local _, setFullActionSeg = createSegmented(tabHopper, "Full Storage Action", {
        { label = "Skip & Hop", value = "Hop", color = C_GREEN },
        { label = "Stop Hop", value = "Stop", color = C_RED },
    }, (Config.FullStorageAction == "Stop") and "Stop" or "Hop", function(val)
        Config.FullStorageAction = val
        saveConfig()
    end)

    createSectionHeader(tabHopper, "🛡️ ADVANCED & DISPLAY")

    local _, setPreferBrowserToggleUI = createToggle(tabHopper, "🔌 Prefer __ServerBrowser", "Sumber utama 0 HTTP & anti-773", Config.PreferServerBrowser ~= false, function(val)
        Config.PreferServerBrowser = val
        saveConfig()
    end)

    _, setLargeUIToggleUI = createToggle(tabHopper, "📐 Large UI Mode", "ON = 540x352 | OFF = Compact 448x298", Config.LargeUI ~= false, function(val)
        applyWindowSize(val, false, true)
    end)

    local _, setFallbackToggleUI = createToggle(tabHopper, "🎲 Client TP Fallback (Risk 773)", "Default OFF agar tidak memicu Error 773", Config.FallbackRandomTeleport == true, function(val)
        Config.FallbackRandomTeleport = val
        saveConfig()
    end)

    local _, setDirectRandomToggleUI = createToggle(tabHopper, "⚡ Direct Random Hop (Risk 773)", "Lewati __ServerBrowser (matchmaking)", Config.DirectRandomHop == true, function(val)
        Config.DirectRandomHop = val
        saveConfig()
    end)

    local _, setGamesApiToggleUI = createToggle(tabHopper, "🌐 Games V1 API Fallback (Risk 429)", "Default OFF agar bebas HTTP 429", Config.UseGamesApiFallback == true, function(val)
        Config.UseGamesApiFallback = val
        saveConfig()
    end)

    local _, setSortSeg = createSegmented(tabHopper, "Games API Sort (Fallback Only)", {
        { label = "Low-Pop (Asc)", value = "Asc", color = Color3.fromRGB(52, 115, 165) },
        { label = "High-Pop (Desc)", value = "Desc", color = Color3.fromRGB(130, 82, 165) },
    }, (Config.ServerSortOrder == "Desc") and "Desc" or "Asc", function(val)
        Config.ServerSortOrder = val
        saveConfig()
    end)

    createSectionHeader(tabHopper, "🧰 UTILITIES")

    createButtonRow(tabHopper, {
        text = "📋 Copy JobId",
        color = C_BTN_SEC,
        callback = function()
            if Utils.SetClipboard(Utils.GetJoinScript(game.PlaceId, game.JobId)) then
                Utils.Notify("Copied!", "Join script disalin ke clipboard.", 3)
            else
                Utils.Notify("Clipboard Error", "Executor tidak mendukung clipboard.", 3)
            end
        end,
    }, {
        text = "📱 Mobile Link",
        color = C_BTN_SEC,
        callback = function()
            if Utils.SetClipboard(Utils.GetMobileJoinLink(game.PlaceId, game.JobId)) then
                Utils.Notify("Copied!", "Mobile deep link disalin.", 3)
            else
                Utils.Notify("Clipboard Error", "Executor tidak mendukung clipboard.", 3)
            end
        end,
    })

    local resetConfigHandler = nil
    createButtonRow(tabHopper, {
        text = "🧹 Clear Hop Cache",
        color = Color3.fromRGB(55, 62, 82),
        callback = function()
            if Hop.ClearCache then
                Hop.ClearCache(Utils)
            end
            updateTelemetry("Cache & history dibersihkan", "ok")
            Utils.Notify("Cache Cleared", "Riwayat server dikosongkan.", 3)
        end,
    }, {
        text = "💾 Reset Config",
        color = Color3.fromRGB(98, 72, 46),
        callback = function()
            if resetConfigHandler then
                resetConfigHandler()
            end
        end,
    })

    local uiInstance
    createButton(tabHopper, "⛔ Unload Script", Color3.fromRGB(128, 38, 48), function()
        Utils.Notify("Delta Blox Fruits", "Menutup script dengan bersih...", 2)
        if type(onUnload) == "function" then
            pcall(onUnload)
        else
            pcall(Hop.Destroy)
            if uiInstance and uiInstance.Destroy then
                pcall(uiInstance.Destroy)
            end
        end
    end, 36)

    -- ==========================================
    -- TAB 2: FILTERS
    -- ==========================================
    createSectionHeader(tabFilters, "🍇 FRUIT RARITY FILTER")

    local currentMode = resolveFruitFilterMode(Config)
    applyFruitFilterMode(Config, currentMode)

    local _, setFruitSeg = createSegmented(tabFilters, "Filter Buah Aktif", {
        { label = "Rare (Leg+Myth)", value = "RareOnly", color = Color3.fromRGB(130, 75, 165) },
        { label = "Mythical Only", value = "MythicalOnly", color = Color3.fromRGB(205, 115, 35) },
        { label = "All Fruits", value = "All", color = Color3.fromRGB(46, 134, 193) },
    }, currentMode, function(val)
        currentMode = val
        applyFruitFilterMode(Config, val)
        saveConfig()
        Utils.Notify("Filter", "Fruit filter: " .. val, 2)
    end)

    createSectionHeader(tabFilters, "👑 BOSS & WORLD EVENTS")

    local _, setBossToggleUI = createToggle(tabFilters, "👑 Normal Island Bosses", nil, Config.DetectBosses, function(val)
        Config.DetectBosses = val
        saveConfig()
    end)

    local _, setRaidToggleUI = createToggle(tabFilters, "🔥 Raid & Special Bosses", nil, Config.DetectRaidBosses, function(val)
        Config.DetectRaidBosses = val
        saveConfig()
    end)

    local _, setEliteToggleUI = createToggle(tabFilters, "⚔️ Elite Pirates (Sea 3)", nil, Config.DetectEliteBosses, function(val)
        Config.DetectEliteBosses = val
        saveConfig()
    end)

    local _, setMirageToggleUI = createToggle(tabFilters, "🏝️ Mirage & Kitsune Island", nil, Config.DetectMirageIsland, function(val)
        Config.DetectMirageIsland = val
        saveConfig()
    end)

    local _, setMoonToggleUI = createToggle(tabFilters, "🌕 Full Moon (9709149431)", nil, Config.DetectFullMoon, function(val)
        Config.DetectFullMoon = val
        saveConfig()
    end)

    local _, setDealerToggleUI = createToggle(tabFilters, "🗡️ Sword Dealer (Sea 2)", nil, Config.DetectSwordDealer, function(val)
        Config.DetectSwordDealer = val
        saveConfig()
    end)

    createSectionHeader(tabFilters, "📡 ALERTS & REMOTE CHECK")

    local _, setRemoteToggleUI = createToggle(tabFilters, "📡 Read-Only Elite Progress", "Cek CommF_ sekali per server (Sea 3)", Config.UseRemoteCheck, function(val)
        Config.UseRemoteCheck = val
        saveConfig()
    end)

    local _, setSoundToggleUI = createToggle(tabFilters, "🔔 Sound Alert on Detection", nil, Config.SoundAlert, function(val)
        Config.SoundAlert = val
        saveConfig()
    end)

    local _, setNotifyToggleUI = createToggle(tabFilters, "💬 In-Game Notifications", "Tampilkan popup notifikasi Roblox", Config.NotifyInGame ~= false, function(val)
        Config.NotifyInGame = val
        saveConfig()
    end)

    createButton(tabFilters, "🔍 Inspect Remotes (Read-Only)", Color3.fromRGB(48, 60, 82), function()
        if not (Detector and Detector.InspectRemotes) then
            Utils.Notify("Remote Inspector", "Modul inspector tidak tersedia.", 3)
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
    end, 36)

    -- ==========================================
    -- TAB 3: WEBHOOK
    -- ==========================================
    createSectionHeader(tabWebhook, "🔗 DISCORD WEBHOOK")

    local webhookBoxContainer = Instance.new("Frame")
    webhookBoxContainer.LayoutOrder = nextOrder(tabWebhook)
    webhookBoxContainer.Size = UDim2.new(1, 0, 0, 46)
    webhookBoxContainer.BackgroundColor3 = C_CARD
    webhookBoxContainer.BorderSizePixel = 0
    webhookBoxContainer.ClipsDescendants = true
    webhookBoxContainer.Parent = tabWebhook
    Instance.new("UICorner", webhookBoxContainer).CornerRadius = UDim.new(0, 8)
    addStroke(webhookBoxContainer, C_STROKE, 1)

    local webhookBox = Instance.new("TextBox")
    webhookBox.Size = UDim2.new(1, -20, 1, -10)
    webhookBox.Position = UDim2.new(0, 10, 0, 5)
    webhookBox.BackgroundTransparency = 1
    webhookBox.Font = Enum.Font.Gotham
    webhookBox.PlaceholderText = "Paste Discord Webhook URL..."
    webhookBox.PlaceholderColor3 = C_TEXT_MUTED
    webhookBox.Text = Config.WebhookURL or ""
    webhookBox.TextColor3 = C_TEXT
    webhookBox.TextSize = 12
    webhookBox.TextXAlignment = Enum.TextXAlignment.Left
    webhookBox.ClearTextOnFocus = false
    webhookBox.Parent = webhookBoxContainer

    local _, setWebhookToggleUI
    _, setWebhookToggleUI = createToggle(tabWebhook, "📡 Enable Discord Notifications", "Kirim embed otomatis saat rare ditemukan", Config.WebhookEnabled, function(val)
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

    createButton(tabWebhook, "🧪 Send Test Webhook", Color3.fromRGB(46, 128, 92), function()
        local cleaned = Utils.Trim and Utils.Trim(webhookBox.Text) or tostring(webhookBox.Text or "")
        webhookBox.Text = cleaned
        Config.WebhookURL = cleaned
        saveConfig()
        if cleaned == "" or (Notifier.IsValidWebhookURL and not Notifier.IsValidWebhookURL(cleaned, Utils)) then
            Utils.Notify("Error", "Masukkan URL Discord Webhook yang valid dulu!", 4)
            return
        end
        Utils.Notify("Sending...", "Mengirim test embed ke Discord...", 3)
        task.spawn(function()
            local ok, err = Notifier.TestWebhook(cleaned, Utils)
            if not ScreenGui.Parent then return end
            if ok then
                Utils.Notify("Success! 🎉", "Test webhook terkirim!", 5)
            else
                Utils.Notify("Failed", tostring(err), 5)
            end
        end)
    end, 38)

    local helpCard = Instance.new("Frame")
    helpCard.LayoutOrder = nextOrder(tabWebhook)
    helpCard.Size = UDim2.new(1, 0, 0, 0)
    helpCard.AutomaticSize = Enum.AutomaticSize.Y
    helpCard.BackgroundColor3 = C_CARD_DARK
    helpCard.BorderSizePixel = 0
    helpCard.Parent = tabWebhook
    Instance.new("UICorner", helpCard).CornerRadius = UDim.new(0, 8)
    addStroke(helpCard, C_STROKE, 1)

    local helpPad = Instance.new("UIPadding")
    helpPad.PaddingTop = UDim.new(0, 10)
    helpPad.PaddingBottom = UDim.new(0, 10)
    helpPad.PaddingLeft = UDim.new(0, 10)
    helpPad.PaddingRight = UDim.new(0, 10)
    helpPad.Parent = helpCard

    local helpLabel = Instance.new("TextLabel")
    helpLabel.Size = UDim2.new(1, 0, 0, 0)
    helpLabel.AutomaticSize = Enum.AutomaticSize.Y
    helpLabel.BackgroundTransparency = 1
    helpLabel.Font = Enum.Font.Gotham
    helpLabel.Text = "💡 Setup Discord Webhook:\n1. Edit Channel -> Integrations -> Webhooks -> New Webhook.\n2. Salin URL, tempel di kotak atas, lalu tap Send Test Webhook."
    helpLabel.TextColor3 = C_TEXT_MUTED
    helpLabel.TextSize = 11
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
        FloatStatusDot.BackgroundColor3 = Config.AutoHop and C_GREEN or C_GRAY
        setHopToggleUI(Config.AutoHop)
        setStayToggleUI(Config.AutoStayOnFind)
        setAutoTpToggleUI(Config.AutoTeleport)
        setAutoTeamDropdown(Config.AutoTeam or "Off", true)
        setAutoStoreToggleUI(Config.AutoStoreFruit ~= false)
        setSkipFullToggleUI(Config.SkipFullFruit ~= false)
        setFullActionSeg((Config.FullStorageAction == "Stop") and "Stop" or "Hop")
        setPreferBrowserToggleUI(Config.PreferServerBrowser ~= false)
        setFallbackToggleUI(Config.FallbackRandomTeleport == true)
        setDirectRandomToggleUI(Config.DirectRandomHop == true)
        setGamesApiToggleUI(Config.UseGamesApiFallback == true)
        setSortSeg((Config.ServerSortOrder == "Desc") and "Desc" or "Asc")
        setModeSeg(Config.HopMode or "Random")
        setRegionSeg(Config.HopRegion or "All")
        setCapSeg(capToVal(Config.MaxServerPlayers))
        setBossToggleUI(Config.DetectBosses)
        setRaidToggleUI(Config.DetectRaidBosses)
        setEliteToggleUI(Config.DetectEliteBosses)
        setMirageToggleUI(Config.DetectMirageIsland)
        setMoonToggleUI(Config.DetectFullMoon)
        setDealerToggleUI(Config.DetectSwordDealer)
        setRemoteToggleUI(Config.UseRemoteCheck)
        setSoundToggleUI(Config.SoundAlert)
        setNotifyToggleUI(Config.NotifyInGame ~= false)
        setWebhookToggleUI(Config.WebhookEnabled)
        webhookBox.Text = Config.WebhookURL or ""
        currentMode = resolveFruitFilterMode(Config)
        applyFruitFilterMode(Config, currentMode)
        setFruitSeg(currentMode)
        applyWindowSize(Config.LargeUI ~= false, false, false)
        updateTelemetry("Config di-reset ke default v2.6.4", "ok")
        Utils.Notify("Config Reset", "Pengaturan default dikembalikan.", 3)
    end

    -- ==========================================
    -- TAB 4: LIVE SCAN
    -- ==========================================
    local isScanning = false
    local scanNowBtn
    scanNowBtn = createButton(tabLive, "🔄 Scan Current Server Now", C_ACCENT, function()
        if isScanning then return end
        isScanning = true
        scanNowBtn.Text = "⏳ Scanning..."
        Utils.Notify("Scanning...", "Memindai server saat ini...", 2)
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
    end, 38)

    local resultsContainer = Instance.new("Frame")
    resultsContainer.Name = "ResultsContainer"
    resultsContainer.LayoutOrder = nextOrder(tabLive)
    resultsContainer.Size = UDim2.new(1, 0, 0, 0)
    resultsContainer.AutomaticSize = Enum.AutomaticSize.Y
    resultsContainer.BackgroundTransparency = 1
    resultsContainer.Parent = tabLive

    local resLayout = Instance.new("UIListLayout")
    resLayout.SortOrder = Enum.SortOrder.LayoutOrder
    resLayout.Padding = UDim.new(0, 6)
    resLayout.Parent = resultsContainer

    updateTelemetry()
    switchTab("Hopper")

    local dragControllers = { floatDrag, mainDrag }

    uiInstance = {
        ScreenGui = ScreenGui,
        MainFrame = MainFrame,
        ResultsContainer = resultsContainer,
        TabLive = tabLive,
        SetHopToggleUI = function(v)
            setHopToggleUI(v)
            FloatStatusDot.BackgroundColor3 = v and C_GREEN or C_GRAY
        end,
        SetAutoTeamUI = function(v) setAutoTeamDropdown(v or "Off", true) end,
        SetWebhookToggleUI = setWebhookToggleUI,
        ParentContainer = parent,
        DragControllers = dragControllers,
    }

    function uiInstance.Destroy()
        if Hop and Hop.SetStatusListener then
            pcall(Hop.SetStatusListener, nil)
        end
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

    if (Config.AutoTeam == "Marines" or Config.AutoTeam == "Pirates") and Utils and Utils.EnsureTeamSelected then
        task.spawn(function()
            local ok, reason = Utils.EnsureTeamSelected(Config, 14, function()
                return not ScreenGui.Parent
            end)
            if ScreenGui.Parent and ok and type(reason) == "string" and reason:sub(1, 9) == "selected:" then
                Utils.Notify("Auto Team ✅", "Tim otomatis dipilih: " .. tostring(Config.AutoTeam), 3)
            end
        end)
    end

    return uiInstance
end

function UI.RenderLiveResults(tabLive, scanResult, Config, Constants, Utils)
    if not tabLive or not tabLive.Parent or not scanResult then return end
    local container = tabLive:FindFirstChild("ResultsContainer")
    if not container then return end

    if poolContainer ~= container then
        clearResultConnections()
        for _, child in ipairs(container:GetChildren()) do
            if child:IsA("Frame") then child:Destroy() end
        end
        poolContainer = container
    end

    local tpUsed = 0
    local infoUsed = 0
    local itemCount = 0

    local function acquireTpSlot(index)
        local slot = tpCardPool[index]
        if slot and slot.Frame and slot.Frame.Parent == container then
            return slot
        end

        local itemFrame = Instance.new("Frame")
        itemFrame.Size = UDim2.new(1, 0, 0, 58)
        itemFrame.BackgroundColor3 = LIVE_C_CARD
        itemFrame.BorderSizePixel = 0
        itemFrame.ClipsDescendants = true
        itemFrame.Parent = container
        Instance.new("UICorner", itemFrame).CornerRadius = UDim.new(0, 8)
        addStroke(itemFrame, LIVE_C_STROKE, 1)

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -118, 0, 22)
        title.Position = UDim2.new(0, 10, 0, 7)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.TextColor3 = LIVE_C_TEXT
        title.TextSize = 12
        title.TextTruncate = Enum.TextTruncate.AtEnd
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = itemFrame

        local desc = Instance.new("TextLabel")
        desc.Size = UDim2.new(1, -118, 0, 18)
        desc.Position = UDim2.new(0, 10, 0, 31)
        desc.BackgroundTransparency = 1
        desc.Font = Enum.Font.Gotham
        desc.TextColor3 = LIVE_C_TEXT_MUTED
        desc.TextSize = 11
        desc.TextTruncate = Enum.TextTruncate.AtEnd
        desc.TextXAlignment = Enum.TextXAlignment.Left
        desc.Parent = itemFrame

        local tpBtn = Instance.new("TextButton")
        tpBtn.Size = UDim2.new(0, 100, 0, 36)
        tpBtn.Position = UDim2.new(1, -108, 0.5, -18)
        tpBtn.BorderSizePixel = 0
        tpBtn.Font = Enum.Font.GothamBold
        tpBtn.TextColor3 = LIVE_C_WHITE
        tpBtn.TextSize = 11
        tpBtn.TextTruncate = Enum.TextTruncate.AtEnd
        tpBtn.Parent = itemFrame
        Instance.new("UICorner", tpBtn).CornerRadius = UDim.new(0, 7)

        slot = { Frame = itemFrame, Title = title, Desc = desc, TpBtn = tpBtn, Payload = nil, Conn = nil }
        slot.Conn = tpBtn.MouseButton1Click:Connect(function()
            local p = slot.Payload
            if not p then return end
            local livePos, reason = resolveLiveTargetPosition(p.TargetInstance, p.FallbackPos, p.Utils, p.CheckAlive)
            if not livePos then
                if reason == "dead" then
                    p.Utils.Notify("Target Gone", "Boss sudah dikalahkan.", 3)
                elseif reason == "gone" then
                    p.Utils.Notify("Target Gone", "Target sudah despawn atau diambil.", 3)
                else
                    p.Utils.Notify("Teleport Error", "Posisi target tidak tersedia.", 3)
                end
                return
            end
            pcall(function()
                local lp = Players.LocalPlayer
                local char = lp and lp.Character
                local hrp = char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart)
                if hrp then
                    hrp.CFrame = CFrame.new(livePos + Vector3.new(0, p.YOffset or 3, 0))
                    p.Utils.Notify("Teleport", p.NotifyMsg, 3)
                end
            end)
        end)
        tpCardPool[index] = slot
        return slot
    end

    local function acquireInfoSlot(index)
        local slot = infoCardPool[index]
        if slot and slot.Frame and slot.Frame.Parent == container then
            return slot
        end

        local itemFrame = Instance.new("Frame")
        itemFrame.Size = UDim2.new(1, 0, 0, 44)
        itemFrame.BorderSizePixel = 0
        itemFrame.Parent = container
        Instance.new("UICorner", itemFrame).CornerRadius = UDim.new(0, 8)
        addStroke(itemFrame, LIVE_C_STROKE, 1)

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -20, 1, 0)
        title.Position = UDim2.new(0, 10, 0, 0)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.TextSize = 11
        title.TextWrapped = true
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = itemFrame

        slot = { Frame = itemFrame, Title = title }
        infoCardPool[index] = slot
        return slot
    end

    local function addInfoCard(text, bgColor, textColor)
        itemCount = itemCount + 1
        infoUsed = infoUsed + 1
        local slot = acquireInfoSlot(infoUsed)
        if slot.Frame.LayoutOrder ~= itemCount then slot.Frame.LayoutOrder = itemCount end
        if slot.Frame.BackgroundColor3 ~= bgColor then slot.Frame.BackgroundColor3 = bgColor end
        if slot.Title.Text ~= text then slot.Title.Text = text end
        if slot.Title.TextColor3 ~= textColor then slot.Title.TextColor3 = textColor end
        if not slot.Frame.Visible then slot.Frame.Visible = true end
    end

    local function addTeleportCard(titleText, descText, btnText, btnColor, targetInstance, fallbackPos, yOffset, notifyMsg, checkAlive)
        local canTP = (targetInstance ~= nil) or (typeof(fallbackPos) == "Vector3")
        if not canTP then
            addInfoCard(titleText .. " • " .. descText, LIVE_C_CARD, LIVE_C_TEXT)
            return
        end
        itemCount = itemCount + 1
        tpUsed = tpUsed + 1
        local slot = acquireTpSlot(tpUsed)
        if slot.Frame.LayoutOrder ~= itemCount then slot.Frame.LayoutOrder = itemCount end
        if slot.Title.Text ~= titleText then slot.Title.Text = titleText end
        if slot.Desc.Text ~= descText then slot.Desc.Text = descText end
        if slot.TpBtn.Text ~= btnText then slot.TpBtn.Text = btnText end
        if slot.TpBtn.BackgroundColor3 ~= btnColor then slot.TpBtn.BackgroundColor3 = btnColor end
        slot.Payload = {
            TargetInstance = targetInstance,
            FallbackPos = fallbackPos,
            YOffset = yOffset,
            NotifyMsg = notifyMsg,
            CheckAlive = checkAlive,
            Utils = Utils,
        }
        if not slot.Frame.Visible then slot.Frame.Visible = true end
    end

    for _, fruit in ipairs(scanResult.Fruits or {}) do
        local priceText = (Utils and Utils.FormatNumber and fruit.Price)
            and (" • $" .. Utils.FormatNumber(fruit.Price)) or ""
        addTeleportCard(
            "🍇 " .. fruit.Name,
            fruit.RarityName .. priceText .. " | " .. tostring(fruit.Distance or 0) .. "m",
            "TP Fruit ⚡", LIVE_C_ACCENT, fruit.Instance, fruit.Position, 3, "Teleported to " .. fruit.Name .. "!", false
        )
    end

    for _, boss in ipairs(scanResult.Bosses or {}) do
        addTeleportCard(
            "👑 " .. boss.Name,
            "Type: " .. boss.Type .. " | HP: " .. tostring(boss.HealthPercent) .. "% | " .. tostring(boss.Distance or 0) .. "m",
            "TP Boss ⚔️", LIVE_C_BOSS, boss.Instance, boss.Position, 10, "Teleported to " .. boss.Name .. "!", true
        )
    end

    if scanResult.Mirage and scanResult.Mirage.Found then
        local name = scanResult.Mirage.Name or "Mirage Island"
        local distTxt = (scanResult.Mirage.Distance and scanResult.Mirage.Distance > 0)
            and (" | " .. tostring(scanResult.Mirage.Distance) .. "m") or ""
        if scanResult.Mirage.Position or scanResult.Mirage.Instance then
            local tpColor = (scanResult.Mirage.Type == "Kitsune") and LIVE_C_KITSUNE or LIVE_C_MIRAGE
            addTeleportCard(
                "🏝️ " .. name,
                "Event island active" .. distTxt,
                "TP Island 🏝️", tpColor, scanResult.Mirage.Instance, scanResult.Mirage.Position, 35, "Teleported to " .. name .. "!", false
            )
        else
            addInfoCard("🏝️ " .. name .. " aktif di server ini!", LIVE_C_MIRAGE_BG, LIVE_C_MIRAGE_TXT)
        end
    end

    if scanResult.FullMoon and scanResult.FullMoon.IsFullMoon then
        addInfoCard("🌕 " .. (scanResult.FullMoon.Description or "Full Moon Active!"), LIVE_C_MOON_BG, LIVE_C_MOON_TXT)
    end

    if scanResult.SwordDealer and scanResult.SwordDealer.Found then
        local distTxt = (scanResult.SwordDealer.Distance and scanResult.SwordDealer.Distance > 0)
            and (" | " .. tostring(scanResult.SwordDealer.Distance) .. "m") or ""
        addTeleportCard(
            "🗡️ Legendary Sword Dealer",
            "Sea 2 • Saishi / Oroshi / Shizu" .. distTxt,
            "TP Dealer ⚔️", LIVE_C_DEALER, scanResult.SwordDealer.Instance, scanResult.SwordDealer.Location, 5, "Teleported to Legendary Sword Dealer!", false
        )
    end

    if scanResult.EliteProgress then
        addInfoCard("📌 Elite Hunter Progress: " .. tostring(scanResult.EliteProgress), LIVE_C_ELITE_BG, LIVE_C_TEXT)
    end

    if itemCount == 0 then
        addInfoCard("Tidak ada target cocok di server ini.", LIVE_C_CARD, LIVE_C_TEXT_MUTED)
    end

    for i = tpUsed + 1, #tpCardPool do
        local slot = tpCardPool[i]
        slot.Payload = nil
        if slot.Frame.Visible then slot.Frame.Visible = false end
    end
    for i = infoUsed + 1, #infoCardPool do
        local slot = infoCardPool[i]
        if slot.Frame.Visible then slot.Frame.Visible = false end
    end
end

local skippedFruitJobId = nil
local skippedFruitKeys = {}

local function normalizeFruitKey(rawName)
    local s = string.lower(tostring(rawName or ""))
    s = s:gsub("%s*fruit$", "")
    s = s:gsub("%s+", "")
    s = s:gsub("[%-%._%(%)]+", "")
    if #s >= 6 and (#s % 2 == 0) then
        local half = #s / 2
        local first = string.sub(s, 1, half)
        if first == string.sub(s, half + 1) then
            return first
        end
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
    local backpack = lp:FindFirstChildOfClass("Backpack")
    if backpack then
        for _, child in ipairs(backpack:GetChildren()) do
            if isFruitToolObj(child) then map[child] = true end
        end
    end
    local char = lp.Character
    if char then
        for _, child in ipairs(char:GetChildren()) do
            if isFruitToolObj(child) then map[child] = true end
        end
    end
    return map
end

local function findNewFruitTool(beforeMap)
    local lp = Players.LocalPlayer
    if not lp then return nil end
    local backpack = lp:FindFirstChildOfClass("Backpack")
    if backpack then
        for _, child in ipairs(backpack:GetChildren()) do
            if isFruitToolObj(child) and not beforeMap[child] then return child end
        end
    end
    local char = lp.Character
    if char then
        for _, child in ipairs(char:GetChildren()) do
            if isFruitToolObj(child) and not beforeMap[child] then return child end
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
    local allHandled = (#fruits > 0)
    local storedCount = 0
    local skippedCount = 0

    if Config.AutoTeleport and #fruits > 0 and Utils and Utils.NeedsTeamSelection and Utils.NeedsTeamSelection() then
        if Config.AutoTeam == "Marines" or Config.AutoTeam == "Pirates" then
            local okTeam, teamReason = Utils.EnsureTeamSelected(Config, 12)
            if okTeam and type(teamReason) == "string" and teamReason:sub(1, 9) == "selected:" and Utils.Notify then
                Utils.Notify("Auto Team ✅", "Tim dipilih sebelum TP: " .. tostring(Config.AutoTeam), 3)
            end
        end
    end

    for _, fruit in ipairs(fruits) do
        local fKey = normalizeFruitKey(fruit.OriginalName or fruit.Name or (fruit.Instance and fruit.Instance.Name))
        local alreadySkipped = (fKey ~= "" and skippedFruitKeys[fKey] == true)

        if alreadySkipped then
            skippedCount = skippedCount + 1
        else
            Notifier.NotifyFruit(fruit, Config, Constants, Utils)
            local handledThisFruit = false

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
                        local picked = nil
                        for _ = 1, 6 do
                            task.wait(0.1)
                            picked = findNewFruitTool(beforeTools)
                            if picked then break end
                        end
                        if picked then
                            local status, storedName = tryStorePickedFruit(picked, Config)
                            if status == "stored" then
                                storedCount = storedCount + 1
                                handledThisFruit = true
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
                                    skippedCount = skippedCount + 1
                                    handledThisFruit = true
                                    if Utils and Utils.Notify then
                                        Utils.Notify("Storage Full - Skip", "Skipped " .. tostring(storedName) .. " (tidak di-drop), lanjut hop.", 4)
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if not handledThisFruit then
                allHandled = false
            end
        end
    end

    local hasOtherTargets = (#(scanResult.Bosses or {}) > 0)
        or (scanResult.Mirage and scanResult.Mirage.Found == true)
        or (scanResult.FullMoon and scanResult.FullMoon.IsFullMoon == true)
        or (scanResult.SwordDealer and scanResult.SwordDealer.Found == true)

    if Config.AutoTeleport and #fruits > 0 and not hasOtherTargets and allHandled and (storedCount > 0 or (skipFull and skippedCount > 0)) then
        scanResult.HasTarget = false
        if storedCount == 0 and skippedCount > 0 then
            scanResult.AllFruitsSkipped = true
        else
            scanResult.AllFruitsHandled = true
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