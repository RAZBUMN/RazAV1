# RazAV1 1.2.0: image subtitles [Blu-ray PGS] to text [SRT]
#
# The PGS track is copied out of the film [ffmpeg, .sup], read here [every display set: when it shows,
# when it goes, its bitmap and palette], each subtitle is turned into black text on white, enlarged 2x
# [OCR reads that best], read by the OCR built into Windows 10/11 [no download] and written as an SRT.
# Helper mode: -Mode ocr -Source <film> -OcrTracks "3:eng,5:rum" -OcrDir <folder> [-OcrTest 1]
#   writes sub_<n>.srt and sub_<n>.txt [OK|read|empty|uncertain|language or FAIL|reason] per track,
#   test mode: only the first minutes, test_<n>.txt with the lines read, for the window.

# the engine's small helpers, for when this runs as its own helper mode
if ($null -eq $Utf8) { $Utf8 = New-Object System.Text.UTF8Encoding($false) }
if ($null -eq (Get-Command Remove-Quiet -ErrorAction SilentlyContinue)) {
    function Remove-Quiet([string]$path) { try { if ($path -ne '' -and (Test-Path -LiteralPath $path)) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue } } catch { } }
}

$PgsSource = @'
using System;
using System.IO;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

public class PgsEvent
{
    public long Start;
    public long End;
    public int X;
    public int Y;
    public int W;
    public int H;
    public byte[] Ink;
    public bool Forced;
}

public static class PgsReader
{
    class Obj { public int W; public int H; public List<byte> Data = new List<byte>(); }
    class Comp { public int Id; public int X; public int Y; public bool Forced; }

    static int B16(byte[] a, int p) { return (a[p] << 8) | a[p + 1]; }
    static long B32(byte[] a, int p) { return ((long)a[p] << 24) | ((long)a[p + 1] << 16) | ((long)a[p + 2] << 8) | a[p + 3]; }

    // Every subtitle of a .sup file [times in 90 kHz ticks], at most maxEvents [0 = all]
    public static List<PgsEvent> Read(string path, int maxEvents)
    {
        byte[] a = File.ReadAllBytes(path);
        List<PgsEvent> res = new List<PgsEvent>();
        Dictionary<int, byte[]> palY = new Dictionary<int, byte[]>();
        Dictionary<int, byte[]> palA = new Dictionary<int, byte[]>();
        Dictionary<int, Obj> objs = new Dictionary<int, Obj>();
        List<Comp> comps = new List<Comp>();
        long setPts = 0;
        int palId = 0;
        bool palOnly = false;
        bool havePcs = false;
        PgsEvent open = null;
        string openKey = "";
        int p = 0;
        while (p + 13 <= a.Length)
        {
            if (a[p] != 0x50 || a[p + 1] != 0x47) { p++; continue; }
            long pts = B32(a, p + 2);
            int type = a[p + 10];
            int size = B16(a, p + 11);
            int d = p + 13;
            if (d + size > a.Length) { break; }
            if (type == 0x16 && size >= 11)
            {
                setPts = pts;
                palOnly = (a[d + 8] == 0x80);
                palId = a[d + 9];
                int n = a[d + 10];
                comps = new List<Comp>();
                int q = d + 11;
                for (int i = 0; i < n && q + 8 <= d + size; i++)
                {
                    Comp c = new Comp();
                    c.Id = B16(a, q);
                    int flags = a[q + 3];
                    c.Forced = (flags & 0x40) != 0;
                    c.X = B16(a, q + 4);
                    c.Y = B16(a, q + 6);
                    q += 8;
                    if ((flags & 0x80) != 0) { q += 8; }
                    comps.Add(c);
                }
                havePcs = true;
            }
            else if (type == 0x14 && size >= 2)
            {
                int id = a[d];
                if (!palY.ContainsKey(id)) { palY[id] = new byte[256]; palA[id] = new byte[256]; }
                for (int q = d + 2; q + 5 <= d + size; q += 5)
                {
                    int e = a[q];
                    palY[id][e] = a[q + 1];
                    palA[id][e] = a[q + 4];
                }
            }
            else if (type == 0x15 && size >= 4)
            {
                int id = B16(a, d);
                int seq = a[d + 3];
                if ((seq & 0x80) != 0 && size >= 11)
                {
                    Obj o = new Obj();
                    o.W = B16(a, d + 7);
                    o.H = B16(a, d + 9);
                    for (int q = d + 11; q < d + size; q++) { o.Data.Add(a[q]); }
                    objs[id] = o;
                }
                else if (objs.ContainsKey(id))
                {
                    for (int q = d + 4; q < d + size; q++) { objs[id].Data.Add(a[q]); }
                }
            }
            else if (type == 0x80 && havePcs)
            {
                havePcs = false;
                string key = "";
                foreach (Comp c in comps) { key += c.Id + "@" + c.X + "," + c.Y + ";"; }
                if (comps.Count == 0)
                {
                    if (open != null) { open.End = setPts; res.Add(open); open = null; openKey = ""; }
                }
                else if (palOnly && open != null && key == openKey)
                {
                    // a palette change of the same picture [a fade]: the same subtitle goes on
                }
                else
                {
                    PgsEvent ev = Build(comps, objs, palY, palA, palId);
                    if (ev != null)
                    {
                        if (open != null) { open.End = setPts; res.Add(open); }
                        ev.Start = setPts;
                        open = ev;
                        openKey = key;
                    }
                }
                if (maxEvents > 0 && res.Count >= maxEvents) { break; }
            }
            p = d + size;
        }
        if (open != null && (maxEvents == 0 || res.Count < maxEvents)) { open.End = open.Start + 5 * 90000; res.Add(open); }
        return res;
    }

    static byte[] Decode(Obj o)
    {
        byte[] px = new byte[o.W * o.H];
        for (int k = 0; k < px.Length; k++) { px[k] = 0xFF; }
        List<byte> d = o.Data;
        int i = 0, x = 0, y = 0;
        while (i < d.Count && y < o.H)
        {
            byte b = d[i++];
            if (b != 0) { if (x < o.W) { px[y * o.W + x] = b; } x++; continue; }
            if (i >= d.Count) { break; }
            byte f = d[i++];
            if (f == 0) { x = 0; y++; continue; }
            int len;
            int color = 0;
            int mode = f & 0xC0;
            if (mode == 0x00) { len = f & 0x3F; }
            else if (mode == 0x40) { if (i >= d.Count) { break; } len = ((f & 0x3F) << 8) | d[i++]; }
            else if (mode == 0x80) { if (i >= d.Count) { break; } len = f & 0x3F; color = d[i++]; }
            else { if (i + 1 >= d.Count) { break; } len = ((f & 0x3F) << 8) | d[i++]; color = d[i++]; }
            for (int k = 0; k < len; k++) { if (x < o.W) { px[y * o.W + x] = (byte)color; } x++; }
        }
        return px;
    }

    // The subtitle as ink [0 = paper, 255 = text]: the bright fill is the text, a dark outline is not
    static PgsEvent Build(List<Comp> comps, Dictionary<int, Obj> objs, Dictionary<int, byte[]> palY, Dictionary<int, byte[]> palA, int palId)
    {
        if (!palY.ContainsKey(palId)) { return null; }
        byte[] py = palY[palId];
        byte[] pa = palA[palId];
        int x0 = int.MaxValue, y0 = int.MaxValue, x1 = 0, y1 = 0;
        bool forced = false;
        foreach (Comp c in comps)
        {
            if (!objs.ContainsKey(c.Id)) { continue; }
            Obj o = objs[c.Id];
            x0 = Math.Min(x0, c.X); y0 = Math.Min(y0, c.Y);
            x1 = Math.Max(x1, c.X + o.W); y1 = Math.Max(y1, c.Y + o.H);
            if (c.Forced) { forced = true; }
        }
        if (x0 == int.MaxValue || x1 <= x0 || y1 <= y0) { return null; }
        int w = x1 - x0, h = y1 - y0;
        if ((long)w * h > 16000000L) { return null; }
        byte[] yy = new byte[w * h];
        byte[] aa = new byte[w * h];
        int[] hist = new int[256];
        int opaque = 0;
        foreach (Comp c in comps)
        {
            if (!objs.ContainsKey(c.Id)) { continue; }
            Obj o = objs[c.Id];
            byte[] px = Decode(o);
            for (int j = 0; j < o.H; j++)
            {
                for (int i = 0; i < o.W; i++)
                {
                    int idx = px[j * o.W + i];
                    int t = (c.Y - y0 + j) * w + (c.X - x0 + i);
                    yy[t] = py[idx];
                    aa[t] = pa[idx];
                    if (pa[idx] >= 128) { hist[py[idx]]++; opaque++; }
                }
            }
        }
        if (opaque < 20) { return null; }
        // the darkest and brightest opaque tones [2% and 98%]: text and outline
        int lo = 0, hi = 255, cum = 0;
        for (int v = 0; v < 256; v++) { cum += hist[v]; if (cum >= opaque * 0.02) { lo = v; break; } }
        cum = 0;
        for (int v = 255; v >= 0; v--) { cum += hist[v]; if (cum >= opaque * 0.02) { hi = v; break; } }
        bool twoTone = (hi - lo) >= 40;
        double thr = (lo + hi) / 2.0;
        byte[] ink = new byte[w * h];
        for (int t = 0; t < ink.Length; t++)
        {
            double v = aa[t] / 255.0;
            if (twoTone)
            {
                double s = (yy[t] - (thr - 16.0)) / 32.0;
                if (s < 0) { s = 0; } else if (s > 1) { s = 1; }
                v *= s;
            }
            ink[t] = (byte)Math.Round(v * 255.0);
        }
        PgsEvent ev = new PgsEvent();
        ev.X = x0; ev.Y = y0; ev.W = w; ev.H = h; ev.Ink = ink; ev.Forced = forced;
        return ev;
    }

    public const int Pad = 16;

    // The text rows of a subtitle [y0, y1 pairs]: runs of rows with ink, split at empty rows. Thin runs
    // [accents, dots, specks] join the nearest row.
    public static int[] Bands(PgsEvent ev)
    {
        int W = ev.W, H = ev.H;
        List<int[]> b = new List<int[]>();
        int start = -1;
        for (int y = 0; y < H; y++)
        {
            bool on = false;
            int o = y * W;
            for (int x = 0; x < W; x++) { if (ev.Ink[o + x] > 96) { on = true; break; } }
            if (on) { if (start < 0) start = y; }
            else if (start >= 0) { b.Add(new int[] { start, y }); start = -1; }
        }
        if (start >= 0) b.Add(new int[] { start, H });
        int maxH = 0;
        foreach (int[] r in b) maxH = Math.Max(maxH, r[1] - r[0]);
        bool merged = true;
        while (merged && b.Count > 1)
        {
            merged = false;
            for (int i = 0; i < b.Count; i++)
            {
                if (b[i][1] - b[i][0] >= maxH * 0.4) continue;
                int j;
                if (i == 0) j = 1;
                else if (i == b.Count - 1) j = i - 1;
                else j = (b[i][0] - b[i - 1][1] <= b[i + 1][0] - b[i][1]) ? i - 1 : i + 1;
                int lo = Math.Min(b[i][0], b[j][0]), hi = Math.Max(b[i][1], b[j][1]);
                b[Math.Min(i, j)] = new int[] { lo, hi };
                b.RemoveAt(Math.Max(i, j));
                merged = true;
                break;
            }
        }
        int[] res = new int[b.Count * 2];
        for (int i = 0; i < b.Count; i++) { res[2 * i] = b[i][0]; res[2 * i + 1] = b[i][1]; }
        return res;
    }

    // Columns with ink in rows y0..y1
    public static int InkCols(PgsEvent ev, int y0, int y1)
    {
        int W = ev.W, n = 0;
        for (int x = 0; x < W; x++)
        {
            for (int y = y0; y < y1; y++) { if (ev.Ink[y * W + x] > 96) { n++; break; } }
        }
        return n;
    }

    // The share of the ink columns of rows y0..y1 that no word the OCR read covers [rects: x, y, w, h in
    // the saved picture, made with pad and scale]. A word the OCR left out leaves its ink uncovered.
    public static double Uncovered(PgsEvent ev, int y0, int y1, double[] rects, double scale)
    {
        int W = ev.W;
        bool[] cov = new bool[W];
        for (int i = 0; i + 3 < rects.Length; i += 4)
        {
            double cy = ((rects[i + 1] + rects[i + 3] / 2.0) - Pad) / scale;
            if (cy < y0 - 2 || cy > y1 + 2) continue;
            int a = (int)Math.Floor((rects[i] - Pad) / scale) - 2;
            int c = (int)Math.Ceiling((rects[i] + rects[i + 2] - Pad) / scale) + 2;
            for (int x = Math.Max(0, a); x < Math.Min(W, c); x++) cov[x] = true;
        }
        int ink = 0, unc = 0;
        for (int x = 0; x < W; x++)
        {
            bool has = false;
            for (int y = y0; y < y1; y++) { if (ev.Ink[y * W + x] > 96) { has = true; break; } }
            if (has) { ink++; if (!cov[x]) unc++; }
        }
        return ink == 0 ? 0.0 : (double)unc / ink;
    }

    // One text row of a subtitle on its own [the rows around it left out], trimmed to its ink
    public static PgsEvent Crop(PgsEvent ev, int y0, int y1)
    {
        int W = ev.W;
        int x0 = W, x1 = -1;
        for (int y = y0; y < y1; y++)
        {
            for (int x = 0; x < W; x++) { if (ev.Ink[y * W + x] > 0) { if (x < x0) x0 = x; if (x > x1) x1 = x; } }
        }
        if (x1 < 0) return null;
        int m = Math.Max(2, (y1 - y0) / 6);
        int cx0 = Math.Max(0, x0 - m), cx1 = Math.Min(W, x1 + 1 + m);
        PgsEvent c = new PgsEvent();
        c.W = cx1 - cx0; c.H = (y1 - y0) + 2 * m;
        c.X = ev.X + cx0; c.Y = ev.Y + y0 - m; c.Start = ev.Start; c.End = ev.End; c.Forced = ev.Forced;
        c.Ink = new byte[c.W * c.H];
        for (int y = y0; y < y1; y++) Buffer.BlockCopy(ev.Ink, y * W + cx0, c.Ink, (y - y0 + m) * c.W, c.W);
        return c;
    }

    // rc13: runs of ink columns in rows y0..y1 that no word covers [xr: covered x0, x1 pairs in this
    // picture's pixels]. Ink closer than gap stays one run. Returns x0, x1, ink columns per run.
    public static int[] UncoveredRuns(PgsEvent ev, int y0, int y1, double[] xr, int gap)
    {
        int W = ev.W;
        bool[] cov = new bool[W];
        for (int i = 0; i + 1 < xr.Length; i += 2)
        {
            int a = (int)Math.Floor(xr[i]) - 1, b = (int)Math.Ceiling(xr[i + 1]) + 1;
            for (int x = Math.Max(0, a); x < Math.Min(W, b); x++) cov[x] = true;
        }
        List<int> r = new List<int>();
        int s = -1, e = -1, n = 0;
        for (int x = 0; x < W; x++)
        {
            bool ink = false;
            for (int y = y0; y < y1; y++) { if (ev.Ink[y * W + x] > 96) { ink = true; break; } }
            if (!ink) continue;
            if (cov[x]) { if (s >= 0) { r.Add(s); r.Add(e + 1); r.Add(n); s = -1; } continue; }
            if (s >= 0 && x - e > gap) { r.Add(s); r.Add(e + 1); r.Add(n); s = -1; }
            if (s < 0) { s = x; n = 0; }
            e = x; n++;
        }
        if (s >= 0) { r.Add(s); r.Add(e + 1); r.Add(n); }
        return r.ToArray();
    }

    // rc13: a piece of a subtitle [x0..x1 of rows y0..y1] on its own, with a blank border
    public static PgsEvent CropX(PgsEvent ev, int x0, int x1, int y0, int y1)
    {
        x0 = Math.Max(0, x0); x1 = Math.Min(ev.W, x1); y0 = Math.Max(0, y0); y1 = Math.Min(ev.H, y1);
        if (x1 - x0 < 2 || y1 - y0 < 2) return null;
        int m = Math.Max(2, (y1 - y0) / 6);
        PgsEvent c = new PgsEvent();
        c.W = (x1 - x0) + 2 * m; c.H = (y1 - y0) + 2 * m;
        c.X = ev.X + x0 - m; c.Y = ev.Y + y0 - m; c.Start = ev.Start; c.End = ev.End; c.Forced = ev.Forced;
        c.Ink = new byte[c.W * c.H];
        for (int y = y0; y < y1; y++) Buffer.BlockCopy(ev.Ink, y * ev.W + x0, c.Ink, (y - y0 + m) * c.W + m, x1 - x0);
        return c;
    }

    // rc13: other versions of a picture for a second try: 1 = hard edges [no soft outline], 2 = thicker
    // strokes [each pixel the darkest of its 3x3 neighbours]
    public static PgsEvent Variant(PgsEvent ev, int mode)
    {
        PgsEvent c = new PgsEvent();
        c.W = ev.W; c.H = ev.H; c.X = ev.X; c.Y = ev.Y; c.Start = ev.Start; c.End = ev.End; c.Forced = ev.Forced;
        c.Ink = new byte[ev.Ink.Length];
        if (mode == 1) { for (int i = 0; i < ev.Ink.Length; i++) c.Ink[i] = (byte)(ev.Ink[i] > 80 ? 255 : 0); return c; }
        for (int y = 0; y < ev.H; y++)
        {
            for (int x = 0; x < ev.W; x++)
            {
                int mx = 0;
                for (int dy = -1; dy <= 1; dy++)
                {
                    int yy = y + dy; if (yy < 0 || yy >= ev.H) continue;
                    for (int dx = -1; dx <= 1; dx++)
                    {
                        int xx = x + dx; if (xx < 0 || xx >= ev.W) continue;
                        int v = ev.Ink[yy * ev.W + xx]; if (v > mx) mx = v;
                    }
                }
                c.Ink[y * ev.W + x] = (byte)mx;
            }
        }
        return c;
    }

    // rc13: how slanted the letters of rows y0..y1 are [italics]: the shear [the bottom moves s pixels right
    // per pixel down] that stands the strokes most upright, or 0 when the row is upright already
    public static double Slant(PgsEvent ev, int y0, int y1)
    {
        int W = ev.W;
        y0 = Math.Max(0, y0); y1 = Math.Min(ev.H, y1);
        int h = y1 - y0;
        if (h < 6) return 0.0;
        List<int> px = new List<int>();
        for (int y = y0; y < y1; y++)
        {
            int o = y * W;
            for (int x = 0; x < W; x++) { if (ev.Ink[o + x] > 96) { px.Add(x); px.Add(y - y0); } }
        }
        if (px.Count < 40) return 0.0;
        double[] col = new double[W + (int)Math.Ceiling(0.5 * h) + 3];
        double best = -1, at0 = -1, bestS = 0;
        for (int k = 0; k <= 18; k++)
        {
            double s = k * 0.025;
            Array.Clear(col, 0, col.Length);
            for (int i = 0; i + 1 < px.Count; i += 2)
            {
                double xo = px[i] + s * px[i + 1];
                int xi = (int)xo; double f = xo - xi;
                col[xi] += 1 - f; col[xi + 1] += f;
            }
            double sc = 0;
            for (int i = 0; i < col.Length; i++) sc += col[i] * col[i];
            if (k == 0) at0 = sc;
            if (sc > best) { best = sc; bestS = s; }
        }
        if (at0 <= 0 || bestS < 0.1 || best < at0 * 1.015) return 0.0;
        return bestS;
    }

    // rc13: the picture with its rows stood upright: row y moves s * y pixels right [y from the top of this
    // picture]. A point of the new picture at x, y was at x - s * y.
    public static PgsEvent Shear(PgsEvent ev, double s)
    {
        int ex = (int)Math.Ceiling(s * ev.H) + 1;
        PgsEvent c = new PgsEvent();
        c.W = ev.W + ex; c.H = ev.H; c.X = ev.X; c.Y = ev.Y; c.Start = ev.Start; c.End = ev.End; c.Forced = ev.Forced;
        c.Ink = new byte[c.W * c.H];
        for (int y = 0; y < ev.H; y++)
        {
            double sh = s * y;
            int o = y * ev.W, oc = y * c.W;
            for (int xo = 0; xo < c.W; xo++)
            {
                double xs = xo - sh;
                int xi = (int)Math.Floor(xs); double f = xs - xi;
                double v = 0;
                if (xi >= 0 && xi < ev.W) v += (1 - f) * ev.Ink[o + xi];
                if (xi + 1 >= 0 && xi + 1 < ev.W) v += f * ev.Ink[o + xi + 1];
                c.Ink[oc + xo] = (byte)Math.Min(255.0, Math.Round(v));
            }
        }
        return c;
    }

    // rc13: the whole subtitle with every slanted row stood upright on its own [an upright row stays as it
    // is], for the AI's read. The same picture when no row is slanted.
    public static PgsEvent StraightRows(PgsEvent ev)
    {
        int[] b = Bands(ev);
        int n = b.Length / 2;
        double[] rowS = new double[ev.H];
        int[] rowT = new int[ev.H];
        double ext = 0; bool any = false;
        for (int i = 0; i < n; i++)
        {
            double s = Slant(ev, b[2 * i], b[2 * i + 1]);
            if (s <= 0) continue;
            any = true;
            int t0 = Math.Max(0, b[2 * i] - 2), t1 = Math.Min(ev.H, b[2 * i + 1] + 2);
            ext = Math.Max(ext, s * (t1 - t0));
            for (int y = t0; y < t1; y++) { rowS[y] = s; rowT[y] = t0; }
        }
        if (!any) return ev;
        PgsEvent c = new PgsEvent();
        c.W = ev.W + (int)Math.Ceiling(ext) + 1; c.H = ev.H; c.X = ev.X; c.Y = ev.Y; c.Start = ev.Start; c.End = ev.End; c.Forced = ev.Forced;
        c.Ink = new byte[c.W * c.H];
        for (int y = 0; y < ev.H; y++)
        {
            double sh = rowS[y] * (y - rowT[y]);
            int o = y * ev.W, oc = y * c.W;
            for (int xo = 0; xo < c.W; xo++)
            {
                double xs = xo - sh;
                int xi = (int)Math.Floor(xs); double f = xs - xi;
                double v = 0;
                if (xi >= 0 && xi < ev.W) v += (1 - f) * ev.Ink[o + xi];
                if (xi + 1 >= 0 && xi + 1 < ev.W) v += f * ev.Ink[o + xi + 1];
                c.Ink[oc + xo] = (byte)Math.Min(255.0, Math.Round(v));
            }
        }
        return c;
    }

    // rc13: the line the letters stand on and the top of the small letters in rows y0..y1 [the rows where
    // the ink is thick], as @(top, base)
    static int[] BaseLine(PgsEvent ev, int y0, int y1)
    {
        int W = ev.W;
        int[] proj = new int[Math.Max(1, y1 - y0)];
        int mx = 0;
        for (int y = y0; y < y1; y++)
        {
            int n = 0, o = y * W;
            for (int x = 0; x < W; x++) { if (ev.Ink[o + x] > 96) n++; }
            proj[y - y0] = n; if (n > mx) mx = n;
        }
        int top = y0, bas = y1 - 1;
        for (int y = y0; y < y1; y++) { if (proj[y - y0] >= mx * 0.3) { top = y; break; } }
        for (int y = y1 - 1; y >= y0; y--) { if (proj[y - y0] >= mx * 0.3) { bas = y; break; } }
        return new int[] { top, bas };
    }

