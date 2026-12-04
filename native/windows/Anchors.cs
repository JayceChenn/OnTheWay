using System;
using System.Diagnostics;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Forms;

namespace OnTheWay
{
    static class Anchors
    {
        [StructLayout(LayoutKind.Sequential)]
        internal struct RECT
        {
            public int Left, Top, Right, Bottom;
        }

        delegate bool EnumProc(IntPtr h, IntPtr arg);
        [DllImport("user32")]
        static extern bool EnumWindows(EnumProc callback, IntPtr data);
        [DllImport("user32")]
        static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32")]
        static extern bool IsIconic(IntPtr h);
        [DllImport("user32")]
        static extern int GetWindowTextLength(IntPtr h);
        [DllImport("user32")]
        static extern uint GetWindowThreadProcessId(IntPtr h, out int pid);
        [DllImport("user32")]
        public static extern bool GetWindowRect(IntPtr h, out RECT rect);
        [DllImport("user32")]
        static extern uint GetDpiForWindow(IntPtr h);
        [DllImport("user32")]
        static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int height, uint flags);
        [DllImport("dwmapi")]
        static extern int DwmGetWindowAttribute(IntPtr hwnd, int attribute, out int value, int size);
        [DllImport("user32")]
        public static extern bool SetProcessDpiAwarenessContext(IntPtr context);
        [StructLayout(LayoutKind.Sequential)]
        struct Pixel
        {
            public int X, Y;
            public Pixel(int x, int y)
            {
                X = x;
                Y = y;
            }
        }

        [DllImport("user32")]
        static extern IntPtr WindowFromPoint(Pixel point);
        [DllImport("user32")]
        static extern IntPtr GetAncestor(IntPtr h, uint flags);
        public static bool Exposed(Window window)
        {
            IntPtr hwnd = new WindowInteropHelper(window).Handle;
            RECT r;
            if (hwnd == IntPtr.Zero || !GetWindowRect(hwnd, out r))
                return false;
            // Avoid drawing animated rows behind a completely covered window.
            foreach (var p in new[]
            {
                new Pixel((r.Left + r.Right) / 2, (r.Top + r.Bottom) / 2),
                new Pixel(r.Left + 8, r.Top + 8),
                new Pixel(r.Right - 8, r.Bottom - 8),
                new Pixel(r.Right - 8, r.Top + 8),
                new Pixel(r.Left + 8, r.Bottom - 8)
            }

            )
                if (GetAncestor(WindowFromPoint(p), 2) == hwnd)
                    return true;
            return false;
        }

