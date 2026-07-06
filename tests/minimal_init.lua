-- Minimal init for running the test suite:
--   nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/"
vim.opt.rtp:append(vim.fn.expand("$HOME/.local/share/nvim/lazy/plenary.nvim"))
vim.opt.rtp:append(vim.fn.getcwd())
vim.cmd("runtime plugin/plenary.vim")
