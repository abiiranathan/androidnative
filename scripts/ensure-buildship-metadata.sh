#!/usr/bin/env bash
# Recreates the local Eclipse/Buildship metadata that VS Code's Java extension
# needs. These files are gitignored, so they can be lost by a clean or an
# accidental delete. Buildship reports "Missing Gradle project configuration
# folder: .settings" until they exist again.
#
# Usage: scripts/ensure-buildship-metadata.sh
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

write_if_missing() {
    local file="$1" content="$2"
    if [[ ! -f "$file" ]]; then
        mkdir -p "$(dirname "$file")"
        printf '%s\n' "$content" > "$file"
        echo "created ${file#"$root"/}"
    fi
}

# Root project: part of its own Gradle build.
write_if_missing "$root/.settings/org.eclipse.buildship.core.prefs" \
    "connection.project.dir=
eclipse.preferences.version=1"

# App subproject: parent directory is the root project.
write_if_missing "$root/app/.settings/org.eclipse.buildship.core.prefs" \
    "connection.project.dir=..
eclipse.preferences.version=1"
