#!/usr/bin/env bash
# release-plugin.sh — bygg + publiser en plugin til registeret på GitHub.
#
# Bruk:
#   ./release-plugin.sh <plugin-id> <versjon> "<changelog>"
#
# Eksempel:
#   ./release-plugin.sh bildeanalyse 0.1.28 "Bytt embed-font til Unica77"
#
# Forutsetter:
#   - Kjøres fra roten av faktiskorg-studio-plugins-repoen
#   - Studio-repoen ligger på ../Faktisk Studio/
#   - Plugin-mappens manifest.json er allerede bumpet til <versjon>
#   - Node, git, curl er tilgjengelig
#
# Scriptet fanger vanlige feilmoduser som har brent oss tidligere:
#   - Versjonsmismatch mellom argument og manifest.json
#   - Glemt registry-oppdatering (bundle uten registry = usynlig for Studio)
#   - Manglende plugin-mappe eller manifest.json

set -euo pipefail

PLUGIN_ID="${1:-}"
VERSION="${2:-}"
CHANGELOG="${3:-}"

if [[ -z "$PLUGIN_ID" || -z "$VERSION" || -z "$CHANGELOG" ]]; then
  cat <<EOF
Bruk: $0 <plugin-id> <versjon> "<changelog>"

Eksempel:
  $0 bildeanalyse 0.1.28 "Bytt embed-font til Unica77"

Krever at plugin-mappens manifest.json allerede er bumpet.
EOF
  exit 1
fi

# Semver-sjekk
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "❌ Versjon må være semver (X.Y.Z), fikk: $VERSION"
  exit 1
fi

STUDIO_DIR="../Faktisk Studio"
PLUGIN_SRC="$STUDIO_DIR/plugins/$PLUGIN_ID"
BUNDLE_OUT="./plugins/$PLUGIN_ID/$VERSION/bundle.json"

# Sanity checks
if [[ ! -d "$PLUGIN_SRC" ]]; then
  echo "❌ Plugin-mappe finnes ikke: $PLUGIN_SRC"
  echo "   Er du i faktiskorg-studio-plugins-roten?"
  echo "   Ligger Studio-repoen på ../Faktisk Studio ?"
  exit 1
fi

if [[ ! -f "$PLUGIN_SRC/manifest.json" ]]; then
  echo "❌ manifest.json mangler i $PLUGIN_SRC"
  exit 1
fi

# Sjekk at manifest.json faktisk matcher versjonen
MANIFEST_VERSION=$(node -e "console.log(require('$PLUGIN_SRC/manifest.json').version)")
if [[ "$MANIFEST_VERSION" != "$VERSION" ]]; then
  echo "❌ Versjonsmismatch:"
  echo "   Argument:      $VERSION"
  echo "   manifest.json: $MANIFEST_VERSION"
  echo ""
  echo "   Bump $PLUGIN_SRC/manifest.json først, så kjør igjen."
  exit 1
fi

echo "✓ Plugin:  $PLUGIN_ID"
echo "✓ Versjon: $VERSION"
echo ""
# 0) Plugins som bygges fra en kildefil (scripts/<id>/lag-plugin.py + prototype.html i Studio-repoen):
#    den ferdige index.html skal være nøyaktig det kildefila bygger til. Er den endret direkte, ville neste
#    bygg fra kildefila slette endringene uten at noen merker det (skjedde med presentasjon 0.1.85/0.1.86).
KILDE_DIR="$STUDIO_DIR/scripts/$PLUGIN_ID"
if [[ -f "$KILDE_DIR/lag-plugin.py" && -f "$KILDE_DIR/prototype.html" && "${IGNORER_KILDE:-}" != "1" ]]; then
  echo "→ Sjekker at $PLUGIN_ID/index.html er bygd fra kildefila..."
  KILDE_TMP=$(mktemp -t kildesjekk.XXXXXX)
  python3 "$KILDE_DIR/lag-plugin.py" "$KILDE_DIR/prototype.html" "$KILDE_TMP" >/dev/null
  rens() { sed -E "s/plugin v[0-9.]*//g; s/PLUGIN_VERSION = '[0-9.]*'/PLUGIN_VERSION = ''/" "$1"; }
  if ! diff -q <(rens "$KILDE_TMP") <(rens "$PLUGIN_SRC/index.html") >/dev/null; then
    ANTALL=$(diff <(rens "$KILDE_TMP") <(rens "$PLUGIN_SRC/index.html") | grep -c '^[<>]' || true)
    echo ""
    echo "❌ $PLUGIN_SRC/index.html er ikke det kildefila bygger til ($ANTALL linjer er ulike)."
    echo "   Noen har trolig endret den ferdige pluginen direkte. Gjør endringen i"
    echo "   $KILDE_DIR/prototype.html (eller lag-plugin.py) og bygg på nytt med:"
    echo "     python3 \"$KILDE_DIR/lag-plugin.py\" \"$KILDE_DIR/prototype.html\" \"$PLUGIN_SRC/index.html\""
    echo "   Se forskjellen:  diff \"$KILDE_TMP\" \"$PLUGIN_SRC/index.html\""
    echo "   (Vil du publisere likevel: IGNORER_KILDE=1 $0 $PLUGIN_ID $VERSION \"...\")"
    exit 1
  fi
  rm -f "$KILDE_TMP"
  echo "  ✓ index.html er bygd fra kildefila"
  echo ""
fi

# 1a) Sync shared/ fra kanonisk _shared/-mappe (F2 — én kilde for delte filer)
SYNC_SCRIPT="$STUDIO_DIR/plugins/_shared/sync-shared.js"
if [[ -f "$SYNC_SCRIPT" ]]; then
  echo "→ Synker delte filer fra _shared/..."
  node "$SYNC_SCRIPT"
  echo ""
