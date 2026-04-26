-- Paste into: StarterGui > ScreenGui > LocalScript
-- This version keeps your existing UI names and displays the new level/boss/weapon fields.

local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)

local player = Players.LocalPlayer
local screenGui = script.Parent

local healthLabel = screenGui:WaitForChild("HealthLabel")
local summonButton = screenGui:WaitForChild("SummonButton")
local shopButton = screenGui:WaitForChild("ShopButton")
local agentFrame = screenGui:WaitForChild("AgentFrame")
local shopFrame = screenGui:WaitForChild("ShopFrame")

local inputBox = agentFrame:WaitForChild("InputBox")
local createAgentButton = agentFrame:WaitForChild("CreateButton")
local buyWeaponButton = shopFrame:WaitForChild("BuyWeaponButton")

local remotes = ReplicatedStorage:WaitForChild("RemoteEvents")
local summonAgent = remotes:WaitForChild("SummonAgent")
local agentFeedback = remotes:WaitForChild("AgentFeedback")

screenGui.IgnoreGuiInset = true
agentFrame.Visible = false
shopFrame.Visible = false
shopButton.Visible = false
healthLabel.Visible = false

agentFrame.Position = UDim2.new(0, 20, 1, -430)
shopFrame.Position = UDim2.new(0, 20, 1, -430)

local oldStatus = agentFrame:FindFirstChild("StatusLabel")
if oldStatus then oldStatus:Destroy() end

local oldScroll = agentFrame:FindFirstChild("StatusScroll")
if oldScroll then oldScroll:Destroy() end

local statusScroll = Instance.new("ScrollingFrame")
statusScroll.Name = "StatusScroll"
statusScroll.Size = UDim2.new(1, -20, 0, 185)
statusScroll.Position = UDim2.new(0, 10, 0, 210)
statusScroll.BackgroundTransparency = 1
statusScroll.BorderSizePixel = 0
statusScroll.ScrollBarThickness = 6
statusScroll.CanvasSize = UDim2.new(0, 0, 0, 560)
statusScroll.Parent = agentFrame

local statusLabel = Instance.new("TextLabel")
statusLabel.Name = "StatusLabel"
statusLabel.Size = UDim2.new(1, -10, 0, 560)
statusLabel.Position = UDim2.new(0, 0, 0, 0)
statusLabel.BackgroundTransparency = 1
statusLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
statusLabel.TextWrapped = true
statusLabel.TextScaled = false
statusLabel.TextSize = 13
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextYAlignment = Enum.TextYAlignment.Top
statusLabel.Text = ""
statusLabel.FontFace = Font.new("rbxasset://fonts/families/Michroma.json")
statusLabel.Parent = statusScroll

local scoreLabel = agentFrame:FindFirstChild("ScoreLabel") or Instance.new("TextLabel")
scoreLabel.Name = "ScoreLabel"
scoreLabel.Size = UDim2.new(1, -20, 0, 30)
scoreLabel.Position = UDim2.new(0, 10, 0, 10)
scoreLabel.BackgroundTransparency = 1
scoreLabel.TextColor3 = Color3.fromRGB(120, 255, 120)
scoreLabel.TextWrapped = true
scoreLabel.TextScaled = false
scoreLabel.TextSize = 16
scoreLabel.TextXAlignment = Enum.TextXAlignment.Left
scoreLabel.Text = "Prompt Score: --"
scoreLabel.FontFace = Font.new("rbxasset://fonts/families/Michroma.json")
scoreLabel.Parent = agentFrame

local feedbackGui = player:WaitForChild("PlayerGui"):FindFirstChild("FeedbackOverlay") or Instance.new("ScreenGui")
feedbackGui.Name = "FeedbackOverlay"
feedbackGui.ResetOnSpawn = false
feedbackGui.Parent = player:WaitForChild("PlayerGui")

