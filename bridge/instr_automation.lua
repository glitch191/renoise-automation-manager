-- The native "*Instr. Automation" device: 35 slots, each mapped to one
-- parameter of the plugin of an instrument (which can have hundreds).
--
-- What Renoise 3.5.5 gives to tools, checked on a real song:
-- - slot names follow the mapping (blank when nothing is mapped);
-- - the preset data of the device holds the mapping as ParameterNumber0 to
--   ParameterNumber34 (0-based plugin parameter) and no parameter value, so
--   writing it changes the mapping only;
-- - the linked instrument is not available anywhere. It is found by
--   comparing the slot names with the plugin parameters of the instruments,
--   then, when several instruments have the same plugin, the current values
--   (only read). Instruments with the same plugin and the same values cannot
--   be told apart: all their numbers are shown.
--
-- Everything falls back to plain device and slot names when no instrument
-- matches.

local A = {}

A.DEVICE_NAME = "Instr. Automation"
A.DIGITS = "123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

function A.is(dev)
  return string.find(dev.device_path, "/Native/", 1, true) ~= nil
    and string.find(dev.device_path, A.DEVICE_NAME, 1, true) ~= nil
end

function A.is_blank(name)
  return string.find(name or "", "%S") == nil
end

-- Mapping of the device: { [slot] = plugin parameter }, both 1-based.
function A.numbers(dev)
  local ok, xml = pcall(function() return dev.active_preset_data end)
  local out = {}
  if not ok or type(xml) ~= "string" then return out end
  for slot, number in string.gmatch(xml, "<ParameterNumber(%d+)>%s*(%d+)%s*</ParameterNumber%d+>") do
    out[tonumber(slot) + 1] = tonumber(number) + 1
  end
  return out
end

local function plugin_of(instrument)
  local ok, plugin = pcall(function() return instrument.plugin_properties.plugin_device end)
  return ok and plugin or nil
end

-- True when every mapped slot has the name of the plugin parameter it
-- points to. parameter() raises when the plugin has fewer parameters.
local function matches(plugin, slots, numbers)
  local ok, same = pcall(function()
    local compared = 0
    for i = 1, #slots do
      if numbers[i] and not A.is_blank(slots[i]) then
        if plugin:parameter(numbers[i]).name ~= slots[i] then return false end
        compared = compared + 1
      end
    end
    return compared > 0
  end)
  return ok and same
end

-- Keep the instruments whose parameter values are the ones of the slots.
-- Returns the only best one, or every candidate when there is no clear one.
local function narrow(song, dev, info)
  local list = info.instruments
  if #list < 2 then return list end
  local params = dev.parameters
  local best, best_score, tie, compared = nil, -1, false, 0
  for _, index in ipairs(list) do
    local plugin, score = plugin_of(song.instruments[index]), 0
    compared = 0
    for slot = 1, #params do
      local number = info.numbers[slot]
      if number and not A.is_blank(info.slots[slot]) then
        compared = compared + 1
        if math.abs(params[slot].value - plugin:parameter(number).value) < 1e-4 then score = score + 1 end
      end
    end
    if score > best_score then
      best, best_score, tie = index, score, false
    elseif score == best_score then
      tie = true
    end
  end
  if tie or best_score * 2 < compared then return list end
  return { best }
end

-- "VST3: Hive (Program 0)" -> "Hive"
local function short(name)
  name = string.gsub(name or "", "^%u[%u%d]*: ", "")
  return (string.gsub(name, " %(Program %d+%)$", ""))
end

