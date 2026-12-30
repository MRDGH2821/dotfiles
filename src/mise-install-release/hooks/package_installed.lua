local ir = require("ir")

function PLUGIN:PackageInstalled(ctx)
  local entries = ir.read_state()
  local results = {}

  for _, pkg in ipairs(ctx.packages) do
    local spec = ir.parse_spec(pkg.name)
    local installed = ir.find_installed(entries, spec)
    if installed then
      table.insert(results, {
        name = pkg.name,
        state = "installed",
        version = installed.version,
      })
    else
      table.insert(results, {
        name = pkg.name,
        state = "missing",
      })
    end
  end

  return { packages = results }
end
