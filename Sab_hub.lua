-- language: Lua, executor: Delta/Solara/Xeno/Wave/Arceus, target: Steal a Brainrot
-- sab_hub.lua — свой GUI, без внешних библиотек, мобильная совместимость.

--==========================================================
-- 0. БАЗА
--==========================================================
local Players = game:GetService("Players")
local RS      = game:GetService("RunService")
local UIS     = game:GetService("UserInputService")
local WS      = game:GetService("Workspace")
local REP     = game:GetService("ReplicatedStorage")
local LP      = Players.LocalPlayer

local VIM = game:GetService("VirtualInputManager")

--==========================================================
-- 1. КОНФИГ
--==========================================================
getgenv().SAB = getgenv().SAB or {
    steal   = { enabled = false, interval = 0.35, useRemote = true, usePrompt = true },
    collect = { enabled = false, interval = 1.0 },
    lock    = { enabled = false, interval = 0.4 },
    esp     = { brainrots = true, players = true, maxDist = 1500 },
    rarity  = { Secret = true, ["Brainrot God"] = true, Mythic = false, Legendary = false },
    move    = { speed = false, speedVal = 60, jump = false, jumpVal = 120,
                fly = false, flySpeed = 80, noclip = false },
    misc    = { antiAfk = true },
}
local Cfg = getgenv().SAB

local function saveCfg()
    if type(writefile) == "function" then
        pcall(writefile, "sab_config.json",
            game:GetService("HttpService"):JSONEncode(Cfg))
    end
end
local function loadCfg()
    if type(isfile) == "function" and type(readfile) == "function"
       and isfile("sab_config.json") then
        local ok, data = pcall(function()
            return game:GetService("HttpService"):JSONDecode(readfile("sab_config.json"))
        end)
        if ok and type(data) == "table" then
            for k, v in pairs(data) do
                if Cfg[k] then for k2, v2 in pairs(v) do Cfg[k][k2] = v2 end end
            end
        end
    end
end
loadCfg()

--==========================================================
-- 2. УТИЛИТЫ
--==========================================================
local function getHRP()
    local ch = LP.Character
    return ch and ch:FindFirstChild("HumanoidRootPart")
end
local function getHum()
    local ch = LP.Character
    return ch and ch:FindFirstChild("Humanoid")
end

local function find(parent, path)
    if not parent then return nil end
    local cur = parent
    for _, part in ipairs(path:split("/")) do
        cur = cur:FindFirstChild(part)
        if not cur then return nil end
    end
    return cur
end

local function tpTo(pos)
    local hrp = getHRP()
    if hrp then hrp.CFrame = CFrame.new(pos) end
end

local function tweenTo(pos, speed)
    local hrp = getHRP()
    if not hrp then return end
    speed = speed or 300
    local dist = (hrp.Position - pos).Magnitude
    local tw = game:GetService("TweenService"):Create(
        hrp, TweenInfo.new(dist / speed, Enum.EasingStyle.Linear),
        {CFrame = CFrame.new(pos)})
    tw:Play()
    tw.Completed:Wait()
end

--==========================================================
-- 3. ПОИСК БРЕЙНРОТОВ И БАЗЫ
--==========================================================
-- Ищем контейнер с брейнротами. В разных версиях может лежать
-- в Workspace.Brainrots, Workspace.Animals, Workspace.Models и т.д.
local function getBrainrotRoot()
    for _, name in ipairs({"Brainrots", "Animals", "Brainrot", "Entities"}) do
        local root = WS:FindFirstChild(name)
        if root then return root end
    end
    return WS
end

-- Собираем список брейнротов с их редкостью и позицией
local function getBrainrots()
    local out = {}
    local root = getBrainrotRoot()
    for _, obj in ipairs(root:GetChildren()) do
        if obj:IsA("Model") then
            local hrp = obj:FindFirstChild("HumanoidRootPart")
                or obj:FindFirstChild("Handle")
            if hrp then
                local rarity = "Common"
                local rv = obj:FindFirstChild("Rarity")
                    or obj:FindFirstChild("RarityValue")
                if rv and rv:IsA("StringValue") then rarity = rv.Value end
                local owner = obj:FindFirstChild("Owner")
                local ownerVal = owner and owner.Value
                out[#out + 1] = {
                    model = obj,
                    pos = hrp.Position,
                    rarity = rarity,
                    owner = ownerVal,
                }
            end
        end
    end
    return out
end

