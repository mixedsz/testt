-- Framework Detection
local ESX = nil
local QBCore = nil

if GetResourceState(Config.ESXgetSharedObject) == 'started' then
    ESX = exports[Config.ESXgetSharedObject]:getSharedObject()
elseif GetResourceState(Config.QBCoreGetCoreObject) == 'started' then
    QBCore = exports[Config.QBCoreGetCoreObject]:GetCoreObject()
end

-- Storage for chopshops and cooldowns
local ChopShops = {}
local ChopCooldowns = {}
local ChopPoints = {}
local IsChopping = false

-- Helper function to get player identifier
local function GetPlayerIdentifier()
    if ESX then
        return ESX.GetPlayerData().identifier
    elseif QBCore then
        return QBCore.Functions.GetPlayerData().citizenid
    end
    return nil
end

-- Load chopshops from server
local function LoadChopShops()
    lib.callback('devkit_chopshop:getChopShops', false, function(shops)
        ChopShops = shops or {}
        CreateChopPoints()
    end)
end

-- Create chop points for all chopshops
function CreateChopPoints()
    -- Remove existing points
    for _, point in pairs(ChopPoints) do
        if point then point:remove() end
    end
    ChopPoints = {}

    -- Create new points
    for id, shop in pairs(ChopShops) do
        if shop.chop_coords then
            local chopCoords = vector3(shop.chop_coords.x, shop.chop_coords.y, shop.chop_coords.z)
            local chopPoint = lib.points.new({
                coords = chopCoords,
                distance = 15.0,
                shopId = id,
                shopData = shop
            })

            chopPoint.isShowingTextUI = false
            chopPoint.lastTextUIType = nil

            function chopPoint:onEnter()
                -- This is called once when entering the point
            end

            function chopPoint:onExit()
                if self.isShowingTextUI then
                    lib.hideTextUI()
                    self.isShowingTextUI = false
                    self.lastTextUIType = nil
                end
            end

            function chopPoint:nearby()
                -- Draw ground marker
                DrawMarker(1, self.coords.x, self.coords.y, self.coords.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 5.0, 5.0, 1.0, 255, 165, 0, 100, false, true, 2, false, nil, nil, false)

                -- Check if player is close enough
                if self.currentDistance < 5.0 and not IsChopping then
                    local playerPed = PlayerPedId()
                    local cooldownRemaining = GetCooldownRemaining(self.shopId)
                    local currentTextUIType = nil

                    -- Check if player is in a vehicle
                    if IsPedInAnyVehicle(playerPed, false) then
                        local vehicle = GetVehiclePedIsIn(playerPed, false)
                        local driver = GetPedInVehicleSeat(vehicle, -1)

                        if driver == playerPed then
                            -- Determine which TextUI type to show (cooldown or chop)
                            if cooldownRemaining > 0 then
                                currentTextUIType = 'cooldown'
                            else
                                currentTextUIType = 'chop'
                            end

                            -- Only update TextUI if type changed (not every second for cooldown)
                            if currentTextUIType ~= self.lastTextUIType then
                                if self.isShowingTextUI then
                                    lib.hideTextUI()
                                end

                                if cooldownRemaining > 0 then
                                    lib.showTextUI('Chop Shop on cooldown. Wait ' .. cooldownRemaining .. ' more seconds.', {
                                        position = "right-center",
                                        icon = 'clock',
                                        iconColor = 'red'
                                    })
                                else
                                    lib.showTextUI('[E] - Chop Vehicle', {
                                        position = "right-center",
                                        icon = 'car-crash',
                                        iconColor = 'orange'
                                    })
                                end

                                self.isShowingTextUI = true
                                self.lastTextUIType = currentTextUIType
                            elseif currentTextUIType == 'cooldown' and self.isShowingTextUI then
                                -- Update cooldown text without hiding/showing
                                lib.showTextUI('Chop Shop on cooldown. Wait ' .. cooldownRemaining .. ' more seconds.', {
                                    position = "right-center",
                                    icon = 'clock',
                                    iconColor = 'red'
                                })
                            end

                            -- Check for E key press
                            if IsControlJustReleased(0, 38) then -- E key
                                if cooldownRemaining > 0 then
                                    lib.notify({
                                        title = 'Cooldown',
                                        description = 'Wait ' .. cooldownRemaining .. ' more seconds.',
                                        type = 'error'
                                    })
                                else
                                    lib.hideTextUI()
                                    self.isShowingTextUI = false
                                    self.lastTextUIType = nil
                                    StartChopping(self.shopId, vehicle)
                                end
                            end
                        else
                            if self.isShowingTextUI then
                                lib.hideTextUI()
                                self.isShowingTextUI = false
                                self.lastTextUIType = nil
                            end
                        end
                    else
                        -- Player is not in vehicle, but show cooldown if active
                        if cooldownRemaining > 0 then
                            currentTextUIType = 'cooldown_foot'

                            if currentTextUIType ~= self.lastTextUIType then
                                if self.isShowingTextUI then
                                    lib.hideTextUI()
                                end

                                lib.showTextUI('Chop Shop on cooldown. Wait ' .. cooldownRemaining .. ' more seconds.', {
                                    position = "right-center",
                                    icon = 'clock',
                                    iconColor = 'red'
                                })

                                self.isShowingTextUI = true
                                self.lastTextUIType = currentTextUIType
                            elseif currentTextUIType == 'cooldown_foot' and self.isShowingTextUI then
                                -- Update cooldown text without hiding/showing
                                lib.showTextUI('Chop Shop on cooldown. Wait ' .. cooldownRemaining .. ' more seconds.', {
                                    position = "right-center",
                                    icon = 'clock',
                                    iconColor = 'red'
                                })
                            end
                        else
                            if self.isShowingTextUI then
                                lib.hideTextUI()
                                self.isShowingTextUI = false
                                self.lastTextUIType = nil
                            end
                        end
                    end
                else
                    if self.isShowingTextUI then
                        lib.hideTextUI()
                        self.isShowingTextUI = false
                        self.lastTextUIType = nil
                    end
                end
            end

            ChopPoints[id] = chopPoint
        end
    end
