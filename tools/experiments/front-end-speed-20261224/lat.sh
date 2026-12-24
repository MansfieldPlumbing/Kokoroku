# The front end alone on the phone, silent, no generator call. PKS = package folders, W = worker counts. Usage: PKS="p-main" W="3 5" sh phone.sh
cd ${SRC:-C:/Dev/Kokoroku-front-end-speed}; export KOKOROKU_ASSETS=C:/Dev/Kokoroku-Heart-release-assets
A=C:/Dev/Kokoroku-Heart-release-assets; D=$A/front-end-speed; R=$A/android-reference; P=$A/PowerShell-7.7/pwsh.exe
lim(){ $P -NoProfile -File $R/adb.ps1 -Device VID_22D9 shell 'for c in 0 3 7; do printf "%s " $(cat /sys/devices/system/cpu/cpu$c/cpufreq/scaling_max_freq); done; cat /sys/class/thermal/thermal_zone102/temp; dumpsys battery | grep temperature' 2>&1 | tr -s ' \n' ' '; }
for w in $W; do for k in $PKS; do O=$D/phone/$k-w$w-$(date +%m%d-%H%M%S); mkdir -p $D/phone
  echo "-- $k workers=$w max clocks little/mid/prime, skin, battery before: $(lim)"
  timeout 330 $P -NoProfile -c "& ./student/Invoke-HeartUtterance.ps1 -Text ([IO.File]::ReadAllLines('$A/hexagon-sound/study/ch1-fast/heart.txt')) -Document 2 -FrontOnly -Silent -Workers $w -Composition Preferred -HeartDirectory $D/$k -CpuPackage $D/$k/Kokoroku.dll -ScalesPath $R/vector/scales.bin -PackingPath $R/packing.json -GeneratorAssembly $A/hexagon-sound/study/Generator-default.dll -Adb $R/adb.ps1 -OutputDirectory $O -Runs 2 -TimeoutSeconds 240" </dev/null > $O.log 2>&1
  echo "   after: $(lim)"
  sed 's/\x1b\[[0-9;]*m//g' $O/phone.log 2>/dev/null | grep -aE "DocumentPass=|Latency=|Reply=|ReplyFieldsSame=|GeneratorInputSHA256=|Passed=|WorkersReady" | sort -u | sed -E "s/(Each|Prepare)=[^ ]+ //g"
  sed 's/\x1b\[[0-9;]*m//g' $O.log | grep -iE "exception|error" | head -2 | cut -c1-200
done; done
