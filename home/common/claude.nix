# Claude Code hooks for the coding-agent state glyph in tmux and its sounds
# (bin/tmux-agent-state, config/agent-alerts/sounds.conf).
#
# ~/.claude/settings.json is also written by the Apple Claude Code wrapper, so
# home-manager cannot own it. Each switch merges these hooks into whatever the
# file holds instead (config/claude/merge-agent-hooks.jq), which also restores
# them if the wrapper drops them. A settings.json that does not parse is left
# alone, with a warning.
{
  pkgs,
  lib,
  ...
}: let
  state = ''"$HOME/.dotfiles/bin/tmux-agent-state"'';
  group = matcher: args:
    lib.optionalAttrs (matcher != null) {inherit matcher;}
    // {
      hooks = [
        {
          type = "command";
          command = "${state} ${args}";
          timeout = 5;
        }
      ];
    };

  agentHooks = {
    UserPromptSubmit = [(group null "working")];
    PostToolUse = [(group null "working")];
    PostToolUseFailure = [(group null "working")];
    PreToolUse = [(group "AskUserQuestion" "question --sound")];
    Notification = [
      (group "permission_prompt" "permission --sound")
      (group "elicitation_dialog" "question --sound")
    ];
    Stop = [(group null "done --sound")];
    StopFailure = [(group null "error --sound")];
    SessionEnd = [(group null "clear")];
  };

  spec = pkgs.writeText "claude-agent-hooks.json" (builtins.toJSON agentHooks);
  jq = "${pkgs.jq}/bin/jq";
in {
  home.activation.claudeAgentHooks = lib.hm.dag.entryAfter ["writeBoundary"] ''
    settings="$HOME/.claude/settings.json"
    tmp=$(mktemp)
    if [ -e "$settings" ]; then
      merged=$(${jq} --slurpfile spec ${spec} -f ${../../config/claude/merge-agent-hooks.jq} "$settings" > "$tmp" && echo ok)
    else
      merged=$(echo '{}' | ${jq} --slurpfile spec ${spec} -f ${../../config/claude/merge-agent-hooks.jq} > "$tmp" && echo ok)
    fi
    if [ "$merged" != ok ]; then
      warnEcho "Claude agent hooks: $settings does not parse; left unchanged."
    elif ! cmp -s "$tmp" "$settings"; then
      verboseEcho "Claude agent hooks: merging into $settings"
      run mkdir -p "$HOME/.claude"
      run install -m 600 "$tmp" "$settings"
    fi
    rm -f "$tmp"
  '';
}
