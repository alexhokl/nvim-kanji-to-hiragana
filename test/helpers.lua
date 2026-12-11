-- Shared helpers for the specs. They run in the test runner (`nvim -l`),
-- except the function `clear()` passes to `exec_lua`, which runs in the child.
local M = {}

M.FIXTURE = vim.fn.getcwd() .. '/test/fixtures/sample.txt'
M.FIXTURE_CRLF = vim.fn.getcwd() .. '/test/fixtures/sample_crlf.txt'

--- Starts a fresh Nvim with the plugin on 'runtimepath' and default options,
--- without calling setup(). Notifications are recorded in `_G.notified`.
--- @param n table the `test.functional.testnvim` module of the spec
function M.clear(n)
  n.clear()
  n.exec_lua(function()
    vim.opt.runtimepath:append(vim.fn.getcwd())
    local plugin = require('nvim-kanji-to-hiragana')
    plugin.options = plugin._defaults_for_test()
    _G.notified = {}
    plugin._internal.set_notify(function(msg)
      table.insert(_G.notified, msg)
    end)
  end)
end

--- Calls `_internal[fn](...)` in a vim.async task in the child (the index
--- loaders are async and may build in a headless Nvim) and returns its result.
--- @param n table the `test.functional.testnvim` module of the spec
--- @param fn string
function M.internal(n, fn, ...)
  return n.exec_lua(function(f, ...)
    return vim.async.run(require('nvim-kanji-to-hiragana')._internal[f], ...):wait(10000)
  end, fn, ...)
end

--- Merges `opts` into plugin.options in the child.
--- @param n table the `test.functional.testnvim` module of the spec
--- @param opts table
function M.set_options(n, opts)
  n.exec_lua(function(o)
    local plugin = require('nvim-kanji-to-hiragana')
    plugin.options = vim.tbl_extend('force', plugin.options, o)
  end, opts)
end

--- Runs `_internal[fn](word)` (lookup_kanji or lookup_hiragana) in a
--- vim.async task in the child and returns what happened.
--- @param n table the `test.functional.testnvim` module of the spec
--- @param fn string
--- @param word string
--- @param setup table|nil fields:
---   index, reverse_index: set as plugin._index / plugin._reverse_index
---   options: merged into plugin.options
---   select: stub vim.ui.select to pick items[select] (0 cancels)
---   web: stub the web lookup to return this reading (false returns nil)
--- @return table { called (a result was returned), result, notified, select_items }
function M.lookup(n, fn, word, setup)
  return n.exec_lua(function(f, w, s)
    local plugin = require('nvim-kanji-to-hiragana')
    plugin._index = s.index
    plugin._reverse_index = s.reverse_index
    plugin.options = vim.tbl_extend('force', plugin.options, s.options or {})
    local out = { called = false }
    if s.select then
      vim.ui.select = function(items, _, on_choice)
        out.select_items = items
        on_choice(items[s.select])
      end
    end
    if s.web ~= nil then
      plugin._internal.set_web_lookup(function()
        return s.web or nil
      end)
    end
    local r = vim.async.run(plugin._internal[f], w):wait(1000)
    out.called = r ~= nil
    out.result = r
    out.notified = _G.notified
    return out
  end, fn, word, setup or {})
end

function M.write_file(path, content)
  local f = assert(io.open(path, 'wb'))
  f:write(content)
  f:close()
end

function M.read_file(path)
  local f = assert(io.open(path, 'rb'))
  local s = f:read('*a')
  f:close()
  return s
end

--- Sets the mtime of a file (seconds since epoch).
function M.set_mtime(path, secs)
  assert(vim.uv.fs_utime(path, secs, secs))
end

return M
