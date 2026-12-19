#!/usr/bin/env python3
"""Verify real Stable package bytes against GitHub metadata and published manifests."""
import hashlib,json,os,pathlib,re,subprocess,sys,tempfile,urllib.error,urllib.request
repo=sys.argv[1]
assert repo in {"open-media-player","open-iptv-pro","open-clipboard-pro","keep-screen-on-apps-schedule"}
url=f"https://api.github.com/repos/trisanghy/{repo}/releases/latest"
headers={"Accept":"application/vnd.github+json","User-Agent":"stable-audit"}
token=os.environ.get("GH_TOKEN")
try:
    with urllib.request.urlopen(urllib.request.Request(url,headers={**headers,**({"Authorization":"Bearer "+token} if token else {})}),timeout=30) as r:
        release=json.load(r)
except urllib.error.HTTPError as e:
    if not token or e.code not in (401,403,404): raise
    with urllib.request.urlopen(urllib.request.Request(url,headers=headers),timeout=30) as r:
        release=json.load(r)
tag=release["tag_name"]
assert not release["draft"] and not release["prerelease"] and re.fullmatch(r"v\d+\.\d+\.\d+(?:\.\d+)?",tag)
version=tag[1:]
assets={a["name"]:a for a in release["assets"]}
if repo=="open-media-player":
    dmg=[n for n in assets if re.fullmatch(rf"OpenMediaPlayer-{re.escape(version)}-mac-arm64-[0-9a-f]+\.dmg",n)]
    assert len(dmg)==1,dmg
    required=[dmg[0],f"OpenMediaPlayer-{version}-windows-x64.zip","SHA256SUMS.txt","LICENSE.txt","THIRD_PARTY.md","REDISTRIBUTION-STATUS.md"]
elif repo=="open-clipboard-pro":
    required=["OpenClipboardPro-universal.dmg","OpenClipboardPro-x86_64.exe","OpenClipboardPro-i686.exe","OpenClipboardPro-x86_64-portable.zip","OpenClipboardPro-i686-portable.zip","SHA256SUMS.txt","OpenClipboardPro-universal.dmg.sha256"]
elif repo=="keep-screen-on-apps-schedule":
    required=[f"Keep-Screen-On-{version}-{arch}-{kind}" for arch in ("amd64","arm64") for kind in ("Setup.exe","Portable.exe","Portable.zip")]
    required += [f"Keep-Screen-On-{version}-mac-universal.{ext}" for ext in ("dmg","zip")] + ["SHA256SUMS.txt"]
else:
    required=[f"Open-IPTV-Pro-{version}-mac-{arch}.dmg" for arch in ("arm64","x64")] + [f"Open-IPTV-Pro-{version}-x64.exe",f"Open-IPTV-Pro-Setup-{version}-x64.exe","SHA256SUMS.txt"]
assert not set(required)-assets.keys(),set(required)-assets.keys()
prefix=f"https://github.com/trisanghy/{repo}/releases/download/{tag}/"
report={"repo":repo,"tag":tag,"source":release["target_commitish"],"assets":{},"result":"FAIL"}
def download(name,folder):
    a=assets[name]
    assert re.fullmatch(r"[A-Za-z0-9_.-]+",name)
    assert a["browser_download_url"]==prefix+name
    p=folder/name
    subprocess.run(["curl","-fLsS","--retry","3","--max-time","600",a["browser_download_url"],"-o",str(p)],check=True)
    with p.open("rb") as f: digest=hashlib.file_digest(f,"sha256").hexdigest()
    assert a["digest"]=="sha256:"+digest and p.stat().st_size==a["size"],name
    return digest
try:
    with tempfile.TemporaryDirectory() as tmp:
        folder=pathlib.Path(tmp)
        manifest={}
        for name in sorted(n for n in assets if n=="SHA256SUMS.txt" or n.endswith(".sha256")):
            download(name,folder)
            for line in (folder/name).read_text().splitlines():
                m=re.match(r"^([0-9a-fA-F]{64})\s+\*?(.+)$",line.strip())
                if m:
                    filename=m[2].removeprefix("./")
                    assert filename not in manifest or manifest[filename]==m[1].lower(),filename
                    manifest[filename]=m[1].lower()
        for name in sorted(n for n in assets if n.lower().endswith((".exe",".dmg",".zip"))):
            digest=download(name,folder)
            assert manifest.get(name)==digest,f"Published manifest missing/mismatched: {name}"
            report["assets"][name]={"sha256":digest,"size":assets[name]["size"],"result":"PASS"}
            print("PASS",name,flush=True)
            (folder/name).unlink()
    report["result"]="PASS"
finally:
    pathlib.Path("audit.json").write_text(json.dumps(report,indent=2)+"\n")
print("PASS published package audit",repo,tag)
