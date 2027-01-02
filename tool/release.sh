#!/usr/bin/env bash
# Everything a release of Kinolet needs, on a Mac.
#   tool/release.sh check                     every test and the analyzer
#   tool/release.sh prepare 1.0.7             the version, its commit, the builds, the tests, the signature
#   tool/release.sh publish 1.0.7 notes.md    main, the release with its six files, the links
# prepare changes nothing outside this folder but the branch android-tv, where GitHub builds the Android
# app. publish is seen by everyone.
# The Android app is signed here: the key is only on this Mac, in $TIZEN_DEV/kinolet-android-key. Lost, it
# can't be made again, and no TV takes an update signed with another.
# The weak TVs are tried only when asked for: gh workflow run android-tv.yml --ref main -f stress=true
# TIZEN_DEV: the folder with flutter-tizen, tizen-studio, dotnet and dotnet10 (~/tizen-dev).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
REPO=rustamPy/KinoLet-TV
DEV="${TIZEN_DEV:-$HOME/tizen-dev}"
LOGS="$ROOT/installer/out/logs"
FLUTTER="$DEV/flutter-tizen/flutter/bin/flutter"
DOTNET="${DOTNET:-$DEV/dotnet10/dotnet}"
export DOTNET DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
export PATH="$DEV/tizen-studio/tools:$DEV/tizen-studio/tools/ide/bin:$DEV/dotnet:$DEV/flutter-tizen/bin:$PATH"
# The certificate every Android release is signed with (SHA-256).
ANDROID_KEY=2963edaa68ae4da10776166a74e95359101448b7bb12c3a7fd345107e819195c
VERSIONED=(app/pubspec.yaml app/tizen/tizen-manifest.xml installer/KinoletInstaller.csproj installer/app.manifest)

die() { echo "STOP: $*" >&2; exit 1; }

# What a build rewrites by itself; never to commit.
changed() {
  git status --porcelain -- .github app installer tool brand .claude README.md CONTRIBUTING.md install.sh install.ps1 \
    | grep -vE 'app/analysis_options\.yaml|GeneratedPluginRegistrant|app/ios/Flutter/ephemeral/|app/linux/flutter/generated_plugin' || true
}

check() {
  mkdir -p "$LOGS"
  local bad=0
  (cd app && "$FLUTTER" test --no-pub -r expanded > "$LOGS/test.log" 2>&1) & local t=$!
  (cd app && "$FLUTTER" analyze --no-pub > "$LOGS/analyze.log" 2>&1) & local a=$!
  wait $t || true
  wait $a || true
  # analyze also ends with an error over mere hints, so its lines are counted, once it has really run.
  grep -qE 'issues? found|No issues' "$LOGS/analyze.log" || die "the analyzer did not finish: $LOGS/analyze.log"
  if grep -E '^ *(error|warning) ' "$LOGS/analyze.log"; then bad=1; fi
  grep -qE 'All tests passed|Some tests failed' "$LOGS/test.log" || die "the tests did not finish: $LOGS/test.log"
  # parser_test and compat_test need saved pages of the site that are not in the repository.
  if grep -F '[E]' "$LOGS/test.log" | grep -vE '(parser|compat)_test\.dart'; then bad=1; fi
  grep -oE '\+[0-9]+( ~[0-9]+)?( -[0-9]+)?:' "$LOGS/test.log" | tail -1
  [ $bad = 0 ] || die "new failures, see $LOGS"
  echo "checks passed"
}

bump() {
  python3 - "$1" <<'P'
import re, sys
v = sys.argv[1]
def put(path, pattern, new):
    s = open(path, encoding='utf-8', newline='').read()
    t, n = re.subn(pattern, new, s, count=1, flags=re.M)
    assert n == 1, path
    if t != s: open(path, 'w', encoding='utf-8', newline='').write(t)
old, build = re.search(r'^version: ([\d.]+)\+(\d+)', open('app/pubspec.yaml', encoding='utf-8').read(), re.M).groups()
if old != v:
    key = lambda x: [int(n) for n in x.split('.')]
    assert key(v) > key(old), f'{v} is not newer than {old}'
    put('app/pubspec.yaml', r'^version: .*$', f'version: {v}+{int(build) + 1}')
put('app/tizen/tizen-manifest.xml', r'(<manifest [^>]*?\bversion=")[^"]*', rf'\g<1>{v}')
put('installer/KinoletInstaller.csproj', r'<Version>[^<]*', f'<Version>{v}')
put('installer/app.manifest', r'(<assemblyIdentity version=")[^"]*', rf'\g<1>{v}.0')
P
}

