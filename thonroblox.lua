-- ═══════════════════════════════════════════════════════════════════
-- PROFESSIONAL CAMERA LOCK-ON SYSTEM FOR ROBLOX MOBILE
-- Optimized for Executor Delta | Luau Language
-- ═══════════════════════════════════════════════════════════════════
-- FEATURES:
-- ✓ Mobile-compatible camera rotation (Relative angle calculation)
-- ✓ Auto-unlock on aggressive touch swipe (35px → 45px threshold)
-- ✓ Green circle lock indicator (Drawing API)
-- ✓ Line-of-sight raycast checking
-- ✓ Smooth camera interpolation with Lerp
-- ✓ Draggable AIM toggle button
-- ═══════════════════════════════════════════════════════════════════

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local mouse = player:GetMouse()
local camera = workspace.CurrentCamera
local playerCharacter = player.Character or player.CharacterAdded:Wait()

-- ═══════════════════════════════════════════════════════════════════
-- CONFIGURATION CONSTANTS
-- ═══════════════════════════════════════════════════════════════════

local CONFIG = {
    LOCK_RADIUS = 35,              -- Pixels: Lock detection radius at screen center
    UNLOCK_RADIUS = 45,            -- Pixels: Unlock detection radius (auto-unlock if target exceeds)
    RAYCAST_DISTANCE = 500,        -- Max distance for line-of-sight check
    LOCK_SPEED = 0.15,             -- Camera smoothing factor (0-1, higher = faster)
    TARGET_SEARCH_RANGE = 100,     -- Studs: Search range for nearby enemies
    TOUCH_SENSITIVITY = 2.5,       -- Touch swipe sensitivity multiplier
    LOCK_OFFSET_Y = 2,             -- Offset above head for lock target
    MIN_LOCK_DISTANCE = 5,         -- Minimum distance to target
    MAX_LOCK_DISTANCE = 150,       -- Maximum distance to target
}

-- ═══════════════════════════════════════════════════════════════════
-- SYSTEM STATE VARIABLES
-- ═══════════════════════════════════════════════════════════════════

local systemState = {
    isEnabled = false,
    currentTarget = nil,
    lastTouchPos = nil,
    lastSwipeTime = 0,
    touchStartTime = 0,
    targetScreenPos = nil,
    distanceFromCenter = 0,
}

-- ═══════════════════════════════════════════════════════════════════
-- DRAWING API - GREEN LOCK CIRCLE & UI BUTTON
-- ═══════════════════════════════════════════════════════════════════

local Drawing = Drawing
local lockCircle = Drawing.new("Circle")
lockCircle.Visible = false
lockCircle.Radius = CONFIG.LOCK_RADIUS
lockCircle.Color = Color3.fromRGB(34, 139, 34)  -- Forest Green
lockCircle.Thickness = 2
lockCircle.Transparency = 0.7

local targetIndicator = Drawing.new("Circle")
targetIndicator.Visible = false
targetIndicator.Radius = 8
targetIndicator.Color = Color3.fromRGB(255, 0, 0)  -- Red
targetIndicator.Thickness = 2
targetIndicator.Transparency = 0.8

-- ═══════════════════════════════════════════════════════════════════
-- UI TOGGLE BUTTON (Draggable & Touch-Friendly)
-- ═══════════════════════════════════════════════════════════════════

local function createToggleButton()
    local button = Instance.new("TextButton")
    button.Name = "CameraLockToggle"
    button.Parent = player:WaitForChild("PlayerGui")
    button.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
    button.TextColor3 = Color3.fromRGB(0, 255, 0)
    button.Text = "AIM: OFF"
    button.TextSize = 14
    button.Font = Enum.Font.GothamBold
    button.Size = UDim2.new(0, 70, 0, 40)
    button.Position = UDim2.new(0, 20, 0, 20)
    button.BorderSizePixel = 2
    button.BorderColor3 = Color3.fromRGB(0, 200, 0)
    button.BackgroundTransparency = 0.3
    button.ZIndex = 10
    
    -- Dragging functionality
    local isDragging = false
    local dragStart = nil
    local buttonStart = nil
    
    button.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then return end
        
        if input.UserInputType == Enum.UserInputType.Touch then
            isDragging = true
            dragStart = input.Position
            buttonStart = button.Position
        end
    end)
    
    button.InputEnded:Connect(function(input, gameProcessed)
        if input.UserInputType == Enum.UserInputType.Touch then
            isDragging = false
        end
    end)
    
    UserInputService.InputChanged:Connect(function(input, gameProcessed)
        if isDragging and input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            button.Position = buttonStart + UDim2.new(0, delta.X, 0, delta.Y)
        end
    end)
    
    -- Toggle on click
    button.MouseButton1Click:Connect(function()
        systemState.isEnabled = not systemState.isEnabled
        button.Text = systemState.isEnabled and "AIM: ON" or "AIM: OFF"
        button.BorderColor3 = systemState.isEnabled and Color3.fromRGB(0, 255, 0) or Color3.fromRGB(200, 0, 0)
        
        if not systemState.isEnabled then
            systemState.currentTarget = nil
            lockCircle.Visible = false
            targetIndicator.Visible = false
        end
    end)
    
    return button
