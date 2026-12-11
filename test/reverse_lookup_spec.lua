local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local h = require('test.helpers')

local function internal(fn, ...)
  return h.internal(n, fn, ...)
end

local function set_options(opts)
  h.set_options(n, opts)
end

local function lookup(word, setup)
  return h.lookup(n, 'lookup_hiragana', word, setup)
end

t.describe('build_reverse_index_from_txt', function()
  t.before_each(function()
    h.clear(n)
  end)

  t.it('inverts text->reading into reading->{texts}', function()
    local idx = internal('build_reverse_index_from_txt', h.FIXTURE)
    t.eq({ '食べる' }, idx['たべる'])
    t.eq({ '日本' }, idx['にほん'])
    t.eq({ '人々' }, idx['ひとびと'])
  end)

  t.it('groups multiple kanji that share a reading', function()
    local path = vim.fn.tempname()
    h.write_file(
      path,
      '食べる|たべる|0:た\n' .. '下さい|ください|0:くだ\n' .. 'ください|ください|\n'
    )
    local idx = internal('build_reverse_index_from_txt', path)
    t.eq({ '下さい', 'ください' }, idx['ください'])
    os.remove(path)
  end)

  t.it('dedupes identical (reading,text) pairs', function()
    -- 食べる|たべる appears twice in the fixture.
    local idx = internal('build_reverse_index_from_txt', h.FIXTURE)
    t.eq(1, #idx['たべる'])
  end)

  t.it('returns nil when file is missing', function()
    t.eq(nil, internal('build_reverse_index_from_txt', '/no/such/file.txt'))
  end)
end)

t.describe('load_reverse_index', function()
  local source, cache

  t.before_each(function()
    h.clear(n)
    source = vim.fn.tempname()
    cache = vim.fn.tempname()
    set_options({ dictionary_path = source, reverse_cache_path = cache })
  end)

  t.after_each(function()
    os.remove(source)
    os.remove(cache)
  end)

  t.it('builds and caches on first call, then loads from cache', function()
    h.write_file(
      source,
      '食べる|たべる|0:た\n' .. '今日|きょう|0:きょう\n' .. '今日|こんにち|0:こん;1:にち\n'
    )

    local idx1 = internal('load_reverse_index')
    t.eq({ '食べる' }, idx1['たべる'])
    t.eq({ '今日' }, idx1['きょう'])
    t.eq({ '今日' }, idx1['こんにち'])

    -- Cache file should now exist.
    t.ok(vim.uv.fs_stat(cache) ~= nil)

    -- Reset memoized index; reload should come from cache.
    n.exec_lua(function()
      require('nvim-kanji-to-hiragana')._reverse_index = nil
    end)
    t.eq(idx1, internal('load_reverse_index'))
  end)

  t.it('rebuilds when source is newer than cache', function()
    h.write_file(source, '食べる|たべる|0:た\n')
    h.write_file(cache, [[return { ["stale"] = { "stale" } }]])
    h.set_mtime(cache, 1000)
    h.set_mtime(source, 2000)

    local idx = internal('load_reverse_index')
    t.eq({ '食べる' }, idx['たべる'])
    t.eq(nil, idx['stale'])
  end)
end)

t.describe('lookup_hiragana', function()
  local reverse_index = {
    ['たべる'] = { '食べる' },
    ['ください'] = { '下さい', 'ください' },
  }

  t.before_each(function()
    h.clear(n)
  end)

  t.it('invokes callback with the only kanji match', function()
    t.eq('食べる', lookup('たべる', { reverse_index = reverse_index }).result)
  end)

  t.it("picks first when on_multiple_kanji='first'", function()
    local r = lookup('ください', {
      reverse_index = reverse_index,
      options = { on_multiple_kanji = 'first' },
    })
    t.eq('下さい', r.result)
  end)

  t.it("joins with / when on_multiple_kanji='all'", function()
    local r = lookup('ください', {
      reverse_index = reverse_index,
      options = { on_multiple_kanji = 'all' },
    })
    t.eq('下さい/ください', r.result)
  end)

  t.it("invokes vim.ui.select for 'select' and forwards choice", function()
    local r = lookup('ください', {
      reverse_index = reverse_index,
      options = { on_multiple_kanji = 'select' },
      select = 2,
    })
    t.eq({ '下さい', 'ください' }, r.select_items)
    t.eq('ください', r.result)
  end)

  t.it('does not call back when select is cancelled', function()
    local r = lookup('ください', {
      reverse_index = reverse_index,
      options = { on_multiple_kanji = 'select' },
      select = 0,
    })
    t.eq(false, r.called)
  end)

  t.it('notifies and skips callback on miss', function()
    local r = lookup('missing', { reverse_index = reverse_index })
    t.eq(false, r.called)
    t.matches('No kanji found', r.notified[#r.notified], true)
  end)
end)

t.describe('reverse insertion', function()
  t.before_each(function()
    h.clear(n)
  end)

  t.it('prepends the chosen kanji directly before a buffer word', function()
    -- Put a single hiragana word in the buffer with the cursor on it, then
    -- mirror lookup_and_write_before_current_word_kanji's insertion: prepend
    -- the chosen kanji at the start of <cword>.
    local reading, line = unpack(n.exec_lua(function()
      local plugin = require('nvim-kanji-to-hiragana')
      plugin._reverse_index = { ['たべる'] = { '食べる' } }
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'たべる' })
      vim.api.nvim_win_set_cursor(0, { 1, 0 })

      local cword = vim.fn.expand('<cword>')
      vim.async.run(function()
        local kanji = plugin._internal.lookup_hiragana(cword)
        vim.api.nvim_buf_set_text(0, 0, 0, 0, 0, { kanji })
      end):wait(1000)
      return { cword, vim.api.nvim_get_current_line() }
    end))
    t.eq('たべる', reading)
    t.eq('食べるたべる', line)
  end)
end)
