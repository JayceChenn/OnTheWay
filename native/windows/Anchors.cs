using System;
using System.Diagnostics;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using Rectangle = System.Drawing.Rectangle;
using PixelPoint = System.Drawing.Point;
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
        [DllImport("kernel32")]
        static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
        [DllImport("kernel32", CharSet = CharSet.Unicode, ExactSpelling = true)]
        static extern int GetPackageFamilyName(IntPtr process, ref uint length, StringBuilder family);
        [DllImport("kernel32")]
        static extern bool CloseHandle(IntPtr handle);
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

        static string PackageFamily(int pid)
        {
            IntPtr process = OpenProcess(0x1000, false, pid); // PROCESS_QUERY_LIMITED_INFORMATION
            if (process == IntPtr.Zero)
                return null;
            try
            {
                uint length = 0;
                if (GetPackageFamilyName(process, ref length, null) != 122) // ERROR_INSUFFICIENT_BUFFER
                    return null;
                var family = new StringBuilder((int)length);
                return GetPackageFamilyName(process, ref length, family) == 0 ? family.ToString() : null;
            }
            finally
            {
                CloseHandle(process);
            }
        }

        internal static string SourceForProcess(string name, string family)
        {
            switch (name.ToLowerInvariant())
            {
                case "chatgpt":
                    return String.Equals(family, "OpenAI.Codex_2p2nqsd0c76g0", StringComparison.OrdinalIgnoreCase) ? "codex" : null;
                case "codex":
                    return "codex";
                case "claude":
                    return "claude";
                case "deepseek harness":
                case "deepseek-harness":
                case "deepseekharness":
                case "dsh":
                    return "deepseek";
                default:
                    return null;
            }
        }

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
                            string name = p.ProcessName;
                            source = SourceForProcess(name, String.Equals(name, "ChatGPT", StringComparison.OrdinalIgnoreCase) ? PackageFamily(pid) : null);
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

        static readonly string[] edges = { "bottom", "right", "top", "left" };

        internal sealed class Placement
        {
            public string Edge;
            public System.Drawing.Rectangle Frame;
            public int Offset;
        }

        // All geometry here is in screen pixels, including on a scaled monitor.
        static Placement Candidate(string edge, System.Drawing.Rectangle host, System.Drawing.Rectangle work,
            int width, int height, int minimum, int minHeight, int gap, int along)
        {
            bool horizontal = edge == "top" || edge == "bottom";
            int room = edge == "right" ? work.Right - host.Right - gap :
                edge == "left" ? host.Left - work.Left - gap : work.Width;
            width = Math.Max(minimum, Math.Min(width, room));
            int verticalRoom = edge == "bottom" ? work.Bottom - host.Bottom - gap :
                edge == "top" ? host.Top - work.Top - gap : work.Height;
            height = Math.Max(minHeight, Math.Min(height, verticalRoom));
            // Permit the panel to travel around the outer corners using the same grab point.
            int low = horizontal ? Math.Max(work.Left, host.Left - width - gap) : Math.Max(work.Top, host.Top - height - gap);
            int high = horizontal ? Math.Min(work.Right - width, host.Right + gap) : Math.Min(work.Bottom - height, host.Bottom + gap);
            along = Math.Max(low, Math.Min(high, along));
            int x = horizontal ? along : edge == "left" ? host.Left - gap - width : host.Right + gap;
            int y = !horizontal ? along : edge == "top" ? host.Top - gap - height : host.Bottom + gap;
            return new Placement { Edge = edge, Frame = new System.Drawing.Rectangle(x, y, width, height),
                Offset = along - (horizontal ? host.Left : host.Top) };
        }

        internal static Placement Project(System.Drawing.Rectangle host, System.Drawing.Rectangle work,
            System.Drawing.Point cursor, System.Drawing.Point grab, int width, int height, int minimum, int minHeight, int gap, string previous)
        {
            Placement best = null;
            double closest = Double.PositiveInfinity;
            foreach (string edge in edges)
            {
                bool horizontal = edge == "top" || edge == "bottom";
                var candidate = Candidate(edge, host, work, width, height, minimum, minHeight, gap,
                    horizontal ? cursor.X - grab.X : cursor.Y - grab.Y);
                var frame = candidate.Frame;
                if (!work.Contains(frame))
                    continue;
                // When the pointer reaches the face of an edge, express that intent
                // independently of where in the title bar the drag started. Leave
                // the outer corners to the continuous grab-point projection below.
                int inset = 2 * gap;
                bool onFace = horizontal
                    ? cursor.X > host.Left + inset && cursor.X < host.Right - inset &&
                      (edge == "bottom" ? cursor.Y >= host.Bottom - gap : cursor.Y <= host.Top + gap)
                    : cursor.Y > host.Top + inset && cursor.Y < host.Bottom - inset &&
                      (edge == "right" ? cursor.X >= host.Right - gap : cursor.X <= host.Left + gap);
                if (onFace)
                    return candidate;
                double dx = frame.Left + Math.Min(grab.X, frame.Width - 1) - cursor.X;
                double dy = frame.Top + grab.Y - cursor.Y;
                double distance = Math.Sqrt(dx * dx + dy * dy) + (edge == previous ? 0 : gap);
                if (distance < closest)
                {
                    best = candidate;
                    closest = distance;
                }
            }
            return best;
        }

        [Flags]
        internal enum Borders { None = 0, Left = 1, Right = 2, Top = 4, Bottom = 8 }

        internal static Borders ResizeBorders(string edge, double x, double y, double width, double height)
        {
            if (edge == null || x < 0 || y < 0 || x >= width || y >= height)
                return Borders.None;
            const double inset = 6;
            Borders hit = Borders.None;
            if (x < inset && edge != "right") hit |= Borders.Left;
            if (x >= width - inset && edge != "left") hit |= Borders.Right;
            if (y < inset && edge != "bottom") hit |= Borders.Top;
            if (y >= height - inset && edge != "top") hit |= Borders.Bottom;
            return hit;
        }

        static int Clamp(int value, int min, int max)
        {
            return Math.Max(min, Math.Min(max, value));
        }

        internal static Rectangle ResizeFrame(Rectangle start, Rectangle work, Borders hit, PixelPoint delta,
            int minWidth, int minHeight, int maxWidth, int maxHeight)
        {
            int l = start.Left, r = start.Right, t = start.Top, b = start.Bottom;
            if ((hit & Borders.Left) != 0) l = Clamp(l + delta.X, Math.Max(work.Left, r - maxWidth), r - minWidth);
            if ((hit & Borders.Right) != 0) r = Clamp(r + delta.X, l + minWidth, Math.Min(work.Right, l + maxWidth));
            if ((hit & Borders.Top) != 0) t = Clamp(t + delta.Y, Math.Max(work.Top, b - maxHeight), b - minHeight);
            if ((hit & Borders.Bottom) != 0) b = Clamp(b + delta.Y, t + minHeight, Math.Min(work.Bottom, t + maxHeight));
            return Rectangle.FromLTRB(l,t,r,b);
        }

        public static bool Resize(Companion win, IntPtr host, Rectangle start, Borders hit, PixelPoint delta,
            out double offset)
        {
            offset = 0;
            RECT r;
            if (!GetWindowRect(host, out r) || IsIconic(host))
                return false;
            var bounds = Rectangle.FromLTRB(r.Left,r.Top,r.Right,r.Bottom);
            var work = Screen.FromRectangle(start).WorkingArea;
            double scale = Math.Max(1, GetDpiForWindow(host) / 96.0);
            int minW = (int)Math.Ceiling(win.MinWidth * scale), minH = (int)Math.Ceiling(win.MinHeight * scale);
            var frame = ResizeFrame(start, work, hit, delta, minW, minH,
                (int)Math.Round(win.MaxWidth * scale), (int)Math.Round(win.MaxHeight * scale));
            string edge = win.PlacedEdge;
            var result = Candidate(edge, bounds, work, frame.Width, frame.Height, minW, minH, (int)Math.Round(4 * scale),
                edge == "top" || edge == "bottom" ? frame.Left : frame.Top);
            if (!work.Contains(result.Frame) || !Apply(win, host, result, scale))
                return false;
            offset = result.Offset / scale;
            return true;
        }

        static bool Apply(Window win, IntPtr host, Placement placement, double scale)
        {
            // A companion is owned by its Agent HWND. Windows manages occlusion;
            // overlapping Agent windows must not veto a valid docking position.
            var frame = placement.Frame;
            if (Math.Abs(win.Width - frame.Width / scale) > .4)
                win.Width = frame.Width / scale;
            if (Math.Abs(win.Height - frame.Height / scale) > .4)
                win.Height = frame.Height / scale;
            var helper = new WindowInteropHelper(win);
            var handle = helper.EnsureHandle();
            if (helper.Owner != host)
                helper.Owner = host;
            RECT before;
            if (GetWindowRect(handle, out before) && before.Left == frame.X && before.Top == frame.Y &&
                before.Right - before.Left == frame.Width && before.Bottom - before.Top == frame.Height)
                return true;
            return SetWindowPos(handle, IntPtr.Zero, frame.X, frame.Y, frame.Width, frame.Height, 0x14);
        }

        public static bool Place(Window win, IntPtr host, string preferred, double fraction, double? offset,
            double desiredWidth, double desiredHeight, PixelPoint pointer, PixelPoint? grab, out string side, out double placedOffset)
        {
            side = null;
            placedOffset = 0;
            RECT r;
            if (!GetWindowRect(host, out r) || IsIconic(host))
                return false;
            var bounds = System.Drawing.Rectangle.FromLTRB(r.Left, r.Top, r.Right, r.Bottom);
            var work = (grab.HasValue ? Screen.FromPoint(pointer) : Screen.FromHandle(host)).WorkingArea;
            double scale = Math.Max(1, GetDpiForWindow(host) / 96.0);
            int height = (int)Math.Round(desiredHeight * scale), width = (int)Math.Round(desiredWidth * scale);
            int minimum = (int)Math.Ceiling(win.MinWidth * scale), gap = (int)Math.Round(4 * scale);
            int minHeight = (int)Math.Ceiling(win.MinHeight * scale);
            if (grab.HasValue)
            {
                var candidate = Project(bounds, work, pointer, grab.Value, width, height, minimum, minHeight, gap, preferred);
                if (candidate == null || !Apply(win, host, candidate, scale))
                    return false;
                side = candidate.Edge;
                placedOffset = candidate.Offset / scale;
                return true;
            }
            // Earlier releases stored the nearest edge even when the panel actually
            // appeared on a fallback side. Only a live, projected drag is a firm pin.
            IEnumerable<string> choices = edges;
            if (preferred != null)
                choices = offset.HasValue ? new[] { preferred } : System.Linq.Enumerable.Concat(new[] { preferred }, edges);
            foreach (string edge in choices)
            {
                bool horizontal = edge == "top" || edge == "bottom";
                int along = (horizontal ? bounds.Left : bounds.Top) + (int)Math.Round(offset.HasValue ?
                    offset.Value * scale : fraction * (horizontal ? bounds.Width - width : bounds.Height - height));
                var candidate = Candidate(edge, bounds, work, width, height, minimum, minHeight, gap, along);
                if (work.Contains(candidate.Frame) && Apply(win, host, candidate, scale))
                {
                    side = edge;
                    placedOffset = candidate.Offset / scale;
                    return true;
                }
            }
            return false;
        }
    }
}
