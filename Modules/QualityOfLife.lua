local RUI = RaimkUI
local module = {}

local eventFrame
local redErrorsHidden = false
local redErrorsWasRegistered

-- Profiles use the same CVars exposed by Blizzard's graphics panel. Projected
-- textures always stay enabled because they carry important combat telegraphs.
local graphicsProfiles = {
    competitiveFPS = {
        graphicsShadowQuality = "1", graphicsLiquidDetail = "1", graphicsParticleDensity = "3",
        graphicsSSAO = "0", graphicsDepthEffects = "0", graphicsComputeEffects = "0",
        graphicsOutlineMode = "1", graphicsTextureResolution = "2", graphicsSpellDensity = "1",
        graphicsProjectedTextures = "1", graphicsViewDistance = "5", graphicsEnvironmentDetail = "4",
        graphicsGroundClutter = "3", textureFilteringMode = "5", ffxGlow = "0", Contrast = "55",
    },
    balanced = {
        graphicsShadowQuality = "3", graphicsLiquidDetail = "2", graphicsParticleDensity = "4",
        graphicsSSAO = "2", graphicsDepthEffects = "1", graphicsComputeEffects = "1",
        graphicsOutlineMode = "2", graphicsTextureResolution = "2", graphicsSpellDensity = "2",
        graphicsProjectedTextures = "1", graphicsViewDistance = "7", graphicsEnvironmentDetail = "7",
        graphicsGroundClutter = "6", textureFilteringMode = "5", ffxGlow = "0", Contrast = "55",
    },
    clarityFPS = {
        graphicsShadowQuality = "2", graphicsLiquidDetail = "2", graphicsParticleDensity = "5",
        graphicsSSAO = "3", graphicsDepthEffects = "0", graphicsComputeEffects = "0",
        graphicsOutlineMode = "0", graphicsTextureResolution = "2", graphicsSpellDensity = "0",
        graphicsProjectedTextures = "1", graphicsViewDistance = "6", graphicsEnvironmentDetail = "6",
        graphicsGroundClutter = "6", textureFilteringMode = "5", ffxGlow = "0", Contrast = "55",
    },
    visualQuality = {
        graphicsShadowQuality = "5", graphicsLiquidDetail = "3", graphicsParticleDensity = "5",
        graphicsSSAO = "4", graphicsDepthEffects = "3", graphicsComputeEffects = "4",
        graphicsOutlineMode = "2", graphicsTextureResolution = "2", graphicsSpellDensity = "2",
        graphicsProjectedTextures = "1", graphicsViewDistance = "10", graphicsEnvironmentDetail = "10",
        graphicsGroundClutter = "10", textureFilteringMode = "5", ffxGlow = "1", Contrast = "50",
    },
}

local profileLabels = {
    competitiveFPS = "Competitive FPS",
    balanced = "Balanced",
    clarityFPS = "Clarity + FPS",
    visualQuality = "Visual Quality",
    custom = "Custom / Blizzard",
}

local function DB()
    return RaimkUIDB.qualityOfLife
end

local function GetCVarValue(name)
    if C_CVar and C_CVar.GetCVar then
        return C_CVar.GetCVar(name)
    end

    if GetCVar then
        return GetCVar(name)
    end
end

local function SetCVarValue(name, value)
    value = tostring(value)
    local current = GetCVarValue(name)
    if current == nil then
        return false
    end

    local currentNumber = tonumber(current)
    local desiredNumber = tonumber(value)
    if current == value or (currentNumber and desiredNumber and math.abs(currentNumber - desiredNumber) < 0.0001) then
        return true
    end

    if C_CVar and C_CVar.SetCVar then
        C_CVar.SetCVar(name, value)
    elseif SetCVar then
        SetCVar(name, value)
    end

    return true
end

local function ApplyManagedCVar(enabled, cvarName, enabledValue, previousKey)
    local db = DB()
    if enabled then
        local current = GetCVarValue(cvarName)
        if current == nil then
            return
        end

        if db[previousKey] == nil then
            db[previousKey] = current
        end
        SetCVarValue(cvarName, enabledValue)
    elseif db[previousKey] ~= nil then
        if db[previousKey] ~= false then
            SetCVarValue(cvarName, db[previousKey])
        end
        db[previousKey] = nil
    end
end

local function CaptureGraphicsProfile()
    local db = DB()
    db.graphicsBackup = db.graphicsBackup or {}
    for cvarName in pairs(graphicsProfiles.clarityFPS) do
        if db.graphicsBackup[cvarName] == nil then
            local value = GetCVarValue(cvarName)
            if value ~= nil then
                db.graphicsBackup[cvarName] = value
            end
        end
    end
