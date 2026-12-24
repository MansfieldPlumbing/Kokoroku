cd /c/Dev/tmp/generator-speed-builds; until grep -q "^main1 exit" "$1"; do sleep 10; done; export KOKOROKU_ASSETS=C:/Dev/Kokoroku-Heart-release-assets; P=/c/Dev/Kokoroku-Heart-release-assets/PowerShell-7.7/pwsh.exe
$P -NoProfile -File C:/Dev/tmp/ahead-src/tools/Export-LiveGenerator.ps1 -OutputDirectory C:/Dev/tmp/generator-speed-builds/ahead -Work C:/Dev/tmp/generator-speed-builds/next2-work -MergeOnly -ContinuousFront -CodeAhead 2>&1 | tail -8 && $P -NoProfile -File C:/Dev/Kokoroku-generator-live-state/tools/Set-LiveRun.ps1 -Emission C:/Dev/tmp/generator-speed-builds/ahead -Spans 8 2>&1 | tail -3; cmp ahead/input-ring.txt next2/input-ring.txt && echo ring-same; sha256sum ahead/*.so
python - <<'E'
import struct
c=open('ahead/emitted-code.bin','rb').read(); w=struct.unpack('<%dI'%(len(c)//4),c); a=[i*4 for i,x in enumerate(w) if (x&0xFFE0E0FF)==0xA600C000]; print(len(a),a[-2:],len(c),'ok' if a[-1]+8192+4096<len(c) else 'PAST END')
E
