#!/bin/bash
#
# Tests for bin/omarchy-dock-art: ordinary artwork becomes a small PNG, and
# artwork that is too big, endless, or not a picture is refused promptly.
# Downloads come from a throwaway HTTPS server on localhost.
#
# Usage: ./tests/art-test.sh        (also run by CI)

set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ART="$HERE/../bin/omarchy-dock-art"
TMP=$(mktemp -d)
SERVER=""
trap '[[ -n $SERVER ]] && kill "$SERVER" 2>/dev/null; rm -rf -- "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/run" "$TMP/www"
export XDG_RUNTIME_DIR="$TMP/run"
# ImageMagick 6 (Ubuntu's, in CI) calls the same command convert.
if ! command -v magick >/dev/null 2>&1; then
  ln -s "$(command -v convert)" "$TMP/bin/magick" || exit 1
  export PATH="$TMP/bin:$PATH"
fi

FAIL=0
ok() { printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad() {
  FAIL=1
  printf '  \033[31mFAIL\033[0m %s\n' "$1"
}

accepts() {
  "$ART" "$2" | base64 -d >"$TMP/out.png" 2>/dev/null
  if [[ $(magick "png:$TMP/out.png" -format '%wx%h' info: 2>/dev/null) == 96x96 ]]; then ok "$1"; else bad "$1"; fi
}

refuses() {
  local out status start=$SECONDS
  out=$("$ART" "$2")
  status=$?
  if ((status != 0 && SECONDS - start < 8)) && [[ -z $out ]]; then ok "$1"; else bad "$1 (status $status, ${#out} characters, $((SECONDS - start))s)"; fi
}

cd "$TMP/www" || exit 1
magick -size 640x480 xc:red cover.jpg
magick -size 300x300 xc:blue "a cover.png"
magick -size 200x300 xc:green cover.gif
magick -size 9000x10 xc:red wide.png
echo '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"/>' >art.svg
: >empty.jpg
{ cat cover.jpg && head -c 9000000 /dev/zero; } >heavy.jpg
mkfifo pipe.jpg

openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=localhost \
  -addext subjectAltName=DNS:localhost -keyout "$TMP/key" -out "$TMP/cert" 2>/dev/null
cat >"$TMP/server.py" <<'PY'
import http.server, ssl, sys
tmp = sys.argv[1]
sent = 0
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        global sent
        if self.path == "/endless.jpg":
            self.send_response(200); self.end_headers()
            sent = 0
            try:
                while sent < 400_000_000:
                    self.wfile.write(b"\xff\xd8\xff" + b"\0" * 65533); sent += 65536
            except OSError: pass
            open(tmp + "/sent", "w").write(str(sent))
        elif self.path == "/plain":
            self.send_response(302); self.send_header("Location", "http://localhost:9/cover.jpg"); self.end_headers()
        else: super().do_GET()
http.server.ThreadingHTTPServer.handle_error = lambda *a: None
s = http.server.ThreadingHTTPServer(("localhost", 0), H)
c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(tmp + "/cert", tmp + "/key")
s.socket = c.wrap_socket(s.socket, server_side=True)
open(tmp + "/port", "w").write(str(s.server_port))
s.serve_forever()
PY
python3 "$TMP/server.py" "$TMP" &
SERVER=$!
for _ in {1..50}; do [[ -s $TMP/port ]] && break || sleep 0.1; done
WEB="https://localhost:$(<"$TMP/port")"
export CURL_CA_BUNDLE="$TMP/cert" NO_PROXY=localhost no_proxy=localhost

accepts "a JPEG file" "file://$TMP/www/cover.jpg"
accepts "a PNG file with an escaped name" "file://$TMP/www/a%20cover.png"
accepts "a GIF file" "file://$TMP/www/cover.gif"
accepts "a picture over HTTPS" "$WEB/cover.jpg"
refuses "a download that declares too large a size" "$WEB/heavy.jpg"
refuses "a download that never ends" "$WEB/endless.jpg"
for _ in {1..30}; do [[ -s $TMP/sent ]] && break || sleep 0.1; done
if [[ -s $TMP/sent ]] && (($(<"$TMP/sent") < 40000000)); then ok "and it is cut off early"; else bad "and it is cut off early"; fi
refuses "a redirect to plain HTTP" "$WEB/plain"
refuses "a missing page" "$WEB/none.jpg"
refuses "a file over the size limit" "file://$TMP/www/heavy.jpg"
refuses "a picture with a huge edge" "file://$TMP/www/wide.png"
refuses "an SVG" "file://$TMP/www/art.svg"
refuses "an empty file" "file://$TMP/www/empty.jpg"
refuses "a pipe" "file://$TMP/www/pipe.jpg"
refuses "a device" "file:///dev/zero"
refuses "plain HTTP" "http://localhost/cover.jpg"
refuses "an option in place of an address" "--help"

"$ART" "$WEB/endless.jpg" >/dev/null &
stopped=$!
sleep 0.05
kill "$stopped" 2>/dev/null
wait "$stopped" 2>/dev/null
if [[ -z $(ls -A "$TMP/run") ]]; then ok "nothing is left behind, even when stopped"; else bad "nothing is left behind, even when stopped"; fi

exit "$FAIL"
