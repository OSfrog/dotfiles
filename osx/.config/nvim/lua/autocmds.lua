local autocmd = vim.api.nvim_create_autocmd

-- Auto resize panes when resizing nvim window
autocmd("VimResized", {
  pattern = "*",
  command = "tabdo wincmd =",
})

autocmd("BufReadPost", {
  desc = "Go to last loc when opening a buffer",
  callback = function()
    local mark = vim.api.nvim_buf_get_mark(0, '"')
    local lcount = vim.api.nvim_buf_line_count(0)
    if mark[1] > 0 and mark[1] <= lcount then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

-- prevent comment from being inserted when entering new line in existing comment
autocmd("BufEnter", {
  callback = function()
    -- allow <CR> to continue block comments only
    -- https://stackoverflow.com/questions/10726373/auto-comment-new-line-in-vim-only-for-block-comments
    vim.opt.comments:remove "://"
    vim.opt.comments:remove ":--"
    vim.opt.comments:remove ":#"
    vim.opt.comments:remove ":%"
  end,
})

--Delete [No Name] buffers,
autocmd("BufHidden", {
  callback = function(event)
    if event.file == "" and vim.bo[event.buf].buftype == "" and not vim.bo[event.buf].modified then
      vim.schedule(function()
        pcall(vim.api.nvim_buf_delete, event.buf, {})
      end)
    end
  end,
})

-- Automatically update changed file in Vim
-- Triger `autoread` when files changes on disk
-- https://unix.stackexchange.com/questions/149209/refresh-changed-content-of-file-opened-in-vim/383044#383044
-- https://vi.stackexchange.com/questions/13692/prevent-focusgained-autocmd-running-in-command-line-editing-mode
autocmd({ "FocusGained", "BufEnter", "CursorHold", "CursorHoldI" }, {
  command = [[silent! if mode() != 'c' && !bufexists("[Command Line]") | checktime | endif]],
})

-- Notification after file change
-- https://vi.stackexchange.com/questions/13091/autocmd-event-for-autoread
autocmd("FileChangedShellPost", {
  command = [[echohl WarningMsg | echo "File changed on disk. Buffer reloaded." | echohl None]],
})

-- Highlight on yank
vim.cmd [[
  augroup YankHighlight
    autocmd!
    autocmd TextYankPost * silent! lua vim.highlight.on_yank { higroup='IncSearch', timeout=300 }
  augroup END
]]

-- Set filetype for .env files
vim.cmd [[
  augroup dotenv
    autocmd!
    autocmd BufRead,BufNewFile *.env set filetype=dotenv
  augroup END
]]

-- Open Git file lists from quickfix: <CR> opens the file normally,
-- <leader><CR> opens it in Diffview
autocmd("FileType", {
  pattern = "qf",
  callback = function(event)
    local function get_diffview_target()
      local qf_info = vim.fn.getqflist({ context = 1 })
      if qf_info.context and type(qf_info.context) == "table" and vim.startswith(qf_info.context.type or "", "diffview_git_") then
        local line = vim.fn.line(".")
        local items = vim.fn.getqflist()
        local item = items[line]
        if item and item.valid == 1 then
          local filename = item.filename
          if not filename or filename == "" then
            filename = vim.api.nvim_buf_get_name(item.bufnr)
          end
          if filename and filename ~= "" then
            return filename, qf_info.context.root, qf_info.context.diff_args
          end
        end
      end
      return nil
    end

    local function open_entry()
      vim.cmd("silent! " .. vim.fn.line(".") .. "cc")
    end

    local function open_entry_diff()
      local filename, root, diff_args = get_diffview_target()
      if filename then
        require("configs.diffview_qf").open_file(filename, root, diff_args)
        return
      end
      open_entry()
    end

    vim.keymap.set("n", "<CR>", open_entry, { buffer = event.buf, silent = true, desc = "Open file" })
    vim.keymap.set("n", "<2-LeftMouse>", open_entry, { buffer = event.buf, silent = true, desc = "Open file" })
    vim.keymap.set(
      "n",
      "<leader><CR>",
      open_entry_diff,
      { buffer = event.buf, silent = true, desc = "Open in Diffview" }
    )
  end,
})
