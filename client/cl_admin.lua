-- Storage for chopshops
local ChopShops = {}
local ChopShopPoints = {}

-- Point selection state
local SelectingPoints = false
local SelectedBossCoords = nil
local SelectedChopCoords = nil
local TempBossPoint = nil
local TempChopPoint = nil

-- Helper function to format identifier for display
local function FormatIdentifier(identifier)
    if not identifier or identifier == '' then
        return 'None'
    end
    return identifier
end

-- Helper function to format time
local function FormatCooldown(minutes)
    if minutes < 60 then
        return minutes .. ' min'
    else
        local hours = math.floor(minutes / 60)
        local mins = minutes % 60
        if mins > 0 then
            return hours .. ' hr ' .. mins .. ' min'
        else
            return hours .. ' hr'
        end
    end
end

-- Load chopshops from server
local function LoadChopShops()
    lib.callback('devkit_chopshop:getChopShops', false, function(shops)
        ChopShops = shops or {}
        CreateChopShopPoints()
    end)
end

-- Create points for all chopshops
function CreateChopShopPoints()
    -- Remove existing points and blips
    for _, point in pairs(ChopShopPoints) do
        if point.boss then point.boss:remove() end
        if point.chop then point.chop:remove() end
        if point.blip and DoesBlipExist(point.blip) then
            RemoveBlip(point.blip)
        end
    end
    ChopShopPoints = {}

    -- Create new points
    for id, shop in pairs(ChopShops) do
        ChopShopPoints[id] = {}

        -- Create blip if enabled (sprite > 0)
        if shop.blip_sprite and shop.blip_sprite > 0 and shop.boss_coords then
            local blip = AddBlipForCoord(shop.boss_coords.x, shop.boss_coords.y, shop.boss_coords.z)
            SetBlipSprite(blip, shop.blip_sprite)
            SetBlipDisplay(blip, 4)
            SetBlipScale(blip, shop.blip_scale or 1.0)
            SetBlipColour(blip, shop.blip_color or 1)
            SetBlipAsShortRange(blip, true)
            BeginTextCommandSetBlipName("STRING")
            AddTextComponentSubstringPlayerName(shop.name or "Chop Shop")
            EndTextCommandSetBlipName(blip)
            ChopShopPoints[id].blip = blip
        end
        
        -- Boss menu point
        if shop.boss_coords then
            local bossCoords = vector3(shop.boss_coords.x, shop.boss_coords.y, shop.boss_coords.z)
            local bossPoint = lib.points.new({
                coords = bossCoords,
                distance = 2.5,
                shopId = id,
                shopData = shop
            })

            bossPoint.isShowingTextUI = false

            function bossPoint:onEnter()
                -- TextUI is now handled in nearby()
            end

            function bossPoint:onExit()
                if self.isShowingTextUI then
                    lib.hideTextUI()
                    self.isShowingTextUI = false
                end
            end

            function bossPoint:nearby()
                local playerPed = PlayerPedId()
                local inVehicle = IsPedInAnyVehicle(playerPed, false)

                -- Show/hide TextUI based on vehicle state and distance
                if not inVehicle and self.currentDistance < 1.5 then
                    if not self.isShowingTextUI then
                        lib.showTextUI('[E] - Manage Chop Shop', {
                            position = "right-center",
                            icon = 'briefcase',
                            iconColor = 'white'
                        })
                        self.isShowingTextUI = true
                    end

                    -- Check for E key press
                    if IsControlJustReleased(0, 38) then
                        lib.hideTextUI()
                        self.isShowingTextUI = false
                        CheckOwnershipAndOpenMenu(self.shopId)
                    end
                else
                    -- Hide TextUI if in vehicle or too far
                    if self.isShowingTextUI then
                        lib.hideTextUI()
                        self.isShowingTextUI = false
                    end
                end
            end

            ChopShopPoints[id].boss = bossPoint
        end

        -- Chop location point
        if shop.chop_coords then
            local chopCoords = vector3(shop.chop_coords.x, shop.chop_coords.y, shop.chop_coords.z)
            local chopPoint = lib.points.new({
                coords = chopCoords,
                distance = 10.0,
                shopId = id,
                shopData = shop
            })

            function chopPoint:nearby()
                DrawMarker(1, self.coords.x, self.coords.y, self.coords.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 3.0, 3.0, 1.0, 255, 165, 0, 100, false, true, 2, false, nil, nil, false)
            end

            ChopShopPoints[id].chop = chopPoint
        end
    end
