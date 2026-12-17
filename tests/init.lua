-- Mini.test runner with Busted-style emulation
local deps_path = vim.fn.getcwd() .. "/deps"
local mini_path = deps_path .. "/mini.nvim"

-- Bootstrap mini.nvim
if not vim.uv.fs_stat(mini_path) then
    vim.fn.mkdir(deps_path, "p")

    local output = vim.fn.system({
        "git",
        "clone",
        "--depth=1",
        "https://github.com/echasnovski/mini.nvim",
        mini_path,
    })

    if vim.v.shell_error ~= 0 then
        error(
            string.format(
                "Failed to clone mini.nvim (exit code: %d):\n%s",
                vim.v.shell_error,
                output
            )
        )
    end
end

vim.opt.rtp:prepend(mini_path)
vim.opt.rtp:prepend(vim.fn.getcwd())

-- tests.* sit outside lua/; an inherited LUA_PATH without ";;" drops ./?.lua.
local tests_path = vim.fn.getcwd()
    .. "/?.lua;"
    .. vim.fn.getcwd()
    .. "/?/init.lua"
package.path = tests_path .. ";" .. package.path
-- Child nvims build their package.path from LUA_PATH.
vim.env.LUA_PATH = tests_path .. ";;"

local MiniTest = require("mini.test")

-- Keep test runs out of the user's agentic.log: this nvim's stdpath is already
-- fixed, and child nvims take theirs from XDG_STATE_HOME.
local test_state = vim.fn.tempname()
vim.env.XDG_STATE_HOME = test_state
require("agentic.utils.logger").record_file = test_state .. "/agentic.log"
vim.fn.mkdir(test_state, "p")

MiniTest.setup({
    collect = {
        emulate_busted = true,
        find_files = function()
            local files = {}
            -- Co-located unit tests: *.test.lua anywhere in lua/
            vim.list_extend(
                files,
                vim.fn.globpath("lua", "**/*.test.lua", true, true)
            )
            -- Integration tests in tests/: *_test.lua or test_*.lua
            vim.list_extend(
                files,
                vim.fn.globpath("tests", "**/*_test.lua", true, true)
            )
            vim.list_extend(
                files,
                vim.fn.globpath("tests", "**/test_*.lua", true, true)
            )
            return files
        end,
    },
})

require("tests.helpers.deferred_guard").install()
