cd /c/Dev/tmp/generator-speed-builds; P=/c/Dev/Kokoroku-Heart-release-assets/PowerShell-7.7/pwsh.exe; X=C:/Dev/Kokoroku-generator-live-state/tools/Export-LiveGenerator.ps1; O=C:/Dev/tmp/generator-speed-builds; export KOKOROKU_ASSETS=C:/Dev/Kokoroku-Heart-release-assets
b(){ n=$1; shift; $P -NoProfile -File $X -OutputDirectory $O/$n -Work $O/$n-work "$@" > $n.log 2>&1; echo "$n exit $?"; tail -3 $n.log; grep -h Live $n-work/part*.log; sha256sum $n/*.so; }
for n in "$@"; do case $n in plain*) b $n;; next*) b $n -ContinuousFront -LiveState;; esac; done; date
