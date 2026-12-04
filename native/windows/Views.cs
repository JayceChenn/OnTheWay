using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Automation;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using System.Windows.Interop;
using System.Diagnostics;
using System.IO;

namespace OnTheWay
{
    static class Ui
    {
        public static readonly Brush Ink = ColorBrush("#242424"), Gray = ColorBrush("#717171"), Line = ColorBrush("#DCDCDC"), Blue = ColorBrush("#007AFF"), Panel = ColorBrush("#F5F5F5");
        public static Brush ColorBrush(string hex)
        {
            var b = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
            b.Freeze();
            return b;
        }

        public static TextBlock Text(string value, double size = 13, bool bold = false, Brush color = null)
        {
            return new TextBlock
            {
                Text = value,
                FontSize = size,
                Foreground = color ?? Ink,
                FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            };
        }

        public static Border Box(UIElement child, Brush bg, double radius = 0, double pad = 0)
        {
            return new Border
            {
                Child = child,
                Background = bg,
                CornerRadius = new CornerRadius(radius),
                Padding = new Thickness(pad)
            };
        }

        public static Button Button(UIElement content, Action action, string name, Brush rest = null)
        {
            var b = new Button
            {
                Content = content,
                Background = rest ?? Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Cursor = Cursors.Hand,
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
                VerticalContentAlignment = VerticalAlignment.Center
            };
            // Bind the template background so rounded hit areas and keyboard activation share one button.
            var border = new FrameworkElementFactory(typeof(Border));
            border.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
            border.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
            border.AppendChild(new FrameworkElementFactory(typeof(ContentPresenter)));
            b.Template = new ControlTemplate(typeof(Button))
            {
                VisualTree = border
            };
            b.MouseEnter += (s, e) => b.Background = ColorBrush("#DEDEDE");
            b.MouseLeave += (s, e) => b.Background = rest ?? Brushes.Transparent;
            b.Click += (s, e) => action();
            AutomationProperties.SetName(b, name);
            return b;
        }

        public static string Group(Desktop d, string kind)
        {
            switch (kind)
            {
                case "agent":
                    return d.T("选择工作 Agent", "Select work Agents");
                case "mode":
                    return d.T("选择进度条 Mode", "Select progress bar Mode");
                case "launch":
                    return d.T("伴随工作 Agent 自启动", "Launch alongside work Agents");
                case "sharing":
                    return d.T("本机任务共享与授权", "Local task sharing and permissions");
                default:
                    return d.T("语言设置 (Language Settings)", "Language Settings");
            }
        }

        public static string Count(Desktop d, int n)
        {
            return d.English ? n + (n == 1 ? " task" : " tasks") : n + " 项任务";
        }

        public static string State(Desktop d, string s)
        {
            switch (s)
            {
                case "waiting":
                    return d.T("等待输入", "Input needed");
                case "failed":
                    return d.T("失败", "Failed");
                case "paused":
                    return d.T("已暂停", "Paused");
                case "stopped":
                case "completed":
                    return d.T("已完成", "Completed");
                default:
                    return d.T("进行中", "Running");
            }
        }

        public static void Rule(Panel p)
        {
            p.Children.Add(new Border { Height = 1, Background = Line, Margin = new Thickness(0, 10, 0, 10) });
        }

        public static List<string> Consent(Desktop d)
        {
            var w = new Window
            {
                Title = Group(d, "sharing"),
                Width = 440,
                SizeToContent = SizeToContent.Height,
                ResizeMode = ResizeMode.NoResize,
                WindowStartupLocation = WindowStartupLocation.CenterScreen,
                Topmost = true
            };
            var p = new StackPanel
            {
                Margin = new Thickness(24)
            };
            w.Content = p;
            p.Children.Add(Text(Group(d, "sharing"), 20, true));
            var note = Text(d.T("请选择允许 OnTheWay 读取本机任务记录的 Agent。可随时在设置中撤回授权。", "Choose the Agents whose local task records OnTheWay may read. You can revoke access in Settings."));
            note.TextWrapping = TextWrapping.Wrap;
            note.Margin = new Thickness(0, 12, 0, 10);
            p.Children.Add(note);
            var boxes = Files.Ids.Select(id => new CheckBox { Content = Files.Name(id), Tag = id, IsChecked = d.Prefs.sources.Contains(id), Margin = new Thickness(0, 6, 0, 6) }).ToArray();
            foreach (var b in boxes)
                p.Children.Add(b);
            var row = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Right,
                Margin = new Thickness(0, 18, 0, 0)
            };
            var deny = new Button
            {
                Content = d.T("暂不授权", "Decline"),
                Padding = new Thickness(12, 4, 12, 4),
                IsCancel = true
            };
            var ok = new Button
            {
                Content = d.T("允许所选 Agent", "Allow selected Agents"),
                Padding = new Thickness(12, 4, 12, 4),
                Margin = new Thickness(8, 0, 0, 0),
                IsDefault = true
            };
            ok.Click += (s, e) => w.DialogResult = true;
            row.Children.Add(deny);
            row.Children.Add(ok);
            p.Children.Add(row);
            return w.ShowDialog() == true ? boxes.Where(b => b.IsChecked == true).Select(b => (string)b.Tag).ToList() : new List<string>();
        }

