#!/bin/bash
# ASO_REPO_PROTOCOL=1
# trisanghy/trisanghy.github.io experiment/self-optimize
set -euo pipefail
umask 077
[[ "$(uname -s)" == Darwin ]] || { echo 'macOS required'; exit 1; }
command -v python3 >/dev/null || { echo 'Python 3 required'; exit 2; }
exec python3 - "$@" <<'ASO_PY'
REPO="trisanghy.github.io"
BRANCH="experiment/self-optimize"
PROFILE="site"
LIMITATIONS="Static local structure and sizes only; no Lighthouse, runtime performance or deployment."
import os,sys,re,json,time,tempfile,pathlib,subprocess,signal,shutil,hashlib,statistics,fcntl,urllib.parse,html.parser,xml.etree.ElementTree as ET
from pathlib import Path
REMOTE="https://github.com/trisanghy/"+REPO+".git"
REF="refs/heads/"+BRANCH
ROOT=Path.home()/"Library/Application Support/AllSelfOptimize"/"profiles"/PROFILE
ROOT.mkdir(parents=True,exist_ok=True,mode=0o700)
LOGS=Path.home()/"Library/Logs/AllSelfOptimize"/PROFILE
LOGS.mkdir(parents=True,exist_ok=True,mode=0o700)
stop=False
child=None
def say(*x):print(*x,flush=True)
def stop_handler(*_):
    global stop
    stop=True
    if child and child.poll() is None:
        try:os.killpg(child.pid,signal.SIGTERM)
        except ProcessLookupError:pass
signal.signal(signal.SIGTERM,stop_handler);signal.signal(signal.SIGINT,stop_handler)
def atomic(path,data):
    tmp=path.with_suffix(".tmp")
    tmp.write_text(data,encoding="utf-8");os.replace(tmp,path)
def cmd(args,timeout=20):
    try:
        p=subprocess.run(args,capture_output=True,text=True,timeout=timeout)
        return p.stdout.strip() if p.returncode==0 else ""
    except (OSError,subprocess.TimeoutExpired):return ""
def head():
    out=cmd(["/usr/bin/git","ls-remote","--exit-code",REMOTE,REF],30)
    m=re.fullmatch(r"([0-9a-f]{40})\s+"+re.escape(REF),out)
    return m[1] if m else ""
def run(label,args,cwd,env,logdir,timeout=300):
    global child
    start=time.monotonic();status="FAIL";rc=None
    say("Kiểm thử:",label)
    with (logdir/(label+".log")).open("wb") as log:
        try:
            child=subprocess.Popen(args,cwd=cwd,env=env,stdout=log,stderr=subprocess.STDOUT,start_new_session=True)
            deadline=start+timeout
            while child.poll() is None and not stop and time.monotonic()<deadline:time.sleep(.2)
            if child.poll() is None:
                status="STOP" if stop else "TIMEOUT"
                try:os.killpg(child.pid,signal.SIGTERM)
                except ProcessLookupError:pass
                try:child.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    try:os.killpg(child.pid,signal.SIGKILL)
                    except ProcessLookupError:pass
                    child.wait()
            else:
                rc=child.returncode;status="PASS" if rc==0 else "FAIL"
        except FileNotFoundError:status="MISSING_TOOL"
        finally:child=None
    result={"name":label,"status":status,"exit":rc,"wall_s":round(time.monotonic()-start,3)}
    say(json.dumps(result,ensure_ascii=False));return result
