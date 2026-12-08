# 0002. Tool-call border rendering

- Status: accepted
- Last updated: 2026-12-08
- Related: PR #215, issue #196, issue #211, neovim/neovim#35341

## Context

Border glyphs `╭ │ ╰` delimit each tool-call block. With `wrap=on` (chat needs
it), `inline` virt_text only renders on the first screen line of a buffer line;
soft-wrap continuations have no border, breaking the visual enclosure (see issue
#196).

## Current decision

Render borders via `'statuscolumn'` on the chat window. Statuscolumn evaluates
per screen line including soft-wrap continuations.

`ToolBlockBorder.statuscolumn` is the window-option entry point; glyph selection
lives in `glyph_for_line`, range lookup in `block_range_at_row`
(`NS_TOOL_BLOCKS` range extmark, O(log N)).

- Column setup lives in `WidgetLayout.PANEL_WINDOW_OPTS`, NOT `style="minimal"`
  — `style="minimal"` is forbidden on panel windows (wipes manual folds across
  reopens, see `lua/agentic/ui/AGENTS.md` Traps).
- Window-local. No interference with user statuscolumn plugins.
- No cache. Stateless. Write cost zero.
- A block's own border group lives in a buffer variable keyed by its range
  extmark id (`ToolCallBlocks.set_border_hl_group`). Sub-agent blocks set it
  from `subagent_color`, else a hash of their agent type. The lookup that finds
  the range returns it, so the border keeps no state of its own, and the
  variable dies with the chat buffer.

## Consequences

- O(log N) range-extmark lookup per visible line; redraw cost scales with
  visible lines, not buffer size. No cache, no per-line state.
- User `chat.win_opts.statuscolumn`/`winhighlight` wins via `tbl_deep_extend`.
- Gutter blending lives in `WidgetLayout.CHAT_GUTTER_WINHIGHLIGHT` (column
  groups → `Normal`). Glyph color is a sub-agent block's
  `AgenticSubagent<Colour>` group, else `AgenticCodeBlockFence`; users override
  those groups.
- 1-cell glyph width.

## Rejected / superseded alternatives

| Option                                                                 | Reason rejected                                                                                                                                                                                  |
| ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `virt_text_pos = "overlay"`                                            | Required hardcoded buffer padding for the glyph to overlay onto.                                                                                                                                 |
| `virt_text_pos = "inline"`                                             | Renders only on the first screen line of a buffer line. Soft-wrap continuations have no border.                                                                                                  |
| `virt_text_repeat_linebreak`                                           | `inline` not supported. With `overlay` + `win_col`: needs buffer padding + `breakindent`; same glyph repeats so header lines show `╭─` on continuations. Upstream wontfix (neovim/neovim#35341). |
| Sign column                                                            | No soft-wrap repeat. Conflicts with gitsigns/diagnostics. Per-line sign bookkeeping.                                                                                                             |
| `statuscolumn` + `signcolumn=yes:1` + `winhighlight=SignColumn:Normal` | Intermediate attempt to seam gutter bg. Extra width on some setups. Redundant under `style=minimal`.                                                                                             |
| `'showbreak'`                                                          | Window-wide, can't vary per block.                                                                                                                                                               |
| Lua cache of block ranges                                              | Range extmarks already give O(log N) lookups; a parallel cache adds redundant write cost on every block update without saving reads.                                                             |
| Border group as the range extmark's `number_hl_group`                  | Neovim draws `number_hl_group` on every row of the range, so line numbers and a user statuscolumn inside the block took the colour.                                                              |

## Changelog

| Date       | Change                                                         |
| ---------- | -------------------------------------------------------------- |
| 2025-11-13 | Initial: per-line virt_text extmarks, `overlay`.               |
| 2025-11-13 | Switch to `inline` to drop hardcoded buffer padding.           |
| 2026-04-30 | Replace per-line extmarks with `'statuscolumn'` + range ext.   |
| 2026-12-08 | Per-block border group carried on the range extmark.           |
| 2026-12-08 | Border group moved off `number_hl_group` to a buffer variable. |
