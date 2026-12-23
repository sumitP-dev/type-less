#!/usr/bin/env bash
# Fails if anything that looks like a real secret is about to be committed.
# Runs as part of `make check` and as a git pre-commit hook (`make hooks`).
#
# Usage: scripts/check-secrets.sh            # scan tracked + staged files
set -euo pipefail

cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

patterns=(
  'gsk_[A-Za-z0-9]{20,}'                          # Groq API keys
  'sk-[A-Za-z0-9_-]{20,}'                         # OpenAI-style keys
  'gh[pousr]_[A-Za-z0-9]{20,}'                    # GitHub tokens
  'AKIA[0-9A-Z]{16}'                              # AWS access key IDs
  'xox[abprs]-[A-Za-z0-9-]{10,}'                  # Slack tokens
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'            # private keys
)
blocked_files='\.(p12|pfx|pem|key|cer|mobileprovision)$|(^|/)\.env|(^|/)history\.json$|\.wav$'

if git rev-parse --git-dir >/dev/null 2>&1; then
  files=$( { git ls-files; git diff --cached --name-only --diff-filter=AM; } | sort -u )
else
  files=$(find . -path ./build -prune -o -type f -print | sed 's|^\./||')
fi

status=0
for file in $files; do
  [ -f "$file" ] || continue
  if printf '%s\n' "$file" | grep -Eq "$blocked_files"; then
    echo "BLOCKED: $file must never be committed (keys, certificates, .env, recordings or history)."
    status=1
    continue
  fi
  case "$file" in Resources/Fonts/*.ttf) continue ;; esac
  for pattern in "${patterns[@]}"; do
    if grep -IEnq -e "$pattern" "$file"; then
      line=$(grep -IEn -e "$pattern" "$file" | head -1 | cut -d: -f1)
      echo "SECRET?: $file:$line looks like a key or token. Remove it before committing."
      status=1
    fi
  done
done

if [ "$status" -eq 0 ]; then echo "Secret scan: clean."; fi
exit "$status"