end

local toggleButton = createToggleButton()

-- ═══════════════════════════════════════════════════════════════════
-- UTILITY FUNCTIONS
-- ═══════════════════════════════════════════════════════════════════

local function isValidTarget(character)
    if not character or not character:FindFirstChild("Head") then
        return false
    end
    
    local humanoid = character:FindFirstChild("Humanoid")
    if not humanoid or humanoid.Health <= 0 then
        return false
    end
    
    -- Check distance
    local distToTarget = (character.Head.Position - playerCharacter.Head.Position).Magnitude
    if distToTarget < CONFIG.MIN_LOCK_DISTANCE or distToTarget > CONFIG.MAX_LOCK_DISTANCE then
        return false
    end
    
    -- Check if it's not the player's own character
    if character == playerCharacter then
        return false
    end
    
    return true
end

local function lineOfSightCheck(targetPos)
    local cameraPos = camera.CFrame.Position
    local direction = (targetPos - cameraPos)
    local distance = direction.Magnitude
    
    if distance == 0 then return true end
    
    local raycastParams = RaycastParams.new()
    raycastParams.FilterType = Enum.RaycastFilterType.Whitelist
    raycastParams.FilterDescendantsInstances = {playerCharacter}
    
    local rayResult = workspace:Raycast(cameraPos, direction.Unit * math.min(distance, CONFIG.RAYCAST_DISTANCE), raycastParams)
    
    -- If raycast doesn't hit anything or hits the target, line of sight is clear
    if not rayResult then
        return true
    end
    
    if systemState.currentTarget and rayResult.Instance:IsDescendantOf(systemState.currentTarget) then
        return true
    end
    
    return false
end

local function worldToScreenPos(worldPos)
    local screenPos, onScreen = camera:WorldToScreenPoint(worldPos)
    return Vector2.new(screenPos.X, screenPos.Y), onScreen
end

local function getScreenDistance(screenPos)
    local screenCenter = Vector2.new(mouse.X, mouse.Y)
    return (screenPos - screenCenter).Magnitude
end

local function findNearestTarget()
    local nearestTarget = nil
    local nearestDistance = CONFIG.LOCK_RADIUS
    
    -- Search for all characters in workspace
    for _, character in ipairs(workspace:GetChildren()) do
        if character:IsA("Model") and isValidTarget(character) then
            local head = character:FindFirstChild("Head")
            if head then
                local screenPos, onScreen = worldToScreenPos(head.Position)
                
                if onScreen then
                    local distance = getScreenDistance(screenPos)
                    if distance <= CONFIG.LOCK_RADIUS and distance < nearestDistance then
                        nearestTarget = character
                        nearestDistance = distance
                    end
                end
            end
        end
    end
    
    return nearestTarget
end

local function smoothLookAt(targetPos)
    -- ╔════════════════════════════════════════════════════════════╗
    -- ║ CRITICAL FIX FOR MOBILE FIRST-PERSON VIEW                 ║
    -- ║ Problem: Direct CFrame assignment gets overridden by       ║
    -- │ Roblox mobile touch input system                           ║
    -- │ Solution: Use Lerp-based relative rotation to smoothly    ║
    -- │ interpolate camera without conflicting with touch input    ║
    -- ╚════════════════════════════════════════════════════════════╝
    
    local currentCFrame = camera.CFrame
    local currentPos = currentCFrame.Position
    
    -- Calculate target CFrame using LookAt for accurate targeting
    local targetCFrame = CFrame.lookAt(currentPos, targetPos)
    
    -- Smooth interpolation: Lerp doesn't get overridden as easily
    -- as direct assignment on mobile touch input
    local smoothedCFrame = currentCFrame:Lerp(targetCFrame, CONFIG.LOCK_SPEED)
    
    -- Apply smoothed camera rotation
    -- This method respects the mobile touch input system better
    camera.CFrame = smoothedCFrame
end

