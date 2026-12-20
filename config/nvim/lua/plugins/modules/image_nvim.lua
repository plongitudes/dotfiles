return {
  "3rd/image.nvim",
  cond = not vim.g.neovide,
  ft = { "markdown", "python" },
  -- Don't build the plugin's rockspec. Its one rock (magick) is only used by
  -- the `magick_rock` processor; the default `magick_cli` shells out to the
  -- ImageMagick CLI instead. Left on, lazy needs luarocks + Lua 5.1, and on a
  -- machine without them tries to compile Lua itself (hererocks), which fails
  -- without readline headers and then errors on every startup.
  build = false,
  opts = {
    backend = "kitty", -- Ghostty uses Kitty protocol
    integrations = {
      markdown = { enabled = false },
    },
    max_width = 100,
    max_height = 30,
    window_overlap_clear_enabled = true,
  },
}
