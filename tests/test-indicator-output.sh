#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/tests/lib/tmux-test-lib.sh"

trap cleanup_test_server EXIT

setup_test_server "indicator-output"

tmux_cmd set -g status-right '#{agent_limits} #{agent_indicator}'
tmux_cmd run-shell "$ROOT_DIR/agent-indicator.tmux"
status_right=$(tmux_cmd show-option -gqv status-right)
case "$status_right" in
    *agent-limits.sh*indicator.sh*) ;;
    *) fail "status interpolation should include agent limits and indicator: $status_right" ;;
esac

run_state running
indicator_running="$(run_indicator_capture "$PANE")"
assert_non_empty "$indicator_running" "indicator should be non-empty for running state"

run_state off
indicator_off="$(run_indicator_capture "$PANE")"
assert_empty "$indicator_off" "indicator should be empty after off"

pass "indicator output for running/off"

# Exercise the fallback with a private process list, without installing an agent.
mock_dir=$(mktemp -d)
trap 'cleanup_test_server; rm -f "$mock_dir/ps"; rmdir "$mock_dir"' EXIT
cat > "$mock_dir/ps" <<'MOCK'
#!/usr/bin/env bash
if [ "$2" = "$TEST_TTY" ]; then
    printf '%s\n' "$TEST_COMMAND"
fi
MOCK
chmod +x "$mock_dir/ps"
tmux_cmd set-environment -g PATH "$mock_dir:$PATH"
tmux_cmd set-environment -g TEST_TTY "$(basename "$(tmux_cmd display-message -p -t "$PANE" '#{pane_tty}')")"
tmux_cmd set -g @agent-indicator-icons 'rovo=R,codex=C,default=?'

check_process() {
    tmux_cmd set-environment -g TEST_COMMAND "$1"
    local output
    output="$(run_indicator_capture "$PANE")"
    [ "$output" = "$2" ] || fail "$1: expected '$2', got '$output'"
}

check_process 'codex' C
check_process '/usr/local/bin/rovo' R
check_process 'rovo --restore' R
check_process 'rovodev run' R
check_process '/opt/rovo/current/atlassian_cli_rovodev run --restore' R
check_process 'acli rovodev run' R
check_process 'acli jira issue list' ''
check_process 'rovo auth login' ''
check_process 'acli rovodev auth login' ''
check_process 'echo rovo run' ''
check_process 'rovo runbook' ''
check_process 'rovo-helper run' ''
check_process '/opt/rovo/current/atlassian_cli_rovodev doctor' ''

other_tty=$(tmux_cmd split-window -d -P -F '#{pane_tty}')
tmux_cmd set-environment -g TEST_TTY "$(basename "$other_tty")"
check_process 'rovo run' R
tmux_cmd set -g @agent-indicator-processes 'codex'
check_process 'rovo run' ''

pass "Rovo process fallback in current and other panes"
