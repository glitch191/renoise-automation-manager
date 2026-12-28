-- Finds the parameter the user is moving, in a device of the track or in
-- the instrument plugin of an Instr. Automation device: Renoise tells tools
-- only the name and position of a plugin parameter, so with hundreds of
-- similar names, moving the control is the surest way to pick the right one.
--
-- Values are only read, from the start to the first move. Parameters that
-- move by themselves (automation, modulation) in the first instants are
-- ignored.

local IO = require "bridge.song_io"
local IA = require "bridge.instr_automation"

local W = {}
W.__index = W

W.SETTLE = 0.4     -- seconds used to find what moves by itself
W.TIMEOUT = 60     -- seconds
W.THRESHOLD = 0.005 -- part of the range of a parameter that counts as a move

local function devices_print(track)
  local out = {}
  for i = 1, #track.devices do out[i] = track.devices[i].device_path end
  return table.concat(out, "|")
end

function W.new(song, track_index, now)
  local self = setmetatable({ song = song, track_index = track_index, now = now or function() return os.clock() end, list = {} }, W)
  local track = song.tracks[track_index]
  self.print = devices_print(track)
  self.start = self.now()
  -- is_automated and is_automatable are not valid for the parameters of
  -- instrument plugins: only ask track devices
  local function watch(param, item)
    item.param, item.value = param, param.value
    item.range = param.value_max - param.value_min
    if item.range > 0 then self.list[#self.list + 1] = item end
  end
  local reachable = {}
  for di = 1, #track.devices do
    local dev = track.devices[di]
    local info = IA.describe(song, dev)
    if info.is then self.has_instr_automation = true end
    if info.names then
      local slot_of = IA.slots_by_number(info)
      for _, index in ipairs(info.instruments) do
        reachable[index] = true
        local params = song.instruments[index].plugin_properties.plugin_device.parameters
        for n = 1, #params do
          local slot = slot_of[n]
          -- moved by its own automation while playing
          if not (slot and dev.parameters[slot].is_automated) then
            watch(params[n], { device_index = di, plugin_param = not slot and n or nil, param_index = slot })
          end
        end
      end
    else
      for pi = 1, #dev.parameters do
        local param = dev.parameters[pi]
        if param.is_automatable and not param.is_automated then
          watch(param, { device_index = di, param_index = pi })
        end
      end
    end
  end
  -- the other instruments are watched only to explain why their controls
  -- cannot be added on this track
  for index = 1, #song.instruments do
    local plugin = song.instruments[index].plugin_properties.plugin_device
    if plugin and not reachable[index] then
      local params = plugin.parameters
      for n = 1, #params do watch(params[n], { instrument = index }) end
    end
  end
  return self
end

-- Returns "wait", "timeout", "gone" (track or devices changed), or "found"
-- with an entry for Session:add_entry. While waiting, the second result is
-- the index of another instrument whose control was moved, once for each.
function W:poll(track_index)
  local track = self.song.tracks[self.track_index]
  if track_index ~= self.track_index or not track or devices_print(track) ~= self.print then return "gone" end
  local elapsed = self.now() - self.start
  if elapsed > W.TIMEOUT then return "timeout" end
  local best, best_move = nil, W.THRESHOLD
  local other, other_move = nil, W.THRESHOLD
  for i = #self.list, 1, -1 do
    local item = self.list[i]
    local move = math.abs(item.param.value - item.value) / item.range
    if move > 0 and elapsed < W.SETTLE then
      table.remove(self.list, i)
    elseif item.instrument then
      if move > other_move then other, other_move = item.instrument, move end
    elseif move > best_move then
      best, best_move = item, move
    end
  end
  if not best then
    if not other then return "wait" end
    for i = #self.list, 1, -1 do
      if self.list[i].instrument == other then table.remove(self.list, i) end
    end
    return "wait", other
  end
  local entry = { device_index = best.device_index, param_index = best.param_index, plugin_param = best.plugin_param }
  if entry.param_index then
    entry.key = IO.key_at(self.song, self.track_index, entry.device_index, entry.param_index)
  end
  return "found", entry
end

return W
