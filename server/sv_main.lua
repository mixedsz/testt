-- Framework Detection
local ESX = nil
local QBCore = nil

if GetResourceState(Config.ESXgetSharedObject) == 'started' then
    ESX = exports[Config.ESXgetSharedObject]:getSharedObject()
elseif GetResourceState(Config.QBCoreGetCoreObject) == 'started' then
    QBCore = exports[Config.QBCoreGetCoreObject]:GetCoreObject()
end

-- Storage for active chopshops
local ChopShops = {}

-- Helper function to get player identifier
local function GetPlayerIdentifier(source)
    if ESX then
        local xPlayer = ESX.GetPlayerFromId(source)
        return xPlayer and xPlayer.identifier or nil
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(source)
        return Player and Player.PlayerData.citizenid or nil
    end
    return nil
end

-- Helper function to check if player is admin
local function IsPlayerAdmin(source)
    if ESX then
        local xPlayer = ESX.GetPlayerFromId(source)
        if not xPlayer then return false end
        
        for _, group in ipairs(Config.AdminGroups) do
            if xPlayer.getGroup() == group then
                return true
            end
        end
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return false end
        
        for _, group in ipairs(Config.AdminGroups) do
            if QBCore.Functions.HasPermission(source, group) then
                return true
            end
        end
    end
    return false
end

-- Load all chopshops from database
local function LoadChopShops()
    MySQL.query('SELECT * FROM chopshops', {}, function(result)
        if result then
            ChopShops = {}
            for _, shop in ipairs(result) do
                ChopShops[shop.id] = {
                    id = shop.id,
                    name = shop.name,
                    owner = shop.owner,
                    price = shop.price,
                    cooldown = shop.cooldown,
                    blip_sprite = shop.blip_sprite,
                    blip_color = shop.blip_color,
                    blip_scale = shop.blip_scale,
                    boss_coords = json.decode(shop.boss_coords),
                    chop_coords = json.decode(shop.chop_coords),
                    created_at = shop.created_at
                }
            end
        end
    end)
end

-- Initialize chopshops on resource start
CreateThread(function()
    Wait(1000)
    LoadChopShops()
end)

-- Get all chopshops
lib.callback.register('devkit_chopshop:getChopShops', function(source)
    return ChopShops
end)

-- Create new chopshop
lib.callback.register('devkit_chopshop:createChopShop', function(source, data)
    if not IsPlayerAdmin(source) then
        return { success = false, message = 'You do not have permission!' }
    end

    local identifier = GetPlayerIdentifier(source)
    if not identifier then
        return { success = false, message = 'Failed to get player identifier!' }
    end

    -- Insert into database
    local result = MySQL.insert.await('INSERT INTO chopshops (name, owner, price, cooldown, blip_sprite, blip_color, blip_scale, boss_coords, chop_coords) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)', {
        data.name,
        identifier,
        data.price,
        data.cooldown,
        data.blip_sprite,
        data.blip_color,
        data.blip_scale,
        json.encode(data.boss_coords),
        json.encode(data.chop_coords)
    })

    if result then
        -- Reload chopshops
        LoadChopShops()
        
        -- Notify all clients to refresh
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)
        
        return { success = true, message = 'Chopshop created successfully!', id = result }
    else
        return { success = false, message = 'Failed to create chopshop!' }
    end
end)

-- Delete chopshop
lib.callback.register('devkit_chopshop:deleteChopShop', function(source, shopId)
    if not IsPlayerAdmin(source) then
        return { success = false, message = 'You do not have permission!' }
    end

    local result = MySQL.query.await('DELETE FROM chopshops WHERE id = ?', { shopId })
    
    if result then
        ChopShops[shopId] = nil
        
        -- Notify all clients to refresh
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)
        
        return { success = true, message = 'Chopshop deleted successfully!' }
    else
        return { success = false, message = 'Failed to delete chopshop!' }
    end
end)

