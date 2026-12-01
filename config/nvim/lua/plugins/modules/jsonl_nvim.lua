return {
  "kristoferssolo/jsonl.nvim",
  dependencies = { "nvim-treesitter/nvim-treesitter" },
  -- Filetype detection has to exist before `ft` can trigger the lazy load; the
  -- plugin's own ftdetect/ isn't on the runtimepath until it loads.
  init = function()
    local bigfile_size = 1.5 * 1024 * 1024
    local function jsonl_unless_huge(path)
      return vim.fn.getfsize(path) <= bigfile_size and "jsonl" or nil
    end
    local pattern = {}
    for _, ext in ipairs({ "jsonl", "jsonlines", "ndjson" }) do
      pattern[".*%." .. ext] = { jsonl_unless_huge, { priority = 10 } }
    end
    vim.filetype.add({
      pattern = pattern,
      extension = {
        jsonl = "jsonl",
        jsonlines = "jsonl",
        ndjson = "jsonl",
      },
    })
  end,
  -- `cmd` rather than ft = "json": :JSONLConvert still works from a .json
  -- buffer without loading the plugin for every JSON file. The <leader>jc
  -- keymap lives in which-key_nvim.lua.
  ft = "jsonl",
  cmd = "JSONLConvert",
  opts = {
    -- Pretty-print the .json array that :JSONLConvert generates (JSONL output
    -- is never formatted). jq comes from home-manager; it must be >= 1.7,
    -- since older versions rewrite large integers as floats.
    json_formatter = function(bufnr)
      local jq = vim.fn.exepath("jq")
      if jq == "" then
        return
      end
      local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
      local stdin = table.concat(lines, "\n")
      local result = vim.system({ jq, "--indent", "2", "." }, { stdin = stdin, text = true }):wait()
      if result.code ~= 0 then
        return
      end
      local formatted = vim.split(vim.trim(result.stdout), "\n", { plain = true })
      vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, formatted)
    end,
  },
  config = function(_, opts)
    require("jsonl").setup(opts)
    -- The jsonl parser is only known to nvim-treesitter once setup() above has
    -- registered it, so it's installed here rather than from the list in
    -- nvim-treesitter.lua. No-op when already installed.
    require("nvim-treesitter").install({ "jsonl" })
  end,
}