local successFlash = feedbackGui:FindFirstChild("SuccessFlash") or Instance.new("Frame")
successFlash.Name = "SuccessFlash"
successFlash.Size = UDim2.new(1, 0, 1, 0)
successFlash.BackgroundColor3 = Color3.fromRGB(50, 255, 100)
successFlash.BackgroundTransparency = 1
successFlash.BorderSizePixel = 0
successFlash.Parent = feedbackGui

local failFlash = feedbackGui:FindFirstChild("FailFlash") or Instance.new("Frame")
failFlash.Name = "FailFlash"
failFlash.Size = UDim2.new(1, 0, 1, 0)
failFlash.BackgroundColor3 = Color3.fromRGB(255, 50, 50)
failFlash.BackgroundTransparency = 1
failFlash.BorderSizePixel = 0
failFlash.Parent = feedbackGui

local function flash(frame)
	local tweenIn = TweenService:Create(frame, TweenInfo.new(0.18), { BackgroundTransparency = 0.62 })
	local tweenOut = TweenService:Create(frame, TweenInfo.new(0.4), { BackgroundTransparency = 1 })
	tweenIn:Play()
	tweenIn.Completed:Wait()
	tweenOut:Play()
end

local healthFrame = Instance.new("Frame")
healthFrame.Name = "HealthBarFrame"
healthFrame.Size = UDim2.new(0, 280, 0, 28)
healthFrame.Position = UDim2.new(1, -24, 0, 24)
healthFrame.AnchorPoint = Vector2.new(1, 0)
healthFrame.BackgroundColor3 = Color3.fromRGB(45, 22, 8)
healthFrame.BorderSizePixel = 0
healthFrame.Parent = screenGui

local healthCorner = Instance.new("UICorner")
healthCorner.CornerRadius = UDim.new(0, 8)
healthCorner.Parent = healthFrame

local healthFill = Instance.new("Frame")
healthFill.Name = "HealthFill"
healthFill.Size = UDim2.new(1, 0, 1, 0)
healthFill.BackgroundColor3 = Color3.fromRGB(60, 178, 75)
healthFill.BorderSizePixel = 0
healthFill.Parent = healthFrame

local fillCorner = Instance.new("UICorner")
fillCorner.CornerRadius = UDim.new(0, 8)
fillCorner.Parent = healthFill

local barText = Instance.new("TextLabel")
barText.Size = UDim2.new(1, 0, 1, 0)
barText.BackgroundTransparency = 1
barText.TextColor3 = Color3.fromRGB(240, 240, 220)
barText.TextStrokeTransparency = 0.3
barText.Font = Enum.Font.GothamBold
barText.TextSize = 13
barText.Parent = healthFrame

local currentHealthConnection = nil

local function healthColor(percent)
	if percent > 0.6 then
		return Color3.fromRGB(60, 178, 75)
	elseif percent > 0.3 then
		return Color3.fromRGB(210, 165, 30)
	end
	return Color3.fromRGB(200, 45, 45)
end

local function updateHealth(character)
	local humanoid = character:WaitForChild("Humanoid", 5)
	if not humanoid then return end

	if currentHealthConnection then
		currentHealthConnection:Disconnect()
	end

	local function refresh()
		local percent = math.clamp(humanoid.Health / humanoid.MaxHealth, 0, 1)
		TweenService:Create(healthFill, TweenInfo.new(0.25), {
			Size = UDim2.new(percent, 0, 1, 0),
			BackgroundColor3 = healthColor(percent),
		}):Play()
		barText.Text = "Health  " .. math.ceil(humanoid.Health) .. " / " .. humanoid.MaxHealth
	end

	currentHealthConnection = humanoid.HealthChanged:Connect(refresh)
	refresh()
end

local function formatReasons(reasons)
	if typeof(reasons) ~= "table" or #reasons == 0 then return "" end
	return "\n\nWhy:\n" .. table.concat(reasons, " | ")
end

local function formatLine(label, value)
	if value == nil or value == "" then return "" end
	return "\n" .. label .. ": " .. tostring(value)
