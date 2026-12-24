cd /c/Dev/tmp/live-generator-check/merged-8206a70; P=/c/Dev/Kokoroku-Heart-release-assets/PowerShell-7.7/pwsh.exe; T=C:/Dev/tmp/live-generator-check; F=$T/live-fixture-front; L=../suite-logs; mkdir -p $L; export KOKOROKU_ASSETS=$T/assets-main
r(){ n=$1; shift; nice -n 10 $P -NoProfile -File "$@" > $L/$n.log 2>&1; echo "$n exit $?: $(tail -1 $L/$n.log | cut -c1-160)"; }
s(){ r session-$1$2 tools/Test-LiveSession.ps1 -Assembly $T/package-final/KokoroLiveInput.dll -Tables $F/tables.bin -Scales $F/scales.bin -Pair $T/pair-8206a70 -Part $1 $2; }
( r verify Invoke-KokoroDevelopment.ps1; r main Test-Kokoroku.ps1 -Package $T/pair-8206a70 ) &
( r input tools/Test-LiveInput.ps1 -Assembly $T/package-final/KokoroLiveInput.dll; s Failure; s Failure -FollowPitch ) &
( for p in Document Talk Voices; do s $p; s $p -FollowPitch; done ) &
( for p in Pieces Long; do s $p; s $p -FollowPitch; done ) &
wait; date
