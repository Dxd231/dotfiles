#!/bin/sh
# Character chat (chat/shell.qml, its own Quickshell instance, apart from the main shell).
#   run.sh [toggle]  show/hide the chat, starting the instance (shown) if it isn't running
#   run.sh open      show it (starting the instance if needed)
#   run.sh close     hide it
#   run.sh start     start the instance hidden (no-op if running)
#   run.sh quit      stop the instance
cfg="$HOME/.config/quickshell/chat/shell.qml"
cmd="${1:-toggle}"

ipc() { qs ipc -p "$cfg" call chat "$@" >/dev/null 2>&1; }

# one launch at a time, so two quick presses don't start two instances
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/qs-chat-run.lock"
flock 9

if ipc state; then
    case "$cmd" in
        toggle|open|close) ipc "$cmd" ;;
        start) ;;
        quit) qs kill -p "$cfg" >/dev/null 2>&1 ;;
        *) echo "usage: run.sh [toggle|open|close|start|quit]" >&2; exit 2 ;;
    esac
    exit 0
fi

case "$cmd" in
    toggle|open|start) ;;
    *) exit 0 ;; # nothing running to close or quit
esac
# 9>&-: the instance must not inherit the lock, or every later run.sh waits on it forever
setsid -f qs -n -p "$cfg" >/dev/null 2>&1 9>&-
[ "$cmd" = start ] && exit 0
# show it once its IPC answers (a few seconds at most)
i=0
while [ $i -lt 50 ]; do
    ipc open && exit 0
    sleep 0.1
    i=$((i + 1))
done
echo "chat instance did not come up" >&2
exit 1
