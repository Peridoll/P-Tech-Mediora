local C, H = Config.Helicam, MedioraHelicam
local prefix = 'ptech_mediora_vehicle_hericam:helicam:'
local busy = false

local function request(name, ...)
  local ok, result = pcall(lib.callback.await, prefix .. name, false, ...)
  if not ok or type(result) ~= 'table' or result.error then
    lib.notify({ title = 'ヘリカメラ設定', description = type(result) == 'table' and result.error
      or '設定を取得・保存できませんでした', type = 'error' })
    return nil
  end
  return result
end

local function open()
  if busy then return end
  busy = true
  H.Client.stop()
  local ped = PlayerPedId()
  local vehicle = GetVehiclePedIsIn(ped, false)
  if vehicle == 0 then vehicle = lib.getClosestVehicle(GetEntityCoords(ped), C.AdminDistance, true) or 0 end
  local netId = vehicle ~= 0 and NetworkGetEntityIsNetworked(vehicle) and NetworkGetNetworkIdFromEntity(vehicle) or 0
  local data = request('adminRead', netId)
  busy = false
  if not data then return end

  local options = {
    { title = '搭乗を必要とする勤務中JOB', description = table.concat(data.jobs, ', '), onSelect = function()
      local input = lib.inputDialog('搭乗を必要とする勤務中JOB', {
        { type = 'input', label = 'JOB名（カンマ区切り）', default = table.concat(data.jobs, ','), required = true },
      })
      if not input then return end
      local jobs = {}
      for name in input[1]:gmatch('[^,]+') do jobs[#jobs + 1] = name:match('^%s*(.-)%s*$') end
      if request('adminSave', { scope = 'jobs', revision = data.revision, jobs = jobs }) then open() end
    end },
    { title = 'JOB設定をconfigの値へ戻す', onSelect = function()
      if lib.alertDialog({ header = 'JOB設定を戻しますか？', content = 'configの初期値へ戻します。', cancel = true }) == 'confirm' then
        if request('adminSave', { scope = 'jobs', revision = data.revision, reset = true }) then open() end
      end
    end },
  }

  local aircraft = data.aircraft
  if aircraft and aircraft.config then
    options[#options + 1] = {
      title = 'この機体を個別設定',
      description = aircraft.plate .. (aircraft.id and (' / 保存ID: ' .. aircraft.id) or ' / 永続ID未取得'),
      disabled = not aircraft.id,
      onSelect = function()
        local draft = aircraft.override and H.copy(aircraft.override.patch) or {}
        local effective = H.merge(aircraft.inherited, draft)
        local fields = {
          { key = 'enabled', label = 'カメラ搭載', type = 'checkbox' },
          { key = 'offset', label = '取付位置（m）', axes = { 'x', 'y', 'z' } },
          { key = 'pitchMin', label = '上下の下限（°）' }, { key = 'pitchMax', label = '上下の上限（°）' },
          { key = 'yawMin', label = '左右の下限（°）' }, { key = 'yawMax', label = '左右の上限（°）' },
          { key = 'initialPitch', label = '起動時の上下角（°）' }, { key = 'initialYaw', label = '起動時の左右角（°）' },
          { key = 'fovMin', label = 'FOV最小（拡大端）' }, { key = 'fovMax', label = 'FOV最大（広角端）' },
          { key = 'fovStart', label = '起動時FOV' }, { key = 'panSpeed', label = '視点の感度' },
          { key = 'zoomStep', label = 'ズーム1段のFOV変化量' },
        }
        local show
        show = function()
          effective = H.merge(aircraft.inherited, draft)
          local entries = {}
          for _, field in ipairs(fields) do
            local value = effective[field.key]
            local text = field.axes and ('x: %s / y: %s / z: %s'):format(value.x, value.y, value.z)
              or tostring(value)
            entries[#entries + 1] = { title = field.label, description = text, onSelect = function()
              local inputs = {}
              if field.axes then
                for _, axis in ipairs(field.axes) do
                  inputs[#inputs + 1] = { type = 'number', label = axis, default = value[axis], precision = 2, required = true }
                end
              elseif field.type == 'checkbox' then
                inputs[1] = { type = 'checkbox', label = field.label, checked = value }
              else inputs[1] = { type = 'number', label = field.label, default = value, precision = 2, required = true } end
              local input = lib.inputDialog(field.label, inputs)
              if input then
                if field.axes then
                  draft.offset = draft.offset or {}
                  for index, axis in ipairs(field.axes) do
                    if input[index] ~= value[axis] then draft.offset[axis] = input[index] end
                  end
                elseif input[1] ~= value then draft[field.key] = input[1] end
              end
              show()
            end }
          end
          entries[#entries + 1] = { title = 'この機体の設定を保存', icon = 'floppy-disk', onSelect = function()
            local clean, why = H.validateCamera(draft, aircraft.inherited)
            if not clean then lib.notify({ description = why, type = 'error' }); show(); return end
            if request('adminSave', { scope = 'aircraft', netId = netId, revision = data.revision, patch = clean }) then
              lib.notify({ description = '機体設定を保存しました', type = 'success' }); open()
            end
          end }
          entries[#entries + 1] = { title = '個別設定を解除', description = 'モデル設定・汎用設定へ戻す', onSelect = function()
            if lib.alertDialog({ header = '個別設定を解除しますか？', content = 'この1台の上書き設定を削除します。', cancel = true }) == 'confirm' then
              if request('adminSave', { scope = 'aircraft', netId = netId, revision = data.revision, reset = true }) then open() end
            end
          end }
          lib.registerContext({ id = 'mediora_helicam_aircraft', title = '機体設定: ' .. aircraft.plate, options = entries })
          lib.showContext('mediora_helicam_aircraft')
        end
        show()
      end,
    }
  else options[#options + 1] = { title = '機体設定は対象ヘリの近くで開いてください', disabled = true } end
  lib.registerContext({ id = 'mediora_helicam_admin', title = 'ヘリカメラ管理', options = options })
  lib.showContext('mediora_helicam_admin')
end

RegisterCommand(C.Commands.Settings, function() CreateThread(open) end, false)
