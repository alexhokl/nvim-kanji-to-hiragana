-- Builds a nvim-kanji-to-hiragana reading index in a separate process, so the
-- editor stays responsive while JmdictFurigana.txt is read.
--
-- Usage: nvim --clean -l scripts/build_index.lua <forward|reverse> <JmdictFurigana.txt> <cache.lua>
-- Exits 0 on success; on failure prints error lines to stderr and exits 1.
local root = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0])))
package.path = root .. "/lua/?.lua;" .. package.path

local build = require("nvim-kanji-to-hiragana.build")

local function fail(lines)
  io.stderr:write(table.concat(lines, "\n") .. "\n")
  os.exit(1)
end

local direction, source, cache = arg[1], arg[2], arg[3]
if not build.DIRECTIONS[direction] or not source or not cache then
  fail({ "usage: nvim --clean -l scripts/build_index.lua <forward|reverse> <JmdictFurigana.txt> <cache.lua>" })
end

local idx, err = build.build(source, direction)
if not idx then fail(err) end

local ok, write_err = build.serialize(idx, cache)
if not ok then fail({ "Could not write cache " .. cache .. ": " .. write_err }) end