end

-- Check ownership and open appropriate menu
function CheckOwnershipAndOpenMenu(shopId)
    local shop = ChopShops[shopId]
    if not shop then return end

    -- Check if shop is owned
    if not shop.owner or shop.owner == '' or shop.owner == 'NULL' then
        -- Shop is not owned, show purchase menu
        OpenPurchaseMenu(shopId)
    else
        -- Shop is owned, check if current player is the owner
        lib.callback('devkit_chopshop:checkOwnership', false, function(isOwner)
            if isOwner then
                OpenOwnerBossMenu(shopId)
            else
                lib.notify({
                    title = 'Access Denied',
                    description = 'This chopshop is owned by someone else',
                    type = 'error'
                })
            end
        end, shopId)
    end
end

-- Open purchase menu for non-owners
function OpenPurchaseMenu(shopId)
    local shop = ChopShops[shopId]
    if not shop then return end

    -- Check if shop has an owner
    if shop.owner and shop.owner ~= '' then
        lib.notify({
            title = 'Chop Shop',
            description = 'This chopshop is already owned!',
            type = 'error'
        })
        return
    end

    local options = {
        {
            title = 'Purchase Business',
            description = 'Price: $' .. shop.price,
            icon = 'shopping-cart',
            iconColor = 'green',
            onSelect = function()
                local alert = lib.alertDialog({
                    header = 'Buy ' .. shop.name,
                    content = 'Are you sure you want to purchase this chopshop for $' .. shop.price .. '?',
                    centered = true,
                    cancel = true
                })

                if alert == 'confirm' then
                    lib.callback('devkit_chopshop:purchaseChopShop', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success',
                                duration = 5000
                            })
                            -- Reload chopshops to get updated data
                            Wait(1000)
                            LoadChopShops()
                            -- Don't auto-open menu, let player open it manually
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId)
                end
            end
        }
    }

    lib.registerContext({
        id = 'chopshop_purchase_menu',
        title = "Buy " .. shop.name,
        options = options
    })

    lib.showContext('chopshop_purchase_menu')
end

-- Open owner boss menu
function OpenOwnerBossMenu(shopId)
    local shop = ChopShops[shopId]
    if not shop then return end

    local options = {
        {
            title = 'Withdraw Funds',
            description = 'Current Balance: $0', -- TODO: Implement stash balance
            icon = 'money-bill-wave',
            iconColor = 'green',
            onSelect = function()
                lib.notify({
                    title = 'Coming Soon',
                    description = 'Withdraw funds feature coming soon!',
                    type = 'info'
                })
            end
        },
        {
            title = 'Sell Business',
            description = 'Sell for 50% refund',
            icon = 'hand-holding-dollar',
            iconColor = 'orange',
            onSelect = function()
                local alert = lib.alertDialog({
                    header = 'Sell ' .. shop.name,
                    content = 'Are you sure you want to sell this chopshop? You will receive $' .. math.floor(shop.price * 0.5) .. ' (50% refund).',
                    centered = true,
                    cancel = true
                })

                if alert == 'confirm' then
                    lib.callback('devkit_chopshop:sellChopShop', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            LoadChopShops()
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId)
                end
            end
        },
        {
            title = 'Transfer Business',
            description = 'Transfer ownership to another player',
            icon = 'exchange-alt',
            iconColor = 'blue',
            onSelect = function()
                local input = lib.inputDialog('Transfer Business', {
                    {
                        type = 'number',
                        label = 'Player ID',
                        description = 'Enter the server ID of the player to transfer to',
                        required = true,
                        min = 1
                    }
                })

                if input then
                    lib.callback('devkit_chopshop:updateOwner', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            Wait(1000)
                            LoadChopShops()
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId, input[1])
                end
            end
        },
        {
            title = 'Manage Employees',
            description = 'Hire & fire employees for this shop',
            icon = 'users',
            iconColor = 'purple',
            onSelect = function()
                OpenEmployeeManagementMenu(shopId)
            end
        }
    }

    lib.registerContext({
        id = 'chopshop_owner_menu',
        title = shop.name .. ' [MANAGEMENT]',
        options = options
    })

    lib.showContext('chopshop_owner_menu')
