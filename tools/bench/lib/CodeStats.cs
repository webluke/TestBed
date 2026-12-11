// CodeStats.cs - source-code metrics per implementation, computed from the files themselves
// (so they are the same on every machine):
//   lines          physical lines
//   code_lines     lines with code (not blank, not only comment)
//   comment_lines  lines that contain only comments
//   bytes / tokens size of the source; tokens ~ what an LLM would have to read or write
//   imports        distinct modules/headers/packages imported (regexes from lang.json)
//   third_party    packages outside the standard library (always 0 here by design)
using System.Text.RegularExpressions;

namespace Bench;

sealed class CodeStat
{
    public int Lines, CodeLines, CommentLines, BlankLines;
    public long Bytes;
    public int Tokens;                 // rough LLM token estimate (see EstimateTokens)
    public List<string> Imports = new();
    public List<string> ThirdParty = new();
}

static class CodeStats
{
    static readonly HashSet<string> TaskIds = Config.LoadTasks().Select(t => t.Id).ToHashSet(StringComparer.OrdinalIgnoreCase);

    /// <summary>
    /// Stats for one task's source. Files in src/ that belong to no task (shared helpers such as
    /// asm's abi.inc) are counted too: their lines are split evenly over the implemented tasks, so
    /// every line of code is counted exactly once in a language's total.
    /// </summary>
    public static CodeStat? For(LangDef lang, string taskId)
    {
        var path = lang.SourcePath(taskId);
        if (!File.Exists(path) || !lang.Implements(taskId)) return null;
        var s = Count(lang, path);
        var shared = Directory.GetFiles(Path.GetDirectoryName(path)!)
            .Where(f => !TaskIds.Contains(Path.GetFileNameWithoutExtension(f))).Order().ToList();
        int implemented = TaskIds.Count(t => lang.Implements(t) && File.Exists(lang.SourcePath(t)));
        if (shared.Count > 0 && implemented > 0)
        {
            foreach (var f in shared)
            {
                var x = Count(lang, f);
                int Share(int n) => (int)Math.Round((double)n / implemented);
                s.Lines += Share(x.Lines); s.CodeLines += Share(x.CodeLines); s.CommentLines += Share(x.CommentLines);
                s.BlankLines += Share(x.BlankLines); s.Tokens += Share(x.Tokens); s.Bytes += (long)Math.Round((double)x.Bytes / implemented);
                foreach (var i in x.Imports) if (!s.Imports.Contains(i)) s.Imports.Add(i);
            }
        }
        return s;
    }

    /// <summary>Stats for a variant that has its own source (e.g. a WPF version of a GUI task):
    /// just that file, plus the variant's own third-party packages.</summary>
    public static CodeStat? ForVariant(LangDef lang, VariantDef v, string taskId)
    {
        if (v.Source == null || !v.RunsTask(taskId)) return null;
        var path = lang.SourcePath(taskId, v);
        if (!File.Exists(path)) return null;
        var s = Count(lang, path);
        s.ThirdParty.AddRange(v.ThirdParty);
        return s;
    }

    static CodeStat Count(LangDef lang, string path)
    {
        var text = File.ReadAllText(path);
        var s = new CodeStat { Bytes = new FileInfo(path).Length, ThirdParty = lang.ThirdParty.ToList(), Tokens = EstimateTokens(text) };

        bool inBlock = false;
        string blockClose = "";
        foreach (var raw in text.Replace("\r\n", "\n").Split('\n'))
        {
            var line = raw.Trim();
            s.Lines++;
            if (line.Length == 0 && !inBlock) { s.BlankLines++; continue; }
            bool hasCode = false, hasComment = false;
            int i = 0;
            while (i < line.Length)
            {
                if (inBlock)
                {
                    hasComment = true;
                    int end = line.IndexOf(blockClose, i, StringComparison.Ordinal);
                    if (end < 0) { i = line.Length; break; }
                    i = end + blockClose.Length;
                    inBlock = false;
                    continue;
                }
                var rest = line.Substring(i);
                if (lang.LineComments.Any(lc => rest.StartsWith(lc, StringComparison.Ordinal))) { hasComment = true; break; }
                var block = lang.BlockComments.FirstOrDefault(b => rest.StartsWith(b.Open, StringComparison.Ordinal));
                if (block.Open != null)
                {
                    inBlock = true; blockClose = block.Close; hasComment = true;
                    i += block.Open.Length;
                    continue;
                }
                if (!char.IsWhiteSpace(line[i])) hasCode = true;
                i++;
            }
            if (hasCode) s.CodeLines++;
            else if (hasComment) s.CommentLines++;
            else s.BlankLines++;
        }
        foreach (var pattern in lang.ImportPatterns)
            foreach (Match m in Regex.Matches(text, pattern, RegexOptions.Multiline))
            {
                var name = (m.Groups.Count > 1 && m.Groups[1].Success ? m.Groups[1].Value : m.Value).Trim();
                if (name.Length > 0 && !s.Imports.Contains(name)) s.Imports.Add(name);
            }
        return s;
    }

    /// <summary>Approximate LLM token count: one token per ~4 characters of word text, plus one
    /// per punctuation symbol. Good to roughly +-15% versus real tokenizers on source code.</summary>
    public static int EstimateTokens(string text)
    {
        int tokens = 0;
        foreach (Match m in Regex.Matches(text, @"[A-Za-z0-9_]+|[^\sA-Za-z0-9_]"))
            tokens += m.Length > 1 && char.IsLetterOrDigit(m.Value[0]) || m.Value[0] == '_' ? (m.Length + 3) / 4 : 1;
        return tokens;
    }
}
