import math, os, sys
OUT = sys.argv[1]
K = {"n": "#338ced", "v": "#e76624", "j": "#00a888", "i": "#6a4ce2"}
KIND = {"asm":"n","C":"n","C++":"n","Rust":"n","Go":"n","Swift":"n","Obj-C":"n","Fortran":"n","Haskell":"n","Lisp":"n",
        "C#":"v","VB":"v","Java":"v","Kotlin":"v","JavaScript":"j","TypeScript":"j",
        "Python":"i","PHP":"i","Perl":"i","Lua":"i","R":"i"}
MONO = "ui-monospace, 'Cascadia Mono', 'SF Mono', Menlo, Consolas, 'DejaVu Sans Mono', monospace"
CW = 0.6  # monospace advance per em
def esc(s): return s.replace("&","&amp;").replace("<","&lt;")
def col(n): return K[KIND[n]]

def svg(w, h, body, title):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" role="img" aria-label="{title}">'
            f'<title>{title}</title>{body}</svg>')

def row(names, x, y, width, size, weight=600, anchor_spread=True):
    # one <text> with tspans, stretched to width by letter spacing only
    parts = "".join(f'<tspan fill="{col(n)}">{esc(n)}</tspan>' + (" " if i < len(names)-1 else "") for i, n in enumerate(names))
    return (f'<text x="{x}" y="{y}" font-family="{MONO}" font-size="{size}" font-weight="{weight}" '
            f'textLength="{width}" lengthAdjust="spacing" xml:space="preserve">{parts}</text>')

def justify(names, x, y, width, size, weight=700):
    ws = [len(n)*size*CW for n in names]
    gap = (width - sum(ws)) / max(1, len(names)-1)
    out, cx = [], x
    for n, w in zip(names, ws):
        out.append(f'<text x="{cx:.1f}" y="{y}" font-family="{MONO}" font-size="{size}" font-weight="{weight}" fill="{col(n)}" textLength="{w:.1f}" lengthAdjust="spacingAndGlyphs">{esc(n)}</text>')
        cx += w + gap
    return "".join(out)

# 1. Made up: side view, mattress = rows of names
def made_up(ink, paper):
    rows = [["C","Rust","Python","PHP","Go"], ["JavaScript","Haskell","R"], ["Swift","Lua","C#","Fortran","Perl"],
            ["TypeScript","C++","Lisp","VB"], ["Java","Obj-C","asm","Kotlin"]]
    b = [f'<rect x="8" y="12" width="12" height="130" rx="5" fill="{ink}"/>',
         f'<rect x="220" y="58" width="12" height="84" rx="5" fill="{ink}"/>',
         f'<rect x="18" y="114" width="204" height="10" rx="2" fill="{ink}"/>']
    for i, r in enumerate(rows):
        b.append(justify(r, 28, 46 + i*15, 184, 12))
    return svg(240, 150, "".join(b), "Language Test Bed")

# 2. The pea: stacked mattresses, one language trio per mattress
def pea(ink, paper):
    ms = [["C","Lua","Kotlin"],["Rust","Perl","Java"],["Go","JavaScript","R"],["Swift","PHP","C#"],
          ["Haskell","TypeScript","Lisp"],["Fortran","Python","VB"],["asm","C++","Obj-C"]]
    offs = [3,-4,5,-2,4,-5,0]
    b = []
    base = 170; mh = 20
    for i, (m, o) in enumerate(zip(ms, offs)):
        y = base - (len(ms)-i)*mh
        x = 16 + o; w = 168
        b.append(f'<rect x="{x}" y="{y+1}" width="{w}" height="{mh-2}" rx="8" fill="{paper}" stroke="{ink}" stroke-width="2"/>')
        ty = y + mh/2 + 4
        b.append(justify(m, x+11, ty, w-22, 10.5))
    b.append(f'<circle cx="103" cy="{base-len(ms)*mh-6}" r="6" fill="#0aac23"/>')
    b.append(f'<rect x="8" y="{base}" width="184" height="9" rx="3" fill="{ink}"/>')
    b.append(f'<rect x="12" y="{base+5}" width="8" height="17" rx="2" fill="{ink}"/><rect x="180" y="{base+5}" width="8" height="17" rx="2" fill="{ink}"/>')
    return svg(200, 196, "".join(b), "Language Test Bed")

