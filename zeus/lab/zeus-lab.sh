#!/bin/bash
# Zeus lab: one experiment a night on an Apple Silicon Mac, never a release.
#
# launchd runs this every 30 minutes (install.sh). Most times it does nothing. It starts a run only when
# the Mac is on mains power, has been left alone for a while, is inside the allowed hours, has room on
# the disk and has not run today (lab.py gate). Then it:
#   1. brings its own clone of the repo up to date with main (the clone lives in the lab folder; your
#      working copies are never touched),
#   2. rebuilds the dataset from the live Commons (nothing is stored between runs),
#   3. trains the next experiment in zeus/lab/plan.json on the Mac GPU with MLX and measures it,
#   4. pauses while someone is using the Mac or it is on battery, and stops at a time limit,
#   5. writes one result file and pushes it to the `lab` branch (results only, never main),
#   6. deletes everything the run left: adapters, checkpoints, dataset files, other cached models.
#
# Releases are made in the cloud (zeus/cloud/). Nothing here changes STATUS.md, BEST.json or the scorecard.
# Settings: KEY=value lines in ~/zeus-lab/config (see README.md). Logs: ~/zeus-lab/lab.log, run.log.
# Run by hand now, whatever the hour and even if a run already happened today:  bash zeus-lab.sh --now
# (still needs mains power and free disk; it does not pause while you use the Mac, because you started it).
# The whole script is one function so a `git reset` of this file mid-run cannot change what is running.
main() {
  set -uo pipefail
  LAB="${ZEUS_LAB_HOME:-$HOME/zeus-lab}"
  REPO="$LAB/olo-commons"
  RESULTS="$LAB/results-repo"
  LOG="$LAB/lab.log"
  LOCK="$LAB/.lock"
  REMOTE="https://github.com/Hashim57/olo-commons"
  export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
  export HF_HOME="$LAB/hf-cache"
  [ -f "$LAB/.zeus-lab" ] || { echo "not installed: run zeus/lab/install.sh first"; return 1; }
  NOW=0
  [ "${1:-}" = "--now" ] && NOW=1

  HOURS="0-7"; MIN_IDLE_MIN=15; MIN_FREE_GB=20; MAX_MINUTES=150; PAUSE_WHEN_ACTIVE=1
  if [ -f "$LAB/config" ]; then
    while IFS='=' read -r key value; do
      case "$key" in
        HOURS) HOURS="$value" ;;
        MIN_IDLE_MIN|MIN_FREE_GB|MAX_MINUTES|PAUSE_WHEN_ACTIVE) case "$value" in ''|*[!0-9]*) ;; *) eval "$key=$value" ;; esac ;;
      esac
    done < "$LAB/config"
  fi

  log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG"; [ "$NOW" = 1 ] && printf '%s\n' "$*"; return 0; }
  idle_ns() { ioreg -c IOHIDSystem 2>/dev/null | awk '/HIDIdleTime/ {print $NF; exit}'; }
  on_ac() { pmset -g batt 2>/dev/null | grep -q "'AC Power'"; }

  # One instance at a time; a lock older than 10 hours is stale.
  if [ -e "$LOCK" ] && [ -n "$(find "$LOCK" -mmin -600 2>/dev/null)" ]; then [ "$NOW" = 1 ] && echo "a lab run is already going (lock $LOCK)"; return 0; fi
  echo $$ > "$LOCK"
  KEEP_BASE=""; RAN=0
  finish() {
    # After every run, whatever happened to it, clean up and say how much space came back.
    if [ "$RAN" = 1 ] && [ -f "$REPO/zeus/lab/lab.py" ]; then
      freed="$(python3 "$REPO/zeus/lab/lab.py" clean --lab "$LAB" --keep-base "$KEEP_BASE" 2>&1)"
      log "clean-up: $freed"
    fi
    rm -f "$LOCK"
  }
  trap finish EXIT

  if [ ! -d "$REPO/.git" ]; then
    git clone -q --depth 1 "$REMOTE" "$REPO" >> "$LOG" 2>&1 || { log "clone failed"; return 1; }
  fi
  cd "$REPO" || return 1
  [ -f zeus/lab/lab.py ] || { log "this clone has no zeus/lab yet"; return 0; }

  # A result that could not be pushed last time (no network at the end of a run) goes up as soon as it can,
  # even on a day with no new run. Local check first, so this touches the network only when something waits.
  push_results() {
    local i
    for i in 1 2 3; do
      git -C "$RESULTS" push -q origin lab >> "$LOG" 2>&1 && { log "results pushed to the lab branch"; return 0; }
      sleep 60
    done
    log "push failed three times; the result stays in $RESULTS and goes up with the next call"
    return 1
  }
  if [ -d "$RESULTS/.git" ] && [ -n "$(git -C "$RESULTS" log --oneline -1 2>/dev/null)" ]; then
    if ! git -C "$RESULTS" rev-parse -q --verify refs/remotes/origin/lab > /dev/null \
       || [ -n "$(git -C "$RESULTS" log --oneline refs/remotes/origin/lab..HEAD 2>/dev/null)" ]; then
      push_results && git -C "$RESULTS" fetch -q origin lab > /dev/null 2>&1
    fi
  fi

  # Cheap checks first, so the usual every-30-minutes call costs nothing and touches no network.
  NOWFLAG=""; [ "$NOW" = 1 ] && NOWFLAG="--now"
  reason="$(python3 zeus/lab/lab.py gate --pmset "$(pmset -g batt 2>/dev/null)" --idle-ns "$(idle_ns)" \
    --free-kb "$(df -k "$LAB" | awk 'NR==2 {print $4}')" --hour "$(date +%H | sed 's/^0//')" --last-run "$LAB/last-run" \
    --hours "$HOURS" --min-idle-min "$MIN_IDLE_MIN" --min-free-gb "$MIN_FREE_GB" $NOWFLAG)" || { [ "$NOW" = 1 ] && echo "not starting: $reason"; return 0; }
  [ "$NOW" = 1 ] && PAUSE_WHEN_ACTIVE=0

  git fetch -q --depth 1 origin main >> "$LOG" 2>&1 || { log "fetch failed (offline?)"; return 0; }
  git reset -q --hard FETCH_HEAD >> "$LOG" 2>&1 || { log "could not move to the fetched main"; return 0; }
  COMMIT="$(git rev-parse --short HEAD)"

  # The results live on their own branch, in their own small clone.
  if [ ! -d "$RESULTS/.git" ]; then
    if git ls-remote --exit-code --heads "$REMOTE" lab > /dev/null 2>&1; then
      git clone -q --depth 1 --single-branch --branch lab "$REMOTE" "$RESULTS" >> "$LOG" 2>&1 || { log "could not clone the lab branch"; return 0; }
    else
      mkdir -p "$RESULTS/results" && git -C "$RESULTS" init -q && git -C "$RESULTS" checkout -q --orphan lab && git -C "$RESULTS" remote add origin "$REMOTE"
      printf '# Zeus lab results\n\nOne file per experiment, written by zeus/lab/zeus-lab.sh on a Mac. Experiments only: nothing here is a release, and the numbers compare with each other, not with the cloud scorecard.\n' > "$RESULTS/README.md"
    fi
  else
    git -C "$RESULTS" pull -q --rebase origin lab >> "$LOG" 2>&1 || true
  fi
  mkdir -p "$RESULTS/results"

  MEM_GB=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 ))
  CHIP="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
  CHOICE="$(python3 zeus/lab/lab.py next --plan zeus/lab/plan.json --results "$RESULTS/results" --mem-gb "$MEM_GB" --save "$LAB/experiment.json")" || { log "nothing to run: $CHOICE"; return 0; }
  NAME="$(printf '%s\n' "$CHOICE" | sed -n 1p)"
  KEEP_BASE="$(printf '%s\n' "$CHOICE" | sed -n 2p)"
  ARGS=()
  while IFS= read -r line; do ARGS+=("$line"); done < <(printf '%s\n' "$CHOICE" | sed 1,2d)
  OUT="zeus/out/lab-$NAME"
  date +%F > "$LAB/last-run"
  RAN=1
  log "starting $NAME on $CHIP, ${MEM_GB} GB, main at $COMMIT$([ "$NOW" = 1 ] && echo ", started by hand")"

  STATUS="failed"; PAUSED_MIN=0
  : > "$LAB/run.log"
  caffeinate -i -s -w $$ &
  {
    [ -d "$LAB/venv" ] || python3 -m venv "$LAB/venv"
    # shellcheck disable=SC1091
    . "$LAB/venv/bin/activate"
    pip -q install --upgrade pip && pip -q install mlx-lm requests
  } >> "$LAB/run.log" 2>&1 || { log "could not prepare the Python environment"; }

  if python3 zeus/validate_gold.py >> "$LAB/run.log" 2>&1 \
     && { python3 zeus/import_corpora.py --corpus vitaminc --n 1500 >> "$LAB/run.log" 2>&1 || echo "corpus import failed; Commons data only" >> "$LAB/run.log"; } \
     && { python3 zeus/build_dataset.py >> "$LAB/run.log" 2>&1 || python3 zeus/build_dataset.py --snapshot >> "$LAB/run.log" 2>&1; }; then
    rm -rf "$OUT"
    # Its own process group, so the whole training tree can be paused and resumed together.
    perl -e 'setpgrp(0,0); exec @ARGV' python3 zeus/train_mlx.py --out "$OUT" "${ARGS[@]}" >> "$LAB/run.log" 2>&1 &
    TP=$!
    ACTIVE_S=0; PAUSED_S=0; PAUSED=0
    while kill -0 "$TP" 2>/dev/null; do
      sleep 30
      idle_now="$(idle_ns)"
      idle_s=$(( ${idle_now:-0} / 1000000000 ))
      if [ "$PAUSED" = 0 ]; then
        ACTIVE_S=$((ACTIVE_S + 30))
        if [ "$PAUSE_WHEN_ACTIVE" = 1 ] && { [ "$idle_s" -lt 60 ] || ! on_ac; }; then
          kill -STOP -- "-$TP" 2>/dev/null && PAUSED=1 && log "paused: the Mac is in use or on battery"
        fi
      else
        PAUSED_S=$((PAUSED_S + 30))
        if [ "$idle_s" -ge 300 ] && on_ac; then kill -CONT -- "-$TP" 2>/dev/null; PAUSED=0; log "resumed"; fi
      fi
      if [ "$ACTIVE_S" -ge $((MAX_MINUTES * 60)) ] || [ "$PAUSED_S" -ge 21600 ]; then
        kill -CONT -- "-$TP" 2>/dev/null; kill -TERM -- "-$TP" 2>/dev/null; sleep 5; kill -KILL -- "-$TP" 2>/dev/null
        STATUS="time_limit"; log "stopped at the time limit"
        break
      fi
    done
    wait "$TP" 2>/dev/null; RC=$?
    PAUSED_MIN=$((PAUSED_S / 60))
    if [ "$STATUS" != "time_limit" ] && [ "$RC" = 0 ] && [ -f "$OUT/eval.json" ]; then STATUS="ok"; fi
  else
    echo "the gold check or the dataset build failed" >> "$LAB/run.log"
  fi

  FILE="$(python3 zeus/lab/lab.py record --experiment "$LAB/experiment.json" --status "$STATUS" --out "$OUT" --meta zeus/data/meta.json \
    --dest "$RESULTS/results" --chip "$CHIP" --mem-gb "$MEM_GB" --commit "$COMMIT" --paused-min "$PAUSED_MIN" --log "$LAB/run.log")"
  log "$NAME finished: $STATUS ($FILE)"
  if git -C "$RESULTS" add -A && git -C "$RESULTS" -c user.name="zeus-lab" -c user.email="zeus-lab@heliusnetwork.app" commit -q -m "lab: $NAME $STATUS"; then
    push_results
  fi
  return 0
}
main "$@"
exit $?