-- Находим свою базу (Plot). Ищем по имени игрока или по Owner.
local function getMyPlot()
    local plots = WS:FindFirstChild("Plots")
        or WS:FindFirstChild("Bases")
        or WS:FindFirstChild("Plot")
    if not plots then return nil end
    for _, plot in ipairs(plots:GetChildren()) do
        local owner = plot:FindFirstChild("Owner")
        if owner and owner.Value == LP then return plot end
        local sign = plot:FindFirstChild("PlotSign")
        if sign and sign:FindFirstChild("Name") then
            local nl = sign.Name:FindFirstChild("Name")
            if nl and nl.Value == LP.Name then return plot end
        end
    end
    return nil
end

-- Лучший цель для кражи: не наш, в радиусе, по фильтру редкости
local function getBestTarget(maxDist)
    local hrp = getHRP()
    if not hrp then return nil end
    local best, bestDist = nil, maxDist or 150
    for _, b in ipairs(getBrainrots()) do
        if b.owner ~= LP and Cfg.rarity[b.rarity] ~= false then
            local d = (b.pos - hrp.Position).Magnitude
            if d < bestDist then best, bestDist = b, d end
        end
    end
    return best
end

--==========================================================
-- 4. КРАЖА (ProximityPrompt + ремоут-фолбэк)
--==========================================================
local function tryRemoteSteal(brainrot)
    if not Cfg.steal.useRemote then return false end
    local remotes = REP:FindFirstChild("Remotes")
    if not remotes then return false end
    for _, name in ipairs({"Steal", "Claim", "Take", "Grab", "Collect", "StealBrainrot"}) do
        local r = remotes:FindFirstChild(name)
        if r then
            local ok = pcall(function()
                if r:IsA("RemoteFunction") then
                    r:InvokeServer(brainrot.model)
                else
                    r:FireServer(brainrot.model)
                end
            end)
            if ok then return true end
        end
    end
    return false
end

local function tryPromptSteal(brainrot)
    if not Cfg.steal.usePrompt then return false end
    local prompt = brainrot.model:FindFirstChild("ProximityPrompt", true)
        or find(brainrot.model, "PromptAttachment/ProximityPrompt")
    if not prompt then return false end
    local ok = pcall(function()
        prompt:InputHoldBegin()
        task.wait(0.05)
        prompt:InputHoldEnd()
    end)
    return ok
end

local function doSteal()
    local target = getBestTarget(150)
    if not target then return end
    local hrp = getHRP()
    if not hrp then return end
    -- подлетаем к брейнроту
    hrp.CFrame = CFrame.new(target.pos + Vector3.new(0, 3, 0))
    task.wait(0.12)
    -- пробуем промпт, потом ремоут, потом touch
    if not tryPromptSteal(target) then
        if not tryRemoteSteal(target) then
            if type(firetouchinterest) == "function" then
                pcall(function()
                    firetouchinterest(hrp, target.model, 0)
                    task.wait(0.05)
                    firetouchinterest(hrp, target.model, 1)
                end)
            end
        end
    end
    task.wait(Cfg.steal.interval)
end

--==========================================================
-- 5. СБОР ДЕНЕГ И БЛОКИРОВКА БАЗЫ
--==========================================================
local function doCollect()
    local plot = getMyPlot()
    if not plot then return end
    local hrp = getHRP()
    if not hrp then return end
    local podiums = plot:FindFirstChild("AnimalPodiums")
    if not podiums then return end
    for _, podium in ipairs(podiums:GetChildren()) do
        local prompt = podium:FindFirstChild("ProximityPrompt", true)
        if prompt then
            pcall(function()
                prompt:InputHoldBegin()
                task.wait(0.05)
                prompt:InputHoldEnd()
            end)
        end
    end
    task.wait(Cfg.collect.interval)
end

local function doLock()
    local plot = getMyPlot()
    if not plot then return end
    local hrp = getHRP()
    if not hrp then return end
    local hitbox = find(plot, "Purchases/PlotBlock/Hitbox")
    if not hitbox then return end
    local prompt = hitbox:FindFirstChild("ProximityPrompt", true)
    if prompt then
        pcall(function()
            prompt:InputHoldBegin()
            task.wait(0.05)
            prompt:InputHoldEnd()
        end)
    end
    task.wait(Cfg.lock.interval)
end

--==========================================================
-- 6. ЦИКЛЫ
--==========================================================
local running = true

task.spawn(function()
    while running do
        task.wait(0.2)
        if Cfg.steal.enabled then pcall(doSteal) end
    end
end)

task.spawn(function()
    while running do
        task.wait(0.3)
        if Cfg.collect.enabled then pcall(doCollect) end
    end
end)

task.spawn(function()
    while running do
        task.wait(0.2)
        if Cfg.lock.enabled then pcall(doLock) end
    end
end)

