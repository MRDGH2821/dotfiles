local cmd = require("cmd")
local ir = require("ir")

function PLUGIN:PackageUpgrade(ctx)
  local entries = ir.read_state()

  for _, pkg in ipairs(ctx.packages) do
    local spec = ir.parse_spec(pkg.name)
    local installed = ir.find_installed(entries, spec)

    if pkg.version and pkg.version ~= "" then
      if pkg.current == pkg.version then
        if installed then
          ir.apply_hold(installed.key_name, spec.hold, installed.hold_update, ctx.dry_run)
        end
      else
        local command, env = ir.build_install_command(spec, pkg.version)
        if ctx.dry_run then
          print("would run: " .. command)
          if spec.hold ~= nil then
            ir.apply_hold(installed and installed.key_name or spec.name or spec.url, spec.hold, nil, true)
          end
        else
          cmd.exec(command, { env = env })
          if spec.hold ~= nil then
            local updated = ir.find_installed(ir.read_state(), spec)
            if updated then
              ir.apply_hold(updated.key_name, spec.hold, updated.hold_update, false)
            end
          end
        end
      end
    elseif installed and installed.key_name and installed.key_name ~= "" then
      ir.apply_hold(installed.key_name, spec.hold, installed.hold_update, ctx.dry_run)
      local is_held = installed.hold_update
      if spec.hold ~= nil then
        is_held = spec.hold
      end
      if not is_held then
        local command = 'install-release upgrade -y "$IR_NAME"'
        if spec.install_method == "package" then
          command = 'install-release upgrade -y --pkg "$IR_NAME"'
        end
        local env = { IR_NAME = installed.key_name }
        if ctx.dry_run then
          print("would run: " .. command .. " (" .. installed.key_name .. ")")
        else
          cmd.exec(command, { env = env })
        end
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
