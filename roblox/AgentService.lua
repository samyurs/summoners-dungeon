-- Paste into: ServerScriptService > AgentService
-- Roblox chooses the nearest boss, validates level weapons, spawns a visible
-- NPC agent, and sends level/boss/weapon context to the Python/FastAPI backend.

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local Debris = game:GetService("Debris")

local remoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local summonAgent = remoteEvents:WaitForChild("SummonAgent")
local agentFeedback = remoteEvents:WaitForChild("AgentFeedback")

local URL = "http://100.120.25.112:8000/agent"
local COOLDOWN_SECONDS = 3
local BOSS_MAX_HEALTH = 300
local INVALID_PROMPT_DAMAGE = 18
local lastCast = {}

local BOSS_CONFIG = {
	{
		level = 1,
		name = "Gorilla",
		modelName = "Boss1",
		allowedWeapons = { bomb = true },
		allowedWeaponText = "bombs",
		bossAttackName = "Gorilla smash",
	},
	{
		level = 2,
		name = "Pokey guy",
		modelName = "Boss2",
		allowedWeapons = { sword = true, bomb = true },
		allowedWeaponText = "sword or bombs",
		bossAttackName = "spike earthquake",
	},
	{
		level = 3,
		name = "Crocodile",
		modelName = "Boss3",
		allowedWeapons = { sword = true, bomb = true, spell = true },
		allowedWeaponText = "sword, bombs, or spells",
		bossAttackName = "slash attack",
	},
}

local AGENT_STYLE = {
	Bomber = {
		color = Color3.fromRGB(255, 105, 35),
		accent = Color3.fromRGB(255, 230, 120),
		material = Enum.Material.Neon,
		label = "BOMBER",
	},
	Warrior = {
		color = Color3.fromRGB(80, 220, 255),
		accent = Color3.fromRGB(230, 245, 255),
		material = Enum.Material.Metal,
		label = "WARRIOR",
	},
	Ranger = {
		color = Color3.fromRGB(255, 230, 80),
		accent = Color3.fromRGB(120, 255, 150),
		material = Enum.Material.SmoothPlastic,
		label = "RANGER",
	},
	Tank = {
		color = Color3.fromRGB(60, 145, 255),
		accent = Color3.fromRGB(200, 230, 255),
		material = Enum.Material.Metal,
		label = "TANK",
	},
	Healer = {
		color = Color3.fromRGB(80, 255, 130),
		accent = Color3.fromRGB(255, 255, 255),
		material = Enum.Material.Neon,
		label = "HEALER",
	},
	FailedAgent = {
		color = Color3.fromRGB(255, 45, 45),
		accent = Color3.fromRGB(60, 0, 0),
		material = Enum.Material.Neon,
		label = "FAILED",
	},
}

local WEAPON_DAMAGE = {
	bomb = {
		display = "bomb",
		verb = "explosion damage",
		multiplier = 1.0,
		color = Color3.fromRGB(255, 110, 25),
		size = 18,
	},
	sword = {
		display = "sword",
		verb = "slashing damage",
		multiplier = 1.0,
		color = Color3.fromRGB(90, 220, 255),
		size = 11,
	},
	spell = {
		display = "spell",
		verb = "spell damage",
		multiplier = 1.0,
		color = Color3.fromRGB(175, 95, 255),
		size = 14,
	},
}

local COUNTER_ATTACKS = {
	{ impact = "low", damage = 10 },
	{ impact = "medium", damage = 22 },
	{ impact = "heavy", damage = 38 },
}

local function containsAny(text, words)
	for _, word in ipairs(words) do
		if string.find(text, word, 1, true) then
			return true
		end
	end
	return false
end

local function detectWeapon(prompt)
	local p = string.lower(prompt or "")

	if containsAny(p, { "bomb", "explode", "explosion", "blast", "detonate" }) then
		return "bomb"
	end

	if containsAny(p, { "sword", "slash", "slice", "blade", "stab", "cut" }) then
		return "sword"
	end

	if containsAny(p, { "spell", "magic", "cast", "fireball", "lightning", "arcane" }) then
		return "spell"
	end

	return nil
end