-- Движение
task.spawn(function()
    while running do
        task.wait(0.1)
        local hum = getHum()
        if hum then
            hum.WalkSpeed = Cfg.move.speed and Cfg.move.speedVal or 16
            hum.JumpPower = Cfg.move.jump and Cfg.move.jumpVal or 50
        end
        if Cfg.move.noclip then
            local ch = LP.Character
            if ch then
                for _, p in ipairs(ch:GetDescendants()) do
                    if p:IsA("BasePart") then p.CanCollide = false end
                end
            end
        end
    end
end)

-- Anti-AFK
task.spawn(function()
    while running do
        task.wait(60)
        if Cfg.misc.antiAfk and VIM then
            pcall(function()
                VIM:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
                task.wait(0.1)
                VIM:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
            end)
        end
    end
end)

--==========================================================
-- 7. ESP
--==========================================================
local espCache = {}

local function rarityColor(r)
    if r == "Secret" then return Color3.fromRGB(255, 50, 50)
    elseif r == "Brainrot God" then return Color3.fromRGB(255, 150, 0)
    elseif r == "Mythic" then return Color3.fromRGB(180, 80, 255)
    elseif r == "Legendary" then return Color3.fromRGB(255, 220, 80)
    else return Color3.fromRGB(200, 200, 200) end
end

task.spawn(function()
    while running do
        task.wait(0.4)
        local hrp = getHRP()
        if not hrp then task.wait(0.5) continue end

        -- очистка мёртвых
        for model, e in pairs(espCache) do
            if not model.Parent then
                if e.hl then pcall(function() e.hl:Destroy() end) end
                if e.bb then pcall(function() e.bb:Destroy() end) end
                espCache[model] = nil
            end
        end

        if Cfg.esp.brainrots then
            for _, b in ipairs(getBrainrots()) do
                local d = (b.pos - hrp.Position).Magnitude
                if d <= Cfg.esp.maxDist and Cfg.rarity[b.rarity] ~= false then
                    local e = espCache[b.model]
                    if not e then
                        e = {}
                        espCache[b.model] = e
                    end
                    local col = rarityColor(b.rarity)
                    if not e.hl then
                        e.hl = Instance.new("Highlight")
                        e.hl.Adornee = b.model
                        e.hl.FillColor = col
                        e.hl.OutlineColor = col
                        e.hl.FillTransparency = 0.7
                        e.hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                        e.hl.Parent = b.model
                    end
                    e.hl.Enabled = true
                    if not e.bb then
                        e.bb = Instance.new("BillboardGui")
                        e.bb.Size = UDim2.new(0, 160, 0, 30)
                        e.bb.AlwaysOnTop = true
                        e.bb.StudsOffset = Vector3.new(0, 3, 0)
                        local tl = Instance.new("TextLabel")
                        tl.Size = UDim2.new(1, 0, 1, 0)
                        tl.BackgroundTransparency = 1
                        tl.TextColor3 = col
                        tl.TextStrokeTransparency = 0
                        tl.Font = Enum.Font.Code
                        tl.TextSize = 12
                        tl.Parent = e.bb
                        e.bb.Parent = b.model
                        e.tl = tl
                    end
                    e.bb.Enabled = true
                    e.tl.Text = string.format("%s [%s] %dm", b.model.Name, b.rarity, math.floor(d))
                    e.tl.TextColor3 = col
                else
                    local e = espCache[b.model]
                    if e then
                        if e.hl then e.hl.Enabled = false end
                        if e.bb then e.bb.Enabled = false end
                    end
                end
            end
        else
            for _, e in pairs(espCache) do
                if e.hl then e.hl.Enabled = false end
                if e.bb then e.bb.Enabled = false end
            end
        end

        if Cfg.esp.players then
            for _, p in ipairs(Players:GetPlayers()) do
                if p == LP then continue end
                local ch = p.Character
                local phrp = ch and ch:FindFirstChild("HumanoidRootPart")
                if phrp then
                    local d = (phrp.Position - hrp.Position).Magnitude
                    if d <= Cfg.esp.maxDist then
                        local e = espCache[p]
                        if not e then
                            e = {}
                            espCache[p] = e
                        end
                        if not e.bb then
                            e.bb = Instance.new("BillboardGui")
                            e.bb.Size = UDim2.new(0, 140, 0, 24)
                            e.bb.AlwaysOnTop = true
                            e.bb.StudsOffset = Vector3.new(0, 3.5, 0)
                            local tl = Instance.new("TextLabel")
                            tl.Size = UDim2.new(1, 0, 1, 0)
                            tl.BackgroundTransparency = 1
                            tl.TextColor3 = Color3.fromRGB(100, 200, 255)
                            tl.TextStrokeTransparency = 0
                            tl.Font = Enum.Font.Code
                            tl.TextSize = 12
                            tl.Parent = e.bb
                            e.bb.Parent = phrp
                            e.tl = tl
                        end
                        e.bb.Enabled = true
                        e.tl.Text = string.format("%s %dm", p.Name, math.floor(d))
                    end
                end
            end
        end
    end
end)

