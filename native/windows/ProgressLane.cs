using System;
using System.IO;
using System.Linq;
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
        readonly SolidColorBrush[] colors;
        readonly Brush track;
        readonly LinearGradientBrush gradient;
        static readonly Brush Sheen = MakeSheen();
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

        readonly double previous, changed;
        public ProgressLane(TaskRow row, Skin skin, double previous, double changed)
        {
            this.row = row;
            this.skin = skin;
            this.previous = previous;
            this.changed = changed;
            Height = skin.renderer == "milkfrog" ? 30 : 24;
            colors = skin.colors.Select(BrushOf).ToArray();
            track = BrushOf(skin.trackLight);
            gradient = new LinearGradientBrush();
            for (int i = 0; i < colors.Length; i++)
                gradient.GradientStops.Add(new GradientStop(colors[i].Color, i / (double)Math.Max(1, colors.Length - 1)));
            gradient.StartPoint = new Point(0, .5);
            gradient.EndPoint = new Point(1, .5);
            gradient.Freeze();
            ToolTip = row.basis;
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
                        var b = new Point((centers[i] + knots[i][j] * widths[i]) / 2, -knots[i][j + 1] * heights[i] * 10);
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

        protected override void OnRender(DrawingContext d)
        {
            double w = ActualWidth, y = ActualHeight / 2;
            if (w < 2 || y < 1)
                return;
            double elapsed = Now - changed, u = Math.Min(1, Math.Max(0, elapsed / .45));
            double pct = Math.Max(0, Math.Min(100, previous + (row.percent - previous) * u));
            double inset = skin.renderer == "milkfrog" ? 15 : skin.renderer == "pacman" ? 7 : 0;
            inset = Math.Min(inset, w / 2);
            w -= 2 * inset;
            d.PushTransform(new TranslateTransform(inset, 0));
            bool motion = SystemParameters.ClientAreaAnimation && ((!row.stale && row.status == "running") || pct >= 100 || skin.renderer == "dj" || skin.renderer == "ecg");
            double end = w * pct / 100, t = motion ? Now * skin.speed : 0;
            var a = colors[0];
            var b = colors[colors.Length - 1];
            switch (skin.renderer)
            {
                case "dj":
                    for (double x = 1; x < w; x += skin.spacing)
                    {
                        bool filled = end > 0 && x <= end;
                        double h = filled ? 10.25 + 3.75 * Math.Sin(t * 7 + x * .85) : 7;
                        d.DrawRoundedRectangle(filled ? colors[(int)(x / w * colors.Length) % colors.Length] : track, filled ? null : new Pen(Brushes.LightGray, .5), new Rect(x, y - h / 2, 2, h), 1, 1);
                    }

                    break;
                case "ecg":
                    d.DrawLine(new Pen(track, 1), new Point(end, y), new Point(w, y));
                    d.PushClip(new RectangleGeometry(new Rect(0, 0, end, ActualHeight)));
                    var wavePen = new Pen(a, 1.35);
                    for (double x = -(t * 13 % 87); x < end; x += 87)
                    {
                        d.PushTransform(new TranslateTransform(x, y));
                        d.DrawGeometry(null, wavePen, Wave);
                        d.Pop();
                    }

                    d.Pop();
                    break;
                case "dna":
                    var dash = new Pen(track, 1.3)
                    {
                        DashStyle = DashStyles.Dash
                    };
                    d.DrawLine(dash, new Point(end, y), new Point(w, y));
                    for (double x = 0; x < end; x += 2)
                    {
                        double n = Math.Min(end, x + 2), p = x * .18 - t * 3, q = n * .18 - t * 3;
                        double h = Math.Sin(p) * 5, k = Math.Sin(q) * 5;
                        if ((int)x % Math.Max(2, (int)skin.spacing) == 0)
                        {
                            var conn = new StreamGeometry();
                            using (var c = conn.Open())
                            {
                                c.BeginFigure(new Point(x, y + h), false, false);
                                c.QuadraticBezierTo(new Point(x + 3 * Math.Cos(p), y), new Point(x, y - h), true, false);
                            }

                            d.DrawGeometry(null, new Pen(b, 1.2), conn);
                        }

                        d.DrawLine(new Pen(a, 2.3), new Point(x, y + h), new Point(n, y + k));
                        d.DrawLine(new Pen(b, 2.3), new Point(x, y - h), new Point(n, y - k));
                    }

                    break;
                case "pacman":
                    d.DrawRoundedRectangle(b, null, new Rect(0, y - 2, end, 4), 2, 2);
                    for (double x = w - (t * 14 % skin.spacing); x > end + 6; x -= skin.spacing)
                        d.DrawEllipse(colors[Math.Min(1, colors.Length - 1)], null, new Point(x, y), 1.7, 1.7);
                    if (pct >= 100)
                    {
                        double phase = t % 1;
                        d.PushOpacity(.18 * (1 - phase));
                        d.DrawEllipse(Brushes.Gold, null, new Point(end, y), 8 + phase * 6, 8 + phase * 6);
                        d.Pop();
                    }

                    double angle = .14 + .36 * (1 + Math.Sin(t * 10)) / 2, radius = 6;
                    Point upper = new Point(end + radius * Math.Cos(angle), y - radius * Math.Sin(angle));
                    var mouth = new StreamGeometry();
                    using (var c = mouth.Open())
                    {
                        c.BeginFigure(new Point(end, y), true, true);
                        c.LineTo(upper, true, false);
                        c.ArcTo(new Point(upper.X, 2 * y - upper.Y), new Size(radius, radius), 0, true, SweepDirection.Counterclockwise, true, false);
                    }

                    d.DrawGeometry(a, null, mouth);
                    break;
                default:
                    d.DrawRoundedRectangle(track, null, new Rect(0, y - 2.5, w, 5), 2.5, 2.5);
                    if (end > 0)
                    {
                        var clip = new RectangleGeometry(new Rect(0, y - 2.5, end, 5), 2.5, 2.5);
                        d.PushClip(clip);
                        if (skin.renderer == "flow")
                        {
                            double width = Math.Max(40, w), phase = t * .35 % 1 * width;
                            for (double x = phase - width; x < end; x += width)
                            {
                                d.DrawRectangle(gradient, null, new Rect(x, y - 2.5, width, 5));
                            }
                        }
                        else
                            d.DrawRectangle(gradient, null, new Rect(0, y - 2.5, end, 5));
                        if (skin.renderer != "milkfrog")
                        {
                            double glint = (t * .65 % 1) * (end + 50) - 25;
                            d.PushOpacity(.65);
                            d.DrawRectangle(Sheen, null, new Rect(glint - 20, y - 3, 40, 6));
                            d.Pop();
                        }

                        d.Pop();
                    }

                    if (skin.renderer == "milkfrog")
                        d.DrawImage(Sprite(row.status == "running" && elapsed < 1.25 && t > 0 ? (int)(t * 20) % 24 : 24), new Rect(end - 15, y - 15, 30, 30));
                    break;
            }

            d.Pop();
        }
    }
}
