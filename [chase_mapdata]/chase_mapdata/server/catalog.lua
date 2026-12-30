local chase = ChaseMapdata

chase.catalog = {
    ['chase_lspd_hq'] = '7-Story Beachfront Police Department',
    ['chase_lspd_hq_pier'] = 'Beachfront Police Department pier',
    ['chase_strawberry_block_v2'] = 'Strawberry Block V2',
    ['chase_strawberry_block'] = 'Strawberry Block',
    ['chase_bodyworks'] = 'Chase Bodyworks',
    ['chase_vesperwick'] = 'Main Clothing Plaza',
    ['chase-popular-block'] = 'Popular St Block',
    ['chase-mirror-district'] = 'Mirror Park District',
    ['chase-legion-square'] = 'Legion Square',
    ['chase-legion-xmas'] = 'Legion Square Christmas',
    ['gas-house-map'] = 'Gas House',
    ['rosie-and-rye-map'] = 'Rosie & Rye',
    ['family-block-map'] = 'Family Compound'
}

chase.includes = {
    ['chase-popular-block'] = {['chase-mirror-district'] = true, ['chase-legion-square'] = true},
    ['chase-legion-xmas'] = {['chase-legion-square'] = true},
    ['chase_lspd_hq_pier'] = {['chase_lspd_hq'] = true}
}

function chase.isOurs(name)
    return chase.catalog[name] ~= nil or name:match('^chase[_%-]') ~= nil or name:match('^000_chase_') ~= nil
end

function chase.isStreets(name)
    return name:match('^000_chase_[a-z0-9_]+_streets$') ~= nil
end

function chase.isPatch(name)
    return name:match('^chase_zzpatch_') ~= nil
end
