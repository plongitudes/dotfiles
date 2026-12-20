return {
  "WhoIsSethDaniel/mason-tool-installer.nvim",
  dependencies = {
    "mason-org/mason.nvim",
  },
  opts = {
    -- Per-language and per-platform: the list lives in plongitudes/langs.lua.
    ensure_installed = require("plongitudes.langs").tools(),
    auto_update = false,
    run_on_start = true,
  },
}
