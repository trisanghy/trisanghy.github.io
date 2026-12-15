#!/usr/bin/env python3
"""Explicit LAN-only PCM experiment. No TLS, no Internet port forwarding."""
import base64
import hashlib
import hmac
import http.server
import ipaddress
import json
from collections import deque
from pathlib import Path
import secrets
import threading
import time
from urllib.parse import urlsplit, parse_qs

ROOT = Path(__file__).resolve().parents[1] / "ue"
PORT = 8767
ROLES = ("sender", "receiver")
MAX_FRAME = 32768
def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()
def private_ipv4(value):
    try:
        ip = ipaddress.IPv4Address(value)
        return any(ip in ipaddress.IPv4Network(n) for n in ("10.0.0.0/8","172.16.0.0/12","192.168.0.0/16","127.0.0.0/8"))
    except ValueError:
        return False
def host_ok(host):
    name, sep, port = host.partition(":")
    return (not sep or port.isdigit()) and (name.lower() == "localhost" or private_ipv4(name))

class Cast:
    def __init__(self, clock=time.monotonic):
        self.clock = clock
        self.lock = threading.Lock()
        self.code = f"{secrets.randbelow(1000000):06d}"
        self.deadline = clock() + 300
        self.attempts = dict.fromkeys(ROLES,0)
        self.tokens = {}
        self.frames = deque(maxlen=24)
        self.seq = 0
        self.seen = {}
    def role(self, token):
        d = digest(token)
        return next((r for r,k in self.tokens.items() if hmac.compare_digest(k,d)),None)
    def pair(self, code, role):
        with self.lock:
            if role not in ROLES:
                return 400,{"error":"Invalid role"}
            if role in self.tokens or self.clock() >= self.deadline or self.attempts[role] >= 5:
                return 429,{"error":"Pairing unavailable"}
            if not isinstance(code,str) or len(code)!=6 or not code.isascii() or not code.isdigit() or not hmac.compare_digest(code,self.code):
                self.attempts[role]+=1
                return 401,{"error":"Wrong code"}
            token=secrets.token_urlsafe(32)
            self.tokens[role]=digest(token)
            self.seen[role]=self.clock()
            return 200,{"token":token}
    def push(self, token, pcm, rate):
        with self.lock:
            if self.role(token)!="sender":
                return 401,{"error":"Sender authentication required"}
            if not 0<len(pcm)<=MAX_FRAME or len(pcm)%4 or not 8000<=rate<=96000:
                return 400,{"error":"Invalid PCM"}
            now=self.clock()
            # Limit flood; normal browser sends about 12 frames/s.
            recent=sum(1 for f in self.frames if now-f[0]<1)
            if recent>=25:
                return 429,{"error":"Too many frames"}
            self.seq+=1
            self.frames.append((now,self.seq,rate,pcm))
            self.seen["sender"]=now
            return 200,{"seq":self.seq}
    def pull(self, token, after):
        with self.lock:
            if self.role(token)!="receiver":
                return 401,{"error":"Receiver authentication required"}
            if not 0<=after<=self.seq:
                return 400,{"error":"Invalid cursor"}
            now=self.clock();self.seen["receiver"]=now
            fresh=[f for f in self.frames if now-f[0]<1.5 and f[1]>after]
            # New receivers start at the live edge; slow receivers skip stale frames.
            fresh=fresh[-4:]
            gap=max(0,fresh[0][1]-after-1) if fresh else 0
            return 200,{"gap":gap,"frames":[{"seq":seq,"rate":rate,"pcm":base64.b64encode(pcm).decode("ascii")} for _,seq,rate,pcm in fresh]}
    def status(self, token):
        with self.lock:
            role=self.role(token)
            if not role:
                return 401,{"error":"Pair first"}
            now=self.clock();self.seen[role]=now
            return 200,{r:r in self.seen and now-self.seen[r]<12 for r in ROLES}

def handler(cast):
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self,*args): pass
        def reply(self,status,body,mime="application/json"):
            if isinstance(body,dict): body=json.dumps(body,separators=(",",":")).encode()
            self.send_response(status)
            self.send_header("Content-Type",mime)
            self.send_header("Cache-Control","no-store")
            self.send_header("X-Content-Type-Options","nosniff")
            self.send_header("Referrer-Policy","no-referrer")
            self.send_header("Content-Length",str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        def allowed(self):
            self.connection.settimeout(8)
            host=self.headers.get("Host","")
            origin=self.headers.get("Origin")
            return private_ipv4(self.client_address[0]) and host_ok(host) and origin in (None,"http://"+host)
        def token(self):
            auth=self.headers.get("Authorization","")
            return auth[7:] if auth.startswith("Bearer ") else ""
        def do_GET(self):
            if not self.allowed(): return self.reply(403,{"error":"LAN only"})
            u=urlsplit(self.path)
            if u.path=="/":
                self.send_response(302);self.send_header("Location","/cast.html?mode=lan&role=sender");self.send_header("Content-Length","0");self.end_headers();return
            files={"/cast.html":("cast.html","text/html; charset=utf-8"),"/cast.js":("cast.js","application/javascript; charset=utf-8"),"/style.css":("style.css","text/css; charset=utf-8")}
            if u.path in files:
                name,mime=files[u.path]
                try: data=(ROOT/name).read_bytes()
                except OSError: return self.reply(404,{"error":"Missing website file"})
                return self.reply(200,data,mime)
            if u.path=="/lan/status": return self.reply(*cast.status(self.token()))
            if u.path=="/lan/pull":
                try: after=int(parse_qs(u.query).get("after",["0"])[0])
                except ValueError: return self.reply(400,{"error":"Invalid cursor"})
                return self.reply(*cast.pull(self.token(),after))
            return self.reply(404,{"error":"Not found"})
        def do_POST(self):
            if not self.allowed(): return self.reply(403,{"error":"LAN only"})
            try:
                n=int(self.headers.get("Content-Length","0"))
                limit=MAX_FRAME if self.path=="/lan/push" else 512
                if self.headers.get("Transfer-Encoding") or not 0<n<=limit: return self.reply(413,{"error":"Invalid size"})
                body=self.rfile.read(n)
                if len(body)!=n: raise ValueError()
                if self.path=="/lan/push":
                    return self.reply(*cast.push(self.token(),body,int(self.headers.get("X-Rate","0"))))
                if self.path=="/lan/pair":
                    b=json.loads(body)
                    if not isinstance(b,dict): raise ValueError()
                    return self.reply(*cast.pair(b.get("code"),b.get("role")))
            except (ValueError,UnicodeError,OSError): return self.reply(400,{"error":"Invalid request"})
            return self.reply(404,{"error":"Not found"})
    return Handler

if __name__=="__main__":
    cast=Cast()
    server=http.server.ThreadingHTTPServer(("0.0.0.0",PORT),handler(cast))
    print("BOOM Cast LAN only · http://localhost:8767",flush=True)
    print("Mã ghép đôi (5 phút): "+cast.code,flush=True)
    print("Điện thoại: dùng IP LAN của Mac, cổng 8767. Không mở cổng ra Internet.",flush=True)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: server.server_close()