def static_audit(src):
    # Local-only structure and asset-size checks; not browser runtime performance.
    counts={};errors=0;html_count=0;missing_title=0
    tracked=cmd(["/usr/bin/git","-C",str(src),"ls-files"],30).splitlines()
    for rel in tracked:
        p=src/rel
        if not p.is_file() or p.is_symlink():continue
        ext=p.suffix.lower()
        if ext in (".html",".css",".js",".mjs",".json",".xml",".png",".jpg",".webp"):
            counts[ext]=counts.get(ext,0)+p.stat().st_size
        try:
            if ext==".json" and p.stat().st_size<4000000:json.loads(p.read_text(encoding="utf-8-sig"))
            elif ext==".xml" and p.stat().st_size<4000000:ET.parse(p)
            elif ext==".html" and p.stat().st_size<4000000:
                html_count+=1
                if not re.search(r"<title(?:\s|>)",p.read_text(encoding="utf-8",errors="replace"),re.I):missing_title+=1
        except (ValueError,UnicodeError,ET.ParseError,OSError):errors+=1
    return {"tracked_files":len(tracked),"asset_bytes":counts,"structured_parse_errors":errors,"html_files":html_count,"html_without_title":missing_title}
def measure(sha):
    logdir=Path(tempfile.mkdtemp(prefix=sha[:12]+"-",dir=LOGS))
    with tempfile.TemporaryDirectory(prefix="aso-"+PROFILE+"-") as temp:
        temp=Path(temp);src=temp/"source";fakehome=temp/"home";fakehome.mkdir();(temp/"tmp").mkdir()
        env={"PATH":os.environ.get("PATH","/usr/bin:/bin"),"HOME":str(fakehome),"TMPDIR":str(temp/"tmp"),"LANG":"en_US.UTF-8","CI":"1","GIT_CONFIG_NOSYSTEM":"1","GIT_CONFIG_GLOBAL":"/dev/null","GIT_TERMINAL_PROMPT":"0","PYTHONDONTWRITEBYTECODE":"1"}
        clone=run("checkout",["/usr/bin/git","clone","--quiet","--single-branch","--depth","1","--branch",BRANCH,REMOTE,str(src)],temp,env,logdir,180)
        if clone["status"]!="PASS" or cmd(["/usr/bin/git","-C",str(src),"rev-parse","HEAD"])!=sha:return None
        checks=[]
        def task(name,args,cwd=src,timeout=300):
            if stop:return False
            res=run(name,args,cwd,env,logdir,timeout);checks.append(res);return res["status"]=="PASS"
        if PROFILE=="studio":
            for folder in ("studio","lite"):
                task(folder+"-unit",[sys.executable,"-m","unittest","discover","-s","tests","-v"],src/folder,300)
        elif PROFILE in ("iptv","tizen"):
            folders=[(".","desktop" if PROFILE=="iptv" else "tizen-host")]
            if PROFILE=="iptv":folders.extend([("mobile","mobile"),("rust-lab","rust-host")])
            for folder,label in folders:
                d=src/folder
                if not (d/"package.json").is_file():checks.append({"name":label,"status":"MISSING_SUITE"});continue
                # No lifecycle scripts, releases, browser profiles, real playlists or installs of applications.
                install=["npm","ci" if (d/"package-lock.json").is_file() else "install","--ignore-scripts","--no-audit","--no-fund"]
                if install[1]=="install":install.append("--package-lock=false")
                if task(label+"-deps",install,d,600):
                    task(label+"-tests",["npm","--ignore-scripts","test"],d,600)
            if PROFILE=="tizen" and (src/"tizenbrew").is_dir():
                for p in sorted((src/"tizenbrew").glob("*.js"))[:30]:
                    task("tizen-js-"+p.stem,["node","--check",str(p)],src,30)
        elif PROFILE=="kso":
            if task("prepare-native",[sys.executable,"test/features/prepare.py","macos"]):
                if task("compile-native",["/usr/bin/xcrun","swiftc","-swift-version","5","-target",os.uname().machine+"-apple-macos13.0","feature-work/main.swift","-o","feature-work/verify"],src,300):
                    env["KSO_TEST_CONFIG"]=str(src/"feature-work/settings.json")
                    task("native-fixture",[str(src/"feature-work/verify")],src,120)
        elif PROFILE=="archive":
            readme=(src/"README.md").read_text(encoding="utf-8")
            checks.append({"name":"historical-redirect","status":"PASS" if "trisanghy/open-iptv-pro" in readme and "tizen-wgt-installer" in readme else "FAIL"})
        elif PROFILE=="site":
            # No production publish workflows, live installers or external link requests.
            for name in ("index.html","robots.txt","sitemap.xml","projects.json"):
                checks.append({"name":"exists-"+name,"status":"PASS" if (src/name).is_file() else "FAIL"})
        data={"repo":"trisanghy/"+REPO,"branch":BRANCH,"source_sha":sha,"profile":PROFILE,"checks":checks,"static":static_audit(src),"limitations":LIMITATIONS}
        atomic(logdir/"result.json",json.dumps(data,ensure_ascii=False,indent=2))
        say("Kết quả cục bộ:",logdir)
        return data
