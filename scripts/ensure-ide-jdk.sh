#!/usr/bin/env bash
# Prints a full JDK (21+, with jlink) for VS Code's Gradle daemon.
#
# The Java extension runs Buildship on its own bundled JRE by default. That JRE
# has no jlink, which AGP needs when it builds core-for-system-modules.jar
# during project import. Set this path in .vscode/settings.json:
#
#   "java.import.gradle.java.home": "<path printed below>"
#
# Usage: scripts/ensure-ide-jdk.sh
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "$root/env.sh"

major_of() {
    local version
    version="$("$1/bin/java" -version 2>&1 | awk -F'"' '/version/ {print $2; exit}')"
    local major="${version%%.*}"
    [[ "$major" == "1" ]] && major="$(printf '%s' "$version" | cut -d. -f2)"
    printf '%s' "$major"
}

candidates=()
[[ -n "${JDTLS_JAVA_HOME:-}" ]] && candidates+=("$JDTLS_JAVA_HOME")
[[ -n "${JAVA_HOME:-}" ]] && candidates+=("$JAVA_HOME")
while IFS= read -r dir; do
    candidates+=("$dir")
done < <(
    {
        ls -d /usr/lib/jvm/* 2>/dev/null || true
        ls -d /Library/Java/JavaVirtualMachines/*/Contents/Home 2>/dev/null || true
    } | awk '!seen[$0]++'
)

best=""
best_major=0
for candidate in "${candidates[@]}"; do
    [[ -x "$candidate/bin/java" && -x "$candidate/bin/jlink" ]] || continue
    major="$(major_of "$candidate")"
    [[ "$major" =~ ^[0-9]+$ ]] || continue
    if (( major >= 21 && major > best_major )); then
        best="$candidate"
        best_major="$major"
    fi
done

if [[ -z "$best" ]]; then
    echo "error: no JDK 21+ with jlink found." >&2
    echo "       Install one (JDK 21 or newer) or set JDTLS_JAVA_HOME=/path/to/jdk." >&2
    exit 1
fi

printf '%s\n' "$(cd "$best" && pwd)"
