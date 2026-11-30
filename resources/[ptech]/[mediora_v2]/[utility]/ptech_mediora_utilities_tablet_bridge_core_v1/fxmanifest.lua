fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'ptech_mediora_utilities_tablet_bridge_core_v1'
author 'P-Tech'
description 'Utility Tabletと既存Mediora Core v1の接続アダプター'
version '0.1.0'

dependencies { 'ptech_mediora_core_v2', 'ptech_mediora_core', 'ox_lib', 'ox_inventory' }
shared_scripts { '@ox_lib/init.lua', 'config/config.lua' }
client_scripts { 'main/client/actions.lua', 'main/client/main.lua' }
