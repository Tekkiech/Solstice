#!/bin/zsh
# Proves with the real app that it follows its settings file, exports correct wallpapers in bounded memory,
# leaves nothing behind when an export is cancelled, killed, refused or fails, and draws every state of its interface.
#
# Needs: a fresh Debug build of the app and hgtool. No permissions, no network. Takes about a minute.
# Every instance gets folders and a preferences suite of its own. The last check proves that the user's own
# settings, presets, pictures, preferences and wallpaper were not touched.
# Does not cover: how anything looks or feels, System Settings, the real lid. See docs/checklist.md.
#
#   scripts/gate.zsh            run everything
#   scripts/gate.zsh --keep     keep the output folder and print where it is
set -u
setopt NULL_GLOB
zmodload zsh/datetime
cd "$(dirname "$0")/.."
PRODUCTS=$PWD/build/DerivedData/Build/Products/Debug
APP=$PRODUCTS/HorizonGlass.app
BIN=$APP/Contents/MacOS/HorizonGlass
TOOL=$PRODUCTS/hgtool
VERSION=$(sed -nE 's/^ *MARKETING_VERSION: *"?([0-9.]+)"?.*/\1/p' project.yml | head -1)
KEEP=0; [[ ${1:-} == --keep ]] && KEEP=1
RUN=$$-$(date +%s)
SUITE=HorizonGlassGate-$RUN
T=$(mktemp -d); mkdir $T/results; : > $T/pids
BEGAN=$EPOCHREALTIME

[[ -x $BIN && -x $TOOL ]] || { echo "No Debug build. Run: xcodegen && xcodebuild -scheme HorizonGlass -configuration Debug -derivedDataPath build/DerivedData build"; exit 2; }
NEWER=$(find Sources Resources Tools project.yml xcconfig -newer $BIN -type f ! -name Info.plist ! -path 'Sources/Saver/*' ! -path 'Tools/saverhost/*' | head -1)
[[ -n $NEWER ]] && { echo "The build is older than $NEWER. Build first."; exit 2; }

cleanup() {
  local pid
  for pid in $(<$T/pids); do
    [[ $(ps -o comm= -p $pid 2>/dev/null) == $BIN ]] && kill -KILL $pid 2>/dev/null
  done
  mount | grep -q " on ${T:A}/small" && hdiutil detach -quiet -force $T/small
  rm -f ~/Library/Preferences/$SUITE-*.plist
  if (( KEEP )); then echo "Kept: $T"; else chmod -R u+w ${T:?}; rm -rf ${T:?}; fi
}
trap cleanup EXIT INT TERM

# --- Tools. Checks run side by side, each in a subshell with its own name ($ME), folders and results file.

typeset ME PID LOG OUT
use()    { ME=$1; LOG=$T/$ME/log/live.log; OUT=$T/$ME/out; mkdir -p $T/$ME/{support,log,out}; }
flags()  { print -rN -- --run-id $RUN-$ME --support-dir $T/$ME/support --log-dir $T/$ME/log --output-dir $OUT --defaults-suite $SUITE-$ME --no-updates --latitude 45 "$@"; }
run()    { local -a a=("${(@0)$(flags "$@")}"); $BIN "${(@)a:#}" >/dev/null 2>&1 & PID=$!; echo $PID >> $T/pids; }
has()    { grep -qE -- "$1" $LOG 2>/dev/null; }
wait_log() { local end=$(( EPOCHREALTIME + $2 )); while (( EPOCHREALTIME < end )); do has "$1" && return 0; sleep 0.03; done; has "$1"; }
ended()  { local end=$(( EPOCHREALTIME + $1 )); while (( EPOCHREALTIME < end )); do kill -0 $PID 2>/dev/null || return 0; sleep 0.05; done; return 1; }
empty()  { [[ -z $(ls -A $OUT 2>/dev/null) ]]; }
value()  { sed -nE "s/.*$1.*/\1/p" $LOG | tail -1; }
result() { # result <what> <exit status> [detail]
  if [[ $2 == 0 ]]; then echo "PASS  $1${3:+  ($3)}"; else echo "FAIL  $1${3:+  ($3)}"; tail -3 $LOG 2>/dev/null | cut -c26-220 | sed 's/^/        /'; fi >> $T/results/$ME
}
check()  { local what=$1; shift; "$@"; result $what $?; }
stop()   { kill -TERM $PID; wait $PID; }
wave()   { local name; for name in $@; do ( use $name; check_$name ) & done; wait $(jobs -p | grep -v '^\[') 2>/dev/null; wait; for name in $@; do cat $T/results/$name 2>/dev/null || echo "FAIL  $name reported nothing"; done | tee -a $T/all; }