local function getModelRoot(model)
	if not model then return nil end
	if model:IsA("BasePart") then return model end
	return model.PrimaryPart
		or model:FindFirstChild("HumanoidRootPart")
		or model:FindFirstChild("RootPart")
		or model:FindFirstChild("Head")
		or model:FindFirstChildWhichIsA("BasePart")
end

local function getBossHumanoid(boss)
	if boss and boss:IsA("Model") then
		return boss:FindFirstChildOfClass("Humanoid")
	end
	return nil
end

local function getBossHealth(boss)
	local humanoid = getBossHumanoid(boss)
	if humanoid then
		if not boss:GetAttribute("DungeonHealthInitialized") then
			humanoid.MaxHealth = BOSS_MAX_HEALTH
			humanoid.Health = BOSS_MAX_HEALTH
			boss:SetAttribute("DungeonHealthInitialized", true)
		end
		return humanoid.Health, humanoid.MaxHealth
	end

	if boss then
		if not boss:GetAttribute("DungeonHealthInitialized") then
			boss:SetAttribute("MaxHealth", BOSS_MAX_HEALTH)
			boss:SetAttribute("Health", BOSS_MAX_HEALTH)
			boss:SetAttribute("DungeonHealthInitialized", true)
		end
		return boss:GetAttribute("Health") or 500, boss:GetAttribute("MaxHealth") or 500
	end

	return 500, 500
end

local function setBossHealth(boss, value)
	local humanoid = getBossHumanoid(boss)
	if humanoid then
		humanoid.Health = math.max(0, value)
	elseif boss then
		boss:SetAttribute("Health", math.max(0, value))
	end
end

local function getBossEntries()
	local entries = {}
	for _, config in ipairs(BOSS_CONFIG) do
		local model = Workspace:FindFirstChild(config.modelName)
		if model then
			getBossHealth(model)
			table.insert(entries, {
				config = config,
				model = model,
				root = getModelRoot(model),
			})
		end
	end
	return entries
end

local function getNearestBoss(player)
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if not hrp then return nil end

	local best = nil
	local bestDistance = math.huge

	for _, entry in ipairs(getBossEntries()) do
		if entry.root then
			local distance = (hrp.Position - entry.root.Position).Magnitude
			if distance < bestDistance then
				best = entry
				bestDistance = distance
			end
		end
	end

	if best then
		best.distance = bestDistance
	end

	return best
end

local function sendFeedback(player, data, boss)
	local hp, maxHp = getBossHealth(boss)
	data.bossHealth = hp
	data.bossMaxHealth = maxHp
	agentFeedback:FireClient(player, data)
end

local function callBackend(prompt, bossEntry, weapon)
	local ok, result = pcall(function()
		local response = HttpService:PostAsync(
			URL,
			HttpService:JSONEncode({
				prompt = prompt,
				level = bossEntry.config.level,
				bossName = bossEntry.config.name,
				weapon = weapon,
			}),
			Enum.HttpContentType.ApplicationJson
		)
		return HttpService:JSONDecode(response)
	end)

	if ok and result then
		return result
	end

	return {
		fail = true,
		agentType = "FailedAgent",
		behavior = "fail_unsafely",
		damage = 0,
		selfDamage = 30,
		score = 0,
		message = "Backend failed. Check GX10 server.",
		reasons = { "Roblox could not reach the GX10 backend." },
		bossTaunt = "The boss could not reach the AI backend.",
		explanation = "Check URL, port 8000, backend terminal, HTTP settings, and Tailscale.",
		flavorText = "The dungeon signal flickers and the summon collapses.",
		bossDamage = 30,
		usedLLM = false,
	}
end

local function damagePlayer(player, amount)
	local character = player.Character
	if not character then return end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and amount and amount > 0 then
		humanoid:TakeDamage(amount)
	end
end

local function makePart(name, size, color, material)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function addBillboard(model, root, text, color)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "AgentName"
	billboard.Size = UDim2.new(0, 160, 0, 40)
	billboard.StudsOffset = Vector3.new(0, 4, 0)
	billboard.Adornee = root
	billboard.AlwaysOnTop = true
	billboard.Parent = model

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.2
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = billboard
end