-- Update chopshop owner
lib.callback.register('devkit_chopshop:updateOwner', function(source, shopId, targetPlayerId)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then
        return { success = false, message = 'Failed to get your identifier!' }
    end

    local shop = ChopShops[shopId]
    if not shop then
        return { success = false, message = 'Chopshop not found!' }
    end

    -- Check if player is admin OR owner of the shop
    local isAdmin = IsPlayerAdmin(source)
    local isOwner = shop.owner == identifier

    if not isAdmin and not isOwner then
        return { success = false, message = 'You do not have permission!' }
    end

    -- Get target player's identifier
    local targetIdentifier = GetPlayerIdentifier(targetPlayerId)
    if not targetIdentifier then
        return { success = false, message = 'Target player not found!' }
    end

    -- Update in database
    local result = MySQL.query.await('UPDATE chopshops SET owner = ? WHERE id = ?', { targetIdentifier, shopId })

    if result then
        -- Update in memory
        ChopShops[shopId].owner = targetIdentifier

        -- Refresh for all clients
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)

        local targetName = GetPlayerName(targetPlayerId)
        return { success = true, message = 'Business transferred to ' .. targetName .. '!' }
    else
        return { success = false, message = 'Failed to update owner!' }
    end
end)

-- Update chopshop price
lib.callback.register('devkit_chopshop:updatePrice', function(source, shopId, newPrice)
    if not IsPlayerAdmin(source) then
        return { success = false, message = 'You do not have permission!' }
    end

    local result = MySQL.query.await('UPDATE chopshops SET price = ? WHERE id = ?', { newPrice, shopId })
    
    if result then
        LoadChopShops()
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)
        return { success = true, message = 'Price updated successfully!' }
    else
        return { success = false, message = 'Failed to update price!' }
    end
end)

-- Helper function to get player name
local function GetPlayerName(source)
    if ESX then
        local xPlayer = ESX.GetPlayerFromId(source)
        if xPlayer then
            return xPlayer.getName()
        end
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(source)
        if Player then
            return Player.PlayerData.charinfo.firstname .. ' ' .. Player.PlayerData.charinfo.lastname
        end
    end
    return 'Unknown'
end

-- Helper function to create job for chopshop
local function CreateChopShopJob(playerName, shopId)
    -- Create job name: playername_chopshop
    local jobName = string.lower(playerName:gsub(' ', '')) .. '_chopshop'

    if ESX then
        -- Check if job exists in database
        local jobExists = MySQL.query.await('SELECT * FROM jobs WHERE name = ?', { jobName })

        if not jobExists or #jobExists == 0 then
            -- Create the job in database
            local jobInserted = MySQL.insert.await('INSERT INTO jobs (name, label) VALUES (?, ?)', {
                jobName,
                playerName .. "'s Chopshop"
            })

            if jobInserted then
                print('[CHOPSHOP] Created job in database: ' .. jobName)

                -- Create Chopper grade (grade 0)
                MySQL.insert.await('INSERT INTO job_grades (job_name, grade, name, label, salary, skin_male, skin_female) VALUES (?, ?, ?, ?, ?, ?, ?)', {
                    jobName,
                    0,
                    'chopper',
                    'Chopper',
                    0,
                    '{}',
                    '{}'
                })

                -- Create Boss grade (grade 1)
                MySQL.insert.await('INSERT INTO job_grades (job_name, grade, name, label, salary, skin_male, skin_female) VALUES (?, ?, ?, ?, ?, ?, ?)', {
                    jobName,
                    1,
                    'boss',
                    'Boss',
                    0,
                    '{}',
                    '{}'
                })

                print('[CHOPSHOP] Created job grades for: ' .. jobName)

                -- Trigger ESX to refresh jobs
                TriggerEvent('esx:refreshJobs')

                -- Wait for refresh
                Wait(1000)
            else
                print('[CHOPSHOP] Failed to create job: ' .. jobName)
            end
        else
            print('[CHOPSHOP] Job already exists: ' .. jobName)
        end
    elseif QBCore then
        -- For QBCore, jobs are typically in shared/jobs.lua
        -- You may need to add jobs dynamically or manually
        -- This is a placeholder for QBCore job creation
    end

    return jobName
end

