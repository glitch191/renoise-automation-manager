-- Lane search: case-insensitive match of every word of a query against a
-- lane or parameter name, like the parameter search of the native
-- Automation editor. Pure, tested outside Renoise.

local M = {}

-- Words of a query (lower case), or an empty list for a blank query.
function M.words(query)
  local out = {}
  for w in string.gmatch(string.lower(query or ""), "%S+") do out[#out + 1] = w end
  return out
end

-- True when every word of the query occurs in the name (a blank query
-- matches everything).
function M.matches(name, query)
  local n = string.lower(name or "")
  for _, w in ipairs(M.words(query)) do
    if not string.find(n, w, 1, true) then return false end
  end
  return true
end

-- Items of a list whose name (given by name_of) matches the query.
function M.filter(list, query, name_of)
  if #M.words(query) == 0 then return list end
  local out = {}
  for _, item in ipairs(list) do
    if M.matches(name_of(item), query) then out[#out + 1] = item end
  end
  return out
end

return M
