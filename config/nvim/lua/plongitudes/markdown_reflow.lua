-- Markdown-aware paragraph reflow, shared by the markdown ftplugin and <leader>pp.
--
-- Vim's paragraph is every line up to the next blank line. In markdown that can take
-- in a code fence, a table, a heading or front matter sitting against the prose, so
-- reflow checks each line against the markdown parser before touching it.

local M = {}

local not_prose = {
  fenced_code_block = true,
  indented_code_block = true,
  pipe_table = true,
  html_block = true,
  minus_metadata = true,
  plus_metadata = true,
  atx_heading = true,
  setext_heading = true,
}

-- The block-level node at a position; markdown_inline is an injection, so it is skipped.
local function node_at(row, col)
  local ok, node = pcall(vim.treesitter.get_node, { pos = { row, col }, ignore_injections = true })
  return ok and node or nil
end

local function is_prose_line(lnum)
  local line = vim.api.nvim_buf_get_lines(0, lnum - 1, lnum, false)[1] or ""
  local col = line:find("%S")
  if not col then
    return true
  end
  local node = node_at(lnum - 1, col - 1)
  if not node then
    return false
  end
  while node do
    if not_prose[node:type()] then
      return false
    end
    node = node:parent()
  end
  return true
end

-- Vim's paragraph around the cursor: the lines between the nearest blank lines.
local function paragraph_bounds()
  local first = vim.fn.search([[^\s*$]], "bnW") + 1
  local last = vim.fn.search([[^\s*$]], "nW")
  last = last == 0 and vim.fn.line("$") or last - 1
  return first, last
end

function M.paragraph_is_prose()
  local ok, parser = pcall(vim.treesitter.get_parser, 0)
  if not ok or not parser then
    return false
  end
  parser:parse()
  local first, last = paragraph_bounds()
  for lnum = first, last do
    if not is_prose_line(lnum) then
      return false
    end
  end
  return true
end

-- The prose block under the cursor, as 1-based first and last lines.
local function prose_block_bounds()
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  local line = vim.api.nvim_get_current_line()
  local node = node_at(row, math.max((line:find("%S") or 1) - 1, 0))
  while node and node:type() ~= "paragraph" do
    node = node:parent()
  end
  if not node then
    return nil
  end
  local start_row, _, end_row, end_col = node:range()
  return start_row + 1, end_col == 0 and end_row or end_row + 1
end

function M.reflow()
  if M.paragraph_is_prose() then
    vim.cmd("normal! gwip")
    return
  end
  local first, last = prose_block_bounds()
  if not first then
    return
  end
  local view = vim.fn.winsaveview()
  if first == last then
    vim.cmd(("keepjumps normal! %dGgww"):format(first))
  else
    vim.cmd(("keepjumps normal! %dGgw%dj"):format(first, last - first))
  end
  vim.fn.winrestview(view)
end

return M
