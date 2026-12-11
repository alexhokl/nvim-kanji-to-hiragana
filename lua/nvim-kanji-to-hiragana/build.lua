-- Builds the reading indexes from JmdictFurigana.txt. Pure: no options, no
-- notifications, so it runs both in the editor and in the headless worker
-- (scripts/build_index.lua) that builds the indexes off the main thread.
--
-- The forward index maps text -> { readings }; the reverse index maps
-- reading -> { texts }. Both keep first-seen order and drop duplicates.
local M = {}

M.DIRECTIONS = { forward = true, reverse = true }

-- Returns the index for `direction` ("forward" or "reverse"), or nil and a
-- list of error lines.
function M.build(path, direction)
  if not vim.uv.fs_stat(path) then
    return nil, {
      "Dictionary not found at " .. path,
      "Download JmdictFurigana.txt from",
      "https://github.com/Doublevil/JmdictFurigana/releases",
      "and place it at the path above (or set dictionary_path in setup()).",
    }
  end

  local reverse = direction == "reverse"
  local idx = {}
  local ok, err = pcall(function()
    for raw_line in io.lines(path) do
      local line = raw_line
      -- Strip trailing CR if present (CRLF files).
      if line:sub(-1) == "\r" then line = line:sub(1, -2) end
      local p1 = line:find("|", 1, true)
      if p1 then
        local p2 = line:find("|", p1 + 1, true)
        local text = line:sub(1, p1 - 1)
        local reading = p2 and line:sub(p1 + 1, p2 - 1) or line:sub(p1 + 1)
        if text ~= "" and reading ~= "" then
          local key, value = text, reading
          if reverse then key, value = reading, text end
          local list = idx[key]
          if not list then
            idx[key] = { value }
          else
            local seen = false
            for _, v in ipairs(list) do
              if v == value then seen = true; break end
            end
            if not seen then list[#list + 1] = value end
          end
        end
      end
    end
  end)
  if not ok then
    return nil, { "Failed to read " .. path, tostring(err) }
  end
  return idx
end

-- Writes `idx` as JSON to `path` via a temporary file, so a reader never sees
-- a half-written cache. JSON, not a loadfile-able Lua table: the full forward
-- index has over 200k keys, beyond LuaJIT's 65536 constants per function.
-- Returns true, or false and an error message.
function M.serialize(idx, path)
  local tmp = path .. ".tmp"
  local f, err = io.open(tmp, "wb")
  if not f then return false, tostring(err) end
  f:write(vim.json.encode(idx))
  f:close()
  local ok, rename_err = os.rename(tmp, path)
  if not ok then
    pcall(os.remove, tmp)
    return false, tostring(rename_err)
  end
  return true
end

return M
