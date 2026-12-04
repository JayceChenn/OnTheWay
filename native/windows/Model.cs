using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Web.Script.Serialization;
using System.Windows.Media;
using Microsoft.Win32;

namespace OnTheWay
{
    public class Source
    {
        public string status { get; set; }
        public double progress { get; set; }
    }

    public class TaskRow
    {
        public string key, source, title, status, identity, basis;
        public double percent;
        public bool approximate, stale;
        public long until;
    }

    public class Snapshot
    {
        public TaskRow[] tasks = new TaskRow[0];
        public Dictionary<string, Source> sources = new Dictionary<string, Source>();
    }

    public class Settings
    {
        public bool decided, floating = true;
        public string language = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh" ? "zh" : "en";
        public string mode = "classic";
        public List<string> sources = new List<string>(), agents = new List<string>(), launch = new List<string>();
        public Dictionary<string, string[]> order = new Dictionary<string, string[]>();
        public Dictionary<string, string> edge = new Dictionary<string, string>();
        public Dictionary<string, double> widths = new Dictionary<string, double>();
        public Dictionary<string, double> heights = new Dictionary<string, double>();
        public Dictionary<string, double> alongOffset = new Dictionary<string, double>();
        public Dictionary<string, double> along = new Dictionary<string, double>();
    }

    public class ConsentRecord
    {
        public int version;
        public bool decided;
        public string[] sources;
    }

    public class Skin
    {
        public int schemaVersion;
        public string id, name, renderer, trackLight = "#D9DCE3", trackDark = "#363944";
        public string[] colors;
        public double speed = 1, spacing = 8;
    }

    static class Files
    {
        public static readonly string Root = AppDomain.CurrentDomain.BaseDirectory;
        public static readonly string Data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OnTheWay");
        public static readonly string Custom = Path.Combine(Data, "Modes");
        public static readonly string[] Ids =
        {
            "codex",
            "claude",
            "deepseek"
        };
        public static readonly string[] Names =
        {
            "Codex",
            "Claude",
            "DeepSeek Harness"
        };
        public static readonly JavaScriptSerializer Json = new JavaScriptSerializer
        {
            MaxJsonLength = 16 * 1024 * 1024
        };
        public static string Name(string id)
        {
            return Names[Array.IndexOf(Ids, id)];
        }

        public static T Read<T>(string path)
            where T : class, new()
        {
            try
            {
                return Json.Deserialize<T>(File.ReadAllText(path)) ?? new T();
            }
            catch (IOException)
            {
                return new T();
            }
            catch (ArgumentException)
            {
                return new T();
            }
            catch (InvalidOperationException)
            {
                return new T();
            }
        }

        public static Settings Load()
        {
            var s = Read<Settings>(Path.Combine(Data, "settings.json"));
            var consent = Read<ConsentRecord>(Path.Combine(Data, "sharing.json"));
            s.decided = consent.version == 1 && consent.decided;
            s.sources = (consent.sources ?? new string[0]).Intersect(Ids).Where(x => s.decided).ToList();
            s.launch = (s.launch ?? new List<string>()).Intersect(s.sources).ToList();
            s.agents = (s.agents ?? new List<string>()).Intersect(s.sources).ToList();
            return s;
        }

        static void Write(string file, object value)
        {
            string path = Path.Combine(Data, file), temp = path + ".new";
            File.WriteAllText(temp, Json.Serialize(value), new System.Text.UTF8Encoding(false));
            if (File.Exists(path))
                File.Replace(temp, path, null);
            else
                File.Move(temp, path);
        }

        public static void Save(Settings s)
        {
            Directory.CreateDirectory(Data);
            Write("sharing.json", new { version = 1, decided = s.decided, sources = s.sources });
            Write("settings.json", s);
        }

        public static void Register(Settings s)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run"))
            {
                if (s.decided && s.launch.Intersect(s.sources).Any())
                    key.SetValue("OnTheWay", "\"" + Path.Combine(Root, "OnTheWay.exe") + "\" --watch");
                else
                    key.DeleteValue("OnTheWay", false);
            }
        }

        public static List<Skin> Skins()
        {
            Directory.CreateDirectory(Custom);
            var list = new List<Skin>();
            foreach (var dir in new[]
            {
                Path.Combine(Root, "skins", "builtin"),
                Custom
            }

            )
            {
                foreach (var path in Directory.GetFiles(dir, "*.json").OrderBy(p => p, StringComparer.OrdinalIgnoreCase))
                {
                    if (new FileInfo(path).Length > 16384)
                        continue;
                    var s = Read<Skin>(path);
                    if (s.schemaVersion != 1 || String.IsNullOrWhiteSpace(s.id) || String.IsNullOrWhiteSpace(s.name) || !System.Text.RegularExpressions.Regex.IsMatch(s.id, "^[a-z][a-z0-9-]{0,47}$") || s.name.Length > 32 || s.name.Any(Char.IsControl) || list.Any(x => x.id == s.id) || !new[]
                    {
                        "classic",
                        "pacman",
                        "dj",
                        "flow",
                        "milkfrog",
                        "dna",
                        "ecg"
                    }.Contains(s.renderer) || s.colors == null || s.colors.Length < 2 || s.colors.Length > 6 || !s.colors.All(ValidColor) || !ValidColor(s.trackLight) || !ValidColor(s.trackDark) || !(s.speed >= .25 && s.speed <= 2) || !(s.spacing >= 4 && s.spacing <= 18))
                        continue;
                    list.Add(s);
                }
            }

            return list;
        }

        static bool ValidColor(string s)
        {
            return s != null && System.Text.RegularExpressions.Regex.IsMatch(s, "^#[0-9a-fA-F]{6}$");
        }
    }
}
