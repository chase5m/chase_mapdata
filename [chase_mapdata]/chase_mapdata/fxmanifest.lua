fx_version 'cerulean'
game 'gta5'
lua54 'yes'

author 'Chase Development Studios'
description 'Chase Mapdata | One resource that makes all Chase Studios maps work together'
version '2.0.0'

server_scripts {
    'config.lua',
    'adapters/server.lua',
    'server/catalog.lua',
    'server/profile.lua',
    'server/plan.lua',
    'server/audit.lua',
    'server/main.lua'
}

client_script 'client/world.lua'

escrow_ignore {
    'config.lua',
    'adapters/server.lua'
}