    // The separate blots of ink in x0..x1 of rows y0..y1: x0, y0, x1, y1 [inclusive], pixels; left to right
    static List<int[]> Blots(PgsEvent ev, int x0, int x1, int y0, int y1)
    {
        int W = ev.W;
        x0 = Math.Max(0, x0); x1 = Math.Min(W, x1); y0 = Math.Max(0, y0); y1 = Math.Min(ev.H, y1);
        List<int[]> res = new List<int[]>();
        if (x1 <= x0 || y1 <= y0) return res;
        int bw = x1 - x0, bh = y1 - y0;
        bool[] seen = new bool[bw * bh];
        Stack<int> st = new Stack<int>();
        for (int yy = 0; yy < bh; yy++)
        {
            for (int xx = 0; xx < bw; xx++)
            {
                int k = yy * bw + xx;
                if (seen[k] || ev.Ink[(yy + y0) * W + xx + x0] <= 96) continue;
                int[] r = new int[] { xx, yy, xx, yy, 0 };
                seen[k] = true; st.Push(k);
                while (st.Count > 0)
                {
                    int q = st.Pop();
                    int qx = q % bw, qy = q / bw;
                    r[4]++;
                    if (qx < r[0]) r[0] = qx; if (qx > r[2]) r[2] = qx; if (qy < r[1]) r[1] = qy; if (qy > r[3]) r[3] = qy;
                    for (int dy = -1; dy <= 1; dy++)
                    {
                        int ny = qy + dy; if (ny < 0 || ny >= bh) continue;
                        for (int dx = -1; dx <= 1; dx++)
                        {
                            int nx = qx + dx; if (nx < 0 || nx >= bw) continue;
                            int nk = ny * bw + nx;
                            if (seen[nk] || ev.Ink[(ny + y0) * W + nx + x0] <= 96) continue;
                            seen[nk] = true; st.Push(nk);
                        }
                    }
                }
                if (r[4] >= 2) res.Add(new int[] { r[0] + x0, r[1] + y0, r[2] + x0, r[3] + y0, r[4] });
            }
        }
        res.Sort((u, v) => u[0].CompareTo(v[0]));
        return res;
    }

    // A blot that goes on past the edge of the piece [ink right beside it, outside]: a slice of a letter
    static bool Cut(PgsEvent ev, int[] c, int x0, int x1)
    {
        int W = ev.W;
        x0 = Math.Max(0, x0); x1 = Math.Min(W, x1);
        for (int y = c[1]; y <= c[3]; y++)
        {
            for (int dy = -1; dy <= 1; dy++)
            {
                int yy = y + dy; if (yy < 0 || yy >= ev.H) continue;
                if (c[0] == x0 && x0 > 0 && ev.Ink[yy * W + x0 - 1] > 96) return true;
                if (c[2] == x1 - 1 && x1 < W && ev.Ink[yy * W + x1] > 96) return true;
            }
        }
        return false;
    }

    // A dot on the line [.], a comma [,] or neither [""]
    static string DotKind(int[] c, int top, int bas)
    {
        double xh = Math.Max(4, bas - top + 1);
        int w = c[2] - c[0] + 1, h = c[3] - c[1] + 1;
        if (w > xh * 0.55 || h > xh * 0.8) return "";
        if (c[3] <= bas + xh * 0.12 && c[3] >= bas - xh * 0.25 && h <= xh * 0.45) return ".";
        if (c[3] >= bas + xh * 0.18 && c[1] <= bas + xh * 0.1 && c[1] >= bas - xh * 0.5 && h >= w) return ",";
        return "";
    }

    // rc13: a punctuation mark in ink no word covers [x0..x1 of rows y0..y1]: . , : ; ! ? ' " ... - or ""
    public static string MarkAt(PgsEvent ev, int y0, int y1, int x0, int x1)
    {
        int[] tb = BaseLine(ev, y0, y1);
        int top = tb[0], bas = tb[1];
        double xh = bas - top + 1;
        if (xh < 4) return "";
        List<int[]> cs = Blots(ev, x0, x1, y0, y1);
        if (cs.Count == 0 || cs.Count > 3) return "";
        foreach (int[] c in cs) { if (Cut(ev, c, x0, x1)) return ""; }
        int dots = 0, commas = 0;
        foreach (int[] c in cs) { string k = DotKind(c, top, bas); if (k == ".") dots++; else if (k == ",") commas++; }
        if (dots == cs.Count) return cs.Count == 1 ? "." : "...";
        if (cs.Count == 1 && commas == 1) return ",";
        if (cs.Count == 1)
        {
            int[] c = cs[0];
            int w = c[2] - c[0] + 1, h = c[3] - c[1] + 1;
            double mid = (c[1] + c[3]) / 2.0;
            // a dash: flat, between the line and the top of the small letters
            if (h <= xh * 0.3 && w >= h * 1.6 && mid > top && mid < bas) return "-";
            // a quote high up
            if (c[3] <= top + xh * 0.4 && h <= xh * 0.7 && w <= xh * 0.5) return "'";
            return "";
        }
        if (cs.Count == 2)
        {
            int[] a = cs[0], b = cs[1];
            bool overlap = !(a[2] < b[0] - 1 || b[2] < a[0] - 1);
            int[] up = a[1] <= b[1] ? a : b, lo = a[1] <= b[1] ? b : a;
            if (overlap)
            {
                string lk = DotKind(lo, top, bas);
                int uw = up[2] - up[0] + 1, uh = up[3] - up[1] + 1;
                // two dots one above the other
                if (uw <= xh * 0.55 && uh <= xh * 0.45 && up[3] <= bas - xh * 0.35 && up[1] >= top - xh * 0.3)
                {
                    if (lk == ".") return ":";
                    if (lk == ",") return ";";
                }
                // a tall stroke with a dot under it
                if (lk == "." && uh >= xh * 0.6 && up[1] <= top + xh * 0.1 && up[3] < lo[1])
                {
                    if (uw <= xh * 0.45) return "!";
                    return "?";
                }
                return "";
            }
            // two quotes side by side
            if (a[3] <= top + xh * 0.4 && b[3] <= top + xh * 0.4 && (a[3] - a[1]) <= xh * 0.7 && (b[3] - b[1]) <= xh * 0.7) return "\"";
        }
        return "";
    }

    // rc13: a mark at the end of a word [x0..x1 of rows y0..y1]: the word's last blot is . , or ""
    public static string LastMark(PgsEvent ev, int y0, int y1, int x0, int x1)
    {
        int[] tb = BaseLine(ev, y0, y1);
        if (tb[1] - tb[0] + 1 < 4) return "";
        List<int[]> cs = Blots(ev, x0, x1, y0, y1);
        if (cs.Count < 2) return "";
        int[] last = cs[0];
        foreach (int[] c in cs) { if (c[2] > last[2]) last = c; }
        // nothing else may reach as far right [the dot of a slanted letter]
        foreach (int[] c in cs) { if (c != last && c[2] >= last[0]) return ""; }
        return DotKind(last, tb[0], tb[1]);
    }

    // rc13: the mark at the end of a word, for a word read with ! or ? [x0..x1 of rows y0..y1]: the last dot on the
    // line is found first, then a separate upright stroke right above it: with one it is "!" [or "?" when the
    // stroke is wide], without one it is "."; "" when there is no dot at the end. Letters beside the dot [the
    // arm of a y, the bar of a t] reach down to or below the line, so they are not a stroke above it.
    public static string EndMark(PgsEvent ev, int y0, int y1, int x0, int x1)
    {
        int[] tb = BaseLine(ev, y0, y1);
        int top = tb[0], bas = tb[1];
        double xh = bas - top + 1;
        if (xh < 4) return "";
        List<int[]> cs = Blots(ev, x0, x1, y0, y1);
        int[] dot = null;
        foreach (int[] c in cs) { if (DotKind(c, top, bas) == "." && (dot == null || c[2] > dot[2])) dot = c; }
        if (dot == null) return "";
        // nothing may lie wholly to the right of the dot
        foreach (int[] c in cs) { if (c != dot && c[0] > dot[2]) return ""; }
        foreach (int[] c in cs)
        {
            if (c == dot) continue;
            int h = c[3] - c[1] + 1, w = c[2] - c[0] + 1;
            if (c[3] >= dot[1] || h < xh * 0.5) continue;
            if (c[2] < dot[0] - 1 || c[0] > dot[2] + 1) continue;
            return w <= xh * 0.45 ? "!" : "?";
        }
        return ".";
    }

    // rc13: the dots inside a number ["2.2" read as "22"]: the first value is how many tall blots [digits],
    // then one value per dot: 2 * [digits before it] + 1 for a comma
    public static int[] NumberDots(PgsEvent ev, int y0, int y1, int x0, int x1)
    {
        int[] tb = BaseLine(ev, y0, y1);
        int top = tb[0], bas = tb[1];
        double xh = bas - top + 1;
        List<int> r = new List<int>();
        r.Add(0);
        if (xh < 4) return r.ToArray();
        List<int[]> cs = Blots(ev, x0, x1, y0, y1);
        int big = 0;
        foreach (int[] c in cs)
        {
            int h = c[3] - c[1] + 1;
            string k = DotKind(c, top, bas);
            if (k != "" && big > 0) { r.Add(2 * big + (k == "," ? 1 : 0)); continue; }
            if (h >= xh * 0.8) big++;
        }
        r[0] = big;
        // a dot after the last digit is the end of the sentence, not part of the number
        List<int> o = new List<int>(); o.Add(big);
        for (int i = 1; i < r.Count; i++) { if (r[i] / 2 < big) o.Add(r[i]); }
        return o.ToArray();
    }

