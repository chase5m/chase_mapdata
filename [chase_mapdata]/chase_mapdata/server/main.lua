local chase = ChaseMapdata
local self = GetCurrentResourceName()
local VERSION <const> = GetResourceMetadata(self, 'version', 0) or '?'
local owned, attempted, cooldown = {}, {}, {}
local allowed = {}
local snapshot, world, lastReport
local streets = {}
local ticket = 0
local delay = math.floor(math.max(250, math.min(30000, tonumber(chase.SettleMs) or 2500)))

local function discover(warn)
    local found = {running = {}, maps = {}, patches = {}, streets = {}, ours = {}}
    local names = {}
    for i = 0, GetNumResources() - 1 do
        local name = GetResourceByFindIndex(i)
        if name then
            names[#names + 1] = name
            if GetResourceState(name) == 'started' then
                found.running[name] = GetResourceMetadata(name, 'version', 0) or ''
            end
        end
    end
    local kinds = {
        map = {marker = 'chase_mapdata', into = found.maps},
        patch = {marker = 'chase_mapdata_patch', into = found.patches},
        streets = {marker = 'chase_mapdata_streets', into = found.streets}
    }
    for _, name in ipairs(names) do
        local kind = chase.isPatch(name) and 'patch' or chase.isStreets(name) and 'streets'
            or name:match('^chase[_%-]') and 'map'
        if chase.catalog[name] and found.running[name] then found.ours[name] = found.running[name] end
        if name ~= self and kind and (found.running[name] or kind == 'patch') then
            local info = kinds[kind]
            local version = GetResourceMetadata(name, info.marker, 0)
            if version then
                if version ~= '1' or GetNumResourceMetadata(name, info.marker) ~= 1 then
                    warn(name .. ': unsupported or duplicate ' .. info.marker .. ' declaration. Check for updates.')
                else
                    local data, reason = chase.profile(name, kind)
                    if data then info.into[name] = data else warn(name .. ': ' .. reason) end
                end
            end
        end
    end
    return found
end

local function reconnectHint()
    return #GetPlayers() > 0 and ' Players need to reconnect to see it.' or ''
end

local function stopOwned(name, warn)
    local state = GetResourceState(name)
    if state == 'started' then
        if not StopResource(name) then
            warn('Could not stop ' .. name)
            return false
        end
        chase.log('STOP', name .. ' is no longer needed.' .. reconnectHint())
    elseif state == 'starting' or state == 'stopping' then
        return false
    end
    owned[name] = nil
    return true
end

local function reconcile(plan)
    local active, safe = {}, true
    allowed = plan.patches
    for _, name in ipairs(chase.sorted(owned)) do
        if not plan.patches[name] and not stopOwned(name, plan.warn) then safe = false end
    end
    for _, name in ipairs(chase.sorted(plan.stray)) do
        if GetResourceState(name) == 'started' then
            owned[name] = true
            if not stopOwned(name, plan.warn) then safe = false end
        end
    end
    for name in pairs(attempted) do
        if not plan.patches[name] then attempted[name] = nil end
    end
    for _, name in ipairs(chase.sorted(plan.patches)) do
        local managed = chase.AutoPatches and not chase.ManualPatches[name]
        local state = GetResourceState(name)
        if state == 'started' then
            active[name] = plan.patches[name]
        elseif not managed then
            plan.warn('Manual patch required: ' .. name)
        elseif safe and state == 'stopped' and not attempted[name] then
            attempted[name] = true
            if StartResource(name) then
                owned[name] = true
                if GetResourceState(name) == 'started' then active[name] = plan.patches[name] end
                chase.log('START', name .. ' joins your maps.' .. reconnectHint())
            end
        end
        if not active[name] and managed then
            plan.warn('Patch unavailable: ' .. name .. '. Check startup and entitlement, then run chasemapcheck retry.')
        end
    end
    return active
end

local function hasWorld(state)
    return next(state.ipls) or next(state.scenarios) or next(state.sets) or next(state.streets)
end

local function publish(nextWorld)
    nextWorld.streets = streets
    local encoded = json.encode(nextWorld)
    if encoded == world then return end
    local previous = world
    world = encoded
    if previous or hasWorld(nextWorld) then
        TriggerClientEvent('chase.mapdata.apply', -1, nextWorld)
    end
end

local function update(action)
    local warnings, notes = {}, {}
    local function warn(message) warnings[message] = true end
    local function note(message) notes[message] = true end
    local found = discover(warn)
    local build = chase.readBuild()
    local plan = chase.plan(found.maps, found.patches, found.running, build, owned, warn, note)
    local active = reconcile(plan)
    chase.reviewFiles(plan, active)
    for name in pairs(plan.maps) do found.ours[name] = found.ours[name] or found.running[name] end
    local names, fixes, problems = chase.sorted(found.ours), chase.sorted(active), chase.sorted(warnings)
    snapshot = {
        version = VERSION, build = build or 'unknown', maps = names, registered = chase.sorted(found.maps),
        eligible = chase.sorted(plan.maps), patches = fixes, warnings = problems, notes = chase.sorted(notes)
    }
    local summary = ('Chase Mapdata %s | %d map(s), %d patch(es), %d warning(s)'):format(VERSION, #names, #fixes, #problems)
    local signature = table.concat({summary, table.concat(names), table.concat(fixes), table.concat(problems)}, '|')
    if action or signature ~= lastReport then
        lastReport = signature
        chase.log('READY', summary)
        if action or chase.Verbose then
            for _, name in ipairs(names) do
                chase.log('MAP', ('%s (%s) %s'):format(chase.catalog[name] or name, name, found.ours[name]))
            end
            for _, name in ipairs(fixes) do chase.log('PATCH', name) end
            for _, message in ipairs(snapshot.notes) do chase.log('NOTE', message) end
        end
        for i, message in ipairs(problems) do
            if i <= 12 or action then chase.log('REVIEW', message) end
        end
        if #problems > 12 and not action then chase.log('MORE', 'Run chasemapcheck for all warnings.') end
    end
    publish(plan.world)
    if #names > 0 or next(found.streets) then
        chase.audit(found.streets, found.running, active, action ~= nil, function(state)
            streets = state
            publish(json.decode(world))
        end)
    elseif next(streets) then
        streets = {}
        publish(plan.world)
    end
end

local function schedule()
    ticket = ticket + 1
    local pending = ticket
    SetTimeout(delay, function()
        if pending == ticket then update() end
    end)
end

local function mayStart(name)
    if not chase.AutoPatches or chase.ManualPatches[name] or allowed[name] then return true end
    local patch = chase.profile(name, 'patch')
    if not patch then return false end
    for _, options in ipairs(patch.needs) do
        local installed = false
        for _, map in ipairs(options) do
            if GetResourceState(map) ~= 'missing' then installed = true end
        end
        if not installed then return false end
    end
    return true
end

AddEventHandler('onResourceStarting', function(name)
    if not chase.isPatch(name) or not GetResourceMetadata(name, 'chase_mapdata_patch', 0) then return end
    if mayStart(name) then return end
    CancelEvent()
    chase.log('OK', name .. ' stays off because you do not have both of its maps. This is normal.')
end)
AddEventHandler('onResourceStart', function(name)
    chase.forget(name)
    schedule()
end)
AddEventHandler('onResourceListRefresh', schedule)
AddEventHandler('onResourceStop', function(name)
    if name == self then
        for _, patch in ipairs(chase.sorted(owned)) do
            stopOwned(patch, function(message) chase.log('REVIEW', message) end)
        end
    else
        owned[name] = nil
        chase.forget(name)
        schedule()
    end
end)

RegisterNetEvent('chase.mapdata.ready', function()
    local player = tonumber(source)
    if not player or player < 1 or not world then return end
    local now = GetGameTimer()
    if cooldown[player] and now >= cooldown[player] and now - cooldown[player] < 5000 then return end
    cooldown[player] = now
    local state = json.decode(world)
    if hasWorld(state) then TriggerClientEvent('chase.mapdata.apply', player, state) end
end)

AddEventHandler('playerDropped', function() cooldown[tonumber(source)] = nil end)

RegisterCommand('chasemapcheck', function(player, args)
    if player ~= 0 then return end
    local action = args[1] or 'status'
    if action ~= 'status' and action ~= 'scan' and action ~= 'retry' then
        chase.log('HELP', 'chasemapcheck, or chasemapcheck retry')
        return
    end
    if action == 'retry' then attempted = {} end
    update(action)
end, true)

exports('chaseMapStatus', function()
    if not snapshot then return {pending = true} end
    return json.decode(json.encode(snapshot))
end)

schedule()
