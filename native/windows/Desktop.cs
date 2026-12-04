using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text;
using System.Threading;
using System.Windows;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace OnTheWay
{
    sealed class Desktop
    {
        public Settings Prefs;
        public List<Skin> Modes;
        public Snapshot State = new Snapshot();
        public readonly Dictionary<string, Companion> Floats = new Dictionary<string, Companion>();
        public readonly HashSet<string> Hidden = new HashSet<string>();
        public readonly Dictionary<string, Tuple<double, double>> Motion = new Dictionary<string, Tuple<double, double>>();
        Dashboard main;
        Forms.NotifyIcon tray;
        Process worker;
        DispatcherTimer follow, retry, expire;
        DateTime nextDiscovery;
        Dictionary<string, IntPtr> anchors = new Dictionary<string, IntPtr>();
        bool exiting;
        public bool Exiting
        {
            get
            {
                return exiting;
            }
        }

        EventWaitHandle openEvent;
        RegisteredWaitHandle openRegistration;
        public bool English
        {
            get
            {
                return Prefs.language == "en";
            }
        }

        public string T(string zh, string en)
        {
            return English ? en : zh;
        }

        public Skin Mode
        {
            get
            {
                return Modes.FirstOrDefault(m => m.id == Prefs.mode) ?? Modes.First();
            }
        }

        public string ModeName(Skin s)
        {
            string[] ids =
            {
                "classic",
                "pacman",
                "dj",
                "flow",
                "milkfrog",
                "dna",
                "ecg"
            }, labels =
            {
                "Classic",
                "Pac-Man",
                "Rhythm",
                "Flow",
                "Milk Frog",
                "DNA",
                "ECG"
            };
            int i = Array.IndexOf(ids, s.id);
            return English && i >= 0 ? labels[i] : s.name;
        }

        public IEnumerable<TaskRow> Rows(string id)
        {
            if (!Prefs.sources.Contains(id))
                return Enumerable.Empty<TaskRow>();
            string[] order;
            if (!Prefs.order.TryGetValue(id, out order))
                order = new string[0];
            return State.tasks.Where(t => t.source == id).OrderBy(t =>
            {
                int i = Array.IndexOf(order, t.key);
                return i < 0 ? Int32.MaxValue : i;
            });
        }

        public bool Reorder(string id, TaskRow dragged, string relativeKey, bool after)
        {
            var current = Rows(id).ToArray();
            if (!current.Any(t => t.key == dragged.key && t.identity == dragged.identity) || dragged.key == relativeKey)
                return false;
            var order = current.Select(t => t.key).ToList();
            order.Remove(dragged.key);
            int at = order.IndexOf(relativeKey);
            if (at < 0) return false;
            order.Insert(at + (after ? 1 : 0), dragged.key);
            if (order.SequenceEqual(current.Select(t => t.key))) return false;
            string[] prior;
            if (Prefs.order.TryGetValue(id,out prior))
                order.AddRange(prior.Except(order).ToArray());
            Prefs.order[id] = order.ToArray();
            Files.Save(Prefs);
            UpdateViews();
            return true;
        }

        public void Start(bool background)
        {
            Prefs = Files.Load();
            Modes = Files.Skins();
            if (!Modes.Any())
                throw new InvalidDataException("Built-in Modes are missing.");
            openEvent = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\OnTheWay.Open");
            openRegistration = ThreadPool.RegisterWaitForSingleObject(openEvent, delegate
            {
                Application.Current.Dispatcher.BeginInvoke(new Action(Open));
            }, null, -1, false);
            tray = new Forms.NotifyIcon
            {
                Icon = System.Drawing.Icon.ExtractAssociatedIcon(Path.Combine(Files.Root, "OnTheWay.exe")),
                Text = "OnTheWay",
                Visible = true
            };
            tray.MouseClick += (s, e) =>
            {
                if (e.Button == Forms.MouseButtons.Left)
                    Open();
            };
            if (!Prefs.decided)
                Consent();
            else
                Files.Save(Prefs);
            Menu();
            StartWorker();
            if (!background)
                Open();
            follow = new DispatcherTimer
            {
                Interval = TimeSpan.FromMilliseconds(160)
            };
            follow.Tick += (s, e) => Follow();
            follow.Start();
        }

        public void Consent()
        {
            var picks = Ui.Consent(this);
            Prefs.decided = true;
            foreach (var id in Files.Ids)
                SetConsent(id, picks.Contains(id));
            Save(true);
        }

        public void SetConsent(string id, bool allowed)
        {
            bool was = Prefs.sources.Contains(id);
            Set(Prefs.sources, id, allowed);
            if (!allowed || !was)
            {
                Set(Prefs.agents, id, allowed);
                Set(Prefs.launch, id, allowed);
            }
        }

        static void Set(List<string> list, string id, bool on)
        {
            list.RemoveAll(x => x == id);
            if (on)
                list.Add(id);
        }

        public void Toggle(string kind, string id)
        {
            if (kind == "sharing")
                SetConsent(id, !Prefs.sources.Contains(id));
            if (kind == "agent" && Prefs.sources.Contains(id))
                Set(Prefs.agents, id, !Prefs.agents.Contains(id));
            if (kind == "launch" && Prefs.sources.Contains(id))
                Set(Prefs.launch, id, !Prefs.launch.Contains(id));
            if (kind == "floating")
            {
                Prefs.floating = !Prefs.floating;
                Hidden.Clear();
            }

            if (kind == "mode")
                Prefs.mode = id;
            if (kind == "language")
                Prefs.language = id;
            if (kind == "sharing")
            {
                StopWorker();
                Receive(new Snapshot());
            }

            Save(kind == "sharing" || kind == "launch");
            if (kind == "sharing")
                StartWorker();
        }

        void Save(bool registration)
        {
            Files.Save(Prefs);
            if (registration)
            {
                Files.Register(Prefs);
                if (Prefs.launch.Intersect(Prefs.sources).Any())
                    Program.Spawn("--watch");
            }

            Menu();
            UpdateViews();
            Follow();
        }

        public void Reload()
        {
            Modes = Files.Skins();
            Menu();
            UpdateViews();
        }

        public void Open()
        {
            if (exiting)
                return;
            if (main == null)
            {
                main = new Dashboard(this);
                main.Closed += (s, e) => main = null;
            }

            main.Show();
            if (main.WindowState == WindowState.Minimized)
                main.WindowState = WindowState.Normal;
            main.Activate();
        }

        void UpdateViews()
        {
            if (main != null)
                main.Refresh();
            foreach (var f in Floats.Values)
                f.Refresh();
        }

        void Receive(Snapshot snap)
        {
            foreach (var next in snap.tasks)
            {
                var old = State.tasks.FirstOrDefault(t => t.identity == next.identity);
                if (old == null || old.percent != next.percent)
                    Motion[next.identity] = Tuple.Create(old == null ? next.percent : old.percent, ProgressLane.Now);
            }

            var keys = new HashSet<string>(snap.tasks.Select(t => t.identity));
            foreach (var key in Motion.Keys.Where(k => !keys.Contains(k)).ToArray())
                Motion.Remove(key);
            State = snap;
            if (main != null && main.Page == 0)
                main.Refresh();
            foreach (var f in Floats.Values)
                f.Refresh();
            if (expire != null)
                expire.Stop();
            var due = snap.tasks.Where(t => t.until > 0).Select(t => t.until).DefaultIfEmpty(0).Min();
            if (due > 0)
            {
                expire = new DispatcherTimer
                {
                    Interval = TimeSpan.FromMilliseconds(Math.Max(1, due - DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()))
                };
                expire.Tick += (s, e) =>
                {
                    expire.Stop();
                    State.tasks = State.tasks.Where(t => t.until == 0 || t.until > DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()).ToArray();
                    Receive(State);
                };
                expire.Start();
            }
        }

        void StartWorker()
        {
            if (exiting || worker != null || !Prefs.sources.Any())
                return;
            var start = new ProcessStartInfo(Path.Combine(Files.Root, "runtime", "node.exe"), "\"" + Path.Combine(Files.Root, "native", "windows", "service.mjs") + "\" \"" + Files.Data + "\"")
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                StandardOutputEncoding = Encoding.UTF8
            };
            var p = new Process
            {
                StartInfo = start,
                EnableRaisingEvents = true
            };
            p.OutputDataReceived += (s, e) =>
            {
                if (e.Data != null)
                    Application.Current.Dispatcher.BeginInvoke(new Action(() =>
                    {
                        if (worker == p)
                        {
                            var snapshot = Files.Json.Deserialize<Snapshot>(e.Data);
                            if (snapshot != null)
                                Receive(snapshot);
                        }
                    }));
            };
            p.Exited += (s, e) => Application.Current.Dispatcher.BeginInvoke(new Action(() =>
            {
                if (worker != p)
                    return;
                worker = null;
                p.Dispose();
                Receive(new Snapshot());
                if (!exiting)
                {
                    retry = new DispatcherTimer
                    {
                        Interval = TimeSpan.FromSeconds(3)
                    };
                    retry.Tick += (a, b) =>
                    {
                        retry.Stop();
                        StartWorker();
                    };
                    retry.Start();
                }
            }));
            worker = p;
            p.Start();
            p.BeginOutputReadLine();
        }

        void StopWorker()
        {
            if (retry != null)
                retry.Stop();
            var p = worker;
            worker = null;
            if (p == null)
                return;
            try
            {
                p.StandardInput.Close();
                if (!p.WaitForExit(1800))
                    p.Kill();
            }
            catch (InvalidOperationException)
            {
            }
            finally
            {
                p.Dispose();
            }
        }

        void Menu()
        {
            if (tray == null)
                return;
            var menu = new Forms.ContextMenuStrip();
            Action<string, Action> item = (label, act) => menu.Items.Add(label, null, (s, e) => act());
            item(Prefs.floating && Hidden.Count == 0 ? T("隐藏悬浮窗", "Hide companion windows") : T("显示悬浮窗", "Show companion windows"), () =>
            {
                if (Hidden.Count > 0)
                {
                    Prefs.floating = true;
                    Hidden.Clear();
                    Save(false);
                }
                else
                    Toggle("floating", "");
            });
            foreach (var kind in new[]
            {
                "agent",
                "launch",
                "mode",
                "sharing",
                "language"
            }

            )
            {
                var group = new Forms.ToolStripMenuItem(Ui.Group(this, kind));
                menu.Items.Add(group);
                IEnumerable<string> choices = kind == "mode" ? Modes.Select(x => x.id) : kind == "language" ? new[]
                {
                    "zh",
                    "en"
                }

                : Files.Ids;
                foreach (var id in choices)
                {
                    string label = kind == "mode" ? ModeName(Modes.First(x => x.id == id)) : kind == "language" ? (id == "zh" ? "简体中文" : "English") : Files.Name(id);
                    var option = new Forms.ToolStripMenuItem(label);
                    option.Checked = kind == "mode" ? Mode.id == id : kind == "language" ? Prefs.language == id : kind == "agent" ? Prefs.agents.Contains(id) : kind == "launch" ? Prefs.launch.Contains(id) : Prefs.sources.Contains(id);
                    option.Enabled = (kind != "agent" && kind != "launch") || Prefs.sources.Contains(id);
                    option.Click += (s, e) => Toggle(kind, id);
                    group.DropDownItems.Add(option);
                }

                if (kind == "mode")
                {
                    group.DropDownItems.Add(new Forms.ToolStripSeparator());
                    group.DropDownItems.Add(T("打开自定义Mode文件夹", "Open custom Mode folder"), null, (s, e) => Process.Start("explorer.exe", "\"" + Files.Custom + "\""));
                    group.DropDownItems.Add(T("刷新Mode列表", "Refresh Mode list"), null, (s, e) => Reload());
                }
            }

            menu.Items.Add(new Forms.ToolStripSeparator());
            item(T("退出 OnTheWay", "Quit OnTheWay"), Quit);
            var old = tray.ContextMenuStrip;
            tray.ContextMenuStrip = menu;
            if (old != null)
                old.Dispose();
        }

        public void Hide(string id)
        {
            Hidden.Add(id);
            Floats[id].Hide();
            Menu();
        }

        public bool Resize(Companion win, System.Drawing.Rectangle start, Anchors.Borders hit, System.Drawing.Point delta, out double offset)
        {
            return Anchors.Resize(win, new System.Windows.Interop.WindowInteropHelper(win).Owner, start, hit, delta, out offset);
        }

        public bool Position(Companion f, string id, IntPtr host, System.Drawing.Point pointer, System.Drawing.Point? grab)
        {
            string edge;
            Prefs.edge.TryGetValue(id, out edge);
            double fraction, width, offset;
            if (!Prefs.along.TryGetValue(id, out fraction))
                fraction = .5;
            if (!Prefs.widths.TryGetValue(id, out width))
                width = 382;
            double height;
            if (!Prefs.heights.TryGetValue(id, out height))
                height = f.ContentHeight;
            string side;
            double placedOffset;
            if (!Anchors.Place(f, host, grab.HasValue ? f.PlacedEdge : edge, fraction,
                Prefs.alongOffset.TryGetValue(id, out offset) ? (double?)offset : null, width, height,
                pointer, grab, out side, out placedOffset))
                return false;
            f.PlacedEdge = side;
            if (grab.HasValue)
            {
                Prefs.edge[id] = side;
                Prefs.alongOffset[id] = placedOffset;
            }
            return true;
        }

        void Follow()
        {
            if (exiting)
                return;
            if (DateTime.UtcNow >= nextDiscovery)
            {
                anchors = Prefs.floating && Prefs.sources.Intersect(Prefs.agents).Any() ? Anchors.Find() : new Dictionary<string, IntPtr>();
                nextDiscovery = DateTime.UtcNow.AddSeconds(1);
            }

            foreach (string id in Files.Ids)
            {
                Companion f;
                Floats.TryGetValue(id, out f);
                IntPtr host;
                if (!Prefs.floating || !Prefs.sources.Contains(id) || !Prefs.agents.Contains(id) || Hidden.Contains(id) || !anchors.TryGetValue(id, out host))
                {
                    if (f != null && f.IsVisible)
                        f.Hide();
                    continue;
                }

                if (f == null)
                {
                    f = new Companion(this, id);
                    Floats.Add(id, f);
                    f.Refresh();
                }

                if (f.Moving)
                    continue;
                if (Position(f, id, host, System.Drawing.Point.Empty, null))
                {
                    if (!f.IsVisible)
                        f.Show();
                }
                else if (f.IsVisible)
                    f.Hide();
            }
        }

        public void Quit()
        {
            exiting = true;
            if (follow != null)
                follow.Stop();
            if (expire != null)
                expire.Stop();
            StopWorker();
            if (openRegistration != null)
                openRegistration.Unregister(null);
            if (openEvent != null)
                openEvent.Dispose();
            tray.Visible = false;
            tray.Dispose();
            Application.Current.Shutdown();
        }
    }

    static class Program
    {
        public static void Spawn(string arg)
        {
            Process.Start(new ProcessStartInfo(Path.Combine(Files.Root, "OnTheWay.exe"), arg) { UseShellExecute = false });
        }

        [STAThread]
        public static int Main(string[] args)
        {
            try
            {
                Anchors.SetProcessDpiAwarenessContext(new IntPtr(-4));
                bool watch = args.Contains("--watch"), owned;
                using (var mutex = new Mutex(true, watch ? @"Local\OnTheWay.Watcher" : @"Local\OnTheWay.Desktop", out owned))
                {
                    if (!owned)
                    {
                        if (!watch && !args.Contains("--agent"))
                            try
                            {
                                using (var e = EventWaitHandle.OpenExisting(@"Local\OnTheWay.Open"))
                                    e.Set();
                            }
                            catch (WaitHandleCannotBeOpenedException)
                            {
                            }

                        return 0;
                    }

                    if (watch)
                    {
                        var previous = new HashSet<IntPtr>();
                        for (;;)
                        {
                            var prefs = Files.Load();
                            var allowed = prefs.sources.Intersect(prefs.launch).ToArray();
                            if (!allowed.Any())
                                return 0;
                            var current = Anchors.Find().Where(x => allowed.Contains(x.Key)).Select(x => x.Value).ToArray();
                            if (current.Any(h => !previous.Contains(h)))
                                Spawn("--agent");
                            previous = new HashSet<IntPtr>(current);
                            Thread.Sleep(3000);
                        }
                    }

                    bool background = args.Contains("--agent");
                    if (background && !Files.Load().sources.Intersect(Files.Load().launch).Any())
                        return 0;
                    var app = new Application
                    {
                        ShutdownMode = ShutdownMode.OnExplicitShutdown
                    };
                    var desktop = new Desktop();
                    desktop.Start(background);
                    return app.Run();
                }
            }
            catch (Exception e)
            {
                MessageBox.Show(e.Message, "OnTheWay", MessageBoxButton.OK, MessageBoxImage.Error);
                return 1;
            }
        }
    }
}
