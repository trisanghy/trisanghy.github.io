import importlib.util,pathlib,unittest
spec=importlib.util.spec_from_file_location("relay",pathlib.Path(__file__).with_name("ue-relay.py"))
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class Tests(unittest.TestCase):
    def setUp(self):
        self.t=0;self.k="a"*40;self.r=m.Relay(self.k,lambda:self.t)
    def call(self,p,b=None,t=""):return self.r.call(p,b or {},t)
    def pair(self):
        pin=self.call("agent/pair",t=self.k)[1]["code"]
        token=self.call("pair",{"code":pin})[1]["token"]
        self.assertEqual(self.call("pair",{"code":pin})[0],429)
        return token
    def test_roundtrip(self):
        token=self.pair();self.assertFalse(self.call("status",t=token)[1]["online"])
        self.call("agent/poll",{"capabilities":["refresh"]},self.k)
        i="12345678-1234-1234-1234-123456789012"
        self.assertEqual(self.call("command",{"id":i,"action":"power_off"},token)[0],409)
        self.assertEqual(self.call("command",{"id":i,"action":"refresh"},token)[0],202)
        self.assertEqual(self.call("agent/poll",{"capabilities":["refresh"]},self.k)[1]["command"]["id"],i)
        self.assertIsNone(self.call("agent/poll",{"capabilities":["refresh"]},self.k)[1]["command"])
        self.assertEqual(self.call("agent/result",{"id":i,"status":"ok"},self.k)[0],200)
        self.assertEqual(self.call("result",{"id":i},token)[1]["status"],"ok")
        self.call("revoke",t=token);self.assertEqual(self.call("status",t=token)[0],401)
    def test_limits(self):
        self.assertEqual(self.call("agent/pair")[0],401)
        pin=self.call("agent/pair",t=self.k)[1]["code"]
        wrong="000000" if pin!="000000" else "000001"
        for _ in range(5):self.assertEqual(self.call("pair",{"code":wrong})[0],401)
        self.assertEqual(self.call("pair",{"code":pin})[0],429)
    def test_expire(self):
        token=self.pair();self.call("agent/poll",{"capabilities":["refresh"]},self.k)
        i="12345678-1234-1234-1234-123456789012"
        self.call("command",{"id":i,"action":"refresh"},token);self.t=16
        self.assertFalse(self.call("status",t=token)[1]["online"])
        self.assertEqual(self.call("result",{"id":i},token)[1]["status"],"expired")
if __name__=="__main__":unittest.main()
