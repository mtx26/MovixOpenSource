#!/bin/bash
# Sur la machine de GitHub : installe l'appli, donne les outils, joue tour/tour.sh. Images dans $IMAGES.
P=com.movix.tv; OUTILS=$(cd "$(dirname "$0")" && pwd); cd "$OUTILS/tour" || exit 1
A(){ adb "$@"; }
k(){ for x in "$@"; do A shell input keyevent KEYCODE_$x; sleep 0.4; done; }
D(){ local i; for i in $(seq "$1"); do k DPAD_$2; done; }                 # D 3 DOWN
bilan(){ curl -s http://127.0.0.1:8099/bilan | jq -r ".$1"; }
# Laisse 5 s aux images en route ; ce qui manque encore est noté, et la capture ne sera pas gardée en réserve.
p(){ local i; for i in $(seq 10); do [ "$(bilan encours)" = 0 ] && break; sleep 0.5; done; [ "$(bilan encours)" = 0 ] || echo "$1 : images encore en route" >> "$IMAGES/../incomplet.txt"
  A exec-out screencap -p > "$IMAGES/$1.png"; echo "  image $1"; }
vue(){ A shell 'uiautomator dump /sdcard/u.xml >/dev/null 2>&1; cat /sdcard/u.xml'; }
foc(){ echo "  focus $1: $(vue | tr '>' '\n' | grep -A3 'focused="true"' | grep -oE '(text|content-desc)="[^"]+"' | head -3 | tr '\n' ' ')"; }
attend(){ for i in $(seq "${2:-30}"); do vue | grep -q "$1" && return; sleep 1; done; echo "  ABSENT : $1"; p "absent-$((++ABSENTS))"; }
menu(){ k DPAD_LEFT; for i in $(seq 10); do vue | tr '>' '\n' | grep -A3 'focused="true"' | grep -q "\"$1\"" && { [ -n "${3:-}" ] && p "$3"; k DPAD_CENTER; sleep 2; return; }; k "${2:-DPAD_DOWN}"; done; echo "  menu $1 introuvable"; p "absent-$((++ABSENTS))"; }
long(){ A shell input keyevent --longpress KEYCODE_DPAD_CENTER; sleep 1; }
etat(){ curl -s "http://127.0.0.1:8099/$1" | head -c "${2:-600}"; echo; }  # etat etat/p1
met(){ curl -s -X PUT -H 'content-type: application/json' ${2:+-d "$2"} "http://127.0.0.1:8099/$1" >/dev/null; } # met etat/p1 '{"cle":"valeur"}'
lance(){ A shell am force-stop $P; A shell am start -n $P/.MainActivity >/dev/null; }
# Premier lancement : la télé se lie toute seule au compte fictif, puis demande parfois le profil (un seul OK sur Camille).
ouvre(){ lance; local i v choisi=; for i in $(seq 60); do v=$(vue); echo "$v" | grep -q 'text="Reprendre"' && { sleep 2; return; }
  [ -z "$choisi" ] && echo "$v" | grep -q 'text="Camille"' && { k DPAD_CENTER; choisi=1; sleep 3; }; sleep 1; done; echo "  ABSENT : accueil"; p "absent-$((++ABSENTS))"; }
ABSENTS=0
for i in $(seq 240); do [ "$(A shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 1; done
[ "$(A shell getprop sys.boot_completed | tr -d '\r')" = 1 ] || { echo "l'émulateur n'a pas démarré"; exit 1; }
A shell settings put global window_animation_scale 0; A shell cmd package list packages >/dev/null
A install -r "$APK" | tail -1; A shell cmd locale set-app-locales $P --locales "${LANGUE:-fr-FR}"; A logcat -c
. ./tour.sh; c=$?
A logcat -d -b crash > "$IMAGES/../plantages.txt"; grep -q "$P" "$IMAGES/../plantages.txt" && { echo "L'APPLI A PLANTÉ"; c=1; }
[ $ABSENTS = 0 ] || c=1
exit $c
