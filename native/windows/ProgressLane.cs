using System;
using System.IO;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Diagnostics;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace OnTheWay
{
    sealed class ProgressLane : FrameworkElement
    {
        static readonly Stopwatch Clock = Stopwatch.StartNew();
        static readonly ImageSource[] Frog = new ImageSource[25];
        static readonly Geometry Wave = BuildWave();
        readonly TaskRow row;
        readonly Skin skin;
        readonly bool dashboard;
        bool needsFinalFrame;
        readonly Paints paint;
        static readonly ConditionalWeakTable<Skin, Paints> Palettes = new ConditionalWeakTable<Skin, Paints>();
        static readonly Brush Sheen = MakeSheen();
        static readonly Brush Halo = CompletionHalo();
        static readonly Pen IdleOutline = Stroke(BrushOf("#33000000"), .35);
        static readonly Brush Eye = BrushOf("#33210F"), Shadow = BrushOf("#1F000000");
        static readonly Geometry[][] Helix = new Geometry[90][];
        readonly double previous, changed;
        double flowFraction = -1;
        LinearGradientBrush flowInk;
        Pen flowRim;
        sealed class Paints
        {
            public readonly SolidColorBrush[] Colors;
            public readonly SolidColorBrush Track;
            public readonly Pen Baseline, WaveStroke, WaveGlow, Dash;
            public readonly Pen[] Strands;
            readonly SolidColorBrush[] tints = new SolidColorBrush[256];
            public Paints(Skin skin)
            {
                Colors = skin.colors.Select(BrushOf).ToArray();
                Track = BrushOf(skin.trackLight);
                Baseline = Stroke(Track, 1);
                WaveStroke = Stroke(Colors[0], 1.35);
                WaveGlow = Stroke(Faded(Colors[0], .12), 3.6);
                Dash = new Pen(Track, .9)
                {
                    DashStyle = new DashStyle(new[] { 1 / .9, 4 / .9 }, 0),
                    DashCap = PenLineCap.Round
                };
                Dash.Freeze();
                Strands = new[]
                {
                    Stroke(Faded(Blend(Colors[0], Colors[1], .5), .55), 1.3),
                    Stroke(Faded(Colors[0], .5), 1.8),
                    Stroke(Faded(Colors[1], .5), 1.8),
                    Stroke(Colors[0], 2.5),
                    Stroke(Colors[1], 2.5)
                };
            }

            public SolidColorBrush Tint(double position)
            {
                int slot = (int)Math.Round(Clamp(position) * 255);
                double x = slot * (Colors.Length - 1) / 255.0;
                int i = (int)x;
                return tints[slot] ?? (tints[slot] = Blend(Colors[i], Colors[Math.Min(i + 1, Colors.Length - 1)], x - i));
            }
        }

        public ProgressLane(TaskRow row, Skin skin, double previous, double changed, bool dashboard)
        {
            this.row = row;
            this.skin = skin;
            this.previous = previous;
            this.changed = changed;
            this.dashboard = dashboard;
            Height = LaneHeight(skin.renderer);
            VerticalAlignment = VerticalAlignment.Center;
            ClipToBounds = true;
            paint = Palettes.GetValue(skin, s => new Paints(s));
            ToolTip = row.basis;
        }

        internal static double LaneHeight(string renderer)
        {
            if (renderer == "milkfrog")
                return 30;
            return renderer == "pacman" || renderer == "dna" || renderer == "ecg" ? 24 : 14;
        }

        static double Clamp(double t)
        {
            return Math.Min(1, Math.Max(0, t));
        }

        static double Ease(double t)
        {
            return t * t * (3 - 2 * t);
        }

        static double Beat(double t, double halfPeriod)
        {
            return .5 - .5 * Math.Cos(t * Math.PI / halfPeriod);
        }

        static SolidColorBrush Solid(Color color)
        {
            var brush = new SolidColorBrush(color);
            brush.Freeze();
            return brush;
        }

        static SolidColorBrush Faded(SolidColorBrush brush, double alpha)
        {
            var color = brush.Color;
            color.A = (byte)Math.Round(255 * Clamp(alpha));
            return Solid(color);
        }

        static SolidColorBrush Blend(SolidColorBrush a, SolidColorBrush b, double f)
        {
            var x = a.Color;
            var y = b.Color;
            return Solid(Color.FromRgb((byte)Math.Round(x.R + (y.R - x.R) * f), (byte)Math.Round(x.G + (y.G - x.G) * f), (byte)Math.Round(x.B + (y.B - x.B) * f)));
        }

        static Pen Stroke(Brush brush, double size)
        {
            var pen = new Pen(brush, size)
            {
                StartLineCap = PenLineCap.Round,
                EndLineCap = PenLineCap.Round,
                LineJoin = PenLineJoin.Round
            };
            pen.Freeze();
            return pen;
        }

        static Brush CompletionHalo()
        {
            var halo = new RadialGradientBrush();
            halo.GradientStops.Add(new GradientStop(Color.FromArgb(179, 255, 201, 38), 0));
            halo.GradientStops.Add(new GradientStop(Color.FromArgb(89, 255, 201, 38), .48));
            halo.GradientStops.Add(new GradientStop(Color.FromArgb(0, 255, 201, 38), 1));
            halo.Freeze();
            return halo;
        }

        static Brush MakeSheen()
        {
            var glow = new LinearGradientBrush
            {
                StartPoint = new Point(0, .5),
                EndPoint = new Point(1, .5)
            };
            glow.GradientStops.Add(new GradientStop(Colors.Transparent, 0));
            glow.GradientStops.Add(new GradientStop(Colors.White, .5));
            glow.GradientStops.Add(new GradientStop(Colors.Transparent, 1));
            glow.Freeze();
            return glow;
        }

        public static double Now
        {
            get
            {
                return Clock.Elapsed.TotalSeconds;
            }
        }

        static SolidColorBrush BrushOf(string hex)
        {
            var b = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
            b.Freeze();
            return b;
        }

        static Geometry BuildWave()
        {
            double[] centers =
            {
                13,
                35,
                55,
                78,
                123,
                151
            }, widths =
            {
                7,
                8,
                9,
                8,
                10,
                9
            }, heights =
            {
                1.1,
                .64,
                .3,
                1.02,
                .12,
                .78
            };
            double[][] knots =
            {
                new[]
                {
                    -1d,
                    0,
                    -.45,
                    -.23,
                    0,
                    1,
                    .22,
                    -.45,
                    .5,
                    .15,
                    1,
                    0
                },
                new[]
                {
                    -1d,
                    0,
                    -.6,
                    .16,
                    -.24,
                    .88,
                    0,
                    .22,
                    .28,
                    .75,
                    .55,
                    -.3,
                    1,
                    0
                },
                new[]
                {
                    -1d,
                    0,
                    -.55,
                    .2,
                    -.15,
                    .7,
                    .3,
                    .62,
                    .65,
                    -.22,
                    1,
                    0
                },
                new[]
                {
                    -1d,
                    0,
                    -.5,
                    .28,
                    -.1,
                    -.88,
                    .18,
                    .5,
                    .5,
                    -.16,
                    1,
                    0
                },
                new[]
                {
                    -1d,
                    0,
                    -.5,
                    .35,
                    -.15,
                    .48,
                    .4,
                    .24,
                    1,
                    0
                },
                new[]
                {
                    -1d,
                    0,
                    -.6,
                    -.18,
                    -.2,
                    .95,
                    .02,
                    -.48,
                    .35,
                    .45,
                    .65,
                    -.12,
                    1,
                    0
                }
            };
            var g = new StreamGeometry();
            using (var c = g.Open())
            {
                c.BeginFigure(new Point(), false, false);
                for (int i = 0; i < centers.Length; i++)
                {
                    Point a = new Point();
                    for (int j = 0; j < knots[i].Length; j += 2)
                    {
                        var b = new Point((centers[i] + knots[i][j] * widths[i]) / 2, -knots[i][j + 1] * heights[i] * 24 * .43);
                        if (j == 0)
                            c.LineTo(b, true, false);
                        else
                        {
                            double dx = (b.X - a.X) / 3;
                            c.BezierTo(new Point(a.X + dx, a.Y), new Point(b.X - dx, b.Y), b, true, true);
                        }

                        a = b;
                    }
                }

                c.LineTo(new Point(87, 0), true, false);
            }

            g.Freeze();
            return g;
        }

        static ImageSource Sprite(int i)
        {
            if (Frog[i] != null)
                return Frog[i];
            var b = new BitmapImage();
            b.BeginInit();
            b.CacheOption = BitmapCacheOption.OnLoad;
            b.DecodePixelHeight = 64;
            b.UriSource = new Uri(Path.Combine(Files.Root, "skins", "assets", "milkfrog", i == 24 ? "idle.png" : "run-" + i.ToString("00") + ".png"));
            b.EndInit();
            b.Freeze();
            return Frog[i] = b;
        }

        bool Active
        {
            get
            {
                return (!row.stale && row.status == "running") || row.percent >= 100 || skin.renderer == "dj" || skin.renderer == "ecg";
            }
        }

        public bool NeedsFrame(double now)
        {
            if (needsFinalFrame || (now - changed < .45 && previous != row.percent))
                return true;
            if (!Active)
                return false;
            if (skin.renderer == "milkfrog")
                return row.percent < 100 && now - changed < 3;
            return row.percent > 0 || skin.renderer == "pacman";
        }

        protected override void OnRender(DrawingContext d)
        {
            double elapsed = Now - changed;
            bool animate = SystemParameters.ClientAreaAnimation;
            double u = animate ? Ease(Clamp(elapsed / .45)) : 1;
            double fraction = Clamp((previous + (row.percent - previous) * u) / 100);
            needsFinalFrame = animate && (u < 1 && previous != row.percent || skin.renderer == "milkfrog" && Active && elapsed < 3 && fraction < 1);
            DrawFrame(d, ActualWidth, fraction, Now, animate && Active, elapsed < 3);
        }

        // All lengths are device-independent points. Keep these phases in step with skins/native.
        internal void DrawFrame(DrawingContext d, double width, double f, double seconds, bool active, bool advancing)
        {
            if (width <= 0)
                return;
            double y = Height / 2, end = width * f, t = active ? seconds * skin.speed : 0;
            switch (skin.renderer)
            {
                case "dna":
                    DrawDNA(d, width, end, y, t);
                    break;
                case "ecg":
                    DrawECG(d, width, end, y, t);
                    break;
                case "dj":
                    DrawBars(d, width, end, y, t, active);
                    break;
                case "pacman":
                    DrawPacman(d, width, f, y, t, seconds, active);
                    break;
                case "milkfrog":
                    DrawFrog(d, width, f, y, t, active && advancing && f < 1);
                    break;
                case "flow":
                    DrawFlow(d, width, f, y, t, active);
                    break;
                default:
                    var fill = new Rect(0, y - 3, end, 6);
                    d.DrawRoundedRectangle(paint.Track, null, new Rect(0, y - 3, width, 6), 3, 3);
                    d.DrawRoundedRectangle(paint.Colors[0], null, fill, 3, 3);
                    if (active && end > 0)
                        Sweep(d, fill, 60, (t % 2.4) / 2.4 * Math.Max(400, width + 60) - 60, .45);
                    break;
            }
        }

        static void Sweep(DrawingContext d, Rect fill, double span, double x, double opacity)
        {
            if (x >= fill.Right || x + span <= 0)
                return;
            d.PushClip(new RectangleGeometry(fill, fill.Height / 2, fill.Height / 2));
            d.PushOpacity(opacity);
            d.DrawRectangle(Sheen, null, new Rect(x, fill.Y, span, fill.Height));
            d.Pop();
            d.Pop();
        }

        void DrawFrog(DrawingContext d, double w, double f, double y, double t, bool running)
        {
            double size = Math.Min(Height, w), left = size / 2, span = w - size, x = left + span * f;
            d.DrawRoundedRectangle(paint.Track, null, new Rect(left, Height - 4, span, 3), 1.5, 1.5);
            d.DrawRoundedRectangle(paint.Colors[0], null, new Rect(left, Height - 4, span * f, 3), 1.5, 1.5);
            d.DrawRoundedRectangle(Shadow, null, new Rect(x - size * .23, Height - 2.5, size * .46, 1.5), 1, 1);
            d.DrawImage(Sprite(running ? (int)(t * 30 % 24) : 24), new Rect(x - left, y - left, size, size));
        }

        void DrawPacman(DrawingContext d, double w, double f, double y, double t, double seconds, bool active)
        {
            double inset = Math.Min(12, w / 2), r = Math.Min(7, w / 2), span = w - 2 * inset, head = inset + span * f;
            d.DrawRoundedRectangle(paint.Colors.Length > 2 ? paint.Colors[2] : paint.Tint(.35), null, new Rect(inset, y - 1.5, span * f, 3), 1.5, 1.5);
            double spacing = skin.spacing;
            d.PushClip(new RectangleGeometry(new Rect(head, 0, Math.Max(0, w - inset - head), Height)));
            double origin = inset - (t % .55) / .55 * spacing;
            double first = origin + Math.Max(0, Math.Ceiling((head - 1.2 - origin) / spacing)) * spacing;
            for (double x = first; x < w - inset + spacing; x += spacing)
                d.DrawEllipse(paint.Colors[1], null, new Point(x, y), 1.2, 1.2);
            d.Pop();
            if (active && f >= 1)
            {
                double phase = seconds % 1, size = inset * (.55 + .45 * Clamp(phase / .7));
                double opacity = .65 * Math.Min(Clamp(phase / .22), Clamp((.72 - phase) / .5));
                d.PushOpacity(opacity);
                d.DrawEllipse(Halo, null, new Point(head, y), size, size);
                d.Pop();
            }

            double angle = f >= 1 ? .02 : active ? Math.PI * (1.0 / 18 + (1.0 / 4 - 1.0 / 18) * Beat(t, .28)) : Math.PI / 5;
            var mouth = new StreamGeometry();
            using (var c = mouth.Open())
            {
                double dx = r * Math.Cos(angle), dy = r * Math.Sin(angle);
                c.BeginFigure(new Point(head, y), true, true);
                c.LineTo(new Point(head + dx, y - dy), true, false);
                c.ArcTo(new Point(head + dx, y + dy), new Size(r, r), 0, true, SweepDirection.Counterclockwise, true, false);
            }

            d.DrawGeometry(paint.Colors[0], null, mouth);
            d.DrawEllipse(Eye, null, new Point(head + .7, y - .4 * r - .7), .7, .7);
        }

        void DrawBars(DrawingContext d, double w, double end, double y, double t, bool active)
        {
            int count = Math.Min(192, Math.Max(1, (int)(w / skin.spacing)));
            double step = w / count, thick = Math.Min(1.5, step * .4);
            for (int i = 0; i < count; i++)
            {
                double x = step * i + (step - thick) / 2, pos = i / (double)Math.Max(1, count - 1);
                bool filled = x + thick <= end;
                double h = filled ? (active ? 6.5 + 7.5 * Beat(t, .45 + (i % 5) * .12) : 14) : 7;
                var color = filled ? paint.Tint(pos + (active ? .12 * Beat(t, 1.6) : 0)) : paint.Track;
                d.DrawRoundedRectangle(color, !filled && dashboard ? IdleOutline : null, new Rect(x, y - h / 2, thick, h), thick / 2, thick / 2);
            }
        }

        static Geometry[] HelixFrame(int frame)
        {
            if (Helix[frame] != null)
                return Helix[frame];
            var paths = Enumerable.Range(0, 5).Select(i => new StreamGeometry()).ToArray();
            var pens = paths.Select(p => p.Open()).ToArray();
            double phase = frame * (2 * Math.PI / 90);
            Func<double, int, double> strand = (x, i) => 12 - Math.Sin(x * Math.PI / 16 - phase) * 6.72 * (i == 0 ? 1 : -1);
            try
            {
                // Include connectors on both tile boundaries so their tilted ends join across tiles.
                for (int i = 0; i <= 7; i++)
                {
                    double x = i * 32.0 / 7, depth = Math.Cos(x * Math.PI / 16 - phase), tilt = depth * 2.64;
                    double a = strand(x - tilt, 0), b = strand(x + tilt, 1);
                    pens[0].BeginFigure(new Point(x - tilt, a), false, false);
                    pens[0].QuadraticBezierTo(new Point(x + depth * 1.4, (a + b) / 2 - depth * 2), new Point(x + tilt, b), true, false);
                }

                for (int i = 0; i < 2; i++)
                {
                    int last = -1;
                    for (int j = 0; j < 64; j++)
                    {
                        double x = j * .5, nx = x + .5;
                        bool near = Math.Cos((x + .25) * Math.PI / 16 - phase) * (i == 0 ? 1 : -1) >= 0;
                        int layer = (near ? 3 : 1) + i;
                        if (layer != last)
                            pens[layer].BeginFigure(new Point(x, strand(x, i)), false, false);
                        pens[layer].LineTo(new Point(nx, strand(nx, i)), true, true);
                        last = layer;
                    }
                }
            }
            finally
            {
                foreach (var pen in pens)
                    pen.Close();
            }

            foreach (var path in paths)
                path.Freeze();
            return Helix[frame] = paths;
        }

        void DrawDNA(DrawingContext d, double w, double end, double y, double t)
        {
            d.DrawLine(paint.Dash, new Point(end, y), new Point(w, y));
            if (end <= 0)
                return;
            var paths = HelixFrame((int)(t * 2.2 / (2 * Math.PI) * 90) % 90);
            d.PushClip(new RectangleGeometry(new Rect(0, 0, end, Height)));
            for (double x = 0; x < end; x += 32)
            {
                d.PushTransform(new TranslateTransform(x, 0));
                d.PushClip(new RectangleGeometry(new Rect(0, 0, 32, Height)));
                for (int i = 0; i < paths.Length; i++)
                    d.DrawGeometry(null, paint.Strands[i], paths[i]);
                d.Pop();
                d.Pop();
            }

            d.Pop();
        }

        void DrawECG(DrawingContext d, double w, double end, double y, double t)
        {
            d.DrawLine(paint.Baseline, new Point(end, y), new Point(w, y));
            d.PushClip(new RectangleGeometry(new Rect(0, 0, end, Height)));
            for (double x = -(t * 13 % 87); x < end; x += 87)
            {
                d.PushTransform(new TranslateTransform(x, y));
                d.DrawGeometry(null, paint.WaveGlow, Wave);
                d.DrawGeometry(null, paint.WaveStroke, Wave);
                d.Pop();
            }

            d.Pop();
        }

        // Follow a capsule's perimeter at constant speed with the two lights half a lap apart.
        static Point Orbit(Rect ring, double phase)
        {
            double radius = Math.Min(ring.Width, ring.Height) / 2, straight = ring.Width - 2 * radius;
            double arc = Math.PI * radius, distance = phase * 2 * (straight + arc);
            if (distance < straight)
                return new Point(ring.X + radius + distance, ring.Top);
            distance -= straight;
            if (distance < arc)
            {
                double angle = distance / radius - Math.PI / 2;
                return new Point(ring.Right - radius + radius * Math.Cos(angle), ring.Y + radius + radius * Math.Sin(angle));
            }

            distance -= arc;
            if (distance < straight)
                return new Point(ring.Right - radius - distance, ring.Bottom);
            double a = (distance - straight) / radius + Math.PI / 2;
            return new Point(ring.Left + radius + radius * Math.Cos(a), ring.Y + radius + radius * Math.Sin(a));
        }

        void DrawFlow(DrawingContext d, double width, double f, double y, double t, bool active)
        {
            double end = width * f;
            var fill = new Rect(0, y - 5, end, 10);
            d.DrawRoundedRectangle(paint.Track, null, new Rect(0, y - 5, width, 10), 5, 5);
            if (end <= 0)
                return;
            if (flowFraction != f)
            {
                var front = paint.Tint(f);
                flowInk = new LinearGradientBrush(paint.Tint(f - .48).Color, front.Color, 0);
                flowInk.GradientStops.Add(new GradientStop(paint.Tint(f - .24).Color, .52));
                flowInk.Freeze();
                flowRim = Stroke(Blend(front, Brushes.White, .5), .65);
                flowFraction = f;
            }

            d.DrawRoundedRectangle(flowInk, null, fill, 5, 5);
            double span = Math.Max(36, width * .32);
            if (active)
                Sweep(d, fill, span, (t % 2.4) / 2.4 * (width + 2 * span) - span, .1 + f * .48);
            d.PushClip(new RectangleGeometry(fill, 5, 5));
            for (int i = 0; i < 14; i++)
            {
                double x = width * ((i * 37 + 11) % 101) / 101;
                if (x >= end)
                    continue;
                double size = i % 3 == 0 ? 1.8 : 1.1, starY = y + 5 - 10 * (((i * 17 + 23) % 73 + 12) / 100.0);
                d.PushOpacity(f * f * (active ? .12 + .73 * Beat(t, .65 + (i % 4) * .2) : .72));
                d.DrawEllipse(Brushes.White, null, new Point(x + size / 2, starY - size / 2), size / 2, size / 2);
                d.Pop();
            }

            d.Pop();
            if (end < 2)
                return;
            d.PushOpacity(f * .85);
            d.DrawRoundedRectangle(null, flowRim, new Rect(.6, y - 4.6, end - 1.2, 9.2), 5, 5);
            d.Pop();
            if (end < 12 || f <= .2)
                return;
            var ring = new Rect(1.2, y - 4.1, end - 2.4, 8.2);
            d.PushOpacity((f - .2) / .8);
            for (int i = 0; i < 2; i++)
            {
                var p = Orbit(ring, (t / 2.2 + i * .5) % 1);
                d.PushOpacity(.22);
                d.DrawEllipse(Brushes.White, null, p, 2, 2);
                d.Pop();
                d.DrawEllipse(Brushes.White, null, p, .9, .9);
            }

            d.Pop();
        }
    }
}
