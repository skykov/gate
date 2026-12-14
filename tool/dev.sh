#!/usr/bin/env bash
# Linux development entry point. Local SDK paths remain outside Git.
set -euo pipefail
gate_dev_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "$(uname -s)" != Linux ]]; then
    printf '%s\n' 'This entry point requires Linux or WSL.' >&2
    exit 1
fi
if [[ -f "$gate_dev_root/.toolchains/env.sh" ]]; then
    # shellcheck source=/dev/null
    source "$gate_dev_root/.toolchains/env.sh"
fi
# Keep Windows PATH imports out of this process without changing WSL settings.
IFS=: read -r -a gate_dev_paths <<< "$PATH"
gate_dev_linux_paths=()
for gate_dev_path in "${gate_dev_paths[@]}"; do
    case "$gate_dev_path" in
        /mnt/[a-z]/*|'') ;;
        *) gate_dev_linux_paths+=("$gate_dev_path") ;;
    esac
done
PATH="$(IFS=:; printf '%s' "${gate_dev_linux_paths[*]}")"
export PATH
gate_dev_python="$(command -v python3 || command -v python)"
case "$gate_dev_python" in
    /mnt/[a-z]/*|*.exe|*.bat|*.cmd)
        printf '%s\n' 'Use a Linux Python executable.' >&2
        exit 1
        ;;
esac
exec "$gate_dev_python" "$gate_dev_root/tool/linux_dev.py" "$@"
