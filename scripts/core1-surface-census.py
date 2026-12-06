import re, json
from pathlib import Path
from collections import defaultdict

reg = Path('crates/sens/src/domain_surface_registry_generated.rs').read_text(encoding='utf-8')
rows = re.findall(r'DomainSurfaceRow \{ width: (\d+), bits: (0b[01]+), source_routable: (\w+), surfaces: &\[(.*?)\] \}', reg)

surfaces=[]
for w,b,rout,surf in rows:
    uk = re.search(r'namespace: "uk", name: "([^"]*)"', surf)
    ukr = re.search(r'namespace: "ukr", name: "([^"]*)"', surf)
    name = (uk.group(1) if uk else '') or (ukr.group(1) if ukr else '')
    surfaces.append({'width':int(w),'bits':b,'routable':rout=='true','name':name})

# Усі імена, визначені в SENS-джерелах.
def defs(t):
    out=[];i=0;n=len(t);ins=False
    while i<n:
        c=t[i]
        if ins:
            if c=='"': ins=False
            i+=1; continue
        if c=='"': ins=True; i+=1; continue
        if c==';':
            while i<n and t[i]!='\n': i+=1
            continue
        out.append(c); i+=1
    s=''.join(out)
    return set(m.group(1) for m in re.finditer(r'\(\s*(?:визначити|означити)\s+\(?\s*([^\s()\[\]"]+)', s))

lib_defs=set()
lib_files=defaultdict(list)
for p in Path('lib').rglob('*.lisp'):
    try: d=defs(p.read_text(encoding='utf-8',errors='replace'))
    except Exception: continue
    lib_defs |= d
    for name in d: lib_files[name].append(str(p))

# Свідки: файли тестів, що згадують імʼя.
test_paths=list(Path('tests').rglob('*.lisp'))+list(Path('tests').rglob('*.sens'))
test_text={}
for p in test_paths:
    try: test_text[str(p)]=p.read_text(encoding='utf-8',errors='replace')
    except Exception: pass

out=[]
for s in surfaces:
    if not s['routable']: continue
    nm=s['name']
    defined = nm in lib_defs
    hits=[p for p,t in test_text.items() if nm and nm in t]
    pos=[p for p in hits if 'mutant' not in p and 'negative' not in p]
    neg=[p for p in hits if 'mutant' in p or 'negative' in p]
    out.append({**s,'defined_in_sens':defined,
                'lib_files':lib_files.get(nm,[])[:3],
                'witness_files':len(pos),'falsifier_files':len(neg)})

print("ратифікованих викличних поверхонь:", len(out))
print("з визначенням у SENS:", sum(1 for r in out if r['defined_in_sens']))
print("з хоч одним свідком:", sum(1 for r in out if r['witness_files']>0))
print("з хоч одним фальсифікатором:", sum(1 for r in out if r['falsifier_files']>0))
print("з усім трьом:", sum(1 for r in out if r['defined_in_sens'] and r['witness_files']>0 and r['falsifier_files']>0))
print()
print("--- без визначення в SENS ---")
for r in out:
    if not r['defined_in_sens']:
        print(f"  D{r['width']} {r['bits']:>8} {r['name']}")
Path('/tmp/census.json').write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding='utf-8')