    // rc13: a helper word drawn in front of a piece [white text on the same height], for a short line
    // Windows OCR reads as nothing on its own ["No! No!", "Go!"]: with a word beside it, it looks like a line
    // of text. The new picture starts that much further left [X], so what is read over the helper can be
    // told apart from what is read over the piece.
    public static PgsEvent WithHelper(PgsEvent ev, string word)
    {
        int h = ev.H;
        float fs = Math.Max(8f, h * 0.6f);
        using (Font f = new Font("Arial", fs, FontStyle.Bold, GraphicsUnit.Pixel))
        using (Bitmap tmp = new Bitmap(1, 1))
        using (Graphics g0 = Graphics.FromImage(tmp))
        {
            SizeF sz = g0.MeasureString(word, f);
            int hw = (int)Math.Ceiling(sz.Width) + (int)Math.Ceiling(h * 0.5);
            int W = ev.W + hw;
            PgsEvent c = new PgsEvent();
            c.W = W; c.H = h; c.X = ev.X - hw; c.Y = ev.Y; c.Start = ev.Start; c.End = ev.End; c.Forced = ev.Forced;
            c.Ink = new byte[W * h];
            using (Bitmap bm = new Bitmap(hw, h, PixelFormat.Format24bppRgb))
            {
                using (Graphics g = Graphics.FromImage(bm))
                {
                    g.Clear(Color.Black);
                    g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;
                    g.DrawString(word, f, Brushes.White, 0f, (h - sz.Height) / 2f);
                }
                BitmapData bd = bm.LockBits(new Rectangle(0, 0, hw, h), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                byte[] row = new byte[bd.Stride];
                for (int y = 0; y < h; y++)
                {
                    Marshal.Copy(new IntPtr(bd.Scan0.ToInt64() + (long)y * bd.Stride), row, 0, bd.Stride);
                    for (int x = 0; x < hw; x++) c.Ink[y * W + x] = row[x * 3 + 1];
                }
                bm.UnlockBits(bd);
            }
            for (int y = 0; y < h; y++) Buffer.BlockCopy(ev.Ink, y * ev.W, c.Ink, y * W + hw, ev.W);
            return c;
        }
    }

    // rc13: the top and bottom row with ink in x0..x1 of rows y0..y1 [-1, -1 when none]
    public static int[] InkSpan(PgsEvent ev, int y0, int y1, int x0, int x1)
    {
        int t = -1, b = -1;
        x0 = Math.Max(0, x0); x1 = Math.Min(ev.W, x1);
        for (int y = Math.Max(0, y0); y < Math.Min(ev.H, y1); y++)
        {
            for (int x = x0; x < x1; x++) { if (ev.Ink[y * ev.W + x] > 96) { if (t < 0) t = y; b = y; break; } }
        }
        return new int[] { t, b };
    }

    // rc13: what one band of rows [ra..rb-1, counted from the blot's top] of a blot holds: the first and last
    // column with ink, the middle of the ink, the most ink in one row, the first column of the band's first and
    // last row with ink [columns counted from the blot's left], and how many pixels
    static int[] BandOf(int[] lab, int bw, int id, int l, int t, int w, int ra, int rb, out double cx)
    {
        int mn = int.MaxValue, mx = -1, maxRow = 0, firstLeft = -1, lastLeft = -1, n = 0;
        double sx = 0;
        for (int yy = ra; yy < rb; yy++)
        {
            int cnt = 0, left = -1;
            for (int xx = 0; xx < w; xx++)
            {
                if (lab[(yy + t) * bw + xx + l] != id) continue;
                cnt++; n++; sx += xx;
                if (left < 0) left = xx;
                if (xx < mn) mn = xx; if (xx > mx) mx = xx;
            }
            if (cnt > maxRow) maxRow = cnt;
            if (left >= 0) { if (firstLeft < 0) firstLeft = left; lastLeft = left; }
        }
        cx = n > 0 ? sx / n : -1;
        return new int[] { mn, mx, maxRow, firstLeft, lastLeft, n };
    }

    // rc13: a music note [an eighth note] in x0..x1 of rows y0..y1: one blot with a solid round head at the
    // bottom left, a straight upright stem to its right and nothing on the left at the top. Letters do not
    // pass [S, 9, J, j, 7, / and the rest, tried in eight fonts, thin and thick], so a piece read as "S",
    // "9", "uz" or nothing at the start or end of a line can be told to be the note it is.
    public static bool IsNote(PgsEvent ev, int y0, int y1, int x0, int x1)
    {
        int W = ev.W;
        x0 = Math.Max(0, x0); x1 = Math.Min(W, x1); y0 = Math.Max(0, y0); y1 = Math.Min(ev.H, y1);
        int bw = x1 - x0, bh = y1 - y0;
        if (bw < 3 || bh < 8) return false;
        int[] lab = new int[bw * bh];
        List<int> sizes = new List<int>(); sizes.Add(0);
        Stack<int> st = new Stack<int>();
        for (int k0 = 0; k0 < bw * bh; k0++)
        {
            if (lab[k0] != 0 || ev.Ink[(k0 / bw + y0) * W + (k0 % bw) + x0] <= 96) continue;
            int id = sizes.Count, n = 0;
            lab[k0] = id; st.Push(k0);
            while (st.Count > 0)
            {
                int q = st.Pop(); n++;
                int qx = q % bw, qy = q / bw;
                for (int dy = -1; dy <= 1; dy++)
                {
                    int ny = qy + dy; if (ny < 0 || ny >= bh) continue;
                    for (int dx = -1; dx <= 1; dx++)
                    {
                        int nx = qx + dx; if (nx < 0 || nx >= bw) continue;
                        int nk = ny * bw + nx;
                        if (lab[nk] != 0 || ev.Ink[(ny + y0) * W + nx + x0] <= 96) continue;
                        lab[nk] = id; st.Push(nk);
                    }
                }
            }
            sizes.Add(n);
        }
        int best = 0, tot = 0;
        for (int i = 1; i < sizes.Count; i++) { tot += sizes[i]; if (sizes[i] > sizes[best]) best = i; }
        if (best == 0 || tot - sizes[best] > sizes[best] * 0.05) return false;
        int t = bh, b = -1, l = bw, r = -1;
        for (int k = 0; k < bw * bh; k++)
        {
            if (lab[k] != best) continue;
            int xx = k % bw, yy = k / bw;
            if (xx < l) l = xx; if (xx > r) r = xx; if (yy < t) t = yy; if (yy > b) b = yy;
        }
        int h = b - t + 1, w = r - l + 1;
        double hr = h / (double)bh, ar = w / (double)h;
        if (h < 8 || hr < 0.45 || hr > 1.1 || ar < 0.35 || ar > 1.0) return false;
        double tcx, mcx, bcx;
        int[] top = BandOf(lab, bw, best, l, t, w, 0, (int)(0.25 * h), out tcx);
        int m0 = (int)(0.35 * h);
        int[] mid = BandOf(lab, bw, best, l, t, w, m0, Math.Max(m0 + 1, (int)(0.6 * h)), out mcx);
        int[] bot = BandOf(lab, bw, best, l, t, w, (int)(0.72 * h), h, out bcx);
        if (top[5] == 0 || mid[5] == 0 || bot[5] == 0) return false;
        // the head: the ink in the lowest rows left of the stem
        int sl = Math.Max(1, mid[0]);
        int hx0 = int.MaxValue, hx1 = -1, hy0 = int.MaxValue, hy1 = -1, hn = 0;
        for (int yy = (int)(0.62 * h); yy < h; yy++)
        {
            for (int xx = 0; xx < sl; xx++)
            {
                if (lab[(yy + t) * bw + xx + l] != best) continue;
                hn++;
                if (xx < hx0) hx0 = xx; if (xx > hx1) hx1 = xx; if (yy < hy0) hy0 = yy; if (yy > hy1) hy1 = yy;
            }
        }
        if (hn == 0) return false;
        double solid = hn / (double)((hx1 - hx0 + 1) * (hy1 - hy0 + 1));
        double hh = (hy1 - hy0 + 1) / (double)h;
        double topL = top[0] / (double)w;
        double botcx = bcx / w, midcx = mcx / w;
        double midw = mid[2] / (double)w, head = bot[2] / (double)w;
        double lean = Math.Abs(mid[3] - mid[4]) / (double)w;
        return topL >= 0.25 && solid >= 0.6 && lean <= 0.08 && hh >= 0.15 && botcx <= 0.42 && midcx - botcx >= 0.2 && midw <= 0.7 && head >= 0.4;
    }

    // rc13: how far one word is from another by the shapes OCR mixes up [rn and m, tl and h, Q and C...]:
    // such a change costs 0.3 or 0.4, any other letter 1. Lower case.
    static readonly string[][] ShapePairs = new string[][] {
        new string[] { "rn", "m" }, new string[] { "nn", "m" }, new string[] { "nm", "m" }, new string[] { "in", "m" },
        new string[] { "cl", "d" }, new string[] { "tl", "h" }, new string[] { "li", "h" }, new string[] { "lt", "h" },
        new string[] { "vv", "w" }, new string[] { "ii", "u" }, new string[] { "fi", "\u00F1" }, new string[] { "ri", "n" } };
    // single letters that look alike [what was read, what it was]
    static readonly string[] SimPairs = new string[] { "qc", "cq", "oc", "co", "ec", "ce", "0o", "o0", "1l", "l1", "li", "il", "un", "nu", "tf", "ft", "ij", "ji", "nh", "hn", "\u00E5\u00E1", "\u00E4\u00E1" };
    public static double ShapeDist(string a, string b)
    {
        a = (a ?? "").ToLowerInvariant(); b = (b ?? "").ToLowerInvariant();
        int n = a.Length, m = b.Length;
        double[,] d = new double[n + 1, m + 1];
        for (int i = 0; i <= n; i++) d[i, 0] = i;
        for (int j = 0; j <= m; j++) d[0, j] = j;
        for (int i = 1; i <= n; i++)
        {
            for (int j = 1; j <= m; j++)
            {
                double c = 1.0;
                if (a[i - 1] == b[j - 1]) c = 0.0;
                else
                {
                    foreach (string sp in SimPairs) { if (sp[0] == a[i - 1] && sp[1] == b[j - 1]) { c = 0.4; break; } }
                }
                double v = Math.Min(Math.Min(d[i - 1, j] + 1, d[i, j - 1] + 1), d[i - 1, j - 1] + c);
                foreach (string[] p in ShapePairs)
                {
                    int la = p[0].Length, lb = p[1].Length;
                    if (i >= la && j >= lb && string.CompareOrdinal(a, i - la, p[0], 0, la) == 0 && string.CompareOrdinal(b, j - lb, p[1], 0, lb) == 0)
                    { v = Math.Min(v, d[i - la, j - lb] + 0.3); }
                }
                d[i, j] = v;
            }
        }
        return d[n, m];
    }

    // Edit distance [letters added, dropped or changed]
    public static int Lev(string a, string b)
    {
        if (a == null) a = ""; if (b == null) b = "";
        int[] prev = new int[b.Length + 1], cur = new int[b.Length + 1];
        for (int j = 0; j <= b.Length; j++) prev[j] = j;
        for (int i = 1; i <= a.Length; i++)
        {
            cur[0] = i;
            for (int j = 1; j <= b.Length; j++)
            {
                int d = (a[i - 1] == b[j - 1]) ? 0 : 1;
                cur[j] = Math.Min(Math.Min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + d);
            }
            int[] t = prev; prev = cur; cur = t;
        }
        return prev[b.Length];
    }

    // Black text on white, enlarged [scale], with a white border: what OCR reads best
    public static void SavePng(PgsEvent ev, string path, double scale)
    {
        int pad = Pad;
        using (Bitmap src = new Bitmap(ev.W, ev.H, PixelFormat.Format24bppRgb))
        {
            BitmapData bd = src.LockBits(new Rectangle(0, 0, ev.W, ev.H), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
            byte[] row = new byte[bd.Stride];
            for (int y = 0; y < ev.H; y++)
            {
                for (int x = 0; x < ev.W; x++)
                {
                    byte g = (byte)(255 - ev.Ink[y * ev.W + x]);
                    row[x * 3] = g; row[x * 3 + 1] = g; row[x * 3 + 2] = g;
                }
                Marshal.Copy(row, 0, new IntPtr(bd.Scan0.ToInt64() + (long)y * bd.Stride), bd.Stride);
            }
            src.UnlockBits(bd);
            int sw = Math.Max(1, (int)Math.Round(ev.W * scale)), sh = Math.Max(1, (int)Math.Round(ev.H * scale));
            int ow = sw + 2 * pad, oh = sh + 2 * pad;
            using (Bitmap dst = new Bitmap(ow, oh, PixelFormat.Format24bppRgb))
            {
                using (Graphics gr = Graphics.FromImage(dst))
                {
                    gr.Clear(Color.White);
                    gr.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    gr.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    gr.DrawImage(src, new Rectangle(pad, pad, sw, sh), 0, 0, ev.W, ev.H, GraphicsUnit.Pixel);
                }
                dst.Save(path, ImageFormat.Png);
            }
        }
    }
}
'@

function Add-PgsType {
    Add-CachedType 'PgsReader' $PgsSource @('System.Drawing')
}

# ---- Windows OCR [Windows.Media.Ocr, Windows 10/11] ----
$script:OcrAwait = $null

function Initialize-WinOcr {
    if ($null -ne $script:OcrAwait) { return }
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Foundation.IAsyncOperation`1, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Storage.Streams.RandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $script:OcrAwait = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'GetAwaiter' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
}

function Wait-WinRt($op, [type]$type) {
    return $script:OcrAwait.MakeGenericMethod($type).Invoke($null, @($op)).GetResult()
}

# ISO 639-2 [the track's language tag] to the start of a Windows language tag
function Get-OcrLangPrefix([string]$lang3) {
    $m = @{ eng = 'en'; rum = 'ro'; ron = 'ro'; fre = 'fr'; fra = 'fr'; ger = 'de'; deu = 'de'; spa = 'es'; ita = 'it'; pol = 'pl'; por = 'pt'; rus = 'ru'; dut = 'nl'; nld = 'nl'; hun = 'hu'; cze = 'cs'; ces = 'cs'; swe = 'sv'; dan = 'da'; nor = 'nb'; fin = 'fi'; gre = 'el'; ell = 'el'; tur = 'tr'; bul = 'bg'; hrv = 'hr'; srp = 'sr'; slo = 'sk'; slk = 'sk'; slv = 'sl'; ukr = 'uk'; jpn = 'ja'; chi = 'zh'; zho = 'zh'; kor = 'ko'; ara = 'ar' }
    $k = $lang3.Trim().ToLowerInvariant()
    if ($m.ContainsKey($k)) { return $m[$k] }
    if ($k.Length -eq 2) { return $k }
    return ''
}

# The OCR engine for a language, or $null when Windows has no OCR for it [@(engine, tag)]
function Get-WinOcrEngine([string]$lang3) {
    Initialize-WinOcr
    $pre = Get-OcrLangPrefix $lang3
    if ($pre -eq '') {
        $e = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
        if ($null -ne $e) { return @($e, [string]$e.RecognizerLanguage.LanguageTag) }
        return $null
    }
    foreach ($l in [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages) {
        $tag = [string]$l.LanguageTag
        if ($tag -eq $pre -or $tag.StartsWith($pre + '-')) {
            $e = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($l)
            if ($null -ne $e) { return @($e, $tag) }
        }
    }
    return $null
}

# The languages Windows can read, for the window [en-US, ro-RO...]
function Get-WinOcrLanguages {
    try {
        Initialize-WinOcr
        return @([Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages | ForEach-Object { [string]$_.LanguageTag })
    }
    catch { return @() }
}

# ---- rc11: the Windows spell checker [ISpellChecker, Windows 8 and newer, no download] for the word fixes ----
$WordCheckSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

[ComImport, Guid("B7C82D61-FBE8-4B47-9B27-6C0D2E0DE0A3"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IRazSpellingError
{
    uint StartIndex();
    uint Length();
    int CorrectiveAction();
    [return: MarshalAs(UnmanagedType.LPWStr)] string Replacement();
}

[ComImport, Guid("803E3BD4-2828-4410-8290-418D1D73C762"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IRazEnumSpellingError
{
    [PreserveSig] int Next([MarshalAs(UnmanagedType.Interface)] out IRazSpellingError value);
}

[ComImport, Guid("B6FD0B71-E2BC-4653-8D05-F197E412770B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IRazSpellChecker
{
    [return: MarshalAs(UnmanagedType.LPWStr)] string LanguageTag();
    [return: MarshalAs(UnmanagedType.Interface)] IRazEnumSpellingError Check([MarshalAs(UnmanagedType.LPWStr)] string text);
}

[ComImport, Guid("8E018A9D-2415-4677-BF08-794EA61F94BB"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IRazSpellCheckerFactory
{
    [return: MarshalAs(UnmanagedType.Interface)] object SupportedLanguages();
    [return: MarshalAs(UnmanagedType.Bool)] bool IsSupported([MarshalAs(UnmanagedType.LPWStr)] string languageTag);
    [return: MarshalAs(UnmanagedType.Interface)] IRazSpellChecker CreateSpellChecker([MarshalAs(UnmanagedType.LPWStr)] string languageTag);
}

public static class WordCheck
{
    static IRazSpellChecker sc = null;
    static Dictionary<string, bool> cache = new Dictionary<string, bool>();
    public static string Tag = "";

    // The first language of the list that Windows has a dictionary for ["" when none]
    public static string Open(string[] tags)
    {
        Close();
        try
        {
            Type t = Type.GetTypeFromCLSID(new Guid("7AB36653-1796-484B-BDFA-E74F1DB7C1DC"));
            IRazSpellCheckerFactory f = (IRazSpellCheckerFactory)Activator.CreateInstance(t);
            foreach (string tg in tags)
            {
                if (string.IsNullOrEmpty(tg)) continue;
                bool ok = false;
                try { ok = f.IsSupported(tg); } catch { ok = false; }
                if (ok) { sc = f.CreateSpellChecker(tg); Tag = tg; return tg; }
            }
        }
        catch { sc = null; }
        return "";
    }

    public static void Close()
    {
        if (sc != null) { try { Marshal.ReleaseComObject(sc); } catch { } }
        sc = null; Tag = ""; cache.Clear();
    }

    public static bool Ready { get { return sc != null; } }

    // True when the word is in the dictionary [false when it is not, or when there is no dictionary]
    // 1.2.0: the Windows dictionary passes any word with a digit in it ["Nate1", "S0Q"], so such a word is
    // never known here, in one place for every rule; ordinals and decades ["1st", "80s"] stay words
    static readonly System.Text.RegularExpressions.Regex Digit = new System.Text.RegularExpressions.Regex(@"\d");
    static readonly System.Text.RegularExpressions.Regex NumWord = new System.Text.RegularExpressions.Regex(@"^\d+(st|nd|rd|th|s|'s)$", System.Text.RegularExpressions.RegexOptions.IgnoreCase);

    public static bool Known(string w)
    {
        if (sc == null || string.IsNullOrEmpty(w)) return false;
        if (Digit.IsMatch(w)) return NumWord.IsMatch(w);
        bool r;
        if (cache.TryGetValue(w, out r)) return r;
        r = false;
        try
        {
            IRazEnumSpellingError e = sc.Check(w);
            IRazSpellingError err = null;
            int hr = e.Next(out err);
            r = (hr != 0);
            if (err != null) Marshal.ReleaseComObject(err);
            Marshal.ReleaseComObject(e);
        }
        catch { r = false; }
        cache[w] = r;
        return r;
    }
}
'@

function Open-WordCheck([string]$ocrTag, [string]$pre) {
    try { Add-CachedType 'WordCheck' $WordCheckSource } catch { return '' }
    $more = @{ en = @('en-US', 'en-GB'); ro = @('ro-RO'); fr = @('fr-FR'); de = @('de-DE'); es = @('es-ES', 'es-MX'); it = @('it-IT'); pl = @('pl-PL'); pt = @('pt-BR', 'pt-PT'); ru = @('ru-RU'); nl = @('nl-NL'); hu = @('hu-HU'); cs = @('cs-CZ'); sv = @('sv-SE'); da = @('da-DK'); nb = @('nb-NO'); fi = @('fi-FI'); tr = @('tr-TR'); el = @('el-GR'); bg = @('bg-BG'); hr = @('hr-HR'); sk = @('sk-SK'); sl = @('sl-SI'); uk = @('uk-UA') }
    $tags = @($ocrTag)
    if ($more.ContainsKey($pre)) { $tags += $more[$pre] }
    try { return [string][WordCheck]::Open([string[]]$tags) } catch { return '' }
}

# rc13: words subtitles use that a dictionary may not have, with their accents [pina colada, senor...]
$OcrExtraWords = @{}
foreach ($xw in @('pi{n}a', 'pi{n}as', 'jalape{n}o', 'jalape{n}os', 'se{n}or', 'se{n}ora', 'se{n}orita', 'ma{n}ana', 'pi{n}ata', 'ni{n}o', 'ni{n}a', 'caf{e}', 'fianc{e}', 'fianc{e}e', 'clich{e}', 'r{e}sum{e}', 'touch{e}', 'prot{e}g{e}', 'entr{e}e', 'd{e}j{a}', 'ol{e}', 'adi{o}s', 'na{i2}ve', 'cr{e}me', 'pur{e}e', 'saut{e}', 'ros{e}', 'soir{e}e', 'd{e}cor', 'pi{n}ata')) {
    $xw = $xw.Replace('{n}', [string][char]0x00F1).Replace('{e}', [string][char]0x00E9).Replace('{a}', [string][char]0x00E0).Replace('{o}', [string][char]0x00F3).Replace('{i2}', [string][char]0x00EF)
    $OcrExtraWords[$xw] = 1
}

# A lower-case form the dictionary [or the list above] knows
function Test-KnownLower([string]$w) {
    $lo = $w.ToLowerInvariant()
    if ([WordCheck]::Known($lo)) { return $true }
    return $OcrExtraWords.ContainsKey($lo)
}

# A word in any of its usual cases
function Test-Word([string]$w) {
    if ($w -eq '') { return $true }
    if ($OcrExtraWords.ContainsKey($w.ToLowerInvariant())) { return $true }
    # rc13: the Windows dictionary passes any word written in capitals [as an abbreviation], so "SOQ" is
    # checked as "soq" / "Soq"; the usual abbreviations stay words
    if ($w -cmatch '^\p{Lu}{2,}$') {
        if ($OcrKeepCaps -contains $w) { return $true }
    }
    elseif ([WordCheck]::Known($w)) { return $true }
    $lo = $w.ToLowerInvariant()
    if ($lo -ne $w -and [WordCheck]::Known($lo)) { return $true }
    $ti = $lo.Substring(0, 1).ToUpperInvariant() + $lo.Substring(1)
    if ($ti -ne $w -and [WordCheck]::Known($ti)) { return $true }
    return $false
}

# Letters OCR mixes up [single swaps]; a swap is used only when exactly one result is a real word
# rc13: in two tiers. The usual OCR slips first [rn for m, cl for d, vv for w...]; the rarer ones only when
# none of the usual ones makes a word ["Corne" is "Come", not "Cone"]
# rc13: nm for m [an italic m: "Yunm", "thenm"], fi for n with a tilde ["Pifia" -> "Pina"]
$OcrSwaps1 = @(@('rn', 'm'), @('nn', 'm'), @('nm', 'm'), @('cl', 'd'), @('vv', 'w'), @('VV', 'W'), @('ii', 'u'), @('li', 'h'), @('I', 'l'), @('l', 'I'), @('1', 'l'), @('0', 'o'))
$OcrSwaps2 = @(@('rn', 'n'), @('l', 'i'), @('i', 'l'), @('n', 'h'), @('h', 'n'), @('c', 'e'), @('e', 'c'), @('u', 'n'), @('n', 'u'), @('t', 'f'), @('f', 't'), @('fi', [string][char]0x00F1))
# rc13: the slips that change a letter's shape, not its case: used on a capitalised word in the middle of
# a sentence too ["Bubble Yunm" -> "Bubble Yum"], and toward a word the film uses often ["carne" -> "came"]
$OcrShapeSwaps = @(@('rn', 'm'), @('nn', 'm'), @('nm', 'm'), @('cl', 'd'), @('vv', 'w'), @('ii', 'u'), @('li', 'h'))

function Find-SwapWord([string]$w, [bool]$cap = $false) {
    foreach ($tier in @(, $OcrSwaps1) + @(, $OcrSwaps2)) {
        $found = @{}
        foreach ($sw in $tier) {
            $a = $sw[0]; $b = $sw[1]
            $pos = $w.IndexOf($a, [System.StringComparison]::Ordinal)
            while ($pos -ge 0) {
                $c = $w.Substring(0, $pos) + $b + $w.Substring($pos + $a.Length)
                if ($cap) { if (Test-KnownLower $c) { $found[$c] = 1 } }
                elseif (Test-Word $c) { $found[$c] = 1 }
                $pos = $w.IndexOf($a, $pos + 1, [System.StringComparison]::Ordinal)
            }
        }
        if ($found.Count -eq 1) { return @($found.Keys)[0] }
        if ($found.Count -gt 1) { return '' }
    }
    return ''
}

# rc13: the one shape swap of a word that makes a word [$null tests every result with Test-Word, or
# a scriptblock of its own], '' when none or more than one does
function Find-ShapeSwap([string]$w, $ok = $null) {
    $found = @{}
    foreach ($sw in $OcrShapeSwaps) {
        $a = $sw[0]; $b = $sw[1]
        $pos = $w.IndexOf($a, [System.StringComparison]::Ordinal)
        while ($pos -ge 0) {
            $c = $w.Substring(0, $pos) + $b + $w.Substring($pos + $a.Length)
            $good = $false
            if ($null -eq $ok) { $good = (Test-Word $c) } else { $good = [bool](& $ok $c) }
            if ($good) { $found[$c] = 1 }
            $pos = $w.IndexOf($a, $pos + 1, [System.StringComparison]::Ordinal)
        }
    }
    if ($found.Count -eq 1) { return @($found.Keys)[0] }
    return ''
}

$OcrKeepCaps = @('OK', 'TV', 'US', 'UK', 'AM', 'PM', 'DJ', 'ID', 'IQ', 'CD', 'DVD', 'CIA', 'FBI', 'NYC', 'LA', 'VIP', 'CEO', 'GPS', 'ATM', 'USA', 'EU', 'UN', 'OMG', 'LOL', 'MI', 'DNA', 'ER', 'IT', 'PC', 'AI', 'NSA', 'KGB', 'MRI', 'SUV', 'BBC', 'CNN', 'NBA', 'NFL', 'RAF', 'SOS', 'HQ', 'GI', 'MP', 'PR', 'RV', 'UFO', 'WWE', 'BC', 'AD', 'II', 'III', 'IV', 'VI', 'VII', 'IX', 'XI', 'XV', 'XX')

# rc11: words checked in the dictionary. Returns @(line, unknownWords)
#   - the end of a word: "crapl", "shitn", "crapI" before the end of the line or a new sentence are
#     "crap!", "shit!": an exclamation mark read as l, n, I, 1 or i
#   - a single mixed-up letter [rn/m, cl/d, l/I...] when exactly one swap makes a real word
#   - words still not in the dictionary [and not names: capitals] count as unsure
function Repair-Words([string]$t, [bool]$normalCase = $false) {
    if (-not [WordCheck]::Ready) { return @($t, 0) }
    $unknown = 0
    $sb = New-Object System.Text.StringBuilder
    $last = 0
    $prevW = ''
    foreach ($m in [regex]::Matches($t, "[\p{L}\p{N}][\p{L}\p{N}'\u2019]*")) {
        $w = $m.Value.TrimEnd("'", [char]0x2019)
        $end = $m.Index + $w.Length
        if ($m.Index -lt $last) { continue }
        [void]$sb.Append($t.Substring($last, $m.Index - $last))
        $last = $end
        $new = $w
        $pw = $prevW; $prevW = $w
        # lower case and SHOUTED words are checked; a Capitalised word [a name?] only toward an ordinary
        # lower-case word ["Heyn" -> "Hey!", "Conne" -> "Come"], so names stay as they are
        # [only at the start of a sentence: there a capital says nothing about a name; "I'm Sean" stays]
        $pre0 = $t.Substring(0, $m.Index)
        $sentStart = ($pre0 -match '(^|[\.!\?\u2026]\s+|^\s*-\s*|["\u201C\[\(]\s*|^\s*(-\s*)?[\u266A\s]*[\[\(][^\]\)]*[\]\)]\s+|^\s*(-\s*)?\u266A\s*)$')
        # rc13: inside a [sound] or (sound) not closed yet: its opener, or ''
        $opener = ''
        $ob = ([regex]::Matches($pre0, '[\[\(]')).Count; $cb = ([regex]::Matches($pre0, '[\]\)]')).Count
        if ($ob -gt $cb) { $lastOpen = [math]::Max($pre0.LastIndexOf('['), $pre0.LastIndexOf('(')); $opener = [string]$pre0[$lastOpen] }
        # rc13: mixed case ["EXCUSe", "YOU're", "It'S", "YOur"] becomes the word, capitalised as it started
        if ($w -notmatch '\d' -and $w.Length -ge 2 -and -not ($w -cmatch '^\p{Ll}[\p{Ll}''\u2019]*$') -and -not ($w -cmatch '^\p{Lu}[\p{Ll}''\u2019]*$') -and -not ($w -cmatch '^[\p{Lu}''\u2019]+$') -and -not [WordCheck]::Known($w)) {
            $lo = $w.ToLowerInvariant()
            if ([WordCheck]::Known($lo)) {
                if ($w -cmatch '^\p{Lu}') { $new = $lo.Substring(0, 1).ToUpperInvariant() + $lo.Substring(1) } else { $new = $lo }
                [void]$sb.Append($new)
                continue
            }
        }
        $rest0 = $t.Substring($end)
        $lineEnd = ($rest0 -match '^\s*$')
        # rc13: I read for l at the start of a word ["Iow" -> "low", "Iook" -> "Look"]
        if ($w -cmatch '^I(\p{Ll}{2,})$' -and -not (Test-Word $w)) {
            $rl = $Matches[1]
            if ([WordCheck]::Known('l' + $rl)) {
                if ($sentStart) { $new = 'L' + $rl } else { $new = 'l' + $rl }
                [void]$sb.Append($new)
                continue
            }
        }
        # rc13: a question mark read as Q at the end ["SOQ" -> "So?"]
        if ($lineEnd -and $w -cmatch '^([\p{L}0]+)Q$' -and $w.Length -ge 2 -and -not (Test-KnownLower $w)) {
            $st = $Matches[1]
            # a zero read for O in a word in capitals ["S0Q"]
            if ($st -cmatch '^[\p{Lu}0]+$') { $st = $st.Replace('0', 'O') }
            if ($st -notmatch '0' -and (Test-Word $st)) {
                if ($st -cmatch '^\p{Lu}{1,3}$' -and $OcrKeepCaps -notcontains $st) { $st = $st.Substring(0, 1) + $st.Substring(1).ToLowerInvariant() }
                [void]$sb.Append($st + '?')
                continue
            }
        }
        # rc13: the last letter and a full stop read as one capital ["FatheE" -> "Father."]: the one lower
        # case letter that makes a word
        if ($w -cmatch '^(\p{Lu}?\p{Ll}{2,})\p{Lu}$' -and -not (Test-Word $w)) {
            $st = $Matches[1]
            $hits = @()
            foreach ($lc in [char[]]'abcdefghijklmnopqrstuvwxyz') { if (Test-Word ($st + $lc)) { $hits += ($st + $lc) } }
            if ($hits.Count -eq 1) {
                $new = $hits[0]
                if ($lineEnd) { $new += '.' }
                [void]$sb.Append($new)
                continue
            }
        }
        # rc13: a capitalised word in the middle of a sentence that is not a word, one shape slip away from
        # one ["Bubble Yunm" -> "Bubble Yum"]; names of this film stay
        if (-not $sentStart -and $w -cmatch '^\p{Lu}\p{Ll}+$' -and -not (Test-Word $w) -and -not ($null -ne $script:OcrNames -and $script:OcrNames.ContainsKey($w.ToLowerInvariant()))) {
            $c = Find-ShapeSwap $w
            if ($c -ne '') { [void]$sb.Append($c); continue }
        }
        # rc13: a real but rare word one shape slip from a word this film uses often ["We carne here" ->
        # "We came here": carne once, came many times]
        if ($null -ne $script:OcrFreq -and $w -cmatch '^\p{Ll}{3,}$' -and [int]$script:OcrFreq[$w] -le 1 -and (Test-Word $w)) {
            $c = Find-ShapeSwap $w { param($x) ([int]$script:OcrFreq[$x] -ge 3 -and (Test-Word $x)) }
            if ($c -ne '') { [void]$sb.Append($c); continue }
        }
        # rc13: two or three capitals in a line that is otherwise written normally ["NO, we're not",
        # "OH, God!", "GO."] are the ordinary word; abbreviations stay
        # [not inside a [sound]: "[pilot over PA]"]
        if ($w -cmatch '^\p{Lu}{2,3}$' -and $opener -eq '' -and ($t -cmatch '\p{Ll}' -or $normalCase) -and $OcrKeepCaps -notcontains $w) {
            $ti = $w.Substring(0, 1) + $w.Substring(1).ToLowerInvariant()
            if ([WordCheck]::Known($ti)) { [void]$sb.Append($ti); continue }
        }
        # rc13: a word said twice, the second time misread ["No! Ng!" -> "No! No!"]: same length, one letter off
        if ($pw -ne '' -and $w.Length -ge 2 -and $w.Length -le 5 -and $w.Length -eq $pw.Length -and $w -notmatch '\d' -and $t.Substring(0, $m.Index) -match '[\p{L}][,!\.\?]\s+$' -and (Test-Word $pw) -and (-not (Test-Word $w) -or ($w.Length -eq 2 -and $OcrShortWords -notcontains $w.ToLowerInvariant())) -and [PgsReader]::Lev($w.ToLowerInvariant(), $pw.ToLowerInvariant()) -eq 1) {
            $rp = $pw
            if ($w -cmatch '^\p{Lu}' -and $pw -cmatch '^\p{Ll}') { $rp = $pw.Substring(0, 1).ToUpperInvariant() + $pw.Substring(1) }
            elseif ($w -cmatch '^\p{Ll}' -and $pw -cmatch '^\p{Lu}\p{Ll}*$') { $rp = $pw.ToLowerInvariant() }
            [void]$sb.Append($rp); $prevW = $rp
            continue
        }
        # rc13: a call alone on its line with its last mark read as a letter ["Hal" -> "Ha!"], even where the
        # dictionary knows the letters as a name
        $alone = ($t.Substring(0, $m.Index) -match '^\s*(-\s*)?$' -and $t.Substring($end) -match '^\s*$')
        if ($alone -and $w -cmatch '^(\p{Lu}\p{Ll}{0,3})[lnI1\|]$' -and $OcrInterj -contains $Matches[1].ToLowerInvariant()) {
            [void]$sb.Append($Matches[1] + '!')
            continue
        }
        # rc13: a short word in capitals with its ! read as I before a full stop ["GOI." -> "GO!"], even where the
        # dictionary knows the letters ["goi"]; Roman numerals stay
        if ($w -cmatch '^(\p{Lu}{2,4})[I1l]$') {
            $gs = $Matches[1]
            if (-not [regex]::IsMatch($gs, '^[IVXLCDM]+$') -and [regex]::IsMatch($t.Substring($end), '^\.\s*$') -and (Test-KnownLower $gs)) {
                [void]$sb.Append($gs + '!')
                $last = $end + $t.Substring($end).IndexOf('.') + 1
                continue
            }
        }
        $cap = ($sentStart -and $w -cmatch '^\p{Lu}\p{Ll}+[\p{Ll}1\|I]?$' -and -not ($w -cmatch '^\p{Lu}{2}'))
        $check = ($cap -or $w -cmatch '^\p{Ll}' -or ($w.Length -ge 2 -and $w -cmatch '^[\p{Lu}\d]+$' -and $w -cmatch '\p{Lu}{2}'))
        if ($check -and ($w -notmatch '\d' -or $w -match '^[\p{L}]+[1]$')) {
            if (-not (Test-Word $w)) {
                $rest = $t.Substring($end)
                # rc13: also with a full stop after it ["GOI." -> "GO!": the stop goes]
                $dropDot = ($rest -match '^\.\s*$')
                $atEnd = ($rest -match '^\s*$' -or $dropDot -or $rest -match '^["\u201D\]\)]' -or $rest -match '^\s+[\p{Lu}"\u201C\[\(\-]')
                $stemOk = $false
                if ($w.Length -ge 3 -and $atEnd -and $w -cmatch '^(.+?)[lnI1i\|]$') {
                    $stem = $Matches[1]
                    if ($cap) { $stemOk = [WordCheck]::Known($stem.ToLowerInvariant()) } else { $stemOk = (Test-Word $stem) }
                }
                if ($stemOk -and $opener -ne '') {
                    # rc13: inside a [sound] the letter was its closing bracket ["[bell tollsl" -> "[bell tolls]"]
                    $close = ']'; if ($opener -eq '(') { $close = ')' }
                    if ($rest -match '^\s*[\]\)]') { $new = $stem } else { $new = $stem + $close }
                }
                elseif ($stemOk) {
                    $new = $stem + '!'
                    if ($dropDot) { $last = $end + $rest.IndexOf('.') + 1 }
                }
                else {
                    $c = Find-SwapWord $w $cap
                    if ($c -ne '') { $new = $c }
                    elseif ($w.Length -ge 3 -and -not $cap) { $unknown++ }
                }
            }
        }
        [void]$sb.Append($new)
    }
    [void]$sb.Append($t.Substring($last))
    return @($sb.ToString(), $unknown)
}

# rc11: a word read in two pieces ["He y." -> "Hey."]: joined when only the two together make a word
# and a piece on its own is not one [single letters other than a, I, O count as not a word]
function Join-SplitWords([string]$t) {
    if (-not [WordCheck]::Ready) { return $t }
    for ($guard = 0; $guard -lt 6; $guard++) {
        $done = $true
        foreach ($m in [regex]::Matches($t, '(?<![\p{L}\p{N}''])(\p{L}+) (\p{L}+)(?![\p{L}\p{N}''])')) {
            $a = $m.Groups[1].Value; $b = $m.Groups[2].Value
            if ($a.Length -gt 2 -and $b.Length -gt 2) { continue }
            $single = { param($x) ($x.Length -eq 1 -and @('a', 'I', 'O', 'A') -cnotcontains $x) }
            $aBad = ((& $single $a) -or -not (Test-Word $a))
            $bBad = ((& $single $b) -or -not (Test-Word $b))
            if (-not ($aBad -or $bBad)) { continue }
            $j = $a + $b
            if ($j -cmatch '^\p{Lu}\p{Ll}') { if (-not [WordCheck]::Known($j.ToLowerInvariant())) { continue } }
            elseif (-not (Test-Word $j)) { continue }
            $t = $t.Substring(0, $m.Index) + $j + $t.Substring($m.Index + $m.Length)
            $done = $false
            break
        }
        if ($done) { break }
    }
    return $t
}

# ---- rc13: what the whole track teaches: its names and the words it always writes in lower case ----
# rc13: a speaker or sound at the start of a line starts a sentence too ["[Nate] What?", "[sighs] Come on"],
# and so does a music note
$OcrSentStart = '(^\s*(-\s*)?[\u266A\s]*["\u201C\[\(]?\s*$)|(^\s*(-\s*)?[\u266A\s]*[\[\(][^\]\)]*[\]\)]\s+$)|([\.!\?\u2026]["\u201D]?\s+$)|((--|\u2014)\s*$)'
# rc13: calls and sounds people make: never names, however often they are capitalised ["Hey, hey"]
$OcrInterj = @('hey', 'hi', 'hello', 'bye', 'oh', 'ooh', 'wow', 'whoa', 'yeah', 'yep', 'yes', 'no', 'nope', 'okay', 'ok', 'uh', 'um', 'ah', 'aw', 'ha', 'hah', 'huh', 'hmm', 'shh', 'psst', 'whew', 'ow', 'oops', 'mm', 'er', 'eh', 'yo')
# small words before a noun: "the victor" is not the name Victor
$OcrDeterminers = @('the', 'a', 'an', 'this', 'that', 'my', 'your', 'his', 'her', 'our', 'their', 'its', 'every', 'no')

function Learn-TrackCase([string[]]$texts) {
    $cap = @{}; $low = @{}; $title = @{}; $upper = @{}; $titleAll = @{}
    foreach ($t in $texts) {
        foreach ($line in ($t -split "`n")) {
            foreach ($m in [regex]::Matches($line, "\p{L}[\p{L}'\u2019]*")) {
                $w = $m.Value
                if ($w.Length -lt 2) { continue }
                $k = $w.ToLowerInvariant()
                if ($w -cmatch '^\p{Lu}\p{Ll}+$') { $title[$k] = 1 + [int]$title[$k] }
                if ($w -cmatch '^\p{Lu}\p{Ll}+(['']s)?$') { $kk = $k -replace "'s$", ''; $titleAll[$kk] = 1 + [int]$titleAll[$kk] }
                elseif ($w -cmatch '^\p{Lu}+$') { $upper[$k] = 1 + [int]$upper[$k] }
                if ($w -cmatch '^\p{Ll}') { $low[$k] = 1 + [int]$low[$k]; continue }
                if ($w -cmatch '^\p{Lu}[\p{Ll}''\u2019]+$' -and -not ($line.Substring(0, $m.Index) -match $OcrSentStart)) { $cap[$k] = 1 + [int]$cap[$k] }
            }
        }
    }
    $names = @{}; $lower = @{}
    foreach ($k in $cap.Keys) {
        $c = [int]$cap[$k]; $l = [int]$low[$k]
        # a name: capitalised in the middle of sentences again and again ["Sully", "Nate"]
        if (@('sir', "ma'am", 'madam', 'mister') -contains $k -or $OcrInterj -contains $k) { continue }
        if ($k.Length -ge 3 -and $c -ge 3 -and $c -ge 2 * $l) { $names[$k] = $k.Substring(0, 1).ToUpperInvariant() + $k.Substring(1) }
        # a small word the track writes in lower case almost always, read with a capital where the letter
        # looks the same in both cases [o, c, s, u, v, w, x, z: "back Of the room"]
        elseif ($l -ge 3 -and $l -ge 3 * $c -and 'cosuvwxz'.Contains($k.Substring(0, 1))) { $lower[$k] = 1 }
    }
    # rc13: a name that mostly starts lines ["Chloe!", "Chloe, please"]: capitalised four times or more,
    # never in lower case, and not a word the dictionary knows in lower case
    $ready = $false; try { $ready = [WordCheck]::Ready } catch { }
    if ($ready) {
        foreach ($k in $titleAll.Keys) {
            if ($names.ContainsKey($k) -or $k.Length -lt 3 -or [int]$titleAll[$k] -lt 4 -or [int]$low[$k] -gt 0 -or $OcrInterj -contains $k) { continue }
            if ([WordCheck]::Known($k)) { continue }
            $names[$k] = $k.Substring(0, 1).ToUpperInvariant() + $k.Substring(1)
        }
    }
    # short words the track writes normally many times and in capitals only now and then ["No!" / "NO!"]
    $shout = @{}
    foreach ($k in $upper.Keys) { if ($k.Length -le 4 -and [int]$title[$k] -ge 5 -and [int]$upper[$k] * 5 -le [int]$title[$k] -and $OcrKeepCaps -notcontains $k.ToUpperInvariant()) { $shout[$k] = $k.Substring(0, 1).ToUpperInvariant() + $k.Substring(1) } }
    return @{ Names = $names; Lower = $lower; Shout = $shout }
}