-- Helper function to set player job
local function SetPlayerJob(source, jobName, grade)
    grade = grade or 0

    if ESX then
        local xPlayer = ESX.GetPlayerFromId(source)
        if xPlayer then
            -- Verify job exists in database
            local jobCheck = MySQL.query.await('SELECT * FROM jobs WHERE name = ?', { jobName })

            if jobCheck and #jobCheck > 0 then
                -- Set the job in database first
                MySQL.update.await('UPDATE users SET job = ?, job_grade = ? WHERE identifier = ?', {
                    jobName,
                    grade,
                    xPlayer.identifier
                })

                print('[CHOPSHOP] Job set in database for player ' .. source .. ': ' .. jobName .. ' (Grade: ' .. grade .. ')')

                -- Notify player to relog for job to take effect
                TriggerClientEvent('esx:showNotification', source, 'Job updated! Relog to see changes.')

                -- Note: We're NOT calling xPlayer.setJob() here because ESX's job cache
                -- doesn't update dynamically. The job will apply on next login.
            else
                print('[CHOPSHOP] Job does not exist in database: ' .. jobName)
            end
        end
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(source)
        if Player then
            Player.Functions.SetJob(jobName, grade)
        end
    end
end

-- Purchase chopshop
lib.callback.register('devkit_chopshop:purchaseChopShop', function(source, shopId)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then
        return { success = false, message = 'Failed to get player identifier!' }
    end

    local shop = ChopShops[shopId]
    if not shop then
        return { success = false, message = 'Chopshop not found!' }
    end

    if shop.owner and shop.owner ~= '' and shop.owner ~= 'NULL' then
        return { success = false, message = 'This chopshop already has an owner!' }
    end

    -- Check if player has enough money
    local hasEnoughMoney = false
    local playerName = GetPlayerName(source)

    if ESX then
        local xPlayer = ESX.GetPlayerFromId(source)
        if xPlayer.getMoney() >= shop.price then
            xPlayer.removeMoney(shop.price)
            hasEnoughMoney = true
        end
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(source)
        if Player.PlayerData.money.cash >= shop.price then
            Player.Functions.RemoveMoney('cash', shop.price)
            hasEnoughMoney = true
        end
    end

    if not hasEnoughMoney then
        return { success = false, message = 'You do not have enough money!' }
    end

    -- Create job for the chopshop
    local jobName = CreateChopShopJob(playerName, shopId)

    -- Update owner in database
    local result = MySQL.query.await('UPDATE chopshops SET owner = ? WHERE id = ?', { identifier, shopId })

    if result then
        -- Set player's job to the new chopshop job as Boss (grade 1)
        SetPlayerJob(source, jobName, 1)

        LoadChopShops()
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)
        return { success = true, message = 'Chopshop purchased successfully! Your job is now: ' .. jobName .. ' (Boss)' }
    else
        return { success = false, message = 'Failed to purchase chopshop!' }
    end
end)

-- Sell chopshop
lib.callback.register('devkit_chopshop:sellChopShop', function(source, shopId)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then
        return { success = false, message = 'Failed to get player identifier!' }
    end

    local shop = ChopShops[shopId]
    if not shop then
        return { success = false, message = 'Chopshop not found!' }
    end

    if shop.owner ~= identifier then
        return { success = false, message = 'You do not own this chopshop!' }
    end

    -- Give player 50% of the price back
    local refundAmount = math.floor(shop.price * 0.5)

    if ESX then
        local xPlayer = ESX.GetPlayerFromId(source)
        xPlayer.addMoney(refundAmount)
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(source)
        Player.Functions.AddMoney('cash', refundAmount)
    end

    -- Remove owner from database
    local result = MySQL.query.await('UPDATE chopshops SET owner = NULL WHERE id = ?', { shopId })

    if result then
        LoadChopShops()
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)
        return { success = true, message = 'Chopshop sold for $' .. refundAmount .. '!' }
    else
        return { success = false, message = 'Failed to sell chopshop!' }
    end
end)

-- Check if player owns a chopshop (by identifier OR by job)
lib.callback.register('devkit_chopshop:checkOwnership', function(source, shopId)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then return false end

    local shop = ChopShops[shopId]
    if not shop then return false end

    -- Check by identifier
    if shop.owner == identifier then
        return true
    end

    -- Check by job (for employees)
    local playerName = GetPlayerName(source)
    local expectedJobName = string.lower(playerName:gsub(' ', '')) .. '_chopshop'

    if ESX then
        local xPlayer = ESX.GetPlayerFromId(source)
        if xPlayer and xPlayer.job.name == expectedJobName then
            return true
        end
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(source)
        if Player and Player.PlayerData.job.name == expectedJobName then
            return true
        end
    end

    return false
end)

