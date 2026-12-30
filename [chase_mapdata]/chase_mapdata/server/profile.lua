local chase = ChaseMapdata

function chase.sorted(set)
    local keys = {}
    for key in pairs(set) do keys[#keys + 1] = key end
    table.sort(keys)
    return keys
end

local function check(condition, message)
    if not condition then error(message, 0) end
end

local function integer(value, minimum, maximum)
    return type(value) == 'number' and value >= minimum and value <= maximum and value % 1 == 0
end

local function token(value)
    return type(value) == 'string' and #value <= 180 and value:match('^[%w_%.%@%-%[%]%+]+$')
end

local function point(value)
    if type(value) ~= 'table' or #value ~= 3 then return false end
    for i = 1, 3 do
        if type(value[i]) ~= 'number' or not (math.abs(value[i]) <= 50000) then return false end
    end
    return true
end

local function dictionary(value, limit, validate)
    check(type(value) == 'table', 'expected an object')
    local count = 0
    for key, item in pairs(value) do
        count = count + 1
        check(count <= limit and token(key), 'invalid key or too many entries')
        validate(key, item)
    end
    return value
end

local function list(value, limit, validate)
    check(type(value) == 'table' and #value <= limit, 'invalid array or too many entries')
    for key, item in pairs(value) do
        check(integer(key, 1, #value), 'expected an array')
        validate(item)
    end
    return value
end

local function names(values, limit)
    local seen = {}
    return list(values, limit, function(name)
        check(token(name) and name == name:lower() and not seen[name], 'bad or repeated identifier')
        seen[name] = true
    end)
end

local function validateWorld(world)
    dictionary(world.ipls, 128, function(name, active)
        check(name == name:lower() and type(active) == 'boolean', 'bad IPL')
    end)
    list(world.scenarios, 64, function(zone)
        check(point(zone.min) and point(zone.max), 'bad scenario coordinates')
        for axis = 1, 3 do
            local size = zone.max[axis] - zone.min[axis]
            check(size > 0 and size <= 500, 'scenario box must span 0 to 500 metres per axis')
        end
        check(type(zone.peds) == 'boolean' and type(zone.vehicles) == 'boolean'
            and (zone.peds or zone.vehicles), 'bad scenario flags')
    end)
    list(world.sets, 128, function(item)
        check(point(item.at) and token(item.name) and item.name == item.name:lower()
            and type(item.active) == 'boolean', 'bad interior entity set')
    end)
end

local function streamOnly(name, what)
    for _, key in ipairs({'client_script', 'server_script', 'shared_script', 'provide', 'ui_page'}) do
        check(GetNumResourceMetadata(name, key) == 0, what .. ' must be stream-only')
    end
    for i = 0, GetNumResourceMetadata(name, 'dependency') - 1 do
        check(GetResourceMetadata(name, 'dependency', i) == '/assetpacks', what .. ' cannot start dependencies')
    end
end

local function read(name, path)
    local raw = LoadResourceFile(name, path)
    check(raw and #raw <= 2097152, 'missing or oversized ' .. path)
    local data = json.decode(raw)
    check(type(data) == 'table' and data.resource == name, 'wrong folder name in ' .. path)
    names(data.files, 20000)
    return data
end

local function validatePatch(name)
    local data = read(name, 'chase_patch.json')
    check(name:match('^chase_zzpatch_[a-z0-9_]+$') and #data.files > 0, 'bad patch name or empty patch')
    check(integer(data.minBuild, 0, 99999) and integer(data.maxBuild, data.minBuild, 99999),
        'invalid game build range')
    data.tested = data.tested or {}
    if data.schema == 1 then
        data.needs = {}
        for _, group in ipairs({'maps', 'external'}) do
            dictionary(data[group], 32, function(resource, version)
                check(token(version), 'missing version for ' .. resource)
                data.needs[#data.needs + 1] = {resource}
                data.tested[resource] = {version}
            end)
        end
    else
        check(data.schema == 2, 'this patch needs a newer Mapdata')
        dictionary(data.tested, 64, function(_, versions) list(versions, 64, function(v) check(token(v), 'bad version') end) end)
    end
    data.members = {}
    list(data.needs, 32, function(options)
        list(options, 16, function(resource)
            check(token(resource), 'invalid map name')
            data.members[resource] = true
        end)
        check(#options > 0, 'empty map group')
    end)
    check(#data.needs >= 2, 'a patch must join at least two resources')
    streamOnly(name, 'managed patches')
    return data
end

local function validateStreets(name)
    local data = read(name, 'chase_streets.json')
    check(data.schema == 1 and token(data.map), 'unsupported street file list')
    local known = {}
    for _, file in ipairs(data.files) do known[file] = true end
    dictionary(data.hides, 512, function(file, items)
        check(known[file], 'street file missing from the list')
        list(items, 4000, function(item)
            check(type(item) == 'table' and #item == 4 and integer(item[1], 0, 4294967295)
                and point({item[2], item[3], item[4]}), 'bad street object')
        end)
    end)
    dictionary(data.cars, 512, function(file, items)
        check(known[file], 'street file missing from the list')
        list(items, 1000, function(item) check(point(item), 'bad parking spot') end)
    end)
    streamOnly(name, 'street files')
    return data
end

local function validateMap(name)
    local data = read(name, 'chase_mapdata.json')
    check(data.schema == 1, 'unsupported map profile')
    check(integer(data.minBuild, 0, 99999) and integer(data.maxBuild, data.minBuild, 99999),
        'invalid game build range')
    check(name:match('^chase[_%-][a-z0-9_%-]+$') and token(data.revision), 'invalid map identity')
    names(data.ids, 30000)
    names(data.sites, 128)
    names(data.conflicts, 256)
    validateWorld(data.world)
    local linked = false
    for i = 0, GetNumResourceMetadata(name, 'dependency') - 1 do
        if GetResourceMetadata(name, 'dependency', i) == 'chase_mapdata' then linked = true end
    end
    check(linked, 'missing dependency on chase_mapdata')
    return data
end

local readers = {map = validateMap, patch = validatePatch, streets = validateStreets}

function chase.profile(name, kind)
    local ok, value = pcall(readers[kind], name)
    if ok then return value end
    return nil, tostring(value):sub(1, 180)
end

function chase.inRange(profile, build)
    return not build or (build >= profile.minBuild and build <= profile.maxBuild)
end
