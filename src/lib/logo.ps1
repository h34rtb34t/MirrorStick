# logo.ps1 - draws a user-supplied PNG in the console: as a sharp Sixel image in Windows Terminal 1.22 or newer,
# and as colour blocks everywhere else. Pure PowerShell + System.Drawing to read the file; nothing to install.
# The C# below works on plain pixel arrays only (no drawing assemblies), so it compiles the same in Windows
# PowerShell 5.1 and PowerShell 7. Results are cached.

$script:MSLogoSource = @'
using System;
using System.Collections.Generic;
using System.Text;

public static class MSLogo
{
    static void Acc(byte[] px, int stride, int ix, int iy, double wgt, ref double r, ref double g, ref double b, ref double a)
    {
        int o = iy * stride + ix * 4;
        double al = px[o + 3];
        r += px[o + 2] * al / 255.0 * wgt; g += px[o + 1] * al / 255.0 * wgt; b += px[o] * al / 255.0 * wgt; a += al * wgt;
    }

    // Crop the empty border, scale to the wanted width (box average down, bilinear up) and composite on the terminal background.
    static void Prepare(byte[] px, int sw, int sh, int stride, int width, bool darkToLight, int bg, out int w, out int h, out byte[] rgb, out bool[] opaque)
    {
        int minX = sw, minY = sh, maxX = -1, maxY = -1;
        for (int y = 0; y < sh; y++)
            for (int x = 0; x < sw; x++)
                if (px[y * stride + x * 4 + 3] > 20) { if (x < minX) minX = x; if (x > maxX) maxX = x; if (y < minY) minY = y; if (y > maxY) maxY = y; }
        if (maxX < 0) { minX = 0; minY = 0; maxX = sw - 1; maxY = sh - 1; }
        int cw = maxX - minX + 1, ch = maxY - minY + 1;
        w = Math.Max(8, width);
        h = Math.Max(2, (int)Math.Round((double)ch * w / cw));
        double sx = (double)cw / w, sy = (double)ch / h;
        rgb = new byte[w * h * 3]; opaque = new bool[w * h];
        int br = (bg >> 16) & 255, bgc = (bg >> 8) & 255, bb = bg & 255;
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++)
            {
                double r = 0, g = 0, b = 0, a = 0;
                if (sx <= 1.0 && sy <= 1.0)
                {
                    double fx = minX + (x + 0.5) * sx - 0.5, fy = minY + (y + 0.5) * sy - 0.5;
                    int ix = (int)Math.Floor(fx), iy = (int)Math.Floor(fy); double ax = fx - ix, ay = fy - iy;
                    for (int dy = 0; dy < 2; dy++)
                        for (int dx = 0; dx < 2; dx++)
                        {
                            int xx = Math.Min(maxX, Math.Max(minX, ix + dx)), yy = Math.Min(maxY, Math.Max(minY, iy + dy));
                            double wgt = (dx == 0 ? 1 - ax : ax) * (dy == 0 ? 1 - ay : ay);
                            Acc(px, stride, xx, yy, wgt, ref r, ref g, ref b, ref a);
                        }
                }
                else
                {
                    double x0 = minX + x * sx, x1 = x0 + sx, y0 = minY + y * sy, y1 = y0 + sy, ws = 0;
                    for (int iy = (int)Math.Floor(y0); iy < Math.Ceiling(y1) && iy <= maxY; iy++)
                    {
                        double wy = Math.Min(y1, iy + 1) - Math.Max(y0, iy);
                        for (int ix = (int)Math.Floor(x0); ix < Math.Ceiling(x1) && ix <= maxX; ix++)
                        {
                            double wx = Math.Min(x1, ix + 1) - Math.Max(x0, ix);
                            double wgt = wx * wy; ws += wgt;
                            Acc(px, stride, ix, iy, wgt, ref r, ref g, ref b, ref a);
                        }
                    }
                    if (ws > 0) { r /= ws; g /= ws; b /= ws; a /= ws; }
                }
                // r,g,b are premultiplied, a is 0..255
                int i = y * w + x;
                if (darkToLight && a > 1)
                {
                    double ur = Math.Min(255, r * 255 / a), ug = Math.Min(255, g * 255 / a), ub = Math.Min(255, b * 255 / a);
                    double lum = (ur + ug + ub) / 3, mx = Math.Max(ur, Math.Max(ug, ub));
                    if (lum < 80 && mx < 100) { r = 236 * a / 255; g = 236 * a / 255; b = 236 * a / 255; }
                }
                rgb[i * 3] = (byte)Math.Min(255, r + br * (255 - a) / 255);
                rgb[i * 3 + 1] = (byte)Math.Min(255, g + bgc * (255 - a) / 255);
                rgb[i * 3 + 2] = (byte)Math.Min(255, b + bb * (255 - a) / 255);
                opaque[i] = a > 15;
            }
    }

    // ---- Sixel: median-cut palette of at most 48 colours, run-length encoded
    public static string Sixel(byte[] px, int sw, int sh, int stride, int width, bool darkToLight)
    {
        int w, h; byte[] rgb; bool[] op;
        Prepare(px, sw, sh, stride, width, darkToLight, 0x0C0C0C, out w, out h, out rgb, out op);
        Dictionary<int, int> counts = new Dictionary<int, int>();
        for (int i = 0; i < w * h; i++)
        {
            if (!op[i]) continue;
            int key = ((rgb[i * 3] >> 3) << 10) | ((rgb[i * 3 + 1] >> 3) << 5) | (rgb[i * 3 + 2] >> 3);
            int c; counts.TryGetValue(key, out c); counts[key] = c + 1;
        }
        List<List<int>> boxes = new List<List<int>>();
        boxes.Add(new List<int>(counts.Keys));
        while (boxes.Count < 48)
        {
            int bi = -1; long best = 0; int bch = 0;
            for (int b = 0; b < boxes.Count; b++)
            {
                if (boxes[b].Count < 2) continue;
                int[] mn = { 31, 31, 31 }, mx = { 0, 0, 0 };
                long pop = 0;
                foreach (int k in boxes[b])
                {
                    int[] c = { (k >> 10) & 31, (k >> 5) & 31, k & 31 };
                    for (int j = 0; j < 3; j++) { if (c[j] < mn[j]) mn[j] = c[j]; if (c[j] > mx[j]) mx[j] = c[j]; }
                    pop += counts[k];
                }
                for (int j = 0; j < 3; j++) { long score = (long)(mx[j] - mn[j]) * pop; if (score > best) { best = score; bi = b; bch = j; } }
            }
            if (bi < 0) break;
            List<int> box = boxes[bi]; int shift = (2 - bch) * 5;
            box.Sort(delegate (int a, int b) { return ((a >> shift) & 31).CompareTo((b >> shift) & 31); });
            long total = 0; foreach (int k in box) total += counts[k];
            long acc = 0; int cut = 0;
            for (; cut < box.Count - 1; cut++) { acc += counts[box[cut]]; if (acc * 2 >= total) { cut++; break; } }
            if (cut <= 0) cut = 1; if (cut >= box.Count) cut = box.Count - 1;
            boxes.RemoveAt(bi);
            boxes.Add(box.GetRange(0, cut)); boxes.Add(box.GetRange(cut, box.Count - cut));
        }
        int n = boxes.Count; int[] pr = new int[n], pg = new int[n], pb = new int[n];
        for (int b = 0; b < n; b++)
        {
            long sr = 0, sg = 0, sb = 0, pop = 0;
            foreach (int k in boxes[b])
            {
                int cnt = counts[k];
                sr += ((k >> 10) & 31) * cnt; sg += ((k >> 5) & 31) * cnt; sb += (k & 31) * cnt; pop += cnt;
            }
            if (pop == 0) pop = 1;
            pr[b] = (int)(sr / pop) * 8 + 4; pg[b] = (int)(sg / pop) * 8 + 4; pb[b] = (int)(sb / pop) * 8 + 4;
        }
        Dictionary<int, int> map = new Dictionary<int, int>();
        foreach (int k in counts.Keys)
        {
            int r = ((k >> 10) & 31) * 8 + 4, g = ((k >> 5) & 31) * 8 + 4, bl = (k & 31) * 8 + 4;
            int bestI = 0; long bestD = long.MaxValue;
            for (int b = 0; b < n; b++)
            {
                long d = (long)(r - pr[b]) * (r - pr[b]) + (long)(g - pg[b]) * (g - pg[b]) + (long)(bl - pb[b]) * (bl - pb[b]);
                if (d < bestD) { bestD = d; bestI = b; }
            }
            map[k] = bestI;
        }
        int[] idx = new int[w * h];
        for (int i = 0; i < w * h; i++)
        {
            if (!op[i]) { idx[i] = -1; continue; }
            idx[i] = map[((rgb[i * 3] >> 3) << 10) | ((rgb[i * 3 + 1] >> 3) << 5) | (rgb[i * 3 + 2] >> 3)];
        }
        StringBuilder sb2 = new StringBuilder();
        sb2.Append((char)27).Append("P0;1;0q\"1;1;").Append(w).Append(';').Append(h);
        for (int b = 0; b < n; b++)
            sb2.Append('#').Append(b).Append(";2;").Append(pr[b] * 100 / 255).Append(';').Append(pg[b] * 100 / 255).Append(';').Append(pb[b] * 100 / 255);
        for (int y0 = 0; y0 < h; y0 += 6)
        {
            bool first = true;
            for (int c = 0; c < n; c++)
            {
                int[] bits = new int[w]; bool any = false;
                for (int x = 0; x < w; x++)
                    for (int k = 0; k < 6 && y0 + k < h; k++)
                        if (idx[(y0 + k) * w + x] == c) { bits[x] |= (1 << k); any = true; }
                if (!any) continue;
                if (!first) sb2.Append('$');
                first = false;
                sb2.Append('#').Append(c);
                int i = 0;
                while (i < w)
                {
                    int j = i; while (j < w && bits[j] == bits[i]) j++;
                    int run = j - i; char ch = (char)(63 + bits[i]);
                    if (run > 3) sb2.Append('!').Append(run).Append(ch); else sb2.Append(ch, run);
                    i = j;
                }
            }
            sb2.Append('-');
        }
        sb2.Append((char)27).Append((char)92);
        return sb2.ToString();
    }

    // ---- colour blocks: every console row shows two image rows (upper half block, background = lower pixel)
    public static string Blocks(byte[] px, int sw, int sh, int stride, int cols, bool darkToLight)
    {
        int w, h; byte[] rgb; bool[] op;
        Prepare(px, sw, sh, stride, Math.Max(8, cols), darkToLight, 0x0C0C0C, out w, out h, out rgb, out op);
        if ((h & 1) == 1) h -= 1;
        StringBuilder sb = new StringBuilder(); char E = (char)27;
        for (int r = 0; r < h; r += 2)
        {
            for (int c = 0; c < w; c++)
            {
                int t = r * w + c, b = (r + 1) * w + c;
                bool ot = op[t], ob = op[b];
                if (ot && ob) sb.Append(E).Append("[38;2;").Append(rgb[t * 3]).Append(';').Append(rgb[t * 3 + 1]).Append(';').Append(rgb[t * 3 + 2]).Append('m')
                                .Append(E).Append("[48;2;").Append(rgb[b * 3]).Append(';').Append(rgb[b * 3 + 1]).Append(';').Append(rgb[b * 3 + 2]).Append('m').Append((char)0x2580);
                else if (ot) sb.Append(E).Append("[49m").Append(E).Append("[38;2;").Append(rgb[t * 3]).Append(';').Append(rgb[t * 3 + 1]).Append(';').Append(rgb[t * 3 + 2]).Append('m').Append((char)0x2580);
                else if (ob) sb.Append(E).Append("[49m").Append(E).Append("[38;2;").Append(rgb[b * 3]).Append(';').Append(rgb[b * 3 + 1]).Append(';').Append(rgb[b * 3 + 2]).Append('m').Append((char)0x2584);
                else sb.Append(E).Append("[0m ");
            }
            sb.Append(E).Append("[0m\n");
        }
        return sb.ToString();
    }
}
'@

