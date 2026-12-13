fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'P-Tech'
description 'Mediora Escort - carry, consent, character settings and vehicle transfer'
version '0.4.0-test'
shared_scripts { '@ox_lib/init.lua', 'config/config.lua', 'main/shared/targets.lua' }
client_scripts { 'main/client/pickup_recovery.lua', 'main/client/client.lua' }
server_scripts { 'main/server/pickup_recovery.lua', 'main/server/server.lua' }
dependencies { 'ox_lib', 'qbx_core', 'ox_target', '/onesync' }
