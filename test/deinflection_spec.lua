-- Tests for verb deinflection support.
-- Covers:
--   * deinflect() unit tests (pure function, no index needed)
--   * lookup_kanji_async() integration: conjugated form → dictionary reading
--   * Negative case: form with no deinflection hit still notifies, no callback

local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local h = require('test.helpers')

local function deinflect(word)
  return h.internal(n, 'deinflect', word)
end

--- Defines one test per { word, dictionary form, label } case, asserting
--- that the dictionary form is among the deinflect(word) candidates.
local function candidate_cases(cases)
  for _, c in ipairs(cases) do
    local word, dict, label = c[1], c[2], c[3]
    t.it(word .. ' → ' .. dict .. (label and (' (' .. label .. ')') or ''), function()
      local candidates = deinflect(word)
      t.ok(vim.list_contains(candidates, dict), dict, candidates)
    end)
  end
end

-- ---------------------------------------------------------------------------
-- deinflect() unit tests
-- ---------------------------------------------------------------------------

t.describe('deinflect', function()
  t.before_each(function()
    h.clear(n)
  end)

  t.describe('Ichidan (る-verb) forms', function()
    candidate_cases({
      { '食べた', '食べる', 'past' },
      { '食べて', '食べる', 'te-form' },
      { '食べない', '食べる', 'negative' },
      { '食べます', '食べる', 'polite' },
      { '食べました', '食べる', 'polite past' },
      { '食べません', '食べる', 'polite negative' },
      { '食べなかった', '食べる', 'negative past' },
      { '食べられる', '食べる', 'passive/potential' },
      { '食べさせる', '食べる', 'causative' },
      { '食べさせられる', '食べる', 'causative-passive' },
      { '食べれば', '食べる', 'conditional' },
      { '食べよう', '食べる', 'volitional' },
      { '食べている', '食べる', 'te-iru progressive' },
    })
  end)

  t.describe('Godan (う-verb) forms', function()
    candidate_cases({
      -- く column
      { '書いた', '書く', 'く past' },
      { '書いて', '書く', 'く te-form' },
      { '書かない', '書く', 'く negative' },
      { '書きます', '書く', 'く polite' },
      { '書ける', '書く', 'く potential' },
      { '書こう', '書く', 'く volitional' },
      -- む column
      { '飲んだ', '飲む', 'む past' },
      { '飲んで', '飲む', 'む te-form' },
      { '飲まない', '飲む', 'む negative' },
      { '飲みます', '飲む', 'む polite' },
      -- す column
      { '話した', '話す', 'す past' },
      { '話して', '話す', 'す te-form' },
      { '話します', '話す', 'す polite' },
      { '話せる', '話す', 'す potential' },
      -- る column (Godan る)
      { '走った', '走る', 'る Godan past' },
      { '走って', '走る', 'る Godan te-form' },
      { '走ります', '走る', 'る Godan polite' },
      -- う column
      { '言った', '言う', 'う past' },
      { '言わない', '言う', 'う negative' },
      { '言います', '言う', 'う polite' },
      -- Regression: the す progressive rule used to be "していている"
      { '話している', '話す', 'す progressive' },
      { '話していた', '話す', 'す progressive past' },
    })
  end)

  -- Chained forms: derived stems conjugated further
  t.describe('chained forms', function()
    candidate_cases({
      -- potential
      { '書けました', '書く' },
      { '書けます', '書く' },
      { '書けた', '書く' },
      { '書けない', '書く' },
      -- passive
      { '書かれました', '書く' },
      { '書かれた', '書く' },
      -- causative
      { '書かせました', '書く' },
      { '書かせた', '書く' },
      -- causative-passive
      { '書かせられる', '書く' },
      { '書かされる', '書く' },
      { '書かせれる', '書く' },
      { '書かせられました', '書く' },
      { '飲まされた', '飲む' },
      { '食べさせられました', '食べる' },
      { '食べさせれる', '食べる' },
    })
  end)

  t.describe('Irregular verb forms (する / くる)', function()
    candidate_cases({
      { 'した', 'する' },
      { 'して', 'する' },
      { 'しない', 'する' },
      { 'します', 'する' },
      { 'しました', 'する' },
      { 'きた', 'くる' },
      { 'きて', 'くる' },
      { 'こない', 'くる' },
      { 'きます', 'くる' },
    })
  end)

  t.describe('Compound する verbs', function()
    candidate_cases({
      { '勉強した', '勉強する' },
      { '勉強して', '勉強する' },
      { '勉強しない', '勉強する' },
      { '勉強します', '勉強する' },
    })
  end)

  t.describe('edge cases', function()
    t.it('returns empty list for empty string', function()
      t.eq(0, #deinflect(''))
    end)

    t.it('does not return the original word as a candidate', function()
      -- 食べる is already a dictionary form; deinflect should not echo it.
      t.eq(false, vim.list_contains(deinflect('食べる'), '食べる'))
    end)

    t.it('returns no duplicates', function()
      local c = deinflect('食べた')
      local seen = {}
      for _, v in ipairs(c) do
        t.eq(nil, seen[v], 'duplicate candidate: ' .. v)
        seen[v] = true
      end
    end)
  end)
end)

-- ---------------------------------------------------------------------------
-- lookup_kanji_async integration: conjugated form → dictionary reading
-- ---------------------------------------------------------------------------

t.describe('lookup_kanji_async with deinflection', function()
  local setup = {
    options = { on_multiple_readings = 'first', fallback_to_web = false },
    index = {
      ['食べる'] = { 'たべる' },
      ['書く'] = { 'かく' },
      ['飲む'] = { 'のむ' },
      ['話す'] = { 'はなす' },
      ['走る'] = { 'はしる' },
      ['言う'] = { 'いう' },
      ['する'] = { 'する' },
      ['くる'] = { 'くる' },
      ['来る'] = { 'くる' },
      ['勉強する'] = { 'べんきょうする' },
    },
  }

  local function lookup(word)
    return h.lookup(n, 'lookup_kanji_async', word, setup)
  end

  t.before_each(function()
    h.clear(n)
  end)

  local cases = {
    -- Ichidan
    { '食べた', 'たべる', 'Ichidan past' },
    { '食べて', 'たべる', 'Ichidan te-form' },
    { '食べない', 'たべる', 'Ichidan negative' },
    { '食べます', 'たべる', 'Ichidan polite' },
    { '食べられる', 'たべる', 'Ichidan passive/potential' },
    -- Godan
    { '書いた', 'かく', 'Godan く past' },
    { '書きます', 'かく', 'Godan く polite' },
    { '飲んだ', 'のむ', 'Godan む past' },
    { '話します', 'はなす', 'Godan す polite' },
    { '走った', 'はしる', 'Godan る past' },
    { '言った', 'いう', 'Godan う past' },
    { '話している', 'はなす', 'Godan す progressive' },
    -- Chained
    { '書けました', 'かく', 'potential polite past' },
    { '書かせれる', 'かく', 'colloquial causative-passive' },
    -- Irregular
    { 'した', 'する', 'irregular past' },
    { 'して', 'する', 'irregular te-form' },
    { 'こない', 'くる', 'irregular negative' },
    -- Compound する
    { '勉強した', 'べんきょうする', 'compound する past' },
    { '勉強して', 'べんきょうする', 'compound する te-form' },
  }

  for _, c in ipairs(cases) do
    local word, reading, label = c[1], c[2], c[3]
    t.it(('%s → callback(%s) [%s]'):format(word, reading, label), function()
      t.eq(reading, lookup(word).result)
    end)
  end

  -- Negative: unknown word with no deinflection match → notify, no callback
  t.it('notifies and does not call back when no deinflection hit exists', function()
    local r = lookup('zzz全然不明zzz')
    t.eq(false, r.called)
    t.matches('No reading found', r.notified[#r.notified], true)
  end)
end)
