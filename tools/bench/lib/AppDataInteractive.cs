// AppDataInteractive.cs - deterministic inputs for the interactive app tasks (biz-desktop,
// biz-web, photo-edit, orders-api, chat-server). Owned by the interactive-apps spec work.
//
//   customers-<size>.json   {"customers":[...]} one canonical record per line (biz-desktop's records
//                           server, biz-web, orders-api). Includes hostile and non-ASCII names
//                           (Review Focus 1): <script>, &, &amp;, quotes, emoji, RTL, combining marks.
//   biz-edits-<size>.json   the invalid and valid edits biz-desktop applies to customers A and B
//   photo-<size>.ppm        photo-like P6 image for photo-edit (gradients, shapes, noise)
//
// chat-server needs no input file (the driver generates its traffic).
using System.Text;

namespace Bench;

static class AppDataInteractive
{
    public static IEnumerable<DataGen.Spec> Files =>
    [
        new("customers-small.json", p => Customers(p, 120)),
        new("customers-default.json", p => Customers(p, 2000)),
        new("biz-edits-small.json", p => Edits(p, 120)),
        new("biz-edits-default.json", p => Edits(p, 2000)),
        new("photo-small.ppm", p => Photo(p, 160, 120)),
        new("photo-default.ppm", p => Photo(p, 1920, 1080)),
    ];

    static readonly UTF8Encoding Utf8 = new(false);

    static readonly string[] First = ["Ana", "Björn", "Chloé", "Dmitri", "Eve", "François", "Gül", "Hiro", "Ingrid",
        "José", "Kai", "Łukasz", "Mia", "Nnamdi", "Olga", "Priya", "Quinn", "Ren", "Søren", "Tomás", "Uma", "Valentina",
        "Wei", "Xóchitl", "Yara", "Zoë", "Ahmed", "Ben", "Carmen", "Dara"];
    static readonly string[] Last = ["Smith", "Müller", "García", "O'Neil", "Kowalski", "Nguyen", "Søndergaard", "Rossi",
        "Dubois", "Ivanov", "Kim", "Haddad", "Singh", "Okafor", "Tanaka", "Silva", "Novák", "Jansen", "Öztürk", "Brown"];

    /// <summary>Names every implementation must round-trip unchanged through JSON, form encoding,
    /// HTML escaping and GUI widgets. Customer ids divisible by 17 get one of these.</summary>
    static readonly string[] Hostile =
    [
        "Zoë O'Neil",
        "<script>alert(\"x\")</script>",
        "Tom & Jerry's \"Diner\"",
        "李 さくら",
        "Mia 😀 Okafor",
        "سارة الحداد",
        "Ångström + Søn",
        "50% Off = Deal?",
        "Back\\slash Ünïcödé",
        "Nnamdi &amp; Co",
        "Jose\u0301 Garci\u0301a",
        "Ren 🇯🇵 <b>Tanaka</b>",
    ];

    static readonly string[] NoteWords = ["call", "customer", "asked", "about", "billing", "and", "renewal", "naïve",
        "café", "日本語", "😀", "\"quoted\"", "it's", "<b>bold</b>", "a & b", "x=1&y=2", "50%", "C:\\temp", "+44",
        "#vip", "tab\there", "€5", "&lt;", "ok"];

    sealed record Customer(int Id, string Name, string Email, string Phone, int CreditLimit, bool Active, string Notes);

    static List<Customer> Make(int count)
    {
        var rng = new DataGen.Lcg(4242);
        var list = new List<Customer>(count);
        for (int id = 1; id <= count; id++)
        {
            string name = First[rng.Below(First.Length)] + " " + Last[rng.Below(Last.Length)];
            if (id % 17 == 0) name = Hostile[(id / 17 - 1) % Hostile.Length];
            string email = rng.Below(10) switch
            {
                < 6 => $"c{id}@example.com",
                < 8 => $"c{id}+vip@example.org",
                _ => $"o'neil.{id}@mail.example.co.uk",
            };
            string phone = rng.Below(10) switch
            {
                0 => "",
                < 5 => $"+1 555 {rng.Below(10000):0000}",
                < 8 => $"+44 20 {rng.Below(10000):0000} {rng.Below(10000):0000}",
                _ => $"(0{rng.Below(1000):000}) {rng.Below(1000):000}-{rng.Below(10000):0000}",
            };
            int credit = rng.Below(2001) * 500;
            bool active = rng.Below(10) < 7;
            string notes = "";
            if (rng.Below(10) >= 4)
            {
                var sb = new StringBuilder();
                int nw = 1 + rng.Below(10);
                for (int k = 0; k < nw; k++)
                {
                    if (k > 0) sb.Append(rng.Below(8) == 0 ? "\n" : " ");
                    sb.Append(NoteWords[rng.Below(NoteWords.Length)]);
                }
                notes = sb.ToString();
            }
            list.Add(new Customer(id, name, email, phone, credit, active, notes));
        }
        return list;
    }

    /// <summary>Canonical JSON string: Python's json.dumps(s, ensure_ascii=False).</summary>
    internal static void JsonString(StringBuilder sb, string s)
    {
        sb.Append('"');
        foreach (var c in s)
        {
            switch (c)
            {
                case '"': sb.Append("\\\""); break;
                case '\\': sb.Append("\\\\"); break;
                case '\n': sb.Append("\\n"); break;
                case '\r': sb.Append("\\r"); break;
                case '\t': sb.Append("\\t"); break;
                case '\b': sb.Append("\\b"); break;
                case '\f': sb.Append("\\f"); break;
                default:
                    if (c < 0x20) sb.Append($"\\u{(int)c:x4}");
                    else sb.Append(c);
                    break;
            }
        }
        sb.Append('"');
    }

