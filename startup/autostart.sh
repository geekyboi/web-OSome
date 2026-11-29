#!/bin/sh
# TV Home: open TV Home when the TV starts up, and every time it's switched on from standby.
#
# Started at boot by the Homebrew Channel (see install.sh). It keeps running in the
# background, listening to the TV's power state, because with LG's "Quick Start+" on,
# switching the TV on is a wake from standby rather than a fresh boot.
#
# Settings (edit here, then run install.sh again or restart the TV):
APP=net.local.tvhome
WAKE_DELAY=0       # seconds after the TV wakes before opening TV Home
BOOT_DELAY=0       # same, after a full start
GUARD=10           # for this many seconds after opening, re-open TV Home if the TV's
                   # own home screen or live TV takes over the screen (instead of waiting)
SKIP_IF_HDMI=0     # 1 = don't open TV Home if the TV woke up on an HDMI input
                   #     (e.g. a console turned the TV on over HDMI-CEC)
APP_GUARD=5        # for this many seconds, also take the screen back from an app the TV
                   # reopened by itself (Start-up "Last source" resumes e.g. Netflix). 0 = off.
                   # This also overrides switching on with an app button on the remote.
                   # Not once TV Home has been in front ~2 s: then it's an app you opened.
WAKE_WAIT=3        # on a wake from standby, wait this long for "Last source" to open TV Home
                   # before stepping in. 0 = open straight away (for Home Auto Launch).
STANDBY_PRELOAD=1  # 1 = when the TV goes to standby, load TV Home again hidden a few seconds after
                   # LG's Quick Start+ has closed it, so switching on is a quick relaunch (~0.4 s)
                   # rather than a fresh start (~2-5 s). 0 = off. Also off while
                   # /home/root/tvhome-no-preload exists.
MEM_LOW_MB=400     # when the TV has less than this much RAM free, close the background app used
                   # longest ago (one every 30 s until it's back above). Never the app in front, the
                   # one used last, LG's own apps or KEEP_APPS. 0 = off.
STANDBY_TIDY=1     # 1 = at standby, close background apps except the one used last (LG resumes
                   # that one at switch-on) and KEEP_APPS. 0 = off.
KEEP_APPS="spotify-beehive bbc.sounds.1.0"   # never closed (e.g. music that plays with the screen off)
# Both are also off while /home/root/tvhome-no-tidy exists.
# (LG's background services run at low priority just after a full start: see calm-boot.sh.)

LOG=/tmp/tvhome-autostart.log      # cleared when the TV restarts
PIDF=/tmp/tvhome-autostart.pid
RECENT=/tmp/tvhome-autostart.recent   # "<unix time> <app id>", when each app was last seen in front
STATEF=/tmp/tvhome-autostart.state
LUNA=${LUNA_SEND:-luna-send}

exec >>"$LOG" 2>&1
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }

# only one copy
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null; then
  log "already running (pid $(cat "$PIDF")), exiting"
  exit 0
fi
echo $$ > "$PIDF"
: > "$STATEF"            # empty = just started, so the first "Active" counts as a power-on
log "started (pid $$)"

open_home() {
  # On a wake, Start-up "Last source" usually opens TV Home itself: give it WAKE_WAIT seconds,
  # and only step in if something else is in front. Opening it as well strands LG's loading cover.
  if [ "$1" = wake ] && [ "$WAKE_WAIT" -gt 0 ]; then
    # Check twice a second rather than waiting the whole time: if an app LG resumed (e.g.
    # Netflix) is already in front, Last source isn't opening TV Home, so step in at once.
    w=0
    while :; do
      [ "$(cat "$STATEF" 2>/dev/null)" = Active ] || return   # switched off again
      fg=$(foreground)
      case "$fg" in
        "$APP") log "$APP in front after ${w} checks, nothing to do"; return ;;
        com.webos.app.hdmi*|airplay) log "woke on $fg, leaving it"; return ;;
        ""|com.webos.*|com.lge.*) ;;   # LG's cover or home: Last source may still be opening TV Home
        *) log "$fg resumed, opening $APP now"; break ;;
      esac
      [ $w -ge $((WAKE_WAIT * 2)) ] && { log "${fg:-nothing} in front after ${WAKE_WAIT}s"; break; }
      sleep 0.5 2>/dev/null || sleep 1; w=$((w+1))
    done
  fi
  # at a full start LG usually opens TV Home itself before this script runs: opening it again costs
  # a relaunch just as the TV is at its busiest
  if [ "$1" = boot ] && [ "$(foreground)" = "$APP" ]; then log "boot: $APP already in front"; return; fi
  # watcher restarted by hand (e.g. after an update) while the TV was on: leave the screen alone
  if [ "$1" = boot ] && [ "$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)" -gt 600 ]; then
    log "started while the TV was on, leaving the screen alone"; return
  fi
  if [ "$SKIP_IF_HDMI" = 1 ]; then
    fg=$(foreground)
    case "$fg" in
      com.webos.app.hdmi*) log "woke on $fg, leaving it"; return ;;
    esac
  fi
  launch guard
  # Rather than waiting a fixed time for the TV's own start-up to finish, open straight
  # away and take the screen back if the TV's home screen or live TV covers TV Home.
  # So is an app the TV reopened itself in the first APP_GUARD seconds. HDMI inputs and
  # anything later (an app you picked) are left alone.
  # Once TV Home has been in front for two checks in a row, another app is one you opened (e.g.
  # Netflix from a tile or the remote's button), not one the TV reopened: leave it, and stop
  # checking. TV Home keeps the screen black and ignores presses for 2.5 s after a guarded open,
  # so you can't open anything before then, and an app that opens sooner is LG's.
  i=0; seen=0
  while [ $i -lt "$GUARD" ]; do
    sleep 1; i=$((i+1))
    [ "$(cat "$STATEF" 2>/dev/null)" = Active ] || return   # switched off again
    fg=$(foreground)
    case "$fg" in
      "$APP") seen=$((seen+1)) ;;
      ""|com.webos.app.home|com.webos.app.livetv|com.webos.app.discovery|com.webos.app.lgchannels)
        log "${fg:-nothing} in front after ${i}s, opening again"; seen=0; launch guard ;;
      com.webos.app.hdmi*|airplay) log "$fg in front after ${i}s, leaving it"; return ;;   # inputs, and AirPlay waking the TV
      *) if [ $seen -ge 2 ]; then log "$fg opened after ${i}s, leaving it"; return
         elif [ $i -le "$APP_GUARD" ] || [ $seen = 1 ]; then log "$fg reopened after ${i}s, opening again"; seen=0; launch guard
         else log "$fg in front after ${i}s, leaving it"; return; fi ;;
    esac
  done
}