-- Everything the lanes and menus need to know about one device:
-- { label, slots = names, numbers, instruments = matching indices,
--   names = plugin parameter names or nil, count = { [name] = occurrences } }
function A.describe(song, dev)
  local info = { label = dev.display_name, is = A.is(dev) }
  if not info.is then return info end
  info.numbers, info.slots, info.instruments = A.numbers(dev), {}, {}
  local params = dev.parameters
  for i = 1, #params do info.slots[i] = params[i].name end

  local instruments = song.instruments
  for i = 1, #instruments do
    local plugin = plugin_of(instruments[i])
    if plugin and matches(plugin, info.slots, info.numbers) then
      info.instruments[#info.instruments + 1] = i
    end
  end
  info.instruments = narrow(song, dev, info)
  if #info.instruments == 0 then return info end
  local found = plugin_of(instruments[info.instruments[1] ])
  for _, index in ipairs(info.instruments) do
    if plugin_of(instruments[index]).name ~= found.name then return info end
  end

  info.names, info.count = {}, {}
  local all = found.parameters
  for i = 1, #all do
    local name = all[i].name
    info.names[i] = name
    info.count[name] = (info.count[name] or 0) + 1
  end
  if string.gsub(dev.display_name, "^%*", "") == A.DEVICE_NAME then
    if #info.instruments == 1 then
      local index = info.instruments[1]
      local name = short(instruments[index].name)
      if A.is_blank(name) then name = short(found.short_name) end
      info.label = string.format("Instr. %02X %s", index - 1, name)
    else
      local list = {}
      for i, index in ipairs(info.instruments) do
        list[i] = i <= 4 and string.format("%02X", index - 1) or "..."
        if i > 4 then break end
      end
      info.label = "Instr. " .. table.concat(list, "/") .. " " .. short(found.short_name)
    end
  end
  return info
end

-- { [plugin parameter] = first slot mapped to it }
function A.slots_by_number(info)
  local out = {}
  for slot = #info.slots, 1, -1 do
    local n = info.numbers[slot]
    if n and info.names[n] == info.slots[slot] then out[n] = slot end
  end
  return out
end

-- Name of a plugin parameter; its number is added when the plugin has
-- several parameters with that name ("Cutoff (036)", "Cutoff (078)").
function A.plugin_label(info, number)
  local name = info.names[number]
  if info.count[name] > 1 then
    local digits = #tostring(#info.names)
    return string.format("%s (%0" .. digits .. "d)", name, number)
  end
  return name
end

-- Name of a slot: "Slot 4" when nothing is mapped.
function A.slot_label(info, slot)
  local name, number = info.slots[slot], info.numbers[slot]
  if A.is_blank(name) then return "Slot " .. slot end
  local label, same = name, 0
  if info.names and number and info.names[number] == name then
    label = A.plugin_label(info, number)
    for _, n in pairs(info.numbers) do
      if n == number then same = same + 1 end
    end
  else
    for i = 1, #info.slots do
      if info.slots[i] == name then same = same + 1 end
    end
  end
  if same > 1 then label = string.format("%s (slot %d)", label, slot) end
  return label
end

-- True when the two devices have the same mapping and slot names.
function A.same_mapping(a, b)
  local x, y = A.numbers(a), A.numbers(b)
  local p, q = a.parameters, b.parameters
  if #p ~= #q then return false end
  for i = 1, #p do
    if x[i] ~= y[i] or p[i].name ~= q[i].name then return false end
  end
  return true
end

--------------------------------------------------------------------------------
-- changing the mapping

-- Slots driven by effect commands of the track ("3A": device 3, slot 10).
local function commanded_slots(song, track_index, device_index)
  local used = {}
  local device_char = string.sub(A.DIGITS, device_index - 1, device_index - 1)
  if device_char == "" then return used end
  for _, column in song.pattern_iterator:effect_columns_in_track(track_index, false) do
    local n = column.number_string
    if string.sub(n, 1, 1) == device_char then
      local slot = string.find(A.DIGITS, string.sub(n, 2, 2), 1, true)
      if slot then used[slot] = true end
    end
  end
  return used
end

-- A slot that can be mapped to something else without breaking anything the
-- tool can see: no automation in any pattern, no effect command, not MIDI
-- mapped, not shown in the mixer. Blank slots first, then slots still on
-- their default parameter, from the last one. Returns nil when all are used.
function A.free_slot(song, track_index, device_index)
  local dev = song.tracks[track_index].devices[device_index]
  local numbers, params = A.numbers(dev), dev.parameters
  local commanded = commanded_slots(song, track_index, device_index)
  local best, best_rank
  for slot = #params, 1, -1 do
    local p = params[slot]
    local free = numbers[slot] and p.is_automatable and not commanded[slot]
      and not p.is_automated and not p.is_midi_mapped and not p.show_in_mixer
    if free then
      for pi = 1, #song.patterns do
        if song.patterns[pi].tracks[track_index]:find_automation(p) then free = false break end
      end
    end
    if free then
      local rank = A.is_blank(p.name) and 1 or (numbers[slot] == slot and 2 or 3)
      if not best or rank < best_rank then best, best_rank = slot, rank end
    end
  end
  return best
end

-- Map a slot to a plugin parameter (both 1-based). Returns ok, error. The
-- previous mapping is restored when Renoise did not do what was asked. Only
-- the number can be checked: Renoise renames the slot a moment later.
function A.map_slot(dev, slot, number)
  local before = dev.active_preset_data
  local tag = "ParameterNumber" .. (slot - 1)
  local after, count = string.gsub(before, "(<" .. tag .. ">)%s*%d+%s*(</" .. tag .. ">)",
    "%1 " .. (number - 1) .. "%2")
  after = string.gsub(after, "(<" .. tag .. ">) ", "%1")
  if count ~= 1 then return false, "Slot " .. slot .. " not found in the device data." end
  local ok, err = pcall(function() dev.active_preset_data = after end)
  if ok and A.numbers(dev)[slot] == number then
    return true
  end
  pcall(function() dev.active_preset_data = before end)
  return false, "Renoise did not accept the new mapping" .. (ok and "." or (": " .. tostring(err)))
end

return A
