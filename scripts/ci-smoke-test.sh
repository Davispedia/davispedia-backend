#!/usr/bin/env bash
set -euo pipefail

IMAGE="${1:-davispedia-backend:ci}"
ANUBIS_IMAGE="${ANUBIS_IMAGE:-ghcr.io/techarohq/anubis:v1.28.2}"
NETWORK="davispedia-ci-net-$$"
MW_CONTAINER="davispedia-ci-mw-$$"
ANUBIS_CONTAINER="davispedia-ci-anubis-$$"
DATA_DIR="$(mktemp -d)"

cleanup() {
  local exit_code=$?
  if [ "$exit_code" -ne 0 ]; then
    echo "::group::MediaWiki container logs"
    docker logs "$MW_CONTAINER" 2>&1 || true
    echo "::endgroup::"
    echo "::group::Anubis container logs"
    docker logs "$ANUBIS_CONTAINER" 2>&1 || true
    echo "::endgroup::"
  fi
  docker rm -f "$ANUBIS_CONTAINER" "$MW_CONTAINER" >/dev/null 2>&1 || true
  docker network rm "$NETWORK" >/dev/null 2>&1 || true
  docker run --rm -v "$DATA_DIR:/cleanup" --entrypoint sh "$IMAGE" -c 'rm -rf /cleanup/*' >/dev/null 2>&1 || true
  rm -rf "$DATA_DIR" >/dev/null 2>&1 || true
}
trap cleanup EXIT

chmod 0777 "$DATA_DIR"

echo "==> Checking Apache modules inside built image ($IMAGE)"
docker run --rm --entrypoint sh "$IMAGE" -c 'apache2ctl -M 2>/dev/null | grep -q remoteip_module'
echo "    remoteip_module is enabled."

echo "==> Initializing fresh SQLite MediaWiki database"
docker run --rm \
  -v "$DATA_DIR:/var/www/html/data" \
  --entrypoint sh "$IMAGE" -c '
    php /var/www/html/maintenance/run.php install \
      --dbtype=sqlite \
      --dbpath=/var/www/html/data \
      --dbname=my_wiki \
      --pass=CiTestPass123! \
      --server=http://localhost:8080 \
      --scriptpath="" \
      --confpath=/tmp \
      "Davispedia CI" "CIAdmin"
    chown -R www-data:www-data /var/www/html/data
  '

echo "==> Starting MediaWiki container with LocalSettings.php.example"
docker network create "$NETWORK" >/dev/null
docker run -d \
  --name "$MW_CONTAINER" \
  --network "$NETWORK" \
  -p 8080:80 \
  -v "$DATA_DIR:/var/www/html/data" \
  -v "$PWD/LocalSettings.php.example:/var/www/html/LocalSettings.php:ro" \
  "$IMAGE" >/dev/null

echo "==> Running MediaWiki schema updates (Cowlender, AbuseFilter, etc.)"
docker exec -u www-data "$MW_CONTAINER" php /var/www/html/maintenance/run.php update --quick

echo "==> Waiting for MediaWiki HTTP server"
for i in $(seq 1 30); do
  if curl -fsS "http://localhost:8080/api.php?action=query&meta=siteinfo&format=json" >/dev/null 2>&1; then
    break
  fi
  if [ "$i" -eq 30 ]; then
    echo "ERROR: MediaWiki did not become ready in time." >&2
    exit 1
  fi
  sleep 1
done

echo "==> Verifying all extensions configured in LocalSettings.php.example are loaded"
SITEINFO_JSON="$(curl -fsS "http://localhost:8080/api.php?action=query&meta=siteinfo&siprop=extensions&format=json")"
EXPECTED_JSON="$(docker exec -u www-data "$MW_CONTAINER" php -r '
  $src = file_get_contents( "/var/www/html/LocalSettings.php" );
  // Strip single-line comments (# and //) so commented-out wfLoadExtension calls are ignored
  $src = preg_replace( "/^\s*(?:#|\/\/).*$/m", "", $src );
  $entries = [];
  if ( preg_match_all( "/\bwfLoadExtension\s*\(\s*[\x27\"]([^\x27\"]+)[\x27\"]/", $src, $m ) ) {
    $entries = array_merge( $entries, $m[1] );
  }
  if ( preg_match_all( "/\bwfLoadExtensions\s*\(\s*\[([^\]]+)\]/s", $src, $m ) ) {
    foreach ( $m[1] as $list ) {
      if ( preg_match_all( "/[\x27\"]([^\x27\"]+)[\x27\"]/", $list, $items ) ) {
        $entries = array_merge( $entries, $items[1] );
      }
    }
  }
  $entries = array_values( array_unique( $entries ) );
  if ( $entries === [] ) {
    fwrite( STDERR, "No extensions discovered in LocalSettings.php\n" );
    exit( 1 );
  }
  $names = [];
  foreach ( $entries as $ext ) {
    $manifest = "/var/www/html/extensions/{$ext}/extension.json";
    if ( !is_file( $manifest ) ) {
      fwrite( STDERR, "Extension manifest missing in image: {$manifest}\n" );
      exit( 1 );
    }
    $meta = json_decode( file_get_contents( $manifest ), true );
    $names[] = $meta["name"] ?? $ext;
  }
  echo json_encode( array_values( array_unique( $names ) ) );
')"
node -e '
  const data = JSON.parse(process.argv[1]);
  const expected = JSON.parse(process.argv[2]);
  const loaded = new Set((data.query?.extensions ?? []).map((ext) => ext.name));
  const missing = expected.filter((name) => !loaded.has(name));
  if (missing.length > 0) {
    console.error("Missing loaded extensions:", missing.join(", "));
    console.error("Loaded extensions:", [...loaded].sort().join(", "));
    process.exit(1);
  }
  console.log("    All " + expected.length + " configured extensions loaded:", expected.join(", "));
