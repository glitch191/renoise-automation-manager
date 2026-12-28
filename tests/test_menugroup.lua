local M = require "core.menugroup"

local function items(names)
  local out = {}
  for i, n in ipairs(names) do out[i] = { name = n } end
  return out
end

local function paths(result)
  local out = {}
  for i, r in ipairs(result) do out[i] = table.concat(r.path, "/") .. "|" .. r.item.name end
  return out
end

T.test("short lists stay flat", function()
  local r = M.group(items({ "Bypass", "Mix", "Gain" }))
  T.eq(paths(r), { "|Bypass", "|Mix", "|Gain" })
end)

T.test("long lists are grouped by leading words, nested when still long", function()
  local names = { "Bypass" }
  for _, band in ipairs({ "High", "Low", "Mid" }) do
    for _, p in ipairs({ "Env Active", "Env Amount", "Env Attack", "Env Depth", "Env Hold", "Mix", "Split", "Env Release", "Env Threshold" }) do
      names[#names + 1] = "Compressor " .. band .. " " .. p
    end
  end
  names[#names + 1] = "Compressor On"
  for _, p in ipairs({ "High Env Active", "High Env Amount", "High Env Attack", "High Env Hold" }) do
    names[#names + 1] = "Crush Bits " .. p
  end
  names[#names + 1] = "Output"
  local r = M.group(items(names), 24)
  local p = paths(r)
  T.eq(p[1], "|Bypass")
  T.eq(p[2], "Compressor/Compressor High|Compressor High Env Active", "nested: 28 Compressor items")
  T.eq(p[11], "Compressor/Compressor Low|Compressor Low Env Active")
  local on
  for _, x in ipairs(p) do if x:find("Compressor On", 1, true) then on = x end end
  T.eq(on, "Compressor|Compressor On", "single item stays in the parent group")
  local crush
  for _, x in ipairs(p) do if x:find("Crush Bits High Env Active", 1, true) then crush = x end end
  T.eq(crush, "Crush Bits High Env|Crush Bits High Env Active", "the group name takes every shared word")
  T.eq(p[#p], "|Output")
  T.eq(#r, #names, "every item kept once")
end)

T.test("names with a common first word do not make a useless group", function()
  local names = {}
  for i = 1, 30 do names[i] = string.format("Param %02d", i) end
  local r = M.group(items(names), 24)
  T.eq(#r, 30)
  T.eq(#r[1].path, 0, "no single wrapping group")
end)

T.test("by position: ranges in plugin order, neighbors give the context", function()
  local list = {}
  for i = 1, 30 do list[i] = { position = 31 - i, plain_name = "P" .. (31 - i) } end
  local r = M.by_position(list, 24)
  T.eq(#r, 30)
  T.eq(r[1].path, { "01 to 24 (P1 to P24)" })
  T.eq(r[1].name, "01 P1")
  T.eq(r[30].path, { "25 to 30 (P25 to P30)" })
  T.eq(r[30].item.position, 30)
end)