# The Android app of this very commit, built by GitHub, signed here with Kinolet's key.
android() {
  local v=$1 sha run= state key="$DEV/kinolet-android-key" sign="$DEV/android-sign/apksigner.jar" dir
  local apk="$ROOT/installer/out/Kinolet-android-tv.apk"
  sha=$(git rev-parse HEAD)
  git push -q origin HEAD:refs/heads/android-tv || die "the branch android-tv did not take this commit"
  for _ in $(seq 30); do
    run=$(gh run list -R "$REPO" --workflow android-tv.yml -c "$sha" -L 1 --json databaseId --jq '.[0].databaseId // empty' 2>/dev/null) || true
    [ -z "$run" ] || break
    sleep 10
  done
  [ -n "$run" ] || die "GitHub did not begin to build the Android app"
  echo "the Android app: https://github.com/$REPO/actions/runs/$run, about 5 minutes"
  # Only GitHub's own word counts: an answer that did not come is not the end.
  until state=$(gh api "repos/$REPO/actions/runs/$run" --jq '"\(.status) \(.conclusion)"' 2>/dev/null) && [[ $state = completed* ]]; do sleep 30; done
  [ "$state" = "completed success" ] || die "the Android app: https://github.com/$REPO/actions/runs/$run"
  dir=$(mktemp -d)
  gh run download "$run" -R "$REPO" -n Kinolet-android-tv -D "$dir" || gh run download "$run" -R "$REPO" -n Kinolet-android-tv -D "$dir" \
    || die "the .apk did not download"
  rm -f "$apk"
  java -jar "$sign" sign --ks "$key/kinolet.p12" --ks-type PKCS12 --ks-key-alias kinolet --ks-pass "file:$key/password.txt" \
    --v4-signing-enabled false --out "$apk" "$dir/Kinolet-android-tv.apk" > "$LOGS/apk-sign.log" 2>&1 || die "the .apk's signature: $LOGS/apk-sign.log"
  rm -r "$dir"
  java -jar "$sign" verify --print-certs "$apk" 2>/dev/null | grep -q "$ANDROID_KEY" || die "the .apk is signed with another key"
  python3 -c "
import sys, zipfile
m = zipfile.ZipFile(sys.argv[1]).read('AndroidManifest.xml')
sys.exit(not any(sys.argv[2].encode(e) in m for e in ('utf-16le', 'utf-8')))" "$apk" "$v" || die "another version in the .apk"
}

prepare() {
  local v=$1 tpk="installer/out/Kinolet-TV-$1.tpk"
  [ -z "$(changed)" ] || { changed; die "commit or put away these first"; }
  git fetch -q origin
  [ "$(git rev-list --count HEAD..origin/main)" = 0 ] || die "origin/main has commits that are not here"
  rm -f "installer/out/ready"
  bump "$v"
  git add "${VERSIONED[@]}"
  git diff --cached --quiet || git commit -q -m "Kinolet $v"
  mkdir -p "$LOGS"
  android "$v" > "$LOGS/android.log" 2>&1 & local d=$!
  ./installer/build.sh > "$LOGS/installers.log" 2>&1 & local i=$!
  (cd app && flutter-tizen build tpk --device-profile tv --release > "$LOGS/tpk.log" 2>&1) || die "the .tpk: $LOGS/tpk.log"
  wait $i || die "the installers: $LOGS/installers.log"
  ./tool/mac-app.sh > "$LOGS/mac.log" 2>&1 || die "the Mac app: $LOGS/mac.log"
  plutil -extract CFBundleShortVersionString raw app/build/macos/Build/Products/Release/Kinolet.app/Contents/Info.plist | grep -qx "$v" \
    || die "another version in the Mac app"
  echo "built"
  check
  echo "waiting for GitHub to build the Android app"
  wait $d || { grep STOP "$LOGS/android.log"; die "the Android app: $LOGS/android.log"; }
  # Only so that the file has a signature: the installer signs it again for the TV it goes to.
  "$DOTNET" run --project tool/sign -v quiet -- "app/build/tizen/tpk/com.rustampy.kinolet-$v.tpk" "$tpk" "$DEV/kinolet-release-cert" \
    > "$LOGS/sign.log" 2>&1 || die "the signature: $LOGS/sign.log"
  chmod 644 "$tpk"
  unzip -p "$tpk" tizen-manifest.xml | grep -q "version=\"$v\"" || die "another version in the .tpk"
  [ "$(unzip -l "$tpk" | grep -c 'signature.*\.xml')" = 2 ] || die "the .tpk is not signed"
  python3 -c "import sys; sys.exit(sys.argv[1].encode('utf-16le') not in open('installer/out/Kinolet-windows.exe','rb').read())" "$v" \
    || die "another version in the Windows installer"
  echo "$v $(git rev-parse HEAD)" > installer/out/ready
  echo "ready: $v. Nothing is published yet."
}