# rc13: $prev is the subtitle before [a line that starts after a finished sentence may get its capital back]
function Apply-TrackCase([string]$t, $tc, [string]$prev = '') {
    if ($null -eq $tc -or $t -eq '') { return $t }
    # a name read in two pieces ["N ate!"]
    foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])(\p{Lu}) (\p{Ll}{2,})(?![\p{L}])') | Sort-Object Index -Descending)) {
        $k = ($m.Groups[1].Value + $m.Groups[2].Value).ToLowerInvariant()
        if ($tc.Names.ContainsKey($k)) { $t = $t.Substring(0, $m.Index) + $tc.Names[$k] + $t.Substring($m.Index + $m.Length) }
    }
    if ([WordCheck]::Ready) {
        foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])([B-HJ-NP-Z]) (\p{L}{2,})(?![\p{L}])') | Sort-Object Index -Descending)) {
            $j = $m.Groups[1].Value + $m.Groups[2].Value.ToLowerInvariant()
            if ([WordCheck]::Known($j.ToLowerInvariant()) -and -not [WordCheck]::Known($m.Groups[2].Value.ToLowerInvariant() + 'x')) {
                $t = $t.Substring(0, $m.Index) + $j + $t.Substring($m.Index + $m.Length)
            }
        }
    }
    $out = @()
    $prevLine = ''
    $firstLine = $true
    foreach ($line in ($t -split "`n")) {
        # a line that carries on an unfinished one ["a sketch here / Of a pine tree"] does not start a sentence
        $carry = ($prevLine -ne '' -and $prevLine -notmatch '[\.!\?\u2026:"\u201D\]\)]\s*$' -and $line -notmatch '^\s*-')
        # rc13: the text before this line [the line above, or the subtitle before] ended a sentence
        $before = $prevLine; if ($firstLine) { $before = $prev }
        $afterEnd = ($before.Trim() -eq '' -or $before -match '(?<!\.)[\.!\?]["\u201D\]\)]?\s*$')
        $isFirst = $firstLine
        $firstLine = $false
        $prevLine = $line
        $line = [regex]::Replace($line, '^(\s*-?\s*)oh\b', '$1Oh')
        $sb = New-Object System.Text.StringBuilder
        $last = 0
        foreach ($m in [regex]::Matches($line, "\p{L}[\p{L}'\u2019]*")) {
            $w = $m.Value
            [void]$sb.Append($line.Substring($last, $m.Index - $last))
            $last = $m.Index + $m.Length
            $k = $w.ToLowerInvariant()
            $pre = $line.Substring(0, $m.Index)
            $start = ($pre -match $OcrSentStart)
            if ($carry -and $pre -match '^\s*$') { $start = $false }
            # a name with 's ["sully's"]
            $poss = ''
            if ($k -match "^(.+?)(['\u2019]s)$" -and $tc.Names.ContainsKey($Matches[1])) { $poss = $w.Substring($Matches[1].Length); $k = $Matches[1]; $w = $w.Substring(0, $k.Length) }
            $after = $line.Substring($m.Index + $m.Length)
            # a capital word straight after it: a title before a name ["Captain Elcano", "Sir Francis"]
            $nextCap = ($after -cmatch '^\s+\p{Lu}\p{Ll}')
            $prevWord = ''
            $pm = [regex]::Match($pre, "(\p{L}+)\s+$")
            if ($pm.Success) { $prevWord = $pm.Groups[1].Value.ToLowerInvariant() }
            # rc13: an l read as I inside a word ["ChIoe", "GoIdie"], when that makes a name of this film or a word
            if ($w -cmatch '^\p{L}\p{Ll}*I\p{Ll}+$' -and [WordCheck]::Ready -and -not (Test-Word $w)) {
                $cand = $w.Substring(0, 1) + $w.Substring(1).Replace('I', 'l')
                if ($tc.Names.ContainsKey($cand.ToLowerInvariant()) -or (Test-Word $cand)) { $w = $cand; $k = $w.ToLowerInvariant() }
            }
            $new = $w
            # rc13: a line's first word in lower case where a sentence starts: after a speaker or sound
            # ["[Nate] what?" -> "[Nate] What?"], after a dialogue dash, or after a finished sentence, for the
            # letters that look the same in both cases ["wow." -> "Wow."]
            $capNow = $false
            if ($w -cmatch '^\p{Ll}' -and [WordCheck]::Ready -and ((Test-KnownLower $w) -or $tc.Names.ContainsKey($k))) {
                if ($pre -match '^\s*(-\s*)?[\u266A\s]*[\[\(][^\]\)]*[\]\)]\s+$') { $capNow = $true }
                elseif ('cosuvwxz'.Contains($w.Substring(0, 1)) -and (($pre -match '^\s*-\s*[\u266A\s]*$' -and ($afterEnd -or -not $isFirst)) -or ($pre -match '^[\u266A\s]*$' -and -not $carry -and $afterEnd))) { $capNow = $true }
            }
            if ($capNow) { $new = $w.Substring(0, 1).ToUpperInvariant() + $w.Substring(1) }
            elseif ($w.Length -ge 3 -and $w -cmatch '^\p{Ll}' -and $tc.Names.ContainsKey($k) -and $OcrDeterminers -notcontains $prevWord) { $new = $tc.Names[$k] }
            elseif (-not $start -and -not $nextCap -and $w -cmatch '^\p{Lu}[\p{Ll}''\u2019]*$' -and ($tc.Lower.ContainsKey($k) -or @('sir', "ma'am", 'madam') -contains $k)) { $new = $k }
            elseif ($w -cmatch '^\p{Ll}' -and $pre -match '(?<![\.])[\.!\?]\s+$' -and $pre -notmatch '\b(Mr|Mrs|Ms|Dr|St|vs|etc)\.\s+$' -and ([WordCheck]::Known($w) -or $tc.Names.ContainsKey($k))) {
                # a new sentence inside a line starts with a capital [". people love me"]
                $new = $w.Substring(0, 1).ToUpperInvariant() + $w.Substring(1)
            }
            elseif ($w.Length -ge 3 -and $w -cmatch '^\p{Lu}\p{Ll}+$' -and -not $tc.Names.ContainsKey($k) -and [WordCheck]::Ready -and -not (Test-Word $w)) {
                # one letter off a name of this film ["Sanm" -> "Sam"]
                foreach ($nk in $tc.Names.Keys) {
                    if ($k.StartsWith($nk) -or $nk.StartsWith($k)) { continue }
                    if ($nk.Substring(0, 1) -eq $k.Substring(0, 1) -and [math]::Abs($nk.Length - $k.Length) -le 1 -and [PgsReader]::Lev($nk, $k) -le 1) { $new = $tc.Names[$nk]; break }
                }
                # rc13: or a few shapes off one ["Qtlloe" -> "Chloe": Q for C, tl for h], when only one name is that close
                if ($new -ceq $w) {
                    $best = ''; $bd = 99.0; $second = 99.0
                    foreach ($nk in $tc.Names.Keys) {
                        if ([math]::Abs($nk.Length - $k.Length) -gt 2 -or $k.StartsWith($nk) -or $nk.StartsWith($k)) { continue }
                        $d = [PgsReader]::ShapeDist($k, $nk)
                        if ($d -lt $bd) { $second = $bd; $bd = $d; $best = $nk } elseif ($d -lt $second) { $second = $d }
                    }
                    if ($best -ne '' -and $bd -le 0.8 -and $second - $bd -ge 0.3) { $new = $tc.Names[$best] }
                }
            }
            # a lone capital short word the track writes normally ["NO!" -> "No!"]
            if ($null -ne $tc.Shout -and $w -cmatch '^\p{Lu}{2,4}$' -and $tc.Shout.ContainsKey($k)) { $new = $tc.Shout[$k] }
            [void]$sb.Append($new + $poss)
        }
        [void]$sb.Append($line.Substring($last))
        $out += $sb.ToString()
    }
    return ($out -join "`n")
}

# rc11: brackets in pairs [SDH: sounds and speakers in [ ] or ( )]. A [ read as C, (, {, l, I or 1, a ]
# read as J, l, 1, I, ) or }, or a bracket not read at all is put back; mixed pairs [( ... ]] take the
# track's style. Works on the whole subtitle, so a bracket can open on one line and close on the next.
# Returns @(text, stillUneven)
function Repair-Brackets([string]$s, [string]$style) {
    $ch = New-Object System.Collections.Generic.List[char]
    foreach ($c in $s.ToCharArray()) { $ch.Add($c) }
    $stack = New-Object System.Collections.Generic.List[int]
    $unClose = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $ch.Count; $i++) {
        $c = $ch[$i]
        if ($c -eq '[' -or $c -eq '(') { $stack.Add($i) }
        elseif ($c -eq ']' -or $c -eq ')') {
            if ($stack.Count -gt 0) {
                $o = $stack[$stack.Count - 1]; $stack.RemoveAt($stack.Count - 1)
                $pairOk = (($ch[$o] -eq '[' -and $c -eq ']') -or ($ch[$o] -eq '(' -and $c -eq ')'))
                if (-not $pairOk) {
                    $op = $style; if ($op -eq '') { $op = [string]$ch[$o] }
                    if ($op -eq '[') { $ch[$o] = '['; $ch[$i] = ']' } else { $ch[$o] = '('; $ch[$i] = ')' }
                }
            }
            else { $unClose.Add($i) }
        }
    }
    # edits from the end, so the positions before them stay right: @(pos, 'r' replace | 'i' insert, char)
    $edits = New-Object System.Collections.Generic.List[object]
    foreach ($p in $unClose) {
        $open = '['; if ($ch[$p] -eq ')') { $open = '(' }
        $st = 0
        for ($q = $p - 1; $q -ge 0; $q--) { if ($ch[$q] -eq "`n" -or $ch[$q] -eq ']' -or $ch[$q] -eq ')') { $st = $q + 1; break } }
        while ($st -lt $p -and ($ch[$st] -eq ' ' -or $ch[$st] -eq '-')) { $st++ }
        if ($st -ge $p) { $edits.Add(@($p, 'i', $open)); continue }
        $c0 = [string]$ch[$st]
        $next = ''; if ($st + 1 -lt $ch.Count) { $next = [string]$ch[$st + 1] }
        if (@('(', '{', '<', '|') -contains $c0) { $edits.Add(@($st, 'r', $open)); continue }
        if (@('C', 'l', 'I', '1', 'c', 't') -ccontains $c0) {
            # "C engine revs]": the C was the bracket, and the space after it goes
            if ($next -eq ' ') { $edits.Add(@($st, 'r', $open)); $edits.Add(@(($st + 1), 'd', ' ')); continue }
            $wm = [regex]::Match(($s.Substring($st)), '^[\p{L}\p{N}]+')
            if ($wm.Success -and $wm.Value.Length -ge 3 -and [WordCheck]::Ready -and (Test-Word $wm.Value.Substring(1)) -and -not (Test-Word $wm.Value)) { $edits.Add(@($st, 'r', $open)); continue }
        }
        $edits.Add(@($st, 'i', $open))
    }
    foreach ($o in $stack) {
        $close = ']'; if ($ch[$o] -eq '(') { $close = ')' }
        $en = $ch.Count
        for ($q = $o + 1; $q -lt $ch.Count; $q++) { if ($ch[$q] -eq "`n" -or $ch[$q] -eq '[' -or $ch[$q] -eq '(') { $en = $q; break } }
        $e = $en - 1
        while ($e -gt $o -and $ch[$e] -eq ' ') { $e-- }
        if ($e -le $o) { continue }
        $c1 = [string]$ch[$e]
        if (@(')', '}', '>', '|') -contains $c1 -or (@('J', 'l', '1', 'I') -ccontains $c1 -and $e -gt 0 -and [string]$ch[$e - 1] -match '[\p{Ll}\s]')) {
            $wordOk = $true
            if ($c1 -match '\p{L}' -and [WordCheck]::Ready) {
                $q = $e; while ($q -gt $o + 1 -and [string]$ch[$q - 1] -match '\p{L}') { $q-- }
                $wd = (-join $ch.GetRange($q, $e - $q + 1).ToArray())
                $wordOk = ((Test-Word $wd.Substring(0, $wd.Length - 1)) -and -not (Test-Word $wd))
            }
            if ($wordOk) { $edits.Add(@($e, 'r', $close)); continue }
        }
        $edits.Add(@(($e + 1), 'i', $close))
    }
    if ($edits.Count -gt 0) {
        $arr = $edits.ToArray()
        $keys = New-Object 'int[]' $arr.Length
        for ($q = 0; $q -lt $arr.Length; $q++) { $keys[$q] = [int]$arr[$q][0] }
        [Array]::Sort($keys, $arr)
        for ($q = $arr.Length - 1; $q -ge 0; $q--) {
            $ed = $arr[$q]
            if ($ed[1] -eq 'r') { $ch[[int]$ed[0]] = [char]$ed[2] }
            elseif ($ed[1] -eq 'd') { $ch.RemoveAt([int]$ed[0]) }
            else { $ch.Insert([int]$ed[0], [char]$ed[2]) }
        }
    }
    $out = -join $ch.ToArray()
    # rc13: a whole pair in the other style becomes the track's ["(creaking)" on a [ ] track]
    if ($style -eq '[') { $out = [regex]::Replace($out, '\(([^\(\)\[\]\n]+)\)', '[$1]') }
    elseif ($style -eq '(') { $out = [regex]::Replace($out, '\[([^\(\)\[\]\n]+)\]', '($1)') }
    $bal = (([regex]::Matches($out, '\[')).Count -ne ([regex]::Matches($out, '\]')).Count) -or (([regex]::Matches($out, '\(')).Count -ne ([regex]::Matches($out, '\)')).Count)
    return @($out, $bal)
}

# rc13: quotes in pairs, like the brackets: with an odd number of quotes, a closing quote read as L', l',
# I' or '' at the end of a line ["...into pine. L'" -> "...into pine.\""], or an opening one at the start
# of a line before a capital, is put back
function Repair-Quotes([string]$s) {
    $q = ([regex]::Matches($s, '["\u201C\u201D]')).Count
    if (($q % 2) -eq 0) { return $s }
    $lines = @($s -split "`n")
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $n = [regex]::Replace($lines[$i], "([\.!\?,\u2026])\s*[LlI1]?['\u2019]{1,2}\s*$", '$1"')
        if ($n -cne $lines[$i]) { $lines[$i] = $n; return ($lines -join "`n") }
    }
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $n = [regex]::Replace($lines[$i], "^(\s*-?\s*)[LlI1]?['\u2019]{2}(?=\p{Lu})", '$1"')
        if ($n -cne $lines[$i]) { $lines[$i] = $n; return ($lines -join "`n") }
    }
    # rc13: a line that opens a quote and ends a sentence with it still open ["- "Wish you were here..."]:
    # the closing quote was not read [not after a comma: the quote goes on in the next line]
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if ($lines[$i] -match '^\s*-?\s*["\u201C]' -and (([regex]::Matches($lines[$i], '["\u201C\u201D]')).Count % 2) -eq 1 -and $lines[$i] -match '([\.!\?\u2026]|--)$') {
            $lines[$i] += '"'
            return ($lines -join "`n")
        }
    }
    return $s
}

# rc13: the ] of a speaker or sound at the start of a line read as a letter or a mark ["[Natel Um...",
# "[man! Sure, you do.", "[man 11 Get out.", "[Nate1 yeah."]: put back where the line has no ] of its own,
# when the word before it is a word or a name of this film and the word with the letter is not
function Repair-Tags([string]$s) {
    $out = @()
    foreach ($ln in ($s -split "`n")) {
        $m = [regex]::Match($ln, '^(\s*(?:-\s*)?(?:\u266A\s*)?)\[([^\[\]]{1,40}?)([!1lIJ\|])(\s+)(?=["\u201C\p{L}\.\-])')
        if ($m.Success -and $ln.IndexOf(']') -lt 0) {
            $body = $m.Groups[2].Value; $c = $m.Groups[3].Value
            $ok = $false
            if ($c -eq '!' -or $c -eq '|' -or $c -eq 'J') { $ok = ($body -match '[\p{L}\p{N}]$') }
            elseif ($c -eq '1' -and $body -match '\d$') { $ok = $true }
            elseif ($body -match '(\p{L}+)$') {
                $wd = $Matches[1]
                $known = ((Test-Word $wd) -or ($null -ne $script:OcrNames -and $script:OcrNames.ContainsKey($wd.ToLowerInvariant())))
                $ok = ($known -and -not (Test-Word ($wd + $c)))
            }
            if ($ok) { $ln = $m.Groups[1].Value + '[' + $body + ']' + $m.Groups[4].Value + $ln.Substring($m.Index + $m.Length) }
        }
        $out += $ln
    }
    return ($out -join "`n")
}

# Common OCR slips, by language. Returns @(text, uncertain)
# 1.2.0: which step changed which words, for the Test window ["word fixes: Natel->Nate"]; $null when nobody
# is listening [only the main read of each subtitle is traced, not its other read or the AI's]
$script:OcrTrace = $null
function Add-OcrTrace([string]$step, [string]$before, [string]$after) {
    if ($null -eq $script:OcrTrace -or $before -ceq $after) { return }
    $a = @($before -split '\s+' | Where-Object { $_ -ne '' })
    $b = @($after -split '\s+' | Where-Object { $_ -ne '' })
    $parts = @()
    if ($a.Count -eq $b.Count) {
        for ($i = 0; $i -lt $a.Count; $i++) { if ($a[$i] -cne $b[$i]) { $parts += ($a[$i] + '->' + $b[$i]) } }
    }
    else {
        $bt = ($before -replace '\s+', ' ').Trim(); $at = ($after -replace '\s+', ' ').Trim()
        if ($bt.Length -gt 60) { $bt = $bt.Substring(0, 57) + '...' }
        if ($at.Length -gt 60) { $at = $at.Substring(0, 57) + '...' }
        $parts += ('"' + $bt + '" -> "' + $at + '"')
    }
    if ($parts.Count -gt 0) { [void]$script:OcrTrace.Add($step + ': ' + ($parts -join ', ')) }
}

