# Merges coding-agent hooks into Claude Code's ~/.claude/settings.json.
# Input: the current settings. $spec[0]: an object of event -> hook groups.
#
# The Apple Claude Code wrapper also writes settings.json, so the file is
# merged rather than owned. Every hook whose command runs tmux-agent-state is
# taken out first, from every event, then the spec's groups are appended. That
# makes the merge idempotent, and a changed spec replaces the old hooks. A group
# left empty by the removal goes too; other groups and hooks are untouched.

def ours: (.command? // "") | test("tmux-agent-state");

($spec[0]) as $add
| .hooks = (
    (.hooks // {})
    | with_entries(
        .value |= map(
          if any(.hooks[]?; ours)
          then (.hooks |= map(select(ours | not)))
               | if (.hooks | length) == 0 then empty else . end
          else .
          end
        )
      )
    | with_entries(select(.value != []))
    | reduce ($add | to_entries[]) as $e (.; .[$e.key] = ((.[$e.key] // []) + $e.value))
  )