end

summonButton.MouseButton1Click:Connect(function()
	agentFrame.Visible = not agentFrame.Visible
	shopFrame.Visible = false
end)

shopButton.MouseButton1Click:Connect(function()
	shopFrame.Visible = not shopFrame.Visible
	agentFrame.Visible = false
end)

buyWeaponButton.MouseButton1Click:Connect(function()
	statusLabel.Text = "Weapons are prompt-driven. Level 1: bombs. Level 2: sword or bombs. Level 3: sword, bombs, or spells."
	statusLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
end)

local isSending = false

local function submitPrompt()
	if isSending then return end

	local prompt = inputBox.Text
	if prompt == "" then
		statusLabel.Text = "Write a prompt first."
		statusLabel.TextColor3 = Color3.fromRGB(255, 100, 100)
		return
	end

	isSending = true
	statusScroll.CanvasPosition = Vector2.new(0, 0)
	statusLabel.Text = "GX10 is judging your prompt..."
	statusLabel.TextColor3 = Color3.fromRGB(255, 230, 120)
	summonAgent:FireServer(prompt)

	task.delay(4, function()
		isSending = false
	end)
end

createAgentButton.Active = true
createAgentButton.AutoButtonColor = true
createAgentButton.MouseButton1Click:Connect(submitPrompt)

agentFeedback.OnClientEvent:Connect(function(data)
	isSending = false

	if typeof(data) == "string" then
		statusLabel.Text = data
		statusLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
		return
	end

	local text = data.message or "No message."
	text ..= formatLine("Level", data.level)
	text ..= formatLine("Boss", data.bossName)
	text ..= formatLine("Agent", data.agentType)
	text ..= formatLine("Weapon", data.weapon)
	text ..= formatLine("Damage Type", data.weaponDamageType)
	text ..= formatLine("Allowed Weapons", data.allowedWeapons)
	text ..= "\nScore: " .. tostring(data.score or 0)
	text ..= formatReasons(data.reasons)

	if data.explanation and data.explanation ~= "" then
		text ..= "\n\nTip:\n" .. data.explanation
	end

	if data.flavorText and data.flavorText ~= "" then
		text ..= "\n\nScene:\n" .. data.flavorText
	end

	if data.bossTaunt and data.bossTaunt ~= "" then
		text ..= "\n\nBoss:\n" .. data.bossTaunt
	end

	if data.usedLLM ~= nil and data.status ~= "thinking" then
		text ..= "\nLLM: " .. tostring(data.usedLLM == true)
	end

	statusLabel.Text = text
	statusScroll.CanvasPosition = Vector2.new(0, 0)

	if data.status == "success" then
		statusLabel.TextColor3 = Color3.fromRGB(100, 255, 150)
		task.spawn(function() flash(successFlash) end)
	elseif data.status == "fail" then
		statusLabel.TextColor3 = Color3.fromRGB(255, 100, 100)
		task.spawn(function() flash(failFlash) end)
	elseif data.status == "thinking" then
		statusLabel.TextColor3 = Color3.fromRGB(255, 255, 100)
	elseif data.status == "cooldown" then
		statusLabel.TextColor3 = Color3.fromRGB(255, 180, 80)
	else
		statusLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	end

	scoreLabel.Text = "Prompt Score: " .. tostring(data.score or "--") .. "%"
	local scoreValue = data.score or 0
	if scoreValue >= 80 then
		scoreLabel.TextColor3 = Color3.fromRGB(100, 255, 100)
	elseif scoreValue >= 50 then
		scoreLabel.TextColor3 = Color3.fromRGB(255, 255, 100)
	else
		scoreLabel.TextColor3 = Color3.fromRGB(255, 100, 100)
	end
end)

if player.Character then
	updateHealth(player.Character)
end

player.CharacterAdded:Connect(updateHealth)

print("Dungeon Agents LocalScript loaded with level/boss/weapon feedback.")
