#!/usr/bin/env bash
# Advertise BuoyCast over Bonjour (_buoycast._tcp) so the iPhone/iPad app
# finds the Pi without typing an address. Writes an Avahi service file;
# Avahi picks up changes to that directory by itself.
#
#   bonjour-advert.sh [config.toml]
#
# Run as root. Called by update.sh and, as a root ExecStartPre, by
# buoycast.service: a release installed by an older updater (one without
# this step) still gets the advert the first time the service starts.
set -euo pipefail

CONFIG_FILE="${1:-/opt/buoycast/config.toml}"
SERVICES_DIR="${AVAHI_SERVICES_DIR:-/etc/avahi/services}"
TARGET="$SERVICES_DIR/buoycast.service"

# No Avahi, nothing to do (the app still works by address).
[[ -d "$(dirname "$SERVICES_DIR")" ]] || exit 0

port="$(python3 - "$CONFIG_FILE" <<'PY' 2>/dev/null || echo 8080
import sys, tomllib
try:
    with open(sys.argv[1], "rb") as f:
        print(int(tomllib.load(f).get("server", {}).get("port", 8080)))
except FileNotFoundError:
    print(8080)
PY
)"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
cat >"$tmp" <<XML
<?xml version="1.0" standalone='no'?>
<!DOCTYPE service-group SYSTEM "avahi-service.dtd">
<!-- Installed by BuoyCast (deploy/bonjour-advert.sh). -->
<service-group>
  <name replace-wildcards="yes">BuoyCast on %h</name>
  <service>
    <type>_buoycast._tcp</type>
    <port>$port</port>
    <txt-record>path=/</txt-record>
  </service>
</service-group>
XML

if ! cmp -s "$tmp" "$TARGET"; then
    mkdir -p "$SERVICES_DIR"
    install -m 0644 "$tmp" "$TARGET"
fi
