-- Server-side notification handler
RegisterNetEvent('devkit_chopshopSV:notify', function(message, type)
    local source = source
    TriggerClientEvent('devkit_chopshopCL:notify', source, message, type)
end)

