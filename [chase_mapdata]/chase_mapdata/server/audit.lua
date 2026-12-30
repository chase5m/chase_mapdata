local chase = ChaseMapdata
local LIMIT <const> = 400000
local listings = {}
local KNOWN <const> = {awc = true, rel = true, txt = true, md = true, xml = true, meta = true, lua = true, json = true,
    dat = true, png = true, jpg = true, fxap = true, zip = true}

local function walk(path, depth, files, context)
    if depth > 12 then context.limited = true return end
    local handle = io.readdir(path)
    if not handle then return end
    local folders = {}
    local success = pcall(function()
        for entry in handle:lines() do
            context.count = context.count + 1
            if context.count > LIMIT then context.limited = true break end
            if entry ~= '.' and entry ~= '..' and not entry:find('[/\\]') then
                local kind = entry:lower():match('%.(%w+)$')
                if kind and (KNOWN[kind] or kind:match('^y%a%a%a?$')) then
                    files[entry:lower()] = true
                else
                    folders[#folders + 1] = entry
                end
            end
        end
    end)
    handle:close()
    if not success then context.limited = true end
    Wait(0)
    for _, folder in ipairs(folders) do
        if context.count > LIMIT then break end
        walk(path .. '/' .. folder, depth + 1, files, context)
    end
end

local function listing(name, context)
    if listings[name] then return listings[name] end
    local files = {}
    if name:match('^[%w_%.%-]+$') and name ~= '..' then
        local ok = pcall(walk, '@' .. name .. '/stream', 1, files, context)
        if not ok then context.limited = true end
    end
    listings[name] = files
    return files
end

function chase.forget(name) listings[name] = nil end

local function winner(owners)
    local best
    for name in pairs(owners) do
        if not best or name .. '/' > best .. '/' then best = name end
    end
    return best
end

local function isFar(file)
    return file:find('lodlights') or file:find('_occl_') or file:find('_lod') or file:find('slod')
end

local function collect(items, into, seen)
    for _, item in ipairs(items or {}) do
        local key = table.concat(item, ',')
        if not seen[key] then
            seen[key] = true
            into[#into + 1] = item
        end
    end
end

local function streetState(streets, running, owners, state)
    for name, item in pairs(streets) do
        if running[item.map] then
            local group, touched, seen = {hides = {}, cars = {}}, {}, {}
            for _, file in ipairs(item.files) do
                local best = owners and owners[file] and winner(owners[file])
                local safe = best and (best == name or best == item.map or chase.isPatch(best))
                if not safe then
                    touched[#touched + 1] = file
                    collect(item.hides[file], group.hides, seen)
                    collect(item.cars[file], group.cars, seen)
                end
            end
            group.key = table.concat(touched, ',')
            if #group.hides > 0 or #group.cars > 0 then state[name] = group end
        end
    end
end

local function compare(owners, active)
    local pairsFound, handled, covered = {}, {}, {}
    for _, patch in pairs(active) do
        for _, file in ipairs(patch.files) do
            covered[file] = covered[file] or {}
            for name in pairs(patch.members) do covered[file][name] = true end
        end
    end
    for file, names in pairs(owners) do
        for first in pairs(names) do
            if chase.isOurs(first) and not chase.isPatch(first) and not chase.isStreets(first) then
                for second in pairs(names) do
                    local ours = chase.isOurs(second)
                    local helper = chase.isPatch(second) or chase.isStreets(second)
                    local listed = ours and (first >= second
                        or (chase.includes[first] and chase.includes[first][second])
                        or (chase.includes[second] and chase.includes[second][first])
                        or (covered[file] and covered[file][first] and covered[file][second]))
                    if second ~= first and not helper and not listed then
                        local key = first .. '|' .. second
                        local found = pairsFound[key] or {map = first, other = second, near = {}, far = {}}
                        pairsFound[key] = found
                        local bucket = isFar(file) and found.far or found.near
                        bucket[file] = true
                    end
                end
            elseif chase.isStreets(first) then
                for second in pairs(names) do
                    if not chase.isOurs(second) then handled[second .. '|' .. first] = {second, first} end
                end
            end
        end
    end
    return pairsFound, handled
end

local function brief(set)
    local list = chase.sorted(set)
    return table.concat(list, ', ', 1, math.min(#list, 6)) .. (#list > 6 and (' and %d more'):format(#list - 6) or '')
end

local busy, again = false, nil

function chase.audit(streets, running, active, detailed, done)
    if busy then again = {streets, running, active, detailed, done} return end
    local state = {}
    if chase.FindClashes == false or not io.readdir then
        streetState(streets, running, nil, state)
        if detailed then chase.log('SCAN', 'This server version cannot list files. Street clean-up runs on all our maps instead.') end
        done(state)
        return
    end
    busy = true
    CreateThread(function()
        local context = {count = 0}
        local ours, owners = {}, {}
        local names = chase.sorted(running)
        for _, name in ipairs(names) do
            if chase.isOurs(name) then
                for file in pairs(listing(name, context)) do ours[file] = true end
            end
        end
        for _, name in ipairs(names) do
            for file in pairs(listing(name, context)) do
                if ours[file] then
                    owners[file] = owners[file] or {}
                    owners[file][name] = true
                end
            end
        end
        streetState(streets, running, owners, state)
        local found, handled = compare(owners, active)
        local problems = 0
        for _, key in ipairs(chase.sorted(found)) do
            local item = found[key]
            if next(item.near) then
                problems = problems + 1
                chase.log('CLASH', ('%s and %s change the same part of the GTA map. Update both. If something looks wrong, send us these lines.'):format(
                    item.map, item.other))
                chase.log('FILES', brief(item.near))
            elseif detailed then
                chase.log('NOTE', ('%s and %s share far lights or far models only. Both maps can stay.'):format(item.map, item.other))
                chase.log('FILES', brief(item.far))
            end
        end
        if detailed then
            for _, key in ipairs(chase.sorted(handled)) do
                chase.log('OK', ('%s keeps its own street files. Mapdata cleans up for %s.'):format(handled[key][1], handled[key][2]))
            end
            chase.log('SCAN', ('%d resources checked, %d clash(es).%s'):format(
                #names, problems, context.limited and ' Some folders could not be read.' or ''))
        end
        busy = false
        done(state)
        if again then
            local nextRun = again
            again = nil
            chase.audit(table.unpack(nextRun, 1, 5))
        end
    end)
end