end

-- Open employee management menu
function OpenEmployeeManagementMenu(shopId)
    local shop = ChopShops[shopId]
    if not shop then return end

    -- Get list of employees from server
    lib.callback('devkit_chopshop:getEmployees', false, function(employees)
        local options = {
            {
                title = 'Hire Employee',
                description = 'Hire a nearby player',
                icon = 'user-plus',
                iconColor = 'green',
                onSelect = function()
                    local input = lib.inputDialog('Hire Employee', {
                        {
                            type = 'number',
                            label = 'Player ID',
                            description = 'Enter the ID of the player to hire',
                            required = true,
                            min = 1
                        },
                        {
                            type = 'select',
                            label = 'Job Grade',
                            description = 'Select the employee grade',
                            required = true,
                            options = {
                                { value = 0, label = 'Chopper' },
                                { value = 1, label = 'Boss' }
                            },
                            default = 0
                        }
                    })

                    if input then
                        lib.callback('devkit_chopshop:hireEmployee', false, function(result)
                            if result.success then
                                lib.notify({
                                    title = 'Success',
                                    description = result.message,
                                    type = 'success'
                                })
                                -- Refresh menu
                                Wait(500)
                                OpenEmployeeManagementMenu(shopId)
                            else
                                lib.notify({
                                    title = 'Error',
                                    description = result.message,
                                    type = 'error'
                                })
                            end
                        end, shopId, input[1], input[2])
                    end
                end
            }
        }

        -- Add employee list
        if employees and #employees > 0 then
            table.insert(options, {
                title = '─────────────────',
                description = 'Current Employees',
                icon = 'users',
                disabled = true
            })

            for _, employee in ipairs(employees) do
                local gradeName = employee.grade == 1 and 'Boss' or 'Chopper'
                table.insert(options, {
                    title = employee.name .. ' (ID: ' .. employee.id .. ')',
                    description = 'Grade: ' .. gradeName,
                    icon = 'user',
                    iconColor = employee.grade == 1 and 'yellow' or 'blue',
                    onSelect = function()
                        ShowEmployeeActions(shopId, employee)
                    end
                })
            end
        else
            table.insert(options, {
                title = 'No Employees',
                description = 'No employees hired yet',
                icon = 'info-circle',
                iconColor = 'gray',
                disabled = true
            })
        end

        lib.registerContext({
            id = 'employee_management_menu',
            title = 'Employee Management',
            menu = 'chopshop_owner_menu',
            options = options
        })

        lib.showContext('employee_management_menu')
    end, shopId)
end

