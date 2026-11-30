fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'ptech_mediora_utilities_tablet'
author 'P-Tech'
description 'Mediora v2 Utility Tablet'
version '0.1.1'

dependencies { 'ptech_mediora_core_v2', 'ox_lib', 'ox_inventory' }
shared_scripts { '@ox_lib/init.lua', 'config/config.lua' }
client_script 'main/client/main.lua'
ui_page 'ui/index.html'
nui_callback_strict_mode 'true'
files { 'ui/**/*' }
