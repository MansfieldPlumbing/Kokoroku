cd /c/Dev/tmp/live-generator-check; P=/c/Dev/Kokoroku-Heart-release-assets/PowerShell-7.7/pwsh.exe; export KOKOROKU_ASSETS=C:/Dev/tmp/live-generator-check/assets-main
w=story; for r in ab-old ../gen-edit; do $P -NoProfile -File ab.ps1 -Root C:/Dev/tmp/live-generator-check/$r -Which $w > ab-$w-$(basename $r).log 2>&1 & done; wait
cat ab-$w-*.log | cut -c1-200
