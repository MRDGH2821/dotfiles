local cmd = require("cmd")
local ir = require("ir")

function PLUGIN:PackageUpgrade(ctx)
  local state = ir.read_state()

  for _, pkg in ipairs(ctx.packages) do
    local spec = ir.parse_spec(pkg.name)
    local installed = state[spec.norm_url]

    if pkg.version and pkg.version ~= "" then
      if pkg.current == pkg.version then
        -- Already on the pinned tag.
      else
        local command, env = ir.build_install_command(spec, pkg.version)
        if ctx.dry_run then
          print("would run: " .. command)
        else
          cmd.exec(command, { env = env })
        end
      end
    elseif installed and installed.key_name and installed.key_name ~= "" then
      local command = 'install-release upgrade -y --pkg "$IR_NAME"'
      local env = { IR_NAME = installed.key_name }
      if ctx.dry_run then
        print("would run: " .. command .. " (" .. installed.key_name .. ")")
      else
        cmd.exec(command, { env = env })
      end
    else
      local command, env = ir.build_install_command(spec, nil)
      if ctx.dry_run then
        print("would run: " .. command)
      else
        cmd.exec(command, { env = env })
      end
    end
  end
end
