# RazAV1 1.2.1: image subtitles [Blu-ray PGS] to text [SRT]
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

    // rc13: the letters of one word in the ink [x0..x1 of the rows y0..y1; only pieces whose middle lies
    // within wx0..wx1 count]: each letter's own piece, left to right, as 7 numbers [x0, y0, x1, y1, the mark
    // over it, the mark under it, its pixels]. Over it: 0 none, 1 a dot, 2 a breve [the cup of a-breve], 3 a
    // circumflex [the roof of a- and i-circumflex], 4 another mark or two marks. Under it: 0 none, 1 a comma
    // that starts below the letter [s- and t-comma; a full stop or comma after a word starts on the line and
    // is not under a letter]. Small pieces beside the letters [punctuation, a hyphen, quotes] are left out.
    public static int[] LetterMarks(PgsEvent ev, int y0, int y1, int x0, int x1, double wx0, double wx1)
    {
        List<int[]> bl = Blots(ev, x0, x1, y0, y1);
        double bandH = Math.Max(6, y1 - y0);
        List<int[]> body = new List<int[]>(), small = new List<int[]>();
        foreach (int[] b in bl)
        {
            double cx = (b[0] + b[2]) / 2.0;
            if (cx < wx0 || cx > wx1) continue;
            int w = b[2] - b[0] + 1, h = b[3] - b[1] + 1;
            if (h <= bandH * 0.3 && w <= bandH * 0.55) small.Add(b); else body.Add(b);
        }
        int n = body.Count;
        int[] res = new int[n * 7];
        for (int i = 0; i < n; i++)
        {
            int[] b = body[i];
            res[i * 7] = b[0]; res[i * 7 + 1] = b[1]; res[i * 7 + 2] = b[2]; res[i * 7 + 3] = b[3]; res[i * 7 + 6] = b[4];
        }
        foreach (int[] m in small)
        {
            double cx = (m[0] + m[2]) / 2.0;
            int at = -1;
            for (int i = 0; i < n; i++)
            {
                int[] b = body[i];
                double bw = b[2] - b[0] + 1;
                if (cx >= b[0] + bw * 0.12 && cx <= b[2] - bw * 0.12) { at = i; break; }
            }
            if (at < 0) continue;
            int[] bb = body[at];
            int mh = m[3] - m[1] + 1, mw = m[2] - m[0] + 1;
            if (m[3] < bb[1])
            {
                int k = MarkShape(ev, m);
                res[at * 7 + 4] = (res[at * 7 + 4] == 0) ? k : 4;
            }
            else if (m[1] > bb[3] && mh >= 2 && mh >= mw * 0.7) res[at * 7 + 5] = 1;
        }
        return res;
    }

    // rc13: a small mark over a letter: 1 a dot [about as wide as it is high], 2 a breve [its middle lower than
    // its ends: a cup], 3 a circumflex [its middle higher than its ends: a roof], 4 neither
    static int MarkShape(PgsEvent ev, int[] m)
    {
        int w = m[2] - m[0] + 1, h = m[3] - m[1] + 1;
        if (w <= h * 1.4) return 1;
        double edge = 0, mid = 0; int ne = 0, nm = 0;
        for (int x = m[0]; x <= m[2]; x++)
        {
            int top = -1;
            for (int y = m[1]; y <= m[3]; y++) { if (ev.Ink[y * ev.W + x] > 96) { top = y - m[1]; break; } }
            if (top < 0) continue;
            double f = (x - m[0] + 0.5) / w;
            if (f < 0.3 || f > 0.7) { edge += top; ne++; }
            else if (f > 0.38 && f < 0.62) { mid += top; nm++; }
        }
        if (ne == 0 || nm == 0) return 4;
        edge /= ne; mid /= nm;
        if (mid - edge >= Math.Max(1.0, h * 0.25)) return 2;
        if (edge - mid >= Math.Max(1.0, h * 0.25)) return 3;
        return 4;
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

# rc3, Romanian: the most common slip is a lost accent [t for \u021B, s for \u0219: "Ati" -> "A\u021Bi", "multi" ->
# "mul\u021Bi"], tried first; the rare tier [c/e, n/u, l/i...] is left out, it made "biometric" "biometrie",
# "and" "aud" and "-ul" "-ui"
$OcrSwapsRo = @(@('t', [string][char]0x021B), @('s', [string][char]0x0219), @('T', [string][char]0x021A), @('S', [string][char]0x0218), @('a', [string][char]0x0103), @('a', [string][char]0x00E2), @('i', [string][char]0x00EE), @('I', [string][char]0x00CE), @('A', [string][char]0x0102))

function Find-SwapWord([string]$w, [bool]$cap = $false) {
    $tiers = @(, $OcrSwaps1) + @(, $OcrSwaps2)
    if ($script:OcrLang -eq 'ro') { $tiers = @(, $OcrSwapsRo) + @(, $OcrSwaps1) }
    foreach ($tier in $tiers) {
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

$OcrKeepCaps = @('OK', 'TV', 'US', 'UK', 'AM', 'PM', 'DJ', 'ID', 'IQ', 'CD', 'DVD', 'CIA', 'FBI', 'NYC', 'LA', 'VIP', 'CEO', 'GPS', 'ATM', 'USA', 'EU', 'UN', 'OMG', 'LOL', 'MI', 'DNA', 'ER', 'IT', 'PC', 'AI', 'NSA', 'KGB', 'MRI', 'SUV', 'BBC', 'CNN', 'NBA', 'NFL', 'RAF', 'SOS', 'HQ', 'GI', 'MP', 'PR', 'RV', 'UFO', 'WWE', 'BC', 'AD', 'STD', 'DUI', 'DOA', 'ETA', 'IRS', 'DMV', 'DEA', 'ATF', 'RIP', 'POW', 'MIA', 'CPR', 'ICU', 'EMT', 'ATV', 'MVP', 'PTA', 'II', 'III', 'IV', 'VI', 'VII', 'IX', 'XI', 'XV', 'XX')

# rc11: words checked in the dictionary. Returns @(line, unknownWords)
#   - the end of a word: "crapl", "shitn", "crapI" before the end of the line or a new sentence are
#     "crap!", "shit!": an exclamation mark read as l, n, I, 1 or i
#   - a single mixed-up letter [rn/m, cl/d, l/I...] when exactly one swap makes a real word
#   - words still not in the dictionary [and not names: capitals] count as unsure
# rc12, Romanian: calls the dictionary does not know, left as read ["Dii, c\u0103lu\u021Bule" no longer becomes "Du"]
$OcrRoCalls = @('dii', 'hais', ('h' + [char]0x0103 + 'is'), 'cea', 'ho', 'bre', 'aoleu', 'ptiu', 'uau', 'hopa', 'pfui', 'iaca', 'brr', 'oho', 'haha', 'hehe', 'hihi', 'mda', 'aha', 'iuhu', 'ups', 'pst', 'sst')

# rc12: a line mostly in capitals [a sign, a title card: "RIPD copoi DE STRIGOI"]: its capitals stay
function Test-CapsLine([string]$t) {
    $ws = @([regex]::Matches($t, '\p{L}{2,}'))
    if ($ws.Count -lt 2) { return $false }
    $caps = @($ws | Where-Object { $_.Value -cmatch '^\p{Lu}+$' }).Count
    # [rc16: two words, both in capitals, are a sign too: "ACUM 3-4 ZILE..."]
    if ($ws.Count -eq 2) { return ($caps -eq 2) }
    return ($caps * 2 -gt $ws.Count)
}

# rc17: a speaker's name in capitals before a colon at the start of a line [SDH: "NICK:", "WOMAN ON PA:",
# "OFFICER 2:"]: where it ends, or 0
$OcrLabelRx = '^\s*(?:-\s*)?(?=[^:\n]*\p{Lu}[^:\n]*\p{Lu})[\p{Lu}0-9][\p{Lu}0-9 .''\u2019&-]*:'
function Get-LabelEnd([string]$line) {
    $lm = [regex]::Match($line, $OcrLabelRx)
    if ($lm.Success) { return ($lm.Index + $lm.Length) }
    return 0
}
# rc17: words people say that the dictionary does not know; they do not make a line unsure
$OcrSlang = @('gotta', 'gonna', 'wanna', 'kinda', 'sorta', 'lemme', 'gimme', 'dunno', 'outta', 'betcha', 'gotcha', 'ya', 'yep', 'yup', 'nope', 'nah', 'whoo', 'whoa', 'woo', 'hoo', 'boo', 'ooh', 'aah', 'ahh', 'mmm', 'hmm', 'shh', 'psst', 'huh', 'em', 'ain''t', 'y''all', 'c''mon', 'okay', 'uh', 'um', 'mm', 'hmm', 'yo')

function Repair-Words([string]$t, [bool]$normalCase = $false) {
    if (-not [WordCheck]::Ready) { return @($t, 0) }
    $unknown = 0
    $labelEnd = Get-LabelEnd $t
    # rc12, Romanian: a quote with a foreign word in it ["Better man"] is left as read [no "m\u00E2n"]
    $foreign = @()
    $capsLine = $false
    if ($script:OcrLang -eq 'ro') {
        $capsLine = (Test-CapsLine $t)
        foreach ($qm in [regex]::Matches($t, '["\u201C\u201E]([^"\u201C\u201D\u201E]+)["\u201D]')) {
            $fw = $false
            foreach ($qw in [regex]::Matches($qm.Groups[1].Value, '\p{L}+')) {
                $v = $qw.Value
                if ($v -cmatch '^[A-Za-z]{3,}$' -and -not (Test-Word $v) -and -not ($null -ne $script:OcrNames -and $script:OcrNames.ContainsKey($v.ToLowerInvariant())) -and (Find-SwapWord $v ($v -cmatch '^\p{Lu}')) -eq '') { $fw = $true }
            }
            if ($fw) { $foreign += , @($qm.Index, ($qm.Index + $qm.Length)) }
        }
    }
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
        # rc17: a speaker's name stays as written ["WOMAN ON PA:", "ROY:"]
        if ($m.Index -lt $labelEnd) { [void]$sb.Append($new); continue }
        # rc3, Romanian: the part after a hyphen is an article or a short pronoun [whisky-ul, nu-i, s-o, l-am]:
        # left as read
        # [rc4: a capital I there is always l: "nu-I rogi" -> "nu-l rogi", "Ia-I!" -> "Ia-l!"]
        if ($script:OcrLang -eq 'ro' -and $m.Index -gt 0 -and $t[$m.Index - 1] -eq '-') {
            if ($w -ceq 'I') { $new = 'l' }
            [void]$sb.Append($new); continue
        }
        if ($script:OcrLang -eq 'ro') {
            $keep = ($OcrRoCalls -contains $w.ToLowerInvariant())
            foreach ($fs in $foreign) { if ($m.Index -ge $fs[0] -and $m.Index -lt $fs[1]) { $keep = $true } }
            if ($keep) { [void]$sb.Append($new); continue }
        }
        # lower case and SHOUTED words are checked; a Capitalised word [a name?] only toward an ordinary
        # lower-case word ["Heyn" -> "Hey!", "Conne" -> "Come"], so names stay as they are
        # [only at the start of a sentence: there a capital says nothing about a name; "I'm Sean" stays]
        $pre0 = $t.Substring(0, $m.Index)
        $sentStart = ($pre0 -match '(^|[\.!\?\u2026]\s+|^\s*-\s*|["\u201C\[\(]\s*|^\s*(-\s*)?[\u266A\s]*[\[\(][^\]\)]*[\]\)]\s+|^\s*(-\s*)?\u266A\s*)$' -or ($labelEnd -gt 0 -and $pre0.Length -ge $labelEnd -and $pre0.Substring($labelEnd) -match '^\s*$'))
        # rc13: inside a [sound] or (sound) not closed yet: its opener, or ''
        $opener = ''
        $ob = ([regex]::Matches($pre0, '[\[\(]')).Count; $cb = ([regex]::Matches($pre0, '[\]\)]')).Count
        if ($ob -gt $cb) { $lastOpen = [math]::Max($pre0.LastIndexOf('['), $pre0.LastIndexOf('(')); $opener = [string]$pre0[$lastOpen] }
        # rc18, not Romanian: words people say ['em, gotta, whoo] are left as read [no letter swaps: "Spread 'em"
        # became "Spread 'cm"]; where a sentence starts they get a capital ["whoo!" -> "Whoo!"]
        if ($script:OcrLang -ne 'ro' -and $OcrSlang -contains $w.ToLowerInvariant()) {
            if ($sentStart -and $opener -eq '' -and $w -cmatch '^\p{Ll}') { $new = $w.Substring(0, 1).ToUpperInvariant() + $w.Substring(1) }
            [void]$sb.Append($new); continue
        }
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
        # [rc4: not for Romanian: its words change their endings, so many real ones are used only once
        # ["fiind" became "fund"]]
        if ($script:OcrLang -ne 'ro' -and $null -ne $script:OcrFreq -and $w -cmatch '^\p{Ll}{3,}$' -and [int]$script:OcrFreq[$w] -le 1 -and (Test-Word $w)) {
            $c = Find-ShapeSwap $w { param($x) ([int]$script:OcrFreq[$x] -ge 3 -and (Test-Word $x)) }
            if ($c -ne '') { [void]$sb.Append($c); continue }
        }
        # rc13: two or three capitals in a line that is otherwise written normally ["NO, we're not",
        # "OH, God!", "GO."] are the ordinary word; abbreviations stay
        # [not inside a [sound]: "[pilot over PA]"]
        if ($w -cmatch '^\p{Lu}{2,3}$' -and $opener -eq '' -and ($t -cmatch '\p{Ll}' -or $normalCase) -and $OcrKeepCaps -notcontains $w -and -not $capsLine) {
            $ti = $w.Substring(0, 1) + $w.Substring(1).ToLowerInvariant()
            # rc4, Romanian: a capital and I is a capital and l, which OCR reads as I ["EI e noul meu valet" ->
            # "El e..."]; a small i is seldom read as I
            if ($script:OcrLang -eq 'ro' -and $w -cmatch '^\p{Lu}I$' -and [WordCheck]::Known(($w.Substring(0, 1) + 'l').ToLowerInvariant())) { [void]$sb.Append($w.Substring(0, 1) + 'l'); continue }
            # rc3, Romanian: only Romanian's small words ["NU" -> "Nu"]; abbreviations stay ["IP", "RMN"]
            $tiOk = $true
            if ($script:OcrLang -eq 'ro') { $tl = $ti.ToLowerInvariant(); $tiOk = ((Test-ShortWord $tl) -or $OcrSmallWordsRo -contains $tl) }
            if ($tiOk -and [WordCheck]::Known($ti)) { [void]$sb.Append($ti); continue }
        }
        # rc13: a word said twice, the second time misread ["No! Ng!" -> "No! No!"]: same length, one letter off
        if ($pw -ne '' -and $w.Length -ge 2 -and $w.Length -le 5 -and $w.Length -eq $pw.Length -and $w -notmatch '\d' -and $t.Substring(0, $m.Index) -match '[\p{L}][,!\.\?]\s+$' -and (Test-Word $pw) -and (-not (Test-Word $w) -or ($w.Length -eq 2 -and -not (Test-ShortWord $w))) -and [PgsReader]::Lev($w.ToLowerInvariant(), $pw.ToLowerInvariant()) -eq 1) {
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
                # rc3, Romanian: a lost accent first ["Ati" -> "A\u021Bi", not "At!"]
                if ($script:OcrLang -eq 'ro') {
                    $c = Find-SwapWord $w $cap
                    if ($c -ne '') { [void]$sb.Append($c); continue }
                }
                # rc3, Romanian: i and n are real last letters there [-ti, -ni], so only l, I, 1 and | can be the !
                $bangRe = '^(.+?)[lnI1i\|]$'; if ($script:OcrLang -eq 'ro') { $bangRe = '^(.+?)[lI1\|]$' }
                if ($w.Length -ge 3 -and $atEnd -and $w -cmatch $bangRe) {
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
                    elseif ($w.Length -ge 3 -and -not $cap -and $opener -eq '' -and $OcrSlang -notcontains $w.ToLowerInvariant()) { $unknown++ }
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
            if ($script:OcrLang -eq 'ro') {
                # rc3, Romanian: e, o, a and i are words ["E lips\u0103", "o cale"], and a short word after or before a
                # hyphen belongs to it ["\u0219i-o pune", "nu-i nimic", "O s-o", "s\u0103-l ucid"]
                $single = { param($x) ($x.Length -eq 1 -and @('a', 'e', 'i', 'o', 'A', 'E', 'I', 'O') -cnotcontains $x) }
                if ($m.Index -gt 0 -and $t[$m.Index - 1] -eq '-') { continue }
                $endAt = $m.Index + $m.Length
                if ($endAt -lt $t.Length -and $t[$endAt] -eq '-') { continue }
                # rc12: "\u00EEn" before a word stays apart ["\u00EEn viata" is not "\u00EEnviata", a form of \u00EEnviat]
                if ($a -eq ([string][char]0x00EE + 'n') -and $b.Length -ge 3) { continue }
            }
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
$OcrSentStart = '(^\s*(-\s*)?[\u266A\s]*["\u201C\[\(]?\s*$)|(^\s*(-\s*)?[\u266A\s]*[\[\(][^\]\)]*[\]\)]\s+$)|([\.!\?\u2026]["\u201D]?\s+$)|((--|\u2014)\s*$)|(^\s*(-\s*)?(?=[^:]*\p{Lu}[^:]*\p{Lu})[\p{Lu}0-9][\p{Lu}0-9 .''\u2019&-]*:\s+$)'
# rc13: calls and sounds people make: never names, however often they are capitalised ["Hey, hey"]
$OcrInterj = @('hey', 'hi', 'hello', 'bye', 'oh', 'ooh', 'wow', 'whoa', 'yeah', 'yep', 'yes', 'no', 'nope', 'okay', 'ok', 'uh', 'um', 'ah', 'aw', 'ha', 'hah', 'huh', 'hmm', 'shh', 'psst', 'whew', 'ow', 'oops', 'mm', 'er', 'eh', 'yo')
# 1.2.1: the track's language [ro, en...], set for each track in Invoke-Ocr. The Romanian rules below run
# only for Romanian tracks, so English stays exactly as it was.
$script:OcrLang = ''
# letters that look the same as capitals and small letters, so OCR mixes up their case [c, o, s...]; for
# Romanian also s with a comma [and the old s with a cedilla]
function Get-CaseLetters {
    if ($script:OcrLang -eq 'ro') { return ('cosuvwxz' + [char]0x0219 + [char]0x015F) }
    return 'cosuvwxz'
}
# abbreviations that end with a full stop but do not end a sentence
function Get-AbbrevPattern {
    # [rc18: and letters with dots ["R.I.P.D. is not" no longer becomes "R.I.P.D. Is not"]]
    if ($script:OcrLang -eq 'ro') { return '(\b(Mr|Mrs|Ms|Dr|St|vs|etc|dvs|dv|dl|dna|dra|dlui|dnei|prof|ing|nr|str|pag|sf|cca|jud|mun)\.|(?<!\p{L})(\p{L}\.){2,})\s+$' }
    return '(\b(Mr|Mrs|Ms|Dr|St|vs|etc)\.|(?<!\p{L})(\p{L}\.){2,})\s+$'
}

# small words before a noun: "the victor" is not the name Victor
$OcrDeterminers = @('the', 'a', 'an', 'this', 'that', 'my', 'your', 'his', 'her', 'our', 'their', 'its', 'every', 'no')

# rc12: two or more capitalised words in a row ["Odihni\u021Bi-v\u0103 \u00CEn Pace"]
$OcrTitleRunRx = '(?<![\p{L}])\p{Lu}\p{Ll}+(?:-\p{Ll}+)?(?:[ \t]+\p{Lu}\p{Ll}+(?:-\p{Ll}+)?)+'
$OcrTitleWordRx = '\p{Lu}\p{Ll}+(?:-\p{Ll}+)?'
# the runs of two words or more inside a capitalised run, in small letters
function Get-TitleRuns([string]$line) {
    $res = @()
    foreach ($rm in [regex]::Matches($line, $OcrTitleRunRx)) {
        $parts = @([regex]::Matches($rm.Value, $OcrTitleWordRx))
        for ($a = 0; $a -lt $parts.Count - 1; $a++) {
            for ($b = $a + 1; $b -lt $parts.Count; $b++) {
                $key = (@($parts[$a..$b] | ForEach-Object { $_.Value.ToLowerInvariant() }) -join ' ')
                $res += , @($key, ($rm.Index + $parts[$a].Index), ($rm.Index + $parts[$b].Index + $parts[$b].Length))
            }
        }
    }
    return , $res
}

function Learn-TrackCase([string[]]$texts) {
    $cap = @{}; $low = @{}; $title = @{}; $upper = @{}; $titleAll = @{}
    $runs = @{}
    foreach ($t in $texts) {
        if ($script:OcrLang -eq 'ro') {
            $seen = @{}
            foreach ($line in ($t -split "`n")) { foreach ($r in (Get-TitleRuns $line)) { $seen[$r[0]] = 1 } }
            foreach ($k in $seen.Keys) { $runs[$k] = 1 + [int]$runs[$k] }
        }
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
        elseif ($l -ge 3 -and $l -ge 3 * $c -and (Get-CaseLetters).Contains($k.Substring(0, 1))) { $lower[$k] = 1 }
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
    return @{ Names = $names; Lower = $lower; Shout = $shout; TitleRuns = $runs }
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
        # [rc4, Romanian: not E, a word of its own: "E lips\u0103" no longer becomes "Elips\u0103"]
        $soloRx = '(?<![\p{L}])([B-HJ-NP-Z]) (\p{L}{2,})(?![\p{L}])'
        if ($script:OcrLang -eq 'ro') { $soloRx = '(?<![\p{L}])([B-DF-HJ-NP-Z]) (\p{L}{2,})(?![\p{L}])' }
        foreach ($m in @([regex]::Matches($t, $soloRx) | Sort-Object Index -Descending)) {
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
        # 1.2.1, Romanian: a line read in title case ["Ce S\u0103 \u00CEn\u021Beleg?"]: two or more capitalised words
        # inside a sentence, all ordinary words in small letters and none a name of this film, go back to
        # small letters
        # rc2: only when one of them is a small word that is never part of a name [s\u0103, de, la, nu...]: a call
        # sign or a title made of nouns stays ["Aici Zero Unu Alfa."]
        if ($script:OcrLang -eq 'ro' -and [WordCheck]::Ready) {
            $mids = @()
            foreach ($tm in [regex]::Matches($line, "\p{L}[\p{L}'\u2019]*")) {
                $tp = $line.Substring(0, $tm.Index)
                $ts = ($tp -match $OcrSentStart)
                if ($carry -and $tp -match '^\s*$') { $ts = $false }
                if (-not $ts -and $tm.Value -cmatch '^\p{Lu}\p{Ll}+$') { $mids += $tm }
            }
            # rc12: a capitalised run the track writes in two subtitles or more is a title ["departamentul /
            # Odihni\u021Bi-v\u0103 \u00CEn Pace", "Departamentul Odihni\u021Bi-v\u0103 \u00CEn Pace"]: its words keep their capitals
            if ($mids.Count -ge 2 -and $null -ne $tc.TitleRuns) {
                $spans = @((Get-TitleRuns $line) | Where-Object { [int]$tc.TitleRuns[$_[0]] -ge 2 })
                if ($spans.Count -gt 0) { $mids = @($mids | Where-Object { $ix = $_.Index; @($spans | Where-Object { $ix -ge $_[1] -and $ix -lt $_[2] }).Count -eq 0 }) }
            }
            if ($mids.Count -ge 2) {
                $allWords = $true; $smallWord = $false
                foreach ($tm in $mids) {
                    $tk = $tm.Value.ToLowerInvariant()
                    if ($tc.Names.ContainsKey($tk) -or -not (Test-KnownLower $tm.Value)) { $allWords = $false }
                    if ($OcrShortWordsRo -contains $tk -or $OcrSmallWordsRo -contains $tk) { $smallWord = $true }
                }
                if ($allWords -and $smallWord) {
                    foreach ($tm in @($mids | Sort-Object Index -Descending)) { $line = $line.Substring(0, $tm.Index) + $tm.Value.ToLowerInvariant() + $line.Substring($tm.Index + $tm.Length) }
                }
            }
        }
        $sb = New-Object System.Text.StringBuilder
        $last = 0
        $lblEnd = Get-LabelEnd $line
        foreach ($m in [regex]::Matches($line, "\p{L}[\p{L}'\u2019]*")) {
            $w = $m.Value
            [void]$sb.Append($line.Substring($last, $m.Index - $last))
            $last = $m.Index + $m.Length
            # [rc17: a speaker's name stays as written]
            if ($m.Index -lt $lblEnd) { [void]$sb.Append($w); continue }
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
            # 1.2.1, Romanian: the first word of a subtitle that carries on the one before [it ends with a
            # comma: "cinci," / "\u0218ase,"] read with a capital where the letter looks the same in both cases
            if ($script:OcrLang -eq 'ro' -and $isFirst -and $pre -match '^[\u266A\s]*$' -and $prev.TrimEnd() -match ',$' -and $w -cmatch '^\p{Lu}\p{Ll}+$' -and (Get-CaseLetters).Contains($w.Substring(0, 1).ToLowerInvariant()) -and -not $tc.Names.ContainsKey($k) -and [WordCheck]::Ready -and (Test-KnownLower $w)) {
                $w = $w.ToLowerInvariant(); $k = $w
            }
            # rc4, Romanian: "Ia" at the start of a line that carries on the text before it [the subtitle before
            # ends with a small letter or a comma: "Uita\u021Bi-l pe profesorul Arnold / Ia Universitatea"] is "la"
            # [rc5: also "La", the AI's capital there: "De ce ai renun\u021Bat / La infanteria" -> "la"]
            if ($script:OcrLang -eq 'ro' -and ($w -ceq 'Ia' -or $w -ceq 'La') -and $pre -match '^[\u266A\s]*$' -and $after -notmatch '^-' -and (($isFirst -and $prev.TrimEnd() -match '[\p{Ll},;]$') -or (-not $isFirst -and $carry))) {
                $w = 'la'; $k = $w
            }
            $new = $w
            # rc13: a line's first word in lower case where a sentence starts: after a speaker or sound
            # ["[Nate] what?" -> "[Nate] What?"], after a dialogue dash, or after a finished sentence, for the
            # letters that look the same in both cases ["wow." -> "Wow."]
            $capNow = $false
            if ($w -cmatch '^\p{Ll}' -and [WordCheck]::Ready -and ((Test-KnownLower $w) -or $tc.Names.ContainsKey($k))) {
                if ($pre -match '^\s*(-\s*)?[\u266A\s]*[\[\(][^\]\)]*[\]\)]\s+$') { $capNow = $true }
                elseif ((Get-CaseLetters).Contains($w.Substring(0, 1)) -and (($pre -match '^\s*-\s*[\u266A\s]*$' -and ($afterEnd -or -not $isFirst)) -or ($pre -match '^[\u266A\s]*$' -and -not $carry -and $afterEnd))) { $capNow = $true }
            }
            if ($capNow) { $new = $w.Substring(0, 1).ToUpperInvariant() + $w.Substring(1) }
            elseif ($w.Length -ge 3 -and $w -cmatch '^\p{Ll}' -and $tc.Names.ContainsKey($k) -and $OcrDeterminers -notcontains $prevWord) { $new = $tc.Names[$k] }
            elseif (-not $start -and -not $nextCap -and $w -cmatch '^\p{Lu}[\p{Ll}''\u2019]*$' -and ($tc.Lower.ContainsKey($k) -or @('sir', "ma'am", 'madam') -contains $k)) { $new = $k }
            elseif ($w -cmatch '^\p{Ll}' -and $pre -match '(?<![\.])[\.!\?]\s+$' -and $pre -notmatch (Get-AbbrevPattern) -and ([WordCheck]::Known($w) -or $tc.Names.ContainsKey($k))) {
                # a new sentence inside a line starts with a capital [". people love me"]
                $new = $w.Substring(0, 1).ToUpperInvariant() + $w.Substring(1)
            }
            elseif ($w.Length -ge 3 -and ($script:OcrLang -ne 'ro' -or $w.Length -ge 4) -and $w -cmatch '^\p{Lu}\p{Ll}+$' -and -not $tc.Names.ContainsKey($k) -and [WordCheck]::Ready -and -not (Test-Word $w)) {
                # [rc3, Romanian: four letters or more; the Romanian dictionary does not know English words, and
                # "Savile Row" became "Savile Rox" after a name of the film]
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
            # [rc12, Romanian: not on a line mostly in capitals: "TREBUIE S\u0102 SE SPELE" stays]
            if ($null -ne $tc.Shout -and $w -cmatch '^\p{Lu}{2,4}$' -and $tc.Shout.ContainsKey($k) -and -not ($script:OcrLang -eq 'ro' -and (Test-CapsLine $line))) { $new = $tc.Shout[$k] }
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

# 1.2.1-rc8, Romanian: words read without a comma-accent [\u021B, \u0219] that the Windows dictionary lets through,
# because it accepts the plain forms too ["viata", "politie", "fata de mine", "le pute\u021Bi tine"]:
#   - words that are never Romanian without the accent [a short list, and -tie / -tia / -tiei / -tiune /
#     -tii: "situatie", "atentie"; not "martie", "chestie"]
#   - words that are real both ways, by the words around them: "fat\u0103 de mine" -> "fa\u021B\u0103 de", "\u00EEn fata ta" ->
#     "\u00EEn fa\u021Ba", "cei de fat\u0103" -> "de fa\u021B\u0103"; "\u00EEi tine", "pute\u021Bi tine", "tine cont" -> "\u021Bine"; "de
#     inteligent\u0103", "la distant\u0103", "Ce coincident\u0103!" -> "-en\u021B\u0103", "-an\u021B\u0103"; "viata" -> "via\u021Ba", and "via\u021B\u0103"
#     after o, \u00EEn, de, f\u0103r\u0103
$RoPlainWords = @{
    'politie' = 'poli\u021Bie'; 'politia' = 'poli\u021Bia'; 'politiei' = 'poli\u021Biei'; 'politist' = 'poli\u021Bist'; 'politisti' = 'poli\u021Bi\u0219ti'
    'putin' = 'pu\u021Bin'; 'putina' = 'pu\u021Bin\u0103'; 'putini' = 'pu\u021Bini'; 'putinii' = 'pu\u021Binii'; 'putine' = 'pu\u021Bine'
    'ticnit' = '\u021Bicnit'; 'ticnitul' = '\u021Bicnitul'; 'ticnita' = '\u021Bicnit\u0103'; 'ticniti' = '\u021Bicni\u021Bi'
    'colt' = 'col\u021B'; 'coltul' = 'col\u021Bul'; 'colturi' = 'col\u021Buri'; 'colturile' = 'col\u021Burile'
    'foite' = 'foi\u021Be'; 'fineturi' = 'fine\u021Buri'; 'fineturile' = 'fine\u021Burile'; 'fratioare' = 'fr\u0103\u021Bioare'; 'fr\u0103tioare' = 'fr\u0103\u021Bioare'
    'influenta' = 'influen\u021Ba'; 'multumesc' = 'mul\u021Bumesc'; 'multumim' = 'mul\u021Bumim'; 'multumiri' = 'mul\u021Bumiri'
    'multi' = 'mul\u021Bi'; 'multime' = 'mul\u021Bime'; 'cati' = 'c\u00E2\u021Bi'
    'tinta' = '\u021Binta'; 'tintei' = '\u021Bintei'; 'tigara' = '\u021Bigar\u0103'; 'tigari' = '\u021Big\u0103ri'
}
$RoPlainWords0 = $RoPlainWords; $RoPlainWords = @{}
foreach ($k in @($RoPlainWords0.Keys)) { $RoPlainWords[[regex]::Unescape($k)] = [regex]::Unescape($RoPlainWords0[$k]) }
$RoNotTie = @('martie', 'chestie', 'chestia', 'chestiei', 'chestii', 'batiste')

function Repair-RoAccents([string]$t) {
    $cs = { param([string]$src, [string]$to) if ($src.Length -gt 0 -and [char]::IsUpper($src[0])) { return ($to.Substring(0, 1).ToUpperInvariant() + $to.Substring(1)) }; return $to }
    $tc = [string][char]0x021B; $ac = [string][char]0x0103
    # the plain words and endings
    $t = [regex]::Replace($t, '(?<![\p{L}\-])[\p{L}]+(?![\p{L}])', [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            $w = $m.Value; $lo = $w.ToLowerInvariant()
            if ($w -cmatch '^\p{Lu}{2,}$') { return $w }
            if ($RoPlainWords.ContainsKey($lo)) { return (& $cs $w $RoPlainWords[$lo]) }
            if ($lo.Length -ge 6 -and $RoNotTie -notcontains $lo -and $lo -match '[^s]ti(e|a|ei|une|uni|unea|ii|ile|ilor)$') {
                $nw = [regex]::Replace($w, 'ti(e|a|ei|une|uni|unea|ii|ile|ilor)$', ($tc + 'i$1'))
                if (-not [WordCheck]::Ready -or (Test-Word $nw)) { return $nw }
            }
            return $w
        })
    # fat\u0103 / fa\u021B\u0103
    $pron = '(?:mine|tine|el|ea|noi|voi|ei|ele|dvs|dumneavoastr\u0103|d\u00E2nsul|d\u00E2nsa|to\u021Bi|toate|cei|cele|asta|\u0103sta|\u0103la|aia|nimeni|oricine|lume|copii|ceilal\u021Bi)'
    $t = [regex]::Replace($t, ('(?<![\p{L}])([Ff])at' + $ac + '(?=\s+de\s+' + $pron + '(?![\p{L}]))'), ('$1a' + $tc + $ac))
    $t = [regex]::Replace($t, '(?<=(?<![\p{L}])(?:[\u00CE\u00EE]n|[Dd]in|[Dd]e)\s)([Ff])ata(?=\s+(?:mea|ta|sa|lui|ei|noastr\u0103|voastr\u0103|lor|mamei|tat\u0103lui)(?![\p{L}]))', ('$1a' + $tc + 'a'))
    $t = [regex]::Replace($t, ('(?<=(?<![\p{L}])(?:[\u00CE\u00EE]n|[Dd]in)\s)([Ff])at' + $ac + '(?![\p{L}])'), ('$1a' + $tc + $ac))
    $t = [regex]::Replace($t, ('(?<=(?<![\p{L}])(?:cei|cele|to\u021Bi|toate|cine)\s+de\s)([Ff])at' + $ac + '(?![\p{L}])'), ('$1a' + $tc + $ac))
    # tine / \u021Bine
    $t = [regex]::Replace($t, '(?<=(?<![\p{L}])(?:[\u00EE\u00CE]i|[\u00EE\u00CE]l|o|le|ne|v\u0103|te|m\u0103|[\u00EE\u00CE]\u0219i|se|[\u00EE\u00CE]\u021Bi|[\u00EE\u00CE]mi|vom|voi|va|vei|vor|pot|po\u021Bi|poate|putem|pute\u021Bi|a|mai)\s)tine(?![\p{L}])', ($tc + 'ine'))
    $t = [regex]::Replace($t, '(?<![\p{L}])([Tt])ine(?=\s+(?:cont|minte|seama|locul|pasul|gura|m\u00E2na|eviden\u021Ba|leg\u0103tura)(?![\p{L}]))', [System.Text.RegularExpressions.MatchEvaluator] { param($m) if ($m.Groups[1].Value -ceq 'T') { return ([string][char]0x021A + 'ine') }; return ([string][char]0x021B + 'ine') })
    $t = [regex]::Replace($t, '(?m)^([ \t]*-?[ \t]*)Tine(?=[\.!]?[ \t]*\r?$)', ('$1' + [string][char]0x021A + 'ine'))
    # -ent\u0103 / -ant\u0103 after de, la, o, alt\u0103, mic\u0103... and "Ce ...!"
    $t = [regex]::Replace($t, ('(?<=(?<![\p{L}])(?:de|la|o|alt\u0103|mic\u0103|mare|aceast\u0103|aceea\u0219i|cu|f\u0103r\u0103|prin|nicio|vreo|orice)\s)(\p{L}{2,}[ea]n)t' + $ac + '(?![\p{L}])'), [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            $nw = $m.Groups[1].Value + [string][char]0x021B + [string][char]0x0103
            if (-not [WordCheck]::Ready -or (Test-Word $nw)) { return $nw }
            return $m.Value
        })
    $t = [regex]::Replace($t, ('(?<=(?<![\p{L}])[Cc]e\s)(\p{L}{2,}[ea]n)t' + $ac + '(?=\s*(?:[!\?\.]|are|avea|ai|a\u021Bi)(?![\p{L}]))'), [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            $nw = $m.Groups[1].Value + [string][char]0x021B + [string][char]0x0103
            if (-not [WordCheck]::Ready -or (Test-Word $nw)) { return $nw }
            return $m.Value
        })
    # viata
    # [rc16: "in viata de dincolo", "in viata lui": the life of, with the article; "in viata." alone is alive]
    $t = [regex]::Replace($t, '(?<=(?<![\p{L}])[\u00EE\u00CE]n\s)viata(?=\s+(?:de|lui|ei|mea|ta|sa|noastr\u0103|voastr\u0103|lor|asta|aia|aceasta|cuiva|omului|real\u0103|pe)(?![\p{L}]))', ('via' + $tc + 'a'))
    $t = [regex]::Replace($t, '(?<=(?<![\p{L}])(?:o|[\u00EE\u00CE]n|de|f\u0103r\u0103)\s)viata(?![\p{L}])', ('via' + $tc + $ac))
    $t = [regex]::Replace($t, '(?<![\p{L}])([Vv])iata(?![\p{L}])', ('$1ia' + $tc + 'a'))
    return $t
}

# 1.2.1-rc10: the word base is loaded for each track whose language has one [see core.ps1]
$script:OcrWordBase = $false

# 1.2.1-rc6: the fixes learned from earlier reads of this language against reference SRTs [Settings: "Use
# learned OCR fixes"]: a word read wrong in two films or more and never right as read. Case-sensitive.
$script:OcrLearned = $null
function Read-OcrLearned([string]$lang) {
    $h = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)
    $f = Join-Path (Get-OcrDbDir $lang) 'fixes.tsv'
    if (-not (Test-Path -LiteralPath $f)) { return $h }
    foreach ($ln in [System.IO.File]::ReadAllLines($f, $Utf8)) {
        if ($ln.StartsWith('#')) { continue }
        $c = $ln.Split("`t")
        $nf = 2; if ($c.Count -ge 3 -and $c[2] -match '^\d+$') { $nf = [int]$c[2] }
        if ($c.Count -ge 2 -and $c[0] -ne '' -and $c[1] -ne '' -and $c[0] -cne $c[1]) { $h[$c[0]] = @($c[1], $nf) }
    }
    return $h
}

# rc11, Romanian: misreads the dictionary settles, word by word
#   - an i read as \u00EE inside a word ["\u0219t\u00EE\u00EE" -> "\u0219tii", "N\u00EEmen\u00EEl" -> "Nimenil"]: Romanian writes \u00EE
#     there only after a prefix [ne\u00EEn..., re\u00EEn...], so only a word that is not one changes
#   - rn read for m ["rernea" -> "remea"]; a lone letter in front joined back ["v rernea" -> "vremea"]
#   - "\u00EEn" stuck to the next word ["\u00EEnviata" -> "\u00EEn viata"]
#   - an ! read as l at the end of a word, at the end of the line or before a new sentence ["Dal" -> "Da!",
#     "Nickl Prinde-l!" -> "Nick! Prinde-l!"], when only the word without the l is a word [a name of the
#     film counts; a word the film itself writes with the l stays: "Raul"]
function Repair-RoInk([string]$t) {
    $isW = { param($w) ((Test-Word $w) -or ($null -ne $script:OcrNames -and $script:OcrNames.ContainsKey($w.ToLowerInvariant()))) }
    $iC = [string][char]0x00EE; $iCh = [char]0x00EE
    foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])\p{L}{3,}(?![\p{L}])') | Sort-Object Index -Descending)) {
        $w = $m.Value
        if ($w.Substring(1).IndexOf($iCh) -lt 0 -or (& $isW $w)) { continue }
        $c = $w.Substring(0, 1) + $w.Substring(1).Replace($iC, 'i')
        $ok = (& $isW $c)
        if (-not $ok -and $c -cmatch 'l$') { $ok = (& $isW $c.Substring(0, $c.Length - 1)) }
        if ($ok) { $t = $t.Substring(0, $m.Index) + $c + $t.Substring($m.Index + $m.Length) }
    }
    $rn = { param($w) $r = @(); $q = $w.IndexOf('rn', [System.StringComparison]::Ordinal); while ($q -ge 0) { $r += ($w.Substring(0, $q) + 'm' + $w.Substring($q + 2)); $q = $w.IndexOf('rn', $q + 1, [System.StringComparison]::Ordinal) }; if ($r.Count -gt 1) { $r += $w.Replace('rn', 'm') }; return , $r }
    foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])\p{L}*rn\p{L}*(?![\p{L}])') | Sort-Object Index -Descending)) {
        $w = $m.Value
        if (& $isW $w) { continue }
        $start = $m.Index; $c = $null
        foreach ($cand in (& $rn $w)) { if (& $isW $cand) { $c = $cand; break } }
        if ($null -eq $c) {
            $lm = [regex]::Match($t.Substring(0, $m.Index), '(?<![\p{L}\-])([b-df-hj-np-tv-z]) $')
            if ($lm.Success) { foreach ($cand in (& $rn ($lm.Groups[1].Value + $w))) { if (& $isW $cand) { $c = $cand; $start = $lm.Index; break } } }
        }
        if ($null -ne $c) { $t = $t.Substring(0, $start) + $c + $t.Substring($m.Index + $m.Length) }
    }
    foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])([\u00EE\u00CE]n)(\p{Ll}{3,})(?![\p{L}])') | Sort-Object Index -Descending)) {
        if (& $isW $m.Value) { continue }
        $rest = $m.Groups[2].Value
        if (Test-Word $rest) { $t = $t.Substring(0, $m.Index) + $m.Groups[1].Value + ' ' + $rest + $t.Substring($m.Index + $m.Length) }
    }
    # [rc12: calls and answers even where the letters with the l are a word too ["Dal", "Ba dal": "dal"]; a
    # capitalised word the film writes elsewhere counts as a name ["Nickyl." -> "Nicky!": "Nicky, am spus"]]
    $calls = @('da', 'nu', 'hai', 'haide', 'gata', 'stai', 'ura', 'vai', 'bravo', 'aha', 'uite', 'fugi', 'vino', 'drace', 'doamne', 'mersi', 'ajutor')
    foreach ($m in @([regex]::Matches($t, '(?<![\p{L}])(\p{L}{2,})l\.?(?=[ \t]*$|[ \t]+\p{Lu})') | Sort-Object Index -Descending)) {
        $base = $m.Groups[1].Value; $wl = $base + 'l'
        $bk = $base.ToLowerInvariant()
        $nameLike = ($base -cmatch '^\p{Lu}\p{Ll}+$' -and $null -ne $script:OcrFreq -and [int]$script:OcrFreq[$bk] -ge 1)
        if ($calls -notcontains $bk -and ((& $isW $wl) -or -not ((& $isW $base) -or $nameLike))) { continue }
        if ($null -ne $script:OcrFreq) { $fl = [int]$script:OcrFreq[$wl.ToLowerInvariant()]; if ($fl -ge 2 -and $fl -ge [int]$script:OcrFreq[$base.ToLowerInvariant()]) { continue } }
        if ($script:OcrWordBase -and [RazWordBase]::Uni($wl) -ge 2) { continue }
        $t = $t.Substring(0, $m.Index) + $base + '!' + $t.Substring($m.Index + $m.Length)
    }
    return $t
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
        if ($pre -eq 'ro') {
            # 1.2.1, Romanian: "la" read as "Ia" after any word in small letters ["ajung Ia zece", "venit Ia
            # Kingsman"]; inside a sentence the verb "ia" is never read with a capital
            $t = [regex]::Replace($t, '(?<=\p{Ll}[,;]? )Ia(?![\p{L}])', 'la')
            # rc4: also at the start of a line that carries on the line above ["De ce ai renun\u021Bat / Ia infanteria
            # marin\u0103?"]; "Ia-i" stays the verb
            $t = [regex]::Replace($t, '(?<=\p{Ll}[,;]?[ \t]*\r?\n[ \t]*)Ia(?![\p{L}\-])', 'la')
            # rc5: and after a capital or a number ["E Ia 20 Ia sut\u0103" -> "E la 20 la sut\u0103"]
            $t = [regex]::Replace($t, '(?<=[\p{Lu}\p{N}] )Ia(?![\p{L}\-])', 'la')
            # rc8: a lone l or I at the end of a line is the ! ["Drace I", "Calc-o l.", "Rufus I", "noua er\u0103 I."];
            # Romanian has no such word. A king's numeral stays ["Carol I"].
            $t = [regex]::Replace($t, '(?m)(?<=(?<![\p{L}])(\p{L}[\p{L}\-]*)) [lI]\.?(?=[ \t]*\r?$)', [System.Text.RegularExpressions.MatchEvaluator] {
                    param($m)
                    if ($m.Groups[1].Value -match '^(Partea|Capitolul|Actul|Volumul|Episodul|Sezonul|Clasa|Liga|Divizia|Faza|Etapa|Nivelul|Carol|Ferdinand|Mihai|Ludovic|Napoleon|Henric|Iacob|Petru|Wilhelm|Francisc|George|Elisabeta|Elizabeth|Richard|Edward|Ioan|Papa|Regele|Regina|Ecaterina|Alexandru|Nicolae|Constantin)$') { return $m.Value }
                    return '!'
                })
            # rc8: a lone Q at the end of a line is the ? ["Arthur Q", "A\u0219a Q"]; "Bravo 1." is "Bravo!"
            $t = [regex]::Replace($t, '(?m)(?<=\p{L}) Q(?=[ \t]*\r?$)', '?')
            $t = [regex]::Replace($t, '(?m)(?<=(?<![\p{L}])(?:Bravo|Ura|Haide|Hai|Drace|Doamne|Gata|Stai|Ajutor|Vino|Fugi|Mam\u0103|Nu|Da)) 1\.?(?=[ \t]*\r?$)', '!')
            # rc9: "=" at the start of a line is the dialogue dash ["=Juri?"]; the AI's full-width marks are plain
            # ones ["La naiba\uFF01"]
            $t = [regex]::Replace($t, '(?m)^([ \t]*)=[ \t]*(?=\p{L})', '$1- ')
            $t = $t.Replace([string][char]0xFF01, '!').Replace([string][char]0xFF1F, '?').Replace([string][char]0xFF0C, ',').Replace([string][char]0xFF0E, '.').Replace([string][char]0xFF1A, ':').Replace([string][char]0xFF1B, ';')
            # rc8: a space after a comma between words ["Hai,\u021B\u0103rane" -> "Hai, \u021B\u0103rane"]
            $t = [regex]::Replace($t, '(?<=\p{L}),(?=\p{L})', ', ')
            # rc8: "ti" before -e, -a... and after a hyphen is "\u021Bi" ["Ti\u2014e fric\u0103" -> "\u021Ai-e", "ia-ti", "s\u0103-ti"];
            # a dash between two letters is a hyphen there
            $t = [regex]::Replace($t, '(?<=(?<![\p{L}])[TtSs]i)[\u2013\u2014](?=\p{L})', '-')
            $t = [regex]::Replace($t, '(?<![\p{L}])T(?=i-(?:e|a|am|ai|au|ar|a\u0219|a\u021Bi|o|l|i)(?![\p{L}]))', [string][char]0x021A)
            $t = [regex]::Replace($t, '(?<![\p{L}])t(?=i-(?:e|a|am|ai|au|ar|a\u0219|a\u021Bi|o|l|i)(?![\p{L}]))', [string][char]0x021B)
            $t = [regex]::Replace($t, '(?<=\p{L}-)ti(?![\p{L}])', ([string][char]0x021B + 'i'))
            # and a word starting with l read as I inside a sentence, when only the l makes a word and it is
            # not a name of this film
            if ([WordCheck]::Ready) {
                foreach ($m in @([regex]::Matches($t, '(?<=\p{Ll}[,;]? )I(\p{Ll}{2,})(?![\p{L}])') | Sort-Object Index -Descending)) {
                    $rest = $m.Groups[1].Value
                    if ($null -ne $script:OcrNames -and $script:OcrNames.ContainsKey(('i' + $rest))) { continue }
                    if ((Test-Word ('l' + $rest)) -and -not (Test-Word ('I' + $rest))) { $t = $t.Substring(0, $m.Index) + 'l' + $rest + $t.Substring($m.Index + $m.Length) }
                }
            }
            # rc16: a space before the hyphen of a short pronoun ["de a -ti petrece" -> "de a-ti"]
            $t = [regex]::Replace($t, '(?<=\p{L}) -(?=(?:ti|\u021Bi|mi|i|l|o|si|\u0219i|ne|v\u0103|le|s|n|m)(?![\p{L}]))', '-')
            # rc16: a small i-circumflex read as the capital at the start of a word inside a sentence ["se
            # \u00CEmbr\u0103cau", "Alte \u00CEntreb\u0103ri?", "Te \u00CEndoie\u0219ti"]; a title stays ["Odihni\u021Bi-v\u0103 \u00CEn Pace": the
            # next word has a capital too]
            $t = [regex]::Replace($t, '(?<=\p{Ll}[,;]? )\u00CE(?=\p{Ll}+(?![\p{L}])(?! \p{Lu}))', [string][char]0x00EE)
            # rc11: a capital I joined by a hyphen inside a sentence is the l ["Nu I-am", "care I-ar"]
            $t = [regex]::Replace($t, '(?<=\p{Ll}[,;]? )I-(?=\p{Ll})', 'l-')
            # rc11: "a doilea" is "al doilea" ["a doua" stays]
            $t = [regex]::Replace($t, '(?<![\p{L}])([Aa])(?= (?:doilea|treilea|patrulea|cincilea|\u0219aselea|\u0219aptelea|optulea|nou\u0103lea|zecelea)(?![\p{L}]))', '$1l')
            if ([WordCheck]::Ready) { $t = Repair-RoInk $t }
        }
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
    # rc8, Romanian: comma-accents the dictionary does not ask for [see Repair-RoAccents]
    if ($pre -eq 'ro') {
        $t1 = $txt
        # rc16, Romanian: a quote opened with ' and closed with " [on this line or the next] is a double quote
        # ["'Aurul pe care l-au adus / ofi\u021Berii Pulsipher \u0219i Walker""]; the only ' of the subtitle
        if ($pre -eq 'ro' -and $txt -match "^\s*(-\s*)?'\p{L}" -and $txt.IndexOf('"') -gt 0 -and ([regex]::Matches($txt, "['\u2019]")).Count -eq 1 -and ([regex]::Matches($txt, '"')).Count -eq 1) { $txt = [regex]::Replace($txt, "^(\s*(?:-\s*)?)'", '$1"') }
        $txt = Repair-RoAccents $txt
        Add-OcrTrace 'Romanian accents' $t1 $txt
    }
    # rc10: the word base of this language puts back accents real text writes in that place
    if ($script:OcrWordBase) {
        $t1 = $txt
        $txt = [RazWordBase]::Restore($txt)
        Add-OcrTrace 'word base' $t1 $txt
    }
    # rc6: the learned fixes, last [whole words, as the comparison with the reference cut them]
    if ($null -ne $script:OcrLearned -and $script:OcrLearned.Count -gt 0) {
        $t1 = $txt
        $lf = $script:OcrLearned
        # a fix of a word the dictionary knows [another form of a real word: "tradi\u021Bie" for "tradi\u021Biei"] needs three
        # films; a word that is no word needs two
        $ev = [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            $fx = $lf[$m.Value]
            if ($null -eq $fx) { return $m.Value }
            if ([int]$fx[1] -lt 3 -and [WordCheck]::Ready -and (Test-Word $m.Value)) { return $m.Value }
            return [string]$fx[0]
        }
        $txt = [regex]::Replace($txt, "(?<![\p{L}\p{N}])[\p{L}\p{N}][\p{L}\p{N}'\u2019]*", $ev)
        Add-OcrTrace 'learned fixes' $t1 $txt
    }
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
# rc13, Romanian: a word's accents against the ink. Windows OCR often reads t-comma as t, a-breve as a and
# i-circumflex as i, though the mark is there in the picture. Each letter of the word is paired with its own
# piece of ink [only when the word has as many letter pieces as letters]; a comma under a t or s, a breve or
# circumflex over an a, a circumflex over an i puts the accent in. Accents are only put in [one the picture
# does not show is never taken out], and only when the word that makes is a real word ["fata" -> "fa\u021Ba"
# when the comma is there]. Slanted rows are left as read.
function Repair-InkAccents($ev, [int]$y0, [int]$y1, $w) {
    $t = [string]$w.T
    if ($t -notmatch '\p{L}' -or $t -match '\d') { return $t }
    $lm = $null
    try { $lm = [int[]][PgsReader]::LetterMarks($ev, $y0, $y1, [int][math]::Floor([double]$w.X0) - 2, [int][math]::Ceiling([double]$w.X1) + 2, [double]$w.X0 - 0.5, [double]$w.X1 + 0.5) } catch { return $t }
    $n = [int]($lm.Length / 7)
    $pos = @(); for ($i = 0; $i -lt $t.Length; $i++) { if ([char]::IsLetter($t[$i])) { $pos += $i } }
    if ($n -eq 0 -or $pos.Count -ne $n) { return $t }
    # [the letters as plain strings: a hashtable would not tell t from T]
    $uF = 'tTsS'; $uT = [string][char]0x021B + [char]0x021A + [char]0x0219 + [char]0x0218
    $bF = 'aA' + [char]0x00E2 + [char]0x00C2; $bT = [string][char]0x0103 + [char]0x0102 + [char]0x0103 + [char]0x0102
    $rF = 'aA' + [char]0x0103 + [char]0x0102 + 'iI'; $rT = [string][char]0x00E2 + [char]0x00C2 + [char]0x00E2 + [char]0x00C2 + [char]0x00EE + [char]0x00CE
    $ch = $t.ToCharArray(); $changed = $false
    for ($q = 0; $q -lt $n; $q++) {
        $c = $ch[$pos[$q]]; $ov = [int]$lm[$q * 7 + 4]; $un = [int]$lm[$q * 7 + 5]
        $ix = -1; $to = ''
        if ($un -eq 1) { $ix = $uF.IndexOf($c); $to = $uT }
        elseif ($ov -eq 2) { $ix = $bF.IndexOf($c); $to = $bT }
        elseif ($ov -eq 3) { $ix = $rF.IndexOf($c); $to = $rT }
        if ($ix -ge 0) { $ch[$pos[$q]] = $to[$ix]; $changed = $true }
    }
    if (-not $changed) { return $t }
    $nt = -join $ch
    # every changed piece [between hyphens] a real word ["s\u0103-\u021Bi": "\u021Bi" is a short word]
    $op = @(([regex]::Matches($t, '\p{L}+')) | ForEach-Object { $_.Value }); $np = @(([regex]::Matches($nt, '\p{L}+')) | ForEach-Object { $_.Value })
    if ($op.Count -ne $np.Count) { return $t }
    for ($q = 0; $q -lt $np.Count; $q++) {
        if ($np[$q] -ceq $op[$q]) { continue }
        if ($np[$q].Length -le 2) { if (-not (Test-ShortWord $np[$q])) { return $t } }
        elseif (-not (Test-Word $np[$q])) { return $t }
    }
    return $nt
}

function Read-Subtitle($engine, $ev, [string]$png, [double]$maxDim) {
    $sc = Get-OcrScale $ev 2.0 $maxDim
    [PgsReader]::SavePng($ev, $png, $sc)
    $raw = @(Read-WinOcrRaw $engine $png)
    Remove-Quiet $png
    $words = @(Convert-OcrWords $raw $sc 0 0)
    $bands = [PgsReader]::Bands($ev)
    $nb = [int]($bands.Length / 2)
    $res = @{ Lines = @($raw | ForEach-Object { [string]$_.Text }); Rows = $nb; InkCols = 0; RowH = 0.0; Uncovered = 0.0; Reread = 0; Italic = 0; Marks = 0; Specks = 0; Gaps = @(); Alt = @(); HasAlt = $false; WordFix = 0; InkFix = 0 }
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
        # 5. rc13, Romanian: the accents against the ink [see Repair-InkAccents]
        if ($script:OcrInk -and $script:OcrLang -eq 'ro' -and $ready -and $slant -le 0) {
            foreach ($w in $rows[$b]) {
                if ([bool]$w.Mark) { continue }
                $nt = Repair-InkAccents $ev $y0 $y1 $w
                if ($nt -cne [string]$w.T) { $w.T = $nt; $res.InkFix++ }
            }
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
function Start-AiOcr([string]$logDir, $tier, $heavy = $null) {
    $p = Get-AiOcrPaths
    if ($null -ne $heavy) { $p = $heavy }
    elseif (-not (Test-AiOcrReady)) { return 'not installed [Setup > AI OCR]' }
    $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $port = ([System.Net.IPEndPoint]$l.LocalEndpoint).Port; $l.Stop()
    $log = Join-Path $logDir 'ai_server.log'
    if ($null -ne $heavy) { $log = Join-Path $logDir 'ai_heavy.log' }
    # flash attention stays off: GLM-OCR does not run with it on in llama.cpp yet
    $argv = @('-m', $p.Model, '--mmproj', $p.Proj, '--host', '127.0.0.1', '--port', [string]$port, '-c', [string]$tier.Ctx, '-ngl', [string]$tier.Ngl, '-fa', 'off', '-np', [string]$tier.Slots, '--log-file', $log)
    if ($null -ne $heavy) { $argv = @('-m', $p.Model, '--mmproj', $p.Proj, '--host', '127.0.0.1', '--port', [string]$port, '-c', [string]$tier.Ctx, '-ngl', [string]$tier.Ngl, '-np', [string]$tier.Slots, '--log-file', $log) }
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
            $prompt = 'Text Recognition:'; if ($null -ne $tier.Prompt) { $prompt = [string]$tier.Prompt }
            return @{ Proc = $proc; Port = $port; Client = $client; Slots = [int]$tier.Slots; All = [bool]$tier.All; Prompt = $prompt }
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

# rc13: the heavier AI [Qwen3-VL 8B or 4B]: one or two reads at once, on the graphics card only [on the CPU
# it would take minutes a line]. @{ Slots; Ctx; Ngl; Prompt; Note } or a reason
function Get-AiHeavyTier([string]$langName) {
    $p = Get-AiHeavyPaths
    if ($p.Model -eq '') { return 'not downloaded [Setup > Heavier AI]' }
    $gb = Get-GpuMemGB
    $need = 5.0; if ($p.Name -match '8B') { $need = 7.5 }
    if ($gb -lt $need) { return ('{0} needs {1} GB of graphics memory, this PC has {2} GB' -f $p.Name, $need, $gb) }
    $slots = 1; if ($gb -ge $need + 4) { $slots = 2 }
    $ln = 'its own language'; if ($langName -ne '') { $ln = $langName }
    $prompt = 'This is one subtitle from a film, in ' + $ln + '. Write exactly the text in the picture, line by line, with every letter, accent, diacritic and punctuation mark as shown. Do not translate, correct, explain or add anything.'
    return @{ Slots = $slots; Ctx = 4096 * $slots; Ngl = 99; All = $false; Prompt = $prompt; Note = ('{0}, {1} GB graphics memory, {2} at once' -f $p.Name, $gb, $slots); Paths = $p }
}

# rc13: Tesseract over many pictures at once [a list file each, a few at a time]: their lines, in order
# [an empty list where it read nothing]. One page each: Tesseract puts a form feed after every page.
function Read-TessBatch([string[]]$pngs, [string]$tl, [string]$dataDir, [string]$dir, [string]$tag) {
    $res = New-Object 'object[]' $pngs.Count
    if ($pngs.Count -eq 0) { return , $res }
    $exe = (Get-TessPaths).Exe
    $jobs = [math]::Max(1, [math]::Min(4, [int]([Environment]::ProcessorCount / 2)))
    $per = [int][math]::Ceiling($pngs.Count / [double]$jobs)
    $procs = @()
    for ($j = 0; $j -lt $jobs; $j++) {
        $a = $j * $per; if ($a -ge $pngs.Count) { break }
        $b = [math]::Min($pngs.Count, $a + $per) - 1
        $list = Join-Path $dir ('tess_' + $tag + '_' + $j + '.lst'); $outBase = Join-Path $dir ('tess_' + $tag + '_' + $j)
        [System.IO.File]::WriteAllLines($list, [string[]]($pngs[$a..$b]), (New-Object System.Text.UTF8Encoding($false)))
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $exe
        $psi.Arguments = (@($list, $outBase, '-l', $tl, '--tessdata-dir', $dataDir, '--psm', '6', '--oem', '1') | ForEach-Object { Quote-Arg $_ }) -join ' '
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.RedirectStandardError = $true; $psi.RedirectStandardOutput = $true
        $psi.EnvironmentVariables['OMP_THREAD_LIMIT'] = '1'
        $pr = [System.Diagnostics.Process]::Start($psi)
        $procs += , @($pr, $a, $b, ($outBase + '.txt'), $list, $pr.StandardError.ReadToEndAsync(), $pr.StandardOutput.ReadToEndAsync())
    }
    foreach ($pp in $procs) {
        try { [void]$pp[0].WaitForExit(1800000) } catch { }
        if (Test-Path -LiteralPath $pp[3]) {
            $txt = [System.IO.File]::ReadAllText($pp[3], [System.Text.Encoding]::UTF8)
            $pages = $txt.Split([char]12)
            for ($q = 0; $q -le ([int]$pp[2] - [int]$pp[1]) -and $q -lt $pages.Count; $q++) {
                $res[[int]$pp[1] + $q] = @($pages[$q] -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
            }
        }
        Remove-Quiet $pp[3]; Remove-Quiet $pp[4]
    }
    return , $res
}

# rc13: the other readers' words, one by one, where they agree against ours. Each reader's text [the AI,
# Tesseract, the other AI; already fixed like ours] counts only when it has as many words as ours. A word
# changes when two readers say the same other word, or when ours is junk and one reader has a real word
# that is one or two letters off. The new word must be a real word or a name, of two letters or more, and
# never loses an accent of ours [the accents from the picture stay]; our "s-a", "l-am" stay.
function Merge-Votes([string]$ours, [string[]]$others) {
    $om = @([regex]::Matches($ours, "[\p{L}\p{N}][\p{L}\p{N}'\u2019]*"))
    if ($om.Count -eq 0) { return $ours }
    $vt = @()
    foreach ($v in $others) { if ([string]$v -eq '') { continue }; $tk = @(Get-OcrTokens ([string]$v)); if ($tk.Count -eq $om.Count) { $vt += , $tk } }
    if ($vt.Count -eq 0) { return $ours }
    $roAcc = '[\u0102\u0103\u00C2\u00E2\u00CE\u00EE\u0218\u0219\u021A\u021B]'
    $repl = @{}
    for ($i = 0; $i -lt $om.Count; $i++) {
        $o = [string]$om[$i].Value; $ol = $o.ToLowerInvariant()
        if ($o.Length -lt 2 -or $o -match '\d' -or (Test-RoKeptLetter $ours $om[$i])) { continue }
        $cnt = @{}; $form = @{}
        foreach ($tk in $vt) {
            $c = [string]$tk[$i]; $cl = $c.ToLowerInvariant()
            if ($cl -ceq $ol) { continue }
            $cnt[$cl] = 1 + [int]$cnt[$cl]; $form[$cl] = $c
        }
        $best = ''; $bn = 0
        foreach ($kk in @($cnt.Keys)) { if ([int]$cnt[$kk] -gt $bn) { $bn = [int]$cnt[$kk]; $best = [string]$kk } }
        if ($best -eq '') { continue }
        $c = [string]$form[$best]
        if ($c.Length -lt 2 -or $c -match '\d' -or -not (Test-OcrGood $c)) { continue }
        # rc14: our I and their l at the start [the readers share that slip]: "Ia" and "la", both real words,
        # are left to the Ia rules [the verb "Ia-o", "Ia loc" stays]; a word that is only one of them changes
        # ["Ioc" -> "loc"], in small letters inside a sentence
        $ilCase = ''
        $r1 = ''; if ($o.Length -ge 2 -and $o.Length -eq $c.Length) { $r1 = $o.Substring(1).ToLowerInvariant() }
        if ($r1 -ne '' -and $r1 -ceq $c.Substring(1).ToLowerInvariant() -and ((('Ii'.IndexOf($o[0]) -ge 0) -and ('lL'.IndexOf($c[0]) -ge 0)) -or (('lL'.IndexOf($o[0]) -ge 0) -and ('Ii'.IndexOf($c[0]) -ge 0)))) {
            if ((Test-Word ('i' + $r1)) -and (Test-Word ('l' + $r1))) { continue }
            if ($o[0] -ceq 'I' -and 'lL'.IndexOf($c[0]) -ge 0) {
                $pre0 = $ours.Substring(0, $om[$i].Index)
                $ilCase = 'l'; if ($pre0 -match '(^|\n)\s*(-\s*)?$' -or $pre0 -match '[\.!\?\u2026]["\u201D]?\s+$') { $ilCase = 'L' }
            }
        }
        if ($script:OcrLang -eq 'ro') { if ([regex]::Matches($c, $roAcc).Count -lt [regex]::Matches($o, $roAcc).Count) { continue } }
        elseif ((Get-NonAscii $c) -lt (Get-NonAscii $o)) { continue }
        $ok = ($bn -ge 2)
        if (-not $ok -and (Test-OcrJunk $o)) {
            $ob = (Remove-Accents $o).ToLowerInvariant(); $cb = (Remove-Accents $c).ToLowerInvariant()
            $ok = ([PgsReader]::Lev($ob, $cb) -le [math]::Max(1, [math]::Floor($ob.Length / 3)))
        }
        if (-not $ok) { continue }
        if ($ilCase -ne '') { $c = $ilCase + $c.Substring(1) }
        # [rc17: the readers' "I've", "I'm", "I'll" keep the capital I, whatever our "live" had]
        elseif ($c -cmatch "^I['\u2019]") { }
        elseif ($o -cmatch '^\p{Lu}+$' -and $o.Length -ge 2) { $c = $c.ToUpperInvariant() }
        elseif ($o -cmatch '^\p{Lu}') { $c = $c.Substring(0, 1).ToUpperInvariant() + $c.Substring(1) }
        elseif ($o -cmatch '^\p{Ll}') { $c = $c.Substring(0, 1).ToLowerInvariant() + $c.Substring(1) }
        if ($c -cne $o) { $repl[$i] = $c }
    }
    if ($repl.Count -eq 0) { return $ours }
    $sb = New-Object System.Text.StringBuilder
    $last = 0
    for ($i = 0; $i -lt $om.Count; $i++) {
        [void]$sb.Append($ours.Substring($last, $om[$i].Index - $last))
        if ($repl.ContainsKey($i)) { [void]$sb.Append([string]$repl[$i]) } else { [void]$sb.Append($om[$i].Value) }
        $last = $om[$i].Index + $om[$i].Length
    }
    [void]$sb.Append($ours.Substring($last))
    return $sb.ToString()
}

# rc13: a read sent to the AI without waiting for it [the Windows OCR goes on meanwhile]
function Send-AiOcr($ai, [string]$png) {
    $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($png))
    $prompt = 'Text Recognition:'; if ($null -ne $ai.Prompt) { $prompt = [string]$ai.Prompt }
    $pj = $prompt.Replace('\', '\\').Replace('"', '\"')
    $body = '{"messages":[{"role":"user","content":[{"type":"image_url","image_url":{"url":"data:image/png;base64,' + $b64 + '"}},{"type":"text","text":"' + $pj + '"}]}],"temperature":0,"max_tokens":200,"stream":false}'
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

# 1.2.1: Romanian's own one- and two-letter words [only on Romanian tracks; the English list above stays as
# it is]. Without them "nu", "ce", "la" counted as junk to the AI check.
$OcrShortWordsRo = @('al', 'am', 'ai', 'au', 'ar', 'cu', 'da', 'de', 'ea', 'ei', 'el', 'eu', 'fi', 'ia', 'la', 'le', 'li', 'ma', 'mi', 'ne', 'ni', 'nu', 'or', 'pe', 'te', 'tu', 'un', 'va', 'ok', 'oh', 'ah', 'uf', 'na', 'hm', 'ha', 'mm', 'aa', 'ce', 'ca', 'sa',
    ('a' + [char]0x0219), ('m' + [char]0x0103), ('s' + [char]0x0103), ('c' + [char]0x0103), ('v' + [char]0x0103), ([string][char]0x021B + 'i'), ([string][char]0x0219 + 'i'), ([string][char]0x00EE + 'i'), ([string][char]0x00EE + 'l'), ([string][char]0x00EE + 'n'))

# a two-letter word of the track's language [Romanian's own list on Romanian tracks, English otherwise]
function Test-ShortWord([string]$w) {
    if ($script:OcrLang -eq 'ro') { return ($OcrShortWordsRo -contains $w.ToLowerInvariant()) }
    return ($OcrShortWords -contains $w.ToLowerInvariant())
}

# rc2: longer Romanian small words that are never part of a name [for the title-case check]
$OcrSmallWordsRo = @('mai', 'dar', 'sau', 'iar', 'cum', 'nici', 'care', 'pentru', 'este', 'sunt', 'asta', 'acum', 'unde', 'cine', 'cand', ('dac' + [char]0x0103), ('c' + [char]0x00E2 + 'nd'), ([string][char]0x00EE + 'mi'), ([string][char]0x00EE + [char]0x021B + 'i'), ([string][char]0x00EE + [char]0x0219 + 'i'), ('pe' + [char]0x0219 + 'te'), ('cu' + [char]0x0219 + 'i'))

# rc11, Romanian: a single small letter joined by a hyphen is a real word ["s-a", "l-am", "Ce-i", "nu-l"], and
# so is a lone "i" before one ["Tu i l-ai dat", "i s-a"]: the AI may not change it ["s\u0103-a", "I-am", "\u00EEl
# l-ai"]. m is the word's regex match in text.
function Test-RoKeptLetter([string]$text, $m) {
    if ($script:OcrLang -ne 'ro' -or $null -eq $m -or $m.Length -ne 1 -or $m.Value -cnotmatch '^\p{Ll}$') { return $false }
    if ($m.Index -gt 0 -and $text[$m.Index - 1] -eq '-') { return $true }
    $e = $m.Index + 1
    if ($e -lt $text.Length -and $text[$e] -eq '-') { return $true }
    if ($m.Value -ceq 'i' -and [regex]::IsMatch($text.Substring($e), '^\s+\p{Ll}-')) { return $true }
    return $false
}

function Test-OcrJunk([string]$w) {
    if ($w -match '\d') { return $false }
    if ($script:OcrLang -eq 'ro') {
        if ($w.Length -eq 1) { return (@('a', 'e', 'o', 'A', 'E', 'O') -cnotcontains $w) }
        if ($w.Length -eq 2 -and $OcrShortWordsRo -notcontains $w.ToLowerInvariant()) { return $true }
    }
    elseif ($w.Length -eq 1) { return (@('a', 'I', 'O', 'A') -cnotcontains $w) }
    # "nr", "ns": the dictionary knows them as abbreviations, a subtitle line almost never does
    elseif ($w.Length -eq 2 -and $OcrShortWords -notcontains $w.ToLowerInvariant()) { return $true }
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
    $om = @([regex]::Matches($o, "[\p{L}\p{N}][\p{L}\p{N}'\u2019]*"))
    $spans = Get-TokenDiff ([string[]]@($ot | ForEach-Object { $_.ToLowerInvariant() })) ([string[]]@($at | ForEach-Object { $_.ToLowerInvariant() }))
    if ($spans.Count -eq 0) { return $false }
    $altSet = @{}
    if ($null -ne $sr -and [string]$sr.AltText -ne '') { foreach ($w in (Get-OcrTokens ([string]$sr.AltText))) { $altSet[$w.ToLowerInvariant()] = 1 } }
    foreach ($sp in $spans) {
        $ours = @(); if ($sp[1] -gt $sp[0]) { $ours = @($ot[$sp[0]..($sp[1] - 1)]) }
        $theirs = @(); if ($sp[3] -gt $sp[2]) { $theirs = @($at[$sp[2]..($sp[3] - 1)]) }
        if ($theirs.Count -eq 0) { return $false }
        foreach ($w in $theirs) { if (-not (Test-OcrGood $w)) { return $false } }
        # rc11: not our "s-a", "l-am" [see Test-RoKeptLetter]
        for ($q = $sp[0]; $q -lt $sp[1] -and $q -lt $om.Count; $q++) { if (Test-RoKeptLetter $o $om[$q]) { return $false } }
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
    # rc17: an AI word with a digit among its letters that ours does not have ["DEADO" -> "DEAD0"]
    $ownT = @{}; foreach ($w0 in (Get-OcrTokens $o)) { $ownT[$w0.ToLowerInvariant()] = 1 }
    foreach ($w0 in (Get-OcrTokens $a)) {
        if (-not $ownT.ContainsKey($w0.ToLowerInvariant()) -and $w0 -match '\p{L}' -and $w0 -match '\d') { return @($false, ('digit in a word: "' + $w0 + '"')) }
    }
    # rc13: Tesseract, a reader of its own, says exactly what the AI says [and no accent of ours is lost]
    if ($null -ne $sr -and [string]$sr.TessText -ne '' -and $o -ne '' -and (& $norm ([string]$sr.TessText)) -ceq $a) {
        $lost = $false
        if ($script:OcrLang -eq 'ro') { $ra = '[\u0102\u0103\u00C2\u00E2\u00CE\u00EE\u0218\u0219\u021A\u021B]'; $lost = ([regex]::Matches($a, $ra).Count -lt [regex]::Matches($o, $ra).Count) }
        else { $lost = ((Get-NonAscii $a) -lt (Get-NonAscii $o)) }
        if (-not $lost -and @($a -split "`n").Count -eq @($o -split "`n").Count) { return @($true, 'Tesseract agrees') }
    }
    # rc17, the other languages [Romanian has its own check below]: an AI word that is not in ours must be a real
    # word, a name, or a word people say ["(FLUSHING)" -> "(FUSHING)" is refused; the dictionary passes any word in
    # capitals, so it is checked in small letters]
    if ($script:OcrLang -ne 'ro' -and [WordCheck]::Ready -and $o -ne '') {
        foreach ($w0 in (Get-OcrTokens $a)) {
            $lw0 = $w0.ToLowerInvariant().TrimEnd("'", [char]0x2019)
            if ($ownT.ContainsKey($w0.ToLowerInvariant()) -or $w0 -match '\d' -or $lw0.Length -lt 3) { continue }
            if ($OcrSlang -contains $lw0 -or ($null -ne $script:OcrNames -and $script:OcrNames.ContainsKey($lw0))) { continue }
            if ($w0 -cmatch '^\p{Lu}\p{Ll}+$') { continue }
            if (-not (Test-Word $lw0)) { return @($false, ('not a word: "' + $w0 + '"')) }
        }
    }
    if ($script:OcrLang -eq 'ro') {
        # rc3, Romanian: where ours read nothing the AI is not asked [on empty pictures it made up "Da."]
        if ($o -eq '') { return @($false, 'ours empty') }
        # rc8: a word the AI says twice that ours does not ["mereu s\u0103 s\u0103 s\u0103rut"]
        foreach ($dm in @([regex]::Matches($a, '(?i)(?<![\p{L}])(\p{L}+)\s+\1(?![\p{L}])'))) {
            if (-not [regex]::IsMatch($o, ('(?i)(?<![\p{L}])' + [regex]::Escape($dm.Groups[1].Value) + '\s+' + [regex]::Escape($dm.Groups[1].Value) + '(?![\p{L}])'))) { return @($false, ('doubled "' + $dm.Groups[1].Value + '"')) }
        }
        # rc8: one real word of ours [4 letters or more] made into another real word, not only accents
        # ["tradi\u021Biei" -> "tradi\u021Bie", "cartelele" -> "cartele", "orizontal\u0103" -> "oriental\u0103", "magazin" ->
        # "magazine"]: refused, unless our other read says the same as the AI; not when ours has stray marks
        # around the word ["Pariu/"]
        $agree = ([string]$sr.AltText -ne '' -and (& $norm ([string]$sr.AltText)) -ceq $a)
        if (-not $agree -and [WordCheck]::Ready -and $o -notmatch '[/\\|]') {
            $otk = @(Get-OcrTokens $o); $atk = @(Get-OcrTokens $a)
            if ($otk.Count -eq $atk.Count) {
                for ($q = 0; $q -lt $otk.Count; $q++) {
                    $u = [string]$otk[$q]; $v = [string]$atk[$q]
                    if ($u.ToLowerInvariant() -ceq $v.ToLowerInvariant() -or $u.Length -lt 4) { continue }
                    if ((Remove-Accents $u) -ceq (Remove-Accents $v)) { continue }
                    # [rc9: not an I read as l at the start ["Ias\u0103" -> "las\u0103": the AI sees the shape; Ie... is kept
                    # above], nor a word cut short with an apostrophe ["dracul" -> "dracu'"]]
                    if ($u.Length -eq $v.Length -and $u.Substring(1) -ceq $v.Substring(1) -and $u[0] -ceq 'I' -and ($v[0] -ceq 'l' -or $v[0] -ceq 'L')) { continue }
                    if ($u -match "['\u2019]" -or $v -match "['\u2019]") { continue }
                    if ((Test-Word $u) -and (Test-Word $v)) {
                        # rc11: the word base settles it: real text writes the AI's word often and ours [almost]
                        # never ["Haldei" -> "Haide", "Stal" -> "Stai", "sugeii" -> "suge\u021Bi"; "bunicel" and
                        # "poli\u021Bi\u0219tii" stay]
                        if ($script:OcrWordBase -and [RazWordBase]::Uni($u) -le 1 -and [RazWordBase]::Uni($v) -ge 10) { continue }
                        return @($false, ('real word changed: "' + $u + '" -> "' + $v + '"'))
                    }
                }
            }
        }
        # an AI word that is not in our read must be a real word in Romanian letters ["Violen\u00E7a",
        # "Intr\u0259", "Adica\u0103", "espectaculos"]
        $owList = @(Get-OcrTokens $o)
        $owSet = @{}; $owSwap = @{}
        # [rc5: only our small l at the start read by the AI as a capital I: a name]
        foreach ($ow0 in $owList) { $owSet[$ow0.ToLowerInvariant()] = 1; if ($ow0 -cmatch '^l\p{L}') { $owSwap['I' + $ow0.Substring(1)] = 1 } }
        foreach ($aw0 in (Get-OcrTokens $a)) {
            if ($owSet.ContainsKey($aw0.ToLowerInvariant())) { continue }
            # rc4: the same word with l and I swapped ["lggy" -> "Iggy": a name the dictionary does not know]
            if ($owSwap.ContainsKey($aw0)) { continue }
            # rc5: our capital I at the start read by the AI as l ["Ie\u0219i" -> "le\u0219i", "Le\u0219i"]. rc6: refused only
            # when ours is a word and the AI's is not ["Ioc" -> "loc", "Iui" -> "lui", "D-Ie" -> "D-le" go through]
            if ($aw0 -match '^[lL]\p{L}' -and $owSet.ContainsKey('i' + $aw0.Substring(1).ToLowerInvariant())) {
                if ((Test-Word ('i' + $aw0.Substring(1).ToLowerInvariant())) -and -not (Test-Word $aw0.ToLowerInvariant())) { return @($false, ('I read as l: "' + $aw0 + '"')) }
                # rc7: our Ie... [Ieri, Ie\u0219i] stays [see Merge-AiWords]
                if ($aw0 -match '^[lL]e\p{L}') { return @($false, ('I read as l: "' + $aw0 + '"')) }
            }
            # rc4: a single letter joined by a hyphen [the pronouns "nu-l", "s-o", "i-a"]
            if ($aw0.Length -eq 1 -and [regex]::IsMatch($a, ('(?<![\p{L}])' + [regex]::Escape($aw0) + '-|-' + [regex]::Escape($aw0) + '(?![\p{L}])'))) {
                if ($aw0 -match '^[A-Za-z\u0103\u00E2\u00EE\u0219\u021B\u0102\u00C2\u00CE\u0218\u021A]$') { continue }
            }
            # rc4: our pieces joined, where one piece is not a word ["N\u0102U C EAL\u0102" -> "N\u0102UCEAL\u0102"]; two
            # real words stay apart ["un furtun", "tipul \u0103sta"]
            $joinOk = $false
            for ($s0 = 0; $s0 -lt $owList.Count -and -not $joinOk; $s0++) {
                $acc = ''; $bad = $false
                for ($s1 = $s0; $s1 -lt [math]::Min($owList.Count, $s0 + 4); $s1++) {
                    $pc = [string]$owList[$s1]
                    $acc += $pc
                    if ((Test-OcrJunk $pc) -or -not (Test-Word $pc)) { $bad = $true }
                    if ($s1 -gt $s0 -and $bad -and $acc.ToLowerInvariant() -eq $aw0.ToLowerInvariant()) { $joinOk = $true; break }
                    if ($acc.Length -ge $aw0.Length) { break }
                }
            }
            if ($joinOk) { continue }
            if ($aw0 -match '[^A-Za-z0-9''\u2019\u0102\u0103\u00C2\u00E2\u00CE\u00EE\u0218\u0219\u021A\u021B]') { return @($false, ('letters Romanian does not use: "' + $aw0 + '"')) }
            if ($aw0 -match '[a\u0103][a\u0103]' -and $aw0 -match '\u0103') { return @($false, ('doubled letter: "' + $aw0 + '"')) }
            # [rc11: a word real text writes often is a word, names included]
            if ($script:OcrWordBase -and [RazWordBase]::Uni($aw0) -ge 10) { continue }
            if (Test-OcrJunk $aw0) { return @($false, ('not a word: "' + $aw0 + '"')) }
        }
    }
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
    # [rc8, Romanian: only its own accents count; ours may have letters it does not use ["Galan\u0105g", "McDonal\u010Fs"]]
    if ($script:OcrLang -eq 'ro') {
        $roAcc = '[\u0102\u0103\u00C2\u00E2\u00CE\u00EE\u0218\u0219\u021A\u021B\u015E\u015F\u0162\u0163]'
        if ([regex]::Matches($a, $roAcc).Count -lt [regex]::Matches($o, $roAcc).Count) { return @($false, 'accents lost') }
    }
    elseif ((Get-NonAscii $a) -lt (Get-NonAscii $o)) { return @($false, 'accents lost') }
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
        # rc11, Romanian: a word added next to the one it copies, which the AI also kept, is the same ink read
        # twice ["c\u0103 sunt" -> "c\u0103 s\u0103 sunt"]
        if ($script:OcrLang -eq 'ro') {
            $aw = @(Get-OcrWords $a)
            if ($aw.Count -gt $ow.Count) {
                for ($q = 0; $q -lt $aw.Count; $q++) {
                    if ($ow -contains $aw[$q]) { continue }
                    foreach ($nb in @(($q - 1), ($q + 1))) {
                        if ($nb -lt 0 -or $nb -ge $aw.Count -or $ow -notcontains $aw[$nb]) { continue }
                        if ([PgsReader]::Lev((Remove-Accents $aw[$q]), (Remove-Accents $aw[$nb])) -le 1) { return @($false, ('added "' + $aw[$q] + '"')) }
                    }
                }
            }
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

# 1.2.1, Romanian: the AI's changes taken word by word instead of the whole line. GLM-OCR often drops
# Romanian accents [s-comma, a-breve] and now and then garbles a short word ["sa\u0103", "ca \u0103"], which
# made the whole line wrong or refused. Each of our words is paired with the AI word that matches it
# without accents; then
#   - the same word with other accents: ours, unless only the AI's is a real word ["\u00EEntelegeti" ->
#     "\u00EEn\u021Belegeti"]
#   - another word: the AI's when it is a real word ["solului" -> "so\u021Bului"], ours when it is not
#   - an AI word with no partner: kept only when it is a real word [the stray "\u0103" goes]
#   - one of our words the AI left out: kept
# The result is checked by Test-AiText like any AI read.
function Remove-Accents([string]$s) {
    $d = $s.Normalize([System.Text.NormalizationForm]::FormD)
    return ([regex]::Replace($d, '\p{Mn}', '')).ToLowerInvariant()
}

# rc3, Romanian: "Ia" [the verb "take"] where a sentence starts stays as we read it; the AI reads it as "La"
# or "la" ["Ia banii \u0103\u0219tia", "Ia loc.", "Da. Ia s\u0103 vedem!", "Ia-i m\u00E2na"]. The words that start
# sentences are paired line by line, ours against the final text.
function Restore-RoIa([string]$ours, [string]$final) {
    if ($ours -notmatch '\bIa\b') { return $final }
    $ol = @($ours -split "`n"); $fl = @($final -split "`n")
    if ($ol.Count -ne $fl.Count) { return $final }
    $rx = '(?:^|[\.!\?\u2026]["\u201D]?\s+|^\s*-\s*)(\p{L}+)'
    for ($i = 0; $i -lt $fl.Count; $i++) {
        $om = @([regex]::Matches($ol[$i], $rx)); $fm = @([regex]::Matches($fl[$i], $rx))
        if ($om.Count -ne $fm.Count) { continue }
        # rc4: a line that carries on the one above does not start a sentence
        $carry = ($i -gt 0 -and $fl[$i - 1] -notmatch '[\.!\?\u2026:"\u201D\]\)]\s*$' -and $fl[$i] -notmatch '^\s*-')
        for ($k = $fm.Count - 1; $k -ge 0; $k--) {
            if ($carry -and $fm[$k].Index -eq 0) { continue }
            $og = $om[$k].Groups[1]; $fg = $fm[$k].Groups[1]
            if ($og.Value -ceq 'Ia' -and ($fg.Value -ceq 'La' -or $fg.Value -ceq 'la')) {
                $fl[$i] = $fl[$i].Substring(0, $fg.Index) + 'Ia' + $fl[$i].Substring($fg.Index + $fg.Length)
            }
        }
    }
    return ($fl -join "`n")
}

function Merge-AiWords([string]$ours, [string]$ai) {
    $om = @([regex]::Matches($ours, "[\p{L}\p{N}][\p{L}\p{N}'\u2019]*"))
    $at = @(Get-OcrTokens $ai)
    if ($om.Count -eq 0 -or $at.Count -eq 0) { return $ai }
    $ot = @($om | ForEach-Object { $_.Value })
    $spans = Get-TokenDiff ([string[]]@($ot | ForEach-Object { $_.ToLowerInvariant() })) ([string[]]@($at | ForEach-Object { $_.ToLowerInvariant() }))
    if ($spans.Count -eq 0) { return $ai }
    $repl = @{}; $ins = @{}; $drop = @{}
    $addIns = { param([int]$key, [string]$w) if (-not (Test-OcrJunk $w)) { if (-not $ins.ContainsKey($key)) { $ins[$key] = @() }; $ins[$key] += $w } }
    foreach ($sp in $spans) {
        $j = [int]$sp[2]
        # rc11: our words there are all junk and none is near an AI word: the AI's words take their place
        # ["v rernea" -> "vremea", "CLI" -> "cu"], instead of going in next to them
        if ($script:OcrLang -eq 'ro' -and [int]$sp[1] -gt [int]$sp[0] -and [int]$sp[3] -gt [int]$sp[2]) {
            $runA = @($at[[int]$sp[2]..([int]$sp[3] - 1)]); $runO = @($ot[[int]$sp[0]..([int]$sp[1] - 1)])
            $swap = $true
            for ($i = [int]$sp[0]; $i -lt [int]$sp[1] -and $swap; $i++) {
                if (-not (Test-OcrJunk $ot[$i]) -or (Test-RoKeptLetter $ours $om[$i])) { $swap = $false; break }
                $ob = (Remove-Accents $ot[$i]).ToLowerInvariant()
                foreach ($aw in $runA) { if ([PgsReader]::Lev((Remove-Accents $aw).ToLowerInvariant(), $ob) -le [math]::Max(1, [math]::Floor($ob.Length / 3))) { $swap = $false } }
            }
            if ($swap) { foreach ($aw in $runA) { if (-not (Test-OcrGood $aw)) { $swap = $false } } }
            if ($swap -and ($runA -join '').Length -gt [math]::Max(4, ($runO -join '').Length * 2 + 2)) { $swap = $false }
            if ($swap) {
                $repl[[int]$sp[0]] = ($runA -join ' ')
                for ($i = [int]$sp[0] + 1; $i -lt [int]$sp[1]; $i++) { $drop[$i] = 1 }
                continue
            }
        }
        for ($i = [int]$sp[0]; $i -lt [int]$sp[1]; $i++) {
            $o = $ot[$i]; $ob = Remove-Accents $o
            $hit = -1
            for ($k = $j; $k -lt [int]$sp[3]; $k++) {
                $ab = Remove-Accents $at[$k]
                if ($ab -eq $ob -or [PgsReader]::Lev($ab, $ob) -le [math]::Max(1, [math]::Floor($ob.Length / 3))) { $hit = $k; break }
            }
            if ($hit -lt 0) { continue }
            for ($k = $j; $k -lt $hit; $k++) { & $addIns $i $at[$k] }
            $a = $at[$hit]
            $pick = $o
            # rc11: our "s-a", "l-am" stay [see Test-RoKeptLetter]
            if (Test-RoKeptLetter $ours $om[$i]) { $j = $hit + 1; continue }
            if ((Remove-Accents $a) -eq $ob) {
                if ((Test-OcrJunk $o) -and -not (Test-OcrJunk $a)) { $pick = $a }
            }
            elseif (Test-OcrGood $a) { $pick = $a }
            # rc5, Romanian: our I read by the AI as l ["Ie\u0219i" -> "Le\u0219i"] only when the AI's word is a word and
            # ours is not
            $ilSwap = ($script:OcrLang -eq 'ro' -and $o.Length -ge 2 -and $a.Length -eq $o.Length -and $o.Substring(1) -eq $a.Substring(1))
            # [rc6: refused only when ours is a word and the AI's is not; "Ioc" -> "loc", "D-Ie" -> "D-le" go through]
            if ($ilSwap -and $o[0] -ceq 'I' -and ($a[0] -ceq 'l' -or $a[0] -ceq 'L')) {
                if ((Test-Word ('i' + $o.Substring(1))) -and -not (Test-Word $a.ToLowerInvariant())) { $pick = $o }
                # rc7: Romanian words that start with Ie [Ieri, Ie\u0219i, Iepure, Ierta\u021Bi] stay: the AI read "Ie\u0219i" as
                # "le\u0219i" though both read the capital the same; a lone "Ie" [D-Ie] is still the AI's to fix
                if ($o -cmatch '^Ie\p{L}') { $pick = $o }
            }
            if ($pick -cne $o) {
                # our capital stays [the case rules see the line as we read it]; rc5: but our small l read for
                # the AI's capital I is the capital ["lggy" -> "Iggy", not "iggy"]
                if ($ilSwap -and $o[0] -ceq 'l' -and $a[0] -ceq 'I') { }
                # rc11: our capital I read by the AI as l inside a sentence is the small l ["m\u0103 Ia\u0219i" -> "m\u0103
                # la\u0219i", not "L..."]
                elseif ($ilSwap -and $o[0] -ceq 'I' -and $a[0] -ceq 'l' -and [regex]::IsMatch($ours.Substring(0, $om[$i].Index), '\p{Ll}[,;]?\s+$')) { }
                elseif ($o -cmatch '^\p{Lu}') { $pick = $pick.Substring(0, 1).ToUpperInvariant() + $pick.Substring(1) }
                elseif ($o -cmatch '^\p{Ll}') { $pick = $pick.Substring(0, 1).ToLowerInvariant() + $pick.Substring(1) }
                $repl[$i] = $pick
            }
            $j = $hit + 1
        }
        for ($k = $j; $k -lt [int]$sp[3]; $k++) { & $addIns ([int]$sp[1]) $at[$k] }
    }
    if ($repl.Count -eq 0 -and $ins.Count -eq 0 -and $drop.Count -eq 0) { return $ours }
    $sb = New-Object System.Text.StringBuilder
    $last = 0
    for ($i = 0; $i -lt $om.Count; $i++) {
        $gap = $ours.Substring($last, $om[$i].Index - $last)
        if ($drop.ContainsKey($i)) {
            if ($gap.Trim() -ne '') { [void]$sb.Append($gap.Trim()) }
            $last = $om[$i].Index + $om[$i].Length
            continue
        }
        [void]$sb.Append($gap)
        if ($ins.ContainsKey($i)) { [void]$sb.Append((@($ins[$i]) -join ' ') + ' ') }
        if ($repl.ContainsKey($i)) { [void]$sb.Append([string]$repl[$i]) } else { [void]$sb.Append($om[$i].Value) }
        $last = $om[$i].Index + $om[$i].Length
    }
    if ($ins.ContainsKey($om.Count)) {
        [void]$sb.Append(' ' + (@($ins[$om.Count]) -join ' '))
    }
    [void]$sb.Append($ours.Substring($last))
    return $sb.ToString()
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
        # rc11, Romanian: our comma at the end of a line, where the AI ends the same word with nothing
        # ["potrivit, / la momentul"]
        if ($script:OcrLang -eq 'ro') {
            $oq = [regex]::Match($oc, '(\p{L}+),$'); $aq = [regex]::Match($ac, '(\p{L}+)$')
            if ($oq.Success -and $aq.Success -and $oq.Groups[1].Value -eq $aq.Groups[1].Value) { $a = $ac + ',' + $a.Substring($ac.Length); $ac = $ac + ',' }
        }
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

# rc15: the run's steps for the window [stage.txt in the work folder, one line a step; a step that goes on
# updates its own line: "Windows OCR: subtitle 120 of 1163"]
$script:OcrStage = $null
$script:OcrStageFile = ''
function Set-OcrStage([string]$key, [string]$text) {
    if ($null -eq $script:OcrStage -or $script:OcrStageFile -eq '') { return }
    $script:OcrStage[$key] = $text
    try { [System.IO.File]::WriteAllText($script:OcrStageFile, ((@($script:OcrStage.Values) -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false))) } catch { }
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
    $script:OcrInk = ($OcrInk -eq 1)
    $heavyRun = $null
    $script:OcrStage = [ordered]@{}
    $script:OcrStageFile = Join-Path $OcrDir 'stage.txt'
    $stamp = { (Get-Date).ToString('HH:mm:ss') + '  ' }
    try {
        Add-PgsType
        # 1. the image subtitles out of the film, all tracks in one pass [the test: the first 20 minutes]
        $ff = Get-Tool 'ffmpeg'
        $fa = @('-nostdin', '-y', '-v', 'error')
        if ($test) { $fa += @('-t', '1200') }
        $fa += @('-i', $Source)
        foreach ($t in $tracks) { $fa += @('-map', ('0:s:' + $t[0]), '-c', 'copy', '-f', 'sup', (Join-Path $OcrDir ('sub_' + $t[0] + '.sup'))) }
        Say ('  Copying {0} image subtitle track(s) out of the film...' -f $tracks.Count)
        Set-OcrStage 'copy' ((& $stamp) + 'Copying the picture subtitles out of the film...')
        $er = Invoke-Native $ff $fa
        Set-OcrStage 'copy' ((& $stamp) + 'Picture subtitles copied out of the film.')
        # 2. the AI reader, once for all tracks
        $aiNote = 'off'
        if ($OcrAi -eq 1) {
            $tier = Get-AiTier
            if ([int]$tier.Slots -le 0) { $aiNote = [string]$tier.Note }
            else {
                $r = Start-AiOcr $OcrDir $tier
                if ($r -is [hashtable]) { $ai = $r; $aiTier = $tier; $aiNote = 'on, ' + [string]$tier.Note } else { $aiNote = 'not used: ' + [string]$r }
            }
            Say ('  AI OCR [GLM-OCR]: ' + $aiNote)
            Set-OcrStage 'ai' ((& $stamp) + 'AI OCR [GLM-OCR]: ' + $aiNote)
        }
        $trackNo = 0
        foreach ($t in $tracks) {
            $trackNo++
            $k = $t[0]
            # rc13: the heavier AI took the graphics card for the track before: GLM-OCR comes back
            if ($null -ne $aiTier -and $null -eq $ai) { $r = Start-AiOcr $OcrDir $aiTier; if ($r -is [hashtable]) { $ai = $r } }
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
            $script:OcrLang = $pre
            # rc6: the learned fixes of this language, when they are switched on
            $script:OcrLearned = $null
            $learnNote = ''
            # rc10: the word base of this language
            $script:OcrWordBase = $false
            if ($OcrWords -eq 1) {
                try {
                    Add-CachedType 'RazWordBase' $WordBaseSource
                    $nwb = [RazWordBase]::Load((Get-OcrDbDir $t[1]))
                    if ($nwb -gt 0) { $script:OcrWordBase = $true }
                    $learnNote = (('Word base [from SRT files]: {0} words, {1} pairs. ' -f $nwb, [RazWordBase]::Pairs) + $learnNote).Trim()
                }
                catch { $script:OcrWordBase = $false }
            }
            if ($OcrFixes -eq 1) {
                try { $script:OcrLearned = Read-OcrLearned $t[1] } catch { $script:OcrLearned = $null }
                $nf = 0; if ($null -ne $script:OcrLearned) { $nf = $script:OcrLearned.Count }
                $learnNote = ($learnNote + ' ' + ('Learned fixes [from earlier reads against reference SRTs]: {0}.' -f $nf)).Trim()
            }
            $dict = Open-WordCheck ([string]$eng[1]) $pre
            $dictNote = 'no dictionary'; if ($dict -ne '') { $dictNote = 'dictionary ' + $dict }
            $max = 0; if ($test) { $max = 40 }
            $evs = [PgsReader]::Read($sup, $max)
            # Windows OCR takes pictures up to a size [MaxImageDimension]
            $maxDim = 2600
            try { $md = [int][Windows.Media.Ocr.OcrEngine]::MaxImageDimension; if ($md -gt 100) { $maxDim = $md } } catch { }
            Say ('  Track {0} [{1}]: reading {2} subtitles with Windows OCR [{3}, {4}]...' -f $k, $t[1], $evs.Count, $eng[1], $dictNote)
            $tp0 = ''; if ($tracks.Count -gt 1) { $tp0 = ('Track {0}: ' -f $k) }
            $notes = @()
            if ($script:OcrInk -and $pre -eq 'ro') { $notes += 'accents from the picture' }
            if ($script:OcrWordBase) { $notes += 'word base' }
            if ($null -ne $script:OcrLearned) { $notes += 'learned fixes' }
            $extra = ''; if ($notes.Count -gt 0) { $extra = ', ' + ($notes -join ', ') }
            Set-OcrStage ([string]$k + '.read') ((& $stamp) + $tp0 + ('Windows OCR [{0}, {1}{2}]: starting, {3} subtitles...' -f $eng[1], $dictNote, $extra, $evs.Count))
            $aiGot = 0
            # 3. every subtitle read [rows read again where ink was left out, the AI's second read]
            $raw = New-Object System.Collections.Generic.List[object]
            $i = 0; $reread = 0; $italic = 0; $marks = 0; $wordFix = 0; $inkFix = 0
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
                        try { $aiRes[[int]$f[0]] = @(Get-AiReply $f[1]); $aiGot++ } catch { }
                        Remove-Quiet $f[2]
                    }
                }
                $i++
                $png = Join-Path $OcrDir ('img_' + $k + '_' + $i + '.png')
                $sr = $null
                try { $sr = Read-Subtitle $eng[0] $ev $png $maxDim; $reread += [int]$sr.Reread; $italic += [int]$sr.Italic; $marks += [int]$sr.Marks; $wordFix += [int]$sr.WordFix; $inkFix += [int]$sr.InkFix }
                catch { $sr = @{ Lines = @(); Rows = 0; InkCols = 0; RowH = 0.0; Uncovered = 0.0; Reread = 0; Italic = 0; Marks = 0; Specks = 0; Gaps = @(); Alt = @(); HasAlt = $false; WordFix = 0 } }
                # [rc13: our read, the AI's, Tesseract's, the heavier AI's]
                $row = @($ev, $sr, $null, $null, $null)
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
                        try { $f[0][2] = @(Get-AiReply $f[1]); $aiGot++ } catch { }
                        Remove-Quiet $f[2]
                    }
                }
                if (($i % 10) -eq 0 -or $i -eq $evs.Count) {
                    try { [System.IO.File]::WriteAllText($progFile, ([string]$i + '|' + $evs.Count), $Utf8) } catch { }
                    Set-OcrStage ([string]$k + '.read') ((& $stamp) + $tp0 + ('Windows OCR [{0}, {1}{2}]: subtitle {3} of {4}' -f $eng[1], $dictNote, $extra, $i, $evs.Count))
                    if ($null -ne $ai) { $aiMode = 'only the lines our read is unsure of'; if ($aiAhead) { $aiMode = 'every line' }; Set-OcrStage ([string]$k + '.ai') ((& $stamp) + $tp0 + ('AI OCR [GLM-OCR, {0}]: {1} read' -f $aiMode, $aiGot)) }
                }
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
                    try { $aiRes[[int]$f[0]] = @(Get-AiReply $f[1]); $aiGot++ } catch { }
                    Remove-Quiet $f[2]
                    $aiDone = [int]$f[0] + 1
                    if (($aiDone % 10) -eq 0) { Set-OcrStage ([string]$k + '.ai') ((& $stamp) + $tp0 + ('AI OCR [GLM-OCR, every line]: {0} of {1} read' -f $aiGot, $evs.Count)) }
                    if (($aiDone % 20) -eq 0) { [Console]::Error.Write(("`r  Track {0}: AI {1} of {2}   " -f $k, $aiDone, $evs.Count)) }
                }
                for ($q = 0; $q -lt $raw.Count; $q++) { if ($null -ne $aiRes[$q]) { $raw[$q][2] = $aiRes[$q] } }
            }
            while ($flight.Count -gt 0) {
                $f = $flight.Dequeue()
                try { $f[0][2] = @(Get-AiReply $f[1]); $aiGot++ } catch { }
                Remove-Quiet $f[2]
            }
            Set-OcrStage ([string]$k + '.read') ((& $stamp) + $tp0 + ('Windows OCR [{0}, {1}{2}]: {3} subtitles read, {4} rows or pieces read a second time.' -f $eng[1], $dictNote, $extra, $evs.Count, $reread))
            if ($null -ne $ai) { Set-OcrStage ([string]$k + '.ai') ((& $stamp) + $tp0 + ('AI OCR [GLM-OCR]: {0} subtitles read.' -f $aiGot)) }
            # 3b. rc13: the subtitles in doubt [our read unsure or empty, or the AI read other words], read
            #     again by Tesseract and the heavier AI [each only when it is there and switched on]
            $tessNote = ''; $heavyNote = ''; $tessN = 0; $heavyN = 0
            $tl = ''; $tdir = ''
            if ($OcrTess -eq 1) {
                if (-not (Test-TessReady)) { $tessNote = 'not downloaded [Setup > Tesseract]' }
                else {
                    $tl = Get-TessLang $t[1]; if ($tl -eq '') { $tl = Get-TessLang $pre }
                    $tdir = Get-TessDataDir $tl
                    if ($tdir -eq '') { $tessNote = ('no Tesseract model for "{0}" [Setup > Tesseract downloads the common ones]' -f $t[1]) }
                }
            }
            $hvTier = $null
            if ($OcrHeavy -eq 1) {
                $hvTier = Get-AiHeavyTier (Get-LangName $t[1])
                if ($hvTier -isnot [hashtable]) { $heavyNote = 'not used: ' + [string]$hvTier; $hvTier = $null }
            }
            if ($OcrTess -eq 1 -and $tessNote -ne '') { Set-OcrStage ([string]$k + '.tess') ((& $stamp) + $tp0 + 'Tesseract: ' + $tessNote) }
            if ($OcrHeavy -eq 1 -and $heavyNote -ne '') { Set-OcrStage ([string]$k + '.heavy') ((& $stamp) + $tp0 + 'Heavier AI: ' + $heavyNote) }
            $doubt = @()
            if ($tdir -ne '' -or $null -ne $hvTier) {
                [Console]::Error.Write(("`r  Track {0}: finding the subtitles in doubt   " -f $k))
                Set-OcrStage ([string]$k + '.doubt') ((& $stamp) + $tp0 + 'Finding the subtitles in doubt [our read unsure, or the AI read other words]...')
                for ($q = 0; $q -lt $raw.Count; $q++) {
                    $x = $raw[$q]
                    $c0 = $null; try { $c0 = Repair-OcrText ([string[]]@($x[1].Lines)) $pre '' } catch { }
                    if ($null -eq $c0) { continue }
                    $d = ([bool]$c0[1] -or @($x[1].Lines).Count -eq 0 -or [double]$x[1].Uncovered -gt 0.03)
                    if (-not $d -and $null -ne $x[2] -and @($x[2]).Count -gt 0) {
                        $a0 = $null; try { $a0 = Repair-OcrText ([string[]]@($x[2])) $pre '' } catch { }
                        if ($null -ne $a0) { $d = ((([string]$a0[0]) -replace '[^\p{L}\p{N}]', '').ToLowerInvariant() -cne (([string]$c0[0]) -replace '[^\p{L}\p{N}]', '').ToLowerInvariant()) }
                    }
                    if ($d) { $doubt += $q }
                }
                Set-OcrStage ([string]$k + '.doubt') ((& $stamp) + $tp0 + ('Subtitles in doubt: {0} of {1}, read again below.' -f $doubt.Count, $raw.Count))
            }
            if ($tdir -ne '' -and $doubt.Count -gt 0) {
                [Console]::Error.Write(("`r  Track {0}: Tesseract, {1} subtitles   " -f $k, $doubt.Count))
                Set-OcrStage ([string]$k + '.tess') ((& $stamp) + $tp0 + ('Tesseract [{0}]: reading {1} subtitles on the CPU...' -f $tl, $doubt.Count))
                $tp = @()
                foreach ($q in $doubt) {
                    $f = Join-Path $OcrDir ('tess_' + $k + '_' + $q + '.png')
                    try { $tev = [PgsReader]::StraightRows($raw[$q][0]); [PgsReader]::SavePng($tev, $f, (Get-OcrScale $tev 1.5 $maxDim)) } catch { }
                    $tp += $f
                }
                $tr = $null
                try { $tr = Read-TessBatch ([string[]]$tp) $tl $tdir $OcrDir ([string]$k) } catch { $tessNote = 'did not run [' + (Clean-Text $_.Exception.Message) + ']' }
                if ($null -ne $tr) {
                    for ($q = 0; $q -lt $doubt.Count; $q++) { if ($null -ne $tr[$q]) { $raw[$doubt[$q]][3] = @($tr[$q]); $tessN++ } }
                    $tessNote = ('Tesseract [{0}]: read again {1} subtitles in doubt.' -f $tl, $tessN)
                }
                foreach ($f in $tp) { Remove-Quiet $f }
                $tn = $tessNote; if ($tn -notmatch '^Tesseract') { $tn = 'Tesseract: ' + $tn }
                Set-OcrStage ([string]$k + '.tess') ((& $stamp) + $tp0 + $tn)
            }
            if ($null -ne $hvTier -and $doubt.Count -gt 0) {
                [Console]::Error.Write(("`r  Track {0}: heavier AI, {1} subtitles   " -f $k, $doubt.Count))
                # the graphics card for the heavier AI alone
                Set-OcrStage ([string]$k + '.heavy') ((& $stamp) + $tp0 + ('Heavier AI [{0}]: loading the model on the graphics card...' -f [string]$hvTier.Paths.Name))
                if ($null -ne $ai) { Stop-AiOcr $ai; $ai = $null; Start-Sleep -Milliseconds 800 }
                $heavyRun = Start-AiOcr $OcrDir $hvTier $hvTier.Paths
                if ($heavyRun -is [hashtable]) {
                    $hq = New-Object System.Collections.Generic.Queue[object]
                    $qi = 0
                    while ($qi -lt $doubt.Count -or $hq.Count -gt 0) {
                        while ($qi -lt $doubt.Count -and $hq.Count -lt [int]$heavyRun.Slots) {
                            $q = $doubt[$qi]; $qi++
                            $f = Join-Path $OcrDir ('hv_' + $k + '_' + $q + '.png')
                            try { $hev = [PgsReader]::StraightRows($raw[$q][0]); [PgsReader]::SavePng($hev, $f, (Get-OcrScale $hev 1.5 $maxDim)); $hq.Enqueue(@($q, (Send-AiOcr $heavyRun $f), $f)) } catch { Remove-Quiet $f }
                        }
                        if ($hq.Count -eq 0) { break }
                        $hf = $hq.Dequeue()
                        try { $raw[[int]$hf[0]][4] = @(Get-AiReply $hf[1]); $heavyN++ } catch { }
                        Remove-Quiet $hf[2]
                        if (($heavyN % 10) -eq 0) { [Console]::Error.Write(("`r  Track {0}: heavier AI {1} of {2}   " -f $k, $heavyN, $doubt.Count)) }
                        if (($heavyN % 2) -eq 0) { Set-OcrStage ([string]$k + '.heavy') ((& $stamp) + $tp0 + ('Heavier AI [{0}]: {1} of {2} read' -f [string]$hvTier.Paths.Name, $heavyN, $doubt.Count)) }
                    }
                    $heavyNote = ('Heavier AI [{0}]: read again {1} subtitles in doubt.' -f [string]$hvTier.Note, $heavyN)
                }
                else { $heavyNote = 'not used: ' + [string]$heavyRun }
                Stop-AiOcr $heavyRun; $heavyRun = $null
                $hn = $heavyNote; if ($hn -notmatch '^Heavier') { $hn = 'Heavier AI: ' + $hn }
                Set-OcrStage ([string]$k + '.heavy') ((& $stamp) + $tp0 + $hn)
            }
            [Console]::Error.Write(("`r  Track {0}: fixing the text   " -f $k))
            Set-OcrStage ([string]$k + '.fix') ((& $stamp) + $tp0 + 'Fixing the text [the rules, the readers that agree, the AI check]...')
            $aiOn = ($null -ne $aiTier -or $heavyN -gt 0 -or $tessN -gt 0)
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
            $n = 0; $empty = 0; $unsure = 0; $aiUsed = 0; $aiNo = 0; $voteN = 0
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
                # rc13: the other readers [Tesseract; the AI's read when the heavier AI read the line too], fixed
                # like ours, then their words where two of them agree against ours
                $sr.TessText = ''
                $glmTxt = ''
                $aiLines = $x[2]
                if ($null -ne $x[3] -and @($x[3]).Count -gt 0) { try { $sr.TessText = [string](Repair-OcrText ([string[]](Align-AiLines ([string[]]@($x[3])) ([string[]]@($txt -split "`n")))) $pre $style)[0] } catch { } }
                if ($null -ne $x[4] -and @($x[4]).Count -gt 0) {
                    if ($null -ne $x[2] -and @($x[2]).Count -gt 0) { try { $glmTxt = [string](Repair-OcrText ([string[]](Align-AiLines ([string[]]@($x[2])) ([string[]]@($txt -split "`n")))) $pre $style)[0] } catch { } }
                    $aiLines = $x[4]
                }
                if ($sr.TessText -ne '' -or $glmTxt -ne '' -or ($null -ne $aiLines -and @($aiLines).Count -gt 0)) {
                    $aiTxt0 = ''
                    if ($null -ne $aiLines -and @($aiLines).Count -gt 0) { try { $aiTxt0 = [string](Repair-OcrText ([string[]](Align-AiLines ([string[]]@($aiLines)) ([string[]]@($txt -split "`n")))) $pre $style)[0] } catch { } }
                    if ($sr.TessText -ne '' -or $glmTxt -ne '') {
                        $vb = $txt
                        try { $txt = Merge-Votes $txt ([string[]]@($aiTxt0, $sr.TessText, $glmTxt)) } catch { $txt = $vb }
                        if ($txt -cne $vb) { $script:OcrTrace = $trace; Add-OcrTrace 'readers agree' $vb $txt; $script:OcrTrace = $null; $voteN++ }
                    }
                }
                if ($null -ne $aiLines -and @($aiLines).Count -gt 0) {
                    $ra = Repair-OcrText ([string[]](Align-AiLines ([string[]]@($aiLines)) ([string[]]@($txt -split "`n")))) $pre $style
                    # 1.2.1, Romanian: the AI's words taken one by one [its lost accents and garbled words left out];
                    # when that changes none of its words, its own text [and punctuation] is checked as before
                    if ($pre -eq 'ro' -and [WordCheck]::Ready) {
                        try {
                            $mg = Merge-AiWords $txt ([string]$ra[0])
                            if ((($mg -replace '[^\p{L}\p{N}]', '').ToLowerInvariant()) -cne ((([string]$ra[0]) -replace '[^\p{L}\p{N}]', '').ToLowerInvariant())) { $ra = @($mg, $ra[1]) }
                        }
                        catch { }
                    }
                    $chk = Test-AiText $txt ([string]$ra[0]) $sr
                    if ($chk[0]) {
                        $before = $txt
                        $txt = Copy-LineMarks $txt ([string]$ra[0]); $uns = [bool]$ra[1]; $aiUsed++; $note = '  [AI ' + $chk[1] + ']'
                        if ($pre -eq 'ro') { $txt = Restore-RoIa $before $txt }
                    }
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
                $aiCol = ''; if ($aiOn) { $aiCol = (($en[2] -replace "`n", ' / ') -replace '\t', ' ') }
                # 1.2.0: and which step changed which words [without the AI]
                $steps = ''; if ($null -ne $en[7]) { $steps = ((@($en[7]) -join ' | ') -replace '\t', ' ') }
                $testLines.Add(((Format-SrtTime $en[0]) + "`t" + (([string]$en[5]) -replace '\t', ' ') + "`t" + ((([string]$en[6]) -replace "`n", ' / ') -replace '\t', ' ') + "`t" + $aiCol + "`t" + $nt + "`t" + $steps))
            }
            [System.IO.File]::WriteAllText($srt, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
            $aiSum = ''; if ($aiOn) { $aiSum = [string]$aiUsed + '/' + [string]$aiNo }
            [System.IO.File]::WriteAllText($sumFile, ('OK|{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $n, $empty, $unsure, $eng[1], $dictNote, $aiSum, $reread), $Utf8)
            # rc13: every run writes the lines side by side [the test and Read to SRT now show them]
            if ($true) {
                $span = 'of'; if ($test) { $span = 'from the first' }
                $head = @(('Track {0} [{1}], Windows OCR {2}, {3}: {4} subtitles read {9} {5}, {6} empty, {7} marked [?] as unsure, {8} rows or pieces read a second time.' -f $k, $t[1], $eng[1], $dictNote, $n, $evs.Count, $empty, $unsure, $reread, $span))
                $head += ('{0} slanted [italic] rows read stood upright, {1} punctuation marks read from the ink, {2} words read again on their own.' -f $italic, $marks, $wordFix)
                if ($script:OcrInk -and $pre -eq 'ro') { $head += ('Accents read from the picture: {0} words.' -f $inkFix) }
                if ($tessNote -ne '') { if ($tessNote -notmatch '^Tesseract') { $tessNote = 'Tesseract: ' + $tessNote }; $head += $tessNote }
                if ($heavyNote -ne '') { if ($heavyNote -notmatch '^Heavier') { $heavyNote = 'Heavier AI: ' + $heavyNote }; $head += $heavyNote }
                if ($voteN -gt 0) { $head += ('Readers agree [two readers or a real word for junk]: {0} lines.' -f $voteN) }
                if ($null -ne $aiTier) { $head += ('AI OCR [GLM-OCR, {2}]: its read used for {0}, not used for {1} [kept ours, marked [?]].' -f $aiUsed, $aiNo, ($aiNote -replace '^on, ', '')) }
                elseif ($OcrAi -eq 1) { $head += ('AI OCR ' + $aiNote + '.') }
                if ($learnNote -ne '') { $head += $learnNote }
                $head += '#ROWS'
                [System.IO.File]::WriteAllLines((Join-Path $OcrDir ('test_' + $k + '.txt')), [string[]]($head + $testLines.ToArray()), $Utf8)
            }
            try { [WordCheck]::Close() } catch { }
            Remove-Quiet $sup
            [Console]::Error.WriteLine('')
            Say ('  Track {0}: {1} subtitles, {2} empty, {3} unsure.' -f $k, $n, $empty, $unsure)
            $fixDone = ('Done: {0} subtitles, {1} empty, {2} marked [?] as unsure.' -f $n, $empty, $unsure)
            if ($aiOn) { $fixDone += (' AI read used for {0}, not used for {1}; readers agree on {2}.' -f $aiUsed, $aiNo, $voteN) }
            Set-OcrStage ([string]$k + '.fix') ((& $stamp) + $tp0 + $fixDone)
        }
        [System.IO.File]::WriteAllText($done, '0', $Utf8)
    }
    catch {
        [System.IO.File]::WriteAllText($done, ('1|' + (Clean-Text $_.Exception.Message)), $Utf8)
        Set-OcrStage 'error' ((& $stamp) + 'Stopped: ' + (Clean-Text $_.Exception.Message))
        throw
    }
    finally { Stop-AiOcr $ai; Stop-AiOcr $heavyRun }
}