        public static ProgressLane Lane(Desktop d, TaskRow t, bool dashboard = false)
        {
            Tuple<double, double> state;
            if (!d.Motion.TryGetValue(t.identity, out state))
                state = Tuple.Create(t.percent, ProgressLane.Now);
            return new ProgressLane(t, d.Mode, state.Item1, state.Item2, dashboard);
        }

        public static Border Badge(Desktop d, string title)
        {
            var label = Text(title, 11, false, Brushes.White);
            label.HorizontalAlignment = HorizontalAlignment.Center;
            label.TextAlignment = TextAlignment.Center;
            var b = Box(label, Blue, 6);
            b.Padding = new Thickness(7, 0, 7, 0);
            b.Height = 20;
            b.VerticalAlignment = VerticalAlignment.Center;
            return b;
        }

        // Keep a generous transparent hit area around the small visible thumb.
        static readonly Style taskScrollbar = (Style)System.Windows.Markup.XamlReader.Parse(@"
<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='ScrollBar'>
  <Setter Property='Width' Value='12'/>
  <Setter Property='Template'>
    <Setter.Value>
      <ControlTemplate TargetType='ScrollBar'>
        <Grid Background='Transparent'>
          <Grid.Resources>
            <Style TargetType='RepeatButton'>
              <Setter Property='Focusable' Value='False'/>
              <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='RepeatButton'><Border Background='Transparent'/></ControlTemplate></Setter.Value></Setter>
            </Style>
          </Grid.Resources>
          <Track Name='PART_Track' Orientation='Vertical' IsDirectionReversed='True'>
            <Track.DecreaseRepeatButton><RepeatButton Command='ScrollBar.PageUpCommand'/></Track.DecreaseRepeatButton>
            <Track.IncreaseRepeatButton><RepeatButton Command='ScrollBar.PageDownCommand'/></Track.IncreaseRepeatButton>
            <Track.Thumb><Thumb MinHeight='22' Focusable='False'>
              <Thumb.Template><ControlTemplate TargetType='Thumb'>
                <Grid Background='Transparent'><Border Name='pill' Width='4' CornerRadius='3' Background='#64808080'/></Grid>
                <ControlTemplate.Triggers>
                  <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='pill' Property='Background' Value='#A0707070'/></Trigger>
                  <Trigger Property='IsDragging' Value='True'><Setter TargetName='pill' Property='Background' Value='#C0606060'/></Trigger>
                </ControlTemplate.Triggers>
              </ControlTemplate></Thumb.Template>
            </Thumb></Track.Thumb>
          </Track>
        </Grid>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>");
        public static ScrollViewer TaskScroll()
        {
            var viewer = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, CanContentScroll = false };
            if (!SystemParameters.HighContrast)
            {
                viewer.Resources[typeof(ScrollBar)] = taskScrollbar;
                viewer.Resources[SystemParameters.VerticalScrollBarWidthKey] = 12.0;
            }
            return viewer;
        }

