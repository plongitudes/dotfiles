-- Per-language editor tooling, in one place. Each entry says what a language
-- needs installed (mason tools, treesitter parsers) and which LSP servers to
-- enable for which filetypes. The consumers read it instead of keeping their
-- own lists:
--   mason-tool-installer_nvim.lua  -> M.tools()
--   nvim-treesitter.lua            -> M.parsers()
--   nvim-lspconfig.lua             -> M.servers()
--   nvim-lint.lua                  -> M.wants()
--
-- Which languages a machine sets up is chosen in ~/.config/dotfiles/nvim-langs
-- (one name per line; bootstrap.sh writes it from a menu). No file means every
-- language, so a machine that never ran the menu behaves as it always did.
local M = {}

-- Menu order.
M.names = { "python", "lua", "shell", "ruby", "nix", "swift" }

-- Things a language needs that nothing here installs; bootstrap.sh prints them
-- above the menu.
M.notes = {
  python = "inline notebook images (molten + image.nvim) need ImageMagick on PATH",
}

-- `mason` lists a language's tools by their mason package name. `lsp` maps an
-- LSP config name (see nvim-lspconfig.lua) to the tool that is its binary.
local registry = {
  python = {
    ft = { "python" },
    mason = { "basedpyright", "ruff", "debugpy" },
    parsers = { "python" },
    lsp = { basedpyright = "basedpyright", ruff = "ruff" },
  },
  lua = {
    ft = { "lua" },
    mason = { "lua-language-server", "stylua", "selene", "local-lua-debugger-vscode" },
    parsers = { "lua" },
    lsp = { lua_ls = "lua-language-server" },
  },
  -- zsh is excluded from ft: bashls parses with a bash grammar and reports
  -- zsh-only syntax as errors.
  shell = {
    ft = { "sh", "bash" },
    mason = { "bash-language-server", "beautysh", "shellcheck" },
    parsers = { "bash" },
    lsp = { bashls = "bash-language-server" },
  },
  ruby = {
    ft = { "ruby" },
    mason = { "rubocop" },
    parsers = { "ruby" },
  },
  nix = {
    ft = { "nix" },
    mason = { "nil", "alejandra" },
    parsers = { "nix" },
    lsp = { nil_ls = "nil" },
  },
  swift = {
    ft = { "swift" },
    mason = { "swiftformat", "swiftlint" },
  },
}

-- Parsers that belong to no single language; always installed.
local base_parsers = {
  "html",
  "javascript",
  "json",
  "markdown",
  "markdown_inline",
  "query",
  "regex",
  "sql",
  "vim",
  "vimdoc",
}

-- Tools that Nix provides on a platform instead of mason, keyed
-- "<sysname>_<machine>" from uname. Mason leaves them out; everything else
-- (LSP, lint, format) finds the Nix binary on $PATH and carries on as usual.
-- The value is why mason isn't the source there.
local from_nix = {
  -- Raspberry Pi OS: installed by home/raspios.nix; keep the two in step.
  linux_aarch64 = {
    selene = "mason registry has no linux arm64 binary",
    ["nil"] = "mason builds it with cargo: too slow on a Pi",
    alejandra = "mason builds it with cargo: too slow on a Pi",
  },
}

local function platform()
  local u = vim.uv.os_uname()
  return (u.sysname .. "_" .. u.machine):lower()
end

local function selection_file()
  return (vim.env.XDG_CONFIG_HOME or vim.fn.expand("~/.config")) .. "/dotfiles/nvim-langs"
end

-- Languages this machine sets up, in menu order.
function M.selected()
  local f = io.open(selection_file())
  if not f then
    return M.names
  end
  local chosen = {}
  for line in f:lines() do
    chosen[vim.trim(line)] = true
  end
  f:close()
  return vim.tbl_filter(function(name)
    return chosen[name]
  end, M.names)
end

-- Mason tools to install: selected languages, minus what Nix provides here.
-- `plat` overrides the detected platform (for checking another machine's list).
function M.tools(plat)
  local skipped = from_nix[plat or platform()] or {}
  local out = {}
  for _, name in ipairs(M.selected()) do
    for _, tool in ipairs(registry[name].mason) do
      if not skipped[tool] then
        out[#out + 1] = tool
      end
    end
  end
  return out
end

-- Treesitter parsers to install: the base set plus selected languages.
function M.parsers()
  local out = vim.list_extend({}, base_parsers)
  for _, name in ipairs(M.selected()) do
    vim.list_extend(out, registry[name].parsers or {})
  end
  return out
end

-- True unless `tool` belongs to a language this machine doesn't set up.
-- Names the registry doesn't know (e.g. the `zsh` linter) are always wanted.
-- Deliberately independent of where the binary comes from (mason or Nix).
function M.wants(tool)
  local selected = M.selected()
  for name, lang in pairs(registry) do
    if vim.list_contains(lang.mason, tool) then
      return vim.list_contains(selected, name)
    end
  end
  return true
end

-- LSP servers to enable, as { name = <lsp config>, ft = <filetypes> }.
function M.servers()
  local out = {}
  for _, name in ipairs(M.selected()) do
    for server in pairs(registry[name].lsp or {}) do
      out[#out + 1] = { name = server, ft = registry[name].ft }
    end
  end
  return out
end

return M
