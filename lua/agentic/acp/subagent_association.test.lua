local assert = require("tests.helpers.assert")

describe("agentic.acp.SubagentAssociation", function()
    local SubagentAssociation = require("agentic.acp.subagent_association")

    --- @param description any
    --- @return agentic.acp.SubagentAssociation|nil association
    local function parse_with(description)
        return SubagentAssociation.parse("parent", {
            sessionId = "child",
            description = description,
        })
    end

    it("reads the agent type from the description", function()
        local association = parse_with("Explore")

        assert.equal("Explore", association and association.agent_type)
    end)

    it("has no agent type for an empty or missing description", function()
        local empty = parse_with("")
        local missing = parse_with(nil)

        assert.is_not_nil(empty)
        assert.is_nil(empty and empty.agent_type)
        assert.is_not_nil(missing)
        assert.is_nil(missing and missing.agent_type)
    end)
end)