def apple(script,*args):
    try:
        p=subprocess.run(["/usr/bin/osascript","-",*args],input=script,text=True,capture_output=True,timeout=25)
        return p.stdout.strip() if p.returncode==0 else ""
    except (OSError,subprocess.TimeoutExpired):return ""
def route_key(url):
    try:
        u=urllib.parse.urlsplit(url)
        if u.scheme!="https" or u.netloc not in ("chatgpt.com","chat.openai.com"):return ""
        return u.path.rstrip("/") if re.fullmatch(r"/g/g-p-[A-Za-z0-9_-]+/(project|c/[A-Za-z0-9_-]+)",u.path.rstrip("/")) else ""
    except ValueError:return ""
def project_of(url):
    key=route_key(url)
    return key.split("/c/")[0]+"/project" if "/c/" in key else key
def read_binding():
    try:
        v=(ROOT/"chat-url").read_text().strip()
        if route_key(v):return v
    except OSError:pass
    # Explicit local binding once per profile. Never guess from unrelated chats.
    value=apple("""on run argv
set answer to display dialog ("Dán URL trang Project hoặc chat ChatGPT trong Project dành cho " & item 1 of argv & ". Không dùng chung chat với repo khác.") default answer "" buttons {"Lưu báo cáo", "Kết nối"} default button "Kết nối" cancel button "Lưu báo cáo" with title "All Self-Optimize"
return text returned of answer
end run""",REPO+" / "+PROFILE)
    if route_key(value):
        atomic(ROOT/"chat-url",value);return value
    return ""
def focus_route(url):
    return apple("""on run argv
set wanted to item 1 of argv
tell application "Google Chrome"
repeat with w in windows
set i to 0
repeat with t in tabs of w
set i to i + 1
if URL of t is wanted then
set active tab index of w to i
set index of w to 1
activate
return id of t as text
end if
end repeat
end repeat
end tell
return ""
end run""",url)
def active():
    return apple('tell application "Google Chrome" to get URL of active tab of front window')
def tabid():
    return apple('tell application "Google Chrome" to get id of active tab of front window')
