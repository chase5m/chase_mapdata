function ChaseMapdata.readBuild()
    local value = GetConvar('sv_enforceGameBuild', '')
    return tonumber(value:match('^%d+$'))
end

function ChaseMapdata.log(level, message)
    print(('[chase_mapdata] %s | %s'):format(level, message))
end
