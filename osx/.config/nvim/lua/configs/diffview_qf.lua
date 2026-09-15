local M = {}

--- Opens a file in Diffview, focusing on the specified file
---@param filepath string
---@param root? string
---@param diff_args? string[]
function M.open_file(filepath, root, diff_args)
  local ok, diffview = pcall(require, "diffview")
  if not ok then
    -- Try loading via lazy.nvim if not yet loaded
    pcall(require("lazy").load, { plugins = { "diffview.nvim" } })
    ok, diffview = pcall(require, "diffview")
    if not ok then
      vim.notify("diffview.nvim is not installed", vim.log.levels.ERROR)
      return
    end
  end

  local lib = require "diffview.lib"
  local current_view = lib.get_current_view()
  if current_view then
    diffview.close()
  end

  local target = filepath
  if root and vim.startswith(filepath, root .. "/") then
    target = filepath:sub(#root + 2)
  end

  local args = vim.deepcopy(diff_args or {})
  args[#args + 1] = "--selected-file=" .. target
  diffview.open(args)
end

local function get_git_root()
  local root_result = vim.system({ "git", "rev-parse", "--show-toplevel" }, { text = true }):wait()
  if root_result.code ~= 0 then
    vim.notify("Not inside a Git repository", vim.log.levels.ERROR)
    return nil
  end

  return vim.trim(root_result.stdout)
end

local function get_default_branch(root)
  local branch_result = vim
    .system({ "git", "symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD" }, { cwd = root })
    :wait()
  if branch_result.code ~= 0 then
    vim.notify("Unable to determine the default branch from origin/HEAD", vim.log.levels.ERROR)
    return nil
  end

  return vim.trim(branch_result.stdout)
end

local function open_quickfix(root, title, context, commands)
  local files = {}

  for _, command in ipairs(commands) do
    local result = vim.system(command, { cwd = root }):wait()
    if result.code ~= 0 then
      vim.notify(vim.trim(result.stderr or "Failed to list Git changes"), vim.log.levels.ERROR)
      return
    end

    for _, file in ipairs(vim.split(result.stdout or "", "\0", { plain = true, trimempty = true })) do
      files[file] = true
    end
  end

  local items = {}
  for file in vim.spairs(files) do
    items[#items + 1] = {
      filename = root .. "/" .. file,
      lnum = 1,
    }
  end

  if #items == 0 then
    vim.notify("No " .. title:lower(), vim.log.levels.INFO)
    return
  end

  vim.fn.setqflist({}, " ", {
    title = title,
    context = context,
    items = items,
  })

  vim.cmd.copen()
end

--- Opens a quickfix list with unstaged Git files
function M.open()
  local root = get_git_root()
  if not root then
    return
  end

  open_quickfix(root, "Unstaged Git files", { type = "diffview_git_unstaged", root = root }, {
    { "git", "diff", "--name-only", "--diff-filter=ACMRTUXB", "-z" },
    { "git", "ls-files", "--others", "--exclude-standard", "-z" },
  })
end

--- Opens a quickfix list with files changed on the current branch since the default branch
function M.open_branch()
  local root = get_git_root()
  if not root then
    return
  end

  local default_branch = get_default_branch(root)
  if not default_branch then
    return
  end

  local diff_args = { default_branch .. "...HEAD" }
  open_quickfix(root, "Current branch changes vs " .. default_branch, {
    type = "diffview_git_branch",
    root = root,
    diff_args = diff_args,
  }, {
    { "git", "diff", "--name-only", "--diff-filter=ACMRTUXB", "-z", diff_args[1] },
  })
end

return M