function Repair-OcrText([string[]]$lines, [string]$pre, [string]$style = '') {
    $out = New-Object System.Collections.Generic.List[string]
    $unsure = $false
    # rc13: another line of the subtitle written normally ["- Clear! / - GO!"]
    $anyLower = ((@($lines) -join ' ') -cmatch '\p{Ll}{2}')
    foreach ($ln in $lines) {
        $t = ([string]$ln).Trim()
        if ($t -eq '') { continue }
        $t0 = $t
        $t = $t.Replace('|', 'I')
        # rc13: an italic W read as 1/1/, l/l/ or \/\/ ["1/1/e're" -> "We're"], two quotes read as ' '
        $t = [regex]::Replace($t, "(?<![\p{L}\p{N}])(?:[1lI]/[1lI]/|\\/\\/)(?=[\p{L}'\u2019])", 'W')
        $t = [regex]::Replace($t, "(?<![^\s\-])' '(?=\p{L})", '"')
        # rc13: an a with an acute accent read as a with a ring ["Sebasti\u00E5n"], outside the languages that have it
        if (@('sv', 'da', 'nb', 'nn', 'no', 'fi', 'is') -notcontains $pre) {
            $t = [regex]::Replace($t, '(?<=\p{L})\u00E5|\u00E5(?=\p{L})', [string][char]0x00E1)
            $t = [regex]::Replace($t, '(?<=\p{L})\u00C5|\u00C5(?=\p{Ll})', [string][char]0x00C1)
        }
        # rc13: the Spanish "la" read with a capital I ["de Ia Isla"]
        $t = [regex]::Replace($t, '(?<=(?<![\p{L}])\p{Ll}{1,4} )Ia(?![\p{L}])', 'la')
        # rc13: an H read as I and a dash ["I--dey" -> "Hey"], when only that makes a word
        if ([WordCheck]::Ready) {
            foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])[I1l](?:--|\u2014|-)([dlI1\|]?)(\p{Ll}+)') | Sort-Object Index -Descending)) {
                $tail = $m.Groups[1].Value + $m.Groups[2].Value
                $cand = 'H' + $m.Groups[2].Value
                if ($m.Groups[1].Value -ne '' -and -not (Test-Word $tail) -and (Test-Word $cand)) { $t = $t.Substring(0, $m.Index) + $cand + $t.Substring($m.Index + $m.Length) }
            }
        }
        if ($pre -eq 'en') {
            # rc13: I and ? read as 1 and 2 around a broken-off word ["Why am 1--2 Why are you here?"]
            #   [a count like "1--2--3" stays]
            $t = [regex]::Replace($t, '(?<=\p{L} )1(--|\u2014)2(?=\s+\p{Lu}|\s*$)', 'I$1?')
            $t = [regex]::Replace($t, '(?<=\p{L} )1(?=(--|\u2014)(\s|$))', 'I')
            # rc13: "Ah" read as "All" before a comma ["All, shit!" -> "Ah, shit!"]
            $t = [regex]::Replace($t, '^(\s*-?\s*)All,(?=\s+\p{Ll})', '$1Ah,')
            # rc13: an italic I read as / ["I like you. / really do.", "/'m"]
            $t = [regex]::Replace($t, "(?<![^\s\-""])/(?=\s+\p{L}|['\u2019](m|ll|ve|d)\b)", 'I')
            # l read for I [the classic]
            $t = [regex]::Replace($t, "(?<![A-Za-z])l(?=['\u2019](m|ll|ve|d)\b)", 'I')
            $t = [regex]::Replace($t, '(^|[\s"\-\(\[])l(?=\s)', '$1I')
            $t = [regex]::Replace($t, '(^|[\s"\-\(\[])l(?=(t|f|n|s)\b)', '$1I')
        }
        # spaces before punctuation, doubled marks, digits inside words
        $t = [regex]::Replace($t, '\s+([,\.!\?;:])(?=\s|$)', '$1')
        $t = $t.Replace("''", '"').Replace(',,', ',')
        $t = [regex]::Replace($t, '\.\s\.\s\.', '...')
        $t = [regex]::Replace($t, '(?<=\p{Ll})0(?=\p{Ll})', 'o')
        $t = [regex]::Replace($t, '(?<=\p{Ll})1(?=\p{Ll})', 'l')
        if ($pre -eq 'ro') { $t = $t.Replace([string][char]0x015F, [string][char]0x0219).Replace([string][char]0x015E, [string][char]0x0218).Replace([string][char]0x0163, [string][char]0x021B).Replace([string][char]0x0162, [string][char]0x021A) }
        # rc13: W read as VV ["VVe", "VVhere"], w as vv inside words
        $t = [regex]::Replace($t, '(?<![\p{L}])VV(?=\p{Ll})', 'W')
        $t = [regex]::Replace($t, '(?<![\p{L}])vv(?=\p{Ll})', 'w')
        # rc13: a dialogue dash read as _ or a long dash, I'll read as I'l, a full stop read as - at the end
        $t = [regex]::Replace($t, '^[_\u2014\u2013]\s*(?=\S)', '- ')
        $t = [regex]::Replace($t, "(?<=\p{L})['\u2019]l\b", "'ll")
        $t = [regex]::Replace($t, '(?<=\p{Ll})-$', '.')
        # a dialogue dash with no space after it
        $t = [regex]::Replace($t, '^-(?=\S)', '- ')
        # rc13: an italic m read as n-I ["then-I" -> "them"], when that makes a word
        if ([WordCheck]::Ready) {
            foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])(\p{L}+)n-[I1l](?![\p{L}])') | Sort-Object Index -Descending)) {
                $cand = $m.Groups[1].Value + 'm'
                if (Test-Word $cand) { $t = $t.Substring(0, $m.Index) + $cand + $t.Substring($m.Index + $m.Length) }
            }
        }
        Add-OcrTrace 'clean-up' $t0 $t
        $t1 = $t
        $t = Join-SplitWords $t
        Add-OcrTrace 'split words joined' $t1 $t
        $t1 = $t
        $rw = Repair-Words $t $anyLower
        $t = [string]$rw[0]
        Add-OcrTrace 'word fixes' $t1 $t
        $t1 = $t
        if ([int]$rw[1] -gt 0) { $unsure = $true }
        # rc13: a word broken off and started again, the start misread ["Fifty-fit--?" -> "Fifty-fif--?"]
        foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])(\p{L}{3,})-(\p{L}{2,})(?=--|\.\.\.|\u2026|\u2014)') | Sort-Object Index -Descending)) {
            $aW = $m.Groups[1].Value; $bW = $m.Groups[2].Value
            if ($bW.Length -ge $aW.Length) { continue }
            $pfx = $aW.Substring(0, $bW.Length)
            # only a look-alike letter [t for f], not any letter ["Twenty-two..." stays]
            if ($pfx.ToLowerInvariant() -eq $bW.ToLowerInvariant() -or [PgsReader]::ShapeDist($bW, $pfx) -gt 0.5) { continue }
            $nb = $pfx; if ($bW -cmatch '^\p{Ll}') { $nb = $pfx.ToLowerInvariant() }
            $t = $t.Substring(0, $m.Groups[2].Index) + $nb + $t.Substring($m.Groups[2].Index + $bW.Length)
        }
        Add-OcrTrace 'word started again' $t1 $t
        if ($t -match '[^\p{L}\p{N}\s\.,!\?''"\-:;\u2026\u266A\(\)\[\]%&/\$#@\*\u2018\u2019\u201C\u201D\u00AB\u00BB\u201E\u2013\u2014]') { $unsure = $true }
        $out.Add($t)
    }
    $txt = $out -join "`n"
    $t1 = $txt
    $txt = Repair-Quotes $txt
    Add-OcrTrace 'quotes' $t1 $txt
    $t1 = $txt
    if ($txt -match '\[') { $txt = Repair-Tags $txt }
    Add-OcrTrace 'speaker tags' $t1 $txt
    $t1 = $txt
    # rc13: a sound on its own line with both brackets misread ["I groans!" -> "[groans]"] on a [ ] track:
    # "I" before a verb with -s cannot be English
    if ($style -eq '[' -and [WordCheck]::Ready) {
        $ls2 = @($txt -split "`n")
        for ($q = 0; $q -lt $ls2.Count; $q++) {
            $gm = [regex]::Match($ls2[$q], '^(\s*-?\s*)[I1l\|] ?(\p{Ll}{3,}s)[!1lI\|\]]?\s*$')
            if ($gm.Success -and $gm.Groups[2].Value -notmatch 'ss$' -and @('always', 'perhaps', 'sometimes', 'unless', 'besides', 'towards', 'thus') -notcontains $gm.Groups[2].Value -and (Test-Word $gm.Groups[2].Value)) { $ls2[$q] = $gm.Groups[1].Value + '[' + $gm.Groups[2].Value + ']' }
        }
        $txt = $ls2 -join "`n"
    }
    Add-OcrTrace 'sound line' $t1 $txt
    $t1 = $txt
    if ($txt -match '[\[\]\(\)]') {
        $rb = Repair-Brackets $txt $style
        $txt = [string]$rb[0]
        if ([bool]$rb[1]) { $unsure = $true }
        # rc13: a mark or a lone letter read just before the closing bracket ["[panting!]", "[exhales I]"]
        $txt = [regex]::Replace($txt, '(?<=\p{L})!(?=[\]\)])', '')
        #   [not a digit: "[man 1]" stays]
        $txt = [regex]::Replace($txt, '(?<=\p{Ll})\s+[Il\|](?=[\]\)])', '')
    }
    Add-OcrTrace 'brackets' $t1 $txt
    return @($txt, $unsure)
}

# Windows OCR of one picture: its lines, each with the middle height and the boxes of its words
function Read-WinOcrRaw($engine, [string]$png) {
    $file = Wait-WinRt ([Windows.Storage.StorageFile]::GetFileFromPathAsync($png)) ([Windows.Storage.StorageFile])
    $stream = Wait-WinRt ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    $bmp = $null
    try {
        $dec = Wait-WinRt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $bmp = Wait-WinRt ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        $res = Wait-WinRt ($engine.RecognizeAsync($bmp)) ([Windows.Media.Ocr.OcrResult])
        $lines = @()
        foreach ($l in $res.Lines) {
            $r = New-Object System.Collections.Generic.List[double]
            $ws = @()
            $cy = 0.0; $nw = 0
            foreach ($w in $l.Words) {
                $b = $w.BoundingRect
                $r.Add([double]$b.X); $r.Add([double]$b.Y); $r.Add([double]$b.Width); $r.Add([double]$b.Height)
                $cy += [double]$b.Y + [double]$b.Height / 2.0; $nw++
                $ws += , @{ T = [string]$w.Text; X = [double]$b.X; W = [double]$b.Width; H = [double]$b.Height; Cy = ([double]$b.Y + [double]$b.Height / 2.0) }
            }
            if ($nw -gt 0) { $cy = $cy / $nw }
            $lines += , @{ Text = [string]$l.Text; Cy = $cy; Rects = $r.ToArray(); Words = $ws }
        }
        return $lines
    }
    finally {
        try { $stream.Dispose() } catch { }
        if ($null -ne $bmp) { try { $bmp.Dispose() } catch { } }
    }
}

function Read-WinOcrImage($engine, [string]$png) {
    return @(Read-WinOcrRaw $engine $png | ForEach-Object { [string]$_.Text })
}

function Get-OcrScale($ev, [double]$want, [double]$maxDim) {
    return [math]::Min($want, [math]::Min(($maxDim - 40.0) / [math]::Max(1, $ev.W), ($maxDim - 40.0) / [math]::Max(1, $ev.H)))
}

function Get-InkChars([string]$s) { return ($s -replace '\s', '').Length }

# rc13: the words of a read, in the subtitle's own pixels [from a picture saved at scale sc, of a piece
# that starts ox, oy into the subtitle; sh: the piece was stood upright with that shear first, so each word
# moves back by its height and grows by its slant]: @{ T; X0; X1; H; Cy }
function Convert-OcrWords($raw, [double]$sc, [double]$ox, [double]$oy, [double]$sh = 0.0) {
    $out = @()
    foreach ($l in $raw) {
        foreach ($w in $l.Words) {
            $cyl = ($w.Cy - [PgsReader]::Pad) / $sc
            $h = $w.H / $sc
            $x0 = ($w.X - [PgsReader]::Pad) / $sc - $sh * $cyl + $ox
            $x1 = $x0 + $w.W / $sc
            $wd = 0.0
            if ($sh -gt 0) { $wd = $sh * $h / 2.0; $x0 -= $wd; $x1 += $wd }
            $out += , @{ T = [string]$w.T; X0 = $x0; X1 = $x1; H = $h; Cy = $cyl + $oy; Wd = $wd }
        }
    }
    return $out
}

# The words of a row as text, left to right. rc13: punctuation read from the ink joins the word before it
# ["found" "." -> "found."], an opening quote the word after it; a mark the word has already is not doubled.
function Get-WordsText($words) {
    $s = ''
    $glue = $false
    foreach ($w in @($words | Sort-Object { [double]$_.X0 })) {
        $t = [string]$w.T
        if ($t -eq '') { continue }
        if ([bool]$w.Mark -and [string]$w.Kind -eq 'end' -and $s -ne '') {
            $last = $s.Substring($s.Length - 1)
            if ($t -eq '...') { $s = $s.TrimEnd('.') + '...' }
            elseif ('.,!?;:'.Contains($last)) { }
            else { $s += $t }
            $glue = $false
            continue
        }
        if ($s -ne '' -and -not $glue) { $s += ' ' }
        $s += $t
        $glue = ([bool]$w.Mark -and [string]$w.Kind -eq 'open')
    }
    return $s
}

# rc13: the lines of one row's words: grouped by height [two lines whose letters touch can share a row],
# then left to right
function Get-RowLines($words) {
    $ws = @($words | Sort-Object { [double]$_.Cy })
    if ($ws.Count -eq 0) { return @() }
    $hs = @($ws | ForEach-Object { [double]$_.H } | Sort-Object)
    $mh = [math]::Max(4.0, $hs[[int]($hs.Count / 2)])
    $out = @()
    $cur = New-Object System.Collections.ArrayList
    $curCy = [double]$ws[0].Cy
    foreach ($w in $ws) {
        if ([double]$w.Cy - $curCy -gt 0.6 * $mh -and $cur.Count -gt 0) { $out += (Get-WordsText $cur); $cur.Clear() }
        if ($cur.Count -eq 0) { $curCy = [double]$w.Cy }
        [void]$cur.Add($w)
    }
    if ($cur.Count -gt 0) { $out += (Get-WordsText $cur) }
    return $out
}

# rc13: the ways a piece is read: @(scale, picture [0 as it is, 1 hard edges, 2 thicker strokes], shear).
# A slanted [italic] piece is read stood upright first.
function Get-OcrTries([double]$slant) {
    if ($slant -gt 0) { return @(@(3.0, 0, $slant), @(3.0, 0, 0.0), @(4.0, 1, $slant), @(3.0, 2, $slant)) }
    return @(@(3.0, 0, 0.0), @(4.0, 1, 0.0), @(3.0, 2, 0.0))
}

# One read of a piece of a subtitle, in the subtitle's own pixels
function Read-OcrTry($engine, $ev, $c, [string]$png, [double]$maxDim, $try) {
    if ($null -eq $c) { return @() }
    $e2 = $c; $sh = [double]$try[2]
    $words = @()
    try {
        if ($sh -gt 0) { $e2 = [PgsReader]::Shear($e2, $sh) }
        if ([int]$try[1] -gt 0) { $e2 = [PgsReader]::Variant($e2, [int]$try[1]) }
        $sc2 = Get-OcrScale $e2 ([double]$try[0]) $maxDim
        [PgsReader]::SavePng($e2, $png, $sc2)
        $words = @(Convert-OcrWords @(Read-WinOcrRaw $engine $png) $sc2 ([double]($c.X - $ev.X)) ([double]($c.Y - $ev.Y)) $sh)
    }
    catch { $words = @() }
    Remove-Quiet $png
    return $words
}

# rc13: a piece of a subtitle read on its own, each way in turn until one gives text. Words in the
# subtitle's own pixels, or none.
function Read-OcrPiece($engine, $ev, $c, [string]$png, [double]$maxDim, [double]$slant = 0.0) {
    if ($null -eq $c) { return @() }
    foreach ($try in (Get-OcrTries $slant)) {
        $words = @(Read-OcrTry $engine $ev $c $png $maxDim $try)
        $wt = Get-WordsText $words
        if ((Get-InkChars $wt) -gt 0 -and $wt -match '[\p{L}\p{N}!\?]') { return $words }
    }
    return @()
}

# rc13: a row that every usual way read as nothing: bigger, smaller, thicker, and last with a helper word
# drawn in front of it [only what lies over the row itself is kept]
function Read-OcrHard($engine, $ev, $c, [string]$png, [double]$maxDim, [double]$slant) {
    if ($null -eq $c) { return @() }
    foreach ($try in @(@(5.0, 0, $slant), @(1.5, 0, $slant), @(4.0, 2, $slant))) {
        $words = @(Read-OcrTry $engine $ev $c $png $maxDim $try)
        $wt = Get-WordsText $words
        if ((Get-InkChars $wt) -gt 0 -and $wt -match '[\p{L}\p{N}!\?]') { return $words }
    }
    try {
        $src = $c; if ($slant -gt 0) { $src = [PgsReader]::Shear($c, $slant) }
        $hp = [PgsReader]::WithHelper($src, 'Text')
        $start = [double]($c.X - $ev.X)
        foreach ($scale in @(3.0, 2.0)) {
            $words = @(Read-OcrTry $engine $ev $hp $png $maxDim @($scale, 0, 0.0))
            $keep = @($words | Where-Object { ([double]$_.X0 + [double]$_.X1) / 2.0 -gt $start })
            $wt = Get-WordsText $keep
            if ((Get-InkChars $wt) -gt 0 -and $wt -match '[\p{L}\p{N}!\?]') { return $keep }
        }
    }
    catch { }
    return @()
}

# rc13: how good a read of one row looks: letters of real words count for it, letters of unknown words
# against it, digits and a few punctuation marks a little for it, ink nobody read against it
#   rc13: $wordsOnly, for two reads with different words ["Aye." / "Rye"]: the punctuation and the small
#   specks left out [a full stop one read covered] do not count, so they cannot pick the word
function Get-ReadScore($words, $ev, [int]$y0, [int]$y1, [int]$gap, [bool]$wordsOnly = $false) {
    $t = Get-WordsText $words
    $sc = 0.0
    $ready = $false; try { $ready = [WordCheck]::Ready } catch { }
    foreach ($m in [regex]::Matches($t, "\p{L}[\p{L}'\u2019]*")) {
        $w = $m.Value.TrimEnd("'", [char]0x2019)
        $n = $w.Length
        if ($n -eq 0) { continue }
        if (-not $ready) { $sc += 0.5 * $n }
        elseif ($n -eq 1) { if (@('a', 'I', 'A', 'O') -ccontains $w) { $sc += 1 } else { $sc -= 1 } }
        elseif (Test-Word $w) { $sc += $n }
        elseif ($w -cmatch '^\p{Lu}\p{Ll}+$') { $sc -= 0.2 * $n }
        else { $sc -= 0.5 * $n }
    }
    $sc += 0.5 * ([regex]::Matches($t, '\d')).Count
    if (-not $wordsOnly) { $sc += 0.5 * [math]::Min(3, ([regex]::Matches($t, '[\.,!\?]')).Count) }
    $xr = @($words | ForEach-Object { [double]$_.X0; [double]$_.X1 })
    $runs = [PgsReader]::UncoveredRuns($ev, $y0, $y1, [double[]]$xr, $gap)
    $unc = 0
    for ($q = 2; $q -lt $runs.Length; $q += 3) {
        if ($wordsOnly -and ($runs[$q - 1] - $runs[$q - 2]) -lt ($y1 - $y0) * 0.45) { continue }
        $unc += $runs[$q]
    }
    $sc -= $unc / [math]::Max(1.0, ($y1 - $y0) * 0.45)
    return $sc
}

# rc13: a punctuation mark read from ink no word covers, as a word of its own that joins its neighbour
# [$null when it cannot be placed: a full stop with no word before it, a dash in the middle of a line]
function New-MarkWord([string]$mk, [double]$rx0, [double]$rx1, [int]$y0, [int]$y1, $rowWords, [double]$rowH) {
    $leftGap = 1e9; $rightGap = 1e9
    foreach ($w in $rowWords) {
        if ([bool]$w.Mark) { continue }
        if ($w.X1 -le $rx0 + 1) { $g = $rx0 - $w.X1; if ($g -lt $leftGap) { $leftGap = $g } }
        if ($w.X0 -ge $rx1 - 1) { $g = $w.X0 - $rx1; if ($g -lt $rightGap) { $rightGap = $g } }
    }
    $near = $rowH * 0.4
    $kind = 'end'
    if ($mk -eq '"' -or $mk -eq "'") {
        if ($rightGap -le $near -and $leftGap -gt $near) { $kind = 'open' }
        elseif ($leftGap -gt $near) { return $null }
    }
    elseif ($mk -eq '...') { if ($leftGap -gt $near * 1.5) { $kind = 'open' } }
    elseif ($mk -eq '-') {
        # only the dash at the start of a line [a speaker]
        if ($leftGap -lt 1e8 -or $rightGap -gt $rowH) { return $null }
        $kind = 'lone'
    }
    elseif ($leftGap -gt $rowH) { return $null }
    return @{ T = $mk; X0 = $rx0; X1 = $rx1; H = $rowH; Cy = ($y0 + $y1) / 2.0; Mark = $true; Kind = $kind }
}

# rc13: a music note read from the ink at the start or end of a line, as a word of its own
$OcrNote = [string][char]0x266A
function New-NoteWord([double]$x0, [double]$x1, [int]$y0, [int]$y1, [double]$rowH) {
    return @{ T = $OcrNote; X0 = $x0; X1 = $x1; H = $rowH; Cy = ($y0 + $y1) / 2.0; Mark = $true; Kind = 'lone' }
}

# rc13: ink at the start or the end of a row [no word of the row before it, or none after it]
function Test-RowEdge($rowWords, [double]$x0, [double]$x1) {
    $before = $false; $after = $false
    foreach ($w in $rowWords) {
        if ([bool]$w.Mark) { continue }
        if ([double]$w.X1 -le $x0 + 1) { $before = $true }
        if ([double]$w.X0 -ge $x1 - 1) { $after = $true }
    }
    return (-not $before -or -not $after)
}

# rc13: a word OCR may have made of a note ["S", "9", "90", "uz", "i"]: short, and not a real word of two or
# three letters [the shape check on the ink decides]
function Test-NoteText([string]$t) {
    $c = $t.Trim()
    if ($c -eq '' -or $c.Length -gt 3 -or $c -eq $OcrNote) { return $false }
    if ($c -match '^\p{L}{2,3}$' -and (Test-Word $c)) { return $false }
    return $true
}

# rc13: is the ink under x0..x1 of a row a note? On a slanted row the row stood upright is looked at
# [$up: @(picture, shear, offX, offY, top, bottom), or $null]
function Test-NoteInk($ev, $up, [int]$y0, [int]$y1, [double]$x0, [double]$x1, [double]$cy) {
    try {
        if ($null -ne $up) {
            $s = [double]$up[1]; $cyl = $cy - [double]$up[3]
            $a = $x0 - [double]$up[2] + $s * $cyl; $b = $x1 - [double]$up[2] + $s * $cyl
            return [bool][PgsReader]::IsNote($up[0], [int]$up[4], [int]$up[5], [int][math]::Floor($a), [int][math]::Ceiling($b))
        }
        return [bool][PgsReader]::IsNote($ev, $y0, $y1, [int][math]::Floor($x0), [int][math]::Ceiling($x1))
    }
    catch { return $false }
}