fi

# 1b) Bygg bundle
echo "→ Bygger bundle..."
node build-bundle.js "$PLUGIN_SRC" "$BUNDLE_OUT"

# Lisensierte fonter skal aldri ut i det offentlige registeret. NHG lå innebygd i some-bilde 0.1.1–0.1.2
# og måtte fjernes fra git-historikken 16.12.2026. Fonter hentes fra Macen med local() i CSS.
if grep -qE 'data:(font/|application/(x-)?font)|T1RUTwA|d09GMg|d09GRg' "$BUNDLE_OUT"; then
  echo "❌ Bundlen inneholder en innebygd font (data:font/… eller base64 av OTF/WOFF)."
  echo "   Fonter skal hentes fra Macen med local() i CSS, aldri ligge i pluginen. Begge repoene er offentlige."
  rm -f "$BUNDLE_OUT"
  exit 1
fi

# 2) Oppdater registry.json
echo "→ Oppdaterer registry.json..."
CHANGELOG_ESCAPED=$(node -e "console.log(JSON.stringify(process.argv[1]))" "$CHANGELOG")
node <<NODE_SCRIPT
const fs = require('fs');
const path = './registry.json';
const reg = JSON.parse(fs.readFileSync(path, 'utf-8'));
const manifest = JSON.parse(fs.readFileSync('${PLUGIN_SRC}/manifest.json', 'utf-8'));
let entry = reg.plugins.find(p => p.id === '${PLUGIN_ID}');
if (!entry) {
  // Første release: lag oppføringen fra manifestet, inkludert betatilgang (beta/betaUsers).
  // Etterpå er registeret sannheten for betatilgang (styres fra Studio › Admin).
  entry = { id: manifest.id || '${PLUGIN_ID}', name: manifest.name, version: '${VERSION}', description: manifest.description || '' };
  if (manifest.beta) { entry.beta = true; entry.betaUsers = manifest.betaUsers || []; }
  reg.plugins.push(entry);
  console.log('  ✓ Ny registry-entry laget fra manifest.json' + (manifest.beta ? ' (beta, ' + entry.betaUsers.length + ' med tilgang)' : ''));
}
// minStudioVersion følger manifestet (før måtte den settes for hånd og ble glemt)
if (manifest.minStudioVersion) entry.minStudioVersion = manifest.minStudioVersion;
entry.version = '${VERSION}';
entry.bundleUrl = 'https://raw.githubusercontent.com/stianbrathen/faktiskorg-studio-plugins/main/plugins/${PLUGIN_ID}/${VERSION}/bundle.json';
entry.changelog = ${CHANGELOG_ESCAPED};
// F4 — beregn sha256 for tamper-detektering
const crypto = require('crypto');
const buf = fs.readFileSync('${BUNDLE_OUT}');
entry.sha256 = crypto.createHash('sha256').update(buf).digest('hex');
reg.updatedAt = new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
fs.writeFileSync(path, JSON.stringify(reg, null, 2) + '\n', 'utf-8');
console.log('  ✓ Registry-entry oppdatert til v${VERSION}');
console.log('  ✓ sha256: ' + entry.sha256.slice(0, 16) + '...');
NODE_SCRIPT

# 3) Vis git status før commit
echo ""
echo "→ Git status:"
git status --short

echo ""
read -p "Se OK ut? Commit + push? [y/N] " CONFIRM
if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
  echo "Avbrutt. Endringer ligger unstaged."
  exit 0
fi

# 4) Commit + push
git add -A
git commit -m "${PLUGIN_ID} ${VERSION}: ${CHANGELOG}"
git push

# 4b) Verifiser at registry + bundles er konsistente (F3 — fang opp drift)
if [[ -f "./verify-registry.js" ]]; then
  echo ""
  echo "→ Verifiserer registry-integritet..."
  if ! node verify-registry.js; then
    echo "⚠ Verifisering fant problemer — sjekk output ovenfor."
  fi
fi

# 5) Verifiser at registry er oppdatert på raw-URL (etter kort delay for CDN)
echo ""
echo "→ Venter 3 sekunder før verifisering..."
sleep 3

LIVE_VERSION=$(curl -s "https://raw.githubusercontent.com/stianbrathen/faktiskorg-studio-plugins/main/registry.json?cachebust=$(date +%s)" | node -e "
const chunks = [];
process.stdin.on('data', c => chunks.push(c));
process.stdin.on('end', () => {
  try {
    const reg = JSON.parse(Buffer.concat(chunks).toString());
    const entry = reg.plugins.find(p => p.id === '${PLUGIN_ID}');
    console.log(entry ? entry.version : 'NOT_FOUND');
  } catch (e) {
    console.log('PARSE_ERROR');
  }
});
")

if [[ "$LIVE_VERSION" == "$VERSION" ]]; then
  echo "  ✓ Registry på GitHub viser v${VERSION} for ${PLUGIN_ID}."
  echo "  ✓ Studio vil se oppdateringen ved neste poll."
elif [[ "$LIVE_VERSION" == "NOT_FOUND" ]]; then
  echo "  ⚠ ${PLUGIN_ID} ikke funnet i registry (uventet — push kan ha feilet)."
else
  echo "  ⚠ Registry viser fortsatt v${LIVE_VERSION} (CDN-cache — vent 5 min og verifiser igjen)."
fi

echo ""
echo "✅ Ferdig. Åpne Studio og sjekk at ${PLUGIN_ID} tilbys oppdatering til v${VERSION}."