local function addAgentProp(model, root, agentType, weapon, style)
	if agentType == "Bomber" or weapon == "bomb" then
		local bomb = makePart("BombPack", Vector3.new(1.2, 1.2, 1.2), Color3.fromRGB(25, 25, 25), Enum.Material.Metal)
		bomb.Shape = Enum.PartType.Ball
		bomb.CFrame = root.CFrame * CFrame.new(0, 0.2, 1.2)
		bomb.Parent = model
	elseif agentType == "Tank" then
		local shield = makePart("Shield", Vector3.new(2.6, 3, 0.25), style.accent, Enum.Material.Metal)
		shield.CFrame = root.CFrame * CFrame.new(-1.8, 0, -0.8)
		shield.Parent = model
	elseif agentType == "Healer" or weapon == "spell" then
		local staff = makePart("SpellStaff", Vector3.new(0.25, 4.2, 0.25), style.accent, Enum.Material.Neon)
		staff.CFrame = root.CFrame * CFrame.new(1.7, 0, -0.3)
		staff.Parent = model
	elseif agentType == "Ranger" then
		local bow = makePart("Bow", Vector3.new(0.25, 3.4, 0.25), style.accent, Enum.Material.Wood)
		bow.CFrame = root.CFrame * CFrame.new(1.5, 0, -0.4)
		bow.Parent = model
	else
		local sword = makePart("Sword", Vector3.new(0.3, 4, 0.3), style.accent, Enum.Material.Metal)
		sword.CFrame = root.CFrame * CFrame.new(1.6, 0, -0.4)
		sword.Parent = model
	end
end

local function createAgentCharacter(agentType, weapon, spawnPosition)
	local style = AGENT_STYLE[agentType] or AGENT_STYLE.Warrior

	local model = Instance.new("Model")
	model.Name = agentType .. "NPC"
	model.Parent = Workspace

	local root = makePart("HumanoidRootPart", Vector3.new(2, 2.2, 1), style.color, style.material)
	root.CFrame = CFrame.new(spawnPosition)
	root.Parent = model
	model.PrimaryPart = root

	local head = makePart("Head", Vector3.new(1.35, 1.35, 1.35), style.accent, Enum.Material.SmoothPlastic)
	head.Shape = Enum.PartType.Ball
	head.CFrame = root.CFrame * CFrame.new(0, 1.9, 0)
	head.Parent = model

	local leftArm = makePart("LeftArm", Vector3.new(0.45, 2.2, 0.45), style.color, style.material)
	leftArm.CFrame = root.CFrame * CFrame.new(-1.35, 0, 0)
	leftArm.Parent = model

	local rightArm = makePart("RightArm", Vector3.new(0.45, 2.2, 0.45), style.color, style.material)
	rightArm.CFrame = root.CFrame * CFrame.new(1.35, 0, 0)
	rightArm.Parent = model

	local leftLeg = makePart("LeftLeg", Vector3.new(0.5, 1.9, 0.5), style.color, style.material)
	leftLeg.CFrame = root.CFrame * CFrame.new(-0.45, -2, 0)
	leftLeg.Parent = model

	local rightLeg = makePart("RightLeg", Vector3.new(0.5, 1.9, 0.5), style.color, style.material)
	rightLeg.CFrame = root.CFrame * CFrame.new(0.45, -2, 0)
	rightLeg.Parent = model

	local light = Instance.new("PointLight")
	light.Color = style.color
	light.Brightness = agentType == "FailedAgent" and 8 or 5
	light.Range = 24
	light.Parent = root

	local aura = Instance.new("ParticleEmitter")
	aura.Color = ColorSequence.new(style.color)
	aura.Lifetime = NumberRange.new(0.4, 0.8)
	aura.Rate = agentType == "FailedAgent" and 60 or 22
	aura.Speed = NumberRange.new(1, 4)
	aura.SpreadAngle = Vector2.new(180, 180)
	aura.Parent = root

	addBillboard(model, root, style.label, style.accent)
	addAgentProp(model, root, agentType, weapon, style)

	return model
end

local function tweenModel(model, targetCFrame, duration)
	if not model.PrimaryPart then return end

	local start = model.PrimaryPart.CFrame
	local value = Instance.new("CFrameValue")
	value.Value = start

	local connection = value:GetPropertyChangedSignal("Value"):Connect(function()
		if model and model.Parent then
			model:PivotTo(value.Value)
		end
	end)

	local tween = TweenService:Create(
		value,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Value = targetCFrame }
	)

	tween:Play()
	tween.Completed:Wait()
	connection:Disconnect()
	value:Destroy()
