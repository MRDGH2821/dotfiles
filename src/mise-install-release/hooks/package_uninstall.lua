local cmd = require("cmd")
local ir = require("ir")

function PLUGIN:PackageUninstall(ctx)
  local entries = ir.read_state()

  for _, pkg in ipairs(ctx.packages) do
    local spec = ir.parse_spec(pkg.name)
    local installed = ir.find_installed(entries, spec)
    if installed and installed.key_name and installed.key_name ~= "" then
      local command = 'install-release rm "$IR_NAME"'
      local env = { IR_NAME = installed.key_name }
      if ctx.dry_run then
        print("would run: " .. command .. " (" .. installed.key_name .. ")")
      else
        cmd.exec(command, { env = env })
      end
    end
  end
end