' "$SITEINFO_JSON" "$EXPECTED_JSON"

echo "==> Checking main site pages and extension endpoints"
check_html_route() {
  local route="$1"
  local label="$2"
  local body
  body="$(curl -fsSL "http://localhost:8080${route}")"
  if ! grep -qi "<html" <<< "$body"; then
    echo "ERROR: $label ($route) did not return HTML." >&2
    exit 1
  fi
  if grep -qE "MediaWiki internal error|Fatal error:|Fatal exception" <<< "$body"; then
    echo "ERROR: $label ($route) returned a PHP/MediaWiki error." >&2
    exit 1
  fi
  echo "    OK: $label ($route)"
}

check_html_route "/" "Main Page"
check_html_route "/index.php/Special:Cowlender" "Special:Cowlender"

COWLENDER_META="$(curl -fsS "http://localhost:8080/rest.php/cowlender/v1/meta")"
node -e '
  const meta = JSON.parse(process.argv[1]);
  if (!Array.isArray(meta.categories) || meta.categories.length === 0 || !meta.defaultTimezone) {
    console.error("Unexpected Cowlender /meta payload:", meta);
    process.exit(1);
  }
  console.log("    OK: Cowlender /rest.php/cowlender/v1/meta (" + meta.categories.length + " categories)");
' "$COWLENDER_META"

COWLENDER_EVENTS="$(curl -fsS "http://localhost:8080/rest.php/cowlender/v1/events?start=2026-09-01&end=2026-09-30")"
node -e '
  const payload = JSON.parse(process.argv[1]);
  if (!Array.isArray(payload.events)) {
    console.error("Unexpected Cowlender /events payload:", payload);
    process.exit(1);
  }
  console.log("    OK: Cowlender /rest.php/cowlender/v1/events");
' "$COWLENDER_EVENTS"

POTD_PARSE="$(curl -fsS "http://localhost:8080/api.php?action=parse&text=%3Cdavispedia-picture-of-the-day%20/%3E&contentmodel=wikitext&format=json")"
node -e '
  const payload = JSON.parse(process.argv[1]);
  if (payload.error || !payload.parse?.text) {
    console.error("PictureOfTheDay parse failed:", payload);
    process.exit(1);
  }
  console.log("    OK: PictureOfTheDay parser tag");
' "$POTD_PARSE"

TEMP_USER_ID="$(docker exec -i -u www-data "$MW_CONTAINER" php /var/www/html/maintenance/run.php eval.php <<'PHP'
$mapping = new \MediaWiki\Extension\TempUserWords\WordListSerialMapping();
echo $mapping->getSerialIdForIndex( 1 ) . "\n";
PHP
)"
LAST_LINE="$(echo "$TEMP_USER_ID" | tr -d '\r' | awk 'NF{line=$0} END{print line}')"
if ! grep -qE '^[A-Za-z]+[0-9]{5,}$' <<< "$LAST_LINE"; then
  echo "ERROR: Unexpected TempUserWords output: $TEMP_USER_ID" >&2
  exit 1
fi
echo "    OK: TempUserWords generated sample ID: $LAST_LINE"

echo "==> Verifying Anubis policy & reverse-proxy integration ($ANUBIS_IMAGE)"
chmod a+r "$PWD/anubis/botPolicies.yaml"
docker run -d \
  --name "$ANUBIS_CONTAINER" \
  --network "$NETWORK" \
  -p 18923:8923 \
  -p 19090:9090 \
  -e BIND=:8923 \
  -e METRICS_BIND=:9090 \
  -e "TARGET=http://${MW_CONTAINER}:80" \
  -e POLICY_FNAME=/data/cfg/botPolicies.yaml \
  -e USE_REMOTE_ADDRESS=true \
  -e COOKIE_SECURE=false \
  -e COOKIE_SAME_SITE=Lax \
  -e COOKIE_PARTITIONED=false \
  -e OG_PASSTHROUGH=false \
  -v "$PWD/anubis/botPolicies.yaml:/data/cfg/botPolicies.yaml:ro" \
  "$ANUBIS_IMAGE" >/dev/null

for i in $(seq 1 20); do
  if curl -fsS "http://127.0.0.1:19090/healthz" >/dev/null 2>&1; then
    break
  fi
  if [ "$i" -eq 20 ]; then
    echo "ERROR: Anubis did not pass healthcheck (check anubis/botPolicies.yaml)." >&2
    exit 1
  fi
  sleep 1
done

ANUBIS_HOME="$(curl -fsS "http://127.0.0.1:18923/")"
if ! grep -q "techaro.lol-anubis\|Making sure you" <<< "$ANUBIS_HOME"; then
  echo "ERROR: Expected Anubis challenge page on /." >&2
  exit 1
fi
echo "    OK: Anubis serves challenge on /"

ANUBIS_GPTBOT="$(curl -fsS -A "GPTBot/1.0" "http://127.0.0.1:18923/index.php/Main_Page")"
if ! grep -q "Oh noes!" <<< "$ANUBIS_GPTBOT"; then
  echo "ERROR: Expected Anubis to deny GPTBot/1.0." >&2
  exit 1
fi
echo "    OK: Anubis denies GPTBot/1.0"

ROBOTS_HEADERS="$(curl -sSI "http://127.0.0.1:18923/robots.txt")"
if grep -qi "techaro.lol-anubis" <<< "$ROBOTS_HEADERS"; then
  echo "ERROR: /robots.txt should bypass Anubis challenge." >&2
  exit 1
fi
echo "    OK: /robots.txt passes through Anubis"

echo "All smoke tests passed!"
