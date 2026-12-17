local assert = require("tests.helpers.assert")
local Logger = require("agentic.utils.logger")

describe("agentic.utils.Logger.record", function()
    --- @type string
    local original_record_file

    before_each(function()
        original_record_file = Logger.record_file
        Logger.record_file = vim.fn.tempname()
    end)

    after_each(function()
        os.remove(Logger.record_file)
        Logger.record_file = original_record_file
    end)

    --- @return table[]
    local function recorded()
        return vim.tbl_map(vim.json.decode, vim.fn.readfile(Logger.record_file))
    end

    it("appends one entry per event, with its fields", function()
        Logger.record("stop_requested", { session = "s-1", cancel_sent = true })
        Logger.record("prompt_answered", { stop_reason = "cancelled" })

        local entries = recorded()
        assert.equal(2, #entries)
        assert.equal("stop_requested", entries[1].event)
        assert.equal("s-1", entries[1].session)
        assert.is_true(entries[1].cancel_sent)
        assert.equal("cancelled", entries[2].stop_reason)
    end)

    it("keeps a value with spaces and newlines on its one line", function()
        Logger.record("prompt_answered", { error = "Internal error: a\nb" })

        local entries = recorded()
        assert.equal(1, #entries)
        assert.equal("Internal error: a\nb", entries[1].error)
    end)
end)
