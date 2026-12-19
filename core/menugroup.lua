-- Groups a long list of names into sub menus by their leading words, for
-- the Add lane menu of plugins with hundreds of parameters:
--   "Compressor High Env Active", "Compressor Low Mix", "Crush Bits Hold"
-- become the sub menus "Compressor" (itself split into "Compressor High",
-- "Compressor Low" ... when still long) and "Crush Bits".
-- Pure, tested outside Renoise.

local M = {}

M.MAX_ITEMS = 24 -- a list longer than this is split into sub menus

local function words_of(name)
  local out = {}
  for w in string.gmatch(name or "", "%S+") do out[#out + 1] = w end
  return out
end

-- items: list of { name = string, ... }. Returns a list of
-- { path = { group names... }, item = item } in the original order, where
-- path is empty for items shown directly. depth (internal) is the number of
-- leading words already used by the enclosing groups.
local function group(items, depth, prefix, out, max)
  if #items <= max then
    for _, it in ipairs(items) do out[#out + 1] = { path = prefix, item = it.item } end
    return
  end
  -- bucket by the next word, keeping the order of first appearance
  local order, buckets = {}, {}
  for _, it in ipairs(items) do
    local w = it.words[depth + 1]
    local key = w and string.lower(w) or ""
    if not buckets[key] then
      buckets[key] = { word = w, list = {} }
      order[#order + 1] = key
    end
    table.insert(buckets[key].list, it)
  end
  if #order == 1 then
    if order[1] == "" then
      -- no words left to split on: show the list as it is
      for _, it in ipairs(items) do out[#out + 1] = { path = prefix, item = it.item } end
    else
      -- every item starts with the same word: look at the next one
      group(items, depth + 1, prefix, out, max)
    end
    return
  end
  for _, key in ipairs(order) do
    local b = buckets[key]
    if key == "" or #b.list == 1 then
      for _, it in ipairs(b.list) do out[#out + 1] = { path = prefix, item = it.item } end
    else
      -- extend the group name while every item shares the next word too
      local d = depth + 1
      local label = { b.word }
      while true do
        local w = b.list[1].words[d + 1]
        if not w then break end
        local all = true
        for _, it in ipairs(b.list) do
          local x = it.words[d + 1]
          if not x or string.lower(x) ~= string.lower(w) or not it.words[d + 2] then all = false break end
        end
        if not all then break end
        label[#label + 1] = w
        d = d + 1
      end
      local name = table.concat(label, " ")
      if #prefix > 0 then name = prefix[#prefix] .. " " .. name end
      local path = {}
      for i = 1, #prefix do path[i] = prefix[i] end
      path[#path + 1] = name
      group(b.list, d, path, out, max)
    end
  end
end

function M.group(items, max)
  max = max or M.MAX_ITEMS
  local prepared = {}
  for i, it in ipairs(items) do
    prepared[i] = { item = it, words = words_of(it.name) }
  end
  local out = {}
  group(prepared, 0, {}, out, max)
  return out
end

return M
