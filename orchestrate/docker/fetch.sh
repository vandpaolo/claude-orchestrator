#!/usr/bin/env bash
# Download one https URL into the run's data/ folder, from a throwaway container.
# Only public internet addresses: every hop (redirects too) is resolved here,
# checked, and pinned, so a page cannot steer it into the local network.
# A PDF also gets <name>.txt (pdftotext in orch-py:cpu, no network).
# Nothing downloaded is ever run on the host.
# Usage: bash ~/.claude/skills/orchestrate/docker/fetch.sh <https-url> <name>
# Exit: 0 saved; 1 download failed; 2 refused.
set -euo pipefail
. "$(dirname "$(realpath "$0")")/lib.sh"
CURL_IMAGE=curlimages/curl:8.24.0
MAX_HOPS=5

[ $# -eq 2 ] || die 2 "usage: fetch.sh <https-url> <name>"
url=$1; name=$2
[[ "$name" =~ ^[A-Za-z0-9_-][A-Za-z0-9._-]{0,79}$ ]] || die 2 "name may only use letters, digits and . _ - (max 80, no leading dot)"
resolve_run
mkdir -p "$run/data" "$run/logs"
out="$run/data/$name"
[ ! -e "$out" ] && [ ! -e "$out.txt" ] || die 2 "data/$name already exists, pick another name"

# Prints "host port ip" for an https URL whose host resolves only to public addresses.
# Exit 2 = not allowed, 4 = cannot resolve.
check_url() {
  python3 -I - "$1" <<'EOF'
import ipaddress, socket, sys, urllib.parse
try:
    u = urllib.parse.urlsplit(sys.argv[1])
    port = u.port or 443
except ValueError:
    sys.exit(2)
if u.scheme != "https" or not u.hostname or u.username or u.password:
    sys.exit(2)
try:
    infos = socket.getaddrinfo(u.hostname, port, proto=socket.IPPROTO_TCP)
except OSError:
    sys.exit(4)
ips = sorted({i[4][0] for i in infos}, key=lambda a: ":" in a)
if not ips or not all(ipaddress.ip_address(a).is_global for a in ips):
    sys.exit(2)
print(u.hostname, port, f"[{ips[0]}]" if ":" in ips[0] else ips[0])
EOF
}

part=".part-$name-$$"
trap 'rm -f "$run/data/$part"' EXIT
hop=0
while :; do
  [ "$hop" -le "$MAX_HOPS" ] || die 1 "more than $MAX_HOPS redirects"
  rc=0; hp=$(check_url "$url") || rc=$?
  [ "$rc" = 4 ] && die 1 "cannot resolve host in $url"
  [ "$rc" = 0 ] || die 2 "refused: only https to public internet addresses ($url)"
  read -r host port ip <<<"$hp"
  res=$(docker run "${BASE_ARGS[@]}" --tmpfs /tmp --pids-limit 64 --memory 1g \
          -v "$run/data:/out" "$CURL_IMAGE" \
          -sS --max-redirs 0 --proto =https --resolve "$host:$port:$ip" \
          --max-filesize 500M --max-time 300 \
          -o "/out/$part" -w '%{http_code} %{redirect_url}' "$url") || die 1 "download failed: $url"
  code=${res%% *}; next=${res#* }
  case "$code" in
    2??) mv "$run/data/$part" "$out"; break ;;
    3??) [ -n "$next" ] || die 1 "redirect without a location"
         url=$next; rm -f "$run/data/$part"; hop=$((hop + 1)) ;;
    *)   die 1 "HTTP $code from $url" ;;
  esac
done

if [ "$(head -c 5 "$out" | tr -d '\0')" = "%PDF-" ]; then
  docker run "${BASE_ARGS[@]}" --network none --tmpfs /tmp --pids-limit 64 --memory 2g \
    -v "$run/data:/out" orch-py:cpu timeout 120 pdftotext "/out/$name" "/out/$name.txt" \
    || echo "fetch.sh: pdftotext failed, the PDF is still saved" >&2
fi

size=$(stat -c %s "$out")
printf '%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$url" "$name" "$size" >> "$run/logs/fetch.tsv"
echo "saved: data/$name ($size bytes)"
if [ -f "$out.txt" ]; then echo "text: data/$name.txt"; fi
