#!/bin/sh
set -eu

ROOT="$1"
[ -n "$ROOT" ] && [ -d "$ROOT" ] || {
	echo "Usage: $0 <staging-directory>" >&2
	exit 2
}

CR="$(printf '\r')"

find "$ROOT" -type f -exec sh -c '
	cr="$1"
	shift
	for file do
		case "$file" in
			*.sh|*.prop|*.conf|*.list|*.txt|*.json|*.xml|*.html|*.css|*.js|*.mjs|*.md|*.yml|*.yaml|*.toml|*.properties|*.kt|*.kts|*.gradle|*.map|*.svg|*/xcamctl|*/xcam-iso|*/xcamweb|*/xcam-overlay)
				if grep -q "$cr" "$file" 2>/dev/null; then
					tmp="$file.tmp"
					sed "s/$cr\$//" "$file" > "$tmp"
					mv "$tmp" "$file"
					printf "    CRLF->LF: %s\n" "$file"
				fi
				;;
			*)
				# Binary or unknown file types are intentionally left untouched.
				;;
		esac
	done
' sh "$CR" {} +