# rc13: a narrow piece left out [a lone "I", the first letter of a line] read together with the word beside
# it, which OCR reads far better than one letter alone. Only what lies over the piece is kept.
function Read-OcrBeside($engine, $ev, [string]$png, [double]$maxDim, [double]$slant, [int]$y0, [int]$y1, [int]$rx0, [int]$rx1, $rowWords, [double]$rowH) {
    $ws = @($rowWords | Where-Object { -not [bool]$_.Mark } | Sort-Object { [double]$_.X0 })
    $li = -1; $ri = -1
    for ($i = 0; $i -lt $ws.Count; $i++) {
        if ($ws[$i].X1 -le $rx0 + 1) { $li = $i }
        if ($ri -lt 0 -and $ws[$i].X0 -ge $rx1 - 1) { $ri = $i }
    }
    $m = $rowH * 0.2
    $nb = $null
    if ($ri -ge 0) {
        $nb = $ws[$ri]
        $cx0 = $rx0 - $m; if ($li -ge 0) { $cx0 = [math]::Max($cx0, $ws[$li].X1 + 1) }
        $cx1 = $nb.X1 + $m; if ($ri + 1 -lt $ws.Count) { $cx1 = [math]::Min($cx1, $ws[$ri + 1].X0 - 1) }
    }
    elseif ($li -ge 0) {
        $nb = $ws[$li]
        $cx0 = $nb.X0 - $m; if ($li -gt 0) { $cx0 = [math]::Max($cx0, $ws[$li - 1].X1 + 1) }
        $cx1 = $rx1 + $m
    }
    else { return @() }
    $c = [PgsReader]::CropX($ev, [int][math]::Floor($cx0), [int][math]::Ceiling($cx1), $y0, $y1)
    if ($null -eq $c) { return @() }
    $nbT = ([string]$nb.T) -replace '[^\p{L}\p{N}]', ''
    $zx0 = $rx0 - $m; $zx1 = $rx1 + $m
    $maxCh = [math]::Ceiling(($zx1 - $zx0) / [math]::Max(1.0, $rowH * 0.25))
    foreach ($try in (Get-OcrTries $slant)) {
        $got = @(Read-OcrTry $engine $ev $c $png $maxDim $try)
        if ($got.Count -eq 0) { continue }
        $in = @($got | Where-Object { $cx = ([double]$_.X0 + [double]$_.X1) / 2.0; $cx -ge $zx0 -and $cx -le $zx1 })
        if ($in.Count -gt 0) {
            $it = Get-WordsText $in
            if ((Get-InkChars $it) -gt 0 -and (Get-InkChars $it) -le $maxCh -and $it -match '[\p{L}\p{N}]') { return $in }
            continue
        }
        # the letter read as part of the word ["Ireally"]: the extra letters are the piece
        if ($nbT.Length -ge 2) {
            foreach ($w in $got) {
                $t = [string]$w.T
                $tl = $t -replace '[^\p{L}\p{N}]', ''
                if ($tl.Length -le $nbT.Length -or $tl.Length -gt $nbT.Length + 3) { continue }
                if ($ri -ge 0 -and $tl.EndsWith($nbT, [System.StringComparison]::OrdinalIgnoreCase)) {
                    return @(, @{ T = $tl.Substring(0, $tl.Length - $nbT.Length); X0 = [double]$rx0; X1 = [double]$rx1; H = $rowH; Cy = ($y0 + $y1) / 2.0 })
                }
                if ($ri -lt 0 -and $tl.StartsWith($nbT, [System.StringComparison]::OrdinalIgnoreCase)) {
                    return @(, @{ T = $tl.Substring($nbT.Length); X0 = [double]$rx0; X1 = [double]$rx1; H = $rowH; Cy = ($y0 + $y1) / 2.0 })
                }
            }
        }
    }
    return @()
}

# rc13: a word the dictionary does not know, read again on its own [stood upright, bigger, hard edges,
# thicker]. The new read is used when it is one real word, and close in shape to the old one. Returns the
# new text or ''.
function Read-OcrWordAgain($engine, $ev, [string]$png, [double]$maxDim, [double]$slant, [int]$y0, [int]$y1, $w, [double]$lx, [double]$rx, [double]$rowH) {
    $old = [string]$w.T
    $core = $old -replace '^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', ''
    $m = $rowH * 0.25
    $c = [PgsReader]::CropX($ev, [int][math]::Floor([math]::Max($lx + 1, $w.X0 - $m)), [int][math]::Ceiling([math]::Min($rx - 1, $w.X1 + $m)), $y0, $y1)
    if ($null -eq $c) { return '' }
    $tries = @(Get-OcrTries $slant)
    if ($slant -le 0) { $tries = @(, @(4.0, 0, 0.0)) + $tries }
    foreach ($try in $tries) {
        $got = @(Read-OcrTry $engine $ev $c $png $maxDim $try)
        if ($got.Count -ne 1) { continue }
        $nt = ([string]$got[0].T).Trim()
        $nc = $nt -replace '^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', ''
        if ($nc.Length -lt 2 -or $nc -ceq $core -or $nc -match '\d') { continue }
        if (-not (Test-Word $nc)) { continue }
        # only look-alike letters may change ["Qtlloe" -> "Chloe"], not a letter for an unlike one ["Aye" -> "Rye"]
        if ([PgsReader]::ShapeDist($core, $nc) -gt 0.8) { continue }
        # punctuation the old read had and the new one lost stays
        if ($nt -notmatch '[^\p{L}\p{N}]$' -and $old -match '([^\p{L}\p{N}]+)$') { $nt += $Matches[1] }
        if ($nt -notmatch '^[^\p{L}\p{N}]' -and $old -match '^([^\p{L}\p{N}]+)') { $nt = $Matches[1] + $nt }
        return $nt
    }
    return ''
}

# rc11 [rc13: piece by piece]: one subtitle, read by rows. Where a row's ink has no word over it, the
# row is read again on its own [nothing read, or much left out], and then every piece still left out is
# read on its own and put in its place ["We're" before "looking", "hey." after "Hey,"].
# rc13 also: a slanted [italic] row is read again stood upright and the better read kept; small ink left
# out is read as punctuation [. , : ; ! ? ... quotes]; a narrow letter left out ["I"] is read with the word
# beside it; words the dictionary does not know are read again on their own; the last mark of a word and
# dots inside numbers ["2.2" read as "22"] are checked against the ink.
# Returns @{ Lines; Rows; InkCols; RowH; Uncovered [ink still not read, 0-1]; Reread; Italic; Marks;
#   Specks [small ink nothing explains]; Gaps [unread ink: Line, At (words before it), Cols]; Alt [the
#   other read of rows read twice]; HasAlt; WordFix }
function Read-Subtitle($engine, $ev, [string]$png, [double]$maxDim) {
    $sc = Get-OcrScale $ev 2.0 $maxDim
    [PgsReader]::SavePng($ev, $png, $sc)
    $raw = @(Read-WinOcrRaw $engine $png)
    Remove-Quiet $png
    $words = @(Convert-OcrWords $raw $sc 0 0)
    $bands = [PgsReader]::Bands($ev)
    $nb = [int]($bands.Length / 2)
    $res = @{ Lines = @($raw | ForEach-Object { [string]$_.Text }); Rows = $nb; InkCols = 0; RowH = 0.0; Uncovered = 0.0; Reread = 0; Italic = 0; Marks = 0; Specks = 0; Gaps = @(); Alt = @(); HasAlt = $false; WordFix = 0 }
    if ($nb -eq 0) { return $res }
    $ready = $false; try { $ready = [WordCheck]::Ready } catch { }
    $rows = @()
    for ($b = 0; $b -lt $nb; $b++) { $rows += , (New-Object System.Collections.ArrayList) }
    foreach ($w in $words) {
        $best = 0; $bd = 1e9
        for ($b = 0; $b -lt $nb; $b++) {
            $y0 = $bands[2 * $b]; $y1 = $bands[2 * $b + 1]
            $d = 0.0; if ($w.Cy -lt $y0) { $d = $y0 - $w.Cy } elseif ($w.Cy -gt $y1) { $d = $w.Cy - $y1 }
            if ($d -lt $bd) { $bd = $d; $best = $b }
        }
        [void]$rows[$best].Add($w)
    }
    $inkAll = 0; $uncAll = 0; $hSum = 0.0
    $png2 = $png -replace '\.png$', '_r.png'
    $rowAlt = New-Object 'object[]' $nb
    $gaps = New-Object System.Collections.ArrayList
    for ($b = 0; $b -lt $nb; $b++) {
        $y0 = $bands[2 * $b]; $y1 = $bands[2 * $b + 1]
        $rowH = [double]($y1 - $y0)
        $ink = [PgsReader]::InkCols($ev, $y0, $y1)
        $inkAll += $ink; $hSum += $rowH
        $gap = [int][math]::Max(3, $rowH * 0.5)
        $slant = 0.0; try { $slant = [double][PgsReader]::Slant($ev, $y0, $y1) } catch { }
        if ($slant -gt 0) { $res.Italic++ }
        $xr = @($rows[$b] | ForEach-Object { [double]$_.X0; [double]$_.X1 })
        $runs = [PgsReader]::UncoveredRuns($ev, $y0, $y1, [double[]]$xr, $gap)
        $unc = 0; for ($q = 2; $q -lt $runs.Length; $q += 3) { $unc += $runs[$q] }
        # 1. the whole row again: nothing read, a lot left out, or slanted letters [read stood upright];
        #    the better of the two reads stays, the other is kept for the AI check
        if ($rows[$b].Count -eq 0 -or ($ink -gt 0 -and $unc / $ink -gt 0.12) -or $slant -gt 0) {
            $alt = @(Read-OcrPiece $engine $ev ([PgsReader]::Crop($ev, $y0, $y1)) $png2 $maxDim $slant)
            if ($alt.Count -gt 0) {
                # different words: only the words and the letters left out decide [a tie keeps the first read]
                $wordsDiffer = $false
                if ($rows[$b].Count -gt 0) {
                    $txOld = ((Get-WordsText $rows[$b]) -replace '[^\p{L}\p{N}]', '').ToLowerInvariant()
                    $txNew = ((Get-WordsText $alt) -replace '[^\p{L}\p{N}]', '').ToLowerInvariant()
                    $wordsDiffer = ($txOld -ne $txNew)
                }
                $sOld = -1e9; if ($rows[$b].Count -gt 0) { $sOld = Get-ReadScore $rows[$b] $ev $y0 $y1 $gap $wordsDiffer }
                $sNew = Get-ReadScore $alt $ev $y0 $y1 $gap $wordsDiffer
                if ($sNew -gt $sOld) {
                    if ($rows[$b].Count -gt 0) { $rowAlt[$b] = @(Get-RowLines $rows[$b]) }
                    $rows[$b].Clear(); foreach ($w in $alt) { [void]$rows[$b].Add($w) }
                    $res.Reread++
                }
                else { $rowAlt[$b] = @(Get-RowLines $alt) }
                $xr = @($rows[$b] | ForEach-Object { [double]$_.X0; [double]$_.X1 })
                $runs = [PgsReader]::UncoveredRuns($ev, $y0, $y1, [double[]]$xr, $gap)
            }
        }
        # 1b. a row with ink that every way so far read as nothing ["No! No!", "Go!"]
        if ($rows[$b].Count -eq 0 -and $ink -gt 0) {
            $alt = @(Read-OcrHard $engine $ev ([PgsReader]::Crop($ev, $y0, $y1)) $png2 $maxDim $slant)
            if ($alt.Count -gt 0) {
                foreach ($w in $alt) { [void]$rows[$b].Add($w) }
                $res.Reread++
                $xr = @($rows[$b] | ForEach-Object { [double]$_.X0; [double]$_.X1 })
                $runs = [PgsReader]::UncoveredRuns($ev, $y0, $y1, [double[]]$xr, $gap)
            }
        }
        # 2. every piece still left out: punctuation, a narrow letter read with its neighbour, or a wider
        #    piece read on its own
        $added = @()
        # a slanted row: its small pieces are looked for in the row stood upright [there the top of a
        # leaning letter no longer hangs over the full stop after it], and put back in the row's own pixels
        $upright = $false
        $upInfo = $null
        $noteRuns = New-Object System.Collections.ArrayList
        if ($slant -gt 0) {
            try {
                $rowCrop = [PgsReader]::Crop($ev, $y0, $y1)
                if ($null -ne $rowCrop) {
                    $rowUp = [PgsReader]::Shear($rowCrop, $slant)
                    $offX = [double]($rowCrop.X - $ev.X); $offY = [double]($rowCrop.Y - $ev.Y)
                    $xrS = New-Object System.Collections.Generic.List[double]
                    foreach ($w in $rows[$b]) {
                        $wd = 0.0; if ($null -ne $w.Wd) { $wd = [double]$w.Wd }
                        $cyl = [double]$w.Cy - $offY
                        $xrS.Add([double]$w.X0 + $wd - $offX + $slant * $cyl); $xrS.Add([double]$w.X1 - $wd - $offX + $slant * $cyl)
                    }
                    $sy0 = [int]($y0 - $offY); $sy1 = [int]($y1 - $offY)
                    $runsS = [PgsReader]::UncoveredRuns($rowUp, $sy0, $sy1, $xrS.ToArray(), $gap)
                    $upright = $true
                    $upInfo = @($rowUp, $slant, $offX, $offY, $sy0, $sy1)
                    $mid = ($sy0 + $sy1) / 2.0
                    for ($q = 0; $q -lt $runsS.Length; $q += 3) {
                        $sx0 = $runsS[$q]; $sx1 = $runsS[$q + 1]
                        $ox0 = $sx0 - $slant * $mid + $offX; $ox1 = $sx1 - $slant * $mid + $offX
                        # a music note at the start or end of the line, not read at all
                        if (($sx1 - $sx0) -le $rowH * 1.1 -and (Test-RowEdge $rows[$b] $ox0 $ox1) -and [PgsReader]::IsNote($rowUp, $sy0, $sy1, $sx0, $sx1)) {
                            $added += , (New-NoteWord $ox0 $ox1 $y0 $y1 $rowH); $res.Marks++
                            [void]$noteRuns.Add(@(($ox0 - $rowH * 0.3), ($ox1 + $rowH * 0.3)))
                            continue
                        }
                        if (($sx1 - $sx0) -ge $rowH * 0.45) { continue }
                        $mk = [string][PgsReader]::MarkAt($rowUp, $sy0, $sy1, $sx0, $sx1)
                        if ($mk -ne '') {
                            $mw = New-MarkWord $mk $ox0 $ox1 $y0 $y1 $rows[$b] $rowH
                            if ($null -ne $mw) { $added += , $mw; $res.Marks++ } else { $res.Specks++ }
                            continue
                        }
                        $span = [PgsReader]::InkSpan($rowUp, $sy0, $sy1, $sx0, $sx1)
                        if (($sx1 - $sx0) -ge [math]::Max(2.0, $rowH * 0.08) -and $span[0] -ge 0 -and ($span[1] - $span[0] + 1) -ge $rowH * 0.45 -and $rows[$b].Count -gt 0) {
                            $got = @(Read-OcrBeside $engine $ev $png2 $maxDim $slant $y0 $y1 ([int][math]::Floor($ox0)) ([int][math]::Ceiling($ox1)) $rows[$b] $rowH)
                            if ($got.Count -gt 0) { $added += $got; $res.Reread++ } else { $res.Specks++ }
                        }
                        elseif ($span[0] -ge 0) { $res.Specks++ }
                    }
                }
            }
            catch { $upright = $false }
        }
        for ($q = 0; $q -lt $runs.Length; $q += 3) {
            $rx0 = $runs[$q]; $rx1 = $runs[$q + 1]
            $rw = $rx1 - $rx0
            # a note found in the row stood upright, or one here at the start or end of the line
            $isNote = $false
            foreach ($nr in $noteRuns) { if ($rx1 -gt [double]$nr[0] -and $rx0 -lt [double]$nr[1]) { $isNote = $true } }
            if ($isNote) { continue }
            if (-not $upright -and $rw -le $rowH * 1.1 -and (Test-RowEdge $rows[$b] $rx0 $rx1)) {
                $nk = $false; try { $nk = [bool][PgsReader]::IsNote($ev, $y0, $y1, $rx0, $rx1) } catch { }
                if ($nk) { $added += , (New-NoteWord $rx0 $rx1 $y0 $y1 $rowH); $res.Marks++; continue }
            }
            if ($rw -lt $rowH * 0.45) {
                if ($upright) { continue }
                $mk = ''
                try { $mk = [string][PgsReader]::MarkAt($ev, $y0, $y1, $rx0, $rx1) } catch { }
                if ($mk -ne '') {
                    $mw = New-MarkWord $mk $rx0 $rx1 $y0 $y1 $rows[$b] $rowH
                    if ($null -ne $mw) { $added += , $mw; $res.Marks++ } else { $res.Specks++ }
                    continue
                }
                $span = [PgsReader]::InkSpan($ev, $y0, $y1, $rx0, $rx1)
                if ($rw -ge [math]::Max(2.0, $rowH * 0.08) -and $span[0] -ge 0 -and ($span[1] - $span[0] + 1) -ge $rowH * 0.45 -and $rows[$b].Count -gt 0) {
                    $got = @(Read-OcrBeside $engine $ev $png2 $maxDim $slant $y0 $y1 $rx0 $rx1 $rows[$b] $rowH)
                    if ($got.Count -gt 0) { $added += $got; $res.Reread++ } else { $res.Specks++ }
                }
                elseif ($span[0] -ge 0) { $res.Specks++ }
                continue
            }
            # not into the words beside it
            $left = 0.0; $right = [double]$ev.W
            foreach ($w in $rows[$b]) {
                if ($w.X1 -le $rx0 + 1 -and $w.X1 -gt $left) { $left = $w.X1 }
                if ($w.X0 -ge $rx1 - 1 -and $w.X0 -lt $right) { $right = $w.X0 }
            }
            $m = $rowH * 0.2
            $cx0 = [int][math]::Max($left + 1, $rx0 - $m); $cx1 = [int][math]::Min($right - 1, $rx1 + $m)
            $piece = @(Read-OcrPiece $engine $ev ([PgsReader]::CropX($ev, $cx0, $cx1, $y0, $y1)) $png2 $maxDim $slant)
            $pt = Get-WordsText $piece
            # a piece cannot hold more letters than its width allows [about a quarter of the row height each]
            if ((Get-InkChars $pt) -gt 0 -and (Get-InkChars $pt) -le [math]::Ceiling(($cx1 - $cx0) / [math]::Max(1.0, $rowH * 0.25))) {
                $added += $piece
                $res.Reread++
            }
            elseif ($rows[$b].Count -gt 0) {
                $got = @(Read-OcrBeside $engine $ev $png2 $maxDim $slant $y0 $y1 $rx0 $rx1 $rows[$b] $rowH)
                if ($got.Count -gt 0) { $added += $got; $res.Reread++ }
            }
        }
        foreach ($w in $added) { [void]$rows[$b].Add($w) }
        # 2b. a note OCR read as a word at the start or end of the line ["S Like, hello", "9 Ooh", "90 90",
        #     "gambler... uz uz"]: the ink's shape decides; two notes side by side over one note become one
        $plain = @($rows[$b] | Where-Object { -not [bool]$_.Mark } | Sort-Object { [double]$_.X0 })
        foreach ($dir in @(0, 1)) {
            $idx = @(0..($plain.Count - 1)); if ($dir -eq 1) { [array]::Reverse($idx) }
            foreach ($wi in $idx) {
                if ($plain.Count -eq 0) { break }
                $w = $plain[$wi]
                if ([bool]$w.Mark -or -not (Test-NoteText ([string]$w.T))) { break }
                $wd = 0.0; if ($null -ne $w.Wd) { $wd = [double]$w.Wd }
                if (-not (Test-NoteInk $ev $upInfo $y0 $y1 ([double]$w.X0 + $wd) ([double]$w.X1 - $wd) ([double]$w.Cy))) { break }
                $w.T = $OcrNote; $w.Mark = $true; $w.Kind = 'lone'; $res.Marks++
            }
        }
        $notes = @($rows[$b] | Where-Object { [string]$_.T -eq $OcrNote } | Sort-Object { [double]$_.X0 })
        for ($q = 1; $q -lt $notes.Count; $q++) {
            if ([double]$notes[$q].X0 - [double]$notes[$q - 1].X1 -lt $rowH * 0.35) { [void]$rows[$b].Remove($notes[$q]); $notes[$q] = $notes[$q - 1] }
        }
        # 3. words the dictionary does not know, read again on their own [at most four a row]
        if ($ready) {
            $sorted = @($rows[$b] | Where-Object { -not [bool]$_.Mark } | Sort-Object { [double]$_.X0 })
            $tries3 = 0
            for ($wi = 0; $wi -lt $sorted.Count -and $tries3 -lt 4; $wi++) {
                $w = $sorted[$wi]
                $core = ([string]$w.T) -replace '^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', ''
                if ($core.Length -lt 2 -or $core -match '\d' -or (Test-Word $core)) { continue }
                $tries3++
                $lx = -1.0; if ($wi -gt 0) { $lx = [double]$sorted[$wi - 1].X1 }
                $rxw = [double]$ev.W + 1; if ($wi + 1 -lt $sorted.Count) { $rxw = [double]$sorted[$wi + 1].X0 }
                $nt = Read-OcrWordAgain $engine $ev $png2 $maxDim $slant $y0 $y1 $w $lx $rxw $rowH
                if ($nt -ne '') { $w.T = $nt; $res.WordFix++ }
            }
        }
        # 4. the last mark of a word [. or ,] and the dots inside numbers, against the ink
        $lastX = -1.0
        foreach ($w in $rows[$b]) { if (-not [bool]$w.Mark -and [double]$w.X1 -gt $lastX) { $lastX = [double]$w.X1 } }
        foreach ($w in $rows[$b]) {
            if ([bool]$w.Mark) { continue }
            $t = [string]$w.T
            try {
                # only the last word of the line ["Hey, guys" stays]
                if ($t -match '\p{L}[\.,]$' -and $t -notmatch '\.\.$' -and [double]$w.X1 -ge $lastX) {
                    $lm = [string][PgsReader]::LastMark($ev, $y0, $y1, [int][math]::Floor($w.X0) - 1, [int][math]::Ceiling($w.X1) + 2)
                    if ($lm -ne '' -and $lm -ne $t.Substring($t.Length - 1)) { $w.T = $t.Substring(0, $t.Length - 1) + $lm; $res.Marks++ }
                }
                elseif ($t -match '\p{L}[!\?]$') {
                    # rc13: an exclamation or question mark where the ink shows only a full stop ["Hey!" for
                    # "Hey.": a real ! or ? has its stroke over the dot, and then nothing changes]
                    $lm = [string][PgsReader]::EndMark($ev, $y0, $y1, [int][math]::Floor($w.X0) - 1, [int][math]::Ceiling($w.X1) + 2)
                    if ($lm -eq '.') { $w.T = $t.Substring(0, $t.Length - 1) + '.'; $res.Marks++ }
                }
                elseif ($t -match '^(\p{L}{1,4})[lnI1i\|]$' -and $OcrInterj -contains $Matches[1].ToLowerInvariant() -and [double]$w.X1 -ge $lastX) {
                    # rc13: a short call with its last mark read as a letter ["Awn", "Hal"]: a full stop in the ink
                    # makes it "Aw."; anything else is left to the word fixes ["Hal" -> "Ha!"]
                    $stem = $Matches[1]
                    $lm = [string][PgsReader]::LastMark($ev, $y0, $y1, [int][math]::Floor($w.X0) - 1, [int][math]::Ceiling($w.X1) + 2)
                    if ($lm -eq '.') { $w.T = $stem + '.'; $res.Marks++ }
                }
                elseif ($t -match '^(\d{2,4})([,\.\?!]?)$') {
                    # the number may have the sentence's mark after it ["22," for "2.2,"]
                    $dg = $Matches[1]; $tail = $Matches[2]
                    $nd = [PgsReader]::NumberDots($ev, $y0, $y1, [int][math]::Floor($w.X0) - 1, [int][math]::Ceiling($w.X1) + 1)
                    if ($nd.Length -eq 2 -and [int]$nd[0] -eq $dg.Length) {
                        $pos = [int][math]::Floor([int]$nd[1] / 2)
                        $chr = '.'; if (([int]$nd[1] % 2) -eq 1) { $chr = ',' }
                        if ($pos -gt 0 -and $pos -lt $dg.Length) { $w.T = $dg.Insert($pos, $chr) + $tail; $res.Marks++ }
                    }
                }
            }
            catch { }
        }
        $xr = @($rows[$b] | ForEach-Object { [double]$_.X0; [double]$_.X1 })
        $runs = [PgsReader]::UncoveredRuns($ev, $y0, $y1, [double[]]$xr, $gap)
        $unc = 0
        for ($q = 0; $q -lt $runs.Length; $q += 3) {
            $unc += $runs[$q + 2]
            if (($runs[$q + 1] - $runs[$q]) -ge [math]::Max(2.0, $rowH * 0.08)) {
                $at = @($rows[$b] | Where-Object { -not [bool]$_.Mark -and [double]$_.X1 -le $runs[$q] + 1 }).Count
                [void]$gaps.Add(@{ Row = $b; At = $at; Cols = [int]$runs[$q + 2] })
            }
        }
        $uncAll += $unc
    }
    # the lines, and which line each row starts [for the unread ink], and the other read
    $lines = @(); $altLines = @()
    $first = New-Object 'int[]' $nb
    for ($b = 0; $b -lt $nb; $b++) {
        $rl = @(Get-RowLines $rows[$b] | Where-Object { $_.Trim() -ne '' })
        $first[$b] = $lines.Count
        $lines += $rl
        if ($null -ne $rowAlt[$b] -and @($rowAlt[$b]).Count -gt 0) { $altLines += @($rowAlt[$b]); $res.HasAlt = $true } else { $altLines += $rl }
    }
    $res.Lines = $lines
    $res.Alt = $altLines
    $res.Gaps = @($gaps | ForEach-Object { @{ Line = $first[[int]$_.Row]; At = [int]$_.At; Cols = [int]$_.Cols } })
    $res.InkCols = $inkAll
    $res.RowH = $hSum / $nb
    if ($inkAll -gt 0) { $res.Uncovered = $uncAll / $inkAll }
    return $res
}

