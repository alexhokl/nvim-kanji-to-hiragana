# AGENTS.md

Compact context for agents working in this repo. Read before editing.

## Layout

Runtime code lives in `lua/nvim-kanji-to-hiragana.lua`, except the index
builder: `lua/nvim-kanji-to-hiragana/build.lua` (pure: no options or
notifications) builds the forward or reverse index and serializes it, and
`scripts/build_index.lua` runs it in a headless `nvim --clean -l` worker.
There is no `plugin/` autoload directory; the
plugin only activates when the user calls `require("nvim-kanji-to-hiragana").setup{}`.

The Lua module name contains hyphens: `require("nvim-kanji-to-hiragana")`. Do
not rename without updating the loader.

## Dictionary format

The plugin reads **`JmdictFurigana.txt`** (line-delimited
`text|reading|furigana-spec`) from
[Doublevil/JmdictFurigana](https://github.com/Doublevil/JmdictFurigana/releases).
It does **not** read `JmdictFurigana.json`; that path was abandoned because
`vim.json.decode` fails on the 34 MB array. Do not reintroduce JSON parsing as
the primary path.

Default dictionary path: `stdpath('data') .. "/JmdictFurigana.txt"`.
Default cache path: `stdpath('cache') .. "/nvim-kanji-to-hiragana-index.json"`
(JSON, mtime-invalidated against the source file). Do not go back to a
`loadfile`-able Lua table: the full index has over 200k keys and LuaJIT
rejects a chunk with more than 65536 constants.

## Testing

Tests use the Nvim plugin test harness (`:help dev-test-plugin`) via
`Makefile` (a verbatim copy of Neovim's `contrib/plugin_test.mk`; do not edit
it). Specs are `test/*_spec.lua`; fixtures are in `test/fixtures/`.

```sh
task test                                       # full suite (make test)
task test-file -- test/<spec>_spec.lua          # single file
make test TEST_FILE=test/<spec>_spec.lua TEST_FILTER=<name>
task clean                                      # drop .deps/ (harness, logs)
```

`make test` downloads the harness modules into `.deps/neovim/master`
(gitignored). The runner is itself `nvim -l`; each `h.clear(n)` (see
`test/helpers.lua`) starts a fresh child Nvim with `--clean`, appends the repo
to 'runtimepath', resets `plugin.options` to `plugin._defaults_for_test()` and
records notifications in the child's `_G.notified`. Plugin code runs in the
child through `n.exec_lua(fn, ...)`: pass data as arguments (no upvalues) and
return only serializable values. Stub `vim.ui.select`, `vim.net.request` etc.
inside the child; no restore is needed.

Use `plugin._internal` (test-only surface) through `h.internal`,
`h.set_options` and `h.lookup`. The `set_notify` / `set_web_lookup` injectors
work because the corresponding production locals are forward-declared so that
`set_*` and the consumers share the same upvalue — preserve that pattern if
you add new injectables. Keep `test/helpers.lua` free of tests.

Verb deinflection tests live in `test/deinflection_spec.lua` and cover
`deinflect()` unit tests (pure, no index) as well as `lookup_kanji()`
integration tests using a stub index.

## Architecture quirks

- **Async lookup (`vim.async`, Neovim 0.13+)**: `lookup_kanji(kanji)`,
  `lookup_hiragana(reading)`, `web_lookup_kanji` and `download_dictionary`
  await `vim.ui.select` (used for homographs like 今日 → きょう/こんにち) and
  `vim.net.request`, so they must run inside a task. Handlers start one with
  `run(fn)` (`vim.async.run(fn):raise_on_error()`); tests use
  `vim.async.run(fn, ...):wait(1000)`. `ui_select` looks `vim.ui.select` up at
  call time so stubs and pickers installed later are used; keep it that way.
  Handlers capture the target insertion position *before* starting the task.
  Do not assume the cursor is still where it started.
- **Background index build**: `load_index` / `load_reverse_index` (both via
  `load(direction)`) are async. A fresh cache is loaded synchronously (about
  0.1 s); otherwise they await the worker via `vim.system`, then load the
  cache it wrote (temp file + rename). A `vim.async.semaphore(1)` per
  direction makes concurrent loads share one build. Await `vim.system`
  through `vim.schedule_wrap`: its callback runs in a fast event context,
  where `nvim_echo` and buffer edits fail (E5560). `h.internal` runs every
  `_internal` call in a task, and handlers return their task for tests.
- **Verb deinflection**: when a word is not found in the index, `deinflect(word)`
  generates candidate dictionary forms and the lookup retries each one. Rules
  cover Ichidan (る-verb), Godan (all nine う-verb columns), irregular する/くる,
  and compound する verbs. Candidates are over-generated intentionally; the
  first index hit wins. The web fallback is only reached if all candidates
  miss. `deinflect` is exposed on `M._internal` for testing.
- **Chained deinflection**: potential, passive, causative and causative-passive
  stems conjugate like Ichidan verbs, so `deinflect` re-applies the rules
  breadth-first up to `MAX_DEINFLECT_DEPTH` (書けました → 書ける → 書く). Add
  only the dictionary-form `る` rule for a new derived form; chaining covers
  its ます/た/ない endings. Single-step candidates always come first.
- **Multibyte insertion math**: the `'>` mark and `normal! e` give the byte
  offset of the *first byte* of the last character. Code skips the full UTF-8
  codepoint width before inserting; if you touch this, retest with 1/2/3/4-byte
  characters.
- **Error visibility**: errors go through `report_error()` →
  `nvim_api.nvim_echo(chunks, true, {})`. Do not switch to `vim.notify` at
  ERROR level for multiline messages — the cmdline truncates them and only the
  first line reaches the user.
- **Lua 5.4 const for-vars**: generic-for loop variables are const. Copy to a
  mutable local before reassigning (see `build_index_from_txt`).

## User-facing commands & defaults

- `:KanjiToHiraganaDownloadDictionary` — downloads with `vim.net.request`
  (`outpath`, curl underneath) in a task to `dictionary_path`; on success
  clears `M._index` and the caches. Tests stub `vim.net.request`.
- `:KanjiToHiraganaRebuildIndex` — clears both indexes and caches, then
  rebuilds both in a task.
- `<leader>hi` is bound in both normal (`expand("<cword>")`) and visual modes.

## Conventions

- 2-space indent, no trailing whitespace, double-quoted strings (matches
  existing file).
- `luac -p lua/nvim-kanji-to-hiragana.lua` for a quick syntax check before
  running the test suite.
- Web fallback (`fallback_to_web = true`, `parse_jisho_html`) is retained but
  off by default; treat it as legacy code, not the primary path.