-- Show actions for a specific employee
function ShowEmployeeActions(shopId, employee)
    local options = {
        {
            title = 'Fire Employee',
            description = 'Remove ' .. employee.name .. ' from the chopshop',
            icon = 'user-minus',
            iconColor = 'red',
            onSelect = function()
                local alert = lib.alertDialog({
                    header = 'Fire Employee',
                    content = 'Are you sure you want to fire ' .. employee.name .. '?',
                    centered = true,
                    cancel = true
                })

                if alert == 'confirm' then
                    lib.callback('devkit_chopshop:fireEmployee', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            -- Go back to employee list
                            Wait(500)
                            OpenEmployeeManagementMenu(shopId)
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId, employee.id)
                end
            end
        },
        {
            title = 'Change Grade',
            description = 'Promote or demote this employee',
            icon = 'arrow-up',
            iconColor = 'blue',
            onSelect = function()
                local newGrade = employee.grade == 1 and 0 or 1
                local newGradeName = newGrade == 1 and 'Boss' or 'Chopper'

                lib.callback('devkit_chopshop:changeEmployeeGrade', false, function(result)
                    if result.success then
                        lib.notify({
                            title = 'Success',
                            description = employee.name .. ' is now a ' .. newGradeName,
                            type = 'success'
                        })
                        -- Go back to employee list
                        Wait(500)
                        OpenEmployeeManagementMenu(shopId)
                    else
                        lib.notify({
                            title = 'Error',
                            description = result.message,
                            type = 'error'
                        })
                    end
                end, shopId, employee.id, newGrade)
            end
        }
    }

    lib.registerContext({
        id = 'employee_actions_menu',
        title = employee.name,
        menu = 'employee_management_menu',
        options = options
    })

    lib.showContext('employee_actions_menu')
end

-- Helper function to get raycast hit position
local function GetCameraRaycast()
    local camCoord = GetGameplayCamCoord()
    local camRot = GetGameplayCamRot(2)
    local camForward = RotationToDirection(camRot)
    local destination = camCoord + (camForward * 100.0)

    local rayHandle = StartShapeTestRay(camCoord.x, camCoord.y, camCoord.z, destination.x, destination.y, destination.z, -1, PlayerPedId(), 0)
    local _, hit, endCoords, _, _ = GetShapeTestResult(rayHandle)

    if hit then
        return endCoords
    else
        return destination
    end
end

-- Helper function to convert rotation to direction
function RotationToDirection(rotation)
    local adjustedRotation = {
        x = (math.pi / 180) * rotation.x,
        y = (math.pi / 180) * rotation.y,
        z = (math.pi / 180) * rotation.z
    }
    local direction = {
        x = -math.sin(adjustedRotation.z) * math.abs(math.cos(adjustedRotation.x)),
        y = math.cos(adjustedRotation.z) * math.abs(math.cos(adjustedRotation.x)),
        z = math.sin(adjustedRotation.x)
    }
    return vector3(direction.x, direction.y, direction.z)
end