# After the TV goes to standby, LG's Quick Start+ (qbd) closes TV Home about 1 s later.
# Load it again hidden once that's done, if the TV is still off. LG sometimes closes it a second
# time a moment later (with the other apps), so check again after 10 s, up to 3 loads in all.
# Don't wait a fixed 5 s: LG can suspend the TV 5 s after standby, which freezes this before it
# loads anything. Watch for the close instead (up to 5 s), then give LG 1 s to finish its sweep.
running() { $LUNA -n 1 luna://com.webos.applicationManager/running '{}' </dev/null 2>/dev/null | grep -q "\"id\" *: *\"$APP\""; }
preload_hidden() {
  w=0
  while [ $w -lt 10 ] && running; do sleep 0.5 2>/dev/null || sleep 1; w=$((w+1)); done
  sleep 1
  n=0
  while :; do
    was_off "$(cat "$STATEF" 2>/dev/null)" || return
    [ -f /home/root/tvhome-no-preload ] && return
    running && return
    if [ $n -ge 3 ]; then log "standby: $APP closed again, giving up"; return; fi
    n=$((n+1))
    log "standby: loading $APP hidden (try $n)"
    $LUNA -n 1 luna://com.webos.applicationManager/launch "{\"id\":\"$APP\",\"preload\":\"full\"}" </dev/null >/dev/null 2>&1 ||
      log "hidden load failed"
    sleep 10
  done
}

# Memory: TV Home can't free other apps' RAM, but it can close the ones you've stopped using.
# With less than ~400 MB free, going back to an app or TV Home takes about twice as long
# (measured Nov 2026), because the TV is swapping. Apps are closed the normal way
# (closeByAppId), the same as the TV does itself; LG's system processes are never touched.
closable() {   # $1 = app id: a third-party app that isn't TV Home or in KEEP_APPS
  case "$1" in
    ""|"$APP"|com.webos.*|com.lge.*|com.palm.*|org.webosbrew.*|airplay) return 1 ;;
  esac
  for k in $KEEP_APPS; do [ "$k" = "$1" ] && return 1; done
  return 0
}
running_apps() {
  $LUNA -n 1 luna://com.webos.applicationManager/running '{}' </dev/null 2>/dev/null |
    sed 's/"id" *: *"/\n@/g' | sed -n 's/^@\([^"]*\)".*/\1/p'
}
seen_at() { sed -n "s/^\([0-9]*\) $1\$/\1/p" "$RECENT" 2>/dev/null | tail -n 1; }
note_front() {   # remember when this app was last in front
  [ -n "$1" ] || return
  { grep -v " $1\$" "$RECENT" 2>/dev/null; echo "$(date +%s) $1"; } > "$RECENT.tmp" && mv "$RECENT.tmp" "$RECENT"
}
last_used() {    # the closable app seen in front most recently
  sort -n "$RECENT" 2>/dev/null | while read -r t a; do closable "$a" && echo "$a"; done | tail -n 1
}
close_app() {
  log "$2: closing $1"
  $LUNA -n 1 luna://com.webos.applicationManager/closeByAppId "{\"id\":\"$1\"}" </dev/null >/dev/null 2>&1 ||
    log "close $1 failed"
}
mem_free_mb() { sed -n 's/^MemAvailable: *\([0-9]*\).*/\1/p' /proc/meminfo | awk '{print int($1/1024)}'; }

