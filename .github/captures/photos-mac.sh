#!/bin/bash
logo(){ o=$(stat -f %z "$1" 2>/dev/null || echo 0); [ "$o" -lt 180000 ] && [ "$o" -gt 120000 ]; }
while :; do
  for q in /tmp/movix-photos/*.demande; do
    [ -e "$q" ] || continue; p=${q%.demande}; rm -f "$q"; n=0
    while :; do
      o=0; xcrun simctl io "$DEVICE" screenshot --type=png "$p.tmp" >/dev/null 2>&1 && ! logo "$p.tmp" && break
      n=$((n+1)); [ $n = 1 ] && { echo "$(date +%T) logo de démarrage à l'écran, ou photo impossible"; ps -axo lstart,comm | grep -E 'backboardd|PineBoard|launchd_sim|HeadBoard' | grep -v grep; }
      [ $n -ge 60 ] && { echo "$(date +%T) logo toujours là, photo rendue telle quelle"; break; }; sleep 5
    done
    [ -f "$p.tmp" ] && mv "$p.tmp" "$p"; echo "$(date +%T) photo de $o octets, $n attentes"
  done; sleep 0.1
done
