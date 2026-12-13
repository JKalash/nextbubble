# Source from the test script so descriptor 9 stays open until it exits.
# Xcode serializes cases within one suite, but two invocations can replace
# one another's app mid-gesture. Keep an advisory lock for this simulator.
[[ "$1" =~ ^[0-9a-fA-F-]+$ ]] || { echo "Expected a simulator UDID" >&2; exit 2; }
lock=$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')
exec 9>>"${TMPDIR:-/tmp}/nextbubble-ui-$lock.lock"
python3 - <<'PY'
import fcntl
try:
    fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    raise SystemExit("Another test suite is already running on this simulator")
PY