-- Start point selection process
local function StartPointSelection()
    SelectingPoints = true
    SelectedBossCoords = nil
    SelectedChopCoords = nil

    lib.notify({
        title = 'Chop Shop Setup',
        description = 'Point at the Boss Menu location and LEFT-CLICK or press [E] to set it',
        type = 'info',
        duration = 7000
    })

    -- Create temporary point for boss location
    CreateThread(function()
        while SelectingPoints and not SelectedBossCoords do
            Wait(0)

            -- Get where player is looking
            local targetCoords = GetCameraRaycast()

            -- Draw blue sphere at target location
            DrawMarker(28, targetCoords.x, targetCoords.y, targetCoords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 52, 152, 219, 200, false, true, 2, false, nil, nil, false)

            -- Draw text
            lib.showTextUI('[E] or LEFT-CLICK to set Boss Menu location', {
                position = "top-center",
                icon = 'location-dot',
                iconColor = 'lightblue'
            })

            -- Check for input
            if IsControlJustReleased(0, 38) or IsControlJustReleased(0, 24) then -- E key or Left Click
                SelectedBossCoords = {
                    x = targetCoords.x,
                    y = targetCoords.y,
                    z = targetCoords.z
                }

                lib.hideTextUI()

                lib.notify({
                    title = 'Boss Location Set',
                    description = 'Now point at the Chop Shop location and LEFT-CLICK or press [E] to set it',
                    type = 'success',
                    duration = 7000
                })

                -- Create visual marker for boss location (green sphere)
                TempBossPoint = lib.points.new({
                    coords = vector3(SelectedBossCoords.x, SelectedBossCoords.y, SelectedBossCoords.z),
                    distance = 100.0
                })

                function TempBossPoint:nearby()
                    DrawMarker(28, self.coords.x, self.coords.y, self.coords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 46, 204, 113, 200, false, true, 2, false, nil, nil, false)
                end

                -- Now start the chop location selection thread
                CreateThread(function()
                    Wait(100) -- Small delay to ensure boss coords are set

                    while SelectingPoints and not SelectedChopCoords do
                        Wait(0)

                        -- Get where player is looking
                        local chopTargetCoords = GetCameraRaycast()

                        -- Draw orange sphere at target location
                        DrawMarker(28, chopTargetCoords.x, chopTargetCoords.y, chopTargetCoords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.0, 2.0, 2.0, 255, 165, 0, 200, false, true, 2, false, nil, nil, false)

                        -- Draw text
                        lib.showTextUI('[E] or LEFT-CLICK to set Chop Shop location', {
                            position = "top-center",
                            icon = 'location-dot',
                            iconColor = 'orange'
                        })

                        -- Check for input
                        if IsControlJustReleased(0, 38) or IsControlJustReleased(0, 24) then -- E key or Left Click
                            SelectedChopCoords = {
                                x = chopTargetCoords.x,
                                y = chopTargetCoords.y,
                                z = chopTargetCoords.z
                            }

                            lib.hideTextUI()

                            -- Create visual marker for chop location (green sphere)
                            TempChopPoint = lib.points.new({
                                coords = vector3(SelectedChopCoords.x, SelectedChopCoords.y, SelectedChopCoords.z),
                                distance = 100.0
                            })

                            function TempChopPoint:nearby()
                                DrawMarker(28, self.coords.x, self.coords.y, self.coords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.0, 2.0, 2.0, 46, 204, 113, 200, false, true, 2, false, nil, nil, false)
                            end

                            -- Both points selected, show input dialog
                            ShowChopShopInputDialog()
                        end
                    end
                end)
            end
        end
    end)
end

-- Show input dialog for chopshop details
function ShowChopShopInputDialog()
    local input = lib.inputDialog('Setup New Chopshop', {
        {
            type = 'input',
            label = 'Chop Shop Name',
            description = 'Enter a name for this chopshop',
            required = true,
            min = 3,
            max = 50
        },
        {
            type = 'number',
            label = 'Price',
            description = 'Purchase price for this chopshop',
            required = true,
            min = 0,
            default = 50000
        },
        {
            type = 'number',
            label = 'Cooldown (minutes)',
            description = 'Cooldown time between chops',
            required = true,
            min = 1,
            max = 1440,
            default = 30
        },
        {
            type = 'checkbox',
            label = 'Enable Blip',
            description = 'Show this chopshop on the map',
            default = true
        },
        {
            type = 'number',
            label = 'Blip Sprite',
            description = 'Blip icon ID (default: 525)',
            min = 1,
            max = 826,
            default = 525
        },
        {
            type = 'number',
            label = 'Blip Color',
            description = 'Blip color ID (default: 42)',
            min = 0,
            max = 85,
            default = 42
        },
        {
            type = 'number',
            label = 'Blip Scale',
            description = 'Blip size (default: 1)',
            min = 0.5,
            max = 2.0,
            default = 1.0
        }
    })

    if not input then
        -- Cancelled, cleanup
        SelectingPoints = false
        if TempBossPoint then TempBossPoint:remove() end
        if TempChopPoint then TempChopPoint:remove() end
        SelectedBossCoords = nil
        SelectedChopCoords = nil
        return
    end

    -- Prepare data
    local chopShopData = {
        name = input[1],
        price = input[2],
        cooldown = input[3],
        blip_sprite = input[5],
        blip_color = input[6],
        blip_scale = input[7],
        boss_coords = SelectedBossCoords,
        chop_coords = SelectedChopCoords
    }

    -- Send to server
    lib.callback('devkit_chopshop:createChopShop', false, function(result)
        if result.success then
            lib.notify({
                title = 'Success',
                description = result.message,
                type = 'success'
            })
            
            -- Cleanup temp points
            if TempBossPoint then TempBossPoint:remove() end
            if TempChopPoint then TempChopPoint:remove() end
            
            -- Reset state
            SelectingPoints = false
            SelectedBossCoords = nil
            SelectedChopCoords = nil
            
            -- Reload chopshops
            LoadChopShops()
        else
            lib.notify({
                title = 'Error',
                description = result.message,
                type = 'error'
            })
        end
    end, chopShopData)