# 3. Quilt: front view, patchwork of language codes
def quilt(ink, paper):
    grid = [[("C","C"),("Py","Python"),("Jv","Java"),("Go","Go"),("JS","JavaScript"),("Pl","Perl"),("Rs","Rust")],
            [("C#","C#"),("Sw","Swift"),("R","R"),("Hs","Haskell"),("Kt","Kotlin"),("asm","asm"),("TS","TypeScript")],
            [("Fo","Fortran"),("PHP","PHP"),("C++","C++"),("VB","VB"),("Lu","Lua"),("OC","Obj-C"),("Lp","Lisp")]]
    b = [f'<path d="M14 96 V40 Q14 10 44 10 H156 Q186 10 186 40 V96 Z" fill="{ink}"/>',
         f'<rect x="28" y="44" width="66" height="26" rx="11" fill="{paper}"/>',
         f'<rect x="106" y="44" width="66" height="26" rx="11" fill="{paper}"/>']
    s, g, x0, y0 = 22, 2, 17, 76
    b.append(f'<rect x="{x0-3}" y="{y0-3}" width="{7*s+6*g+6}" height="{3*s+2*g+6}" rx="5" fill="{paper}"/>')
    for r, line in enumerate(grid):
        for c, (code, n) in enumerate(line):
            x, y = x0 + c*(s+g), y0 + r*(s+g)
            b.append(f'<rect x="{x}" y="{y}" width="{s}" height="{s}" rx="3" fill="{col(n)}"><title>{esc(n)}</title></rect>')
            fs = 8 if len(code) == 3 else 10
            b.append(f'<text x="{x+s/2}" y="{y+s/2+fs*0.36}" text-anchor="middle" font-family="{MONO}" font-size="{fs}" font-weight="700" fill="#fff">{esc(code)}</text>')
    yb = y0 + 3*s + 2*g + 3
    b.append(f'<rect x="10" y="{yb}" width="180" height="10" rx="3" fill="{ink}"/>')
    b.append(f'<rect x="14" y="{yb+6}" width="9" height="16" rx="2" fill="{ink}"/><rect x="177" y="{yb+6}" width="9" height="16" rx="2" fill="{ink}"/>')
    return svg(200, yb+24, "".join(b), "Language Test Bed")