    static void Record(StringBuilder sb, Customer c)
    {
        sb.Append("{\"id\":").Append(c.Id).Append(",\"name\":");
        JsonString(sb, c.Name);
        sb.Append(",\"email\":");
        JsonString(sb, c.Email);
        sb.Append(",\"phone\":");
        JsonString(sb, c.Phone);
        sb.Append(",\"credit_limit\":").Append(c.CreditLimit).Append(",\"active\":").Append(c.Active ? "true" : "false");
        sb.Append(",\"notes\":");
        JsonString(sb, c.Notes);
        sb.Append('}');
    }

    static void Customers(string path, int count)
    {
        var sb = new StringBuilder("{\"customers\":[\n");
        var list = Make(count);
        for (int i = 0; i < list.Count; i++)
        {
            Record(sb, list[i]);
            sb.Append(i + 1 < list.Count ? ",\n" : "\n");
        }
        sb.Append("]}\n");
        File.WriteAllText(path, sb.ToString(), Utf8);
    }

    /// <summary>A = customer 17 (a hostile name); B = customer N-3. Values are what a user types.</summary>
    static void Edits(string path, int count)
    {
        int a = 17, b = count - 3;
        var sb = new StringBuilder();
        void Str(string s) => JsonString(sb, s);
        sb.Append("{\"a\":{\"id\":").Append(a).Append(",\n \"invalid\":{\"name\":");
        Str("");
        sb.Append(",\"email\":"); Str("no-at-sign.example.com");
        sb.Append(",\"credit_limit\":"); Str("1000001");
        sb.Append("},\n \"valid\":{\"name\":"); Str("Zoë \"Z\" <b>&amp;</b> 😀 O'Neil");
        sb.Append(",\"email\":"); Str("zoe+o'neil@example.co.uk");
        sb.Append(",\"phone\":"); Str("+33 1 23 45 67 89");
        sb.Append(",\"credit_limit\":"); Str("0250000");
        sb.Append(",\"active\":false,\"notes\":"); Str("Line one & <two>\nLine 2: 50% off, x=1&y=2\ttab, café 😀 \"done\"");
        sb.Append("}},\n\"b\":{\"id\":").Append(b).Append(",\n \"valid\":{\"name\":"); Str("Łukasz Ö'Brien-Søndergaard 李");
        sb.Append(",\"email\":"); Str("lukasz.obrien@example.pl");
        sb.Append(",\"phone\":"); Str("+48 12 345 67 89");
        sb.Append(",\"credit_limit\":"); Str("1000000");
        sb.Append(",\"active\":true,\"notes\":"); Str("Paid by card, ref C:\\billing\\42\n\tindented line 😀\nlast <line> & \"end\"");
        sb.Append("}}}\n");
        File.WriteAllText(path, sb.ToString(), Utf8);
    }

    /// <summary>A photo-like P6 image: sky gradient, a sun, hills, a few rectangles ("buildings")
    /// with windows, and noise. Integer maths only.</summary>
    static void Photo(string path, int w, int h)
    {
        var rng = new DataGen.Lcg(1234);
        var px = new byte[w * h * 3];
        int sunX = w * 7 / 10, sunY = h / 4, sunR = Math.Max(4, h / 8);
        int horizon = h * 3 / 5;
        // buildings: x0, width, height
        var bld = new List<(int x, int bw, int bh, int shade)>();
        for (int x = 0; x < w;)
        {
            int bw = Math.Max(4, w / 20 + rng.Below(Math.Max(2, w / 12)));
            bld.Add((x, bw, h / 6 + rng.Below(Math.Max(2, h / 3)), 40 + rng.Below(80)));
            x += bw + rng.Below(Math.Max(2, w / 40));
        }
        for (int y = 0; y < h; y++)
        {
            // hill line varies with x: integer triangle wave
            for (int x = 0; x < w; x++)
            {
                int i = (y * w + x) * 3;
                int r, g, b;
                int hill = horizon + (Math.Abs((x * 3) % (2 * Math.Max(1, w / 4)) - Math.Max(1, w / 4)) * h / Math.Max(1, 4 * w));
                if (y < hill)
                {
                    r = 90 + y * 100 / h; g = 140 + y * 80 / h; b = 230 - y * 60 / h;      // sky
                    int dx = x - sunX, dy = y - sunY;
                    if (dx * dx + dy * dy <= sunR * sunR) { r = 255; g = 230; b = 120; }
                }
                else { r = 40 + (y - hill) * 60 / h; g = 120 - (y - hill) * 50 / h; b = 50; }  // grass
                foreach (var (bx, bw, bh, shade) in bld)
                    if (x >= bx && x < bx + bw && y >= h - bh)
                    {
                        r = shade; g = shade; b = shade + 20;
                        if ((x - bx) % 8 is 2 or 3 or 4 && (y - (h - bh)) % 10 is 3 or 4 or 5) { r = 250; g = 220; b = 90; }
                        break;
                    }
                int n = rng.Below(25) - 12;
                px[i] = (byte)Math.Clamp(r + n, 0, 255);
                px[i + 1] = (byte)Math.Clamp(g + n, 0, 255);
                px[i + 2] = (byte)Math.Clamp(b + n, 0, 255);
            }
        }
        using var f = File.Create(path);
        f.Write(Encoding.ASCII.GetBytes($"P6\n{w} {h}\n255\n"));
        f.Write(px);
    }
}
