-- Task: orders-api - JSON REST service for orders with a status workflow and an append-only
-- journal that is replayed on start-up.
--
-- Third-party variant "web-pegasus": Pegasus 1.1.0 (pure Lua, on LuaSocket) listening on
-- 127.0.0.1. Pegasus runs one blocking accept loop, so requests are served one at a time: ids
-- stay dense and the journal order is the order of the changes without any locking. It reads the
-- request line, headers and Content-Length body, calls the handler, and Response:write sends the
-- head with Content-Length and the body, then closes the connection. Routing uses the raw request
-- target (Pegasus' path() normalises "//") and the query string is decoded here. Pegasus' accept
-- loop never returns, so /shutdown exits after its response has been sent.
--
-- JSON: Lua has no JSON in its standard library, so this is a small strict recursive-descent
-- parser that keeps every number as its text ({num = "2.0"}), so "integer" is checked exactly as
-- the spec words it (no fraction, no exponent; true is not an integer). Responses and journal
-- lines are built as strings in the spec's field order (every string written is a validated SKU
-- or a known status, so nothing needs escaping). Each journal line is written with f:write and
-- f:flush, which hands it to the OS (no fsync).

local Pegasus = require("pegasus")

local port, customers_path, journal_path = arg[1], arg[2], arg[3]
assert(journal_path, "usage: orders-api.lua port customers.json journal.jsonl")

local find, sub, char, format = string.find, string.sub, string.char, string.format
local TRANSITION = { ["new paid"] = true, ["paid shipped"] = true, ["new cancelled"] = true }
local STATUS = { new = true, paid = true, shipped = true, cancelled = true }

