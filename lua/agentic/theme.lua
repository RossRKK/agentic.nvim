local FileSystem = require("agentic.utils.file_system")

--- @alias agentic.Theme.SpinnerState "generating" | "thinking" | "searching" | "busy"

--- @alias agentic.Theme.SubagentColor "red" | "yellow" | "green" | "cyan" | "blue" | "purple" | "orange" | "pink"

--- @class agentic.Theme
local Theme = {}

Theme.HL_GROUPS = {
    DIFF_DELETE = "AgenticDiffDelete",
    DIFF_ADD = "AgenticDiffAdd",
    DIFF_DELETE_WORD = "AgenticDiffDeleteWord",
    DIFF_ADD_WORD = "AgenticDiffAddWord",
    STATUS_PENDING = "AgenticStatusPending",
    STATUS_COMPLETED = "AgenticStatusCompleted",
    STATUS_FAILED = "AgenticStatusFailed",
    CODE_BLOCK_FENCE = "AgenticCodeBlockFence",
    WIN_BAR_TITLE = "AgenticTitle",

    PERMISSION_BUTTON_ALLOW = "AgenticPermissionButtonAllow",
    PERMISSION_BUTTON_REJECT = "AgenticPermissionButtonReject",
    PERMISSION_BUTTON_INACTIVE = "AgenticPermissionButtonInactive",

    SPINNER_GENERATING = "AgenticSpinnerGenerating",
    SPINNER_THINKING = "AgenticSpinnerThinking",
    SPINNER_SEARCHING = "AgenticSpinnerSearching",
    SPINNER_BUSY = "AgenticSpinnerBusy",
    THINKING = "AgenticThinking",

    SUBAGENT_RED = "AgenticSubagentRed",
    SUBAGENT_YELLOW = "AgenticSubagentYellow",
    SUBAGENT_GREEN = "AgenticSubagentGreen",
    SUBAGENT_CYAN = "AgenticSubagentCyan",
    SUBAGENT_BLUE = "AgenticSubagentBlue",
    SUBAGENT_PURPLE = "AgenticSubagentPurple",
    SUBAGENT_ORANGE = "AgenticSubagentOrange",
    SUBAGENT_PINK = "AgenticSubagentPink",
}

local COLORS = {
    diff_delete_word_bg = "#9a3c3c",
    diff_add_word_bg = "#155729",
    status_pending_bg = "#5f4d8f",
    status_completed_bg = "#2d5a3d",
    status_failed_bg = "#7a2d2d",
    permission_button_inactive_bg = "#3a3a3a",

    title_bg = "#2787b0",
    title_fg = "#000000",

    spinner_generating_fg = "#61afef",
    spinner_thinking_fg = "#c678dd",
    spinner_searching_fg = "#e5c07b",
}

-- stylua: ignore start
-- Foregrounds readable on a dark background; the hash picks by position.
--- @type { color: agentic.Theme.SubagentColor, hl_group: string, fg: string }[]
local SUBAGENT_PALETTE = {
    { color = "red",    hl_group = Theme.HL_GROUPS.SUBAGENT_RED,    fg = "#e06c75" },
    { color = "yellow", hl_group = Theme.HL_GROUPS.SUBAGENT_YELLOW, fg = "#e5c07b" },
    { color = "green",  hl_group = Theme.HL_GROUPS.SUBAGENT_GREEN,  fg = "#98c379" },
    { color = "cyan",   hl_group = Theme.HL_GROUPS.SUBAGENT_CYAN,   fg = "#56b6c2" },
    { color = "blue",   hl_group = Theme.HL_GROUPS.SUBAGENT_BLUE,   fg = "#61afef" },
    { color = "purple", hl_group = Theme.HL_GROUPS.SUBAGENT_PURPLE, fg = "#c678dd" },
    { color = "orange", hl_group = Theme.HL_GROUPS.SUBAGENT_ORANGE, fg = "#d19a66" },
    { color = "pink",   hl_group = Theme.HL_GROUPS.SUBAGENT_PINK,   fg = "#ff87d7" },
}
-- stylua: ignore end

--- A lang map of extension to language identifier for markdown code fences
--- Keep only possible unknown mappings
local lang_map = {
    py = "python",
    rb = "ruby",
    rs = "rust",
    kt = "kotlin",
    htm = "html",
    yml = "yaml",
    sh = "bash",
    typescriptreact = "tsx",
    javascriptreact = "jsx",
    -- tree-sitter markdown parser does not register "md" as alias, fences with "md" are not highlighted
    md = "markdown",
}

local status_hl = {
    pending = Theme.HL_GROUPS.STATUS_PENDING,
    in_progress = Theme.HL_GROUPS.STATUS_PENDING, -- pending and in_progress should look the same, to avoid too many colors, added initially because of Codex, but not limited to it
    completed = Theme.HL_GROUPS.STATUS_COMPLETED,
    failed = Theme.HL_GROUPS.STATUS_FAILED,
}