# The files of a release as GitHub holds them: checksum and name, like shasum's lines.
uploaded() { gh release view "v$1" -R "$REPO" --json assets --jq '.assets[]|"\(.digest|sub("sha256:";""))  \(.name)"'; }

publish() {
  local v=$1 notes files sha main draft f sum code
  notes=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
  sha=$(git rev-parse HEAD)
  [ -s "$notes" ] || die "no notes in $notes"
  [ "$(cat installer/out/ready 2>/dev/null)" = "$v $sha" ] || die "run: tool/release.sh prepare $v (the code changed since, or it never ended well)"
  [ -z "$(changed)" ] || { changed; die "not in the builds: these changes"; }
  # A file of a release is never replaced: GitHub's link then leads to nothing for minutes.
  # A draft is seen by nobody: one left by an upload that broke is gone on with.
  draft=$(gh release view "v$v" -R "$REPO" --json isDraft --jq .isDraft 2>/dev/null) || draft=
  [ "$draft" != false ] || die "v$v is on GitHub already"
  git fetch -q origin
  git merge-base --is-ancestor origin/main HEAD || die "origin/main has commits that are not here"
  git push -q origin HEAD:main
  echo "main: $(git rev-parse --short HEAD). Uploading about 250 MB, it can take several minutes"
  files=("Kinolet-TV-$v.tpk" Kinolet-android-tv.apk Kinolet-mac-apple.dmg Kinolet-mac-intel.dmg Kinolet-windows.exe Kinolet-for-mac.dmg)
  cd installer/out
  if [ -z "$draft" ]; then
    gh release create "v$v" -R "$REPO" --draft --target "$sha" --title "Kinolet $v" --notes-file "$notes"
  else
    gh release edit "v$v" -R "$REPO" --draft --target "$sha" --notes-file "$notes"
  fi
  # One at a time, each as often as it takes: a line that stalls once lost the whole upload (1.2.0).
  for f in "${files[@]}"; do
    sum=$(shasum -a 256 "$f")
    # Not grep -q: it leaves at the first match, gh is cut off, and pipefail called a whole file missing (1.2.4).
    for _ in 1 2 3 4 5 6; do
      uploaded "$v" | grep -xF "$sum" > /dev/null && break
      gh release upload "v$v" -R "$REPO" --clobber "$f" || sleep 5
    done
    uploaded "$v" | grep -xF "$sum" > /dev/null || die "did not upload: $f; v$v is still a draft, run publish again"
    echo "uploaded: $f"
  done
  cmp <(uploaded "$v" | sort) <(shasum -a 256 "${files[@]}" | sort) || die "a file arrived broken; v$v is still a draft"
  gh release edit "v$v" -R "$REPO" --draft=false --latest
  for f in "${files[@]}"; do
    for _ in 1 2 3 4 5; do
      code=$(curl -sIL -m 40 -o /dev/null -w '%{http_code}' "https://github.com/$REPO/releases/latest/download/$f") || true
      [ "$code" != 200 ] || break
      sleep 5
    done
    [ "$code" = 200 ] || die "no download: $f"
    echo "downloads: $f"
  done
  # The main folder (open in VS Code) follows, when it is on main and has no changes of its own in the way.
  main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
  git fetch -q origin
  if [ "$(git -C "$main" branch --show-current)" = main ] && git -C "$main" merge -q --ff-only origin/main; then
    echo "updated: $main"
  else
    echo "NOT updated: $main"
  fi
  echo "published: https://github.com/$REPO/releases/tag/v$v"
}

version() { [[ "${1:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "a version like 1.0.7"; }
case "${1:-}" in
  check) check ;;
  prepare) version "${2:-}"; prepare "$2" ;;
  publish) version "${2:-}"; [ -n "${3:-}" ] || die "the notes file is missing"; publish "$2" "$3" ;;
  *) sed -n '2,8p' "$ROOT/tool/release.sh"; exit 2 ;;
esac
