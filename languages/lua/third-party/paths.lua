-- paths.lua - puts the project-local LuaRocks tree (build/lua/rocks) first on package.path and
-- package.cpath, for the running Lua version (5.5 on Windows and macOS, 5.4 on Ubuntu). Loaded
-- only by the third-party variants' run lines:  lua -e "dofile[[.../paths.lua]]" script.lua
local here = debug.getinfo(1, "S").source:sub(2):gsub("\\", "/")
local root = here:gsub("/languages/lua/third%-party/paths%.lua$", "")
local tree = root .. "/build/lua/rocks"
local v = _VERSION:sub(5)
package.path = tree .. "/share/lua/" .. v .. "/?.lua;" .. tree .. "/share/lua/" .. v .. "/?/init.lua;" .. package.path
package.cpath = tree .. "/lib/lua/" .. v .. "/?.dll;" .. tree .. "/lib/lua/" .. v .. "/?.so;" .. package.cpath
