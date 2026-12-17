local assert = require("tests.helpers.assert")
local Logger = require("agentic.utils.logger")

describe("agentic.utils.Logger.record", function()
    --- @type string
    local original_file

    before_each(function()
        original_file = Logger.record_file
        Logger.record_file = vim.fn.tempname()
    end)

    after_each(function()
        os.remove(Logger.record_file)
        Logger.record_file = original_file
    end)

    it("appends one line per event, its fields sorted by name", function()
        Logger.record("stop_requested", { session = "s-1", cancel_sent = true })
        Logger.record("prompt_answered", { stop_reason = "cancelled" })

        local lines = vim.fn.readfile(Logger.record_file)
        assert.equal(2, #lines)
        assert.is_true(
            lines[1]:match(" stop_requested cancel_sent=true session=s%-1$")
                ~= nil
        )
        assert.is_true(
            lines[2]:match(" prompt_answered stop_reason=cancelled$") ~= nil
        )
    end)
end)
