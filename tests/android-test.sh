#!/usr/bin/env bash
# Proef op een nagebootst Android 8.1-toestel (emulator, API 27; in CI via de workflow "Proef op Android"): de APK
# installeren, de app een testpagina laten openen (intent-extra url, zoals provision.sh) en controleren wat de app de
# pagina geeft: window.WebKiosk met de methoden van het contract (AGENTS.md), de user agent, navigator.getBattery() en
# navigator.vibrate(). De testpagina staat op deze machine (in de emulator: http://10.0.2.2:<poort>/scanterminal/).
#   tests/android-test.sh <apk> [uitvoermap]      (adb moet een draaiende emulator zien)
# Wat dit niet test: NFC, de scanner (DataWedge), device owner, stil bijwerken, de TC51 zelf; dat blijft op een echte TC51.
set -uo pipefail
APK="${1:?Gebruik: tests/android-test.sh <apk> [uitvoermap]}"
OUT="$(mkdir -p "${2:-android-test-out}" && cd "${2:-android-test-out}" && pwd)"
PORT="${ANDROID_TEST_PORT:-8099}"
W="$(mktemp -d)"
SERVER_PID=""
cleanup() { [ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2>/dev/null; rm -rf "$W"; }
trap cleanup EXIT
shot() { adb exec-out screencap -p > "$OUT/screen.png" 2>/dev/null && [ -s "$OUT/screen.png" ] && echo "    schermafbeelding: $OUT/screen.png"; }
fail() {
  echo "FOUT: $*" >&2
  shot
  adb logcat -d > "$OUT/logcat.txt" 2>/dev/null
  echo "--- logboek van de app (logcat, laatste regels):" >&2
  grep -aiE 'webkiosk|chromium|AndroidRuntime' "$OUT/logcat.txt" | tail -n 40 >&2
  exit 1
}

echo "==> Testpagina op poort $PORT (in de emulator: http://10.0.2.2:$PORT/scanterminal/)"
cat > "$W/server.py" <<'PY'
import http.server, sys
OUT = sys.argv[2]
# ES5: de WebView van een oude TC51 kan niet meer (zoals de scanterminal er rekening mee houdt)
PAGE = b'''<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>EventVOX-Webkiosk proef</title>
<body style="margin:0;background:#0b3d5c;color:#fff;font:20px sans-serif;text-align:center;padding-top:30vh">
<div style="font-size:28px;font-weight:bold">EventVOX-Webkiosk op Android</div><div id="s" style="margin-top:16px">wacht op WebKiosk...</div>
<script>
var METHODS = ['nfcAvailable', 'nfcEnabled', 'getBattery', 'getWifi', 'getNetwork', 'getSerial', 'getDeviceInfo', 'vibrate',
  'getStatus', 'requestDiagnostics', 'command', 'applySettings', 'setAdminKey', 'setWifiProfiles', 'hasScanner', 'hasCamera'];
function parse(s) { try { return JSON.parse(s); } catch (e) { return { unparsable: String(s) }; } }
function send(r) {
  var x = new XMLHttpRequest();
  x.open('POST', '/report');
  x.send(JSON.stringify(r));
}
function run() {
  if (!window.WebKiosk) { setTimeout(run, 500); return; }
  var r = { url: location.href, userAgent: navigator.userAgent, missing: [], hasGetBattery: typeof navigator.getBattery === 'function',
            hasVibrate: typeof navigator.vibrate === 'function' };
  for (var i = 0; i < METHODS.length; i++) if (typeof window.WebKiosk[METHODS[i]] !== 'function') r.missing.push(METHODS[i]);
  r.serial = WebKiosk.getSerial();
  r.info = parse(WebKiosk.getDeviceInfo());
  r.status = parse(WebKiosk.getStatus());
  r.battery = parse(WebKiosk.getBattery());
  r.network = parse(WebKiosk.getNetwork());
  r.nfcAvailable = WebKiosk.nfcAvailable();
  r.hasScanner = WebKiosk.hasScanner();
  r.hasCamera = WebKiosk.hasCamera();
  document.getElementById('s').textContent = (r.info.model || '?') + ' - ' + r.serial;
  if (!r.hasGetBattery) { send(r); return; }
  navigator.getBattery().then(function (b) { r.navBattery = { level: b.level, charging: b.charging }; send(r); },
                              function (e) { r.navBattery = { error: String(e) }; send(r); });
}
run();
</script>'''
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.end_headers()
        self.wfile.write(PAGE)
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get('Content-Length', 0)))
        with open(OUT + '/report.json', 'wb') as f:
            f.write(body)
        self.send_response(204)
        self.end_headers()
    def log_message(self, *a):
        pass
http.server.ThreadingHTTPServer(('0.0.0.0', int(sys.argv[1])), H).serve_forever()
PY
python3 "$W/server.py" "$PORT" "$OUT" &
SERVER_PID=$!