local spinner_hl = {
    generating = Theme.HL_GROUPS.SPINNER_GENERATING,
    thinking = Theme.HL_GROUPS.SPINNER_THINKING,
    searching = Theme.HL_GROUPS.SPINNER_SEARCHING,
    busy = Theme.HL_GROUPS.SPINNER_BUSY,
}

function Theme.setup()
    -- stylua: ignore start
    local highlights = {
        -- Diff highlights
        { Theme.HL_GROUPS.DIFF_DELETE, { link = "DiffDelete" } },
        { Theme.HL_GROUPS.DIFF_ADD, { link = "DiffAdd" } },
        { Theme.HL_GROUPS.DIFF_DELETE_WORD, { bg = COLORS.diff_delete_word_bg, bold = true } },
        { Theme.HL_GROUPS.DIFF_ADD_WORD, { bg = COLORS.diff_add_word_bg, bold = true } },

        -- Status highlights
        { Theme.HL_GROUPS.STATUS_PENDING, { bg = COLORS.status_pending_bg } },
        { Theme.HL_GROUPS.STATUS_COMPLETED, { bg = COLORS.status_completed_bg } },
        { Theme.HL_GROUPS.STATUS_FAILED, { bg = COLORS.status_failed_bg } },
        { Theme.HL_GROUPS.CODE_BLOCK_FENCE, { link = "Directory" } },

        -- Permission button highlights (bg-based, button-like fill)
        { Theme.HL_GROUPS.PERMISSION_BUTTON_ALLOW, { bg = COLORS.status_completed_bg, bold = true } },
        { Theme.HL_GROUPS.PERMISSION_BUTTON_REJECT, { bg = COLORS.status_failed_bg, bold = true } },
        { Theme.HL_GROUPS.PERMISSION_BUTTON_INACTIVE, { bg = COLORS.permission_button_inactive_bg } },

        -- Title highlight
        { Theme.HL_GROUPS.WIN_BAR_TITLE, { bg = COLORS.title_bg, fg = COLORS.title_fg, bold = true } },

        -- Spinner highlights
        { Theme.HL_GROUPS.SPINNER_GENERATING, { fg = COLORS.spinner_generating_fg, bold = true } },
        { Theme.HL_GROUPS.SPINNER_THINKING, { fg = COLORS.spinner_thinking_fg, bold = true } },
        { Theme.HL_GROUPS.SPINNER_SEARCHING, { fg = COLORS.spinner_searching_fg, bold = true } },
        { Theme.HL_GROUPS.SPINNER_BUSY, { link = "Comment" } },

        -- Thinking block highlight
        { Theme.HL_GROUPS.THINKING, { link = "Comment" } },
    }
    -- stylua: ignore end

    for _, entry in ipairs(SUBAGENT_PALETTE) do
        highlights[#highlights + 1] = { entry.hl_group, { fg = entry.fg } }
    end

    for _, hl in ipairs(highlights) do
        Theme._create_hl_if_not_exists(hl[1], hl[2])
    end
end

---Get language identifier from file path for markdown code fences
--- @param file_path string
--- @return string language
function Theme.get_language_from_path(file_path)
    local ext = FileSystem.get_file_extension(file_path)
    if not ext or ext == "" then
        return ""
    end

    return lang_map[ext] or ext
end

--- @param status string
--- @return string hl_group
function Theme.get_status_hl_group(status)
    return status_hl[status] or "Comment"
end

--- The group of `color`, or with none the one the agent type hashes to, the same in every session.
--- @param agent_type string
--- @param color agentic.Theme.SubagentColor|nil
--- @return string hl_group
function Theme.get_subagent_hl_group(agent_type, color)
    for _, entry in ipairs(SUBAGENT_PALETTE) do
        if entry.color == color then
            return entry.hl_group
        end
    end

    -- The digest's tail keeps Claude Code's built-in general-purpose, Explore and Plan apart.
    local bucket = tonumber(vim.fn.sha256(agent_type):sub(-8), 16)
        % #SUBAGENT_PALETTE
    return SUBAGENT_PALETTE[bucket + 1].hl_group
end

--- @param value any
--- @return agentic.Theme.SubagentColor|nil color nil unless `value` names a palette colour
function Theme.parse_subagent_color(value)
    for _, entry in ipairs(SUBAGENT_PALETTE) do
        if entry.color == value then
            return entry.color
        end
    end
    return nil
end

--- @param state agentic.Theme.SpinnerState
--- @return string hl_group
function Theme.get_spinner_hl_group(state)
    return spinner_hl[state] or Theme.HL_GROUPS.SPINNER_GENERATING
end

--- @private
--- @param group string
--- @param opts table
function Theme._create_hl_if_not_exists(group, opts)
    local hl = vim.api.nvim_get_hl(0, { name = group })
    -- Check if highlight actually exists by checking for specific keys or count
    -- An empty table {} would have next() == nil, but we want to check if it's truly defined
    if vim.tbl_count(hl) > 0 then
        return
    end
    vim.api.nvim_set_hl(0, group, opts)
end

return Theme
