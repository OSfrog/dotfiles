-- nvim-treesitter is pinned to its `main` branch, a full rewrite that dropped
-- the old `require("nvim-treesitter.configs").setup { ensure_installed = ... }`
-- API entirely. There is no more automatic parser install or highlight/indent
-- start on setup, so we have to do all three explicitly here.
-- https://github.com/nvim-treesitter/nvim-treesitter (see README "Quickstart")

local M = {}

-- Maps installed parser name -> filetype(s) that should use it. Keep in sync
-- with the parser list below.
local filetypes_by_language = {
  vim = { "vim" },
  vimdoc = { "help" },
  lua = { "lua" },
  html = { "html" },
  css = { "css" },
  javascript = { "javascript", "javascriptreact" },
  typescript = { "typescript" },
  tsx = { "typescriptreact" },
  json = { "json", "jsonc" },
  yaml = { "yaml" },
  toml = { "toml" },
  markdown = { "markdown" },
  bash = { "bash", "sh" },
}

local languages = vim.tbl_keys(filetypes_by_language)

local filetypes = {}
for _, fts in pairs(filetypes_by_language) do
  vim.list_extend(filetypes, fts)
end

function M.setup()
  local ts = require "nvim-treesitter"

  -- Install any parser from `languages` that isn't already present. This is
  -- a no-op for already-installed parsers, and is also re-run by the
  -- `build = ":TSUpdate"` step declared on the plugin spec.
  local installed = ts.get_installed "parsers"
  local missing = vim.tbl_filter(function(lang)
    return not vim.tbl_contains(installed, lang)
  end, languages)

  if #missing > 0 then
    ts.install(missing)
  end

  -- Start highlighting and treesitter-based indentation for buffers whose
  -- filetype has a parser installed above. Neither is enabled by default on
  -- the rewritten plugin.
  vim.api.nvim_create_autocmd("FileType", {
    pattern = filetypes,
    group = vim.api.nvim_create_augroup("configs.treesitter", { clear = true }),
    callback = function()
      vim.treesitter.start()
      vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end,
  })
end

return M
