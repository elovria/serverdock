#!/usr/bin/env bash
# Run from a freshly unpacked bundle inside the CI runner's private Xvfb display.
set -euo pipefail
export GDK_BACKEND=x11 GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1
"${1:-./ServerDock/ServerDock}" --demo &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
for ((attempt=0; attempt<35; attempt++)); do
    kill -0 "$pid"
    if window=$(xdotool search --onlyvisible --name '^ServerDock$' | head -1) && [[ -n $window ]]; then
        # An empty web view is still a window. Wait for actual interface pixels.
        colors=$(import -window "$window" -format '%k' info: || echo 0)
        if [[ $colors =~ ^[0-9]+$ ]] && (( colors > 150 )); then
            echo "Rendered the ServerDock demo on Linux ($colors colors)"
            exit 0
        fi
    fi
    sleep 1
done
echo "ServerDock did not finish rendering" >&2
exit 1
