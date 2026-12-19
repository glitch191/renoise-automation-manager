local M = require "core.search"

T.test("search matches every word, ignoring case", function()
  T.ok(M.matches("EQ 5: Gain 4 (8.00 kHz)", "gain"))
  T.ok(M.matches("EQ 5: Gain 4 (8.00 kHz)", "eq khz"))
  T.ok(not M.matches("EQ 5: Gain 4 (8.00 kHz)", "eq cutoff"))
  T.ok(M.matches("Filter: Cutoff", ""), "blank query matches")
  T.ok(M.matches("Filter: Cutoff", "   "))
  T.ok(M.matches("Comb Filter: Note", "comb filter: no"), "punctuation is literal")
end)

T.test("search filters a list and keeps the order", function()
  local list = { { n = "Filter: Cutoff" }, { n = "Delay: Feedback" }, { n = "Filter: Resonance" } }
  local out = M.filter(list, "filter", function(x) return x.n end)
  T.eq(#out, 2)
  T.eq(out[1].n, "Filter: Cutoff")
  T.eq(out[2].n, "Filter: Resonance")
  T.eq(M.filter(list, "", function(x) return x.n end), list)
end)
