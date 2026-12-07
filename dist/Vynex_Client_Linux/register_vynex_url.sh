#!/bin/bash
set -e

mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications"

cat > "$HOME/.local/bin/vynex-url-handler" <<'EOF'
#!/usr/bin/env bash
URL="$1"
[ -z "$URL" ] && exit 0

ACTION="--connect"
if [[ "$URL" == vynex://file-transfer* ]]; then
  ACTION="--file-transfer"
fi

QUERY="${URL#*\?}"
ID=""
TOKEN=""
IT_USER=""
PASSWORD=""

IFS='&' read -ra PAIRS <<< "$QUERY"
for pair in "${PAIRS[@]}"; do
  KEY="${pair%%=*}"
  VAL="${pair#*=}"
  VAL=$(printf '%b' "${VAL//%/\\x}")
  case "$KEY" in
    id) ID="$VAL" ;;
    token) TOKEN="$VAL" ;;
    it_user) IT_USER="$VAL" ;;
    password) PASSWORD="$VAL" ;;
  esac
done

[ -z "$ID" ] && exit 1

BIN=$(command -v vynex || command -v rustdesk || echo "/usr/bin/vynex")
ARGS=("$ACTION" "$ID")
[ -n "$PASSWORD" ] && ARGS+=("--password" "$PASSWORD")
[ -n "$TOKEN" ] && ARGS+=("--token" "$TOKEN")
[ -n "$IT_USER" ] && ARGS+=("--it-user" "$IT_USER")

nohup "$BIN" "${ARGS[@]}" >/dev/null 2>&1 &
EOF
chmod +x "$HOME/.local/bin/vynex-url-handler"

cat > "$HOME/.local/share/applications/vynex-url-handler.desktop" <<EOF
[Desktop Entry]
Name=Vynex URL Handler
Exec=$HOME/.local/bin/vynex-url-handler %u
Type=Application
Terminal=false
MimeType=x-scheme-handler/vynex;
NoDisplay=true
EOF

xdg-mime default vynex-url-handler.desktop x-scheme-handler/vynex
echo "[OK] Da dang ky giao thuc vynex:// cho Linux."

