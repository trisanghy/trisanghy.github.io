// Actual audio proof with two isolated Chromium contexts; host ICE only.
// This does NOT validate NAT traversal, TURN, Android playback, or physical speakers.
const assert=require("node:assert/strict");
const {spawn}=require("node:child_process");
const {chromium}=require("playwright-core");
const server=spawn("python3",["tools/ue-cast-lan.py"],{stdio:["ignore","pipe","pipe"]});
async function pin(){
  return new Promise((resolve,reject)=>{
    let text="";
    const timer=setTimeout(()=>reject(Error("LAN relay startup timeout")),10000);
    server.stdout.on("data",buf=>{text+=buf.toString();const m=text.match(/Mã ghép đôi \(5 phút\): (\d{6})/);if(m){clearTimeout(timer);resolve(m[1]);}});
    server.on("error",e=>{clearTimeout(timer);reject(e);});
    server.on("exit",code=>{clearTimeout(timer);reject(Error("LAN relay exited "+code));});
    server.stderr.on("data",buf=>process.stderr.write(buf));
  });
}
async function pages(browser,mode){
  const a=await browser.newContext(),b=await browser.newContext();
  if(mode==="rtc"){
    for(const c of [a,b])await c.addInitScript(()=>{
      const Original=window.RTCPeerConnection;
      window.RTCPeerConnection=new Proxy(Original,{construct(Target,args){return new Target({...args[0],iceServers:[],iceTransportPolicy:"all"});}});
    });
  }
  const sender=await a.newPage(),receiver=await b.newPage();
  for(const p of [sender,receiver])p.on("pageerror",e=>console.error("Browser error:",e.message));
  await Promise.all([sender.goto("http://127.0.0.1:8767/cast.html?mode="+mode+"&role=sender"),receiver.goto("http://127.0.0.1:8767/cast.html?mode="+mode+"&role=receiver")]);
  return {sender,receiver,close:async()=>{await a.close();await b.close();}};
}
async function lan(browser,code){
  const {sender,receiver,close}=await pages(browser,"lan");
  try{
    for(const p of [sender,receiver]){
      await p.locator("#lanCode").fill(code);
      await p.locator("#lanStart").click();
      await p.waitForFunction(()=>connected===true,{},{timeout:15000});
    }
    await sender.locator("#testTone").click();
    await receiver.waitForFunction(()=>played.some(n=>n.buffer.getChannelData(0).some(x=>Math.abs(x)>.01)),{},{timeout:15000});
    const stats=await receiver.evaluate(()=>({...lanStats}));assert(stats.received>0);
    await sender.locator("#stop").click();await receiver.locator("#stop").click();
    assert.equal(await receiver.evaluate(()=>lanRun),false);
    console.log("LAN: received nonzero PCM tone in receiver audio buffer; frames="+stats.received);
  }finally{await close();}
}
async function rtc(browser){
  const {sender,receiver,close}=await pages(browser,"rtc");
  try{
    await sender.locator("#makeOffer").click();
    await sender.waitForFunction(()=>pc?.iceGatheringState==="complete"&&!!document.querySelector("#localSdp").value,{},{timeout:20000});
    await receiver.locator("#remoteSdp").fill(await sender.locator("#localSdp").inputValue());
    await receiver.locator("#makeAnswer").click();
    await receiver.waitForFunction(()=>pc?.iceGatheringState==="complete"&&!!document.querySelector("#localSdp").value,{},{timeout:20000});
    await sender.locator("#remoteSdp").fill(await receiver.locator("#localSdp").inputValue());
    await sender.locator("#applyAnswer").click();
    await Promise.all([sender.waitForFunction(()=>connected===true,{},{timeout:25000}),receiver.waitForFunction(()=>connected===true,{},{timeout:25000})]);
    await receiver.waitForFunction(()=>!!document.querySelector("#remoteAudio").srcObject?.getAudioTracks().length);
    await receiver.evaluate(async()=>{
      const c=new AudioContext(),n=c.createMediaStreamSource(document.querySelector("#remoteAudio").srcObject),a=c.createAnalyser(),m=c.createGain();
      m.gain.value=0;n.connect(a);a.connect(m);m.connect(c.destination);
      await c.resume();window.testAudio={c,a,buffer:new Float32Array(a.fftSize)};
    });
    await sender.locator("#testTone").click();
    await receiver.waitForFunction(()=>{const {a,buffer}=window.testAudio;a.getFloatTimeDomainData(buffer);return buffer.some(x=>Math.abs(x)>.001);},{},{timeout:15000});
    const stats=await receiver.evaluate(async()=>{
      const s=await pc.getStats();let bytes=0,packets=0;s.forEach(x=>{if(x.type==="inbound-rtp"&&(x.kind==="audio"||x.mediaType==="audio")){bytes+=x.bytesReceived||0;packets+=x.packetsReceived||0;}});return {bytes,packets};
    });
    assert(stats.bytes>0&&stats.packets>0);
    await receiver.evaluate(()=>window.testAudio.c.close());
    await sender.locator("#stop").click();await receiver.locator("#stop").click();
    console.log("WebRTC host ICE: decoded nonzero audio; RTP packets="+stats.packets+" bytes="+stats.bytes);
  }finally{await close();}
}
(async()=>{let browser;try{
  const code=await pin();
  browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH,args:["--no-sandbox","--autoplay-policy=no-user-gesture-required"]});
  await lan(browser,code);await rtc(browser);
}catch(e){console.error(e);process.exitCode=1;}finally{if(browser)await browser.close();server.kill();}})();
