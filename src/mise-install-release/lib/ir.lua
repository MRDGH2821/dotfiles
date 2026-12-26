local file = require("file")
local json = require("json")

local M = {}

function M.normalize_url(url)
  local normalized = (url or ""):lower()
  normalized = normalized:gsub("/+$", "")
  return normalized
end

local function decode_query_value(value)
  return (value:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

function M.parse_spec(raw)
  local target, query = raw:match("^([^?]+)%?(.*)$")
  if not target then
    target = raw
    query = nil
  end

  local url
  if target:match("^https?://") or target:match("^[%w_-]+@") then
    url = target
  else
    url = "https://github.com/" .. target
  end

  local spec = {
    raw = raw,
    url = url,
    norm_url = M.normalize_url(url),
    file = nil,
  }

  if query then
    for pair in query:gmatch("[^&]+") do
      local k, v = pair:match("^([^=]+)=(.*)$")
      if k == "file" and v ~= "" then
        spec.file = decode_query_value(v)
      end
    end
  end

  return spec
end

function M.state_path()
  local xdg = os.getenv("XDG_CONFIG_HOME")
  if xdg and xdg ~= "" then
    return file.join_path(xdg, "install_release", "state.json")
  end
  local home = os.getenv("HOME") or ""
  return file.join_path(home, ".config", "install_release", "state.json")
end

function M.read_state()
  local path = M.state_path()
  if not file.exists(path) then
    return {}
  end

  local content = file.read(path)
  if not content or content == "" then
    return {}
  end

  local decoded = json.decode(content)
  if type(decoded) ~= "table" then
    return {}
  end

  local by_url = {}
  for key, entry in pairs(decoded) do
    if type(entry) == "table" and entry.install_method == "package" and type(entry.url) == "string" then
      local key_name = key:match("#([^#]+)$") or entry.name
      by_url[M.normalize_url(entry.url)] = {
        key_name = key_name,
        version = entry.tag_name or "",
        url = entry.url,
      }
    end
  end

  return by_url
end

function M.build_install_command(spec, version)
  local env = { IR_URL = spec.url }
  local parts = { "install-release get --pkg -y" }

  if spec.file then
    env.IR_FILE = spec.file
    table.insert(parts, '--file "$IR_FILE"')
  end
  if version and version ~= "" then
    env.IR_TAG = version
    table.insert(parts, '--tag "$IR_TAG"')
  end
  table.insert(parts, '"$IR_URL"')

  return table.concat(parts, " "), env
end

return M