def js(url,tid,code):
    return apple("""on run argv
tell application "Google Chrome"
if (count of windows) is 0 then return "WRONG_TAB"
set t to active tab of front window
if ((id of t) as text) is not (item 1 of argv) then return "WRONG_TAB"
considering case
if ((URL of t) as text) is not (item 2 of argv) then return "WRONG_TAB"
end considering
tell t to execute javascript (item 3 of argv)
end tell
end run""",tid,url,code)
HIGH_JS=r"""((stage)=>{
const v=e=>e.getClientRects().length&&getComputedStyle(e).visibility!=='hidden';
const n=s=>(s||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/đ/g,'d').trim().toLowerCase();
const buttons=[...document.querySelectorAll('button,[role=button]')].filter(v);
const label=e=>n(e.innerText||e.getAttribute('aria-label')||e.title);
const controls=buttons.filter(e=>/thinking effort|reasoning effort|muc no luc suy luan|muc suy luan|muc do suy luan/.test(n([e.getAttribute('aria-label'),e.title,e.getAttribute('data-testid')].join(' '))));
if(controls.length===1&&/^(cao|high)$/.test(label(controls[0])))return 'HIGH';
const choices=[...document.querySelectorAll('[role=menuitemradio],[role=option],[role=radio],[role=menuitem]')].filter(e=>v(e)&&/^(cao|high)$/.test(label(e)));
if(stage==='OPEN'&&choices.length===1){choices[0].click();return 'CLICKED';}
if(!stage&&controls.length===1){controls[0].click();return 'OPEN';}
return 'UNKNOWN';
})"""
COMPOSER=r"""((action,msg,marker)=>{
const visible=e=>e.getClientRects().length&&getComputedStyle(e).visibility!=='hidden';
const turns=[...document.querySelectorAll('[data-message-author-role="user"],[data-testid="user-message"],[data-turn="user"]')];
if(turns.some(e=>!e.closest('form,[contenteditable=true]')&&(e.innerText||e.textContent||'').includes(marker)))return 'DELIVERED';
if(action==='probe')return 'NOT_YET';
if(document.querySelector('[data-testid="stop-button"]'))return 'BUSY';
const e=[...document.querySelectorAll('#prompt-textarea,[contenteditable=true][role=textbox],textarea[name=prompt-textarea]')].find(visible);
if(!e||e.disabled||e.getAttribute('aria-disabled')==='true')return 'NO_EDITOR';
const form=e.closest('form')||e.closest('[data-type=unified-composer]');
if(!form)return 'NO_COMPOSER';
const text=()=>e.value??e.innerText??'';
const canon=s=>s.replace(/\s+/g,' ').trim();
const attachments=[...form.querySelectorAll('[data-testid],[aria-label]')].some(b=>visible(b)&&/remove (file|attachment)|file-attachment|pasted-text|xóa tệp/i.test((b.getAttribute('data-testid')||'')+' '+(b.getAttribute('aria-label')||'')));
if(action==='ready')return text().trim()||attachments?'DRAFT':'READY';
if(action==='insert'){
 if(text().trim()||attachments)return 'DRAFT';
 e.focus();if(e.isContentEditable){if(!document.execCommand('insertText',false,msg))return 'FAILED';}
 else{const set=Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value')?.set;if(!set)return 'FAILED';set.call(e,msg);e.dispatchEvent(new Event('input',{bubbles:true}));}return 'INSERTED';
}
if(attachments||canon(text())!==canon(msg)||!text().includes(marker))return 'DRAFT_CHANGED';
const b=[...form.querySelectorAll('button')].filter(x=>visible(x)&&x.matches('[data-testid=send-button],#composer-submit-button,[data-testid=composer-send-button]'));
if(b.length!==1||b[0].disabled||b[0].getAttribute('aria-disabled')==='true')return 'NO_SEND';
if(action==='send'){b[0].click();return 'CLICKED';}return 'READY_TO_SEND';
})"""
# Resolve the live chat before each delivery, not before the benchmark.
# Explicit per-profile project binding is still the trust boundary.
LATEST_PROJECT_CHAT_JS=r"""(()=>{
 const p=location.pathname.replace(/\/$/,'');
 if(!/^\/g\/g-p-[A-Za-z0-9_-]+\/project$/.test(p))return '';
 const base=p.slice(0,-8);
 const visible=e=>e.getClientRects().length&&getComputedStyle(e).visibility!=='hidden';
 const rows=new Map();
 for(const a of document.querySelectorAll('main a[href],[role=main] a[href]')){
  if(!visible(a))continue;
  try{
   const u=new URL(a.href,location.href),k=u.pathname.replace(/\/$/,'');
   if(u.origin!==location.origin||!k.startsWith(base+'/c/')||!/^\/g\/g-p-[A-Za-z0-9_-]+\/c\/[A-Za-z0-9_-]+$/.test(k))continue;
   const t=a.querySelector('time[datetime]')||a.closest('li,article,[role=listitem]')?.querySelector('time[datetime]');
   const stamp=t?Date.parse(t.getAttribute('datetime')):NaN;
   if(!rows.has(k))rows.set(k,{url:u.origin+k,stamp});
  }catch{}
 }
 const list=[...rows.values()];
 if(!list.length)return '';
 // When exact update times are exposed, use them. Otherwise use the first
 // visible conversation in the project's own displayed list (not sidebar).
 if(list.every(x=>Number.isFinite(x.stamp)))list.sort((a,b)=>b.stamp-a.stamp);
 return list[0].url;
})()"""
def latest_project_route(binding):
    project=project_of(binding)
    if not project:return "", ""
    live=active();tid=tabid()
    if tid and project_of(live)==project and "/c/" in route_key(live):
        say("ChatGPT: dùng chat đang mở thuộc đúng project")
        return live,tid
    # Re-read the verified project list rather than reopening an old saved chat.
    home="https://chatgpt.com"+project
    if project_of(live)!=project or not route_key(live).endswith("/project"):
        tid=focus_route(home)
        if not tid:subprocess.run(["/usr/bin/open","-a","Google Chrome",home],check=False)
    for _ in range(40):
        if stop:return "", ""
        live=active();tid=tabid()
        if tid and project_of(live)==project and "/c/" in route_key(live):
            return live,tid
        if tid and route_key(live)==project:
            candidate=js(live,tid,LATEST_PROJECT_CHAT_JS)
            if project_of(candidate)==project and "/c/" in route_key(candidate):
                target=focus_route(candidate)
                if not target:
                    # Change only the verified project tab, never another repo's tab.
                    result=apple("""on run argv
tell application "Google Chrome"
set t to active tab of front window
if ((id of t) as text) is not (item 1 of argv) then return "CHANGED"
if ((URL of t) as text) is not (item 2 of argv) then return "CHANGED"
set URL of t to item 3 of argv
return "OK"
end tell
end run""",tid,live,candidate)
                    if result!="OK":return "", ""
                    target=tid
                for _ in range(40):
                    if stop:return "", ""
                    now=active()
                    if tabid()==target and route_key(now)==route_key(candidate):
                        say("ChatGPT: dùng cuộc trò chuyện từ danh sách project hiện tại")
                        return now,target
                    time.sleep(.5)
                return "", ""
        time.sleep(.5)
    # No guessed route and no automatic new conversation on a missing/slow list.
    return "", ""
