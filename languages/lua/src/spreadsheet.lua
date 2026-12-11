-- Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
--
-- Formulas are tokenised with anchored string.find patterns and parsed by recursive descent
-- into small tables; refs and ranges are resolved to cell indexes while parsing (a range
-- becomes the list of its defined cells in row-major order). Cells are evaluated in dependency
-- order with Kahn's algorithm (an explicit queue, no recursion over cells), so the 10,000-long
-- chain in the input cannot overflow the C stack; cells left when the queue runs dry are on, or
-- downstream of, a cycle and become #CYCLE.
--
-- Values are floats: every literal is converted with tonumber(...) + 0.0, because Lua 5.3+
-- would otherwise keep "12" as an integer and integer arithmetic wraps around on overflow.
-- Errors are the strings "#DIV/0", "#NUM", "#CYCLE". `^` is C pow. string.format("%.10g") is
-- C's; on Windows the C runtime writes three exponent digits (e+011), so a leading exponent
-- zero is removed to match the spec's two-digit form.

local find, sub, byte, format = string.find, string.sub, string.byte, string.format
local floor, huge = math.floor, math.huge
local DIV0, NUM, CYCLE = "#DIV/0", "#NUM", "#CYCLE"

local function col_index(letters)
  local n = 0
  for i = 1, #letters do n = n * 26 + byte(letters, i) - 64 end
  return n
end

local function col_name(n)
  local s = ""
  while n > 0 do
    local r = (n - 1) % 26
    s = string.char(65 + r) .. s
    n = (n - 1 - r) // 26
  end
  return s
end

local function key(c, r) return c * 4294967296 + r end

-- Read the cells.
local refs, cols, rows, raw, index = {}, {}, {}, {}, {}
local n = 0
do
  local f = assert(io.open(assert(arg[1], "usage: spreadsheet.lua sheet.txt"), "rb"))
  for line in f:lines() do
    local eq = find(line, "=", 1, true)
    local ref = sub(line, 1, eq - 1)
    local letters, digits = ref:match("^(%u+)(%d+)$")
    assert(letters, "bad cell ref: " .. ref)
    n = n + 1
    local c, r = col_index(letters), tonumber(digits)
    index[key(c, r)] = n
    refs[n], cols[n], rows[n], raw[n] = ref, c, r, sub(line, eq + 1)
  end
  f:close()
end

-- ---- Tokeniser and parser. Tokens: {"n", value} {"ref", col, row} {"fn", name} {"op", text}.
-- Nodes: {"n", value} {"ref", index or false} {"neg", x} {op, a, b} {"fn", name, args}
-- and, as a function argument only, {"range", indexes}.
local toks, ti

