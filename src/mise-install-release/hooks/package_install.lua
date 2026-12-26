local cmd = require("cmd")
local ir = require("ir")

function PLUGIN:PackageInstall(ctx)
  for _, pkg in ipairs(ctx.packages) do
    local spec = ir.parse_spec(pkg.name)
    local command, env = ir.build_install_command(spec, pkg.version)
    if ctx.dry_run then
      print("would run: " .. command)
    else
      cmd.exec(command, { env = env })
    end
  end
end