-- Hire employee
lib.callback.register('devkit_chopshop:hireEmployee', function(source, shopId, targetId, grade)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then
        return { success = false, message = 'Failed to get your identifier!' }
    end

    local shop = ChopShops[shopId]
    if not shop then
        return { success = false, message = 'Chopshop not found!' }
    end

    -- Check if player owns this shop (or is admin)
    if shop.owner ~= identifier and not IsPlayerAceAllowed(source, 'command') then
        return { success = false, message = 'You do not own this chopshop!' }
    end

    -- Check if target player exists
    local targetIdentifier = GetPlayerIdentifier(targetId)
    if not targetIdentifier then
        return { success = false, message = 'Target player not found!' }
    end

    -- Get the chopshop job name
    local ownerName = GetPlayerName(source)
    local jobName = string.lower(ownerName:gsub(' ', '')) .. '_chopshop'

    -- Set target player's job with grade
    SetPlayerJob(targetId, jobName, grade or 0)

    -- Get target player name
    local targetName = GetPlayerName(targetId)
    local gradeName = grade == 1 and 'Boss' or 'Chopper'

    return { success = true, message = targetName .. ' has been hired as ' .. gradeName .. '!' }
end)

-- Fire employee
lib.callback.register('devkit_chopshop:fireEmployee', function(source, shopId, targetId)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then
        return { success = false, message = 'Failed to get your identifier!' }
    end

    local shop = ChopShops[shopId]
    if not shop then
        return { success = false, message = 'Chopshop not found!' }
    end

    -- Check if player owns this shop
    if shop.owner ~= identifier then
        return { success = false, message = 'You do not own this chopshop!' }
    end

    -- Check if target player exists
    local targetIdentifier = GetPlayerIdentifier(targetId)
    if not targetIdentifier then
        return { success = false, message = 'Target player not found!' }
    end

    -- Set target player's job to unemployed
    if ESX then
        local xPlayer = ESX.GetPlayerFromId(targetId)
        if xPlayer then
            xPlayer.setJob('unemployed', 0)
        end
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(targetId)
        if Player then
            Player.Functions.SetJob('unemployed', 0)
        end
    end

    -- Get target player name
    local targetName = GetPlayerName(targetId)

    return { success = true, message = targetName .. ' has been fired!' }
end)

-- Get employees for a chopshop
lib.callback.register('devkit_chopshop:getEmployees', function(source, shopId)
    local shop = ChopShops[shopId]
    if not shop then
        return {}
    end

    -- Get the chopshop job name from owner
    if not shop.owner or shop.owner == '' or shop.owner == 'NULL' then
        return {}
    end

    -- Get owner's name from identifier
    local ownerData = MySQL.query.await('SELECT * FROM users WHERE identifier = ?', { shop.owner })
    if not ownerData or #ownerData == 0 then
        return {}
    end

    -- Extract first and last name
    local firstName = ownerData[1].firstname or ''
    local lastName = ownerData[1].lastname or ''
    local ownerName = firstName .. ' ' .. lastName
    local jobName = string.lower(ownerName:gsub(' ', '')) .. '_chopshop'

    -- Get all players with this job
    local employees = {}

    if ESX then
        local players = MySQL.query.await('SELECT identifier, firstname, lastname, job_grade FROM users WHERE job = ?', { jobName })

        if players then
            for _, player in ipairs(players) do
                -- Check if player is online
                local playerId = nil
                for _, pid in ipairs(GetPlayers()) do
                    local xPlayer = ESX.GetPlayerFromId(pid)
                    if xPlayer and xPlayer.identifier == player.identifier then
                        playerId = pid
                        break
                    end
                end

                if playerId then
                    table.insert(employees, {
                        id = playerId,
                        name = player.firstname .. ' ' .. player.lastname,
                        grade = player.job_grade or 0
                    })
                end
            end
        end
    elseif QBCore then
        -- QBCore implementation
        for _, pid in ipairs(GetPlayers()) do
            local Player = QBCore.Functions.GetPlayer(pid)
            if Player and Player.PlayerData.job.name == jobName then
                table.insert(employees, {
                    id = pid,
                    name = Player.PlayerData.charinfo.firstname .. ' ' .. Player.PlayerData.charinfo.lastname,
                    grade = Player.PlayerData.job.grade.level or 0
                })
            end
        end
    end

    return employees
end)