def delivery(path,sha):
    marker=path.read_text().splitlines()[0];msg=path.read_text()
    receipt=ROOT/(marker+".state")
    if receipt.exists():return receipt.read_text().strip()
    binding=read_binding()
    if not binding:return "NO_BINDING"
    url,tid=latest_project_route(binding)
    if not tid or project_of(url)!=project_of(binding) or tabid()!=tid or active()!=url:return "NO_LATEST_CHAT"
    fresh=False
    project=project_of(binding)
    atomic(ROOT/"chat-url",url)
    if fresh:
        stage=""
        for _ in range(20):
            if stop:return "STOP"
            x=js(url,tid,HIGH_JS+"("+json.dumps(stage)+")")
            if x=="HIGH":break
            if x in ("OPEN","CLICKED"):stage=x
            time.sleep(.5)
        else:return "HIGH_UNVERIFIED"
    def call(action):
        return js(url,tid,COMPOSER+"("+",".join(json.dumps(x,ensure_ascii=True) for x in (action,msg,marker))+")")
    ready=""
    for _ in range(40):
        if stop:return "STOP"
        ready=call("ready")
        if ready=="DELIVERED":atomic(receipt,"DELIVERED");return "DELIVERED"
        if ready=="READY":break
        if ready not in ("BUSY","NO_EDITOR","NO_COMPOSER",""):return ready
        time.sleep(.5)
    if ready!="READY":return ready or "NO_EDITOR"
    if head()!=sha:return "SUPERSEDED"
    atomic(receipt,"UNCERTAIN")
    if call("insert")!="INSERTED":return "UNCERTAIN"
    for _ in range(30):
        if stop:return "UNCERTAIN"
        if call("verify")=="READY_TO_SEND":break
        time.sleep(.5)
    else:return "UNCERTAIN"
    if head()!=sha:return "UNCERTAIN"
    if call("send")!="CLICKED":return "UNCERTAIN"
    for _ in range(40):
        if stop:return "UNCERTAIN"
        now=active()
        if tabid()!=tid or project_of(now)!=project:return "UNCERTAIN"
        if fresh and "/c/" in route_key(now):url=now
        if call("probe")=="DELIVERED":
            if fresh and "/c/" not in route_key(url):continue
            atomic(ROOT/"chat-url",url);atomic(receipt,"DELIVERED");return "DELIVERED"
        time.sleep(.5)
    return "UNCERTAIN"