end

-- Open chopshops management menu
function OpenChopShopsMenu()
    local options = {}

    -- Add each chopshop to the menu
    for id, shop in pairs(ChopShops) do
        table.insert(options, {
            title = '[' .. id .. '] ' .. shop.name,
            description = 'Owner: ' .. FormatIdentifier(shop.owner) .. ' | Price: $' .. shop.price .. ' | Cooldown: ' .. FormatCooldown(shop.cooldown),
            icon = 'car',
            iconColor = shop.owner and shop.owner ~= '' and 'green' or 'red',
            onSelect = function()
                OpenChopShopManageMenu(id)
            end
        })
    end

    -- Add setup new chopshop option
    table.insert(options, {
        title = '+ Setup a Chopshop',
        description = 'Create a new chopshop',
        icon = 'plus',
        iconColor = 'blue',
        onSelect = function()
            StartPointSelection()
        end
    })

    lib.registerContext({
        id = 'chopshops_menu',
        title = 'Chop Shops',
        options = options
    })

    lib.showContext('chopshops_menu')
end

-- Open individual chopshop management menu (ADMIN)
function OpenChopShopManageMenu(shopId)
    local shop = ChopShops[shopId]
    if not shop then return end

    local options = {
        {
            title = 'Edit Name',
            description = 'Change the shop\'s name',
            icon = 'edit',
            onSelect = function()
                local input = lib.inputDialog('Edit Name', {
                    {
                        type = 'input',
                        label = 'New Name',
                        description = 'Enter the new name for this chopshop',
                        required = true,
                        min = 3,
                        max = 50,
                        default = shop.name
                    }
                })

                if input then
                    lib.callback('devkit_chopshop:updateName', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            LoadChopShops()
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId, input[1])
                end
            end
        },
        {
            title = 'Set Owner',
            description = 'Change the owner of this chopshop',
            icon = 'user-crown',
            iconColor = 'yellow',
            onSelect = function()
                local input = lib.inputDialog('Set Owner', {
                    {
                        type = 'number',
                        label = 'Player ID',
                        description = 'Enter the ID of the new owner',
                        required = true,
                        min = 1
                    }
                })

                if input then
                    lib.callback('devkit_chopshop:setOwner', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            LoadChopShops()
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId, input[1])
                end
            end
        },
        {
            title = 'Manage Employees',
            description = 'Hire & fire employees for this shop',
            icon = 'users',
            onSelect = function()
                OpenEmployeeManagementMenu(shopId)
            end
        },
        {
            title = 'Edit Price',
            description = 'Current Price: $' .. shop.price,
            icon = 'dollar-sign',
            onSelect = function()
                local input = lib.inputDialog('Edit Price', {
                    {
                        type = 'number',
                        label = 'New Price',
                        description = 'Enter the new purchase price',
                        required = true,
                        min = 0,
                        default = shop.price
                    }
                })

                if input then
                    lib.callback('devkit_chopshop:updatePrice', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            LoadChopShops()
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId, input[1])
                end
            end
        },
        {
            title = 'Edit Cooldown (minutes)',
            description = 'Current: ' .. shop.cooldown,
            icon = 'clock',
            onSelect = function()
                local input = lib.inputDialog('Edit Cooldown', {
                    {
                        type = 'number',
                        label = 'Cooldown (minutes)',
                        description = 'Enter the cooldown time in minutes',
                        required = true,
                        min = 1,
                        max = 1440,
                        default = shop.cooldown
                    }
                })

                if input then
                    lib.callback('devkit_chopshop:updateCooldown', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            LoadChopShops()
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId, input[1])
                end
            end
        },
        {
            title = 'Edit Blip',
            description = 'Change the blip (sprite/color/scale, enable/disable)',
            icon = 'map-marker-alt',
            onSelect = function()
                local input = lib.inputDialog('Edit Blip', {
                    {
                        type = 'checkbox',
                        label = 'Enable Blip',
                        description = 'Show this chopshop on the map',
                        checked = shop.blip_sprite and shop.blip_sprite > 0
                    },
                    {
                        type = 'number',
                        label = 'Blip Sprite',
                        description = 'Blip icon ID (default: 525)',
                        min = 1,
                        max = 826,
                        default = shop.blip_sprite and shop.blip_sprite > 0 and shop.blip_sprite or 525
                    },
                    {
                        type = 'number',
                        label = 'Blip Color',
                        description = 'Blip color ID (default: 42)',
                        min = 0,
                        max = 85,
                        default = shop.blip_color or 42
                    },
                    {
                        type = 'number',
                        label = 'Blip Scale',
                        description = 'Blip size (default: 1.0)',
                        min = 0.5,
                        max = 2.0,
                        default = shop.blip_scale or 1.0
                    }
                })

                if input then
                    -- input[1] = Enable Blip (checkbox)
                    -- input[2] = Blip Sprite
                    -- input[3] = Blip Color
                    -- input[4] = Blip Scale

                    local blipData = {
                        sprite = input[1] and input[2] or 0,  -- If enabled, use sprite, else 0
                        color = input[3] or 1,
                        scale = input[4] or 1.0
                    }

                    lib.callback('devkit_chopshop:updateBlip', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            LoadChopShops()
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId, blipData)
                end
            end
        },
        {
            title = 'Delete Shop',
            description = 'Remove this shop from DB',
            icon = 'trash',
            onSelect = function()
                local alert = lib.alertDialog({
                    header = 'Delete Chopshop',
                    content = 'Are you sure you want to delete "' .. shop.name .. '"? This action cannot be undone!',
                    centered = true,
                    cancel = true
                })

                if alert == 'confirm' then
                    lib.callback('devkit_chopshop:deleteChopShop', false, function(result)
                        if result.success then
                            lib.notify({
                                title = 'Success',
                                description = result.message,
                                type = 'success'
                            })
                            LoadChopShops()
                            OpenChopShopsMenu()
                        else
                            lib.notify({
                                title = 'Error',
                                description = result.message,
                                type = 'error'
                            })
                        end
                    end, shopId)
                end
            end
        }
    }

    lib.registerContext({
        id = 'chopshop_manage_menu',
        title = 'Edit Shop #' .. shopId .. ' (' .. shop.name .. ')',
        menu = 'chopshops_menu',
        options = options
    })

    lib.showContext('chopshop_manage_menu')
end

-- Register admin command
RegisterCommand(Config.AdminChopShopCommand, function()
    OpenChopShopsMenu()
end, false)

-- Refresh chopshops when server notifies
RegisterNetEvent('devkit_chopshop:refreshChopShops', function()
    LoadChopShops()
end)

-- Load chopshops on resource start
CreateThread(function()
    Wait(2000)
    LoadChopShops()
end)

