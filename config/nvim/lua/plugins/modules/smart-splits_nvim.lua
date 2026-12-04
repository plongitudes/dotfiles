return {
  "mrjones2014/smart-splits.nvim",
  lazy = false,
  enabled = true,
  dependencies = {
    -- v3 core ships no multiplexer support; this is the tmux half. It marks the
    -- pane with @pane-is-vim, which the M-hjkl bindings in tmux.conf branch on.
    { "smart-splits-nvim/backend-tmux", main = "smart-splits-backend-tmux" },
  },
  config = function()
    require("smart-splits").setup({
      mux = {
        backend = "smart-splits-backend-tmux",
        -- nvim also runs outside tmux; don't warn about it on every start
        warn_if_unusable = false,
      },
      -- when swapping buffers, the cursor stays in the current window
      swap = { move_cursor = false },
      -- at the outermost window, stop instead of wrapping to the far side
      move = { at_edge = "stop" },
    })

    -- navigation: Alt+h/j/k/l (matching previous nvim-tmux-navigation bindings).
    -- Insert and terminal mode too: tmux hands these keys to nvim whenever nvim
    -- owns the pane, so an unmapped mode would swallow them.
    local nav_modes = { "n", "i", "t" }
    vim.keymap.set(nav_modes, "<M-h>", require("smart-splits").move_cursor_left)
    vim.keymap.set(nav_modes, "<M-j>", require("smart-splits").move_cursor_down)
    vim.keymap.set(nav_modes, "<M-k>", require("smart-splits").move_cursor_up)
    vim.keymap.set(nav_modes, "<M-l>", require("smart-splits").move_cursor_right)

    -- resize: Ctrl+Arrow (matching your tmux resize bindings)
    vim.keymap.set("n", "<C-Left>", require("smart-splits").resize_left)
    vim.keymap.set("n", "<C-Down>", require("smart-splits").resize_down)
    vim.keymap.set("n", "<C-Up>", require("smart-splits").resize_up)
    vim.keymap.set("n", "<C-Right>", require("smart-splits").resize_right)
  end,
}
