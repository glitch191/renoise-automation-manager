local M = require "tests.mock_renoise"
local IO = require "bridge.song_io"
local S = require "bridge.session"
local F = require "core.valuefmt"

local PATH = "Audio/Effects/Native/*Instr. Automation"

local function preset(index)
  return "<DeviceSlot><LinkedInstrument>" .. index .. "</LinkedInstrument></DeviceSlot>"
end

-- Two Instr. Automation devices on one track, linked to two instruments
-- holding the same plugin. Slot 3 repeats slot 1, slot 4 is not mapped.
local function make()
  local devs = {}
  for i = 1, 2 do
    devs[i] = M.device(PATH, "*Instr. Automation",
      { M.param("Cutoff"), M.param("Drive"), M.param("Cutoff"), M.param("") })
    devs[i].active_preset_data = preset(i - 1)
  end
  local song = M.song({
    tracks = { { name = "Synth", devices = devs } },
    patterns = { 16 }, sequence = { 1 },
    instruments = { "Bass", "Lead", "Pad" },
  })
  return song, devs
end

local function session(song)
  local s = S.new(song, { mode = S.MODE_CURRENT, neighbors = 1 }, {}, function(m) error("unexpected log: " .. m) end)
  s:attach()
  s:rebuild()
  return s
end

T.test("instr automation: lanes show the instrument, the slot and percentages", function()
  local song, d = make()
  for _, i in ipairs({ 1, 2, 4 }) do M.automate(song, 1, 1, d[1].parameters[i], { { 1, 0.5 } }) end
  M.automate(song, 1, 1, d[2].parameters[2], { { 1, 0.5 } })
  local lanes = session(song).doc.lanes
  T.eq(lanes[1].name, "Instr. 00 Bass: Cutoff (slot 1)")
  T.eq(lanes[2].name, "Instr. 00 Bass: Drive")
  T.eq(lanes[3].name, "Instr. 00 Bass: Slot 4")
  T.eq(lanes[4].name, "Instr. 01 Lead: Drive")
  T.eq(F.value({ name = "Mix", device_path = PATH, value_min = 0, value_max = 1, percent = true }, 0.5), "50.0 %")
  T.eq(lanes[1].info.percent, true)
end)

T.test("instr automation: a renamed or unlinked device keeps its own name", function()
  local song, d = make()
  M.automate(song, 1, 1, d[1].parameters[2], { { 1, 0.5 } })
  M.automate(song, 1, 1, d[2].parameters[2], { { 1, 0.5 } })
  d[1].display_name = "My synth"
  d[2].active_preset_data = preset(-1)
  local lanes = session(song).doc.lanes
  T.eq(lanes[1].name, "My synth: Drive")
  T.eq(lanes[2].name, "*Instr. Automation: Drive")
end)

T.test("instr automation: Add lane leaves out slots without a parameter", function()
  local song = make()
  local list, unmapped = IO.addable_params(song, 1, 1)
  T.eq(#list, 6)
  T.eq(unmapped, 2)
  T.eq(list[3].param_name, "Cutoff (slot 3)")
  T.eq(list[4].device_name, "Instr. 01 Lead")
end)

T.test("instr automation: names follow the mapping and the instrument", function()
  local song, d = make()
  local p = d[1].parameters[2]
  M.automate(song, 1, 1, p, { { 1, 0.5 } })
  local s = session(song)
  local key = s.doc.lanes[1].key
  p.name = "Resonance"
  p.name_observable:fire()
  s:idle()
  T.eq(s.doc.lanes[1].name, "Instr. 00 Bass: Resonance")
  T.eq(s.doc.lanes[1].key, key, "same lane, same color")
  song.instruments[1].name = "Sub"
  song.instruments[1].name_observable:fire()
  s:idle()
  T.eq(s.doc.lanes[1].name, "Instr. 00 Sub: Resonance")
end)

T.test("instr automation: the selection finds the right device and slot", function()
  local song, d = make()
  for i = 1, 2 do
    M.automate(song, 1, 1, d[i].parameters[1], { { 1, 0.5 } })
    M.automate(song, 1, 1, d[i].parameters[3], { { 1, 0.5 } })
  end
  local s = session(song)
  song:select_param(d[2].parameters[1])
  s:idle()
  T.eq(s.active_key, IO.lane_key(PATH, 2, 1), "same names on another instrument")
  local twin = IO.lane_key(PATH, 2, 3)
  s:set_active(twin)
  T.ok(rawequal(song.selected_automation_parameter, d[2].parameters[3]), "selected in Renoise")
  s.dirty.structure = true
  s:idle()
  T.eq(s.active_key, twin, "kept after a rebuild")
end)