# What the user owns. Compared before and after.
belongings() {
  local home=$HOME/Library dir
  for dir in "$home/Application Support/HorizonGlass"{," dev"} "$home/Logs/HorizonGlass"{," dev"} "$HOME/Pictures/HorizonGlass"; do
    [[ -d $dir ]] && find $dir -exec stat -f '%N %z %m' {} +
  done
  ls $home/Preferences | grep -i horizonglass
  for dir in tech.tekkiech.horizonglass{,.dev}; do defaults export $dir - 2>/dev/null | shasum; done
  shasum $home/"Application Support/com.apple.wallpaper/Store/Index.plist" 2>/dev/null
}

# --- Checks

check_live() { # started the way a user starts it
  local conf=$T/$ME/support/HorizonGlass.conf text
  local -a a=("${(@0)$(flags --hour 17.6)}")
  open -n -g $APP --args "${(@)a:#}"
  check "starts, version $VERSION" wait_log "launch run=$RUN-$ME version=$VERSION " 10
  PID=$(value 'pid=([0-9]+)'); echo $PID >> $T/pids
  check "GPU is ready" wait_log 'gpu .* ready=' 10
  check "draws the preview" wait_log 'preview horizon hour=17.60 .* gpu=' 5
  [[ $(ls $T/$ME/support/presets/*.conf | wc -l) -eq $(ls Resources/Presets/*.conf | wc -l) ]]; result "adds the starter presets" $?

  sed 's/^family=.*/family=crests/' $conf > $conf.new && mv $conf.new $conf   # as most editors save
  check "an atomic save is applied within 1 s" wait_log 'settings source=file family=crests' 1
  check "and drawn" wait_log 'preview crests' 2
  text=$(sed 's/^seed=.*/seed=4242/' $conf); print -r -- $text > $conf         # same file, written in place
  check "an in-place write is applied within 1 s" wait_log 'settings source=file family=crests seed=4242' 1
  text=$(sed 's/^horizon=.*/horizon=9/' $conf); print -r -- $text > $conf
  check "a value out of range is corrected and reported" wait_log 'horizon=0.85 .* issues=1' 1
  grep -q '^# horizon, ridges, depth or crests' $conf && grep -q '^horizon=9' $conf; result "the file itself is left as the user wrote it" $?
  kill -TERM $PID; ended 3; result "SIGTERM ends it" $?
  has 'quit clean=yes'; result "cleanly" $?
}

wallpaper() { # wallpaper <pictures> <pattern of the tag line>: the only thing in the folder, and correct
  local dir=$OUT/Gate info
  [[ $(ls -A $OUT) == Gate && $(ls -A $dir | tr '\n' ' ') == "Gate.heic manifest.json " ]]; result "$ME: one folder with the wallpaper and its manifest" $?
  info=$($TOOL inspect $dir/Gate.heic)
  [[ $info == *"frames $1 "*"depth 10  profile Display P3"* && $info == *$~2* ]]; result "$ME: pictures, depth, profile and tag read back" $? "${${(f)info}[2]}"
  [[ $(plutil -extract sha256 raw $dir/manifest.json) == $(shasum -a 256 $dir/Gate.heic | cut -d' ' -f1) && $(plutil -extract frames raw $dir/manifest.json) == $1 ]]
  result "$ME: the manifest matches the file" $?
}
check_solar() {
  run --export --export-name Gate --export-kind solar --export-size 5k --frames 8 --quit-after-export
  wait $PID; result "solar: exports and quits with 0" $?
  wallpaper 8 'tag solar  light 0  dark [0-9]  entries 8'
}
check_appearance() {
  run --export --export-name Gate --export-kind appearance --export-size 5k --quit-after-export
  wait $PID; result "appearance: exports and quits with 0" $?
  wallpaper 2 'tag apr  light 0  dark 1'
}
# A 6K picture is 81 MB of pixels. What still grows is ImageIO's copy of the file, about 5 MB a picture.
check_memory8()  { run --export --export-size 6k --frames 8 --quit-after-export; wait $PID; result "memory: 6K with 8 pictures" $? "peak $(value 'peak=([0-9]+)') MB"; }
check_memory24() {
  run --export --export-size 6k --frames 24 --quit-after-export; wait $PID; result "memory: 6K with 24 pictures" $? "peak $(value 'peak=([0-9]+)') MB"
}
memory() {
  use memory; local few=$(use memory8; value 'peak=([0-9]+)') many=$(use memory24; value 'peak=([0-9]+)')
  (( many > 0 && many < 600 )); result "stays under 600 MB" $?
  (( few > 0 && (many - few) < 120 )); result "grows by less than 7.5 MB a picture" $? "$(printf '%.1f' $(( (many - few) / 16.0 ))) MB"
  cat $T/results/memory | tee -a $T/all
}
check_cancel() {
  run --export --export-size 6k --frames 24 --test-cancel-after 1 --quit-after-export
  wait $PID; result "cancel: ends well" $?
  has 'export cancelled'; result "cancel: takes effect" $? "after $(value 'cancelled after ([0-9.]+)') s"
  check "cancel: nothing left behind" empty
}
check_sigterm() {
  run --export --export-size 6k --frames 24
  wait_log 'export frame 2/' 10; stop; result "SIGTERM while drawing: exits with 0" $?
  has 'quit clean=yes'; result "SIGTERM while drawing: cleans up first" $? "$(value 'waited=([0-9]+)') ms"
  check "SIGTERM while drawing: nothing left behind" empty
}
check_crash() {
  run --export --export-size 6k --frames 24
  wait_log 'export frame 2/' 10; kill -KILL $PID; wait $PID 2>/dev/null
  [[ -n $(print -r $OUT/.HorizonGlass-partial-*(D)) ]]; result "crash while drawing: leaves an unfinished folder" $?
  run; check "crash while drawing: the next launch removes it" wait_log 'sweep removed=1' 10
  check "crash while drawing: nothing left behind" empty
  stop
}
check_failure() {
  run --export --export-size 5k --frames 8 --test-fail-frame 2
  check "failed picture: reported" wait_log 'export failed after .*Picture 3 could not be drawn' 10
  check "failed picture: nothing left behind" empty
  kill -0 $PID; result "failed picture: the app keeps running" $?
  stop
}
check_readonly() {
  chmod 555 $OUT
  run --export --export-size 5k --frames 8
  check "read-only folder: says so and what to do" wait_log 'export failed after .*do not have permission.*Choose another folder' 5
  check "read-only folder: nothing left behind" empty
  stop
}
check_refused() { # a sandbox rule gives the app the same error as clicking Don't Allow
  local -a a=("${(@0)$(flags --export --export-size 5k --frames 8)}")
  sandbox-exec -p "(version 1)(allow default)(deny file* (subpath \"${OUT:A}\"))" $BIN "${(@)a:#}" >/dev/null 2>&1 & PID=$!; echo $PID >> $T/pids
  check "refused folder: says so and where to allow it" wait_log 'export failed after .*macOS does not let HorizonGlass save in .*Files & Folders' 5
  check "refused folder: nothing left behind" empty
  stop; result "refused folder: still quits cleanly" $?
}
check_full() { # a real disk with 12 MB
  hdiutil create -quiet -size 12m -fs HFS+ -volname HorizonGlassGate $T/small.dmg && mkdir -p $T/small && hdiutil attach -quiet -nobrowse -mountpoint $T/small $T/small.dmg
  result "full disk: test disk" $?
  OUT=$T/small/out; mkdir -p $OUT
  run --export --export-size 5k --frames 8
  check "full disk: says so before drawing" wait_log 'export failed after 0\.[0-9]+ s: Not enough space in' 5
  check "full disk: nothing left behind" empty
  stop
}
check_sleep() {
  run --export --export-name Gate --export-size 5k --frames 16 --test-sleep-after 1
  wait_log 'wake exporting=true' 10; result "sleep: noticed while drawing" $?
  local during=$(sed -n '/ sleep exporting/,/ wake exporting/p' $LOG | grep -c 'export frame')
  (( during <= 1 )); result "sleep: drawing pauses" $? "$during picture finished in 2 s"
  check "sleep: carries on after waking" wait_log 'export done frames=16' 20
  wallpaper 16 'tag solar  light 0  dark [0-9]*  entries 16'
  stop
}
check_cycles() {
  run --export-size 5k --frames 16 --test-cycles 10
  check "10 quick starts and cancels" wait_log 'cycles done' 30
  (( $(grep -c 'export start' $LOG) == 10 && $(grep -c 'export cancelled' $LOG) == 10 )); result "every one cancelled" $?
  check "nothing left behind" empty
  stop; result "still quits cleanly" $?
}
check_drags() {
  run --test-drags; wait $PID; result "drags: runs" $?
  has 'drags done passed=[0-9]+ failed=0'; result "drags: every control follows its own axis" $? "$(value 'passed=([0-9]+)') checks"
  grep 'drag FAILED' $LOG | cut -c26- >> $T/results/$ME
}
check_handover() { # from the screen saver to the desktop, played behind the wallpaper
  print 'family=crests' > $T/$ME/support/HorizonGlass.conf  # the only family that is fast enough to move so far
  run --test-handover $T/handover; wait $PID; result "handover: runs" $?
  has 'handover: first picture after [0-9]{1,2} ms'; result "handover: first picture at once" $? "$(value 'first picture after ([0-9]+)') ms"
  has 'handover: at rest pictures=[0-9]{3}'; result "handover: moves, then comes to rest" $? "$(value 'at rest pictures=([0-9]+)') pictures"
  has 'handover: started again, first window visible=false'; result "handover: makes way for a new run" $?
  has 'handover: test over windows=0 visible=false'; result "handover: leaves no window" $?
  [[ -s $T/handover/handover-rest.png ]] && ! cmp -s $T/handover/handover-start.png $T/handover/handover-rest.png; result "handover: start and rest differ" $?
}
check_saver() { # how the screen saver starts, filmed in a sandbox like macOS's
  local products=${BIN:h:h:h:h} saver=$T/$ME/HorizonGlass.saver film first one six
  local -a said
  ditto $products/HorizonGlass.saver $saver && mkdir -p $saver/Contents/Resources && print 'family=crests' > $saver/Contents/Resources/Look.conf
  codesign --force --sign - $saver 2>/dev/null; result "saver: test copy" $?
  said=("${(@f)$($products/SaverHost.app/Contents/MacOS/SaverHost $saver 2>/dev/null)}"); film=$said[1]
  [[ $film == G*W* && $film != *K* ]]; result "saver: starts with the wallpaper, not with black" $? "$film"
  first=${${film#*W from +}%% ms*}; [[ $first == <-> ]] && (( first < 200 )); result "saver: shows it at once" $? "$first ms"
  one=${${said[2]#memory }%% MB*} six=${${said[2]#*run, }%% MB*}; [[ $one == <-> && $six == <-> ]] && (( six < one + 20 )); result "saver: old views give back their memory" $? "$one MB after one run, $six MB after six"
  rm -rf ~/Library/Containers/tech.tekkiech.horizonglass.saverhost
}
check_snapshots() {
  local file blank=() colours
  run --snapshots $T/pictures --hour 17.6; wait $PID; result "snapshots: runs" $?
  has 'snapshots done captured=25 drawn=0'; result "snapshots: every state captured, glass included" $? "$(value 'captured=([0-9]+)') pictures"
  for file in $T/pictures/*.png; do
    sips -Z 48 -s format bmp $file --out $T/$ME/x.bmp >/dev/null 2>&1
    colours=$(xxd -p -c 4 $T/$ME/x.bmp | sort -u | wc -l)
    (( colours < 20 )) && blank+=${file:t}
  done
  (( ${#blank} == 0 )); result "snapshots: none is blank" $? "$blank"
}

# --- Run

belongings > $T/before
wave live solar appearance
wave memory24 cancel failure readonly refused
wave memory8 sigterm crash full
memory
wave sleep cycles drags
wave handover
wave saver
wave snapshots

use untouched
belongings > $T/after; diff $T/before $T/after > $T/diff; result "the user's files, preferences and wallpaper are untouched" $? "$(head -3 $T/diff | tr '\n' ' ')"
[[ -z $(grep -l 'wallpaper set' $T/*/log/live.log) ]]; result "no instance changed the wallpaper" $?
cat $T/results/untouched | tee -a $T/all

PASS=$(grep -c '^PASS' $T/all); FAIL=$(grep -c '^FAIL' $T/all)
printf '%d passed, %d failed, %.0f s\n' $PASS $FAIL $(( EPOCHREALTIME - BEGAN ))
exit $(( FAIL > 0 ))
