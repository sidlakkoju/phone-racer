#!/bin/bash
# Waits for something to finish or appear, and always ends.
#
#   tools/wait_for.sh pid <pid>...             until every process has exited
#   tools/wait_for.sh cmd <pattern>            until no other process matches (pgrep -f)
#   tools/wait_for.sh file <path>              until the file exists and isn't empty
#   tools/wait_for.sh log <path> <regex>       until a line of the file matches; prints it
#   tools/wait_for.sh url <url>                until the URL answers
#
# Exits 0 as soon as it happens, 124 after TIMEOUT seconds (default 600) with what it
# was still waiting for. PID=<pid> with file, log or url also stops, with 3, when that
# process has exited without producing it.
#
# Use `cmd` rather than `until ! pgrep -f build_web.sh; do sleep 5; done`: that shell's
# own command line contains the pattern, so pgrep always finds it and the loop never
# ends. This skips itself and every process it was started from.
set -uo pipefail

usage() { sed -n '4,8s/^# *//p' "$0" >&2; exit 2; }
(( $# >= 2 )) || usage
what=$1
shift
limit=${TIMEOUT:-600}
started=$SECONDS

ancestors=" "
p=$$
while [[ -n $p && $p != 0 ]]; do
  ancestors+="$p "
  p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
done

# The processes matching a pattern, without this script, its callers and its children.
matching() {
  local pid parent
  for pid in $(pgrep -f -- "$1"); do
    [[ $ancestors == *" $pid "* ]] && continue
    parent=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    [[ -z $parent || $parent == "$$" || $parent == "$BASHPID" ]] && continue
    printf '%s\n' "$pid"
  done
}

running() { kill -0 "$1" 2>/dev/null && [[ $(ps -o stat= -p "$1" 2>/dev/null) != Z* ]]; }

ready() {
  case $what in
    pid)  local p; for p in "$@"; do running "$p" && return 1; done; return 0 ;;
    cmd)  [[ -z $(matching "$1") ]] ;;
    file) [[ -s $1 ]] ;;
    log)  grep -m1 -E -- "$2" "$1" 2>/dev/null ;;
    url)  curl -fsS -o /dev/null --max-time 5 "$1" 2>/dev/null ;;
  esac
}

case $what in
  pid | cmd | file | url) ;;
  log) (( $# == 2 )) || usage ;;
  *) usage ;;
esac

while true; do
  gone=
  [[ -n ${PID:-} ]] && ! running "$PID" && gone=1
  ready "$@" && exit 0
  if [[ -n $gone && $what != pid && $what != cmd ]]; then
    echo "wait_for: process $PID exited without: $what $*" >&2
    exit 3
  fi
  if (( SECONDS - started >= limit )); then
    echo "wait_for: gave up after ${limit}s waiting for: $what $*" >&2
    [[ $what == cmd ]] && ps -o pid,etime,args -p "$(matching "$1" | paste -sd, -)" | cut -c1-140 | head -8 >&2
    exit 124
  fi
  sleep 0.5
done