local function tokenize(text)
  toks, ti = {}, 1
  local pos, len = 1, #text
  while true do
    pos = select(2, find(text, "^ *", pos)) + 1
    if pos > len then break end
    local s, e, a, b = find(text, "^(%d+%.%d+)", pos)
    if not s then s, e, a = find(text, "^(%d+)", pos) end
    if s then
      toks[#toks + 1] = { "n", tonumber(a) + 0.0 }
    else
      s, e, a, b = find(text, "^(%u+)(%d+)", pos)
      if s then
        toks[#toks + 1] = { "ref", col_index(a), tonumber(b) }
      else
        s, e, a = find(text, "^(%u+)", pos)
        if s and find(text, "^ *%(", e + 1) then
          toks[#toks + 1] = { "fn", a }
        else
          s, e, a = find(text, "^([<>]=)", pos)
          if not s then s, e, a = find(text, "^(<>)", pos) end
          if not s then s, e, a = find(text, "^([%-%+%*/%^%(%),:<>=])", pos) end
          if not s then error("bad formula: " .. text) end
          toks[#toks + 1] = { "op", a }
        end
      end
    end
    pos = e + 1
  end
end

local function take_op(a, b, c, d, e, f)
  local t = toks[ti]
  if t and t[1] == "op" then
    local v = t[2]
    if v == a or v == b or v == c or v == d or v == e or v == f then
      ti = ti + 1
      return v
    end
  end
  return nil
end

local function expect_op(op)
  if not take_op(op) then error("expected '" .. op .. "'") end
end

local parse_compare

local function parse_argument()
  local t, colon, e = toks[ti], toks[ti + 1], toks[ti + 2]
  if t and t[1] == "ref" and colon and colon[1] == "op" and colon[2] == ":" and e and e[1] == "ref" then
    ti = ti + 3
    local c1, c2 = math.min(t[2], e[2]), math.max(t[2], e[2])
    local r1, r2 = math.min(t[3], e[3]), math.max(t[3], e[3])
    local cells = {}
    for r = r1, r2 do                         -- row-major: top to bottom, left to right
      for c = c1, c2 do
        local j = index[key(c, r)]
        if j then cells[#cells + 1] = j end
      end
    end
    return { "range", cells }
  end
  return parse_compare()
end

local parse_unary

local function parse_primary()
  local t = toks[ti]
  if not t then error("unexpected end of formula") end
  ti = ti + 1
  local kind = t[1]
  if kind == "n" then return t end
  if kind == "ref" then return { "ref", index[key(t[2], t[3])] or false } end
  if kind == "fn" then
    expect_op("(")
    local args = { parse_argument() }
    while take_op(",") do args[#args + 1] = parse_argument() end
    expect_op(")")
    return { "fn", t[2], args }
  end
  if t[2] == "(" then
    local node = parse_compare()
    expect_op(")")
    return node
  end
  error("unexpected token " .. t[2])
end

parse_unary = function()
  if take_op("-") then return { "neg", parse_unary() } end
  local base = parse_primary()
  if take_op("^") then return { "^", base, parse_unary() } end   -- right-associative
  return base
end

local function parse_term()
  local a = parse_unary()
  while true do
    local op = take_op("*", "/")
    if not op then return a end
    a = { op, a, parse_unary() }
  end
end

local function parse_additive()
  local a = parse_term()
  while true do
    local op = take_op("+", "-")
    if not op then return a end
    a = { op, a, parse_term() }
  end
end

parse_compare = function()
  local a = parse_additive()
  local op = take_op("<", ">", "<=", ">=", "=", "<>")
  if op then return { op, a, parse_additive() } end
  return a
end

-- Collects the defined cells a node mentions (any IF branch included) as keys of `into`.
local function collect(node, into)
  local kind = node[1]
  if kind == "ref" then
    if node[2] then into[node[2]] = true end
  elseif kind == "range" then
    for _, j in ipairs(node[2]) do into[j] = true end
  elseif kind == "fn" then
    for _, a in ipairs(node[3]) do collect(a, into) end
  elseif kind == "neg" then
    collect(node[2], into)
  elseif kind ~= "n" then
    collect(node[2], into)
    collect(node[3], into)
  end
end

local values, ast, deps = {}, {}, {}
local formulas = 0
for i = 1, n do
  local content = raw[i]
  if byte(content, 1) == 61 then              -- "="
    formulas = formulas + 1
    tokenize(sub(content, 2))
    local node = parse_compare()
    if ti ~= #toks + 1 then error("trailing tokens in " .. refs[i]) end
    ast[i] = node
    local d = {}
    collect(node, d)
    deps[i] = d
  else
    values[i] = tonumber(content) + 0.0
  end
end

-- ---- Evaluation.
local function finite(x) return x == x and x ~= huge and x ~= -huge end

local ev, call

ev = function(node)
  local kind = node[1]
  if kind == "n" then return node[2] end
  if kind == "ref" then
    if node[2] then return values[node[2]] end
    return 0.0
  end
  if kind == "neg" then
    local x = ev(node[2])
    if type(x) == "string" then return x end
    return -x
  end
  if kind == "fn" then return call(node[2], node[3]) end
  local a = ev(node[2])
  if type(a) == "string" then return a end
  local b = ev(node[3])
  if type(b) == "string" then return b end
  local r
  if kind == "+" then r = a + b
  elseif kind == "-" then r = a - b
  elseif kind == "*" then r = a * b
  elseif kind == "/" then
    if b == 0 then return DIV0 end
    r = a / b
  elseif kind == "^" then r = a ^ b
  elseif kind == "<" then return a < b and 1.0 or 0.0
  elseif kind == ">" then return a > b and 1.0 or 0.0
  elseif kind == "<=" then return a <= b and 1.0 or 0.0
  elseif kind == ">=" then return a >= b and 1.0 or 0.0
  elseif kind == "=" then return a == b and 1.0 or 0.0
  else return a ~= b and 1.0 or 0.0         -- "<>"
  end
  if finite(r) then return r end
  return NUM
end

-- Numbers from SUM/AVG/MIN/MAX arguments, or the first error.
local function arg_values(args)
  local out = {}
  for _, a in ipairs(args) do
    if a[1] == "range" then
      for _, j in ipairs(a[2]) do
        local v = values[j]
        if type(v) == "string" then return v end
        out[#out + 1] = v
      end
    else
      local v = ev(a)
      if type(v) == "string" then return v end
      out[#out + 1] = v
    end
  end
  return out
end

call = function(name, args)
  if name == "IF" then
    local c = ev(args[1])
    if type(c) == "string" then return c end
    if c ~= 0 then return ev(args[2]) end
    return ev(args[3])
  end
  if name == "ABS" then
    local x = ev(args[1])
    if type(x) == "string" then return x end
    return math.abs(x)
  end
  if name == "ROUND" then
    local x = ev(args[1])
    if type(x) == "string" then return x end
    local d = ev(args[2])
    if type(d) == "string" then return d end
    local k = d >= 0 and floor(d) or math.ceil(d)      -- truncated toward zero
    if math.abs(k) > 15 then return NUM end
    local m = 1.0
    for _ = 1, math.abs(k) do m = m * 10.0 end         -- exact: 10^15 < 2^53
    local t = k >= 0 and math.abs(x) * m + 0.5 or math.abs(x) / m + 0.5
    if not finite(t) then return NUM end
    local r = k >= 0 and floor(t) / m or floor(t) * m
    if x < 0 then return -r end
    return r + 0.0
  end
  local vs = arg_values(args)
  if type(vs) == "string" then return vs end
  if name == "SUM" or name == "AVG" then
    local s = 0.0
    for i = 1, #vs do s = s + vs[i] end
    if name == "AVG" then
      if #vs == 0 then return DIV0 end
      s = s / #vs
    end
    if finite(s) then return s end
    return NUM
  end
  if #vs == 0 then return 0.0 end
  local best = vs[1]
  if name == "MIN" then
    for i = 2, #vs do if vs[i] < best then best = vs[i] end end
  else
    for i = 2, #vs do if vs[i] > best then best = vs[i] end end
  end
  return best
end

-- Kahn's algorithm over the formula cells.
local waiting, users = {}, {}
for i = 1, n do
  waiting[i] = 0
  if ast[i] then
    for j in pairs(deps[i]) do
      if ast[j] then                          -- constants are ready from the start
        waiting[i] = waiting[i] + 1
        local u = users[j]
        if not u then u = {}; users[j] = u end
        u[#u + 1] = i
      end
    end
  end
end
local queue, head = {}, 1
for i = 1, n do
  if ast[i] and waiting[i] == 0 then queue[#queue + 1] = i end
end
while head <= #queue do
  local i = queue[head]
  head = head + 1
  values[i] = ev(ast[i])
  local u = users[i]
  if u then
    for _, j in ipairs(u) do
      waiting[j] = waiting[j] - 1
      if waiting[j] == 0 then queue[#queue + 1] = j end
    end
  end
end
local cycles, errors = 0, 0
for i = 1, n do
  if values[i] == nil then
    values[i] = CYCLE
    cycles = cycles + 1
  end
  if type(values[i]) == "string" then errors = errors + 1 end
end

local function fmt(v)
  if type(v) == "string" then return v end
  if v == 0 then return "0" end              -- also for -0
  return (format("%.10g", v):gsub("e([%+%-])0(%d%d)$", "e%1%2"))
end

local out = { "cells=" .. n, "formulas=" .. formulas, "errors=" .. errors, "cycles=" .. cycles }
for i = 1, n, 97 do
  out[#out + 1] = "cell " .. refs[i] .. " " .. fmt(values[i])
end
local by_col, col_list = {}, {}
for i = 1, n do
  local c = cols[i]
  local list = by_col[c]
  if not list then
    list = {}
    by_col[c] = list
    col_list[#col_list + 1] = c
  end
  list[#list + 1] = i
end
table.sort(col_list)
for _, c in ipairs(col_list) do
  local list = by_col[c]
  table.sort(list, function(a, b) return rows[a] < rows[b] end)
  local s, errs = 0.0, 0
  for _, i in ipairs(list) do
    local v = values[i]
    if type(v) == "string" then errs = errs + 1 else s = s + v end
  end
  out[#out + 1] = "col " .. col_name(c) .. " " .. fmt(s) .. " " .. errs
end
io.write(table.concat(out, "\n"), "\n")