-- Change employee grade
lib.callback.register('devkit_chopshop:changeEmployeeGrade', function(source, shopId, targetId, newGrade)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then
        return { success = false, message = 'Failed to get your identifier!' }
    end

    local shop = ChopShops[shopId]
    if not shop then
        return { success = false, message = 'Chopshop not found!' }
    end

    -- Check if player owns this shop (or is admin)
    if shop.owner ~= identifier and not IsPlayerAceAllowed(source, 'command') then
        return { success = false, message = 'You do not own this chopshop!' }
    end

    -- Check if target player exists
    local targetIdentifier = GetPlayerIdentifier(targetId)
    if not targetIdentifier then
        return { success = false, message = 'Target player not found!' }
    end

    -- Get the chopshop job name
    local ownerName = GetPlayerName(source)
    local jobName = string.lower(ownerName:gsub(' ', '')) .. '_chopshop'

    -- Update grade in database
    if ESX then
        MySQL.update.await('UPDATE users SET job_grade = ? WHERE identifier = ?', {
            newGrade,
            targetIdentifier
        })
    elseif QBCore then
        local Player = QBCore.Functions.GetPlayer(targetId)
        if Player then
            Player.Functions.SetJob(jobName, newGrade)
        end
    end

    local gradeName = newGrade == 1 and 'Boss' or 'Chopper'
    return { success = true, message = 'Grade changed to ' .. gradeName .. '!' }
end)

-- Set owner (admin only)
lib.callback.register('devkit_chopshop:setOwner', function(source, shopId, targetId)
    if not IsPlayerAdmin(source) then
        return { success = false, message = 'You do not have permission!' }
    end

    local shop = ChopShops[shopId]
    if not shop then
        return { success = false, message = 'Chopshop not found!' }
    end

    -- Get target player identifier
    local targetIdentifier = GetPlayerIdentifier(targetId)
    if not targetIdentifier then
        return { success = false, message = 'Target player not found!' }
    end

    -- Get target player name
    local targetName = GetPlayerName(targetId)

    -- Create job for new owner
    local jobName = CreateChopShopJob(targetName, shopId)

    -- Update owner in database
    local result = MySQL.query.await('UPDATE chopshops SET owner = ? WHERE id = ?', { targetIdentifier, shopId })

    if result then
        -- Set new owner's job
        SetPlayerJob(targetId, jobName, 1) -- Grade 1 = Boss

        LoadChopShops()
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)

        return { success = true, message = targetName .. ' is now the owner!' }
    else
        return { success = false, message = 'Failed to set owner!' }
    end
end)

-- Update chopshop name
lib.callback.register('devkit_chopshop:updateName', function(source, shopId, newName)
    if not IsPlayerAdmin(source) then
        return { success = false, message = 'You do not have permission!' }
    end

    local result = MySQL.query.await('UPDATE chopshops SET name = ? WHERE id = ?', { newName, shopId })

    if result then
        LoadChopShops()
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)
        return { success = true, message = 'Name updated successfully!' }
    else
        return { success = false, message = 'Failed to update name!' }
    end
end)

-- Update chopshop cooldown
lib.callback.register('devkit_chopshop:updateCooldown', function(source, shopId, newCooldown)
    if not IsPlayerAdmin(source) then
        return { success = false, message = 'You do not have permission!' }
    end

    local result = MySQL.query.await('UPDATE chopshops SET cooldown = ? WHERE id = ?', { newCooldown, shopId })

    if result then
        LoadChopShops()
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)
        return { success = true, message = 'Cooldown updated successfully!' }
    else
        return { success = false, message = 'Failed to update cooldown!' }
    end
end)

