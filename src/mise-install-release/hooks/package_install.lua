local cmd = require("cmd")
local ir = require("ir")

function PLUGIN:PackageInstall(ctx)
  for _, pkg in ipairs(ctx.packages) do
    local spec = ir.parse_spec(pkg.name)
    local command, env = ir.build_install_command(spec, pkg.version)
    if ctx.dry_run then
      print("would run: " .. command)
      if spec.hold ~= nil then
        ir.apply_hold(spec.name or spec.url, spec.hold, nil, true)
      end
    else
      cmd.exec(command, { env = env })
      if spec.hold ~= nil then
        local installed = ir.find_installed(ir.read_state(), spec)
        if installed then
          ir.apply_hold(installed.key_name, spec.hold, installed.hold_update, false)
        end
      end
    end
  end
end