        static readonly Dictionary<int, string> cache = new Dictionary<int, string>();
        public static Dictionary<string, IntPtr> Find()
        {
            var result = new Dictionary<string, IntPtr>();
            var visited = new HashSet<int>();
            EnumWindows(delegate (IntPtr h, IntPtr _)
            {
                if (!IsWindowVisible(h) || IsIconic(h) || GetWindowTextLength(h) == 0)
                    return true;
                int cloaked;
                if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0)
                    return true;
                int pid;
                GetWindowThreadProcessId(h, out pid);
                visited.Add(pid);
                string source;
                if (!cache.TryGetValue(pid, out source))
                {
                    source = null;
                    try
                    {
                        using (var p = Process.GetProcessById(pid))
                        {
                            switch (p.ProcessName.ToLowerInvariant())
                            {
                                case "codex":
                                    source = "codex";
                                    break;
                                case "claude":
                                    source = "claude";
                                    break;
                                case "deepseek harness":
                                case "deepseek-harness":
                                case "deepseekharness":
                                case "dsh":
                                    source = "deepseek";
                                    break;
                            }
                        }
                    }
                    catch (ArgumentException)
                    {
                    }
                    catch (System.ComponentModel.Win32Exception)
                    {
                    }
                    catch (InvalidOperationException)
                    {
                    }

                    cache[pid] = source;
                }

                if (source != null && !result.ContainsKey(source))
                    result[source] = h;
                return true;
            }, IntPtr.Zero);
            foreach (var pid in new List<int>(cache.Keys))
                if (!visited.Contains(pid))
                    cache.Remove(pid);
            return result;
        }

        public static string Nearest(IntPtr host)
        {
            RECT r;
            GetWindowRect(host, out r);
            var p = Control.MousePosition;
            var edges = new[]
            {
                Math.Abs(p.Y - r.Bottom),
                Math.Abs(p.X - r.Right),
                Math.Abs(p.Y - r.Top),
                Math.Abs(p.X - r.Left)
            };
            return new[]
            {
                "bottom",
                "right",
                "top",
                "left"
            }[Array.IndexOf(edges, Math.Min(Math.Min(edges[0], edges[1]), Math.Min(edges[2], edges[3])))];
        }

        public static double Fraction(IntPtr host, Window win, string edge)
        {
            RECT r, w;
            GetWindowRect(host, out r);
            GetWindowRect(new WindowInteropHelper(win).Handle, out w);
            bool horizontal = edge == "top" || edge == "bottom";
            int range = horizontal ? r.Right - r.Left - w.Right + w.Left : r.Bottom - r.Top - w.Bottom + w.Top;
            return range == 0 ? .5 : Math.Max(0, Math.Min(1, (horizontal ? w.Left - r.Left : w.Top - r.Top) / (double)range));
        }

        public static bool Place(Window win, IntPtr host, string preferred, double fraction, double desiredWidth, IEnumerable<IntPtr> neighbors)
        {
            RECT r;
            if (!GetWindowRect(host, out r) || IsIconic(host))
                return false;
            var work = Screen.FromHandle(host).WorkingArea;
            double scale = Math.Max(1, GetDpiForWindow(host) / 96.0);
            int h = (int)Math.Round(win.Height * scale), gap = (int)(4 * scale);
            if (h > work.Height)
                return false;
            foreach (string edge in new[]
            {
                preferred,
                "bottom",
                "right",
                "top",
                "left"
            }

            )
            {
                int room = edge == "right" ? work.Right - r.Right - gap : edge == "left" ? r.Left - work.Left - gap : work.Width;
                int w = Math.Min(room, (int)Math.Round(desiredWidth * scale));
                if (w < win.MinWidth * scale)
                    continue;
                int x = r.Left + (int)((r.Right - r.Left - w) * fraction), y = r.Top + (int)((r.Bottom - r.Top - h) * fraction);
                if (edge == "bottom" || edge == "top")
                {
                    x = Math.Max(work.Left, Math.Min(x, work.Right - w));
                    y = edge == "bottom" ? r.Bottom + gap : r.Top - gap - h;
                }
                else
                {
                    x = edge == "right" ? r.Right + gap : r.Left - gap - w;
                    y = Math.Max(work.Top, Math.Min(y, work.Bottom - h));
                }

                if (x < work.Left || x + w > work.Right || y < work.Top || y + h > work.Bottom)
                    continue;
                bool collision = false;
                foreach (var neighbor in neighbors)
                {
                    RECT n;
                    if (neighbor != host && GetWindowRect(neighbor, out n) && n.Left < x + w && n.Right > x && n.Top < y + h && n.Bottom > y)
                    {
                        collision = true;
                        break;
                    }
                }

                if (collision)
                    continue;
                if (Math.Abs(win.Width - w / scale) > .4)
                    win.Width = w / scale;
                var helper = new WindowInteropHelper(win);
                var handle = helper.EnsureHandle();
                if (helper.Owner != host)
                    helper.Owner = host;
                RECT before;
                GetWindowRect(handle, out before);
                if (before.Left != x || before.Top != y || before.Right - before.Left != w || before.Bottom - before.Top != h)
                    SetWindowPos(handle, IntPtr.Zero, x, y, w, h, 0x14);
                return true;
            }

            return false;
        }
    }
}
