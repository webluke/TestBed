-- Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
-- urlencoded posts, 303 after a save, 422 with errors).
--
-- Third-party variant "web-pegasus": Pegasus 1.1.0 (pure Lua, on LuaSocket) listening on
-- 127.0.0.1. Pegasus runs one blocking accept loop (one request at a time, so the in-memory state
-- needs no locks): it reads the request line, headers and Content-Length body, calls the handler,
-- and Response:write sends the head with Content-Length and the body, then closes the connection.
-- Routing uses the raw request target: Pegasus' path() normalises it (it collapses "//") and its
-- query parser does not percent-decode, so the target, query and form body are split and decoded
-- here as browsers encode them ('&', first '=', '+' -> space, %XX -> byte; Lua strings are UTF-8
-- bytes, so nothing else is needed). /shutdown exits after its response has been sent.
--
-- JSON: Lua has no JSON in its standard library, so the customers file is read with a small
-- recursive-descent parser (string.find patterns, \uXXXX via utf8.char). Names are validated in
-- code points with utf8.len. Templates are string building with an HTML escaper for & < > " '.

local Pegasus = require("pegasus")

local port, customers_path = arg[1], arg[2]
assert(customers_path, "usage: biz-web.lua port customers.json")
local PAGE_SIZE = 50

-- JSON -----------------------------------------------------------------------------------------
local find, sub, byte, char = string.find, string.sub, string.byte, string.char
local ESC = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function decode(text)
  local pos = 1
  local value
  local function ws() pos = select(2, find(text, "^[ \t\r\n]*", pos)) + 1 end
  local function str()                          -- pos is after the opening quote
    local parts = {}
    while true do
      local s, e = find(text, '^[^"\\%c]*', pos)
      parts[#parts + 1] = sub(text, s, e)
      pos = e + 1
      local c = sub(text, pos, pos)
      if c == '"' then pos = pos + 1; return table.concat(parts) end
      if c ~= "\\" then error("bad string at " .. pos) end
      local k = sub(text, pos + 1, pos + 1)
      if k == "u" then
        local cp = tonumber(sub(text, pos + 2, pos + 5), 16)
        pos = pos + 6
        if cp >= 0xD800 and cp <= 0xDBFF and sub(text, pos, pos + 1) == "\\u" then
          local lo = tonumber(sub(text, pos + 2, pos + 5), 16)
          if lo and lo >= 0xDC00 and lo <= 0xDFFF then
            cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
            pos = pos + 6
          end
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
        obj[key] = value()
        ws()
        c = sub(text, pos, pos); pos = pos + 1
        if c == "}" then return obj end
        assert(c == ",", "expected ',' or '}'")
      end
    elseif c == "[" then
      pos = pos + 1
      local arr = {}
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
    elseif find(text, "^null", pos) then pos = pos + 4; return nil
    end
    local s, e = find(text, "^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
    assert(s, "unexpected character at " .. pos)
    pos = e + 1
    return math.tointeger(tonumber(sub(text, s, e))) or tonumber(sub(text, s, e))
  end
  return value()
end

local customers, ids = {}, {}
do
  local f = assert(io.open(customers_path, "rb"))
  for _, c in ipairs(decode(f:read("a")).customers) do
    customers[c.id] = c
    ids[#ids + 1] = c.id
  end
  f:close()
end
table.sort(ids)
local pages = (#ids + PAGE_SIZE - 1) // PAGE_SIZE

-- Pages ----------------------------------------------------------------------------------------
local MESSAGES = {
  name = "Name must be 1 to 100 characters.",
  email = "Email must look like name@example.com.",
  credit_limit = "Credit limit must be a whole number from 0 to 1000000.",
}
local HTML_ESC = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&#39;" }
local function esc(s) return (tostring(s):gsub("[&<>\"']", HTML_ESC)) end

-- The rules shared with biz-desktop; returns the failing fields in order.
local function validate(name, email, credit)
  local errors = {}
  local n = utf8.len(name)
  if not n or n < 1 or n > 100 then errors[#errors + 1] = "name" end
  local at = find(email, "@", 1, true)
  local _, ats = email:gsub("@", "")
  local domain = at and sub(email, at + 1) or ""
  if not (ats == 1 and at > 1 and #domain >= 3 and find(sub(domain, 2, -2), ".", 1, true)) then
    errors[#errors + 1] = "email"
  end
  if not (find(credit, "^%d+$") and #credit <= 7 and tonumber(credit) <= 1000000) then
    errors[#errors + 1] = "credit_limit"
  end
  return errors
end

local function list_page(page)
  local rows = {}
  local last = math.min(page * PAGE_SIZE, #ids)
  for i = (page - 1) * PAGE_SIZE + 1, last do
    local id = ids[i]
    local c = customers[id]
    rows[#rows + 1] = string.format('<tr data-id="%d"><td data-field="name">%s</td><td data-field="email">%s</td>'
      .. '<td data-field="credit_limit">%d</td><td data-field="active">%s</td><td><a href="/customers/%d/edit">Edit</a></td></tr>',
      id, esc(c.name), esc(c.email), c.credit_limit, c.active and "yes" or "no", id)
  end
  local nav = {}
  if page > 1 then nav[#nav + 1] = string.format('<a href="/?page=%d">Previous</a>', page - 1) end
  if page < pages then nav[#nav + 1] = string.format('<a href="/?page=%d">Next</a>', page + 1) end
  return '<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Customers</title></head><body>\n'
    .. '<h1>Customers</h1>\n'
    .. string.format('<table data-page="%d" data-pages="%d" data-total="%d">\n', page, pages, #ids)
    .. '<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n'
    .. table.concat(rows, "\n") .. "\n</table>\n<p>" .. table.concat(nav, " ") .. "</p>\n</body></html>\n"
end

-- v holds the six form values (text, and a boolean for active).
local function edit_page(id, v, saved, errors)
  local out = { string.format('<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Edit customer %d</title></head><body>\n<h1>Customer %d</h1>\n', id, id) }
  if saved then out[#out + 1] = '<p data-saved="1">Saved</p>\n' end
  if errors and #errors > 0 then
    out[#out + 1] = string.format('<ul data-errors="%d">\n', #errors)
    for _, e in ipairs(errors) do out[#out + 1] = string.format('<li data-error="%s">%s</li>\n', e, MESSAGES[e]) end
    out[#out + 1] = "</ul>\n"
  end
  out[#out + 1] = string.format('<form method="post" action="/customers/%d">\n', id)
    .. '<label>Name <input type="text" name="name" value="' .. esc(v.name) .. '"></label><br>\n'
    .. '<label>Email <input type="text" name="email" value="' .. esc(v.email) .. '"></label><br>\n'
    .. '<label>Phone <input type="text" name="phone" value="' .. esc(v.phone) .. '"></label><br>\n'
    .. '<label>Credit limit <input type="text" name="credit_limit" value="' .. esc(v.credit_limit) .. '"></label><br>\n'
    .. '<label><input type="checkbox" name="active" value="1"' .. (v.active and " checked" or "") .. '> Active</label><br>\n'
    .. '<label>Notes <textarea name="notes">' .. esc(v.notes) .. '</textarea></label><br>\n'
    .. '<button type="submit">Save</button>\n</form>\n<p><a href="/">Back to the list</a></p>\n</body></html>\n'
  return table.concat(out)
end

-- HTTP -----------------------------------------------------------------------------------------
-- application/x-www-form-urlencoded (also query strings) -> { key = last value }.
local function unescape(s)
  return (s:gsub("%+", " "):gsub("%%(%x%x)", function(h) return char(tonumber(h, 16)) end))
end
local function parse_form(data)
  local form = {}
  for pair in (data or ""):gmatch("[^&]+") do
    local eq = find(pair, "=", 1, true)
    local k, v = eq and sub(pair, 1, eq - 1) or pair, eq and sub(pair, eq + 1) or ""
    form[unescape(k)] = unescape(v)
  end
  return form
end

-- Reason phrases given explicitly: Pegasus' own table has no 422.
local REASON = { [200] = "OK", [201] = "Created", [303] = "See Other", [400] = "Bad Request",
                 [404] = "Not Found", [409] = "Conflict", [422] = "Unprocessable Entity" }

local function reply(res, status, ctype, body, location)
  res:statusCode(status, REASON[status])
  if ctype then res:addHeader("Content-Type", ctype) end
  if location then res:addHeader("Location", location) end
  res:write(body)
  return true                          -- handled: Pegasus must not add its own 404 page
end
local function html(res, status, body) return reply(res, status, "text/html; charset=utf-8", body) end
local function not_found(res) return reply(res, 404, "text/plain", "Not Found") end

local function customer_id(text)       -- a decimal id in the path, if that customer exists
  if not text or not find(text, "^%d+$") then return nil end
  local id = math.tointeger(tonumber(text))
  return customers[id] and id or nil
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
    if path == "/" then
      local page = parse_form(query).page or "1"
      if find(page, "^%d+$") then
        local p = tonumber(page)
        if p >= 1 and p <= pages then return html(res, 200, list_page(math.tointeger(p))) end
      end
      return not_found(res)
    end
    local id = customer_id(path:match("^/customers/([^/]*)/edit$"))
    if id then return html(res, 200, edit_page(id, customers[id], parse_form(query).saved == "1")) end
    if path == "/shutdown" then
      reply(res, 200, "text/plain", "bye")
      os.exit(0)
    end
  elseif method == "POST" then
    local id = customer_id(path:match("^/customers/([^/]*)$"))
    if id then
      local form = parse_form(body)
      local v = {}
      for _, k in ipairs({ "name", "email", "phone", "credit_limit", "notes" }) do v[k] = form[k] or "" end
      v.active = form.active ~= nil
      local errors = validate(v.name, v.email, v.credit_limit)
      if #errors > 0 then return html(res, 422, edit_page(id, v, false, errors)) end
      customers[id] = { id = id, name = v.name, email = v.email, phone = v.phone,
                        credit_limit = math.tointeger(tonumber(v.credit_limit)), active = v.active, notes = v.notes }
      return reply(res, 303, nil, "", string.format("/customers/%d/edit?saved=1", id))
    end
  end
  return not_found(res)
end)