--==========================================================
-- 8. GUI (свой, без библиотек)
--==========================================================
local parentGui = (gethui and gethui()) or game:GetService("CoreGui")
local old = parentGui:FindFirstChild("SABHubGui")
if old then old:Destroy() end

local sg = Instance.new("ScreenGui")
sg.Name = "SABHubGui"
sg.ResetOnSpawn = false
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
sg.Parent = parentGui

local main = Instance.new("Frame")
main.Size = UDim2.new(0, 480, 0, 340)
main.Position = UDim2.new(0.5, -240, 0.5, -170)
main.BackgroundColor3 = Color3.fromRGB(18, 18, 26)
main.BorderSizePixel = 0
main.Parent = sg
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)

-- Заголовок
local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 38)
header.BackgroundColor3 = Color3.fromRGB(28, 28, 40)
header.BorderSizePixel = 0
header.Parent = main
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 10)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -80, 1, 0)
title.Position = UDim2.new(0, 12, 0, 0)
title.BackgroundTransparency = 1
title.Text = "Steal a Brainrot Hub"
title.TextColor3 = Color3.fromRGB(240, 240, 250)
title.Font = Enum.Font.GothamBold
title.TextSize = 15
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = header

local close = Instance.new("TextButton")
close.Size = UDim2.new(0, 28, 0, 28)
close.Position = UDim2.new(1, -34, 0, 5)
close.BackgroundColor3 = Color3.fromRGB(60, 60, 80)
close.BorderSizePixel = 0
close.Text = "×"
close.TextColor3 = Color3.fromRGB(240, 240, 250)
close.Font = Enum.Font.GothamBold
close.TextSize = 16
close.Parent = header
Instance.new("UICorner", close).CornerRadius = UDim.new(0, 6)
close.MouseButton1Click:Connect(function() sg.Enabled = false end)

-- Вкладки сверху
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -20, 0, 32)
tabBar.Position = UDim2.new(0, 10, 0, 44)
tabBar.BackgroundTransparency = 1
tabBar.Parent = main

local content = Instance.new("Frame")
content.Size = UDim2.new(1, -20, 1, -90)
content.Position = UDim2.new(0, 10, 0, 80)
content.BackgroundTransparency = 1
content.Parent = main

local pages = {}
local currentTab = nil

local function makeTab(name)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 100, 0, 28)
    btn.Position = UDim2.new(0, #pages * 104, 0, 0)
    btn.BackgroundColor3 = Color3.fromRGB(36, 36, 52)
    btn.BorderSizePixel = 0
    btn.Text = name
    btn.TextColor3 = Color3.fromRGB(220, 220, 235)
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 12
    btn.Parent = tabBar
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

    local page = Instance.new("Frame")
    page.Size = UDim2.new(1, 0, 1, 0)
    page.BackgroundTransparency = 1
    page.Parent = content
    page.Visible = false

    pages[#pages + 1] = {btn = btn, page = page, name = name}
    return page
end

local function switchTab(name)
    for _, p in ipairs(pages) do
        local active = p.name == name
        p.page.Visible = active
        p.btn.BackgroundColor3 = active and Color3.fromRGB(70, 110, 200)
            or Color3.fromRGB(36, 36, 52)
        if active then currentTab = p.page end
    end
end

-- Toggle
local function addToggle(page, y, label, state, cb)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 32)
    row.Position = UDim2.new(0, 0, 0, y)
    row.BackgroundColor3 = Color3.fromRGB(26, 26, 38)
    row.BorderSizePixel = 0
    row.Parent = page
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -70, 1, 0)
    lbl.Position = UDim2.new(0, 10, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = label
    lbl.TextColor3 = Color3.fromRGB(220, 220, 235)
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local sw = Instance.new("Frame")
    sw.Size = UDim2.new(0, 36, 0, 18)
    sw.Position = UDim2.new(1, -46, 0, 7)
    sw.BackgroundColor3 = state and Color3.fromRGB(70, 110, 200)
        or Color3.fromRGB(55, 55, 75)
    sw.BorderSizePixel = 0
    sw.Parent = row
    Instance.new("UICorner", sw).CornerRadius = UDim.new(0, 9)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, 14, 0, 14)
    knob.Position = state and UDim2.new(0, 20, 0, 2) or UDim2.new(0, 2, 0, 2)
    knob.BackgroundColor3 = Color3.fromRGB(240, 240, 250)
    knob.BorderSizePixel = 0
    knob.Parent = sw
    Instance.new("UICorner