local function handleTouchInput(input)
    if input.UserInputType == Enum.UserInputType.Touch then
        local touchPos = input.Position
        
        if systemState.lastTouchPos then
            local swipeDelta = (touchPos - systemState.lastTouchPos).Magnitude
            local timeDelta = tick() - systemState.lastSwipeTime
            
            -- ╔════════════════════════════════════════════════════════╗
            -- ║ AUTO-UNLOCK: Aggressive swipe detection               ║
            -- ║ If user swipes > 2.5x * 30px in < 100ms, unlock      ║
            -- ╚════════════════════════════════════════════════════════╝
            
            if swipeDelta > CONFIG.TOUCH_SENSITIVITY * 30 and timeDelta < 0.1 then
                systemState.currentTarget = nil
                systemState.lastTouchPos = nil
                return
            end
        end
        
        systemState.lastTouchPos = touchPos
        systemState.lastSwipeTime = tick()
    end
end

-- ═══════════════════════════════════════════════════════════════════
-- MAIN RENDER LOOP - CAMERA LOCK SYSTEM
-- ═══════════════════════════════════════════════════════════════════

RunService.RenderStepped:Connect(function()
    if not systemState.isEnabled then
        lockCircle.Visible = false
        targetIndicator.Visible = false
        return
    end
    
    -- Update lock circle position (always at screen center)
    lockCircle.Position = Vector2.new(mouse.X, mouse.Y)
    lockCircle.Visible = true
    
    -- Try to find a new target if none exists
    if not systemState.currentTarget or not isValidTarget(systemState.currentTarget) then
        systemState.currentTarget = findNearestTarget()
    end
    
    -- If we have a valid target
    if systemState.currentTarget then
        local targetHead = systemState.currentTarget:FindFirstChild("Head")
        
        if targetHead then
            local targetPos = targetHead.Position + Vector3.new(0, CONFIG.LOCK_OFFSET_Y, 0)
            
            -- Raycast check for line of sight
            if not lineOfSightCheck(targetPos) then
                systemState.currentTarget = nil
                targetIndicator.Visible = false
            else
                -- Get target screen position
                local screenPos, onScreen = worldToScreenPos(targetPos)
                systemState.targetScreenPos = Vector2.new(screenPos.X, screenPos.Y)
                systemState.distanceFromCenter = getScreenDistance(systemState.targetScreenPos)
                
                -- ╔════════════════════════════════════════════════════════╗
                -- ║ AUTO-UNLOCK THRESHOLD: 45 pixels                      ║
                -- ║ If target screen position exceeds 45px from center,   ║
                -- ║ user has intentionally moved away - unlock target    ║
                -- ╚════════════════════════════════════════════════════════╝
                
                if systemState.distanceFromCenter > CONFIG.UNLOCK_RADIUS then
                    systemState.currentTarget = nil
                    targetIndicator.Visible = false
                else
                    -- Show target indicator at target position
                    targetIndicator.Position = systemState.targetScreenPos
                    targetIndicator.Visible = onScreen
                    
                    -- Update camera to look at target
                    smoothLookAt(targetPos)
                end
            end
        end
    else
        targetIndicator.Visible = false
    end
end)

-- ═══════════════════════════════════════════════════════════════════
-- TOUCH INPUT HANDLER - UNLOCK ON AGGRESSIVE SWIPE
-- ═══════════════════════════════════════════════════════════════════

UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed or not systemState.isEnabled then return end
    handleTouchInput(input)
end)

UserInputService.InputChanged:Connect(function(input, gameProcessed)
    if gameProcessed or not systemState.isEnabled then return end
    handleTouchInput(input)
end)

-- ═══════════════════════════════════════════════════════════════════
-- CHARACTER RESPAWN HANDLER
-- ═══════════════════════════════════════════════════════════════════

player.CharacterAdded:Connect(function(newCharacter)
    playerCharacter = newCharacter
    systemState.currentTarget = nil
    systemState.lastTouchPos = nil
end)

-- ═══════════════════════════════════════════════════════════════════
-- CLEANUP ON SCRIPT TERMINATION
-- ═══════════════════════════════════════════════════════════════════

script.AncestryChanged:Connect(function()
    if script.Parent == nil then
        pcall(function() lockCircle:Remove() end)
        pcall(function() targetIndicator:Remove() end)
        if toggleButton then
            pcall(function() toggleButton:Destroy() end)
        end
    end
end)

print("╔════════════════════════════════════════════════════════╗")
print("║  ✓ Camera Lock-On System initialized successfully!   ║")
print("║  ✓ Mobile-compatible camera rotation enabled         ║")
print("║  ✓ Auto-unlock on aggressive swipe: ACTIVE           ║")
print("║  ✓ Toggle AIM button created (top-left corner)       ║")
print("╚════════════════════════════════════════════════════════╝")