-- JSON -----------------------------------------------------------------------------------------
-- Objects -> plain tables, arrays -> tables with metatable ARR, numbers -> { num = text } with
-- metatable NUM, strings -> strings, true/false -> booleans, null -> the NULL sentinel (so a key
-- named "num" in an object can't pass for a number). Raises on anything that is not JSON.
local ARR, NUM = {}, {}
local NULL = setmetatable({}, {})
local ESC = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function decode(text)
  local pos = 1
  local value
  local function ws() pos = select(2, find(text, "^[ \t\r\n]*", pos)) + 1 end
  local function str()
    local parts = {}
    while true do
      local s, e = find(text, '^[^"\\%c]*', pos)
      parts[#parts + 1] = sub(text, s, e)
      pos = e + 1
      local c = sub(text, pos, pos)
      if c == '"' then pos = pos + 1; return table.concat(parts) end
      if c ~= "\\" then error("bad string") end
      local k = sub(text, pos + 1, pos + 1)
      if k == "u" then
        local hex = sub(text, pos + 2, pos + 5)
        assert(find(hex, "^%x%x%x%x$"), "bad \\u escape")
        local cp = tonumber(hex, 16)
        pos = pos + 6
        if cp >= 0xD800 and cp <= 0xDBFF and find(text, "^\\u[dD][c-fC-F]%x%x", pos) then
          cp = 0x10000 + ((cp - 0xD800) << 10) + (tonumber(sub(text, pos + 2, pos + 5), 16) - 0xDC00)
          pos = pos + 6
        end
        parts[#parts + 1] = utf8.char(cp)
      else
        parts[#parts + 1] = assert(ESC[k], "bad escape")
        pos = pos + 2
      end
    end
  end
  function value()
    ws()
    local c = sub(text, pos, pos)
    if c == "{" then
      pos = pos + 1
      local obj = {}
      ws()
      if sub(text, pos, pos) == "}" then pos = pos + 1; return obj end
      while true do
        ws()
        assert(sub(text, pos, pos) == '"', "expected key"); pos = pos + 1
        local key = str()
        ws(); assert(sub(text, pos, pos) == ":", "expected ':'"); pos = pos + 1
        obj[key] = value()                     -- a repeated key: the last value wins
        ws()
        c = sub(text, pos, pos); pos = pos + 1
        if c == "}" then return obj end
        assert(c == ",", "expected ',' or '}'")
      end
    elseif c == "[" then
      pos = pos + 1
      local arr = setmetatable({}, ARR)
      ws()
      if sub(text, pos, pos) == "]" then pos = pos + 1; return arr end
      while true do
        arr[#arr + 1] = value()
        ws()
        c = sub(text, pos, pos); pos = pos + 1
        if c == "]" then return arr end
        assert(c == ",", "expected ',' or ']'")
      end
    elseif c == '"' then
      pos = pos + 1
      return str()
    elseif find(text, "^true", pos) then pos = pos + 4; return true
    elseif find(text, "^false", pos) then pos = pos + 5; return false
    elseif find(text, "^null", pos) then pos = pos + 4; return NULL
    end
    local s, e = find(text, "^-?%d+", pos)
    assert(s and (sub(text, s, s) ~= "0" or e == s) and (sub(text, s, s + 1) ~= "-0" or e == s + 1),
      "unexpected character")
    local _, e2 = find(text, "^%.%d+", e + 1)
    if e2 then e = e2 end
    _, e2 = find(text, "^[eE][-+]?%d+", e + 1)
    if e2 then e = e2 end
    pos = e + 1
    return setmetatable({ num = sub(text, s, e) }, NUM)
  end
  local v = value()
  ws()
  assert(pos > #text, "trailing data")
  return v
end

-- A JSON integer (a number without fraction or exponent): its text, or nil.
local function int_text(v)
  return getmetatable(v) == NUM and find(v.num, "^-?%d+$") and v.num or nil
end
local function is_object(v) return type(v) == "table" and getmetatable(v) == nil end
local function is_array(v) return getmetatable(v) == ARR end

-- State ----------------------------------------------------------------------------------------
-- id -> { id, customer_id, status, lines = { {sku, qty}, ... }, total_qty }
local customer_ids, orders, by_customer = {}, {}, {}
local next_id = 1

local function order_json(o)
  local lines = {}
  for i, l in ipairs(o.lines) do lines[i] = format('{"sku":"%s","qty":%d}', l[1], l[2]) end
  return format('{"id":%d,"customer_id":%d,"status":"%s","lines":[%s],"total_qty":%d}',
    o.id, o.customer_id, o.status, table.concat(lines, ","), o.total_qty)
end

local function apply_create(o)
  orders[o.id] = o
  local list = by_customer[o.customer_id]
  if not list then list = {}; by_customer[o.customer_id] = list end
  list[#list + 1] = o.id
  if o.id + 1 > next_id then next_id = o.id + 1 end
end

do
  local f = assert(io.open(customers_path, "rb"))
  for _, c in ipairs(decode(f:read("a")).customers) do customer_ids[math.tointeger(tonumber(c.id.num))] = true end
  f:close()
end

-- Replay the journal; a last line without "\n" is ignored.
do
  local f = io.open(journal_path, "rb")
  if f then
    local data = f:read("a")
    f:close()
    for line in data:gmatch("([^\n]*)\n") do
      local entry = decode(line)
      if entry.op == "create" then
        local o = entry.order
        local lines = {}
        for i, l in ipairs(o.lines) do lines[i] = { l.sku, math.tointeger(tonumber(l.qty.num)) } end
        apply_create({ id = math.tointeger(tonumber(o.id.num)), customer_id = math.tointeger(tonumber(o.customer_id.num)),
                       status = o.status, lines = lines, total_qty = math.tointeger(tonumber(o.total_qty.num)) })
      else
        orders[math.tointeger(tonumber(entry.id.num))].status = entry.status
      end
    end
  end
end
local journal = assert(io.open(journal_path, "ab"))

local function write_journal(line)
  assert(journal:write(line, "\n"))
  assert(journal:flush())                      -- to the OS now; no fsync
end

-- Returns (status, error code) or the validated request { customer_id, lines }.
local function check_order(body)
  local ok, req = pcall(decode, body)
  if not ok or not is_object(req) then return 400, "bad_request" end
  local cid = int_text(req.customer_id)
  local lines = req.lines
  if not cid or not is_array(lines) then return 400, "bad_request" end
  for _, l in ipairs(lines) do
    if not is_object(l) or type(l.sku) ~= "string" or not int_text(l.qty) then
      return 400, "bad_request"
    end
  end
  if not find(cid, "^[1-9]%d*$") or #cid > 15 or not customer_ids[math.tointeger(tonumber(cid))] then
    return 422, "unknown_customer"
  end
  if #lines < 1 or #lines > 50 then return 422, "invalid_lines" end
  for _, l in ipairs(lines) do
    if not find(l.sku, "^%u%u%u%-%d%d%d%d$") then return 422, "invalid_sku" end
    if not find(int_text(l.qty), "^[1-9]%d?%d?$") then return 422, "invalid_qty" end
  end
  local out = {}
  for i, l in ipairs(lines) do out[i] = { l.sku, math.tointeger(tonumber(l.qty.num)) } end
  return { customer_id = math.tointeger(tonumber(cid)), lines = out }
end

-- HTTP -----------------------------------------------------------------------------------------
-- Reason phrases given explicitly: Pegasus' own table has no 422.
local REASON = { [200] = "OK", [201] = "Created", [303] = "See Other", [400] = "Bad Request",
                 [404] = "Not Found", [409] = "Conflict", [422] = "Unprocessable Entity" }

local function reply(res, status, ctype, body, location)
  res:statusCode(status, REASON[status])
  res:addHeader("Content-Type", ctype)
  if location then res:addHeader("Location", location) end
  res:write(body)
  return true                          -- handled: Pegasus must not add its own 404 page
end
local function json_reply(res, status, body, location) return reply(res, status, "application/json", body, location) end
local function error_reply(res, status, code) return json_reply(res, status, format('{"error":"%s"}', code)) end

local function query_value(query, key)  -- the last value of a query key (decoded), or nil
  local value
  for pair in query:gmatch("[^&]+") do
    local eq = find(pair, "=", 1, true)
    local k, v = eq and sub(pair, 1, eq - 1) or pair, eq and sub(pair, eq + 1) or ""
    local function unescape(s) return (s:gsub("%+", " "):gsub("%%(%x%x)", function(h) return char(tonumber(h, 16)) end)) end
    if unescape(k) == key then value = unescape(v) end
  end
  return value
end

local function path_id(text)
  return text and find(text, "^%d+$") and #text <= 15 and math.tointeger(tonumber(text)) or nil
end

local function read_body(req)
  local parts = {}
  while true do
    local chunk = req:receiveBody()
    if not chunk or chunk == "" then break end
    parts[#parts + 1] = chunk
  end
  return table.concat(parts)
end

local server = Pegasus:new({ host = "127.0.0.1", port = port })
server:start(function(req, res)
  local target = req._firstLine:match("^%S+%s+(%S+)") or ""
  local path, query = target:match("^([^?]*)%??(.*)$")
  local method = req:method()
  local body = read_body(req)          -- read (and for other methods drop) the request body

  if method == "GET" then
    if path == "/shutdown" then
      reply(res, 200, "text/plain", "bye")
      journal:close()
      os.exit(0)
    end
    local oid = path:match("^/orders/([^/]*)$")
    if oid then
      local o = orders[path_id(oid) or -1]
      if o then return json_reply(res, 200, order_json(o)) end
      return error_reply(res, 404, "not_found")
    end
    local cid = path:match("^/customers/([^/]*)/orders$")
    if cid then
      cid = path_id(cid)
      if not cid or not customer_ids[cid] then return error_reply(res, 404, "not_found") end
      local limit = query_value(query, "limit") or "10"
      if not find(limit, "^%d+$") or #limit > 3 or tonumber(limit) < 1 or tonumber(limit) > 100 then
        return error_reply(res, 400, "bad_request")
      end
      local list, items = by_customer[cid] or {}, {}
      for i = #list, math.max(1, #list - tonumber(limit) + 1), -1 do items[#items + 1] = order_json(orders[list[i]]) end
      return json_reply(res, 200, format('{"customer_id":%d,"orders":[%s]}', cid, table.concat(items, ",")))
    end
  elseif method == "POST" and path == "/orders" then
    local req_or_status, code = check_order(body)
    if code then return error_reply(res, req_or_status, code) end
    local total = 0
    for _, l in ipairs(req_or_status.lines) do total = total + l[2] end
    local o = { id = next_id, customer_id = req_or_status.customer_id, status = "new",
                lines = req_or_status.lines, total_qty = total }
    apply_create(o)
    local text = order_json(o)
    write_journal('{"op":"create","order":' .. text .. "}")
    return json_reply(res, 201, text, "/orders/" .. o.id)
  elseif method == "PATCH" then
    local oid = path:match("^/orders/([^/]*)$")
    if oid then
      local id = path_id(oid)
      local o = id and orders[id]
      if not o then return error_reply(res, 404, "not_found") end
      local ok, r = pcall(decode, body)
      local status = ok and is_object(r) and r.status or nil
      if type(status) ~= "string" or not STATUS[status] then return error_reply(res, 400, "bad_request") end
      if not TRANSITION[o.status .. " " .. status] then return error_reply(res, 409, "invalid_transition") end
      o.status = status
      write_journal(format('{"op":"status","id":%d,"status":"%s"}', id, status))
      return json_reply(res, 200, order_json(o))
    end
  end
  return error_reply(res, 404, "not_found")
end)
