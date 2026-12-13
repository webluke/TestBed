import json, os, sys
OUT = sys.argv[1]
ICONS = json.load(open("icons.json", encoding="utf-8"))
K = {"n": "#338ced", "v": "#e76624", "j": "#00a888", "i": "#6a4ce2"}
KIND = {"asm":"n","C":"n","C++":"n","Rust":"n","Go":"n","Swift":"n","Obj-C":"n","Fortran":"n","Haskell":"n","Lisp":"n",
        "C#":"v","VB":"v","Java":"v","Kotlin":"v","JavaScript":"j","TypeScript":"j",
        "Python":"i","PHP":"i","Perl":"i","Lua":"i","R":"i"}
# no Simple Icons entry for these: GitHub linguist colours stand in for the brand colour
FALLBACK_HEX = {"C#": "178600", "VB": "945db7", "Obj-C": "438eff", "asm": "6e4c13"}
MONO = "ui-monospace, 'Cascadia Mono', 'SF Mono', Menlo, Consolas, 'DejaVu Sans Mono', monospace"
GRID = [[("C","C"),("Py","Python"),("Jv","Java"),("Go","Go"),("JS","JavaScript"),("Pl","Perl"),("Rs","Rust")],
        [("C#","C#"),("Sw","Swift"),("R","R"),("Hs","Haskell"),("Kt","Kotlin"),("asm","asm"),("TS","TypeScript")],
        [("Fo","Fortran"),("PHP","PHP"),("C++","C++"),("VB","VB"),("Lu","Lua"),("OC","Obj-C"),("Lp","Lisp")]]

def lum(hexs):
    r, g, b = (int(hexs[i:i+2], 16)/255 for i in (0, 2, 4))
    f = lambda c: c/12.92 if c <= 0.03928 else ((c+0.055)/1.055)**2.4
    return 0.2126*f(r) + 0.7152*f(g) + 0.0722*f(b)

def patch(x, y, s, code, name, mode):
    if mode == "brand":
        hx = ICONS[name]["hex"] if name in ICONS else FALLBACK_HEX[name]
        fill = "#" + hx
        fg = "#191919" if lum(hx) > 0.4 else "#ffffff"
    else:
        fill, fg = K[KIND[name]], "#ffffff"
    out = f'<rect x="{x}" y="{y}" width="{s}" height="{s}" rx="3" fill="{fill}"><title>{name}</title></rect>'
    if mode in ("logos", "brand") and name in ICONS:
        g = s * 0.64; sc = g / 24
        out += f'<path transform="translate({x+(s-g)/2:.2f} {y+(s-g)/2:.2f}) scale({sc:.4f})" fill="{fg}" d="{ICONS[name]["path"]}"/>'
    else:
        fs = 8 if len(code) == 3 else 10
        out += f'<text x="{x+s/2}" y="{y+s/2+fs*0.36:.2f}" text-anchor="middle" font-family="{MONO}" font-size="{fs}" font-weight="700" fill="{fg}">{code}</text>'
    return out

def quilt(ink, paper, mode):
    s, g, x0, y0 = 22, 2, 17, 48
    w = 7*s + 6*g
    b = [f'<path d="M14 64 V28 Q14 12 30 12 H170 Q186 12 186 28 V64 Z" fill="{ink}"/>',
         f'<rect x="30" y="29" width="62" height="14" rx="7" fill="{paper}"/>',
         f'<rect x="108" y="29" width="62" height="14" rx="7" fill="{paper}"/>',
         f'<rect x="{x0-3}" y="{y0-3}" width="{w+6}" height="{3*s+2*g+6}" rx="5" fill="{paper}"/>']
    for r, line in enumerate(GRID):
        for c, (code, n) in enumerate(line):
            b.append(patch(x0 + c*(s+g), y0 + r*(s+g), s, code, n, mode))
    yb = y0 + 3*s + 2*g + 3
    b.append(f'<rect x="10" y="{yb}" width="180" height="10" rx="3" fill="{ink}"/>')
    b.append(f'<rect x="14" y="{yb+6}" width="9" height="15" rx="2" fill="{ink}"/><rect x="177" y="{yb+6}" width="9" height="15" rx="2" fill="{ink}"/>')
    h = yb + 23
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 {h}" role="img" aria-label="Language Test Bed">'
            f'<title>Language Test Bed</title>{"".join(b)}</svg>')

V = [("quilt-low", "Low headboard, short names", "codes",
      "Headboard is now 36 units above the quilt (was 86) and the pillows are 14 tall (was 26). Patches unchanged."),
     ("quilt-logos", "Low headboard, logos in the runtime colours", "logos",
      "Each language's logo, in white, on its runtime colour. Simple Icons has no logo for C#, Java's coffee cup, Objective-C, Visual Basic or Assembly: Java uses the OpenJDK mark, and the other four keep their short names."),
     ("quilt-brand", "Low headboard, logos in their own colours", "brand",
      "Each patch uses the language's own brand colour instead of the runtime colour. More recognisable, but the quilt no longer matches the page's colour key. The four languages without a logo use GitHub's colour for that language.")]
LIGHT = ("#191919", "#ffffff"); DARK = ("#efefef", "#191919")
cards = []
for slug, name, mode, note in V:
    lt, dk = quilt(*LIGHT, mode), quilt(*DARK, mode)
    open(os.path.join(OUT, f"{slug}.svg"), "w", encoding="utf-8").write(lt)
    open(os.path.join(OUT, f"{slug}-dark.svg"), "w", encoding="utf-8").write(dk)
    cards.append(f'''<section><h2>{name}</h2><p>{note}</p>
<div class="pair"><div class="tile light">{lt}</div><div class="tile dark">{dk}</div></div>
<div class="sizes"><div class="hdr light"><span class="m">{lt}</span><b>Language Test Bed</b></div>
<div class="hdr dark"><span class="m">{dk}</span><b>Language Test Bed</b></div>
<span class="fav light"><span>{lt}</span></span><span class="fav light f16"><span>{lt}</span></span></div>
<p class="file">docs/logo/candidates/{slug}.svg</p></section>''')
css = '''body{margin:0;font:15px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif}
section{background:var(--card,#fff);border:1px solid var(--border,#e2e2e2);border-radius:var(--radius,12px);padding:16px;margin:0 0 12px}
h2{font-size:18px;margin:0} section>p{margin:2px 0 10px;color:var(--muted-foreground,#555);font-size:14px;max-width:720px}
.pair{display:grid;grid-template-columns:1fr 1fr;gap:12px} .tile{border-radius:8px;padding:14px;display:flex;justify-content:center;align-items:center;height:210px}
.tile svg{max-width:100%;max-height:100%} .light{color:#191919;background:#fff;border:1px solid #e7e7e7} .dark{background:#191919;color:#efefef;border:1px solid #191919}
.sizes{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-top:12px}
.hdr{display:flex;align-items:center;gap:8px;padding:8px 12px;border-radius:8px;font-size:16px} .hdr .m svg{height:26px;width:auto;display:block}
.fav{display:inline-flex;align-items:center;justify-content:center;width:44px;height:44px;border-radius:8px} .fav svg{width:32px;height:32px;display:block} .f16 svg{width:16px;height:16px}
.file{font:12px ui-monospace,Consolas,monospace;color:#888;margin:10px 0 0}'''
open(os.path.join(OUT, "quilt.html"), "w", encoding="utf-8").write(
    f'<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Quilt variants</title><style>{css}</style></head><body>{"".join(cards)}</body></html>')
print("ok")
