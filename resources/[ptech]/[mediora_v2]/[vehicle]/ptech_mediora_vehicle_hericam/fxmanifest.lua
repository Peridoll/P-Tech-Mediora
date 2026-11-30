fx_version 'cerulean'
game 'gta5'
lua54 'yes'

author 'P-Tech'
description 'Mediora vehicle helicopter camera and scan helmet'
version '0.1.0'

ui_page 'main/ui/index.html'

shared_scripts {
  '@ox_lib/init.lua',
  'config/helicam.lua',
  'main/shared/helicam.lua',
}

client_scripts {
  'main/client/helicam_keys.lua',
  'main/client/helicam_scan.lua',
  'main/client/helicam.lua',
  'main/client/helicam_helmet.lua',
  'main/client/helicam_admin.lua',
}

server_scripts {
  'main/server/helicam.lua',
  'main/server/helicam_scan.lua',
}

files {
  'main/ui/index.html',
  'main/ui/helicam.js',
  'main/ui/helicam.css',
  'main/ui/helicam-scan.js',
  'main/ui/helicam-scan.css',
}

dependencies {
  '/onesync',
  'ox_lib',
  'qbx_core',
  'ox_inventory',
}
