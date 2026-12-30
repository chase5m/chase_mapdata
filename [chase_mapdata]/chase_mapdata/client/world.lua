local ipls, zones, applied = {}, {}, {}
local requested = {}
local polling = false
local closing = false
local cleaned = {}
local watching = false
local HIDE_RADIUS <const> = 0.5

local function setIpl(name, active)
    if active then RequestIpl(name) else RemoveIpl(name) end
end

local function syncIpls(wanted)
    for name, record in pairs(ipls) do
        if wanted[name] == nil then
            if record.before ~= record.active then setIpl(name, record.before) end
            ipls[name] = nil
        end
    end
    for name, active in pairs(wanted) do
        local record = ipls[name]
        if not record then
            local before = IsIplActive(name)
            record = {before = before, active = before}
            ipls[name] = record
        end
        if record.active ~= active then
            setIpl(name, active)
            record.active = active
        end
    end
end

local function syncZones(wanted)
    for key, record in pairs(zones) do
        local zone = wanted[key]
        if not zone or zone.peds ~= record.peds or zone.vehicles ~= record.vehicles then
            RemoveScenarioBlockingArea(record.handle, false)
            zones[key] = nil
        end
    end
    for key, zone in pairs(wanted) do
        if not zones[key] then
            local a, b = zone.min, zone.max
            local handle = AddScenarioBlockingArea(a[1] + 0.0, a[2] + 0.0, a[3] + 0.0,
                b[1] + 0.0, b[2] + 0.0, b[3] + 0.0, false, false, zone.peds, zone.vehicles)
            if handle and handle >= 0 then
                zones[key] = {handle = handle, peds = zone.peds, vehicles = zone.vehicles}
            else
                print('[chase_mapdata] Scenario block unavailable at ' .. key)
            end
        end
    end
end

local function setInterior(id, name, active, dirty)
    if active then ActivateInteriorEntitySet(id, name) else DeactivateInteriorEntitySet(id, name) end
    dirty[id] = true
end

local function syncInteriors()
    local wanted, dirty = {}, {}
    if next(requested) then
        local player = GetEntityCoords(PlayerPedId())
        for _, item in pairs(requested) do
            local p = item.at
            local dx, dy, dz = player.x - p[1], player.y - p[2], player.z - p[3]
            if dx * dx + dy * dy + dz * dz <= 90000 then
                local id = GetInteriorAtCoords(p[1] + 0.0, p[2] + 0.0, p[3] + 0.0)
                if id ~= 0 and IsInteriorReady(id) then
                    local key = id .. '/' .. item.name
                    local existing = wanted[key]
                    if existing and existing.active ~= item.active then
                        existing.conflict = true
                    else
                        wanted[key] = existing or {id = id, name = item.name, active = item.active}
                    end
                end
            end
        end
    end
    for key, record in pairs(applied) do
        if not wanted[key] or wanted[key].conflict then
            if record.before ~= record.active and IsInteriorReady(record.id)
                and IsInteriorEntitySetActive(record.id, record.name) == record.active then
                setInterior(record.id, record.name, record.before, dirty)
            end
            applied[key] = nil
        end
    end
    for key, item in pairs(wanted) do
        if not item.conflict then
            local record = applied[key]
            if not record then
                local before = IsInteriorEntitySetActive(item.id, item.name)
                record = {id = item.id, name = item.name, before = before, active = before}
                applied[key] = record
            end
            if record.active ~= item.active then
                setInterior(item.id, item.name, item.active, dirty)
                record.active = item.active
            end
        end
    end
    for id in pairs(dirty) do RefreshInterior(id) end
end

local function setParking(spots, active)
    for _, p in ipairs(spots) do
        SetAllVehicleGeneratorsActiveInArea(p[1] - 0.5, p[2] - 0.5, p[3] - 2.0, p[1] + 0.5, p[2] + 0.5, p[3] + 2.0, active, false)
    end
end

local function nearParking(spots)
    local player = GetEntityCoords(PlayerPedId())
    local spot = spots[1]
    local dx, dy = player.x - spot[1], player.y - spot[2]
    return dx * dx + dy * dy <= 250000.0
end

local function watchParking()
    if watching then return end
    watching = true
    CreateThread(function()
        while next(cleaned) and not closing do
            for _, group in pairs(cleaned) do
                if #group.cars > 0 and nearParking(group.cars) then setParking(group.cars, false) end
            end
            Wait(3000)
        end
        watching = false
    end)
end

local function syncStreets(wanted)
    for name, group in pairs(cleaned) do
        if not wanted[name] or wanted[name].key ~= group.key then
            for _, h in ipairs(group.hides) do RemoveModelHide(h[2] + 0.0, h[3] + 0.0, h[4] + 0.0, HIDE_RADIUS, h[1], false) end
            setParking(group.cars, true)
            cleaned[name] = nil
        end
    end
    local parking = false
    for name, group in pairs(wanted) do
        if not cleaned[name] then
            for _, h in ipairs(group.hides) do CreateModelHide(h[2] + 0.0, h[3] + 0.0, h[4] + 0.0, HIDE_RADIUS, h[1], true) end
            cleaned[name] = group
        end
        parking = parking or #group.cars > 0
    end
    if parking then watchParking() end
end

local function apply(state)
    syncZones(state.scenarios)
    syncStreets(state.streets or {})
    requested = state.sets
    if not next(requested) then syncInteriors() end
    syncIpls(state.ipls)
    if next(requested) then
        syncInteriors()
        if not polling then
            polling = true
            CreateThread(function()
                while next(requested) and not closing do
                    Wait(1500)
                    if not closing then syncInteriors() end
                end
                polling = false
            end)
        end
    end
end

RegisterNetEvent('chase.mapdata.apply', function(state)
    if source == 65535 and not closing then apply(state) end
end)

AddEventHandler('onClientResourceStart', function(name)
    if name == GetCurrentResourceName() then TriggerServerEvent('chase.mapdata.ready') end
end)

AddEventHandler('onClientResourceStop', function(name)
    if name == GetCurrentResourceName() then
        closing = true
        apply({ipls = {}, scenarios = {}, sets = {}, streets = {}})
    end
end)
