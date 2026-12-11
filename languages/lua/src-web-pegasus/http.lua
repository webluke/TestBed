-- Task: http - minimal HTTP server.
--
-- Third-party variant "web-pegasus": Pegasus 1.1.0 (pure Lua, on LuaSocket) listening on
-- 127.0.0.1. Pegasus runs one blocking accept loop: it reads the request line and headers,
-- calls the handler, and Response:write sends the head with Content-Length and the body, then
-- closes the connection (one request per connection, as the harness sends them). Routing uses the
-- raw request target from the request line: Pegasus' path() normalises it (it collapses "//"),
-- and the spec matches paths exactly. Pegasus' accept loop never returns, so /shutdown exits the
-- process after its response has been written and the socket closed.

local Pegasus = require("pegasus")

local port = assert(arg[1], "usage: http.lua port")

local function json_body(n)
  local items, sum = {}, 0
  for i = 0, n - 1 do
    local sq = i * i
    sum = sum + sq
    items[#items + 1] = string.format('{"id":%d,"sq":%d}', i, sq)
  end
  return string.format('{"n":%d,"sum":%d,"items":[%s]}', n, sum, table.concat(items, ","))
end

-- Reason phrases given explicitly: Pegasus' own table has no 422.
local REASON = { [200] = "OK", [201] = "Created", [303] = "See Other", [400] = "Bad Request",
                 [404] = "Not Found", [409] = "Conflict", [422] = "Unprocessable Entity" }

local function reply(res, status, ctype, body)
  res:statusCode(status, REASON[status])
  res:addHeader("Content-Type", ctype)
  res:write(body)
  return true                          -- handled: Pegasus must not add its own 404 page
end

local server = Pegasus:new({ host = "127.0.0.1", port = port })
server:start(function(req, res)
  local target = req._firstLine:match("^%S+%s+(%S+)") or ""
  local path, query = target:match("^([^?]*)%??(.*)$")
  local method = req:method()
  if method == "GET" and path == "/" then
    return reply(res, 200, "text/plain", "Hello, World!")
  elseif method == "GET" and path == "/json" then
    local n = tonumber(query:match("^n=(%d+)") or query:match("&n=(%d+)") or "0")
    return reply(res, 200, "application/json", json_body(math.tointeger(n)))
  elseif method == "GET" and path == "/shutdown" then
    reply(res, 200, "text/plain", "bye")
    os.exit(0)
  end
  return reply(res, 404, "text/plain", "Not Found")
end)
