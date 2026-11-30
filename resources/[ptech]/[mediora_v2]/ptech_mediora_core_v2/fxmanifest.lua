fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'ptech_mediora_core_v2'
author 'P-Tech'
description 'Utility Tablet用の共通設定・機能登録・接続管理'
version '0.1.1'

dependencies { 'ox_lib', 'qbx_core' }
shared_scripts { '@ox_lib/init.lua', 'config/config.lua', 'config/incidents.lua' }
client_script 'main/client/main.lua'
server_scripts { 'main/server/main.lua', 'main/server/incidents.lua' }