end

local function makeBlast(position, weapon, failed)
	local weaponStyle = WEAPON_DAMAGE[weapon] or WEAPON_DAMAGE.sword
	local color = failed and Color3.fromRGB(255, 0, 0) or weaponStyle.color
	local size = failed and 12 or weaponStyle.size

	local blast = Instance.new("Part")
	blast.Name = "AgentImpact"
	blast.Shape = Enum.PartType.Ball
	blast.Size = Vector3.new(2, 2, 2)
	blast.Position = position
	blast.Anchored = true
	blast.CanCollide = false
	blast.Material = Enum.Material.Neon
	blast.Color = color
	blast.Transparency = 0.1
	blast.Parent = Workspace

	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = 8
	light.Range = 40
	light.Parent = blast

	TweenService:Create(
		blast,
		TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(size, size, size), Transparency = 1 }
	):Play()

	Debris:AddItem(blast, 0.7)
end

local function makeSlash(position, color)
	local slash = makePart("SlashArc", Vector3.new(0.3, 7, 7), color, Enum.Material.Neon)
	slash.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(45))
	slash.Transparency = 0.15
	slash.Parent = Workspace

	TweenService:Create(
		slash,
		TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1, Size = Vector3.new(0.1, 10, 10) }
	):Play()

	Debris:AddItem(slash, 0.5)
end

local function makeSpell(position)
	local ring = makePart("SpellCircle", Vector3.new(0.4, 12, 12), WEAPON_DAMAGE.spell.color, Enum.Material.Neon)
	ring.Shape = Enum.PartType.Cylinder
	ring.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	ring.Transparency = 0.25
	ring.Parent = Workspace

	TweenService:Create(
		ring,
		TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.2, 18, 18), Transparency = 1 }
	):Play()

	Debris:AddItem(ring, 0.7)
end

local function pulseBoss(boss)
	local root = getModelRoot(boss)
	if not root then return end

	local originalColor = root.Color
	TweenService:Create(root, TweenInfo.new(0.08), { Color = Color3.new(1, 1, 1) }):Play()
	task.wait(0.08)
	TweenService:Create(root, TweenInfo.new(0.18), { Color = originalColor }):Play()
end

local function showBossTaunt(boss, text)
	local root = getModelRoot(boss)
	if not root or not text or text == "" then return end

	local old = root:FindFirstChild("BossSpeechBubble")
	if old then old:Destroy() end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "BossSpeechBubble"
	billboard.Size = UDim2.new(0, 420, 0, 100)
	billboard.StudsOffset = Vector3.new(0, 16, 0)
	billboard.Adornee = root
	billboard.AlwaysOnTop = true
	billboard.Parent = root

	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(1, 0, 1, 0)
	frame.BackgroundColor3 = Color3.fromRGB(24, 18, 18)
	frame.BackgroundTransparency = 0.15
	frame.BorderColor3 = Color3.fromRGB(255, 50, 50)
	frame.BorderSizePixel = 2
	frame.Parent = billboard

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -20, 1, -10)
	label.Position = UDim2.new(0, 10, 0, 5)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 18
	label.TextWrapped = true
	label.Parent = frame

	Debris:AddItem(billboard, 3.5)
end