echo "==> Emulator klaar?"
adb wait-for-device
for _ in $(seq 1 90); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 2; done
echo "    Android $(adb shell getprop ro.build.version.release | tr -d '\r') (API $(adb shell getprop ro.build.version.sdk | tr -d '\r'))"

echo "==> APK installeren en starten (url als intent-extra, zoals provision.sh)"
adb install -r -g "$APK" > "$OUT/install.txt" 2>&1 || { cat "$OUT/install.txt" >&2; fail "installeren mislukt"; }
adb logcat -c 2>/dev/null
adb shell am start -W -n nl.webkiosk/.MainActivity --es url "http://10.0.2.2:$PORT/scanterminal/?serial={serial}" > "$OUT/start.txt" 2>&1 \
  || { cat "$OUT/start.txt" >&2; fail "starten mislukt"; }

echo "==> Wachten op het verslag van de pagina (hoogstens 3 min)"
for _ in $(seq 1 90); do [ -s "$OUT/report.json" ] && break; sleep 2; done
[ -s "$OUT/report.json" ] || fail "geen verslag van de pagina binnen 3 min"
sleep 3
shot
# Wat er op het scherm staat (de melding bij een te oude WebView: de emulator heeft Chrome 61)
adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
adb shell cat /sdcard/ui.xml > "$OUT/ui.xml" 2>/dev/null

echo "==> Controleren"
python3 - "$OUT/report.json" "$PORT" "$OUT/ui.xml" <<'PY' || fail "controle"
import json, re, sys
r = json.load(open(sys.argv[1]))
try:
    ui = open(sys.argv[3], encoding='utf-8', errors='replace').read()
except OSError:
    ui = ''
problems = []
def check(ok, text):
    print(('ok   ' if ok else 'FOUT ') + text)
    if not ok:
        problems.append(text)
serial = r.get('serial') or ''
info, status, battery, network = r.get('info') or {}, r.get('status') or {}, r.get('battery') or {}, r.get('network') or {}
check(r.get('url', '').startswith('http://10.0.2.2:%s/scanterminal/?serial=' % sys.argv[2]) and serial != ''
      and r['url'].endswith('serial=' + serial), 'de app opent het adres uit de intent met het serienummer (%s)' % r.get('url'))
check(r.get('missing') == [], 'window.WebKiosk heeft alle methoden van het contract (ontbreekt: %s)' % r.get('missing'))
check('EventVOX-Webkiosk/' in r.get('userAgent', ''), 'user agent met EventVOX-Webkiosk/<versie>')
for key in ('serial', 'model', 'manufacturer', 'android', 'sdk', 'build', 'appVersion'):
    check(key in info, 'getDeviceInfo() heeft %s (%s)' % (key, info.get(key)))
check(str(info.get('sdk')) == '27', 'Android 8.1 (sdk %s)' % info.get('sdk'))
for key in ('version', 'channel', 'uptime_s', 'nfc', 'wifi_version', 'update'):
    check(key in status, 'getStatus() heeft %s' % key)
check(isinstance(status.get('nfc'), dict) and 'available' in status['nfc'], 'getStatus().nfc { available, ... }')
check('present' in battery and 'level' in battery, 'getBattery() { present, level, ... } (%s)' % {k: battery.get(k) for k in ('present', 'level', 'charging')})
check('uplink' in network, 'getNetwork() heeft uplink (%s)' % network.get('uplink'))
check(r.get('hasGetBattery') and isinstance(r.get('navBattery'), dict) and 'level' in r['navBattery'],
      'navigator.getBattery() van de app geeft een accu (%s)' % r.get('navBattery'))
check(r.get('hasVibrate'), 'navigator.vibrate() bestaat')
# Scannen met de camera: de emulator heeft geen DataWedge en geen Sunmi-scanner
check(r.get('hasScanner') is False, 'hasScanner() is false zonder DataWedge of Sunmi-scanner (%s)' % r.get('hasScanner'))
check(isinstance(r.get('hasCamera'), bool), 'hasCamera() geeft true of false (%s)' % r.get('hasCamera'))
# De WebView: getStatus().webview is de Chrome-versie uit de user agent; onder Chrome 80 een melding op het scherm
m = re.search(r'Chrome/([0-9.]+)', r.get('userAgent', ''))
chrome = m.group(1) if m else ''
check(chrome != '' and status.get('webview') == chrome, 'getStatus().webview = %s (user agent: Chrome %s)' % (status.get('webview'), chrome))
if chrome and int(chrome.split('.')[0]) < 80:
    check('WebView te oud (Chrome ' + chrome + ')' in ui, 'melding "WebView te oud (Chrome %s)" op het scherm' % chrome)
else:
    check('WebView te oud' not in ui, 'geen melding over de WebView (Chrome %s is nieuw genoeg)' % chrome)
print()
print('Verslag van de pagina:', json.dumps(r, indent=1)[:2000])
sys.exit(1 if problems else 0)
PY
echo "==> Klaar: de kiosk-app draait op een nagebootste Android 8.1"
