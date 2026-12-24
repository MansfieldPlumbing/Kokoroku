cd /c/Dev/tmp/live-generator-check; P=/c/Dev/Kokoroku-Heart-release-assets/PowerShell-7.7/pwsh.exe; export KOKOROKU_ASSETS=C:/Dev/tmp/live-generator-check/assets-main
for w in short story; do for r in ab-old ../gen-edit; do $P -NoProfile -File ab.ps1 -Root C:/Dev/tmp/live-generator-check/$r -Which $w > ab-$w-$(basename $r).log 2>&1 & done; wait; done
for w in short story; do diff <(grep -o "passages.*input=[0-9A-F]*" ab-$w-ab-old.log) <(grep -o "passages.*input=[0-9A-F]*" ab-$w-gen-edit.log) && echo "$w INPUT SAME $(grep -c input= ab-$w-ab-old.log)"; done
cut -c1-220 ab-short-*.log ab-story-*.log
