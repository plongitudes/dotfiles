-- Markdown: hard-wrap prose at textwidth, and reflow it as you type.
--
-- `a` in formatoptions reflows Vim's paragraph on each insert, so it is on only while
-- every line of the paragraph under the cursor is prose. <leader>pp (which-key) does
-- the manual reflow; see plongitudes.markdown_reflow.

local reflow = require("plongitudes.markdown_reflow")

local buf = vim.api.nvim_get_current_buf()
local group = vim.api.nvim_create_augroup("markdown_reflow_" .. buf, { clear = true })

vim.api.nvim_create_autocmd({ "InsertEnter", "CursorMovedI" }, {
  group = group,
  buffer = buf,
  callback = function()
    if reflow.paragraph_is_prose() then
      vim.opt_local.formatoptions:append("a")
    else
      vim.opt_local.formatoptions:remove("a")
    end
  end,
})

vim.api.nvim_create_autocmd("InsertLeave", {
  group = group,
  buffer = buf,
  callback = function()
    vim.opt_local.formatoptions:remove("a")
  end,
})