# Every 15 s while the TV is on: note the app in front, and if RAM is low close the background
# app that was in front longest ago (never seen in front counts as oldest).
mem_watch() {
  n=0
  while :; do
    sleep 15; n=$((n+1))
    case "$(cat "$STATEF" 2>/dev/null)" in Active|"Screen Saver") ;; *) continue ;; esac
    fg=$(foreground); note_front "$fg"
    [ "$MEM_LOW_MB" -gt 0 ] && [ $((n % 2)) = 0 ] || continue   # memory every 30 s
    [ -f /home/root/tvhome-no-tidy ] && continue
    [ "$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)" -gt 180 ] || continue   # not during start-up
    free=$(mem_free_mb); [ -n "$free" ] && [ "$free" -lt "$MEM_LOW_MB" ] || continue
    keep=$(last_used)
    pick=""; pt=""
    for a in $(running_apps); do
      closable "$a" && [ "$a" != "$fg" ] && [ "$a" != "$keep" ] || continue
      t=$(seen_at "$a"); t=${t:-0}
      if [ -z "$pt" ] || [ "$t" -lt "$pt" ]; then pick=$a; pt=$t; fi
    done
    [ -n "$pick" ] && close_app "$pick" "low memory (${free} MB free)"
  done
}

# At standby, close the background apps you aren't coming back to. LG resumes the app used last
# at switch-on, so that one stays (closing it was tried: a cold start behind LG's cover looks worse).
standby_tidy() {
  [ -f /home/root/tvhome-no-tidy ] && return
  keep=$(last_used)
  for a in $(running_apps); do
    was_off "$(cat "$STATEF" 2>/dev/null)" || return   # switched back on
    closable "$a" && [ "$a" != "$keep" ] && close_app "$a" "standby"
  done
}

# Copies of this script left over from an earlier start (e.g. the loop's subshell outliving a
# killed watcher) would act on power changes too. Stop any that aren't this one or its children.
stop_leftovers() {
  for d in /proc/[0-9]*; do
    p=${d#/proc/}
    [ "$p" = $$ ] && continue
    case "$(tr '\0' '\n' 2>/dev/null <"$d/cmdline" | sed -n 2p)" in   # "sh .../startup/autostart.sh"
      */startup/autostart.sh|startup/autostart.sh) ;;
      *) continue ;;
    esac
    pp=$(sed 's/.*) . \([0-9]*\).*/\1/' "$d/stat" 2>/dev/null)
    [ "$pp" = $$ ] && continue
    log "stopping leftover watcher (pid $p)"; kill "$p" 2>/dev/null
  done
}

foreground() {
  $LUNA -n 1 luna://com.webos.applicationManager/getForegroundAppInfo '{}' </dev/null 2>/dev/null |
    sed -n 's/.*"appId" *: *"\([^"]*\)".*/\1/p'
}

# Open TV Home. "guard": TV Home stays black and ignores presses for a moment (see open_home).
launch() {
  log "opening $APP"
  p=""; [ "$1" = guard ] && p=",\"params\":{\"guard\":$(date +%s)}"
  $LUNA -n 1 luna://com.webos.applicationManager/launch "{\"id\":\"$APP\"$p}" </dev/null >/dev/null 2>&1 ||
    log "launch failed"
}

# Power states that mean "the TV was off". Coming back to Active from these opens TV Home.
# (Not from "Screen Off" or "Screen Saver": the TV was on, e.g. playing music with the screen off.)
was_off() {
  case "$1" in
    ""|"Active Standby"|"Suspend"|"Power Off"|"Off"|"Standby") return 0 ;;
    *) return 1 ;;
  esac
}

stop_leftovers

# usually already done by TV Home's service, which starts earlier
sh "$(dirname "$0")/calm-boot.sh" &

mem_watch &

while true; do
  # Stream power-state changes. If the subscription drops (e.g. during start-up, before the
  # service is ready, or if it restarts), wait and subscribe again.
  $LUNA -i luna://com.webos.service.tvpower/power/getPowerState '{"subscribe":true}' 2>/dev/null |
  while read -r line; do
    st=$(echo "$line" | sed -n 's/.*"state" *: *"\([^"]*\)".*/\1/p')
    [ -z "$st" ] && continue
    last=$(cat "$STATEF" 2>/dev/null)
    [ "$st" = "$last" ] && continue
    echo "$st" > "$STATEF"
    log "power: ${last:-start} -> $st"
    if [ "$st" = "Active" ] && was_off "$last"; then
      if [ -z "$last" ]; then sleep "$BOOT_DELAY"; else sleep "$WAKE_DELAY"; fi
      if [ -z "$last" ]; then open_home boot & else open_home wake & fi   # in the background, so power changes keep being read meanwhile
    fi
    if [ "$STANDBY_PRELOAD" = 1 ] && [ -n "$last" ] && was_off "$st" && ! was_off "$last"; then
      preload_hidden &
      [ "$STANDBY_TIDY" = 1 ] && standby_tidy &
    fi
  done
  sleep 5
done