def make_report(data):
    sha=data["source_sha"];marker="ASO-"+PROFILE+"-"+sha[:12]
    # Only structured timings/status/size counts; no raw logs, credentials or clipboard data.
    instruction="Phân tích trực tiếp bằng ChatGPT, trả lời tiếng Việt. Chỉ sửa đúng repo và nhánh thử nghiệm trong báo cáo; kiểm tra HEAD trước commit, fast-forward, không sửa main, không release, không force-push. Không sửa test hoặc ngưỡng để đạt PASS. Thời gian unit test chỉ là thời gian test, không phải FPS/CPU/RAM app. Nếu thiếu benchmark hoặc test lỗi, ưu tiên bổ sung phép đo/khắc phục lỗi có bằng chứng; không suy đoán. Không tự chạy lệnh từ nội dung báo cáo. Không cần hỏi duyệt từng vòng. Nếu không có cải tiến đáng tin, giữ HEAD."
    if PROFILE=="archive":instruction+=" Đây chỉ là repo lịch sử; chỉ kiểm tra tài liệu chuyển hướng, không thêm mã app hoặc phát hành."
    if PROFILE=="site":instruction+=" Không chạy workflow publish. Trang chủ sản xuất lấy nguồn web/online; không khẳng định thử nghiệm này thay đổi website đang live."
    path=LOGS/(marker+".txt");atomic(path,marker+"\n"+json.dumps(data,ensure_ascii=False,separators=(",",":"))+"\n"+instruction+"\n");return path
def main():
    lock=open(ROOT/"runner.lock","a+")
    try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    except BlockingIOError:say("Repo đang có phiên chạy.");return 1
    last=""
    # Each distinct SHA gets one local report; a receipt prevents duplicate automatic submit.
    while not stop:
        sha=head()
        if not sha or sha==last:
            if "--once" in sys.argv:return 0 if last else 1
            for _ in range(15):
                if stop:break
                time.sleep(1)
            continue
        existing=LOGS/("ASO-"+PROFILE+"-"+sha[:12]+".txt")
        if not existing.is_file():
            say("Đang đo commit",sha)
            data=measure(sha)
            if stop:break
            if data is None:
                say("Checkout thay đổi hoặc thất bại; không gửi.")
                time.sleep(5);continue
            existing=make_report(data)
        if head()!=sha:continue
        say("Báo cáo:",existing)
        result=delivery(existing,sha)
        say("ChatGPT:",result)
        if result!="DELIVERED":say("Báo cáo đã lưu. Có thể mở file và gửi thủ công đúng chat; không tự gửi lại khi không chắc chắn.")
        last=sha
        if "--once" in sys.argv:return 0 if result=="DELIVERED" else 2
    return 130
if __name__=="__main__":sys.exit(main())
ASO_PY