local function bossCounterAttack(player, boss, bossConfig)
	local profile = COUNTER_ATTACKS[math.random(1, #COUNTER_ATTACKS)]
	local amount = profile.damage

	local root = getModelRoot(boss)
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not hrp then
		damagePlayer(player, amount)
		return amount, profile.impact
	end

	if bossConfig.level == 2 then
		local warning = Instance.new("Part")
		warning.Name = "EarthquakeWarning"
		warning.Shape = Enum.PartType.Cylinder
		warning.Size = Vector3.new(0.4, 18, 18)
		warning.CFrame = CFrame.new(hrp.Position - Vector3.new(0, 2.7, 0)) * CFrame.Angles(0, 0, math.rad(90))
		warning.Anchored = true
		warning.CanCollide = false
		warning.Material = Enum.Material.Neon
		warning.Color = Color3.fromRGB(255, 225, 70)
		warning.Transparency = 0.45
		warning.Parent = Workspace
		Debris:AddItem(warning, 0.9)
	elseif bossConfig.level == 3 then
		makeSlash(hrp.Position + Vector3.new(0, 2, 0), Color3.fromRGB(255, 60, 60))
	else
		makeBlast(hrp.Position, "bomb", true)
	end

	damagePlayer(player, amount)
	return amount, profile.impact
end

local function runAgentAttack(player, data, bossEntry, weapon)
	local boss = bossEntry.model
	local bossConfig = bossEntry.config
	local bossRoot = getModelRoot(boss)
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")

	if not bossRoot or not hrp then
		return 0
	end

	local agentType = data.agentType or "Warrior"
	local spawnBase = Workspace:FindFirstChild("AgentSpawn")
	local spawnPos = spawnBase and spawnBase.Position or (hrp.Position + hrp.CFrame.LookVector * 8 + Vector3.new(0, 3, 0))
	local agent = createAgentCharacter(agentType, weapon, spawnPos + Vector3.new(0, 3, 0))
	local targetPos = bossRoot.Position + Vector3.new(0, 4, 0)

	task.spawn(function()
		tweenModel(agent, CFrame.lookAt(targetPos + Vector3.new(0, 0, -6), bossRoot.Position), 0.65)

		if data.fail then
			makeBlast(hrp.Position, weapon or "bomb", true)
			tweenModel(agent, CFrame.new(hrp.Position + Vector3.new(0, 4, 0)), 0.2)
		else
			if weapon == "sword" then
				makeSlash(bossRoot.Position + Vector3.new(0, 4, 0), WEAPON_DAMAGE.sword.color)
			elseif weapon == "spell" then
				makeSpell(bossRoot.Position + Vector3.new(0, 3, 0))
			else
				makeBlast(bossRoot.Position + Vector3.new(0, 4, 0), "bomb", false)
			end
			pulseBoss(boss)
		end

		task.wait(0.8)
		if agent and agent.Parent then
			agent:Destroy()
		end
	end)

	if data.fail then
		return 0
	end

	local baseDamage = tonumber(data.damage) or 0
	local weaponStyle = WEAPON_DAMAGE[weapon] or WEAPON_DAMAGE.sword
	local finalDamage = math.floor(baseDamage * weaponStyle.multiplier)
	local hp = getBossHealth(boss)
	setBossHealth(boss, hp - finalDamage)
	return finalDamage
end

local function validateWeapon(player, prompt, bossEntry)
	local weapon = detectWeapon(prompt)
	local config = bossEntry.config

	if not weapon then
		damagePlayer(player, INVALID_PROMPT_DAMAGE)
		local bossDamage, impact = bossCounterAttack(player, bossEntry.model, bossEntry.config)
		sendFeedback(player, {
			status = "fail",
			message = "Bad prompt. Choose a weapon for " .. config.name .. ": " .. config.allowedWeaponText .. ". You took " .. INVALID_PROMPT_DAMAGE .. " damage, then the boss landed a " .. impact .. " counterattack for " .. bossDamage .. ".",
			score = 0,
			reasons = { "No valid weapon was detected in the prompt." },
			bossName = config.name,
			level = config.level,
			allowedWeapons = config.allowedWeaponText,
			usedLLM = false,
		}, bossEntry.model)
		return nil
	end

	if not config.allowedWeapons[weapon] then
		damagePlayer(player, INVALID_PROMPT_DAMAGE)
		local bossDamage, impact = bossCounterAttack(player, bossEntry.model, bossEntry.config)
		sendFeedback(player, {
			status = "fail",
			message = "Wrong weapon for Level " .. config.level .. " (" .. config.name .. "). Use " .. config.allowedWeaponText .. ". You took " .. INVALID_PROMPT_DAMAGE .. " damage, then the boss landed a " .. impact .. " counterattack for " .. bossDamage .. ".",
			score = 0,
			reasons = {
				"Detected weapon: " .. weapon .. ".",
				"Allowed here: " .. config.allowedWeaponText .. ".",
			},
			bossName = config.name,
			level = config.level,
			allowedWeapons = config.allowedWeaponText,
			usedLLM = false,
		}, bossEntry.model)
		return nil
	end

	return weapon
end

local function onSummon(player, prompt)
	if not prompt or prompt == "" then
		damagePlayer(player, INVALID_PROMPT_DAMAGE)
		sendFeedback(player, {
			status = "fail",
			message = "Empty prompt. Your agent fizzled and you took " .. INVALID_PROMPT_DAMAGE .. " damage.",
			score = 0,
			reasons = { "Prompt box is empty." },
			usedLLM = false,
		})
		return
	end

	local now = os.clock()
	local last = lastCast[player.UserId]

	if last and now - last < COOLDOWN_SECONDS then
		local remaining = math.ceil(COOLDOWN_SECONDS - (now - last))
		sendFeedback(player, {
			status = "cooldown",
			message = "Cooldown active. Wait " .. remaining .. " second(s).",
			score = 0,
			reasons = { "Cooldown prevents prompt spam." },
			usedLLM = false,
		})
		return
	end

	local bossEntry = getNearestBoss(player)
	if not bossEntry then
		sendFeedback(player, {
			status = "fail",
			message = "No boss found nearby. Make sure Boss1, Boss2, Boss3, and your character exist.",
			score = 0,
			reasons = { "Nearest boss selection failed." },
			usedLLM = false,
		})
		return
	end

	local weapon = validateWeapon(player, prompt, bossEntry)
	if not weapon then return end

	lastCast[player.UserId] = now

	sendFeedback(player, {
		status = "thinking",
		message = "GX10 is judging your " .. WEAPON_DAMAGE[weapon].display .. " prompt against " .. bossEntry.config.name .. "...",
		score = 0,
		reasons = {},
		bossName = bossEntry.config.name,
		level = bossEntry.config.level,
		weapon = weapon,
		usedLLM = false,
	}, bossEntry.model)

	local data = callBackend(prompt, bossEntry, weapon)
	data.weapon = weapon
	data.weaponDamageType = data.damageType or WEAPON_DAMAGE[weapon].verb
	data.bossName = bossEntry.config.name
	data.level = bossEntry.config.level
	data.allowedWeapons = bossEntry.config.allowedWeaponText

	local dealtDamage = runAgentAttack(player, data, bossEntry, weapon)

	if data.fail then
		local selfDamage = tonumber(data.selfDamage) or 30
		damagePlayer(player, selfDamage)
		local bossDamage, impact = bossCounterAttack(player, bossEntry.model, bossEntry.config)
		showBossTaunt(bossEntry.model, data.bossTaunt)

		sendFeedback(player, {
			status = "fail",
			message = (data.message or "Prompt failed.") .. " Your agent misfired near " .. bossEntry.config.name .. ". You took " .. selfDamage .. " damage, then the boss landed a " .. impact .. " counterattack for " .. bossDamage .. " more.",
			score = data.score,
			reasons = data.reasons,
			explanation = data.explanation,
			flavorText = data.flavorText,
			bossTaunt = data.bossTaunt,
			agentType = data.agentType,
			weapon = weapon,
			weaponDamageType = data.weaponDamageType,
			bossName = bossEntry.config.name,
			level = bossEntry.config.level,
			usedLLM = data.usedLLM,
		}, bossEntry.model)
		return
	end

	local bossDamage, impact = bossCounterAttack(player, bossEntry.model, bossEntry.config)
	showBossTaunt(bossEntry.model, data.bossTaunt)

	sendFeedback(player, {
		status = "success",
		message = (data.message or "Agent succeeded.") .. " A " .. tostring(data.agentType) .. " hit " .. bossEntry.config.name .. " with " .. WEAPON_DAMAGE[weapon].verb .. " for " .. dealtDamage .. " damage. Boss countered with a " .. impact .. " " .. bossEntry.config.bossAttackName .. " for " .. bossDamage .. ".",
		score = data.score,
		reasons = data.reasons,
		explanation = data.explanation,
		flavorText = data.flavorText,
		bossTaunt = data.bossTaunt,
		agentType = data.agentType,
		weapon = weapon,
		weaponDamageType = data.weaponDamageType,
		bossName = bossEntry.config.name,
		level = bossEntry.config.level,
		usedLLM = data.usedLLM,
	}, bossEntry.model)
end

summonAgent.OnServerEvent:Connect(onSummon)

print("AgentService loaded: nearest-boss targeting, level weapons, and NPC agents enabled.")
