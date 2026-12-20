return {
  "mfussenegger/nvim-dap-python",
  lazy = false,
  enabled = true,
  config = function()
    -- Use Mason's debugpy as the adapter (it has debugpy installed). A venv
    -- puts its interpreter in Scripts\ on Windows and bin/ everywhere else.
    local venv_python = vim.fn.has("win32") == 1 and "/venv/Scripts/python.exe" or "/venv/bin/python"
    local debugpy_python = vim.fn.stdpath("data") .. "/mason/packages/debugpy" .. venv_python

    -- Setup nvim-dap-python with Mason's debugpy
    require("dap-python").setup(debugpy_python, {
      -- Don't include default configurations (we use launch.json instead)
      include_configs = false,
    })

    -- Override the adapter to ensure it uses Mason's debugpy Python
    local dap = require("dap")
    dap.adapters.python = {
      type = "executable",
      command = debugpy_python,
      args = { "-m", "debugpy.adapter" },
    }

    -- This still provides useful commands like:
    -- :DapTestMethod - Debug the test method under cursor
    -- :DapTestClass - Debug the test class under cursor
    -- :DapDebugSelection - Debug selected code
  end,
}