        public static Action Animate(Window win, List<ProgressLane> lanes)
        {
            var frameInterval = TimeSpan.FromMilliseconds(1000.0 / 30);
            var occlusionInterval = TimeSpan.FromMilliseconds(200);
            var timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = frameInterval };
            timer.Tick += (s, e) =>
            {
                if (win.WindowState == WindowState.Minimized || !win.IsVisible || lanes.Count == 0 || !SystemParameters.ClientAreaAnimation)
                    return;
                if (!Anchors.Exposed(win))
                {
                    if (timer.Interval != occlusionInterval) timer.Interval = occlusionInterval;
                    return;
                }
                if (timer.Interval != frameInterval) timer.Interval = frameInterval;
                foreach (var l in lanes)
                    if (l.NeedsFrame(ProgressLane.Now) && l.IsVisible && l.ActualWidth > 0 && l.TranslatePoint(new Point(0, l.ActualHeight), win).Y >= 0 && l.TranslatePoint(new Point(), win).Y <= win.ActualHeight)
                        l.InvalidateVisual();
            };
            Action sync = () =>
            {
                if (win.IsVisible && win.WindowState != WindowState.Minimized && lanes.Count > 0 && SystemParameters.ClientAreaAnimation)
                    timer.Start();
                else
                    timer.Stop();
            };
            win.IsVisibleChanged += (s, e) => sync();
            win.StateChanged += (s, e) => sync();
            win.Closed += (s, e) => timer.Stop();
            return sync;
        }

        public static UIElement Loading(Desktop d, bool ready, double amount)
        {
            var center = new Grid
            {
                Width = 32,
                Height = 32,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            center.Children.Add(new System.Windows.Shapes.Ellipse { Stroke = Line, StrokeThickness = 3 });
            var pen = ready ? Brushes.SeaGreen : Blue;
            double a = Math.Max(.05, Math.Min(.9999, amount)) * Math.PI * 2;
            var figure = new PathFigure
            {
                StartPoint = new Point(16, 2),
                IsClosed = false
            };
            figure.Segments.Add(new ArcSegment(new Point(16 + 14 * Math.Sin(a), 16 - 14 * Math.Cos(a)), new Size(14, 14), 0, a > Math.PI, SweepDirection.Clockwise, true));
            var arc = new System.Windows.Shapes.Path
            {
                Data = new PathGeometry(new[] { figure }),
                Stroke = pen,
                StrokeThickness = 3,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            };
            center.Children.Add(arc);
            if (ready)
            {
                var check = Text("✓", 17, true, pen);
                check.HorizontalAlignment = HorizontalAlignment.Center;
                center.Children.Add(check);
            }
            else if (SystemParameters.ClientAreaAnimation)
            {
                var spin = new RotateTransform(0, 16, 16);
                arc.RenderTransform = spin;
                spin.BeginAnimation(RotateTransform.AngleProperty, new System.Windows.Media.Animation.DoubleAnimation(0, 360, TimeSpan.FromSeconds(1)) { RepeatBehavior = System.Windows.Media.Animation.RepeatBehavior.Forever });
            }

            return center;
        }
    }

    sealed class Dashboard : Window
    {
        readonly Desktop d;
        readonly StackPanel side = new StackPanel(), sections = new StackPanel();
        readonly DockPanel details = new DockPanel
        {
            Margin = new Thickness(36, 28, 30, 22)
        };
        readonly ScrollViewer scroll = Ui.TaskScroll();
        readonly TaskSorting sorting;
        readonly List<ProgressLane> lanes = new List<ProgressLane>();
        readonly Action syncAnimation;
        public int Page;
        string[] Titles()
        {
            return new[]
            {
                d.T("全部任务", "All tasks"),
                Ui.Group(d, "agent"),
                Ui.Group(d, "mode"),
                d.T("设置 Settings", "Settings"),
                d.T("关于 OnTheWay", "About OnTheWay")
            };
        }

        public Dashboard(Desktop desktop)
        {
            d = desktop;
            Title = "OnTheWay";
            Width = 946;
            Height = 624;
            MinWidth = 720;
            MinHeight = 420;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Background = Brushes.White;
            FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI");
            var root = new DockPanel();
            Content = new System.Windows.Documents.AdornerDecorator { Child = root };
            var sidebar = new DockPanel
            {
                Width = 238,
                Background = Ui.ColorBrush("#ECECEC")
            };
            DockPanel.SetDock(sidebar, Dock.Left);
            root.Children.Add(sidebar);
            var foot = Ui.Text("@0xJayceChen", 11, false, Ui.ColorBrush("#999999"));
            foot.Margin = new Thickness(22, 12, 12, 18);
            DockPanel.SetDock(foot, Dock.Bottom);
            sidebar.Children.Add(foot);
            side.Margin = new Thickness(14, 16, 14, 0);
            sidebar.Children.Add(side);
            var divider = new Border
            {
                Width = 1,
                Background = Ui.Line
            };
            DockPanel.SetDock(divider, Dock.Left);
            root.Children.Add(divider);
            root.Children.Add(details);
            scroll.Content = sections;
            sorting = new TaskSorting(d,scroll,Refresh,this);
            syncAnimation = Ui.Animate(this, lanes);
            Refresh();
        }

        void Sidebar()
        {
            side.Children.Clear();
            var brand = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Margin = new Thickness(7, 4, 0, 10)
            };
            var logo = new System.Windows.Shapes.Path
            {
                Data = Geometry.Parse("M750 421 L820 421 C865 421 883 451 883 487 C883 582 824 666 743 704 C721 717 703 708 690 686 L649 618 C637 596 618 599 606 620 L572 686 C558 713 544 716 524 705 C431 661 370 579 370 480 C370 342 484 231 626 231 C695 231 756 258 801 301 C817 316 818 339 802 356 C788 372 767 371 752 356 C717 325 674 307 626 307 C526 307 447 387 447 480 C447 522 466 566 493 597 C504 610 522 611 534 594 L593 520 C610 499 637 499 654 521 L714 594 C727 612 744 613 757 594 C788 557 805 525 805 489 C805 480 803 480 795 480 L750 480 C709 480 709 421 750 421 Z"),
                Stretch = Stretch.Uniform,
                Width = 24,
                Height = 24,
                Fill = Brushes.Black
            };
            brand.Children.Add(logo);
            var title = Ui.Text("OnTheWay", 19, true);
            title.Margin = new Thickness(10, 0, 0, 0);
            brand.Children.Add(title);
            side.Children.Add(brand);
            Ui.Rule(side);
            string[] icons =
            {
                "\uE8FD",
                "\uE8F1",
                "\uE790",
                "\uE713",
                "\uE946"
            };
            var labels = Titles();
            for (int i = 0; i < labels.Length; i++)
            {
                int n = i;
                var row = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Margin = new Thickness(12, 0, 0, 0)
                };
                var glyph = Ui.Text(icons[i], 14);
                glyph.FontFamily = new FontFamily("Segoe MDL2 Assets");
                glyph.Width = 20;
                row.Children.Add(glyph);
                row.Children.Add(Ui.Text(labels[i]));
                var b = Ui.Button(row, () =>
                {
                    Page = n;
                    scroll.ScrollToTop();
                    Refresh();
                }, labels[i], Page == n ? Ui.ColorBrush("#DADADA") : null);
                b.Height = 38;
                b.Margin = new Thickness(0, 2, 0, 2);
                side.Children.Add(b);
            }
        }

        public void Refresh()
        {
            if (sorting.DeferRefresh()) return;
            sidebarUpdate();
            double offset = scroll.VerticalOffset;
            sections.Children.Clear();
            details.Children.Clear();
            lanes.Clear();
            var header = Ui.Text(Titles()[Page], 27, true);
            header.Margin = new Thickness(0, 0, 0, 12);
            DockPanel.SetDock(header, Dock.Top);
            details.Children.Add(header);
            if (Page == 0)
                Tasks();
            else
            {
                details.Children.Add(scroll);
                if (Page == 1)
                {
                    Note(d.T("为所选 Agent 显示独立浮窗，可同时开启多个。", "Show companion windows for any combination of Agents."));
                    Agents("agent");
                }

                if (Page == 2)
                    Modes();
                if (Page == 3)
                    Settings();
                if (Page == 4)
                    About();
            }

            scroll.ScrollToVerticalOffset(offset);
            syncAnimation();
        }

        string sidebarSignature = "";
        void sidebarUpdate()
        {
            string key = Page + "|" + d.English;
            if (key != sidebarSignature)
            {
                Sidebar();
                sidebarSignature = key;
            }
        }

        void Note(string value, bool bold = false)
        {
            var t = Ui.Text(value, bold ? 16 : 13, bold, bold ? Ui.Ink : Ui.Gray);
            t.TextWrapping = TextWrapping.Wrap;
            t.Margin = new Thickness(0, 8, 10, 8);
            sections.Children.Add(t);
        }

        void Choice(string name, bool on, bool enabled, Action action)
        {
            var row = new DockPanel
            {
                Margin = new Thickness(12, 0, 12, 0)
            };
            var knob = new Border
            {
                Width = 18,
                Height = 18,
                CornerRadius = new CornerRadius(9),
                Background = Brushes.White,
                HorizontalAlignment = on ? HorizontalAlignment.Right : HorizontalAlignment.Left,
                Margin = new Thickness(2)
            };
            var toggle = Ui.Box(knob, on ? Ui.Blue : Ui.ColorBrush("#BDBDBD"), 12);
            toggle.Width = 36;
            toggle.Height = 22;
            toggle.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(toggle, Dock.Right);
            row.Children.Add(toggle);
            row.Children.Add(Ui.Text(name));
            var b = Ui.Button(row, action, name, Ui.Panel);
            b.IsEnabled = enabled;
            b.Opacity = enabled ? 1 : .48;
            b.Height = 42;
            b.Margin = new Thickness(0, 4, 10, 4);
            sections.Children.Add(b);
        }

        void Agents(string kind)
        {
            foreach (var id in Files.Ids)
            {
                var list = kind == "sharing" ? d.Prefs.sources : kind == "agent" ? d.Prefs.agents : d.Prefs.launch;
                Choice(Files.Name(id), list.Contains(id), kind == "sharing" || d.Prefs.sources.Contains(id), () => d.Toggle(kind, id));
            }
        }

        void Settings()
        {
            foreach (var kind in new[]
            {
                "sharing",
                "launch",
                "floating",
                "language"
            }

            )
            {
                Ui.Rule(sections);
                Note(kind == "floating" ? d.T("浮窗显示", "Companion window visibility") : Ui.Group(d, kind), true);
                if (kind == "floating")
                    Choice(d.T("浮窗显示/隐藏", "Show / hide companion windows"), d.Prefs.floating, true, () => d.Toggle("floating", ""));
                else if (kind == "language")
                {
                    var c = new ComboBox
                    {
                        ItemsSource = new[]
                        {
                            "简体中文",
                            "English"
                        },
                        SelectedIndex = d.English ? 1 : 0,
                        Width = 160,
                        HorizontalAlignment = HorizontalAlignment.Left
                    };
                    c.SelectionChanged += (s, e) => d.Toggle("language", c.SelectedIndex == 1 ? "en" : "zh");
                    sections.Children.Add(c);
                }
                else
                    Agents(kind);
            }
        }

        void Modes()
        {
            var top = new DockPanel
            {
                Margin = new Thickness(0, 5, 10, 8)
            };
            var refresh = d.T("刷新Mode列表", "Refresh Mode list") + "  ↻";
            var button = Ui.Button(Ui.Text(refresh), d.Reload, refresh);
            DockPanel.SetDock(button, Dock.Right);
            top.Children.Add(button);
            var note = Ui.Text(d.T("选择一种进度条外观，应用于全部任务和浮窗。", "Choose an appearance for all tasks and companion windows."), 13, false, Ui.Gray);
            note.TextWrapping = TextWrapping.Wrap;
            top.Children.Add(note);
            sections.Children.Add(top);
            foreach (var m in d.Modes)
                Choice(d.ModeName(m), d.Mode.id == m.id, true, () => d.Toggle("mode", m.id));
            string folder = d.T("打开自定义Mode文件夹", "Open custom Mode folder") + "  ↗";
            var title = Ui.Text(folder);
            title.Margin = new Thickness(12, 0, 0, 0);
            var b = Ui.Button(title, () => Process.Start("explorer.exe", "\"" + Files.Custom + "\""), folder, Ui.Panel);
            b.Height = 42;
            b.Margin = new Thickness(0, 4, 10, 4);
            sections.Children.Add(b);
        }

        void About()
        {
            Note(d.T("让等待有迹可循", "See progress while you wait."));
            Note(d.T("为 Codex、Claude 和 DeepSeek Harness 的任务处理实现进度可视化。无论对话任务持续几分钟、数小时甚至几天，用户都能随时直观地了解 Agent 的任务推进状态。", "Visualize progress in Codex, Claude and DeepSeek Harness, whether your tasks run for minutes, hours or days."));
            Note(d.T("支持多 Agent、多任务并行展示，自定义排序与进度条 Mode。授权后读取本机任务记录，授权可随时撤回。进度百分比为估算值，随可用信息更新。", "Track tasks across Agents, reorder tasks and choose a progress Mode. Access to local records requires permission, which you can revoke at any time. Progress is estimated from available information."));
            Ui.Rule(sections);
            Note(d.T("隐私安全与资源开销", "Privacy and resource use"), true);
            Note(d.T("本机处理，不保存对话正文、不上传任务数据、不额外调用模型或消耗 Token。", "Processing stays on this computer. No conversation text is stored, no task data is uploaded, and no additional model calls or tokens are used."));
            Ui.Rule(sections);
            Note(d.T("独立开发", "Independently developed"), true);
            Note(d.T("由 @0xJayceChen 设计与开发。", "Designed and developed by @0xJayceChen."));
            Note("Contact Me — 0xjaycechen@gmail.com");
        }

        void Tasks()
        {
            var rows = Files.Ids.ToDictionary(id => id, id => d.Rows(id).ToArray());
            int count = rows.Values.Sum(r => r.Length);
            var total = Ui.Text(Ui.Count(d, count), 13, false, Ui.Gray);
            DockPanel.SetDock(total, Dock.Top);
            details.Children.Add(total);
            var tabs = new Grid
            {
                Height = 42,
                Margin = new Thickness(0, 8, 0, 8)
            };
            DockPanel.SetDock(tabs, Dock.Top);
            details.Children.Add(tabs);
            var groups = new Dictionary<string, FrameworkElement>();
            foreach (var id in Files.Ids)
            {
                int col = tabs.ColumnDefinitions.Count;
                string label = Files.Name(id) + " · " + Ui.Count(d, rows[id].Length);
                tabs.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(label.Length, GridUnitType.Star) });
                var text = Ui.Text(label, 12, false, Ui.Gray);
                text.HorizontalAlignment = HorizontalAlignment.Center;
                var b = Ui.Button(text, () =>
                {
                    FrameworkElement target;
                    if (groups.TryGetValue(id, out target))
                        scroll.ScrollToVerticalOffset(target.TranslatePoint(new Point(), sections).Y);
                }, label);
                Grid.SetColumn(b, col);
                tabs.Children.Add(b);
                if (col > 0)
                {
                    var line = new Border
                    {
                        Width = 1,
                        Height = 16,
                        Background = Ui.Line,
                        HorizontalAlignment = HorizontalAlignment.Left,
                        IsHitTestVisible = false
                    };
                    Grid.SetColumn(line, col);
                    tabs.Children.Add(line);
                }
            }

            if (count == 0)
            {
                bool loading = d.Prefs.sources.Any(id => !d.State.sources.ContainsKey(id) || d.State.sources[id].status == "loading");
                if (loading)
                    details.Children.Add(Ui.Loading(d, false, .6));
                else
                {
                    var p = new StackPanel
                    {
                        VerticalAlignment = VerticalAlignment.Center,
                        HorizontalAlignment = HorizontalAlignment.Center
                    };
                    var h = Ui.Text(d.T("暂无进行中的任务", "No active tasks"), 16, true);
                    h.HorizontalAlignment = HorizontalAlignment.Center;
                    p.Children.Add(h);
                    p.Children.Add(Ui.Text(d.T("Agent 开始任务后，进度会显示在这里", "Progress appears here when an Agent starts a task."), 13, false, Ui.Gray));
                    details.Children.Add(p);
                }

                return;
            }

            details.Children.Add(scroll);
            foreach (var id in Files.Ids.Where(id => rows[id].Length > 0))
            {
                var heading = Ui.Text(Files.Name(id) + " · " + Ui.Count(d, rows[id].Length), 16, true);
                heading.Margin = new Thickness(0, 9, 0, 7);
                sections.Children.Add(heading);
                groups[id] = heading;
                foreach (var task in rows[id])
                {
                    var p = new StackPanel
                    {
                        Background = Brushes.Transparent,
                        Margin = new Thickness(2, 6, 12, 2)
                    };
                    sorting.Attach(p, task);
                    sections.Children.Add(p);
                    var top = new DockPanel();
                    p.Children.Add(top);
                    FrameworkElement status = task.status == "waiting" ? (FrameworkElement)Ui.Badge(d, Ui.State(d, "waiting")) : Ui.Text((task.approximate ? "≈" : "") + task.percent + "%");
                    DockPanel.SetDock(status, Dock.Right);
                    top.Children.Add(status);
                    var title = Ui.Text(task.title, 14, true);
                    title.ToolTip = task.title;
                    top.Children.Add(title);
                    p.Children.Add(Ui.Text(Files.Name(id) + " · " + Ui.State(d, task.status), 11, false, Ui.Gray));
                    var bar = Ui.Lane(d, task, true);
                    lanes.Add(bar);
                    p.Children.Add(bar);
                    Ui.Rule(p);
                }
            }

            sections.Children.Add(new Border { Height = Math.Max(0, scroll.ViewportHeight - 65) });
        }
    }

    sealed class Companion : Window
    {
        bool compact;
        double rowHeight = 32;
        readonly Desktop d;
        readonly string id;
        readonly List<ProgressLane> lanes = new List<ProgressLane>();
        readonly Grid root = new Grid();
        readonly StackPanel rows = new StackPanel();
        readonly TextBlock title;
        readonly ScrollViewer scroll;
        readonly TaskSorting sorting;
        readonly Grid body = new Grid();
        readonly System.Windows.Documents.AdornerDecorator scrollLayer = new System.Windows.Documents.AdornerDecorator();
        readonly Action syncAnimation;
        bool verified, success;
        public bool Moving;
        public string PlacedEdge;
        public double ContentHeight = 78;
        Anchors.Borders resizing;
        System.Drawing.Rectangle resizeStart;
        System.Drawing.Point resizePointer;
        double resizeOffset;
        bool resized;
        public Companion(Desktop desktop, string source)
        {
            d = desktop;
            id = source;
            Title = "OnTheWay · " + Files.Name(id);
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = false;
            ShowActivated = false;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            double w;
            Width = d.Prefs.widths.TryGetValue(id, out w) ? w : 382;
            MinWidth = 112;
            MinHeight = 64;
            MaxHeight = 700;
            MaxWidth = 750;
            Height = 82;
            var frame = Ui.Box(root, Ui.ColorBrush("#F2F2F2"), 10, 8);
            frame.BorderBrush = Ui.Line;
            frame.BorderThickness = new Thickness(1);
            Content = frame;
            root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(23) });
            root.RowDefinitions.Add(new RowDefinition());
            var header = new DockPanel
            {
                Background = Brushes.Transparent
            };
            root.Children.Add(header);
            foreach (var a in new[]
            {
                "×",
                "−"
            }

            )
            {
                var b = Ui.Button(Ui.Text(a, 15, true), () => d.Hide(id), a);
                b.Width = 24;
                DockPanel.SetDock(b, Dock.Right);
                header.Children.Add(b);
            }

            title = Ui.Text("", 12, true);
            header.Children.Add(title);
            System.Drawing.Point grab = System.Drawing.Point.Empty, start = System.Drawing.Point.Empty;
            bool dragged = false;
            header.MouseLeftButtonDown += (s, e) =>
            {
                Anchors.RECT frameRect;
                var helper = new WindowInteropHelper(this);
                if (helper.Owner == IntPtr.Zero || !Anchors.GetWindowRect(helper.Handle, out frameRect))
                    return;
                start = System.Windows.Forms.Control.MousePosition;
                grab = new System.Drawing.Point(start.X - frameRect.Left, start.Y - frameRect.Top);
                dragged = false;
                Moving = header.CaptureMouse();
                e.Handled = Moving;
            };
            Action placeAtPointer = () =>
            {
                var p = System.Windows.Forms.Control.MousePosition;
                if (!dragged && Math.Abs(p.X - start.X) + Math.Abs(p.Y - start.Y) < 4)
                    return;
                if (d.Position(this, id, new WindowInteropHelper(this).Owner, p, grab))
                    dragged = true;
            };
            header.MouseMove += (s, e) =>
            {
                if (header.IsMouseCaptured && e.LeftButton == MouseButtonState.Pressed)
                    placeAtPointer();
            };
            header.MouseLeftButtonUp += (s, e) =>
            {
                if (!header.IsMouseCaptured) return;
                placeAtPointer();
                header.ReleaseMouseCapture();
            };
            header.LostMouseCapture += (s, e) =>
            {
                if (e.OriginalSource != header)
                    return;
                Moving = false;
                if (dragged)
                    Files.Save(d.Prefs);
            };
            Grid.SetRow(body, 1);
            root.Children.Add(body);
            scroll = Ui.TaskScroll();
            scroll.Padding = new Thickness(0);
            scroll.BorderThickness = new Thickness(0);
            scroll.VerticalScrollBarVisibility = ScrollBarVisibility.Disabled;
            scroll.Content = rows;
            scrollLayer.Child = scroll;
            body.SizeChanged += (s, e) =>
            {
                bool narrow = e.NewSize.Width > 0 && e.NewSize.Width + 18 < 320;
                if (e.WidthChanged && narrow != compact)
                {
                    compact = narrow;
                    Refresh();
                }
                if (e.HeightChanged) UpdateTaskScrolling();
            };
            sorting = new TaskSorting(d,scroll,Refresh,this);
            PreviewMouseLeftButtonDown += BeginResize;
            PreviewMouseMove += UpdateResize;
            PreviewMouseLeftButtonUp += (s, e) =>
            {
                if (resizing == Anchors.Borders.None) return;
                e.Handled = true;
                ReleaseMouseCapture();
            };
            LostMouseCapture += (s, e) =>
            {
                if (e.OriginalSource != this || resizing == Anchors.Borders.None) return;
                if (resized)
                {
                    if ((resizing & (Anchors.Borders.Left | Anchors.Borders.Right)) != 0)
                        d.Prefs.widths[id] = Width;
                    if ((resizing & (Anchors.Borders.Top | Anchors.Borders.Bottom)) != 0)
                        d.Prefs.heights[id] = Height;
                    d.Prefs.edge[id] = PlacedEdge;
                    d.Prefs.alongOffset[id] = resizeOffset;
                    Files.Save(d.Prefs);
                }
                resizing = Anchors.Borders.None;
                Moving = false;
                Mouse.UpdateCursor();
            };
            AddHandler(Mouse.QueryCursorEvent, new QueryCursorEventHandler(ShowResizeCursor), true);
            syncAnimation = Ui.Animate(this, lanes);
            Closing += (s, e) =>
            {
                if (!d.Exiting)
                {
                    e.Cancel = true;
                    d.Hide(id);
                }
            };
        }

        Anchors.Borders BorderAt(Point p)
        {
            return Anchors.ResizeBorders(PlacedEdge, p.X, p.Y, ActualWidth, ActualHeight);
        }

        void ShowResizeCursor(object sender, QueryCursorEventArgs e)
        {
            var hit = resizing != Anchors.Borders.None ? resizing : BorderAt(e.GetPosition(this));
            if (hit == Anchors.Borders.None || (Moving && resizing == Anchors.Borders.None)) return;
            switch (hit)
            {
                case Anchors.Borders.Left:
                case Anchors.Borders.Right: e.Cursor = Cursors.SizeWE; break;
                case Anchors.Borders.Top:
                case Anchors.Borders.Bottom: e.Cursor = Cursors.SizeNS; break;
                case Anchors.Borders.Top | Anchors.Borders.Left:
                case Anchors.Borders.Bottom | Anchors.Borders.Right: e.Cursor = Cursors.SizeNWSE; break;
                default: e.Cursor = Cursors.SizeNESW; break;
            }
            e.Handled = true;
        }

        void BeginResize(object sender, MouseButtonEventArgs e)
        {
            var hit = BorderAt(e.GetPosition(this));
            Anchors.RECT r;
            if (hit == Anchors.Borders.None || !Anchors.GetWindowRect(new WindowInteropHelper(this).Handle, out r) || !CaptureMouse())
                return;
            resizing = hit;
            Moving = true;
            resized = false;
            resizeStart = System.Drawing.Rectangle.FromLTRB(r.Left,r.Top,r.Right,r.Bottom);
            resizePointer = System.Windows.Forms.Control.MousePosition;
            e.Handled = true;
        }

        void UpdateResize(object sender, MouseEventArgs e)
        {
            if (resizing == Anchors.Borders.None || !IsMouseCaptured) return;
            var p = System.Windows.Forms.Control.MousePosition;
            var delta = new System.Drawing.Point(p.X - resizePointer.X, p.Y - resizePointer.Y);
            if (delta.X == 0 && delta.Y == 0 && !resized) return;
            double offset;
            if (d.Resize(this, resizeStart, resizing, delta, out offset))
            {
                resized = true;
                resizeOffset = offset;
            }
            e.Handled = true;
        }

        void UpdateTaskScrolling()
        {
            // Compare the rows and their viewport in physical pixels, including at fractional DPI.
            double scale = VisualTreeHelper.GetDpi(body).DpiScaleY;
            bool overflows = Math.Round(rows.Children.Count * rowHeight * scale) > Math.Round(body.ActualHeight * scale);
            var visibility = overflows ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled;
            if (scroll.VerticalScrollBarVisibility != visibility)
                scroll.VerticalScrollBarVisibility = visibility;
        }

        public void Refresh()
        {
            if (sorting.DeferRefresh()) return;
            var tasks = d.Rows(id).ToArray();
            title.Text = Files.Name(id) + " · " + Ui.Count(d, tasks.Length);
            Source source;
            bool ready = d.State.sources.TryGetValue(id, out source) && source.status == "ready";
            if (ready && !verified)
            {
                verified = true;
                success = true;
                var timer = new DispatcherTimer
                {
                    Interval = TimeSpan.FromMilliseconds(330)
                };
                timer.Tick += (s, e) =>
                {
                    timer.Stop();
                    success = false;
                    Refresh();
                };
                timer.Start();
            }

            rows.Children.Clear();
            lanes.Clear();
            rowHeight = compact && tasks.Length > 0 ? 36 + ProgressLane.LaneHeight(d.Mode.renderer) : 32;
            ContentHeight = 46 + Math.Max(1, Math.Min(tasks.Length, 8)) * rowHeight;
            if (!verified || success)
            {
                body.Children.Clear();
                body.Children.Add(Ui.Loading(d, success, success ? 1 : source == null ? .35 : Math.Max(.12, source.progress)));
                syncAnimation();
                return;
            }

            if (tasks.Length == 0)
            {
                body.Children.Clear();
                var t = Ui.Text(d.T("暂无进行中的任务", "No active tasks"), 12, false, Ui.Gray);
                t.HorizontalAlignment = HorizontalAlignment.Center;
                body.Children.Add(t);
                syncAnimation();
                return;
            }

            if (scrollLayer.Parent != body)
            {
                body.Children.Clear();
                body.Children.Add(scrollLayer);
            }
            foreach (var task in tasks)
            {
                var grid = new Grid
                {
                    Height = rowHeight,
                    Background = Brushes.Transparent,
                    Margin = new Thickness(3, 0, 5, 0)
                };
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(2, GridUnitType.Star) });
                if (!compact)
                    grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(3, GridUnitType.Star) });
                else
                {
                    grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
                    grid.RowDefinitions.Add(new RowDefinition());
                }
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var name = Ui.Text(task.title, 12);
                name.ToolTip = task.title;
                grid.Children.Add(name);
                var lane = Ui.Lane(d, task);
                lanes.Add(lane);
                if (compact)
                {
                    Grid.SetRow(lane, 1);
                    Grid.SetColumnSpan(lane, 2);
                }
                else
                {
                    Grid.SetColumn(lane, 1);
                    lane.Margin = new Thickness(8, 0, 8, 0);
                }
                grid.Children.Add(lane);
                if (task.status == "waiting")
                {
                    var label = Ui.Badge(d, Ui.State(d, "waiting"));
                    var text = (TextBlock)label.Child;
                    var measure = Ui.Text(task.title, 12);
                    measure.Measure(new Size(double.PositiveInfinity, 40));
                    double full = measure.DesiredSize.Width;
                    label.Measure(new Size(double.PositiveInfinity, 40));
                    double badge = label.DesiredSize.Width;
                    grid.SizeChanged += (s, e) => text.Text = compact && grid.ActualWidth - badge < full ? "↵" : Ui.State(d, "waiting");
                    Grid.SetColumn(label, compact ? 1 : 2);
                    grid.Children.Add(label);
                }
                else
                {
                    var val = Ui.Text(task.status == "failed" ? Ui.State(d, "failed") : (task.approximate ? "≈" : "") + task.percent + "%", 12);
                    Grid.SetColumn(val, compact ? 1 : 2);
                    grid.Children.Add(val);
                }

                sorting.Attach(grid, task);
                rows.Children.Add(grid);
            }

            UpdateTaskScrolling();
            syncAnimation();
        }
    }
}
