"""Build the Language Test Bed logo: a bed whose quilt is one patch per language.

Patch colour = the language's runtime kind (config/report.json), the same colours the
report's charts use. Patch labels are converted to outlines so the SVG looks the same
without the font installed.

    python docs/logo/build.py <path to DejaVuSansMono-Bold.ttf>

Needs fontTools (pip install fonttools). DejaVu fonts are under the Bitstream Vera
licence, which allows embedding the outlines. Writes into docs/logo/:

    logo.svg        for light backgrounds
    logo-dark.svg   for dark backgrounds
    mark.svg        no labels, follows the system theme; for small sizes (header, favicon)
    header.svg      no labels, for inlining in tools/bench/report/template.html, whose
                    CSS recolours its .ink and .paper parts

The rejected candidates and the scripts that drew them are in docs/logo/candidates/.
"""
import json, os, sys
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
cfg = json.load(open(os.path.join(ROOT, "config", "report.json"), encoding="utf-8"))["runtime_kinds"]
KCOL = {k["id"]: k["color"] for k in cfg["kinds"]}
KIND = cfg["languages"]  # language dir -> kind id

# (label, language dir) in quilt order: 7 columns x 3 rows, kinds mixed like a patchwork
GRID = [[("C","c"),("Py","python"),("Jv","java"),("Go","go"),("JS","javascript"),("Pl","perl"),("Rs","rust")],
        [("C#","csharp"),("Sw","swift"),("R","r"),("Hs","haskell"),("Kt","kotlin"),("asm","asm"),("TS","typescript")],
        [("Fo","fortran"),("PHP","php"),("C++","cpp"),("VB","vb"),("Lu","lua"),("OC","objc"),("Lp","lisp")]]
NAMES = {}
for d in os.listdir(os.path.join(ROOT, "languages")):
    p = os.path.join(ROOT, "languages", d, "lang.json")
    if os.path.isfile(p):
        NAMES[d] = json.load(open(p, encoding="utf-8"))["name"]
missing = set(KIND) - {d for row in GRID for _, d in row}
if missing:
    sys.exit(f"languages not on the quilt: {sorted(missing)}")

font = TTFont(sys.argv[1])
glyphs = font.getGlyphSet()
cmap = font.getBestCmap()
upm = font["head"].unitsPerEm
cap = font["glyf"][cmap[ord("H")]].yMax  # cap height; this font's OS/2 table predates sCapHeight

def outline(text, cx, cy, size):
    """Path data for text centred on (cx, cy), caps centred vertically."""
    s = size / upm
    width = sum(glyphs[cmap[ord(ch)]].width for ch in text) * s
    x = cx - width / 2
    base = cy + cap * s / 2
    pen = SVGPathPen(glyphs, ntos=lambda v: f"{v:.2f}".rstrip("0").rstrip("."))
    for ch in text:
        g = glyphs[cmap[ord(ch)]]
        g.draw(TransformPen(pen, (s, 0, 0, -s, x, base)))
        x += g.width * s
    return pen.getCommands()

def draw(ink, paper, labels, extra_style=""):
    s, g, x0, y0 = 22, 2, 17, 48
    w = 7 * s + 6 * g
    b = [f'<path class="ink" d="M14 64V28Q14 12 30 12H170Q186 12 186 28V64Z" fill="{ink}"/>',
         f'<rect class="paper" x="30" y="29" width="62" height="14" rx="7" fill="{paper}"/>',
         f'<rect class="paper" x="108" y="29" width="62" height="14" rx="7" fill="{paper}"/>',
         f'<rect class="paper" x="{x0-3}" y="{y0-3}" width="{w+6}" height="{3*s+2*g+6}" rx="5" fill="{paper}"/>']
    text = []
    for r, line in enumerate(GRID):
        for c, (code, d) in enumerate(line):
            x, y = x0 + c * (s + g), y0 + r * (s + g)
            b.append(f'<rect x="{x}" y="{y}" width="{s}" height="{s}" rx="3" fill="{KCOL[KIND[d]]}"><title>{NAMES[d]}</title></rect>')
            if labels:
                text.append(outline(code, x + s / 2, y + s / 2, 8 if len(code) == 3 else 10))
    if text:
        b.append(f'<path fill="#fff" d="{"".join(text)}"/>')
    yb = y0 + 3 * s + 2 * g + 3
    b.append(f'<rect class="ink" x="10" y="{yb}" width="180" height="10" rx="3" fill="{ink}"/>')
    b.append(f'<rect class="ink" x="14" y="{yb+6}" width="9" height="15" rx="2" fill="{ink}"/>'
             f'<rect class="ink" x="177" y="{yb+6}" width="9" height="15" rx="2" fill="{ink}"/>')
    return "".join(b), yb + 23

def svg(body, h, view=None, extra="", aria=True):
    vb = view or f"0 0 200 {h}"
    a = 'role="img" aria-label="Language Test Bed"><title>Language Test Bed</title>' if aria else 'aria-hidden="true" focusable="false">'
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}" {a}{extra}{body}</svg>\n'

def write(name, text):
    with open(os.path.join(HERE, name), "w", encoding="utf-8", newline="\n") as f:
        f.write(text)

body, h = draw("#191919", "#ffffff", True); write("logo.svg", svg(body, h))
body, h = draw("#efefef", "#191919", True); write("logo-dark.svg", svg(body, h))
# Square, unlabelled, follows the system theme: favicon and other small uses.
theme = ('<style>.ink{fill:#191919}.paper{fill:#fff}'
         '@media (prefers-color-scheme:dark){.ink{fill:#efefef}.paper{fill:#191919}}</style>')
body, h = draw("#191919", "#ffffff", False)
pad = (200 - h) / 2
write("mark.svg", svg(body, h, view=f"0 {-pad:g} 200 200", extra=theme))
# Header: inline in the report. The template's CSS recolours .ink and .paper from its
# variables, so the page's theme toggle applies (var() does not work in fill attributes).
body, h = draw("#191919", "#ffffff", False)
write("header.svg", svg(body, h, aria=False).replace('xmlns="http://www.w3.org/2000/svg" ', 'class="logo" '))
print("wrote logo.svg, logo-dark.svg, mark.svg, header.svg")