# 4. Arch: headboard of vertical names, longest in the middle
def arch(ink, paper):
    names = sorted(KIND, key=lambda n: (len(n), n))
    order = [None]*len(names); mid = len(names)//2
    for i, n in enumerate(reversed(names)):  # longest first, alternate outward
        k = mid + ((i+1)//2) * (1 if i % 2 else -1)
        order[k] = n
    fs, pitch, x0, base = 11, 11.4, 20, 122
    b = []
    for i, n in enumerate(order):
        x = x0 + i*pitch + fs*0.35
        b.append(f'<text transform="translate({x:.1f} {base}) rotate(-90)" font-family="{MONO}" font-size="{fs}" font-weight="700" '
                 f'fill="{col(n)}" textLength="{len(n)*fs*CW:.1f}" lengthAdjust="spacingAndGlyphs">{esc(n)}</text>')
    w = x0*2 + 20*pitch + fs*0.7
    b.append(f'<rect x="8" y="{base+4}" width="{w-16:.1f}" height="22" rx="7" fill="{paper}" stroke="{ink}" stroke-width="3"/>')
    b.append(f'<path d="M{w*0.42:.1f} {base+4} V{base+26}" stroke="{ink}" stroke-width="2"/>')
    b.append(f'<rect x="12" y="{base+24}" width="9" height="14" rx="2" fill="{ink}"/><rect x="{w-21:.1f}" y="{base+24}" width="9" height="14" rx="2" fill="{ink}"/>')
    return svg(round(w), base+40, "".join(b), "Language Test Bed")

# 5. Outline: all names run along the bed's silhouette
def outline(ink, paper):
    d = "M18 160 V40 A18 18 0 0 1 36 22 H52 A18 18 0 0 1 70 40 V74 A14 14 0 0 0 84 88 H248 A18 18 0 0 1 266 106 V160"
    L = 120 + 3*(math.pi*9) + math.pi*7 + 16 + 34 + 164 + 54
    order = ["Rust","Python","C","Java","Go","TypeScript","Haskell","PHP","C#","Lua","Swift","JavaScript",
             "Fortran","R","Kotlin","Lisp","Perl","C++","VB","Obj-C","asm"]
    parts = "".join(f'<tspan fill="{col(n)}">{esc(n)}</tspan>' + (" " if i < len(order)-1 else "") for i, n in enumerate(order))
    b = [f'<path id="bedpath" d="{d}" fill="none" stroke="{ink}" stroke-width="1.5" stroke-opacity=".18" transform="translate(0 3)"/>',
         f'<path id="p5" d="{d}" fill="none"/>',
         f'<text font-family="{MONO}" font-size="8.6" font-weight="700" xml:space="preserve"><textPath href="#p5" textLength="{L:.0f}" lengthAdjust="spacing">{parts}</textPath></text>']
    return svg(284, 166, "".join(b), "Language Test Bed")

C = [("made-up", "Made up", made_up, "Side view. The mattress is five rows of language names, each coloured by how the language runs (native, managed VM, JS engine, interpreted), the same colours the charts use."),
     ("pea", "Princess and the pea", pea, "Seven stacked mattresses, three languages each. The green pea on top is the test: a passing check uses the same green on the page."),
     ("quilt", "Patchwork quilt", quilt, "Front view. 21 patches, one per language, in the runtime colours. The only one that still reads as a bed at favicon size."),
     ("arch", "Headboard arch", arch, "The headboard is the 21 names standing upright, longest in the middle, so their lengths draw the curve. Reads a little like a bar chart."),
     ("outline", "Outline", outline, "One line of all 21 names traces the bed's silhouette. Most literal take on 'a bed made of names'; text gets small fast.")]

LIGHT = ("#191919", "#ffffff"); DARK = ("#efefef", "#191919")
os.makedirs(OUT, exist_ok=True)
cards = []
for slug, name, fn, note in C:
    lt, dk = fn(*LIGHT), fn(*DARK)
    open(os.path.join(OUT, f"{slug}.svg"), "w", encoding="utf-8").write(lt)
    open(os.path.join(OUT, f"{slug}-dark.svg"), "w", encoding="utf-8").write(dk)
    cards.append(f'''<section><h2>{name}</h2><p>{note}</p>
<div class="pair"><div class="tile light">{lt}</div><div class="tile dark">{dk}</div></div>
<div class="sizes"><div class="hdr light"><span class="m">{lt}</span><b>Language Test Bed</b></div>
<div class="hdr dark"><span class="m">{dk}</span><b>Language Test Bed</b></div>
<span class="fav light"><span>{lt}</span></span><span class="fav light f16"><span>{lt}</span></span><span class="note">header at 26px, favicon at 32 and 16px</span></div>
<p class="file">docs/logo/candidates/{slug}.svg</p></section>''')
page = f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Logo candidates: Language Test Bed</title><style>
body{{margin:0;padding:28px;background:#f3f3f3;color:#191919;font:15px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif}}
h1{{font-size:22px;margin:0 0 4px}} .lede{{color:#555;margin:0 0 20px;max-width:760px}}
section{{background:#fff;border:1px solid #e2e2e2;border-radius:12px;padding:18px 20px;margin:0 0 18px;max-width:900px}}
h2{{font-size:18px;margin:0}} section>p{{margin:2px 0 12px;color:#555;max-width:720px}}
.pair{{display:grid;grid-template-columns:1fr 1fr;gap:12px}} .tile{{border-radius:8px;padding:22px;display:flex;justify-content:center;align-items:center;height:250px}}
.tile svg{{max-width:100%;max-height:100%}} .light{{background:#fff;border:1px solid #e7e7e7}} .dark{{background:#191919;color:#efefef;border:1px solid #191919}}
.sizes{{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-top:12px}}
.hdr{{display:flex;align-items:center;gap:8px;padding:8px 12px;border-radius:8px;font-size:16px}} .hdr .m svg{{height:26px;width:auto;display:block}}
.fav{{display:inline-flex;align-items:center;justify-content:center;width:44px;height:44px;border-radius:8px}} .fav svg{{width:32px;height:32px;display:block}} .f16 svg{{width:16px;height:16px}}
.note{{font-size:13px;color:#777}} .file{{font:12px ui-monospace,Consolas,monospace;color:#888;margin:10px 0 0}}
</style></head><body><h1>Logo candidates</h1><p class="lede">Five takes on a bed made of the 21 language names. Colours are the page's runtime-kind colours, so the logo doubles as the legend. Language names are live text in a monospace stack; the one you pick gets its text converted to outlines so it renders the same everywhere.</p>
{"".join(cards)}</body></html>'''
open(os.path.join(OUT, "index.html"), "w", encoding="utf-8").write(page)
print("wrote", OUT)
