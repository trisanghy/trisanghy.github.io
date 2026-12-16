#!/usr/bin/env python3
"""Public wheelhouse for exact Python version and host platform. No credentials or user caches."""
import hashlib,json,os,platform,subprocess,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parent
MODE=sys.argv[1]
REQ=sys.argv[2:]
KEY=hashlib.sha256(json.dumps([sys.version_info[:2],platform.system(),platform.machine(),REQ]).encode()).hexdigest()
DIR=ROOT/'vendor'/'wheels'/KEY
MAN=DIR/'manifest.json'
def sha(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
    return h.hexdigest()
def valid():
    try:
        m=json.loads(MAN.read_text())
        return m['key']==KEY and bool(m['files']) and all(
            Path(n).name==n and n.endswith('.whl') and sha(DIR/n)==v for n,v in m['files'].items()
        ) and set(m['files'])=={p.name for p in DIR.glob('*.whl')}
    except (OSError,ValueError,KeyError,TypeError):return False
def pip(*a):
    subprocess.run([sys.executable,'-m','pip','--isolated',*a],check=True)
if MODE=='hydrate':
    if not valid():
        DIR.mkdir(parents=True,exist_ok=True)
        for p in DIR.glob('*.whl'):p.unlink()
        pip('download','--index-url','https://pypi.org/simple','--only-binary=:all:','--dest',str(DIR),*REQ)
        wheels=list(DIR.glob('*.whl'))
        if not wheels or any(p.stat().st_size>95_000_000 for p in wheels):raise SystemExit('Wheelhouse exceeds Git blob limit or is empty')
        MAN.write_text(json.dumps(dict(key=KEY,files={p.name:sha(p) for p in wheels}),indent=2)+'\n')
    print('Verified wheelhouse:',DIR)
elif MODE=='install':
    if valid():
        pip('install','--no-index','--find-links',str(DIR),*REQ)
    else:
        pip('install','--index-url','https://pypi.org/simple',*REQ)
else:raise SystemExit('hydrate or install required')
