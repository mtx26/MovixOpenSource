# L'annonce de « Mon année » ne se montre qu'en décembre : 15/12/2026, 20 h UTC.
MS=1797364800000
A shell settings put global auto_time 0; A shell settings put global auto_time_zone 0
A shell cmd alarm set-time $MS; echo "  alarm : $?"; A shell date
if ! A shell date | grep -q "Dec"; then A root; sleep 4; A wait-for-device; A shell date 121520002026; A shell date; fi
sleep 3; A shell date
ouvre; sleep 8; A shell date; foc accueil; p h-annee