end

local function ApplyGraphicsProfileValues(profile)
    local values = graphicsProfiles[profile]
    if not values then
        return false
    end
    for cvarName, value in pairs(values) do
        SetCVarValue(cvarName, value)
    end
    return true
end

function module:SetGraphicsProfile(profile)
    local db = DB()
    if graphicsProfiles[profile] then
        CaptureGraphicsProfile()
        db.graphicsProfile = profile
        ApplyGraphicsProfileValues(profile)
        return
    end

    if db.graphicsBackup then
        for cvarName, value in pairs(db.graphicsBackup) do
            SetCVarValue(cvarName, value)
        end
    end
    db.graphicsBackup = nil
    db.graphicsProfile = "custom"
end

function module:GetGraphicsProfileLabel(profile)
    return profileLabels[profile] or profileLabels.custom
end

local function HandleMerchant()
    local db = DB()

    if db.autoSellJunk and C_MerchantFrame and C_MerchantFrame.SellAllJunkItems then
        local canSell = not C_MerchantFrame.IsSellAllJunkEnabled or C_MerchantFrame.IsSellAllJunkEnabled()
        local hasJunk = not C_MerchantFrame.GetNumJunkItems or C_MerchantFrame.GetNumJunkItems() > 0
        if canSell and hasJunk then
            C_MerchantFrame.SellAllJunkItems()
        end
    end

    if CanMerchantRepair and CanMerchantRepair() then
        local cost, needed = 0, true
        if GetRepairAllCost then
            cost, needed = GetRepairAllCost()
        end
        if not needed or (cost or 0) <= 0 then
            return
        end

        local guildCanPay = false
        if db.autoRepairGuild and IsInGuild and IsInGuild()
            and CanGuildBankRepair and CanGuildBankRepair() then
            -- -1 means unlimited withdrawals (guild master).
            local allowance = GetGuildBankWithdrawMoney and GetGuildBankWithdrawMoney() or -1
            local bank = GetGuildBankMoney and GetGuildBankMoney() or cost
            guildCanPay = (allowance == -1 or allowance >= cost) and bank >= cost
        end

        if guildCanPay then
            RepairAllItems(true)
        elseif db.autoRepairPersonal and GetMoney() >= cost then
            -- Also the fallback when guild funds are not enough.
            RepairAllItems(false)
        end
    end
end

local function UpdateMerchantEvent()
    if not eventFrame then
        return
    end

    local db = DB()
    if db.autoSellJunk or db.autoRepairPersonal or db.autoRepairGuild then
        eventFrame:RegisterEvent("MERCHANT_SHOW")
    else
        eventFrame:UnregisterEvent("MERCHANT_SHOW")
    end
end

local function UpdateRedErrorMessages()
    if not UIErrorsFrame then
        return
    end

    local shouldHide = DB().hideRedErrorMessages == true
    if shouldHide == redErrorsHidden then
        return
    end

    if shouldHide then
        if redErrorsWasRegistered == nil then
            local ok, registered = pcall(UIErrorsFrame.IsEventRegistered,
                UIErrorsFrame, "UI_ERROR_MESSAGE")
            redErrorsWasRegistered = not ok
                or RUI.IsSecret(registered)
                or registered == true
        end
        UIErrorsFrame:UnregisterEvent("UI_ERROR_MESSAGE")
    else
        if redErrorsWasRegistered ~= false then
            UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE")
        end
        redErrorsWasRegistered = nil
    end
    redErrorsHidden = shouldHide
end

function module:OnLogin()
    eventFrame = CreateFrame("Frame")
    eventFrame:SetScript("OnEvent", HandleMerchant)
end

function module:Apply()
    UpdateMerchantEvent()
    UpdateRedErrorMessages()

    local db = DB()
    ApplyManagedCVar(db.maxCameraDistance, "cameraDistanceMaxZoomFactor", "2.6", "previousCameraDistance")
    ApplyManagedCVar(db.hdGraphics, "CameraReduceUnexpectedMovement", "1", "previousCameraMovement")
    ApplyManagedCVar(db.hdGraphics, "ResampleAlwaysSharpen", "1", "previousResampleSharpen")
    -- Graphics profiles are applied only when a profile button is pressed
    -- (SetGraphicsProfile). Re-applying them here overwrote any change the
    -- player later made in Blizzard's graphics menu on every login/click.
end

RUI.RegisterModule("qualityOfLife", module)
