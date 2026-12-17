#!/bin/bash
# Builds, signs and publishes a release that installed copies update to.
#
#   scripts/release.sh 2.1 "What changed"             publish to GitHub
#   scripts/release.sh --dry-run 2.1 "What changed"   only build into build/release
#
# The signing key lives in the login Keychain (account "mousecape-modern"). Without it, installed
# copies reject the update, so keep a backup: generate_keys --account mousecape-modern -x <file>
set -euo pipefail
cd "$(dirname "$0")/.."

dry_run=false
if [[ "${1:-}" == "--dry-run" ]]; then dry_run=true; shift; fi
version="${1:?usage: scripts/release.sh [--dry-run] <version> [notes]}"
notes="${2:-Improvements and fixes.}"
repository="SkillzNoLogic/Mousecape-modern"
project="Mousecape/Mousecape.xcodeproj"
out="build/release"

[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "Not a version number: $version" >&2; exit 1; }
if ! $dry_run; then
  [[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes first." >&2; exit 1; }
  [[ "$(git branch --show-current)" == master ]] || { echo "Switch to master first." >&2; exit 1; }
fi

# Sparkle compares build numbers, so each release needs a higher one
build=$(( $(sed -n 's/.*CURRENT_PROJECT_VERSION = \([0-9]*\);.*/\1/p' "$project/project.pbxproj" | head -1) + 1 ))
rm -rf "$out"; mkdir -p "$out"
xcodebuild -quiet -project "$project" -scheme Mousecape -configuration Release -derivedDataPath build \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" build
app="build/Build/Products/Release/Mousecape.app"
codesign --verify --deep --strict "$app"

# One disk image serves both new downloads and updates
archive="Mousecape-$version.dmg"
contents=$(mktemp -d)
ditto "$app" "$contents/Mousecape.app"
ln -s /Applications "$contents/Applications"
cp LICENSE "$contents/License.txt"
hdiutil create -quiet -volname "Mousecape $version" -srcfolder "$contents" -fs HFS+ -format ULFO "$out/$archive"
rm -rf "$contents"
tools=$(find build/SourcePackages/artifacts -type d -path '*Sparkle/bin' | head -1)
signature=$("$tools/sign_update" --account mousecape-modern "$out/$archive")

VERSION="$version" BUILD="$build" NOTES="$notes" SIGNATURE="$signature" \
URL="${RELEASE_URL_PREFIX:-https://github.com/$repository/releases/download/v$version}/$archive" python3 - > "$out/appcast.xml" <<'PY'
import os
from email.utils import formatdate
from xml.sax.saxutils import escape, quoteattr
env = os.environ
print(f'''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Mousecape</title>
    <item>
      <title>{escape(env["VERSION"])}</title>
      <pubDate>{formatdate()}</pubDate>
      <sparkle:version>{env["BUILD"]}</sparkle:version>
      <sparkle:shortVersionString>{escape(env["VERSION"])}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <description sparkle:format="plain-text">{escape(env["NOTES"])}</description>
      <enclosure url={quoteattr(env["URL"])} type="application/octet-stream" {env["SIGNATURE"].strip()} />
    </item>
  </channel>
</rss>''')
PY
echo "Built $version ($build) in $out"
$dry_run && exit 0

sed -i '' -e "s/MARKETING_VERSION = .*;/MARKETING_VERSION = $version;/" -e "s/CURRENT_PROJECT_VERSION = .*;/CURRENT_PROJECT_VERSION = $build;/" "$project/project.pbxproj"
git commit -qam "Release $version"
git tag "v$version"
git push origin master "v$version"
gh release create "v$version" "$out/$archive" "$out/appcast.xml" --repo "$repository" --title "Mousecape $version" --notes "$notes"
