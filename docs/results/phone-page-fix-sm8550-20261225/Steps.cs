using System; using System.Collections.Generic; using System.IO; using System.Linq;
// Reads the whole-model package: the kernels in the library, and the lists of 32-byte steps in weights.bin.
public class Kernel { public long[] Data; public long Dy; }
public class Pair { public int LoAt, HiAt, Reg; public uint Value; }
public class Package {
    public byte[] So, W; public uint[] Code; public long Here; public Dictionary<long, Kernel> Kernels = new Dictionary<long, Kernel>();
    public Package(string so, string weights) {
        So = File.ReadAllBytes(so); W = File.ReadAllBytes(weights); Code = new uint[So.Length / 4]; Buffer.BlockCopy(So, 0, Code, 0, Code.Length * 4);
        for (int i = 0; i < Code.Length; i++) if ((Code[i] & 0xFFFF3FFF) == 0x6A490013) Here = 4L * i;
    }
    static bool Lo(uint u) { return (u & 0xFF200000) == 0x71200000; }
    static bool Hi(uint u) { return (u & 0xFF200000) == 0x72200000; }
    static uint Half(uint u) { return ((u >> 22) & 3) << 14 | (u & 0x3FFF); }
    // Every lo with the next hi of the same register, no more than 12 words on
    public List<Pair> Pairs() {
        var l = new List<Pair>();
        for (int i = 0; i < Code.Length; i++) if (Lo(Code[i])) { int r = (int)(Code[i] >> 16) & 31;
            foreach (int k in Enumerable.Range(i + 1, 8).Concat(new[] { i - 1 })) if (k > 0 && k < Code.Length && Hi(Code[k]) && ((Code[k] >> 16) & 31) == r) { l.Add(new Pair { LoAt = 4 * i, HiAt = 4 * k, Reg = r, Value = Half(Code[k]) << 16 | Half(Code[i]) }); break; } }
        return l;
    }
    public void Put(Pair p, uint v) { Set(p.LoAt, v & 0xFFFF); Set(p.HiAt, v >> 16); }
    void Set(int at, uint half) { uint u = (Code[at / 4] & ~0x00C03FFFu) | (half >> 14) << 22 | (half & 0x3FFF); Code[at / 4] = u; BitConverter.GetBytes(u).CopyTo(So, at); }
    public Kernel At(long f) {
        Kernel k; if (Kernels.TryGetValue(f, out k)) return k; k = null; bool matrix = false;
        if (f > 0 && f % 4 == 0 && f / 4 < Code.Length) for (long z = f / 4; z < Code.Length; z++) { if ((Code[z] & 0xFFE020FF) == 0x920000F0) { matrix = true; break; } if ((Code[z] & 0xFFE00000) == 0x52800000 || (Code[z] >> 16) == 0x961E) break; }
        if (matrix) k = Decode((int)(f / 4)); Kernels[f] = k; return k;
    }
    Kernel Decode(int i) {
        var r = new long[32]; r[2] = 1L << 50; var seen = new SortedSet<long>(); long dy = -1;
        while (true) { var n = (long[])r.Clone(); bool more = true;
            while (more) { uint u = Code[i++]; int d = (int)u & 31, s = (int)(u >> 16) & 31, t = (int)(u >> 8) & 31; more = (u & 0xC000) != 0xC000;
                if ((u & 0xF0000000) == 0xB0000000) { long v = ((u >> 21) & 127) << 9 | ((u >> 5) & 511); if (v >= 32768) v -= 65536; n[d] = r[s] + v; }
                else if (Lo(u)) n[s] = (n[s] & unchecked((long)0xFFFF0000)) | Half(u);
                else if (Hi(u)) n[s] = (n[s] & 0xFFFF) | (long)Half(u) << 16;
                else if ((u & 0xFFE00000) == 0xF3000000) n[d] = r[s] + unchecked((int)(uint)r[t]);
                else if ((u & 0xFFE020FF) == 0x920000F0) { if (Math.Abs(r[s]) > 1L << 40) throw new Exception("data address does not come from r0"); seen.Add(r[s]); long q = r[t] & -2048; if (dy >= 0 && dy != q) throw new Exception("two strides"); dy = q; }
                else if ((u & 0xFFE00000) == 0x52800000) return new Kernel { Data = seen.ToArray(), Dy = dy }; }
            r = n; }
    }
    public uint U(long at) { return BitConverter.ToUInt32(W, (int)at); }
    public string Study(long at, int steps) {
        var o = new StringWriter(); long[] pages = { 65536, 262144, 524288, 1 << 20, 1 << 21, 1 << 22 }; var hit = new int[6]; var tiles = new long[6]; var first = new int[6]; int matrix = 0; int inside = 0, notFast = 0; long widest = 0, most = 0; long top = 0; var shapes = new HashSet<long>();
        for (int i = 0; i < steps; i++) { long p = at + 32L * i; uint k = U(p); long f = U(p + 4) + Here; if (f >= So.Length) throw new Exception("step " + i + " leaves the library"); var m = At(f);
            if (m == null) { if ((k & 0x3F) == 0x1B && U(p + 4) == CopyAt) inside++; continue; }
            matrix++; shapes.Add(f); if ((k & 7) != 3 || (k >> 3 & 7) != 3 || U(p + 8) != U(p + 12)) { notFast++; continue; }
            long x = (int)U(p + 8); int c = (int)U(p + 24); widest = Math.Max(widest, m.Data[m.Data.Length - 1] - m.Data[0] + 2 * m.Dy + 4096); top = Math.Max(top, x + c * m.Dy + m.Data[m.Data.Length - 1] + m.Dy + 2047);
            for (int g = 0; g < 6; g++) { int n = 0; for (int t = 0; t < c; t++) foreach (long q in m.Data) { long a = (x + t * m.Dy + q) & -2048; if (a / pages[g] != (a + m.Dy + 2047) / pages[g]) { n++; break; } }
                if (n > 0) { if (hit[g]++ == 0) first[g] = i; tiles[g] += n; if (g == 3) most = Math.Max(most, n); } } }
        o.WriteLine("steps {0}, matrix {1} with {2} kernels, other shape {3}, copies inside fast memory {4}, widest reach {5} bytes, reads end at 0x{6:X}, most tiles in a step at 1 MB {7}", steps, matrix, shapes.Count, notFast, inside, widest, top, most);
        for (int g = 0; g < 6; g++) o.WriteLine("  pages of {0,4} KB: {1,6} steps cross, {2,7} tiles, first at step {3}", pages[g] / 1024, hit[g], tiles[g], first[g]); return o.ToString();
    }
    // For the tiles that cross: how far the products of one tile reach, and how many bytes they touch
    public string Reach(long at, int steps, long page) {
        var spans = new SortedDictionary<long, int>(); long bytes = 0; int n = 0; var firstAt = new List<string>();
        for (int i = 0; i < steps; i++) { long p = at + 32L * i; var m = At(U(p + 4) + Here); if (m == null) continue; long x = (int)U(p + 8); int c = (int)U(p + 24);
            for (int t = 0; t < c; t++) { bool cross = false; var set = new SortedSet<long>(); foreach (long q in m.Data) { long a = (x + t * m.Dy + q) & -2048; if (a / page != (a + m.Dy + 2047) / page) cross = true; for (long b = 0; b < m.Dy; b += 2048) { set.Add(a + b); set.Add(a + m.Dy + b); } set.Add(a + m.Dy); }
                if (!cross) continue; n++; long span = set.Max - set.Min + 2048; long k = (span + 65535) / 65536 * 64; int v; spans.TryGetValue(k, out v); spans[k] = v + 1; bytes += set.Count * 2048L; if (firstAt.Count < 3) firstAt.Add("step " + i + " tiles " + c + " x 0x" + x.ToString("X") + " dy 0x" + m.Dy.ToString("X") + " products " + m.Data.Length); } }
        return "page " + page / 1024 + " KB: " + n + " tiles, " + bytes / 1048576.0 + " MB touched; reach in KB: " + string.Join(", ", spans.Select(s => s.Key + " x" + s.Value)) + "\n  " + string.Join("\n  ", firstAt); }
    // How many tiles would cross a 4 MB page if all of fast memory were moved up by each multiple of 2 KB, and how far those tiles reach
    public string Shifts(long at, int steps, int room) {
        int N = room / 2048 + 1; var count = new int[N]; var wide = new long[N]; var pairs = new long[N];
        for (int i = 0; i < steps; i++) { long p = at + 32L * i; var m = At(U(p + 4) + Here); if (m == null) continue; long x = (int)U(p + 8); int c = (int)U(p + 24); long reach = m.Data[m.Data.Length - 1] - m.Data[0] + 2 * m.Dy + 2048;
            for (int t = 0; t < c; t++) { var hit = new HashSet<int>(); foreach (long q in m.Data.Select(v => v & -2048).Distinct()) { long a = (x + t * m.Dy + q) & -2048; for (long s = Math.Max(0, (1 << 22) - a - m.Dy); s < (1 << 22) - a && s / 2048 < N; s += 2048) { hit.Add((int)(s / 2048)); pairs[s / 2048]++; } }
                foreach (int s in hit) { count[s]++; wide[s] = Math.Max(wide[s], reach); } } }
        var o = new StringWriter(); foreach (int s in Enumerable.Range(0, N).OrderBy(s => count[s]).Take(12).Concat(Enumerable.Range(0, N).Where(s => wide[s] <= Math.Max(s, N - 1 - s) * 2048L).OrderBy(s => count[s]).Take(8))) o.WriteLine("shift {0,4} KB: {1,5} tiles cross, {2} products, widest reach {3} KB", s * 2, count[s], pairs[s], wide[s] / 1024); return o.ToString(); }
    public const long Page = 1L << 22;
    public int Groups(long f) { for (long z = f / 4; ; z++) { uint u = Code[z]; if ((u & 0xFF20001F) == 0x78000006) return (int)((u >> 5) & 0x1FF); if ((u & 0xFFE00000) == 0x52800000) throw new Exception("no group count"); } }
    static bool Crosses(long a, long dy) { return a / Page != (a + dy + 2047) / Page; }
    // The list with fast memory moved up by shift. A tile whose reads would cross a page gets its input copied to a slot below shift first.
    public byte[] Fix(long at, int steps, long shift, long slot, int slots, ref int count, ref string said) {
        var o = new MemoryStream(); var w = new BinaryWriter(o); int next = 0, split = 0, bounced = 0, copies = 0, made = 0; long bytes = 0;
        for (int i = 0; i < steps; i++) {
            long p = at + 32L * i; var s = new uint[8]; Buffer.BlockCopy(W, (int)p, s, 0, 32);
            for (int a = 0; a < 6; a++) if (((s[0] >> (3 * a)) & 7) == 3) s[2 + a] += (uint)shift;
            var m = At(s[1] + Here); if (m == null) { foreach (uint u in s) w.Write(u); made++; continue; }
            if (s[2] != s[3] || (s[0] & 63) != 27) throw new Exception("another shape of matrix step");
            long x = s[2]; int c = (int)s[6]; long plane = 4096L * Groups(s[1] + Here); int from = 0; bool any = false;
            Action<int, int, long> put = (t, n, data) => { var q = (uint[])s.Clone(); q[2] = q[3] = (uint)data; q[6] = (uint)n; q[7] = (uint)(s[7] + t * plane); foreach (uint u in q) w.Write(u); made++; };
            for (int t = 0; t < c; t++) {
                var pairs = m.Data.Select(q => (x + t * m.Dy + q) & -2048).ToArray(); if (!pairs.Any(a => Crosses(a, m.Dy))) continue;
                if (t > from) put(from, t - from, x + from * m.Dy);
                any = true; bounced++; from = t + 1; long low = pairs.Min(), to = slot * next; next = (next + 1) % slots; if (pairs.Max() - low + 2 * m.Dy > slot) throw new Exception("slot too small");
                var tiles = new SortedSet<long>(); foreach (long a in pairs) for (long b = 0; b < 2 * m.Dy; b += 2048) tiles.Add(a + b);
                long start = -1, end = -1;
                foreach (long a in tiles.Concat(new[] { long.MaxValue })) {
                    if (a == end) { end += 2048; continue; }
                    if (start >= 0) { foreach (uint u in new uint[] { 27, CopyAt, (uint)(to + start - low), (uint)start, (uint)(end - start), 0, 0, 0 }) w.Write(u); made++; copies++; bytes += end - start; }
                    start = a; end = a + 2048; }
                put(t, 1, x + t * m.Dy - low + to); }
            if (!any) { foreach (uint u in s) w.Write(u); made++; } else { split++; if (from < c) put(from, c - from, x + from * m.Dy); } }
        count = made; said = split + " steps split, " + bounced + " tiles copied first, " + copies + " copies, " + bytes / 1048576.0 + " MB"; return o.ToArray();
    }
    // Every product of every tile: where its two tiles of data really come from, its weights, tables and planes. Slots are followed through the copies.
    public IEnumerable<string> Reads(byte[] list, long at, int steps, long shift, bool strict) {
        var from = new Dictionary<long, long>();
        for (int i = 0; i < steps; i++) {
            var s = new uint[8]; Buffer.BlockCopy(list, (int)(at + 32L * i), s, 0, 32);
            if (strict && s[1] == CopyAt && (s[0] & 7) == 3 && s[2] < shift) { for (long b = 0; b < s[4]; b += 2048) from[s[2] + b] = s[3] + b; continue; }
            var m = At(s[1] + Here); if (m == null) { yield return "o" + s[0] + "," + s[1] + "," + string.Join(",", Enumerable.Range(0, 6).Select(k => ((s[0] >> (3 * k)) & 7) == 3 ? s[2 + k] - shift : s[2 + k])); continue; }
            long plane = 4096L * Groups(s[1] + Here);
            for (int t = 0; t < s[6]; t++) {
                long h = 17;
                foreach (long q in m.Data) {
                    long full = s[2] + t * m.Dy + q, a = full & -2048; if (strict && Crosses(a, m.Dy)) throw new Exception("still crosses at step " + i);
                    for (int z = 0; z < 2; z++) { long g = a + z * m.Dy, r; if (strict && g < shift) { if (!from.TryGetValue(g, out r)) throw new Exception("slot never filled"); g = r; } h = unchecked(h * 1000003 + g - shift); }
                    h = unchecked(h * 1000003 + (full & 2047)); }
                yield return "m" + s[1] + "," + h + "," + (s[4] - shift) + "," + (s[5] - shift) + "," + (s[7] + t * plane - shift); } }
    }
    public string Same(byte[] made, long newAt, int newSteps, long at, int steps, long shift) {
        long n = 0; using (var a = Reads(W, at, steps, 0, false).GetEnumerator()) using (var b = Reads(made, newAt, newSteps, shift, true).GetEnumerator())
            while (true) { bool x = a.MoveNext(), y = b.MoveNext(); if (x != y) throw new Exception("lengths differ after " + n); if (!x) break; if (a.Current != b.Current) throw new Exception("differs at " + n + ": " + a.Current + " | " + b.Current); n++; }
        return n + " tiles and other steps are the same; no read crosses 4 MB";
    }
    public uint CopyAt = uint.MaxValue;
}
