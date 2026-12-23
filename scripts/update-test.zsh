#!/bin/zsh
# Proves the in-app updater end to end, without the network: a wrong checksum, an ad-hoc signed app and an
# app signed with somebody else's certificate of the same name are refused and leave the app alone; a
# correct release replaces it and starts.
#
# Builds one Release signed with a throwaway certificate, as CI does with the real one. Every case gets a
# copy of its own, version 8.0.0 under a test bundle ID, and a feed that offers 9.0.0. Everything lives in
# a scratch folder. Your keychain list, certificate and settings are not touched. Takes about a minute.
set -u
setopt NULL_GLOB
zmodload zsh/datetime
cd "$(dirname "$0")/.."
T=$(mktemp -d); T=${T:A}
ID=tech.tekkiech.horizonglass.updatetest
KC=$T/test.keychain-db
mkdir $T/results
BEGAN=$EPOCHREALTIME
KEYCHAINS=$(security list-keychains -d user)

cleanup() {
  local log pid
  for log in $T/*/log/live.log; do
    for pid in $(sed -nE 's/.* launch run=.* pid=([0-9]+) .*/\1/p' $log); do
      [[ $(ps -o comm= -p $pid 2>/dev/null) == $T/* ]] && kill -KILL $pid 2>/dev/null
    done
  done
  security delete-keychain $KC 2>/dev/null
  rm -rf ~/Library/{Preferences,Caches,HTTPStorages}/$ID.*(N)
  rm -rf ${T:?}
}
trap cleanup EXIT INT TERM

result()   { if [[ $2 == 0 ]]; then echo "PASS  $ME: $1"; else echo "FAIL  $ME: $1"; tail -4 $LOG 2>/dev/null | cut -c26-220 | sed 's/^/        /'; fi >> $T/results/$ME; }
wait_log() { local end=$(( EPOCHREALTIME + $2 )); while (( EPOCHREALTIME < end )); do grep -qE -- "$1" $LOG 2>/dev/null && return 0; sleep 0.05; done; return 1; }
version()  { /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $1/Contents/Info.plist; }

# --- A certificate, somebody else's with the same name, and a Release build

certificate() { # certificate <file name>
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout $T/$1.key -out $T/$1.pem -days 2 -config <(cat <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = HorizonGlass
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
  ) 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey $T/$1.key -in $T/$1.pem -name HorizonGlass -out $T/$1.p12 -passout pass:test
}
sha1() { /usr/bin/openssl x509 -in $T/$1.pem -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :; }
certificate ours; certificate theirs
SIGNING_P12_BASE64=$(base64 -i $T/ours.p12) SIGNING_P12_PASSWORD=test DIST=$T/dist scripts/build-release.sh 9.0.0 > $T/build.log 2>&1 \
  || { echo "FAIL  release build"; grep -vE "Simulator|DVT" $T/build.log | tail -15; exit 1; }
security create-keychain -p test $KC && security unlock-keychain -p test $KC
for who in ours theirs; do security import $T/$who.p12 -k $KC -P test -T /usr/bin/codesign >/dev/null; done
security set-key-partition-list -S apple-tool:,apple: -s -k test $KC >/dev/null
typeset -A SIGNER=(ours $(sha1 ours) theirs $(sha1 theirs) adhoc -)

# --- Cases

copy_as() { # copy_as <folder> <version> <ours|theirs|adhoc>
  mkdir -p $1 && ditto $T/dist/HorizonGlass.app $1/HorizonGlass.app
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID.$ME" -c "Set :CFBundleShortVersionString $2" $1/HorizonGlass.app/Contents/Info.plist
  codesign --force --keychain $KC --sign $SIGNER[$3] $1/HorizonGlass.app 2>/dev/null
}
start() { # start <case> <signer of the installed copy> <signer of the download> [wrong checksum]
  ME=$1 LOG=$T/$1/log/live.log APP=$T/$1/Applications/HorizonGlass.app
  local feed=$T/$ME/feed name=HorizonGlass-9.0.0-arm64.zip
  mkdir -p $T/$ME/{support,log,out}
  copy_as $T/$ME/Applications 8.0.0 $2
  copy_as $feed 9.0.0 $3
  ( cd $feed && ditto -c -k --keepParent HorizonGlass.app $name && shasum -a 256 $name > $name.sha256 && rm -rf HorizonGlass.app )
  [[ -n ${4:-} ]] && echo "$(printf '0%.0s' {1..64})  $name" > $feed/$name.sha256
  cat > $feed/latest.json <<JSON
{"tag_name": "v9.0.0", "html_url": "https://example.invalid/", "draft": false, "prerelease": false, "assets": [
  {"name": "$name", "browser_download_url": "file://$feed/$name"},
  {"name": "$name.sha256", "browser_download_url": "file://$feed/$name.sha256"}]}
JSON
  open -n -g $APP --args --support-dir $T/$ME/support --log-dir $T/$ME/log --output-dir $T/$ME/out --defaults-suite $ID.$ME.suite --run-id $ME \
    --test-update-feed file://$feed/latest.json --test-install-update
}
refused() { # refused <log pattern> <what>
  wait_log "$1" 20; result "$2" $?
  sleep 1  # long enough for a swap to have happened
  [[ $(version $APP) == 8.0.0 ]] && codesign --verify --strict $APP 2>/dev/null; result "the app is still 8.0.0 and intact" $?
  [[ $(grep -c ' launch run=' $LOG) == 1 ]] && kill -0 $(sed -nE 's/.* launch run=.* pid=([0-9]+) .*/\1/p' $LOG) 2>/dev/null; result "and still running" $?
}
case_checksum() { start checksum ours ours wrong; refused 'install of 9\.0\.0 failed: .*does not match its checksum' "a wrong checksum is refused"; }
case_unsigned() { start unsigned ours adhoc; refused 'install of 9\.0\.0 failed: .*not signed with the HorizonGlass release certificate' "an ad-hoc signed download is refused"; }
case_impostor() { start impostor ours theirs; refused 'install of 9\.0\.0 failed: .*not signed with the HorizonGlass release certificate' "a certificate with the same name but another key is refused"; }
case_homemade() { start homemade adhoc ours; refused 'cannot install 9\.0\.0: This copy is signed ad-hoc' "a copy that cannot check signatures does not try"; }
case_release() {
  start release ours ours
  wait_log 'update: installed 9\.0\.0' 20; result "a correct release is installed" $?
  wait_log 'launch run=release version=9\.0\.0 ' 20; result "and started, version 9.0.0" $?
  wait_log 'update check: latest 9\.0\.0, this build 9\.0\.0, up to date' 10; result "which knows it is up to date" $?
  local -a pids=($(sed -nE 's/.* launch run=.* pid=([0-9]+) .*/\1/p' $LOG))
  (( ${#pids} == 2 )) && ! kill -0 $pids[1] 2>/dev/null && kill -0 $pids[2] 2>/dev/null; result "the old copy has quit, the new one runs" $?
  [[ $(version $APP) == 9.0.0 ]] && codesign --verify --strict $APP 2>/dev/null; result "the app on disk is 9.0.0 with a valid signature" $?
  [[ -z $(xattr -r $APP 2>/dev/null | grep quarantine) ]]; result "no quarantine flag, so no Open Anyway" $?
  [[ $(ls $T/$ME/Applications) == HorizonGlass.app ]]; result "nothing left next to it" $?
}
CASES=(checksum unsigned impostor homemade release)
for name in $CASES; do ( case_$name ) & done; wait
for name in $CASES; do cat $T/results/$name 2>/dev/null || echo "FAIL  $name reported nothing"; done | tee $T/all
ME=afterwards LOG=/dev/null
[[ $(security list-keychains -d user) == $KEYCHAINS ]]; result "your keychain list is as it was" $?
cat $T/results/afterwards | tee -a $T/all

PASS=$(grep -c '^PASS' $T/all); FAIL=$(grep -c '^FAIL' $T/all)
printf '%d passed, %d failed, %.0f s\n' $PASS $FAIL $(( EPOCHREALTIME - BEGAN ))
exit $(( FAIL > 0 ))