# ---- rc11: AI OCR [optional download]: GLM-OCR [MIT, about 0.9B] run by llama.cpp [Vulkan: AMD, NVIDIA
#      and Intel GPUs], reading every subtitle a second time. Its read is used only when the check below
#      agrees, so it can fix letters but cannot make up words. ----
# rc13: how much the AI can do on this PC, from the graphics card's own memory [and the RAM without one].
#   19 GB or more: 8 reads at once; 15 GB: 6; 12 GB: 4, every line; 6-12 GB: 2 at once, every line; 3-6 GB: 1, only the
#   lines our read is unsure of; no real graphics card but 16 GB RAM: 1 on the CPU, unsure lines only;
#   less: no AI [Windows OCR and the fixes only].
function Get-AiTier {
    $vram = 0.0
    try {
        foreach ($k in @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue)) {
            try {
                $v = (Get-ItemProperty -LiteralPath $k.PSPath -Name 'HardwareInformation.qwMemorySize' -ErrorAction Stop).'HardwareInformation.qwMemorySize'
                if ($v -is [byte[]]) { $v = [BitConverter]::ToUInt64($v, 0) }
                if ([double]$v -gt $vram) { $vram = [double]$v }
            }
            catch { }
        }
    }
    catch { }
    if ($vram -le 0) {
        try { foreach ($g in @(Get-CimInstance Win32_VideoController -ErrorAction Stop)) { if ([double]$g.AdapterRAM -gt $vram) { $vram = [double]$g.AdapterRAM } } } catch { }
    }
    $ram = 0.0
    try { $ram = [double](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory } catch { }
    $gb = [math]::Round($vram / 1GB, 1); $rgb = [math]::Round($ram / 1GB)
    if ($gb -ge 19) { return @{ Slots = 8; Ctx = 32768; Ngl = 99; All = $true; Note = ('{0} GB graphics memory: 8 at once, every line' -f $gb) } }
    if ($gb -ge 15) { return @{ Slots = 6; Ctx = 24576; Ngl = 99; All = $true; Note = ('{0} GB graphics memory: 6 at once, every line' -f $gb) } }
    if ($gb -ge 11.5) { return @{ Slots = 4; Ctx = 16384; Ngl = 99; All = $true; Note = ('{0} GB graphics memory: 4 at once, every line' -f $gb) } }
    if ($gb -ge 5.5) { return @{ Slots = 2; Ctx = 8192; Ngl = 99; All = $true; Note = ('{0} GB graphics memory: 2 at once, every line' -f $gb) } }
    if ($gb -ge 2.8) { return @{ Slots = 1; Ctx = 4096; Ngl = 99; All = $false; Note = ('{0} GB graphics memory: 1 at a time, only lines our read is unsure of' -f $gb) } }
    if ($rgb -ge 15) { return @{ Slots = 1; Ctx = 4096; Ngl = 0; All = $false; Note = ('no graphics card memory to use, {0} GB RAM: on the CPU, only lines our read is unsure of' -f $rgb) } }
    return @{ Slots = 0; Note = ('not used on this PC [{0} GB graphics memory, {1} GB RAM]: Windows OCR and the fixes only' -f $gb, $rgb) }
}

