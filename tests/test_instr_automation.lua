local M = require "tests.mock_renoise"
local IO = require "bridge.song_io"
local IA = require "bridge.instr_automation"
local S = require "bridge.session"
local Learn = require "bridge.learn"
local F = require "core.valuefmt"

local PATH = "Audio/Effects/Native/*Instr. Automation"
-- 7 parameters, two of them named Cutoff, on devices with 4 slots
local HIVE = { "Output", "Mode", "Cutoff", "Glide", "Resonance", "Cutoff", "Attack" }

local function make(opts)
  opts = opts or {}
  local devs = { M.device("Audio/Effects/Native/Mixer", "Mixer", { M.param("Pan") }) }
  for _, mapping in ipairs(opts.mappings or { { 1, 2, 3, 4 } }) do
    devs[#devs + 1] = M.instr_automation(HIVE, mapping)
  end
  local song = M.song({
    tracks = { { name = "Synth", devices = devs } },
    patterns = { 16, 16 }, sequence = { 1, 2 },
    instruments = opts.instruments or {
      { name = "Drums" },
      { name = "VST3: Hive (Program 0)", plugin = "Hive", params = HIVE },
      { name = "Trinity", plugin = "Trinity", params = { "Low", "High" } },
    },
  })
  return song, devs
end

local function session(song)
  local s = S.new(song, { mode = S.MODE_CURRENT, neighbors = 1 }, {}, function(m) error("unexpected log: " .. m) end)
  s:attach()
  s:rebuild()
  return s
end

local function find(list, name)
  for _, e in ipairs(list) do if e.param_name == name then return e end end
end

T.test("instr automation: Add lane lists every plugin parameter once", function()
  local song, d = make()
  M.automate(song, 1, 1, d[2].parameters[2], { { 1, 0.5 } })
  local list = IO.addable_params(song, 1, 1)
  local names = {}
  for _, e in ipairs(list) do if e.device_index == 2 then names[#names + 1] = e.param_name end end
  table.sort(names)
  T.eq(names, { "Attack", "Cutoff (3)", "Cutoff (6)", "Glide", "Output", "Resonance" })
  T.eq(find(list, "Resonance").plugin_param, 5)
  T.eq(find(list, "Glide").param_index, 4, "already on a slot")
  T.eq(find(list, "Glide").device_name, "Instr. 01 Hive")
end)

T.test("instr automation: adding an unmapped parameter maps a free slot in one step", function()
  local song, d = make()
  M.automate(song, 2, 1, d[2].parameters[4], { { 1, 0.5 } }) -- used in another pattern
  song.commands = { { 1, "13" }, { 1, "04" } }              -- device 1, slot 3
  local s = session(song)
  local reads, writes, undo = M.stats.value_reads, M.stats.value_writes, #song._undo
  local ok, err, message = s:add_entry(find(IO.addable_params(song, 1, 1), "Resonance"))
  T.ok(ok, err)
  T.eq(IA.numbers(d[2]), { 1, 5, 3, 4 }, "slot 2: the last one not in use")
  d[2].raw.settle()
  s:idle()
  T.eq(s:lane(s.active_key).name, "Instr. 01 Hive: Resonance", "Renoise renames the slot a moment later")
  T.eq(message, "Slot 2 of Instr. 01 Hive now drives Resonance (before: Mode).")
  T.ok(song.patterns[1].tracks[1]:find_automation(d[2].parameters[2]))
  for i = undo + 1, #song._undo do T.eq(song._undo[i].desc, "Multi Automation: Add lane") end
  T.eq(M.stats.value_reads, reads, "no parameter value read")
  T.eq(M.stats.value_writes, writes, "no parameter value written")
end)

T.test("instr automation: slots in use are never mapped to something else", function()
  local song, d = make()
  M.automate(song, 1, 1, d[2].parameters[1], { { 1, 0.5 } })
  d[2].parameters[2].is_midi_mapped = true
  d[2].parameters[3].show_in_mixer = true
  song.patterns[2].tracks[1]:create_automation(d[2].parameters[4]) -- empty
  local s = session(song)
  local ok, err = s:add_entry(find(IO.addable_params(song, 1, 1), "Attack"))
  T.ok(not ok and string.find(err, "in use", 1, true))
  T.eq(IA.numbers(d[2]), { 1, 2, 3, 4 })
end)

T.test("instr automation: a refused mapping is reported and changes nothing", function()
  local song, d = make()
  local s = session(song)
  d[2].raw.refuse = true
  local ok = s:add_entry(find(IO.addable_params(song, 1, 1), "Attack"))
  T.ok(not ok)
  T.eq(IA.numbers(d[2]), { 1, 2, 3, 4 })
  T.eq(#song.patterns[1].tracks[1].automation, 0)
end)

T.test("instr automation: names with one, several or no matching instrument", function()
  local hive = { name = "VST3: Hive (Program 0)", plugin = "Hive", params = HIVE }
  local function first(instruments, display)
    local song, d = make({ instruments = instruments })
    if display then d[2].display_name = display end
    M.automate(song, 1, 1, d[2].parameters[3], { { 1, 0.5 } })
    local lane = session(song).doc.lanes[1]
    T.eq(lane.info.percent, true)
    return lane.name
  end
  T.eq(first({ hive }), "Instr. 00 Hive: Cutoff (3)")
  T.eq(first({ hive, hive }), "Instr. 00/01 Hive: Cutoff (3)", "same plugin and values: both numbers")
  T.eq(first({ { name = "Drums" } }), "*Instr. Automation: Cutoff")
  T.eq(first({ hive }, "My synth"), "My synth: Cutoff (3)")
  T.eq(F.value({ name = "Mix", device_path = PATH, value_min = 0, value_max = 1, percent = true }, 0.5), "50.0 %")
end)

T.test("instr automation: values tell two instruments with the same plugin apart", function()
  local hive = { name = "Hive", plugin = "Hive", params = HIVE }
  local song, d = make({ instruments = { hive, hive, hive } })
  for i, v in ipairs({ 0.1, 0.9, 0.3 }) do
    for _, p in ipairs(song.instruments[i].plugin_properties.plugin_device.parameters) do p.value = v end
  end
  for i = 1, 3 do d[2].parameters[i].value = 0.9 end
  T.eq(IA.describe(song, d[2]).label, "Instr. 01 Hive", "one slot differs, still the best match")
  for i = 1, 4 do d[2].parameters[i].value = 0.6 end
  T.eq(IA.describe(song, d[2]).label, "Instr. 00/01/02 Hive", "no match: every candidate")
end)

T.test("learn: the moved control is found, what moves alone is ignored", function()
  local clock = 0
  local function start(song) clock = 0; return Learn.new(song, 1, function() return clock end) end
  local song, d = make()
  local plugin = song.instruments[2].plugin_properties.plugin_device.parameters
  local w = start(song)
  plugin[5].value = 0.52 -- moves by itself from the start
  T.eq(w:poll(1), "wait")
  clock = 1
  plugin[5].value = 0.9
  T.eq(w:poll(1), "wait")
  plugin[6].value = 0.6
  local state, e = w:poll(1)
  T.eq(state, "found")
  T.eq(e.plugin_param, 6, "the second Cutoff")
  local s = session(song)
  T.ok(s:add_entry(e))
  d[2].raw.settle()
  s:idle()
  T.eq(s:lane(s.active_key).name, "Instr. 01 Hive: Cutoff (6)")
  -- a parameter already on a slot, and a control of a track device
  w = start(song); w:poll(1); clock = 1
  plugin[1].value = 0.7
  state, e = w:poll(1)
  T.eq(e.key, IO.lane_key(PATH, 1, 1))
  w = start(song); w:poll(1); clock = 1
  d[1].parameters[1].value = 0.8
  state, e = w:poll(1)
  T.eq({ e.device_index, e.param_index }, { 1, 1 })
  -- a plugin that no device of the track is linked to: said once
  w = start(song); w:poll(1); clock = 1
  T.eq(w.has_instr_automation, true)
  song.instruments[3].plugin_properties.plugin_device.parameters[1].value = 0.9
  local _, other = w:poll(1)
  T.eq(other, 3)
  state, other = w:poll(1)
  T.eq({ state, other }, { "wait" })
  -- ends
  T.eq(start(song):poll(2), "gone")
  w = start(song); clock = Learn.TIMEOUT + 1
  T.eq(w:poll(1), "timeout")
end)

T.test("instr automation: without an instrument the slots stay available", function()
  local song = make({ instruments = {}, mappings = { { 1, 3, 3, 99 } } })
  local list, unmapped = IO.addable_params(song, 1, 1)
  T.eq(unmapped, 1, "blank slot left out")
  T.ok(find(list, "Output") and find(list, "Cutoff (slot 2)") and find(list, "Cutoff (slot 3)"))
end)

T.test("instr automation: names follow the mapping and the instrument", function()
  local song, d = make()
  M.automate(song, 1, 1, d[2].parameters[2], { { 1, 0.5 } })
  local s = session(song)
  local key = s.doc.lanes[1].key
  T.ok(IA.map_slot(d[2], 2, 7))
  d[2].raw.settle()
  s:idle()
  T.eq(s.doc.lanes[1].name, "Instr. 01 Hive: Attack")
  T.eq(s.doc.lanes[1].key, key, "same lane, same color")
  song.instruments[2].name = "Bass"
  song.instruments[2].name_observable:fire()
  s:idle()
  T.eq(s.doc.lanes[1].name, "Instr. 01 Bass: Attack")
end)

T.test("instr automation: the selection finds the device, twins keep the active one", function()
  local song, d = make({ mappings = { { 1, 2, 3, 4 }, { 1, 2, 6, 3 }, { 1, 2, 3, 4 } } })
  for i = 2, 4 do M.automate(song, 1, 1, d[i].parameters[3], { { 1, 0.5 } }) end
  M.automate(song, 1, 1, d[3].parameters[4], { { 1, 0.5 } })
  local s = session(song)
  song:select_param(d[3].parameters[3])
  s:idle()
  T.eq(s.active_key, IO.lane_key(PATH, 2, 3), "other mapping, other device")
  for _, key in ipairs({ IO.lane_key(PATH, 2, 4), IO.lane_key(PATH, 3, 3) }) do
    s:set_active(key)
    s.dirty.structure = true
    s:idle()
    T.eq(s.active_key, key, "kept after a rebuild")
  end
  T.ok(rawequal(song.selected_automation_parameter, d[4].parameters[3]), "selected in Renoise")
end)
