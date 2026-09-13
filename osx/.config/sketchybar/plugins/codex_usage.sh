#!/usr/bin/env zsh

# Poll live account usage; Codex handles authentication and credential refresh.
exec python3 "${0:A:h}/codex_usage.py"
