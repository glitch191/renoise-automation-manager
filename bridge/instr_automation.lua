-- Naming of the native "*Instr. Automation" device, whose parameters are 35
-- slots mapped to the parameters of an instrument plugin.
--
-- Compared to other devices, its parameter names follow the mapping: they
-- change when a slot is mapped to something else, are blank when nothing is
-- mapped, and two slots can have the same name. The API has no property for
-- the linked instrument; it is read from the device preset data. Everything
-- falls back to the plain device name when that is not possible.

local A = {}

A.DEVICE_NAME = "Instr. Automation"

function A.is(dev)
  return string.find(dev.device_path, "/Native/", 1, true) ~= nil
    and string.find(dev.device_path, A.DEVICE_NAME, 1, true) ~= nil
end

-- 1-based index of the linked instrument, or nil.
function A.instrument_index(dev)
  local ok, xml = pcall(function() return dev.active_preset_data end)
  if not ok or type(xml) ~= "string" then return nil end
  local n = tonumber(string.match(xml, "<LinkedInstrument>%s*(%-?%d+)%s*</LinkedInstrument>"))
  if not n or n < 0 then return nil end
  return n + 1
end

-- Device name for lanes and menus: "Instr. 0A Name of the instrument"
-- (number as in the Instrument Selector), or the name given by the user.
function A.device_label(song, dev)
  local shown = dev.display_name
  if not A.is(dev) or string.gsub(shown, "^%*", "") ~= A.DEVICE_NAME then return shown end
  local index = A.instrument_index(dev)
  local instrument = index and song.instruments[index]
  if not instrument then return shown end
  local label = string.format("Instr. %02X", index - 1)
  if instrument.name ~= "" then label = label .. " " .. instrument.name end
  return label
end

function A.is_blank(name)
  return string.find(name or "", "%S") == nil
end

-- Parameter name: "Slot 4" for a blank one, "Cutoff (slot 4)" when another
-- slot of the device has the same name.
function A.param_label(dev, param, param_index)
  local name = param.name
  if not A.is(dev) then return name end
  if A.is_blank(name) then return "Slot " .. param_index end
  local params, same = dev.parameters, 0
  for i = 1, #params do
    if params[i].name == name then same = same + 1 end
  end
  if same > 1 then return string.format("%s (slot %d)", name, param_index) end
  return name
end

return A