function Initialize-MSLogo {
    if ('MSLogo' -as [type]) { return }
    Add-Type -TypeDefinition $script:MSLogoSource -Language CSharp -ErrorAction Stop
}

# reads a PNG (or any image Windows can open) into a straight-alpha BGRA byte array
function Read-MSImagePixels([string]$File) {
    Add-Type -AssemblyName System.Drawing
    $raw = New-Object System.Drawing.Bitmap $File
    $bmp = New-Object System.Drawing.Bitmap $raw.Width, $raw.Height, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.DrawImage($raw, 0, 0, $raw.Width, $raw.Height); $g.Dispose(); $raw.Dispose()
    $rect = New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $bytes = New-Object byte[] ($data.Stride * $bmp.Height)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $res = @{ Bytes = $bytes; Width = $bmp.Width; Height = $bmp.Height; Stride = $data.Stride }
    $bmp.UnlockBits($data); $bmp.Dispose()
    return $res
}

# ------------------------------------------------------------------ which terminal are we in
$script:MSTerm = $null
function Get-MSTerminal {
    if ($script:MSTerm) { return $script:MSTerm }
    $t = @{ Sixel = $false; CellW = 10; Why = '' }
    if (-not $env:WT_SESSION) { $t.Why = 'not Windows Terminal' }
    else {
        try {
            foreach ($proc in @(Get-Process -Name WindowsTerminal -ErrorAction SilentlyContinue)) {
                if ($proc.Path -match 'WindowsTerminal(?:Preview)?_(\d+)\.(\d+)\.') {
                    $maj = [int]$Matches[1]; $min = [int]$Matches[2]
                    if ($maj -gt 1 -or ($maj -eq 1 -and $min -ge 22)) { $t.Sixel = $true; $t.Why = ('Windows Terminal ' + $maj + '.' + $min); break }
                }
            }
            if (-not $t.Sixel -and -not $t.Why) { $t.Why = 'Windows Terminal older than 1.22, or version not readable' }
        } catch { $t.Why = 'could not read the terminal version' }
    }
    $script:MSTerm = $t
    return $t
}