-- Update chopshop blip
lib.callback.register('devkit_chopshop:updateBlip', function(source, shopId, blipData)
    if not IsPlayerAdmin(source) then
        return { success = false, message = 'You do not have permission!' }
    end

    local result = MySQL.query.await('UPDATE chopshops SET blip_sprite = ?, blip_color = ?, blip_scale = ? WHERE id = ?', {
        blipData.sprite,
        blipData.color,
        blipData.scale,
        shopId
    })

    if result then
        LoadChopShops()
        TriggerClientEvent('devkit_chopshop:refreshChopShops', -1)
        return { success = true, message = 'Blip updated successfully!' }
    else
        return { success = false, message = 'Failed to update blip!' }
    end
end)

-- Check if player can chop vehicle
lib.callback.register('devkit_chopshop:canChopVehicle', function(source, shopId)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then
        return false, 'Failed to get player identifier!'
    end

    local shop = ChopShops[shopId]
    if not shop then
        return false, 'Chopshop not found!'
    end

    -- Check if player is owner or employee (for now just check owner)
    if shop.owner ~= identifier then
        return false, 'You do not have access to this chopshop!'
    end

    return true, 'OK'
end)

-- Give rewards to player
RegisterNetEvent('devkit_chopshop:giveRewards', function(shopId)
    local source = source
    local shop = ChopShops[shopId]
    if not shop then return end

    if not Config.Rewards.Enabled then return end

    -- Give items
    if Config.Rewards.Items then
        for itemName, itemData in pairs(Config.Rewards.Items) do
            if math.random(100) <= itemData.probability then
                local amount = math.random(itemData.min, itemData.max)

                if ESX then
                    local xPlayer = ESX.GetPlayerFromId(source)
                    xPlayer.addInventoryItem(itemName, amount)
                elseif QBCore then
                    local Player = QBCore.Functions.GetPlayer(source)
                    Player.Functions.AddItem(itemName, amount)
                end
            end
        end
    end

    -- Give currency
    if Config.Rewards.Currency then
        local totalAmount = math.random(Config.Rewards.Currency.amount.min, Config.Rewards.Currency.amount.max)
        local playerAmount = math.floor(totalAmount * (100 - Config.Rewards.Currency.split) / 100)
        local stashAmount = totalAmount - playerAmount

        if Config.Rewards.Currency.type == 'item' then
            -- Give as item
            if ESX then
                local xPlayer = ESX.GetPlayerFromId(source)
                xPlayer.addInventoryItem(Config.Rewards.Currency.payment, playerAmount)
            elseif QBCore then
                local Player = QBCore.Functions.GetPlayer(source)
                Player.Functions.AddItem(Config.Rewards.Currency.payment, playerAmount)
            end
        elseif Config.Rewards.Currency.type == 'account' then
            -- Give as account money
            if ESX then
                local xPlayer = ESX.GetPlayerFromId(source)
                xPlayer.addAccountMoney(Config.Rewards.Currency.payment, playerAmount)
            elseif QBCore then
                local Player = QBCore.Functions.GetPlayer(source)
                Player.Functions.AddMoney(Config.Rewards.Currency.payment, playerAmount)
            end
        end

        -- TODO: Add stash amount to business stash
    end
end)

-- Delete vehicle from database
RegisterNetEvent('devkit_chopshop:deleteVehicle', function(plate)
    if not Config.DeleteVehicle then
        print('[CHOPSHOP] Vehicle deletion disabled in config')
        return
    end

    if not plate or plate == '' then
        print('[CHOPSHOP] Invalid plate provided for deletion')
        return
    end

    print('[CHOPSHOP] Attempting to delete vehicle with plate: ' .. plate)

    -- ESX
    if ESX then
        local result = MySQL.query.await('DELETE FROM owned_vehicles WHERE plate = ?', { plate })
        if result and result.affectedRows > 0 then
            print('[CHOPSHOP] Deleted vehicle from database: ' .. plate)
        else
            print('[CHOPSHOP] No vehicle found in database with plate: ' .. plate)
        end
    -- QBCore
    elseif QBCore then
        local result = MySQL.query.await('DELETE FROM player_vehicles WHERE plate = ?', { plate })
        if result and result.affectedRows > 0 then
            print('[CHOPSHOP] Deleted vehicle from database: ' .. plate)
        else
            print('[CHOPSHOP] No vehicle found in database with plate: ' .. plate)
        end
    end
end)