end

-- Get cooldown remaining for a shop
function GetCooldownRemaining(shopId)
    if not ChopCooldowns[shopId] then
        return 0
    end
    
    local timeLeft = ChopCooldowns[shopId] - GetGameTimer()
    if timeLeft <= 0 then
        ChopCooldowns[shopId] = nil
        return 0
    end
    
    return math.ceil(timeLeft / 1000)
end

-- Start chopping a vehicle
function StartChopping(shopId, vehicle)
    if IsChopping then
        lib.notify({
            title = 'Error',
            description = 'You are already chopping a vehicle!',
            type = 'error'
        })
        return
    end

    local shop = ChopShops[shopId]
    if not shop then return end

    -- Check if vehicle is blacklisted
    local vehicleModel = GetEntityModel(vehicle)
    local vehicleName = GetDisplayNameFromVehicleModel(vehicleModel)
    
    for _, blacklisted in ipairs(Config.CarBlacklist) do
        if string.lower(vehicleName) == string.lower(blacklisted) then
            lib.notify({
                title = 'Error',
                description = 'This vehicle cannot be chopped!',
                type = 'error'
            })
            return
        end
    end

    -- Check if player owns/has access to this shop
    lib.callback('devkit_chopshop:canChopVehicle', false, function(canChop, message)
        if not canChop then
            lib.notify({
                title = 'Error',
                description = message,
                type = 'error'
            })
            return
        end

        -- Start chopping process
        IsChopping = true
        local playerPed = PlayerPedId()

        -- Freeze vehicle
        FreezeEntityPosition(vehicle, true)
        SetVehicleEngineOn(vehicle, false, false, true)

        -- Keep player in vehicle
        SetPedConfigFlag(playerPed, 184, true) -- Disable exiting vehicle

        lib.notify({
            title = 'Chopping Started',
            description = 'Stay in the vehicle while chopping!',
            type = 'info',
            duration = 5000
        })

        -- Chop parts one by one
        local parts = {
            { door = 0, name = 'Front Left Door' },
            { door = 1, name = 'Front Right Door' },
            { door = 2, name = 'Rear Left Door' },
            { door = 3, name = 'Rear Right Door' },
            { door = 4, name = 'Hood' },
            { door = 5, name = 'Trunk' }
        }

        for i, part in ipairs(parts) do
            if DoesEntityExist(vehicle) then
                -- Check if player is still in vehicle
                if not IsPedInVehicle(playerPed, vehicle, false) then
                    lib.notify({
                        title = 'Cancelled',
                        description = 'You left the vehicle!',
                        type = 'error'
                    })
                    IsChopping = false
                    FreezeEntityPosition(vehicle, false)
                    SetPedConfigFlag(playerPed, 184, false)
                    return
                end

                -- Show progress bar
                if lib.progressBar({
                    duration = (Config.ChoppingTime * 1000) / #parts,
                    label = 'Chopping ' .. part.name .. '...',
                    useWhileDead = false,
                    canCancel = false,
                    disable = {
                        car = false, -- Allow staying in car
                        move = true,
                        combat = true
                    }
                }) then
                    -- Make the door fall off (break it first, then detach)
                    SetVehicleDoorBroken(vehicle, part.door, false) -- Don't delete
                    Wait(100)
                    SetVehicleDoorOpen(vehicle, part.door, false, true) -- Open it
                    Wait(200)
                    SetVehicleDoorBroken(vehicle, part.door, true) -- Break it off completely

                    -- Small delay between parts
                    Wait(300)
                else
                    -- Cancelled
                    IsChopping = false
                    FreezeEntityPosition(vehicle, false)
                    SetPedConfigFlag(playerPed, 184, false)
                    lib.notify({
                        title = 'Cancelled',
                        description = 'Chopping cancelled!',
                        type = 'error'
                    })
                    return
                end
            end
        end

        -- Re-enable exiting vehicle
        SetPedConfigFlag(playerPed, 184, false)

        -- Delete vehicle
        if DoesEntityExist(vehicle) then
            -- Get plate and trim whitespace
            local plate = GetVehicleNumberPlateText(vehicle)
            if plate then
                plate = string.gsub(plate, '^%s*(.-)%s*$', '%1') -- Trim whitespace
            end

            if Config.DeleteVehicle and plate then
                -- Delete from database
                TriggerServerEvent('devkit_chopshop:deleteVehicle', plate)
            end

            -- Remove vehicle entity
            DeleteEntity(vehicle)
        end

        -- Give rewards
        TriggerServerEvent('devkit_chopshop:giveRewards', shopId)

        -- Set cooldown
        ChopCooldowns[shopId] = GetGameTimer() + (shop.cooldown * 60 * 1000)

        -- Notify success
        lib.notify({
            title = 'Success',
            description = 'Vehicle chopped successfully!',
            type = 'success'
        })

        IsChopping = false

        -- Trigger dispatch if configured
        if Config.Dispatch and math.random(100) <= Config.AlertPercentage then
            Config.Alerts(GetEntityCoords(playerPed))
        end
    end, shopId)
end

-- Refresh chopshops when server notifies
RegisterNetEvent('devkit_chopshop:refreshChopShops', function()
    LoadChopShops()
end)

-- Load chopshops on resource start
CreateThread(function()
    Wait(2000)
    LoadChopShops()
end)

-- Cooldown updates are now handled in the nearby() function

