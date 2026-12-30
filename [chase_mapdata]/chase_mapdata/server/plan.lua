local chase = ChaseMapdata

local function joaat(text)
    local hash = 0
    for i = 1, #text do
        hash = (hash + text:byte(i)) & 0xffffffff
        hash = (hash + (hash << 10)) & 0xffffffff
        hash = hash ~ (hash >> 6)
    end
    hash = (hash + (hash << 3)) & 0xffffffff
    hash = hash ~ (hash >> 11)
    return (hash + (hash << 15)) & 0xffffffff
end

local function claim(index, key, name)
    index[key] = index[key] or {}
    index[key][name] = true
end

local function match(patch, running, plan, build)
    if not chase.inRange(patch, build) then return false, 'game build outside patch range' end
    local present = {}
    for _, options in ipairs(patch.needs) do
        local found
        for _, name in ipairs(options) do
            if running[name] and not plan.paused[name] then
                found = true
                present[name] = true
                if name >= patch.resource then return false, 'unsafe stream order for ' .. name end
            end
        end
        if not found then return false end
    end
    for _, file in ipairs(patch.files) do
        for owner in pairs(plan.files[file] or {}) do
            if not patch.members[owner] then return false end
        end
    end
    return true, nil, present
end

local function better(a, b)
    if #a.needs ~= #b.needs then return #a.needs > #b.needs end
    if a.schema ~= b.schema then return a.schema > b.schema end
    return a.resource < b.resource
end

local function resolvePatches(plan, patches, running, build)
    local matched, taken = {}, {}
    for _, name in ipairs(chase.sorted(patches)) do
        local patch = patches[name]
        local ok, reason, present = match(patch, running, plan, build)
        if ok then
            matched[#matched + 1] = {patch = patch, present = present}
        elseif running[name] and chase.AutoPatches and not chase.ManualPatches[name] then
            plan.stray[name] = true
        elseif running[name] and not plan.owned[name] then
            plan.warn('Unmatched patch already running: ' .. name .. '. Check its versions and startup settings.')
            for _, file in ipairs(patch.files) do taken[file] = name end
        elseif reason then
            plan.warn(name .. ' skipped: ' .. reason)
        end
    end
    table.sort(matched, function(a, b) return better(a.patch, b.patch) end)
    for _, item in ipairs(matched) do
        local patch, clash = item.patch, nil
        for _, file in ipairs(patch.files) do clash = clash or taken[file] end
        if clash then
            plan.note(patch.resource .. ' is not needed. ' .. clash .. ' already covers these files.')
            if running[patch.resource] and not chase.ManualPatches[patch.resource] and chase.AutoPatches then
                plan.stray[patch.resource] = true
            end
        else
            for _, file in ipairs(patch.files) do taken[file] = patch.resource end
            plan.patches[patch.resource] = patch
            for name in pairs(item.present) do
                local version = plan.maps[name] and plan.maps[name].revision or running[name]
                local tested = patch.tested[name]
                local known = not tested or #tested == 0
                for _, value in ipairs(tested or {}) do known = known or value == version end
                if not known then
                    plan.note(('%s was made for another version of %s. It still runs. Get the latest Mapdata when you can.'):format(
                        patch.resource, name))
                end
            end
        end
    end
end

local function worldPlan(maps, warn)
    local world = {ipls = {}, scenarios = {}, sets = {}, streets = {}}
    local rejected = {}
    for _, name in ipairs(chase.sorted(maps)) do
        local worldData = maps[name].world
        if chase.World.Ipls then
            for key, active in pairs(worldData.ipls) do
                if world.ipls[key] ~= nil and world.ipls[key] ~= active then
                    rejected[key] = true
                    warn('Opposing IPL requests for ' .. key .. '. Leaving it unmanaged.')
                end
                if rejected[key] then world.ipls[key] = nil else world.ipls[key] = active end
            end
        end
        if chase.World.Scenarios then
            for _, zone in ipairs(worldData.scenarios) do
                local key = table.concat(zone.min, ',') .. '/' .. table.concat(zone.max, ',')
                local old = world.scenarios[key]
                if old then
                    old.peds = old.peds or zone.peds
                    old.vehicles = old.vehicles or zone.vehicles
                else
                    world.scenarios[key] = {min = zone.min, max = zone.max, peds = zone.peds, vehicles = zone.vehicles}
                end
            end
        end
        if chase.World.EntitySets then
            for _, item in ipairs(worldData.sets) do
                local key = table.concat(item.at, ',') .. '/' .. item.name
                if world.sets[key] and world.sets[key].active ~= item.active then
                    rejected[key] = true
                    warn('Opposing interior choices for ' .. key .. '. Leaving it unmanaged.')
                end
                if rejected[key] then world.sets[key] = nil else world.sets[key] = item end
            end
        end
    end
    return world
end

function chase.plan(profiles, patches, running, build, owned, warn, note)
    local plan = {files = {}, maps = {}, patches = {}, stray = {}, paused = {}, warn = warn, note = note, owned = owned}
    local identifiers, sites = {}, {}
    for name, profile in pairs(profiles) do
        for _, file in ipairs(profile.files) do claim(plan.files, file, name) end
        for _, id in ipairs(profile.ids) do claim(identifiers, id, name) end
        for _, site in ipairs(profile.sites) do claim(sites, site, name) end
        for _, other in ipairs(profile.conflicts) do
            if running[other] then warn(name .. ' lists a known conflict with ' .. other) end
        end
        if chase.inRange(profile, build) then
            plan.maps[name] = profile
        else
            warn(('%s needs game build %d to %d. Check sv_enforceGameBuild. Controls paused.'):format(
                name, profile.minBuild, profile.maxBuild))
        end
    end
    for site, owners in pairs(sites) do
        local names = chase.sorted(owners)
        if #names > 1 then
            warn('Exclusive site ' .. site .. ' has multiple maps: ' .. table.concat(names, ', ') .. '. Choose one.')
            for _, name in ipairs(names) do plan.maps[name] = nil end
        end
    end
    local explained = {}
    for file, owners in pairs(plan.files) do
        local base = next(owners, next(owners)) and file:match('^(.+)%.ymap$')
        if base then explained[('ymap_%08x'):format(joaat(base))] = true end
    end
    for id, owners in pairs(identifiers) do
        local names = chase.sorted(owners)
        if #names > 1 and not explained[id] then
            warn('Shared internal ID ' .. id .. ' in ' .. table.concat(names, ' and ') .. '. Update both maps.')
        end
    end
    for name in pairs(profiles) do
        if not plan.maps[name] then plan.paused[name] = true end
    end
    resolvePatches(plan, patches, running, build)
    plan.world = worldPlan(plan.maps, warn)
    return plan
end

function chase.reviewFiles(plan, active)
    local covered = {}
    for name, patch in pairs(plan.patches) do
        if active[name] then
            for _, file in ipairs(patch.files) do covered[file] = name end
        end
    end
    for file, owners in pairs(plan.files) do
        local names = chase.sorted(owners)
        if #names > 1 and not covered[file] then
            plan.warn('No active fix for ' .. file .. ' shared by ' .. table.concat(names, ', '))
        end
    end
end