# ------------------------------------------------------------------ cache + public function
function Get-MSLogoText {
    param([string]$File, [string]$Kind, [int]$Size, [bool]$DarkToLight)
    $fi = Get-Item -LiteralPath $File
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($fi.FullName + '|' + $fi.Length + '|' + $fi.LastWriteTimeUtc.Ticks + '|' + $Kind + '|' + $Size + '|' + $DarkToLight))).Replace('-', '').Substring(0, 20)
    $cacheDir = Join-Path (Get-MSDataDir) 'cache'
    $cf = Join-Path $cacheDir ('logo-' + $key + '.txt')
    if (Test-Path -LiteralPath $cf) { return [IO.File]::ReadAllText($cf, [Text.Encoding]::UTF8) }
    Initialize-MSLogo
    $img = Read-MSImagePixels $File
    if ($Kind -eq 'sixel') { $s = [MSLogo]::Sixel($img.Bytes, $img.Width, $img.Height, $img.Stride, $Size, $DarkToLight) }
    else { $s = [MSLogo]::Blocks($img.Bytes, $img.Width, $img.Height, $img.Stride, $Size, $DarkToLight) }
    try { [void][IO.Directory]::CreateDirectory($cacheDir); [IO.File]::WriteAllText($cf, $s, (New-Object Text.UTF8Encoding($false))) } catch { }
    return $s
}

# Draws the configured logo. Returns $true when something was drawn.
function Show-MSLogo {
    $cfg = Get-MSConfig
    if (-not $cfg.logo.enabled) { return $false }
    $file = [string]$cfg.logo.file
    if (-not $file -or -not (Test-Path -LiteralPath $file)) { return $false }
    $cols = 120; try { $cols = [Console]::WindowWidth } catch { }
    $term = Get-MSTerminal
    try {
        if ($term.Sixel) {
            $px = [int]([math]::Min(1060, [math]::Max(400, $cols * $term.CellW * 0.8)) / 40) * 40
            [Console]::Out.Write((Get-MSLogoText $file 'sixel' $px ([bool]$cfg.logo.darkToLight)) + "`n")
        } else {
            $c = [math]::Min(100, [math]::Max(40, $cols - 6))
            [Console]::Out.Write((Get-MSLogoText $file 'blocks' $c ([bool]$cfg.logo.darkToLight)))
        }
        return $true
    } catch { return $false }
}