# Starts llama-server on a free local port and waits until the model is loaded. @{ Proc; Port } or a reason
function Start-AiOcr([string]$logDir, $tier) {
    $p = Get-AiOcrPaths
    if (-not (Test-AiOcrReady)) { return 'not installed [Setup > AI OCR]' }
    $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $port = ([System.Net.IPEndPoint]$l.LocalEndpoint).Port; $l.Stop()
    $log = Join-Path $logDir 'ai_server.log'
    # flash attention stays off: GLM-OCR does not run with it on in llama.cpp yet
    $argv = @('-m', $p.Model, '--mmproj', $p.Proj, '--host', '127.0.0.1', '--port', [string]$port, '-c', [string]$tier.Ctx, '-ngl', [string]$tier.Ngl, '-fa', 'off', '-np', [string]$tier.Slots, '--log-file', $log)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $p.Server
    $psi.Arguments = (($argv | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $psi.WorkingDirectory = (Split-Path $p.Server)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $wc = New-Object System.Net.WebClient
    $wc.Proxy = $null
    for ($i = 0; $i -lt 360; $i++) {
        if ($proc.HasExited) {
            $why = ''
            try { $why = ((Get-Content -LiteralPath $log -Tail 3 -ErrorAction SilentlyContinue) -join ' ').Trim() } catch { }
            if ($why.Length -gt 200) { $why = $why.Substring($why.Length - 200) }
            return ('the AI server stopped [' + $why + ']')
        }
        try {
            [void]$wc.DownloadString('http://127.0.0.1:' + $port + '/health')
            # rc13: one client for all reads, several in flight at once [one per server slot]
            Add-Type -AssemblyName System.Net.Http
            $h = New-Object System.Net.Http.HttpClientHandler
            $h.UseProxy = $false
            $client = New-Object System.Net.Http.HttpClient($h)
            $client.Timeout = [TimeSpan]::FromSeconds(180)
            return @{ Proc = $proc; Port = $port; Client = $client; Slots = [int]$tier.Slots; All = [bool]$tier.All }
        }
        catch { }
        Start-Sleep -Milliseconds 500
    }
    Stop-AiOcr @{ Proc = $proc }
    return 'the AI model did not load in 3 minutes'
}

function Stop-AiOcr($ai) {
    if ($null -eq $ai -or $ai -isnot [hashtable] -or $null -eq $ai.Proc) { return }
    try { if (-not $ai.Proc.HasExited) { & taskkill.exe /T /F /PID $ai.Proc.Id 2>&1 | Out-Null } } catch { }
}

# rc13: a read sent to the AI without waiting for it [the Windows OCR goes on meanwhile]
function Send-AiOcr($ai, [string]$png) {
    $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($png))
    $body = '{"messages":[{"role":"user","content":[{"type":"image_url","image_url":{"url":"data:image/png;base64,' + $b64 + '"}},{"type":"text","text":"Text Recognition:"}]}],"temperature":0,"max_tokens":200,"stream":false}'
    $content = New-Object System.Net.Http.StringContent($body, [System.Text.Encoding]::UTF8, 'application/json')
    return $ai.Client.PostAsync(('http://127.0.0.1:' + $ai.Port + '/v1/chat/completions'), $content)
}

function Get-AiReply($task) {
    $resp = $task.Result
    $json = $resp.Content.ReadAsStringAsync().Result
    $r = $json | ConvertFrom-Json
    $t = [string]$r.choices[0].message.content
    $t = [regex]::Replace($t, '<\|[^|]*\|>', '')
    $t = [regex]::Replace($t, '(?m)^\s*```\w*\s*$', '')
    $t = $t.Replace('**', '')
    return @($t -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
}

function Read-AiOcr($ai, [string]$png) {
    $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($png))
    $body = '{"messages":[{"role":"user","content":[{"type":"image_url","image_url":{"url":"data:image/png;base64,' + $b64 + '"}},{"type":"text","text":"Text Recognition:"}]}],"temperature":0,"max_tokens":200,"stream":false}'
    $wc = New-Object System.Net.WebClient
    $wc.Proxy = $null
    $wc.Encoding = New-Object System.Text.UTF8Encoding($false)
    $wc.Headers.Add('Content-Type', 'application/json')
    $r = $wc.UploadString(('http://127.0.0.1:' + $ai.Port + '/v1/chat/completions'), $body) | ConvertFrom-Json
    $t = [string]$r.choices[0].message.content
    $t = [regex]::Replace($t, '<\|[^|]*\|>', '')
    $t = [regex]::Replace($t, '(?m)^\s*```\w*\s*$', '')
    $t = $t.Replace('**', '')
    return @($t -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
}

function Get-OcrWords([string]$s) {
    return @([regex]::Matches($s.ToLowerInvariant(), "[\p{L}\p{N}][\p{L}\p{N}'\u2019]*") | ForEach-Object { $_.Value })
}

function Get-NonAscii([string]$s) { return ([regex]::Matches($s, '[^\x00-\x7F]')).Count }

# rc12: the AI often gives a two-line subtitle as one line. Its words are split where ours break [the same
# word counts, or the split that matches each of our lines best], so the lines can be compared.
function Align-AiLines([string[]]$ai, [string[]]$ours) {
    $ai = @($ai | Where-Object { $_.Trim() -ne '' }); $ours = @($ours | Where-Object { $_.Trim() -ne '' })
    if ($ai.Count -eq $ours.Count -or $ai.Count -eq 0) { return $ai }
    if ($ours.Count -le 1) { return @(($ai -join ' ')) }
    $aw = @(($ai -join ' ') -split '\s+' | Where-Object { $_ -ne '' })
    $cnt = @($ours | ForEach-Object { @($_ -split '\s+' | Where-Object { $_ -ne '' }).Count })
    $tot = 0; foreach ($c in $cnt) { $tot += $c }
    $out = @()
    $pos = 0
    if ($tot -eq $aw.Count) {
        foreach ($c in $cnt) { $out += (($aw[$pos..($pos + $c - 1)]) -join ' '); $pos += $c }
        return $out
    }
    for ($li = 0; $li -lt $ours.Count; $li++) {
        if ($pos -ge $aw.Count) { break }
        if ($li -eq $ours.Count - 1) { $out += (($aw[$pos..($aw.Count - 1)]) -join ' '); break }
        $left = $ours.Count - 1 - $li
        $best = $pos + 1; $bd = 1e9
        for ($k = $pos + 1; $k -le $aw.Count - $left; $k++) {
            $d = [PgsReader]::Lev((($aw[$pos..($k - 1)]) -join ' ').ToLowerInvariant(), $ours[$li].ToLowerInvariant())
            if ($d -lt $bd) { $bd = $d; $best = $k }
        }
        $out += (($aw[$pos..($best - 1)]) -join ' ')
        $pos = $best
    }
    return @($out | Where-Object { $_ -ne '' })
}

# ---- rc13: word by word between our read and the AI's ----
function Get-OcrTokens([string]$s) {
    return @([regex]::Matches($s, "[\p{L}\p{N}][\p{L}\p{N}'\u2019]*") | ForEach-Object { $_.Value })
}

# The places where the two word lists differ, as @(i0, i1, j0, j1) [ours i0..i1-1 became theirs j0..j1-1]
function Get-TokenDiff([string[]]$x, [string[]]$y) {
    $n = $x.Count; $m = $y.Count
    $w = $m + 1
    # longest common run, kept in one flat list [row i, column j at i * w + j]
    $L = New-Object 'int[]' (($n + 1) * $w)
    for ($i = $n - 1; $i -ge 0; $i--) {
        for ($j = $m - 1; $j -ge 0; $j--) {
            $here = $i * $w + $j
            if ($x[$i] -eq $y[$j]) { $L[$here] = $L[$here + $w + 1] + 1 }
            else {
                $down = $L[$here + $w]
                $right = $L[$here + 1]
                if ($down -ge $right) { $L[$here] = $down } else { $L[$here] = $right }
            }
        }
    }
    $spans = @(); $i = 0; $j = 0; $si = -1; $sj = -1
    while ($i -lt $n -or $j -lt $m) {
        if ($i -lt $n -and $j -lt $m -and $x[$i] -eq $y[$j]) {
            if ($si -ge 0) { $spans += , @($si, $i, $sj, $j); $si = -1 }
            $i++; $j++
            continue
        }
        if ($si -lt 0) { $si = $i; $sj = $j }
        $takeOurs = ($j -ge $m)
        if (-not $takeOurs -and $i -lt $n) {
            $down = $L[($i + 1) * $w + $j]
            $right = $L[$i * $w + $j + 1]
            $takeOurs = ($down -ge $right)
        }
        if ($takeOurs) { $i++ } else { $j++ }
    }
    if ($si -ge 0) { $spans += , @($si, $n, $sj, $m) }
    return , $spans
}

# A word our read cannot vouch for: not in the dictionary, not a name of this film, no digits
$OcrShortWords = @('a', 'i', 'o', 'an', 'am', 'as', 'at', 'be', 'by', 'do', 'go', 'he', 'hi', 'if', 'in', 'is', 'it', 'me', 'my', 'no', 'of', 'oh', 'ok', 'on', 'or', 'so', 'to', 'up', 'us', 'we', 'ya', 'ye', 'yo', 'ah', 'eh', 'uh', 'um', 'hm', 'ha', 'mr', 'ms', 'dr', 'tv', 'id', 'pm', 'am')

function Test-OcrJunk([string]$w) {
    if ($w -match '\d') { return $false }
    if ($w.Length -eq 1) { return (@('a', 'I', 'O', 'A') -cnotcontains $w) }
    # "nr", "ns": the dictionary knows them as abbreviations, a subtitle line almost never does
    if ($w.Length -eq 2 -and $OcrShortWords -notcontains $w.ToLowerInvariant()) { return $true }
    if ($null -ne $script:OcrNames -and $script:OcrNames.ContainsKey($w.ToLowerInvariant())) { return $false }
    return (-not (Test-Word $w))
}

function Test-OcrGood([string]$w) {
    if ($w -match '\d') { return $false }
    if ($null -ne $script:OcrNames -and $script:OcrNames.ContainsKey($w.ToLowerInvariant())) { return $true }
    if (Test-Word $w) { return $true }
    # a capitalised word the dictionary does not know can still be a name ["Chloe"]
    return ($w -cmatch '^\p{Lu}\p{Ll}+$')
}

# Ours becomes theirs by one of the usual OCR slips ["carne" -> "came": rn read for m]
function Test-OcrSwapPair([string]$ow, [string]$aw) {
    $o = $ow.ToLowerInvariant(); $a = $aw.ToLowerInvariant()
    foreach ($sw in $OcrSwaps1) {
        $f = $sw[0].ToLowerInvariant(); $r = $sw[1].ToLowerInvariant()
        $pos = $o.IndexOf($f, [System.StringComparison]::Ordinal)
        while ($pos -ge 0) {
            if (($o.Substring(0, $pos) + $r + $o.Substring($pos + $f.Length)) -eq $a) { return $true }
            $pos = $o.IndexOf($f, $pos + 1, [System.StringComparison]::Ordinal)
        }
    }
    return $false
}

# rc13: digits read for the letters they look like ["100k" -> "look": 1 for l, 0 for o]
function Test-OcrDigitPair([string]$ow, [string]$aw) {
    if ($ow.Length -ne $aw.Length -or $ow -notmatch '\d' -or $aw -match '\d') { return $false }
    $look = @{ '0' = 'oO'; '1' = 'lIi'; '5' = 'sS'; '8' = 'B'; '6' = 'b'; '9' = 'g'; '2' = 'zZ' }
    for ($i = 0; $i -lt $ow.Length; $i++) {
        $c = [string]$ow[$i]; $d = [string]$aw[$i]
        if ($c -ceq $d) { continue }
        if ($c -match '\d' -and $look.ContainsKey($c) -and $look[$c].Contains($d)) { continue }
        if ($c.ToLowerInvariant() -eq $d.ToLowerInvariant()) { continue }
        return $false
    }
    return $true
}

# rc13: ink our read left out, at the place the AI adds words, that can hold them [the AI may add a word
# only where the picture shows something nobody read: "least?" -> "At least?"]
function Test-AiGapFit($sr, [string]$o, [int]$tokIndex, [string[]]$theirs) {
    if ($null -eq $sr -or $null -eq $sr.Gaps -or @($sr.Gaps).Count -eq 0) { return $false }
    # our words line by line: which line the word at tokIndex is on, and how many words come before it there
    $lines = @($o -split "`n")
    $pos = 0; $line = -1; $at = 0; $lastLine = 0; $lastCount = 0
    for ($L = 0; $L -lt $lines.Count; $L++) {
        $cnt = @(Get-OcrTokens $lines[$L]).Count
        if ($line -lt 0 -and $tokIndex -lt $pos + $cnt) { $line = $L; $at = $tokIndex - $pos }
        $pos += $cnt; $lastLine = $L; $lastCount = $cnt
    }
    $places = @()
    if ($line -lt 0) { $places += , @($lastLine, $lastCount) }
    else {
        $places += , @($line, $at)
        if ($at -eq 0 -and $line -gt 0) { $places += , @(($line - 1), @(Get-OcrTokens $lines[$line - 1]).Count) }
    }
    $letters = ($theirs -join '').Length
    $per = 0.0; if ($null -ne $sr.PerChar) { $per = [double]$sr.PerChar }
    if ($per -le 0) { $per = [math]::Max(1.0, [double]$sr.RowH * 0.42) }
    foreach ($g in @($sr.Gaps)) {
        foreach ($pl in $places) {
            if ([int]$g.Line -ne [int]$pl[0] -or [math]::Abs([int]$g.At - [int]$pl[1]) -gt 1) { continue }
            $est = [double]$g.Cols / $per
            if ($letters -le $est * 1.7 + 1.5 -and $letters -ge $est * 0.4 - 0.5) { return $true }
        }
    }
    return $false
}

# rc13: the AI may change our read where our read had no say: every word it changes was junk to us [or
# it is one of the usual OCR slips of our word, digits for letters included, or our other read agrees with
# the AI], every word it adds sits on ink nobody read, and every word it puts there is a real word or a name
function Test-AiJunkFix([string]$o, [string]$a, $sr) {
    $ot = @(Get-OcrTokens $o); $at = @(Get-OcrTokens $a)
    if ($ot.Count -eq 0 -or $at.Count -eq 0) { return $false }
    $spans = Get-TokenDiff ([string[]]@($ot | ForEach-Object { $_.ToLowerInvariant() })) ([string[]]@($at | ForEach-Object { $_.ToLowerInvariant() }))
    if ($spans.Count -eq 0) { return $false }
    $altSet = @{}
    if ($null -ne $sr -and [string]$sr.AltText -ne '') { foreach ($w in (Get-OcrTokens ([string]$sr.AltText))) { $altSet[$w.ToLowerInvariant()] = 1 } }
    foreach ($sp in $spans) {
        $ours = @(); if ($sp[1] -gt $sp[0]) { $ours = @($ot[$sp[0]..($sp[1] - 1)]) }
        $theirs = @(); if ($sp[3] -gt $sp[2]) { $theirs = @($at[$sp[2]..($sp[3] - 1)]) }
        if ($theirs.Count -eq 0) { return $false }
        foreach ($w in $theirs) { if (-not (Test-OcrGood $w)) { return $false } }
        # words only added: only onto ink nobody read
        if ($ours.Count -eq 0) {
            if (-not (Test-AiGapFit $sr $o ([int]$sp[0]) ([string[]]$theirs))) { return $false }
            continue
        }
        $pair = ($ours.Count -eq 1 -and $theirs.Count -eq 1 -and ((Test-OcrSwapPair $ours[0] $theirs[0]) -or (Test-OcrDigitPair $ours[0] $theirs[0])))
        # our other read [stood upright, or the row read again] says what the AI says
        $alt = ($altSet.Count -gt 0)
        if ($alt) { foreach ($w in $theirs) { if (-not $altSet.ContainsKey($w.ToLowerInvariant())) { $alt = $false } } }
        if ($alt) { $alt = (@($ours | Where-Object { -not $altSet.ContainsKey($_.ToLowerInvariant()) }).Count -gt 0) }
        if (-not $pair -and -not $alt) { foreach ($w in $ours) { if (-not (Test-OcrJunk $w)) { return $false } } }
        # a junk piece cannot grow into a much longer text
        $oc = ($ours -join '').Length; $tc = ($theirs -join '').Length
        if ($tc -gt [math]::Max(4, $oc * 2 + 2)) { return $false }
    }
    return $true
}

# rc11: the check between our read [Windows OCR, fixed] and the AI's. @(useAi, reason)
#   - the same number of lines, no letter with an accent lost [s-comma, a-breve...]
#   - mostly the same letters [at least 70%]
#   - a word that is not in our read must be a near copy of one of ours [a fixed letter], unless the ink
#     shows we left something out; then the AI's read must still fit the ink's length
#   rc13: music notes do not count here [the AI leaves them out; ours go back in afterwards]
function Test-AiText([string]$ours, [string]$ai, $sr) {
    $norm = { param($x) ((((($x -replace "[\u2019\u2018]", "'") -replace '[\u201C\u201D]', '"') -replace '\u266A', '') -replace '[ \t]+', ' ') -replace '(?m)^ | $', '').Trim() }
    $o = & $norm $ours; $a = & $norm $ai
    if ($a -eq '') { return @($false, 'no text') }
    if ($o -ceq $a) { return @($false, 'same') }
    # rc12: only punctuation or capitals differ: ours stays [the dictionary's "Hey!" over the AI's "Hey."]
    $lettersO = ($o -replace '[^\p{L}\p{N}]', '').ToLowerInvariant(); $lettersA = ($a -replace '[^\p{L}\p{N}]', '').ToLowerInvariant()
    if ($lettersO -ceq $lettersA) {
        # ours lost the full stop at the end, the AI kept it ["Sam" -> "Sam."]
        if ($o -notmatch '[\.!\?\u2026"\u201D,;:\-]$' -and $a -match '[\.!\?]$' -and ($a -replace '[\.!\?]+$', '') -ceq $o) { return @($true, 'end mark') }
        # rc13: ours has small ink it could not read as anything: the AI's punctuation [same words, same
        # capitals] is taken ["kid Don't get caught," -> "kid: Don't get caught."]
        if ([int]$sr.Specks -gt 0 -and ($o -replace '[^\p{L}\p{N}\s]', '') -ceq ($a -replace '[^\p{L}\p{N}\s]', '')) { return @($true, 'punctuation where ours saw unread ink') }
        return @($false, 'same')
    }
    $ol = @($o -split "`n").Count; $al = @($a -split "`n").Count
    $oc = Get-InkChars $o; $ac = Get-InkChars $a
    if ($o -eq '') {
        # nothing of ours: the AI's read must fit the ink [the track's letter width, or about 0.42 of the
        # row height per letter]
        if ($al -gt [math]::Max(1, $sr.Rows)) { return @($false, 'more lines than the picture') }
        $exp = $sr.InkCols / [math]::Max(1.0, $sr.RowH * 0.42)
        if ($null -ne $sr.Expected -and [double]$sr.Expected -gt 0) { $exp = [double]$sr.Expected }
        if ($exp -le 0 -or $ac -lt $exp * 0.5 -or $ac -gt $exp * 1.8) { return @($false, 'does not fit the picture') }
        return @($true, 'read where ours was empty')
    }
    if ($al -ne $ol -and $al -ne $sr.Rows) { return @($false, 'other lines') }
    if ((Get-NonAscii $a) -lt (Get-NonAscii $o)) { return @($false, 'accents lost') }
    # rc13: our other read of the same rows says exactly what the AI says: two readers of three agree
    if ([string]$sr.AltText -ne '' -and (& $norm ([string]$sr.AltText)) -ceq $a) { return @($true, 'two reads agree') }
    if ([WordCheck]::Ready -and (Test-AiJunkFix $o $a $sr)) { return @($true, 'fixed a word ours could not read') }
    $x = ($o -replace '\s', '').ToLowerInvariant(); $y = ($a -replace '\s', '').ToLowerInvariant()
    # rc12: we left text out when words do not cover ink, or when the ink is wider than our letters
    # [measured on this track's cleanly read subtitles]
    $expInk = 0.0; if ($null -ne $sr.Expected) { $expInk = [double]$sr.Expected }
    $missing = ($sr.Uncovered -gt 0.08 -or ($expInk -gt 0 -and ($expInk - $oc) -ge [math]::Max(3.0, 0.08 * $expInk)))
    if (-not $missing) {
        $sim = 1.0 - [PgsReader]::Lev($x, $y) / [math]::Max(1, [math]::Max($x.Length, $y.Length))
        if ($sim -lt 0.7) { return @($false, 'too different') }
        if ($ac -gt $oc * 1.15 + 2 -or $ac -lt $oc * 0.85 - 2) { return @($false, 'other length') }
        $ow = @(Get-OcrWords $o)
        foreach ($w in (Get-OcrWords $a)) {
            if ($ow -contains $w) { continue }
            $bestD = 99
            foreach ($v in $ow) { $d = [PgsReader]::Lev($w, $v); if ($d -lt $bestD) { $bestD = $d } }
            if ($bestD -gt [math]::Max(1, [math]::Floor($w.Length / 3))) { return @($false, ('added "' + $w + '"')) }
        }
        return @($true, 'fixed')
    }
    # we left ink unread: the AI may add words, as long as they fit that ink
    $exp = [math]::Max($oc / [math]::Max(0.3, 1.0 - $sr.Uncovered), $expInk)
    if ($ac -gt $exp * 1.2 + 2) { return @($false, 'longer than the picture') }
    if ($ac -lt $oc * 0.85 - 2) { return @($false, 'shorter than ours') }
    if ($y.Length -gt 0 -and [PgsReader]::Lev($x, $y) -gt ($y.Length - $x.Length) + [math]::Max(2, $x.Length * 0.3)) { return @($false, 'too different') }
    return @($true, 'filled in')
}

# rc13: what our read is sure of and the AI leaves out goes back into the AI's lines: a music note at the
# start or end of a line, the dialogue dash, and "--" or "..." where the AI ends the same last word with a
# full stop instead
function Copy-LineMarks([string]$ours, [string]$ai) {
    $ol = @($ours -split "`n"); $al = @($ai -split "`n")
    if ($ol.Count -ne $al.Count) { return $ai }
    for ($i = 0; $i -lt $al.Count; $i++) {
        $o = $ol[$i].Trim(); $a = $al[$i].Trim()
        $op = [regex]::Match($o, '^(?:-\s*|\u266A\s*)+').Value; $ap = [regex]::Match($a, '^(?:-\s*|\u266A\s*)+').Value
        if (($op.Contains('-') -and -not $ap.Contains('-')) -or ($op.Contains([string][char]0x266A) -and -not $ap.Contains([string][char]0x266A))) { $a = $op + $a.Substring($ap.Length) }
        $os = [regex]::Match($o, '(?:\s*\u266A)+$').Value; $as = [regex]::Match($a, '(?:\s*\u266A)+$').Value
        if ($os -ne '' -and $as -eq '') { $a = $a + $os }
        $oc = $o.Substring(0, $o.Length - $os.Length).TrimEnd(); $ac = $a.Substring(0, $a.Length - ([regex]::Match($a, '(?:\s*\u266A)+$').Value).Length).TrimEnd()
        $om = [regex]::Match($oc, '(\p{L}+)(--|\.\.\.|\u2026)$'); $am = [regex]::Match($ac, '(\p{L}+)\.$')
        if ($om.Success -and $am.Success -and $om.Groups[1].Value -eq $am.Groups[1].Value) {
            $a = $ac.Substring(0, $ac.Length - 1) + $om.Groups[2].Value + $a.Substring($ac.Length)
        }
        $al[$i] = $a
    }
    return ($al -join "`n")
}

function Format-SrtTime([long]$ticks90k) {
    $ms = [long][math]::Round($ticks90k / 90.0)
    $h = [math]::Floor($ms / 3600000); $ms -= $h * 3600000
    $m = [math]::Floor($ms / 60000); $ms -= $m * 60000
    $s = [math]::Floor($ms / 1000); $ms -= $s * 1000
    return ('{0:00}:{1:00}:{2:00},{3:000}' -f $h, $m, $s, $ms)
}

# ---------------------------------------------------------------------------------------------
# ocr  (helper mode)
# ---------------------------------------------------------------------------------------------
function Invoke-Ocr {
    if ($OcrDir -eq '') { throw '-OcrDir is required.' }
    New-Item -ItemType Directory -Force -Path $OcrDir | Out-Null
    $done = Join-Path $OcrDir 'done.txt'
    Remove-Quiet $done
    $tracks = @()
    foreach ($tk in ($OcrTracks -split ',')) {
        $f = $tk.Trim().Split(':')
        if ($f.Count -ge 1 -and $f[0] -match '^\d+$') { $l = 'und'; if ($f.Count -ge 2 -and $f[1].Trim() -ne '') { $l = $f[1].Trim() }; $tracks += , @([int]$f[0], $l) }
    }
    if ($tracks.Count -eq 0) { throw 'No subtitle track to read.' }
    $test = ($OcrTest -eq 1)
    $ai = $null
    try {
        Add-PgsType
        # 1. the image subtitles out of the film, all tracks in one pass [the test: the first 20 minutes]
        $ff = Get-Tool 'ffmpeg'
        $fa = @('-nostdin', '-y', '-v', 'error')
        if ($test) { $fa += @('-t', '1200') }
        $fa += @('-i', $Source)
        foreach ($t in $tracks) { $fa += @('-map', ('0:s:' + $t[0]), '-c', 'copy', '-f', 'sup', (Join-Path $OcrDir ('sub_' + $t[0] + '.sup'))) }
        Say ('  Copying {0} image subtitle track(s) out of the film...' -f $tracks.Count)
        $er = Invoke-Native $ff $fa
        # 2. the AI reader, once for all tracks
        $aiNote = 'off'
        if ($OcrAi -eq 1) {
            $tier = Get-AiTier
            if ([int]$tier.Slots -le 0) { $aiNote = [string]$tier.Note }
            else {
                $r = Start-AiOcr $OcrDir $tier
                if ($r -is [hashtable]) { $ai = $r; $aiNote = 'on, ' + [string]$tier.Note } else { $aiNote = 'not used: ' + [string]$r }
            }
            Say ('  AI OCR [GLM-OCR]: ' + $aiNote)
        }
        foreach ($t in $tracks) {
            $k = $t[0]
            $sup = Join-Path $OcrDir ('sub_' + $k + '.sup')
            $sumFile = Join-Path $OcrDir ('sub_' + $k + '.txt')
            $srt = Join-Path $OcrDir ('sub_' + $k + '.srt')
            $progFile = Join-Path $OcrDir ('prog_' + $k + '.txt')
            $script:OcrFreq = $null; $script:OcrNames = $null
            Remove-Quiet $srt
            if (-not (Test-Path -LiteralPath $sup) -or (Get-Item -LiteralPath $sup).Length -lt 64) {
                $why = (([string]$er.Err) -replace '\s+', ' ').Trim()
                if ($why.Length -gt 200) { $why = $why.Substring(0, 200) }
                [System.IO.File]::WriteAllText($sumFile, ('FAIL|the track could not be copied out [' + $why + ']'), $Utf8)
                continue
            }
            $eng = $null
            try { $eng = Get-WinOcrEngine $t[1] } catch { $eng = $null; [System.IO.File]::WriteAllText($sumFile, ('FAIL|Windows OCR does not run here [' + (Clean-Text $_.Exception.Message) + ']'), $Utf8); continue }
            if ($null -eq $eng) {
                [System.IO.File]::WriteAllText($sumFile, ('FAIL|Windows has no OCR for the language "' + $t[1] + '": add it in Windows Settings > Time & language > Language [with its OCR feature]'), $Utf8)
                continue
            }
            $pre = ([string]$eng[1]).Split('-')[0].ToLowerInvariant()
            $dict = Open-WordCheck ([string]$eng[1]) $pre
            $dictNote = 'no dictionary'; if ($dict -ne '') { $dictNote = 'dictionary ' + $dict }
            $max = 0; if ($test) { $max = 40 }
            $evs = [PgsReader]::Read($sup, $max)
            # Windows OCR takes pictures up to a size [MaxImageDimension]
            $maxDim = 2600
            try { $md = [int][Windows.Media.Ocr.OcrEngine]::MaxImageDimension; if ($md -gt 100) { $maxDim = $md } } catch { }
            Say ('  Track {0} [{1}]: reading {2} subtitles with Windows OCR [{3}, {4}]...' -f $k, $t[1], $evs.Count, $eng[1], $dictNote)
            # 3. every subtitle read [rows read again where ink was left out, the AI's second read]
            $raw = New-Object System.Collections.Generic.List[object]
            $i = 0; $reread = 0; $italic = 0; $marks = 0; $wordFix = 0
            # rc13: AI reads in flight [@(row or event number, task, picture)]. Reading every line, the
            # pictures go out ahead of Windows OCR [twice as many as the server has slots, so the graphics
            # card always has the next one]; reading only unsure lines, they follow our read.
            $flight = New-Object System.Collections.Generic.Queue[object]
            $aiAhead = ($null -ne $ai -and [bool]$ai.All)
            $aiRes = New-Object 'object[]' ([math]::Max(1, $evs.Count))
            $nextAi = 0
            foreach ($ev in $evs) {
                if ($aiAhead) {
                    while ($nextAi -lt $evs.Count -and $flight.Count -lt 2 * [int]$ai.Slots) {
                        $apng = Join-Path $OcrDir ('ai_' + $k + '_' + $nextAi + '.png')
                        try { $aev = [PgsReader]::StraightRows($evs[$nextAi]); [PgsReader]::SavePng($aev, $apng, (Get-OcrScale $aev 1.5 $maxDim)); $flight.Enqueue(@($nextAi, (Send-AiOcr $ai $apng), $apng)) } catch { Remove-Quiet $apng }
                        $nextAi++
                    }
                    while ($flight.Count -gt 0 -and $flight.Peek()[1].IsCompleted) {
                        $f = $flight.Dequeue()
                        try { $aiRes[[int]$f[0]] = @(Get-AiReply $f[1]) } catch { }
                        Remove-Quiet $f[2]
                    }
                }
                $i++
                $png = Join-Path $OcrDir ('img_' + $k + '_' + $i + '.png')
                $sr = $null
                try { $sr = Read-Subtitle $eng[0] $ev $png $maxDim; $reread += [int]$sr.Reread; $italic += [int]$sr.Italic; $marks += [int]$sr.Marks; $wordFix += [int]$sr.WordFix }
                catch { $sr = @{ Lines = @(); Rows = 0; InkCols = 0; RowH = 0.0; Uncovered = 0.0; Reread = 0; Italic = 0; Marks = 0; Specks = 0; Gaps = @(); Alt = @(); HasAlt = $false; WordFix = 0 } }
                $row = @($ev, $sr, $null)
                $raw.Add($row)
                if ($null -ne $ai -and -not $aiAhead) {
                    # on smaller PCs only the lines our read is unsure of [nothing read, ink left out, odd words]
                    $want = [bool]$ai.All
                    if (-not $want) {
                        $chk0 = Repair-OcrText ([string[]]@($sr.Lines)) $pre ''
                        $want = (@($sr.Lines).Count -eq 0 -or [double]$sr.Uncovered -gt 0.03 -or [bool]$chk0[1])
                    }
                    if ($want) {
                        $apng = Join-Path $OcrDir ('ai_' + $k + '_' + $i + '.png')
                        try { $aev = [PgsReader]::StraightRows($ev); [PgsReader]::SavePng($aev, $apng, (Get-OcrScale $aev 1.5 $maxDim)); $flight.Enqueue(@($row, (Send-AiOcr $ai $apng), $apng)) } catch { Remove-Quiet $apng }
                    }
                    while ($flight.Count -ge [math]::Max(1, [int]$ai.Slots)) {
                        $f = $flight.Dequeue()
                        try { $f[0][2] = @(Get-AiReply $f[1]) } catch { }
                        Remove-Quiet $f[2]
                    }
                }
                if (($i % 10) -eq 0 -or $i -eq $evs.Count) { try { [System.IO.File]::WriteAllText($progFile, ([string]$i + '|' + $evs.Count), $Utf8) } catch { } }
                if (($i % 20) -eq 0) { [Console]::Error.Write(("`r  Track {0}: {1} of {2}   " -f $k, $i, $evs.Count)) }
            }
            # the rest of the AI reads [every-line mode: also the ones not sent yet]
            if ($aiAhead) {
                while ($nextAi -lt $evs.Count -or $flight.Count -gt 0) {
                    while ($nextAi -lt $evs.Count -and $flight.Count -lt 2 * [int]$ai.Slots) {
                        $apng = Join-Path $OcrDir ('ai_' + $k + '_' + $nextAi + '.png')
                        try { $aev = [PgsReader]::StraightRows($evs[$nextAi]); [PgsReader]::SavePng($aev, $apng, (Get-OcrScale $aev 1.5 $maxDim)); $flight.Enqueue(@($nextAi, (Send-AiOcr $ai $apng), $apng)) } catch { Remove-Quiet $apng }
                        $nextAi++
                    }
                    if ($flight.Count -eq 0) { break }
                    $f = $flight.Dequeue()
                    try { $aiRes[[int]$f[0]] = @(Get-AiReply $f[1]) } catch { }
                    Remove-Quiet $f[2]
                    $aiDone = [int]$f[0] + 1
                    if (($aiDone % 20) -eq 0) { [Console]::Error.Write(("`r  Track {0}: AI {1} of {2}   " -f $k, $aiDone, $evs.Count)) }
                }
                for ($q = 0; $q -lt $raw.Count; $q++) { if ($null -ne $aiRes[$q]) { $raw[$q][2] = $aiRes[$q] } }
            }
            while ($flight.Count -gt 0) {
                $f = $flight.Dequeue()
                try { $f[0][2] = @(Get-AiReply $f[1]) } catch { }
                Remove-Quiet $f[2]
            }
            [Console]::Error.Write(("`r  Track {0}: fixing the text   " -f $k))
            # 4. the track's bracket style [SDH: [sounds] or (sounds)], then every subtitle fixed
            $sq = 0; $rd = 0
            foreach ($x in $raw) { $j = ($x[1].Lines -join ' '); $sq += ([regex]::Matches($j, '[\[\]]')).Count; $rd += ([regex]::Matches($j, '[\(\)]')).Count }
            $style = ''; if ($sq -gt $rd * 2) { $style = '[' } elseif ($rd -gt $sq * 2) { $style = '(' }
            # rc12: this track's ink columns per letter, from subtitles read cleanly [every row covered]
            $ratios = New-Object System.Collections.Generic.List[double]
            foreach ($x in $raw) {
                $ch0 = Get-InkChars ($x[1].Lines -join '')
                if ($ch0 -ge 8 -and [double]$x[1].Uncovered -lt 0.03 -and [int]$x[1].InkCols -gt 0) { $ratios.Add([double]$x[1].InkCols / $ch0) }
            }
            $perChar = 0.0
            if ($ratios.Count -ge 5) { $arrR = $ratios.ToArray(); [Array]::Sort($arrR); $perChar = $arrR[[int]($arrR.Length / 2)] }
            foreach ($x in $raw) { if ($perChar -gt 0) { $x[1].Expected = [double]$x[1].InkCols / $perChar } else { $x[1].Expected = 0.0 } }
            foreach ($x in $raw) { $x[1].PerChar = $perChar }
            # rc13: how often the film uses each word [as read], for the rare-word swaps ["carne" -> "came"]
            $script:OcrFreq = @{}
            foreach ($x in $raw) {
                foreach ($m in [regex]::Matches(((@($x[1].Lines) -join ' ').ToLowerInvariant()), "\p{L}[\p{L}'\u2019]*")) { $script:OcrFreq[$m.Value] = 1 + [int]$script:OcrFreq[$m.Value] }
            }
            # rc13: the film's names from the plain reads, so the AI check knows them too
            $script:OcrNames = $null
            try { $script:OcrNames = (Learn-TrackCase ([string[]]@($raw | ForEach-Object { (@($_[1].Lines) -join "`n") }))).Names } catch { }
            $n = 0; $empty = 0; $unsure = 0; $aiUsed = 0; $aiNo = 0
            $prevText = ''; $prevEnd = -1L
            $entries = New-Object System.Collections.Generic.List[object]
            $testLines = New-Object System.Collections.Generic.List[string]
            foreach ($x in $raw) {
                $ev = $x[0]; $sr = $x[1]
                $rawTxt = ((@($sr.Lines) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne '' }) -join ' / ')
                $script:OcrTrace = New-Object System.Collections.Generic.List[string]
                $r = Repair-OcrText ([string[]]@($sr.Lines)) $pre $style
                $trace = $script:OcrTrace
                $script:OcrTrace = $null
                $txt = [string]$r[0]; $uns = [bool]$r[1]
                $noAi = $txt
                $note = ''
                # rc13: the other read of rows read twice [stood upright or not], fixed the same way, for the AI check
                $sr.AltText = ''
                if ([bool]$sr.HasAlt) { try { $sr.AltText = [string](Repair-OcrText ([string[]]@($sr.Alt)) $pre $style)[0] } catch { } }
                if ($null -ne $x[2] -and @($x[2]).Count -gt 0) {
                    $ra = Repair-OcrText ([string[]](Align-AiLines ([string[]]@($x[2])) ([string[]]@($txt -split "`n")))) $pre $style
                    $chk = Test-AiText $txt ([string]$ra[0]) $sr
                    if ($chk[0]) { $txt = Copy-LineMarks $txt ([string]$ra[0]); $uns = [bool]$ra[1]; $aiUsed++; $note = '  [AI ' + $chk[1] + ']' }
                    elseif ($chk[1] -ne 'same') { $aiNo++; $uns = $true; $note = '  [AI not used: ' + $chk[1] + ' - "' + (([string]$ra[0]) -replace "`n", ' / ') + '"]' }
                }
                if ($txt.Trim() -eq '') { $empty++; continue }
                if ($uns) { $unsure++ }
                # the same words straight after each other [a fade read twice] become one subtitle
                if ($entries.Count -gt 0 -and $txt -eq $prevText -and $ev.Start - $prevEnd -le 9000) { $entries[$entries.Count - 1][1] = $ev.End }
                else { $entries.Add(@($ev.Start, $ev.End, $txt, $uns, $note, $rawTxt, $noAi, $trace)) }
                $prevText = $txt; $prevEnd = $ev.End
            }
            # rc13: the track's own names and lower-case words, learned from all of it, fix the rest
            try {
                $tc = Learn-TrackCase ([string[]]@($entries | ForEach-Object { [string]$_[2] }))
                $prevA = ''; $prevB = ''
                foreach ($en in $entries) {
                    $en[2] = Apply-TrackCase ([string]$en[2]) $tc $prevA
                    $prevA = [string]$en[2]
                    if ($null -ne $en[6]) {
                        $b6 = [string]$en[6]
                        $en[6] = Apply-TrackCase $b6 $tc $prevB; $prevB = [string]$en[6]
                        if ($null -ne $en[7]) { $script:OcrTrace = $en[7]; Add-OcrTrace 'film names and case' $b6 ([string]$en[6]); $script:OcrTrace = $null }
                    }
                }
            }
            catch { }
            # rc13: a line the film says again, once with its full stop and once without ["it can be found"]
            try {
                # only the last line of a subtitle, against the last lines of the others [a first line that
                # goes on in the next line has no full stop of its own: "You know what / Magellan was..."]
                $full = @{}
                foreach ($en in $entries) {
                    $ln = @(([string]$en[2]) -split "`n")[-1]
                    $key = ($ln -replace '[^\p{L}\p{N}]', '').ToLowerInvariant()
                    if ($key.Length -ge 8 -and $ln -match '([\.!\?\u2026]+["\u201D]?)$') { if (-not $full.ContainsKey($key)) { $full[$key] = $Matches[1] } }
                }
                foreach ($en in $entries) {
                    foreach ($col in @(2, 6)) {
                        if ($null -eq $en[$col]) { continue }
                        $ls = @(([string]$en[$col]) -split "`n")
                        $chg = $false
                        $q = $ls.Count - 1
                        if ($q -ge 0 -and $ls[$q] -match '[\p{L}\p{N}]$') {
                            $key = ($ls[$q] -replace '[^\p{L}\p{N}]', '').ToLowerInvariant()
                            if ($full.ContainsKey($key)) {
                                $ls[$q] += $full[$key]; $chg = $true
                                if ($col -eq 6 -and $null -ne $en[7]) { [void]$en[7].Add('line said again: ' + $full[$key] + ' added') }
                            }
                        }
                        if ($chg) { $en[$col] = ($ls -join "`n") }
                    }
                }
            }
            catch { }
            $sb = New-Object System.Text.StringBuilder
            foreach ($en in $entries) {
                $n++
                $endT = [math]::Max([long]$en[1], [long]$en[0] + 9000)
                [void]$sb.Append($n).Append("`r`n").Append((Format-SrtTime $en[0])).Append(' --> ').Append((Format-SrtTime $endT)).Append("`r`n").Append(($en[2] -replace "`n", "`r`n")).Append("`r`n`r`n")
                $mark = ''; if ($en[3]) { $mark = '[?]' }
                $nt = (($mark + ' ' + ([string]$en[4]).Trim()).Trim()) -replace '\t', ' '
                # rc13: as read, fixed without the AI, with the AI [blank when the AI did not run], note
                $aiCol = ''; if ($null -ne $ai) { $aiCol = (($en[2] -replace "`n", ' / ') -replace '\t', ' ') }
                # 1.2.0: and which step changed which words [without the AI]
                $steps = ''; if ($null -ne $en[7]) { $steps = ((@($en[7]) -join ' | ') -replace '\t', ' ') }
                $testLines.Add(((Format-SrtTime $en[0]) + "`t" + (([string]$en[5]) -replace '\t', ' ') + "`t" + ((([string]$en[6]) -replace "`n", ' / ') -replace '\t', ' ') + "`t" + $aiCol + "`t" + $nt + "`t" + $steps))
            }
            [System.IO.File]::WriteAllText($srt, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
            $aiSum = ''; if ($null -ne $ai) { $aiSum = [string]$aiUsed + '/' + [string]$aiNo }
            [System.IO.File]::WriteAllText($sumFile, ('OK|{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $n, $empty, $unsure, $eng[1], $dictNote, $aiSum, $reread), $Utf8)
            # rc13: every run writes the lines side by side [the test and Read to SRT now show them]
            if ($true) {
                $span = 'of'; if ($test) { $span = 'from the first' }
                $head = @(('Track {0} [{1}], Windows OCR {2}, {3}: {4} subtitles read {9} {5}, {6} empty, {7} marked [?] as unsure, {8} rows or pieces read a second time.' -f $k, $t[1], $eng[1], $dictNote, $n, $evs.Count, $empty, $unsure, $reread, $span))
                $head += ('{0} slanted [italic] rows read stood upright, {1} punctuation marks read from the ink, {2} words read again on their own.' -f $italic, $marks, $wordFix)
                if ($null -ne $ai) { $head += ('AI OCR [GLM-OCR, {2}]: its read used for {0}, not used for {1} [kept ours, marked [?]].' -f $aiUsed, $aiNo, ($aiNote -replace '^on, ', '')) }
                elseif ($OcrAi -eq 1) { $head += ('AI OCR ' + $aiNote + '.') }
                $head += '#ROWS'
                [System.IO.File]::WriteAllLines((Join-Path $OcrDir ('test_' + $k + '.txt')), [string[]]($head + $testLines.ToArray()), $Utf8)
            }
            try { [WordCheck]::Close() } catch { }
            Remove-Quiet $sup
            [Console]::Error.WriteLine('')
            Say ('  Track {0}: {1} subtitles, {2} empty, {3} unsure.' -f $k, $n, $empty, $unsure)
        }
        [System.IO.File]::WriteAllText($done, '0', $Utf8)
    }
    catch {
        [System.IO.File]::WriteAllText($done, ('1|' + (Clean-Text $_.Exception.Message)), $Utf8)
        throw
    }
    finally { Stop-AiOcr $ai }
}
