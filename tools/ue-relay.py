#!/usr/bin/env python3
"""Private single-speaker relay; run behind a trusted HTTPS reverse proxy."""
import hashlib, hmac, http.server, json, os, re, secrets, threading, time
ORIGIN="https://trisanghy.github.io"
ACTIONS={"refresh","volume_up","volume_down","toggle_play","previous","next","power_off"}
def digest(value): return hashlib.sha256(value.encode()).hexdigest()
class Relay:
    def __init__(self,key,clock=time.monotonic):
        if len(key)<32: raise ValueError("UE_AGENT_TOKEN must be a random secret of at least 32 characters")
        self.key=digest(key);self.clock=clock;self.lock=threading.Lock()
        self.pin=None;self.until=0;self.attempts=0;self.sessions=set();self.jobs={};self.state={};self.seen=None
    def call(self,path,b,token=""):
        with self.lock:
            now=self.clock()
            self.jobs={i:j for i,j in self.jobs.items() if now-j["at"]<120}
            for j in self.jobs.values():
                if j["status"]=="pending" and now-j["at"]>=15:j["status"]="expired"
            online=self.seen is not None and now-self.seen<12
            if path.startswith("agent/"):
                if not hmac.compare_digest(digest(token),self.key):return 401,{"error":"Agent authentication required"}
                if path=="agent/pair":
                    if self.pin is None or now>=self.until:
                        self.pin=f"{secrets.randbelow(1000000):06d}";self.until=now+120;self.attempts=0
                    return 200,{"code":self.pin,"expires_in":int(self.until-now)}
                if path=="agent/revoke":
                    self.sessions.clear();self.jobs.clear();self.pin=None
                    return 200,{"ok":True}
                if path=="agent/poll":
                    caps=b.get("capabilities")
                    if not isinstance(caps,list) or any(not isinstance(x,str) or x not in ACTIONS for x in caps):return 400,{"error":"Invalid capabilities"}
                    name=b.get("speaker")
                    self.state={"speaker":name[:64] if isinstance(name,str) else "BOOM","capabilities":sorted(set(caps))}
                    for k in ("volume","battery"):
                        n=b.get(k);self.state[k]=n if type(n) is int and 0<=n<=100 else None
                    self.seen=now
                    for i,j in self.jobs.items():
                        if j["status"]=="pending" and not j["claimed"]:
                            if j["action"] not in caps:j["status"]="failed";continue
                            j["claimed"]=True
                            return 200,{"command":{"id":i,"action":j["action"]}}
                    return 200,{"command":None}
                if path=="agent/result":
                    i=b.get("id");j=self.jobs.get(i) if isinstance(i,str) else None
                    if not j or not j["claimed"] or j["status"]!="pending":return 404,{"error":"No active command"}
                    if b.get("status") not in ("ok","failed"):return 400,{"error":"Invalid result"}
                    j["status"]=b["status"];return 200,{"ok":True}
                return 404,{"error":"Not found"}
            if path=="pair":
                code=b.get("code")
                if self.pin is None or now>=self.until or self.attempts>=5:return 429,{"error":"Mã hết hạn hoặc quá số lần thử"}
                if not isinstance(code,str) or not hmac.compare_digest(code,self.pin):
                    self.attempts+=1;return 401,{"error":"Sai mã"}
                if len(self.sessions)>=8:return 409,{"error":"Đã đủ số phiên"}
                t=secrets.token_urlsafe(32);self.sessions.add(digest(t));self.pin=None
                return 200,{"token":t}
            owner=digest(token)
            if owner not in self.sessions:return 401,{"error":"Phiên chưa ghép đôi"}
            if path=="status":return 200,{**self.state,"online":online,"capabilities":self.state.get("capabilities",[]) if online else []}
            if path=="revoke":
                self.sessions.remove(owner);self.jobs={i:j for i,j in self.jobs.items() if j["owner"]!=owner}
                return 200,{"ok":True}
            i=b.get("id");j=self.jobs.get(i) if isinstance(i,str) else None
            if path=="result":
                if not j or j["owner"]!=owner:return 404,{"error":"Không tìm thấy lệnh"}
                return 200,{"status":j["status"]}
            if path=="command":
                action=b.get("action")
                if not isinstance(i,str) or not re.fullmatch(r"[0-9a-f-]{36}",i) or not isinstance(action,str) or action not in ACTIONS:return 400,{"error":"Lệnh không hợp lệ"}
                if j:return (200,{"accepted":True}) if j["owner"]==owner and j["action"]==action else (409,{"error":"Trùng lệnh"})
                if not online or action not in self.state.get("capabilities",[]):return 409,{"error":"Loa không sẵn sàng"}
                if len(self.jobs)>=64 or any(x["status"]=="pending" for x in self.jobs.values()):return 409,{"error":"Đang xử lý lệnh"}
                self.jobs[i]={"owner":owner,"action":action,"at":now,"claimed":False,"status":"pending"};return 202,{"accepted":True}
            return 404,{"error":"Not found"}
def handler(relay):
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self,*args):pass
        def reply(self,status,data):
            out=json.dumps(data,ensure_ascii=False).encode()
            self.send_response(status);self.send_header("Content-Type","application/json");self.send_header("Cache-Control","no-store");self.send_header("Vary","Origin")
            if self.headers.get("Origin")==ORIGIN:self.send_header("Access-Control-Allow-Origin",ORIGIN)
            self.send_header("Content-Length",str(len(out)));self.end_headers();self.wfile.write(out)
        def do_OPTIONS(self):
            if self.headers.get("Origin")!=ORIGIN:return self.reply(403,{"error":"Denied"})
            self.send_response(204);self.send_header("Access-Control-Allow-Origin",ORIGIN);self.send_header("Access-Control-Allow-Methods","POST, OPTIONS");self.send_header("Access-Control-Allow-Headers","Content-Type, Authorization");self.send_header("Vary","Origin");self.end_headers()
        def do_POST(self):
            self.connection.settimeout(8)
            origin=self.headers.get("Origin")
            if origin not in (None,ORIGIN) or not self.path.startswith("/v1/") or (origin and self.path.startswith("/v1/agent/")):return self.reply(403,{"error":"Denied"})
            try:
                n=int(self.headers.get("Content-Length","0"))
                if not 0<n<=4096 or self.headers.get("Transfer-Encoding"):return self.reply(413,{"error":"Invalid size"})
                b=json.loads(self.rfile.read(n))
                if not isinstance(b,dict):raise ValueError()
            except (ValueError,UnicodeError,OSError):return self.reply(400,{"error":"Invalid request"})
            auth=self.headers.get("Authorization","")
            self.reply(*relay.call(self.path[4:],b,auth[7:] if auth.startswith("Bearer ") else ""))
    return Handler
if __name__=="__main__":
    http.server.ThreadingHTTPServer(("127.0.0.1",8766),handler(Relay(os.environ.get("UE_AGENT_TOKEN","")))).serve_forever()
