local assert = require("tests.helpers.assert")

describe("agentic.theme", function()
    local Theme = require("agentic.theme")

    describe("get_language_from_path", function()
        it("maps .md to 'markdown' (tree-sitter has no 'md' alias)", function()
            assert.equal("markdown", Theme.get_language_from_path("README.md"))
        end)

        it("returns extension as-is when not in lang_map", function()
            assert.equal("lua", Theme.get_language_from_path("init.lua"))
        end)

        it("applies lang_map aliases", function()
            assert.equal("python", Theme.get_language_from_path("a.py"))
            assert.equal("bash", Theme.get_language_from_path("a.sh"))
        end)

        it("returns empty string for path without extension", function()
            assert.equal("", Theme.get_language_from_path("Makefile"))
        end)
    end)

    describe("get_subagent_hl_group", function()
        local palette = {
            Theme.HL_GROUPS.SUBAGENT_RED,
            Theme.HL_GROUPS.SUBAGENT_YELLOW,
            Theme.HL_GROUPS.SUBAGENT_GREEN,
            Theme.HL_GROUPS.SUBAGENT_CYAN,
            Theme.HL_GROUPS.SUBAGENT_BLUE,
            Theme.HL_GROUPS.SUBAGENT_PURPLE,
            Theme.HL_GROUPS.SUBAGENT_ORANGE,
            Theme.HL_GROUPS.SUBAGENT_PINK,
        }

        it("gives an agent type the group its sha256 hash picks", function()
            assert.equal(
                Theme.HL_GROUPS.SUBAGENT_CYAN,
                Theme.get_subagent_hl_group("general-purpose")
            )
            assert.equal(
                Theme.HL_GROUPS.SUBAGENT_PURPLE,
                Theme.get_subagent_hl_group("Explore")
            )
            assert.equal(
                Theme.HL_GROUPS.SUBAGENT_ORANGE,
                Theme.get_subagent_hl_group("Plan")
            )
        end)

        it("gives a named colour's group whatever the agent type", function()
            assert.equal(
                Theme.HL_GROUPS.SUBAGENT_PINK,
                Theme.get_subagent_hl_group("general-purpose", "pink")
            )
            assert.equal(
                Theme.HL_GROUPS.SUBAGENT_PURPLE,
                Theme.get_subagent_hl_group("Explore", "purple")
            )
        end)

        it("accepts only the palette's colour names", function()
            assert.equal("orange", Theme.parse_subagent_color("orange"))
            assert.is_nil(Theme.parse_subagent_color("magenta"))
            assert.is_nil(Theme.parse_subagent_color("Orange"))
            assert.is_nil(Theme.parse_subagent_color(3))
            assert.is_nil(Theme.parse_subagent_color(nil))
        end)

        it("spreads agent types across the palette", function()
            local used = {}
            for i = 1, 64 do
                local group = Theme.get_subagent_hl_group("agent-" .. i)
                assert.is_true(vim.tbl_contains(palette, group))
                used[group] = true
            end

            assert.equal(#palette, vim.tbl_count(used))
        end)

        it("defines every palette group with a foreground", function()
            Theme.setup()

            for _, group in ipairs(palette) do
                local hl = vim.api.nvim_get_hl(0, { name = group })
                assert.is_not_nil(hl.fg)
            end
        end)
    end)
end)
