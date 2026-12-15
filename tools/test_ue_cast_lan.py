import importlib.util,pathlib,unittest,base64,threading,urllib.request,json,urllib.error
spec=importlib.util.spec_from_file_location("cast",pathlib.Path(__file__).with_name("ue-cast-lan.py"))
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class Tests(unittest.TestCase):
    def setUp(self):
        self.t=0;self.c=m.Cast(lambda:self.t)
    def pair(self,role):
        status,b=self.c.pair(self.c.code,role);self.assertEqual(status,200);return b["token"]
    def test_pcm_round_trip(self):
        s=self.pair("sender");r=self.pair("receiver")
        data=bytes(range(256))*64
        self.assertEqual(self.c.push(r,data,48000)[0],401)
        self.assertEqual(self.c.pull(s,0)[0],401)
        self.assertEqual(self.c.push(s,data,48000)[0],200)
        status,b=self.c.pull(r,0);self.assertEqual(status,200)
        self.assertEqual(base64.b64decode(b["frames"][0]["pcm"]),data)
        self.assertEqual(b["frames"][0]["rate"],48000)
        self.assertEqual(self.c.pull(r,1)[1]["frames"],[])
        self.t=2;self.assertEqual(self.c.pull(r,0)[1]["frames"],[])
        self.assertEqual(self.c.push(s,b"123",48000)[0],400)
    def test_pair_and_expiry(self):
        wrong="000000" if self.c.code!="000000" else "000001"
        for _ in range(5):self.assertEqual(self.c.pair(wrong,"sender")[0],401)
        self.assertEqual(self.c.pair(self.c.code,"sender")[0],429)
        self.pair("receiver");self.assertEqual(self.c.pair(self.c.code,"receiver")[0],429)
        self.t=301;self.assertEqual(self.c.pair(self.c.code,"sender")[0],429)
    def test_live_edge(self):
        s=self.pair("sender");r=self.pair("receiver")
        for _ in range(10):self.c.push(s,b"\0"*16,48000)
        self.assertEqual(self.c.pull(r,0)[1]["gap"],6)
    def test_http(self):
        server=m.http.server.ThreadingHTTPServer(("127.0.0.1",0),m.handler(self.c))
        thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        base="http://127.0.0.1:"+str(server.server_address[1])
        def post(path,data,headers=None):
            req=urllib.request.Request(base+path,data=data,headers=headers or {})
            return json.loads(urllib.request.urlopen(req,timeout=3).read())
        try:
            token=post("/lan/pair",json.dumps({"role":"sender","code":self.c.code}).encode())["token"]
            self.assertEqual(post("/lan/push",b"\0"*16,{"Authorization":"Bearer "+token,"X-Rate":"48000"})["seq"],1)
            self.assertIn(b"BOOM Cast LAB",urllib.request.urlopen(base+"/cast.html",timeout=3).read())
            with self.assertRaises(urllib.error.HTTPError) as ex: post("/lan/pair",b"{}",{"Origin":"https://evil.example"})
            self.assertEqual(ex.exception.code,403)
        finally:server.shutdown();server.server_close();thread.join()
if __name__=="__main__":unittest.main()
