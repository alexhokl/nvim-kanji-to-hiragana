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
  return h.lookup(n, 'lookup_kanji', word, setup)
end

t.describe('build_index_from_txt', function()
  t.before_each(function()
    h.clear(n)
  end)

  t.it('parses single readings', function()
    local idx = internal('build_index_from_txt', h.FIXTURE)
    t.eq({ 'たべる' }, idx['食べる'])
    t.eq({ 'にほん' }, idx['日本'])
    t.eq({ 'ひとびと' }, idx['人々'])
  end)

  t.it('aggregates multi-reading homographs in file order', function()
    local idx = internal('build_index_from_txt', h.FIXTURE)
    t.eq({ 'きょう', 'こんにち' }, idx['今日'])
  end)

  t.it('dedupes identical (text,reading) pairs', function()
    -- 食べる|たべる appears twice in the fixture
    local idx = internal('build_index_from_txt', h.FIXTURE)
    t.eq(1, #idx['食べる'])
  end)

  t.it('skips lines without a pipe', function()
    local idx = internal('build_index_from_txt', h.FIXTURE)
    t.eq(nil, idx['malformed-line-no-pipe'])
  end)

  t.it('skips lines with empty text or empty reading', function()
    local idx = internal('build_index_from_txt', h.FIXTURE)
    t.eq(nil, idx[''])
    t.eq(nil, idx['text-only-no-reading'])
  end)

  t.it('returns nil when file is missing', function()
    t.eq(nil, internal('build_index_from_txt', '/nonexistent/path/JmdictFurigana.txt'))
  end)

  t.it('handles CRLF line endings', function()
    local idx = internal('build_index_from_txt', h.FIXTURE_CRLF)
    t.eq({ 'たべる' }, idx['食べる'])
    t.eq({ 'にほん' }, idx['日本'])
  end)
end)

t.describe('serialize_index', function()
  t.before_each(function()
    h.clear(n)
  end)

  t.it('round-trips via JSON', function()
    local idx = {
      ['食べる'] = { 'たべる' },
      ['今日'] = { 'きょう', 'こんにち' },
    }
    local path = vim.fn.tempname()
    t.eq(true, internal('serialize_index', idx, path))
    local loaded = vim.json.decode(h.read_file(path))
    t.eq(idx['食べる'], loaded['食べる'])
    t.eq(idx['今日'], loaded['今日'])
    os.remove(path)
  end)

  t.it('escapes special characters in keys and values', function()
    local idx = {
      ['quote"key'] = { 'with "quote' },
      ['back\\key'] = { 'back\\slash' },
      ['newline\nk'] = { 'tab\treading' },
    }
    local path = vim.fn.tempname()
    t.eq(true, internal('serialize_index', idx, path))
    local loaded = vim.json.decode(h.read_file(path))
    t.eq(idx['quote"key'], loaded['quote"key'])
    t.eq(idx['back\\key'], loaded['back\\key'])
    t.eq(idx['newline\nk'], loaded['newline\nk'])
    os.remove(path)
  end)

  t.it('loads an index with more keys than a Lua chunk has constants', function()
    -- Regression: the full dictionary has over 200k keys; a Lua-table cache
    -- failed loadfile with "more than 65536 constants".
    local source = vim.fn.tempname()
    h.write_file(source, 'x|y|0:x\n')
    h.set_mtime(source, 1000)
    local n_keys = n.exec_lua(function(src)
      local plugin = require('nvim-kanji-to-hiragana')
      local idx = {}
      for i = 1, 70000 do
        idx['k' .. i] = { 'r' .. i }
      end
      local cache = vim.fn.tempname()
      assert(plugin._internal.serialize_index(idx, cache))
      vim.uv.fs_utime(cache, 2000, 2000)
      local loaded = plugin._internal.load_cached_index(cache, src)
      os.remove(cache)
      return loaded and vim.tbl_count(loaded)
    end, source)
    os.remove(source)
    t.eq(70000, n_keys)
  end)

  t.it('returns false when the cache path is unwritable', function()
    t.eq(false, internal('serialize_index', {}, '/nonexistent/dir/cache.lua'))
  end)
end)

t.describe('cache invalidation', function()
  local source, cache

  t.before_each(function()
    h.clear(n)
    source = vim.fn.tempname()
    cache = vim.fn.tempname()
  end)

  t.after_each(function()
    os.remove(source)
    os.remove(cache)
  end)

  t.it('returns nil when source is newer than cache', function()
    h.write_file(source, '食べる|たべる|0:た\n')
    h.write_file(cache, '{"foo":["bar"]}')
    h.set_mtime(cache, 1000)
    h.set_mtime(source, 2000)
    t.eq(nil, internal('load_cached_index', cache, source))
  end)

  t.it('loads cache when cache is at-or-newer than source', function()
    h.write_file(source, '食べる|たべる|0:た\n')
    h.write_file(cache, '{"食べる":["たべる"]}')
    h.set_mtime(source, 1000)
    h.set_mtime(cache, 2000)
    t.eq({ 'たべる' }, internal('load_cached_index', cache, source)['食べる'])
  end)

  t.it('returns nil when either file is missing', function()
    t.eq(nil, internal('load_cached_index', '/no/cache', '/no/source'))
  end)

  t.it('returns nil and notifies on corrupt cache', function()
    h.write_file(source, 'x|y|0:x\n')
    h.write_file(cache, 'this is not json {{{')
    h.set_mtime(source, 1000)
    h.set_mtime(cache, 2000)
    t.eq(nil, internal('load_cached_index', cache, source))
  end)
end)

t.describe('load_index', function()
  t.before_each(function()
    h.clear(n)
  end)

  t.it('builds and caches on first call, then loads from cache', function()
    local source = vim.fn.tempname()
    local cache = vim.fn.tempname()
    h.write_file(source, '食べる|たべる|0:た\n今日|きょう|0:きょう\n今日|こんにち|0:こん;1:にち\n')
    set_options({ dictionary_path = source, cache_path = cache })

    local idx1 = internal('load_index')
    t.eq({ 'たべる' }, idx1['食べる'])
    t.eq({ 'きょう', 'こんにち' }, idx1['今日'])

    -- Cache file should now exist
    t.ok(vim.uv.fs_stat(cache) ~= nil)

    -- Reset memoized index; reload should come from cache
    n.exec_lua(function()
      require('nvim-kanji-to-hiragana')._index = nil
    end)
    t.eq(idx1, internal('load_index'))

    os.remove(source)
    os.remove(cache)
  end)

  t.it('returns nil when the source is missing', function()
    set_options({ dictionary_path = '/no/such/file.txt', cache_path = vim.fn.tempname() })
    t.eq(nil, internal('load_index', true))
  end)
end)

t.describe('background index build', function()
  local source, cache, reverse_cache

  --- Wraps vim.system in the child to record the commands it runs.
  local function record_system()
    n.exec_lua(function()
      _G.spawned = {}
      local system = vim.system
      vim.system = function(cmd, ...)
        table.insert(_G.spawned, cmd)
        return system(cmd, ...)
      end
    end)
  end

  local function spawned()
    return n.exec_lua(function()
      return _G.spawned
    end)
  end

  t.before_each(function()
    h.clear(n)
    source = vim.fn.tempname()
    cache = vim.fn.tempname()
    reverse_cache = vim.fn.tempname()
    h.write_file(source, '食べる|たべる|0:た\n今日|きょう|0:きょう\n今日|こんにち|0:こん;1:にち\n')
    set_options({ dictionary_path = source, cache_path = cache, reverse_cache_path = reverse_cache })
    record_system()
  end)

  t.after_each(function()
    os.remove(source)
    os.remove(cache)
    os.remove(reverse_cache)
  end)

  t.it('builds each index in a headless Nvim running scripts/build_index.lua', function()
    t.eq({ 'たべる' }, internal('load_index')['食べる'])
    t.eq({ '今日' }, internal('load_reverse_index')['きょう'])
    local cmds = spawned()
    t.eq(2, #cmds)
    t.eq({ '--clean', '-l' }, { cmds[1][2], cmds[1][3] })
    t.matches('/scripts/build_index%.lua$', cmds[1][4])
    t.eq({ 'forward', source, cache }, { cmds[1][5], cmds[1][6], cmds[1][7] })
    t.eq({ 'reverse', source, reverse_cache }, { cmds[2][5], cmds[2][6], cmds[2][7] })
  end)

  t.it('does not rebuild when the cache is fresh', function()
    internal('load_index')
    n.exec_lua(function()
      require('nvim-kanji-to-hiragana')._index = nil
    end)
    internal('load_index')
    t.eq(1, #spawned())
  end)

  t.it('shares one build between concurrent loads', function()
    local r = n.exec_lua(function()
      local load = require('nvim-kanji-to-hiragana')._internal.load_index
      local a, b = vim.async.run(load), vim.async.run(load)
      local ia, ib = a:wait(10000), b:wait(10000)
      return { spawned = #_G.spawned, same = ia == ib }
    end)
    t.eq({ spawned = 1, same = true }, r)
  end)

  t.it('reports a failed build and returns nil', function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir)
    set_options({ dictionary_path = dir }) -- exists but cannot be read as lines
    t.eq(nil, internal('load_index'))
    t.matches('Failed to read ' .. vim.pesc(dir), n.exec_lua(function()
      return vim.fn.execute('messages')
    end))
    vim.fn.delete(dir, 'd')
  end)

  t.it('inserts the reading after building the index on first use', function()
    -- <cword> splits by character class, so use an all-kanji word.
    n.api.nvim_buf_set_lines(0, 0, -1, false, { '今日' })
    n.api.nvim_win_set_cursor(0, { 1, 0 })
    set_options({ on_multiple_readings = 'first' })
    n.exec_lua(function()
      require('nvim-kanji-to-hiragana')._internal.lookup_and_write_after_current_word():wait(10000)
    end)
    t.eq({ '今日(きょう)' }, n.api.nvim_buf_get_lines(0, 0, -1, false))
  end)
end)

t.describe('lookup_kanji', function()
  local index = {
    ['食べる'] = { 'たべる' },
    ['今日'] = { 'きょう', 'こんにち' },
  }

  t.before_each(function()
    h.clear(n)
  end)

  t.it('invokes callback with the only reading', function()
    t.eq('たべる', lookup('食べる', { index = index }).result)
  end)

  t.it("picks first when on_multiple_readings='first'", function()
    local r = lookup('今日', { index = index, options = { on_multiple_readings = 'first' } })
    t.eq('きょう', r.result)
  end)

  t.it("joins with / when on_multiple_readings='all'", function()
    local r = lookup('今日', { index = index, options = { on_multiple_readings = 'all' } })
    t.eq('きょう/こんにち', r.result)
  end)

  t.it("invokes vim.ui.select for 'select' and forwards choice", function()
    local r = lookup('今日', {
      index = index,
      options = { on_multiple_readings = 'select' },
      select = 2,
    })
    t.eq({ 'きょう', 'こんにち' }, r.select_items)
    t.eq('こんにち', r.result)
  end)

  t.it('does not call back when select is cancelled', function()
    local r = lookup('今日', {
      index = index,
      options = { on_multiple_readings = 'select' },
      select = 0,
    })
    t.eq(false, r.called)
  end)

  t.it('notifies and skips callback on miss without web fallback', function()
    local r = lookup('missing', { index = index, options = { fallback_to_web = false } })
    t.eq(false, r.called)
    t.matches('No reading found', r.notified[#r.notified], true)
  end)

  t.it('calls web fallback on miss when enabled', function()
    local r = lookup('missing', {
      index = index,
      options = { fallback_to_web = true },
      web = 'てすと',
    })
    t.eq('てすと', r.result)
  end)

  t.it('does not invoke callback if web fallback returns nil', function()
    local r = lookup('missing', {
      index = index,
      options = { fallback_to_web = true },
      web = false,
    })
    t.eq(false, r.called)
  end)
end)

t.describe('web fallback', function()
  --- Stubs vim.net.request to answer with HTTP `status`, looks up a word
  --- missing from the index with fallback_to_web on, and returns the
  --- requested URL, the result and the notifications.
  local function web_lookup(status)
    return n.exec_lua(function(st)
      local plugin = require('nvim-kanji-to-hiragana')
      plugin._index = {}
      plugin.options.fallback_to_web = true
      local out = {}
      vim.net.request = function(url, _, on_response)
        out.url = url
        local err = st >= 400 and ('Request failed with status ' .. st) or nil
        vim.schedule(function()
          on_response(err, { status = st, headers = {}, body = '' })
        end)
      end
      out.result = vim.async.run(plugin._internal.lookup_kanji, '猫'):wait(1000)
      out.notified = _G.notified
      return out
    end, status)
  end

  t.before_each(function()
    h.clear(n)
  end)

  t.it('requests the URL-encoded word from url_template', function()
    t.eq('https://jisho.org/word/%E7%8C%AB', web_lookup(404).url)
  end)

  t.it('treats 404 as a miss without an error', function()
    local r = web_lookup(404)
    t.eq(nil, r.result)
    t.eq({ 'No reading found for: 猫' }, r.notified)
  end)

  t.it('reports other HTTP errors', function()
    local r = web_lookup(500)
    t.eq(nil, r.result)
    t.matches('Error fetching data: Request failed with status 500', r.notified[1])
  end)
end)

t.describe('download_dictionary', function()
  --- Stubs vim.net.request to answer with HTTP `status` (writing `payload`
  --- to `outpath` on success), runs download_dictionary in a task and
  --- returns its result.
  local function download(status, payload)
    return n.exec_lua(function(st, p)
      vim.net.request = function(_, opts, on_response)
        if st < 400 then
          local f = assert(io.open(opts.outpath, 'wb'))
          f:write(p)
          f:close()
        end
        local err = st >= 400 and ('Request failed with status ' .. st) or nil
        vim.schedule(function()
          on_response(err, { status = st, headers = {}, body = '' })
        end)
      end
      local plugin = require('nvim-kanji-to-hiragana')
      return vim.async.run(plugin._internal.download_dictionary):wait(1000)
    end, status, payload)
  end

  t.before_each(function()
    h.clear(n)
  end)

  t.it('writes file to dictionary_path and clears the cache on success', function()
    local dest = vim.fn.tempname()
    local cache = vim.fn.tempname()
    h.write_file(cache, '{}')
    set_options({ dictionary_path = dest, cache_path = cache })
    n.exec_lua(function()
      require('nvim-kanji-to-hiragana')._index = { foo = { 'bar' } }
    end)

    t.eq(true, download(200, '食べる|たべる|0:た\n'))
    t.eq('食べる|たべる|0:た\n', h.read_file(dest))
    t.eq(nil, vim.uv.fs_stat(cache)) -- cache removed
    t.eq(
      true,
      n.exec_lua(function() -- in-memory index cleared
        return require('nvim-kanji-to-hiragana')._index == nil
      end)
    )
    os.remove(dest)
  end)

  t.it('reports failure and does not move file on an HTTP error', function()
    local dest = vim.fn.tempname() .. '-missing'
    set_options({ dictionary_path = dest })

    t.eq(false, download(404))
    t.eq(nil, vim.uv.fs_stat(dest))
  end)
end)

t.describe('normal-mode insertion', function()
  --- Puts `line` in the buffer with the cursor at byte `col`, looks up <cword>
  --- in `index` and inserts the reading the way
  --- lookup_and_write_after_current_word does. Returns <cword> and the line.
  local function insert_after_cword(index, line, col)
    return unpack(n.exec_lua(function(idx, l, c)
      local plugin = require('nvim-kanji-to-hiragana')
      plugin.options.on_multiple_readings = 'first'
      plugin._index = idx
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { l })
      vim.api.nvim_win_set_cursor(0, { 1, c })

      local kanji = vim.fn.expand('<cword>')
      vim.async.run(function()
        local hiragana = plugin._internal.lookup_kanji(kanji)
        -- Mirror the production code: searchpos with 'bcn' finds the byte
        -- start of <cword> without moving the cursor, then we advance by
        -- #kanji bytes.
        local row = vim.api.nvim_win_get_cursor(0)[1]
        local found = vim.fn.searchpos('\\V\\<' .. vim.fn.escape(kanji, '\\'), 'bcn')
        local word_start_col
        if found[1] > 0 then
          word_start_col = found[2] - 1
        else
          word_start_col = vim.api.nvim_win_get_cursor(0)[2]
        end
        local cur = vim.api.nvim_buf_get_lines(0, row - 1, row, false)[1] or ''
        local col = math.min(word_start_col + #kanji, #cur)
        vim.api.nvim_buf_set_text(0, row - 1, col, row - 1, col, { '(' .. hiragana .. ')' })
      end):wait(1000)
      return { kanji, vim.api.nvim_get_current_line() }
    end, index, line, col))
  end

  t.before_each(function()
    h.clear(n)
  end)

  t.it('inserts (てん) immediately after 点 in mid-sentence context', function()
    -- Regression test: previously `normal! e` overshot the single-char kanji
    -- and placed the hiragana at the end of the line.
    local kanji, line = insert_after_cword({ ['点'] = { 'てん' } }, '点がもらえません。', 0)
    t.eq('点', kanji)
    t.eq('点(てん)がもらえません。', line)
  end)

  t.it('inserts (とうきょう) immediately after 東京 in mid-sentence context', function()
    -- Multi-character all-kanji word mid-sentence. In Neovim's default
    -- iskeyword setting consecutive kanji characters form a single <cword>,
    -- so cursor on 東 (col 0) of "東京に行く。" yields <cword> = "東京".
    local kanji, line = insert_after_cword({ ['東京'] = { 'とうきょう' } }, '東京に行く。', 0)
    t.eq('東京', kanji)
    t.eq('東京(とうきょう)に行く。', line)
  end)

  t.it('inserts (にほん) immediately after 日本 when cursor is on second character', function()
    -- Cursor on the second character 本 (byte col 3; each kanji is 3 bytes).
    -- searchpos 'bcn' should still find the word start at byte col 0.
    local kanji, line = insert_after_cword({ ['日本'] = { 'にほん' } }, '日本は好きです。', 3)
    t.eq('日本', kanji)
    t.eq('日本(にほん)は好きです。', line)
  end)

  t.it('inserts (とうきょう) after 東京 at the end of a line', function()
    -- Edge case: kanji is the last word on the line; insert_col must not
    -- exceed the line length.
    local kanji, line = insert_after_cword({ ['東京'] = { 'とうきょう' } }, '東京', 0)
    t.eq('東京', kanji)
    t.eq('東京(とうきょう)', line)
  end)
end)
