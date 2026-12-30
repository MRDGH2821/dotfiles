local cmd = require("cmd")
local file = require("file")
local json = require("json")

local M = {}

function M.os_type()
  if RUNTIME and type(RUNTIME.osType) == "string" then
    return RUNTIME.osType:lower()
  end
  return "linux"
end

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

local function parse_bool(key, value)
  local v = value:lower()
  if v == "true" or v == "1" then
    return true
  elseif v == "false" or v == "0" then
    return false
  end
  error("invalid value for option '" .. key .. "': " .. tostring(value) .. " (expected true/false)")
end

local function strip_inline_tag(body)
  -- Strip trailing :tag only when it does not look like a port before a path.
  local base = body:match("^(.+):[^/:]+$")
  return base or body
end

local function state_match_url(url)
  local mise_body = url:match("^mise@(.+)$")
  if mise_body then
    return "mise:" .. strip_inline_tag(mise_body):lower(), false
  end

  local docker_body = url:match("^docker@(.+)$")
  if docker_body then
    local image = strip_inline_tag(docker_body)
    if not image:find("/", 1, true) then
      image = "library/" .. image
    end
    return "docker:" .. image:lower(), false
  end

  return M.normalize_url(url), true
end

function M.parse_spec(raw)
  local target, query = raw:match("^([^?]+)%?(.*)$")
  if not target then
    target = raw
    query = nil
  end

  local url
  local is_docker = false
  local is_mise = false
  if target:match("^docker@") then
    url = target
    is_docker = true
  elseif target:match("^mise@") then
    url = target
    is_mise = true
  elseif target:match("^https?://") or target:match("^[%w_-]+@") then
    url = target
  else
    url = "https://github.com/" .. target
  end

  local os_type = M.os_type()
  local default_method = "package"
  if os_type == "darwin" or is_docker then
    default_method = "binary"
  end

  local match_url, is_git = state_match_url(url)
  local spec = {
    raw = raw,
    url = url,
    norm_url = M.normalize_url(url),
    match_url = match_url,
    is_git = is_git,
    is_docker = is_docker,
    is_mise = is_mise,
    install_method = default_method,
    file = nil,
    name = nil,
    hold = nil,
    docker_opts = nil,
  }

  if query and query ~= "" then
    for pair in query:gmatch("[^&]+") do
      local k, v = pair:match("^([^=]+)=(.*)$")
      if not k then
        error("invalid query option '" .. pair .. "' in '" .. raw .. "' (expected key=value)")
      end
      local dk = decode_query_value(k)
      local dv = decode_query_value(v)
      if dk == "type" then
        local t = dv:lower()
        if t == "pkg" or t == "package" then
          spec.install_method = "package"
        elseif t == "binary" or t == "bin" then
          spec.install_method = "binary"
        else
          error("invalid type '" .. dv .. "' in '" .. raw .. "' (expected pkg or binary)")
        end
      elseif dk == "file" then
        if dv ~= "" then
          spec.file = dv
        end
      elseif dk == "name" then
        if dv ~= "" then
          spec.name = dv
        end
      elseif dk == "hold" then
        spec.hold = parse_bool("hold", dv)
      elseif dk == "docker_opts" then
        if dv ~= "" then
          spec.docker_opts = dv
        end
      else
        error("unknown option '" .. dk .. "' in '" .. raw .. "'")
      end
    end
  end

  if spec.install_method == "package" then
    if os_type == "darwin" then
      error("type=pkg is not supported by install-release on macOS for '" .. raw .. "' (use ?type=binary)")
    end
    if is_docker then
      error("type=pkg is not supported for docker@ target '" .. raw .. "' (use ?type=binary)")
    end
  end

  if spec.docker_opts and not is_docker then
    error("docker_opts is only valid for docker@ targets: '" .. raw .. "'")
  end

  return spec
end

function M.state_path()
  local home = os.getenv("HOME") or ""
  if M.os_type() == "darwin" then
    return file.join_path(home, "Library", ".config", "install_release", "state.json")
  end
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

  local entries = {}
  for key, entry in pairs(decoded) do
    if type(entry) == "table" then
      local key_url, key_name = key:match("^(.*)#([^#]+)$")
      if not key_url then
        key_url = entry.url or ""
        key_name = entry.name
      end
      table.insert(entries, {
        key = key,
        key_url = key_url,
        norm_key_url = M.normalize_url(key_url),
        key_name = key_name,
        entry_url = entry.url or "",
        norm_entry_url = M.normalize_url(entry.url or ""),
        version = entry.tag_name or "",
        install_method = entry.install_method or "binary",
        hold_update = entry.hold_update == true,
      })
    end
  end

  return entries
end

function M.find_installed(entries, spec)
  for _, entry in ipairs(entries) do
    local url_ok = entry.norm_key_url == spec.match_url
    if not url_ok and spec.is_git then
      url_ok = entry.norm_entry_url == spec.match_url
    end

    if url_ok and entry.install_method == spec.install_method then
      if not spec.name then
        return entry
      elseif spec.is_git then
        if entry.key_name and entry.key_name:lower() == spec.name:lower() then
          return entry
        end
      elseif entry.key_name == spec.name then
        return entry
      end
    end
  end
  return nil
end

function M.build_install_command(spec, version)
  local env = { IR_URL = spec.url }
  local parts = { "install-release get" }

  if spec.install_method == "package" then
    table.insert(parts, "--pkg")
  end
  table.insert(parts, "-y")

  if spec.file then
    env.IR_FILE = spec.file
    table.insert(parts, '--file="$IR_FILE"')
  end
  if spec.name then
    env.IR_NAME = spec.name
    table.insert(parts, '--name="$IR_NAME"')
  end
  if version and version ~= "" then
    env.IR_TAG = version
    table.insert(parts, '--tag="$IR_TAG"')
  end
  if spec.docker_opts then
    env.IR_DOCKER_OPTS = spec.docker_opts
    table.insert(parts, '--docker-opts="$IR_DOCKER_OPTS"')
  end
  table.insert(parts, '"$IR_URL"')

  return table.concat(parts, " "), env
end

function M.apply_hold(key_name, desired_hold, current_hold, dry_run)
  if desired_hold == nil or desired_hold == current_hold then
    return
  end
  if not key_name or key_name == "" then
    return
  end

  local env = { IR_NAME = key_name }
  local command = 'install-release hold "$IR_NAME"'
  if not desired_hold then
    command = 'install-release hold --unset "$IR_NAME"'
  end

  if dry_run then
    print("would run: " .. command .. " (" .. key_name .. ")")
  else
    cmd.exec(command, { env = env })
  end
end

return M
