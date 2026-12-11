# nvim-kanji-to-hiragana

A Neovim plugin for bidirectional Japanese reading conversion:

- **Kanji → Hiragana**: inserts the hiragana reading of a Japanese word
  (kanji/compound) right after it, in parentheses.
- **Hiragana → Kanji**: prepends the chosen kanji form directly before a
  hiragana word, leaving the source hiragana in place.

Both directions look up offline against the
[JmdictFurigana](https://github.com/Doublevil/JmdictFurigana) dataset.

## Requirements

- Neovim 0.13+ (uses `vim.async` and `vim.net.request`)
- A copy of `JmdictFurigana.txt` downloaded locally.

### Download the dictionary

Grab the latest `JmdictFurigana.txt` from the
[JmdictFurigana releases](https://github.com/Doublevil/JmdictFurigana/releases)
and place it where Neovim's data dir lives. The default expected path is:

- Linux / macOS: `~/.local/share/nvim/JmdictFurigana.txt`
- Windows: `~/AppData/Local/nvim-data/JmdictFurigana.txt`

Example:

```sh
curl -L -o "$HOME/.local/share/nvim/JmdictFurigana.txt" \
  https://github.com/Doublevil/JmdictFurigana/releases/latest/download/JmdictFurigana.txt
```

You can override the path via the `dictionary_path` option.

> **Note**: prior versions used `JmdictFurigana.json`; the plugin now uses the
> line-delimited `.txt` release because it is faster to parse and uses
> significantly less memory.

## Installation

Using `lazy.nvim`:

```lua
{
  "anomalyco/nvim-kanji-to-hiragana",
  config = function()
    require("nvim-kanji-to-hiragana").setup({})
  end,
}
```

## Usage

### Kanji → Hiragana (`<leader>hi`)

- **Normal mode**: place the cursor on a Japanese word and press `<leader>hi`.
  The plugin inserts ` (よみ)` after the word.
- **Visual mode**: select a Japanese phrase and press `<leader>hi`.

If the word has multiple readings (e.g. 今日 → きょう / こんにち), a picker
appears via `vim.ui.select` — choose the desired reading.

### Hiragana → Kanji (`<leader>hk`)

- **Normal mode**: place the cursor on a hiragana word and press `<leader>hk`.
  The plugin prepends the chosen kanji directly in front of the word
  (e.g. `たべる` → `食べるたべる`).
- **Visual mode**: select a hiragana span and press `<leader>hk`.

Most readings have many homophone kanji, so a `vim.ui.select` picker is shown
by default; configure via `on_multiple_kanji`.

## Configuration

```lua
require("nvim-kanji-to-hiragana").setup({
  visual_mode_keymap = "<leader>hi",
  normal_mode_keymap = "<leader>hi",
  visual_mode_keymap_reverse = "<leader>hk",
  normal_mode_keymap_reverse = "<leader>hk",
  keymap_options = { noremap = true, silent = true },

  -- Path to JmdictFurigana.txt
  dictionary_path = vim.fn.stdpath("data") .. "/JmdictFurigana.txt",

  -- URL used by :KanjiToHiraganaDownloadDictionary
  dictionary_url = "https://github.com/Doublevil/JmdictFurigana/releases/latest/download/JmdictFurigana.txt",

  -- Precompiled lookup-index caches (auto-managed, mtime-invalidated)
  cache_path = vim.fn.stdpath("cache") .. "/nvim-kanji-to-hiragana-index.json",
  reverse_cache_path = vim.fn.stdpath("cache") .. "/nvim-kanji-to-hiragana-reverse-index.json",

  -- "select" | "first" | "all"
  on_multiple_readings = "select",
  on_multiple_kanji = "select",

  -- If true, fall back to https://jisho.org HTML scraping when a word is
  -- absent from the local dictionary. Forward (kanji -> hiragana) only;
  -- reverse lookups never consult the web.
  fallback_to_web = false,
  url_template = "https://jisho.org/word/{}",
})
```

## How it works

On the first lookup, the plugin builds the index from `JmdictFurigana.txt` in
a headless Neovim in the background, so you can keep editing, and writes it as
JSON to `cache_path`. Later sessions load the cached index in about 0.1 s. The
cache is invalidated automatically when the source file's mtime is newer.
Caches from earlier versions (`*.lua` in `stdpath("cache")`) are no longer
used and can be deleted.

When the input word is not found directly in the index, the plugin attempts
verb deinflection: it generates candidate dictionary forms covering Ichidan
(る-verb), Godan (all nine columns), irregular する/くる, and compound する
verbs, then retries the index lookup for each candidate. The first hit wins.
Rules are chained, so derived forms that are conjugated again also resolve,
e.g. potential 書けました, passive 書かれた, causative 書かせました and
causative-passive 書かせられる / 書かされる / 書かせれる all resolve to 書く.
The web fallback (if enabled) is only reached if deinflection also fails.

## Commands

- `:KanjiToHiraganaDownloadDictionary` — fetch the latest `JmdictFurigana.txt`
  from `dictionary_url` (default: GitHub releases) into `dictionary_path`, then
  rebuild both indexes in the background. Requires `curl` in `$PATH`.
- `:KanjiToHiraganaRebuildIndex` — delete the forward and reverse caches and
  rebuild both indexes from the source file in the background.

## Limitations

- JmdictFurigana is keyed by dictionary forms. Common verb conjugations
  (Ichidan, Godan, する/くる irregulars, compound する verbs) are automatically
  deinflected before lookup — e.g. pressing `<leader>hi` on 食べた will resolve
  to 食べる's reading. Less common inflected forms or adjective conjugations are
  not deinflected and will miss.
- For words missing from the dataset, enable `fallback_to_web = true` to
  continue using the legacy jisho.org scraper.

## Development

Tests use the Nvim plugin test harness (`:help dev-test-plugin`). `Makefile`
is a copy of `contrib/plugin_test.mk` from the Neovim repository. On first
run, `make test` downloads the harness modules into `.deps/` (gitignored).
Each test runs against a fresh Nvim.

```sh
task test
task test-file -- test/nvim-kanji-to-hiragana_spec.lua
make test NVIM_PRG=/path/to/nvim NVIM_TEST_VERSION=master
```

`NVIM_TEST_VERSION` (default `master`) should match the Nvim under test.
Remove `.deps/` (`task clean`) to download the harness again.
