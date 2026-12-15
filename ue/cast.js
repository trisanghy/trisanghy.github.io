"use strict";
const $=id=>document.getElementById(id);
const params=new URLSearchParams(location.search);
const isLanHost=location.protocol==="http:"&&(location.hostname==="localhost"||location.hostname==="127.0.0.1"||/^\d+\.\d+\.\d+\.\d+$/.test(location.hostname));
$("mode").value=params.get("mode")==="rtc"?"rtc":"lan";
$("role").value=params.get("role")==="receiver"?"receiver":"sender";
let pc=null,ctx=null,bus=null,processor=null,mute=null,input=null,sourceStop=null,lanToken="",lanRole="",lanRun=false,gen=0,pushQueue=[],pushing=false,playAt=0,played=[],lastSeq=0,log=[],statsTimer=null,connected=false,sourceUrl=null,sinkContext=null;
let lanStats={sent:0,received:0,dropped:0,underrun:0};
const mode=()=>$("mode").value,role=()=>$("role").value;
function report(s){$("castStatus").textContent=s;log.push(new Date().toISOString()+" "+s);if(log.length>50)log.shift();$("castLog").textContent=log.join("\n");}
function paint(){
  $("lan").hidden=mode()!=="lan";$("rtc").hidden=mode()!=="rtc";
  $("lanJump").hidden=isLanHost;$("lanPair").hidden=!isLanHost;
  $("source").hidden=role()!=="sender";$("sink").hidden=role()!=="receiver";
  $("makeOffer").hidden=role()!=="sender";$("applyAnswer").hidden=role()!=="sender";$("makeAnswer").hidden=role()!=="receiver";
  $("remoteAudio").hidden=mode()!=="rtc";
  ["playFile","testTone","shareAudio"].forEach(x=>$(x).disabled=!connected||role()!=="sender");
}
function stopSource(){if(sourceStop){try{sourceStop();}catch{}sourceStop=null;}if(input){try{input.disconnect();}catch{}input=null;}if(sourceUrl){URL.revokeObjectURL(sourceUrl);sourceUrl=null;}}
function stopAll(announce=true){
  gen++;connected=false;lanRun=false;lanToken="";lanRole="";pushQueue=[];pushing=false;stopSource();
  if(pc){pc.ontrack=null;pc.onconnectionstatechange=null;pc.onicecandidate=null;pc.close();pc=null;}
  if(processor){processor.onaudioprocess=null;try{processor.disconnect();}catch{}processor=null;}
  if(bus){try{bus.disconnect();}catch{}bus=null;}if(mute){try{mute.disconnect();}catch{}mute=null;}
  played.forEach(n=>{try{n.stop();}catch{}});played=[];playAt=0;lastSeq=0;
  if(ctx){ctx.close().catch(()=>{});ctx=null;}if(sinkContext){sinkContext.close().catch(()=>{});sinkContext=null;}
  $("remoteAudio").pause();$("remoteAudio").srcObject=null;$("localSdp").value="";if(statsTimer){clearInterval(statsTimer);statsTimer=null;}
  paint();if(announce)report("Đã dừng.");
}
function change(){stopAll(false);paint();report("Đã chọn "+mode()+" / "+role()+".");}
$("mode").onchange=change;$("role").onchange=change;$("stop").onclick=()=>stopAll();
function context(){return new (window.AudioContext||window.webkitAudioContext)({sampleRate:48000});}
async function ensureSender(){if(!ctx){ctx=context();bus=ctx.createGain();bus.gain.value=1;}await ctx.resume();}
async function ensureSink(){if(!sinkContext)sinkContext=context();await sinkContext.resume();}
function useInput(node,cleanup){stopSource();input=node;sourceStop=cleanup||null;node.connect(bus);}
function guard(){if(!connected||role()!=="sender"||!ctx||!bus)throw Error("Kết nối máy gửi trước.");}
async function playFile(){guard();const f=$("file").files[0];if(!f)throw Error("Chọn file nhạc trước.");const g=gen,c=ctx;const data=await f.arrayBuffer();const audio=await c.decodeAudioData(data);if(g!==gen)throw Error("Đã hủy nguồn.");guard();const n=ctx.createBufferSource();n.buffer=audio;useInput(n,()=>{try{n.stop();}catch{}});n.start();report("Đang gửi file: "+f.name);}
async function tone(){guard();await ctx.resume();const o=ctx.createOscillator(),g=ctx.createGain();o.frequency.value=440;g.gain.value=0.035;o.connect(g);useInput(g,()=>{try{o.stop();}catch{}});o.start();o.stop(ctx.currentTime+3);report("Gửi âm thử 440 Hz, 3 giây.");}
async function share(){guard();if(!navigator.mediaDevices?.getDisplayMedia)throw Error("Trình duyệt không hỗ trợ chia sẻ âm thanh ở địa chỉ này.");const g=gen;const stream=await navigator.mediaDevices.getDisplayMedia({video:true,audio:true});const tracks=stream.getAudioTracks();if(!tracks.length){stream.getTracks().forEach(t=>t.stop());throw Error("Nguồn chia sẻ không có audio. Chọn tab và bật chia sẻ âm thanh.");}try{if(g!==gen)throw Error("Đã hủy nguồn.");guard();}catch(e){stream.getTracks().forEach(t=>t.stop());throw e;}const n=ctx.createMediaStreamSource(new MediaStream(tracks));useInput(n,()=>stream.getTracks().forEach(t=>t.stop()));tracks[0].onended=()=>{if(input===n){stopSource();report("Nguồn chia sẻ đã kết thúc.");}};report("Đang gửi âm thanh được cấp quyền.");}
function run(fn){return async()=>{try{await fn();}catch(e){report(e?.message||String(e));}};}
$("playFile").onclick=run(playFile);$("testTone").onclick=run(tone);$("shareAudio").onclick=run(share);
$("resumeAudio").onclick=run(async()=>{if(mode()==="lan"){await ensureSink();report("Đã mở khóa âm thanh LAN.");}else{await $("remoteAudio").play();report("Đã mở trình phát WebRTC.");}});
async function copyText(text){if(navigator.clipboard?.writeText){try{await navigator.clipboard.writeText(text);return;}catch{}}const t=document.createElement("textarea");t.value=text;document.body.append(t);t.select();const ok=document.execCommand("copy");t.remove();if(!ok){window.prompt("Sao chép thủ công:",text);}}
$("copyLog").onclick=run(async()=>{await copyText(log.join("\n"));report("Đã chuẩn bị log để sao chép.");});
$("copySdp").onclick=run(async()=>{if(!$("localSdp").value)throw Error("Chưa có SDP.");await navigator.clipboard.writeText($("localSdp").value);report("Đã sao chép SDP.");});
function localAddress(value){
  const v=value.trim();const u=new URL(v.includes("://")?v:"http://"+v);
  if(u.protocol!=="http:"||u.username||u.password||u.search||u.hash||u.pathname!=="/")throw Error("Nhập IP nội bộ của Mac và cổng, không nhập đường dẫn.");
  const h=u.hostname.split(".").map(Number),valid=h.length===4&&h.every(x=>Number.isInteger(x)&&x>=0&&x<=255);
  if(!(u.hostname==="localhost"||u.hostname==="127.0.0.1"||valid&&(h[0]===10||h[0]===192&&h[1]===168||h[0]===172&&h[1]>=16&&h[1]<=31)))throw Error("Chỉ dùng IPv4 riêng trong LAN hoặc localhost.");
  return u.origin;
}
$("openLan").onclick=run(async()=>{let addr=$("lanAddress").value|| (role()==="sender"?"localhost:8767":"");if(!addr)throw Error("Nhập IP Mac.");location.href=localAddress(addr)+"/cast.html?mode=lan&role="+role();});
function iceConfig(){
  const iceServers=[{urls:"stun:stun.l.google.com:19302"}],url=$("turnUrl").value.trim();
  if(url){if(!/^turns?:/i.test(url))throw Error("TURN URL phải bắt đầu turn: hoặc turns:");iceServers.push({urls:url,username:$("turnUser").value,credential:$("turnPass").value});}
  if($("relayOnly").checked&&!url)throw Error("Nhập TURN trước khi bật relay-only.");
  return {iceServers,iceTransportPolicy:$("relayOnly").checked?"relay":"all"};
}
function updateSdp(p){if(pc===p&&p.localDescription)$("localSdp").value=JSON.stringify(p.localDescription);}
async function makePeer(){
  stopAll(false);
  const p=new RTCPeerConnection(iceConfig());pc=p;
  p.onicecandidate=()=>updateSdp(p);
  p.onicegatheringstatechange=()=>{if(pc===p){updateSdp(p);report("ICE gathering: "+p.iceGatheringState);}};
  p.onconnectionstatechange=()=>{if(pc!==p)return;connected=p.connectionState==="connected";paint();report("WebRTC: "+p.connectionState);};
  p.oniceconnectionstatechange=()=>{if(pc===p)report("ICE: "+p.iceConnectionState);};
  p.ontrack=e=>{if(pc!==p)return;$("remoteAudio").srcObject=e.streams[0]||new MediaStream([e.track]);$("remoteAudio").play().catch(()=>report("Nhấn Phát / mở khóa âm thanh."));};
  if(role()==="sender"){
    await ensureSender();if(pc!==p)throw Error("Đã hủy kết nối.");
    const d=ctx.createMediaStreamDestination();bus.connect(d);d.stream.getAudioTracks().forEach(t=>p.addTrack(t,d.stream));
  }
  statsTimer=setInterval(async()=>{if(pc!==p||p.connectionState!=="connected")return;try{
    let pair="",rtt="",loss="",jitter="",bytes="";
    const all=await p.getStats();all.forEach(s=>{if(s.type==="transport"&&s.selectedCandidatePairId){const c=all.get(s.selectedCandidatePairId);pair=(all.get(c?.localCandidateId)?.candidateType||"?")+" → "+(all.get(c?.remoteCandidateId)?.candidateType||"?");rtt=Math.round((c?.currentRoundTripTime||0)*1000)+"ms";}if(s.type==="inbound-rtp"&&s.kind==="audio"){loss=s.packetsLost;jitter=Math.round((s.jitter||0)*1000)+"ms";bytes=s.bytesReceived;}});
    report("RTC "+pair+" RTT="+rtt+" loss="+loss+" jitter="+jitter+" bytes="+bytes);
  }catch{}},4000);
  return p;
}
function parseSdp(expected){const v=$("remoteSdp").value;if(v.length>120000)throw Error("SDP quá dài.");const j=JSON.parse(v);if(j.type!==expected||typeof j.sdp!=="string"||!j.sdp.startsWith("v=0"))throw Error("Cần SDP "+expected+" hợp lệ.");return {type:j.type,sdp:j.sdp};}
async function gathered(p){if(p.iceGatheringState!=="complete")await new Promise(resolve=>{let timer;const done=()=>{clearTimeout(timer);p.removeEventListener("icegatheringstatechange",change);resolve();};const change=()=>{if(p.iceGatheringState==="complete")done();};p.addEventListener("icegatheringstatechange",change);timer=setTimeout(done,15000);});if(pc!==p)return;updateSdp(p);report(p.iceGatheringState==="complete"?"SDP đã sẵn sàng. Sao chép sang máy kia.":"ICE chưa hoàn tất; chờ thêm trước khi sao chép.");}
$("makeOffer").onclick=run(async()=>{const p=await makePeer();await p.setLocalDescription(await p.createOffer());await gathered(p);});
$("makeAnswer").onclick=run(async()=>{const offer=parseSdp("offer"),p=await makePeer();await p.setRemoteDescription(offer);await p.setLocalDescription(await p.createAnswer());await gathered(p);});
$("applyAnswer").onclick=run(async()=>{if(!pc||pc.signalingState!=="have-local-offer")throw Error("Tạo offer trước.");await pc.setRemoteDescription(parseSdp("answer"));report("Đã áp dụng answer, đang kiểm tra đường truyền.");});
function wait(ms){return new Promise(r=>setTimeout(r,ms));}
async function lanFetch(path,opts={},token=lanToken){
  const headers={...(opts.headers||{}),...(token?{Authorization:"Bearer "+token}:{})};
  const response=await fetch("/lan/"+path,{...opts,headers,cache:"no-store",signal:AbortSignal.timeout(4500)});
  if(!response.ok){const e=Error("LAN HTTP "+response.status);e.status=response.status;throw e;}return response.json();
}
function key(r){return "ue.cast.lan."+r;}
function pcm(e){const b=e.inputBuffer,a=b.getChannelData(0),r=b.numberOfChannels>1?b.getChannelData(1):a,out=new ArrayBuffer(a.length*4),v=new DataView(out);for(let i=0;i<a.length;i++){const l=Math.max(-1,Math.min(1,a[i])),rr=Math.max(-1,Math.min(1,r[i]));v.setInt16(i*4,Math.round(l*32767),true);v.setInt16(i*4+2,Math.round(rr*32767),true);}return out;}
async function pumpPush(g){if(pushing)return;pushing=true;try{while(g===gen&&lanRun&&pushQueue.length){const b=pushQueue.shift();try{await lanFetch("push",{method:"POST",headers:{"Content-Type":"application/octet-stream","X-Rate":String(ctx.sampleRate)},body:b});if(g!==gen)return;lanStats.sent++;}catch(e){if(g===gen){lanStats.dropped++;report("LAN gửi lỗi: "+e.message);if(e.status===401){stopAll(false);break;}}}}}finally{if(g===gen)pushing=false;}}
function senderLan(g){processor=ctx.createScriptProcessor(4096,2,2);mute=ctx.createGain();mute.gain.value=0;bus.connect(processor);processor.connect(mute);mute.connect(ctx.destination);processor.onaudioprocess=e=>{if(!lanRun||g!==gen)return;if(pushQueue.length>=4){pushQueue.shift();lanStats.dropped++;}pushQueue.push(pcm(e));pumpPush(g);};}
function playPacket(frame){
  const raw=atob(frame.pcm),n=raw.length/4;if(!Number.isInteger(n)||!n||n>8192||!Number.isInteger(frame.rate)||frame.rate<8000||frame.rate>96000)return;
  const buf=sinkContext.createBuffer(2,n,frame.rate),a=buf.getChannelData(0),b=buf.getChannelData(1);
  for(let i=0;i<n;i++){const j=i*4;let l=raw.charCodeAt(j)|(raw.charCodeAt(j+1)<<8),r=raw.charCodeAt(j+2)|(raw.charCodeAt(j+3)<<8);a[i]=(l>=32768?l-65536:l)/32768;b[i]=(r>=32768?r-65536:r)/32768;}
  const now=sinkContext.currentTime;
  if(playAt<now){lanStats.underrun++;playAt=now+0.14;}
  if(playAt>now+0.8){lanStats.dropped++;return;}
  const node=sinkContext.createBufferSource();node.buffer=buf;node.connect(sinkContext.destination);played.push(node);node.onended=()=>{played=played.filter(x=>x!==node);};node.start(playAt);playAt+=buf.duration;lanStats.received++;
}
async function receiverLan(g){while(lanRun&&gen===g){try{
  const j=await lanFetch("pull?after="+lastSeq);if(g!==gen)return;
  if(j.gap)lanStats.dropped+=j.gap;
  for(const f of j.frames){lastSeq=f.seq;if(sinkContext.state==="running")playPacket(f);}
  if(!j.frames.length)await wait(100);else await wait(30);
}catch(e){if(g!==gen)return;report("LAN nhận lỗi: "+e.message);if(e.status===401){stopAll(false);return;}await wait(500);}}}
$("lanStart").onclick=run(async()=>{
  if(!isLanHost)throw Error("Mở phiên LAN từ máy Mac trước.");
  stopAll(false);const r=role(),g=gen;lanRole=r;
  if(r==="sender")await ensureSender();else await ensureSink();if(gen!==g)return;
  let token="";try{token=localStorage.getItem(key(r))||"";}catch{}
  if(token){try{await lanFetch("status",{},token);}catch{token="";}}
  if(!token){const code=$("lanCode").value.trim();if(!/^\d{6}$/.test(code))throw Error("Nhập mã 6 số từ Mac.");const j=await lanFetch("pair",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({code,role:r})},"");token=j.token;try{localStorage.setItem(key(r),token);}catch{}}
  if(gen!==g)return;lanToken=token;$("lanCode").value="";
  if(r==="sender"){lanRun=true;senderLan(g);}else{lanRun=true;receiverLan(g);}
  lanStats={sent:0,received:0,dropped:0,underrun:0};connected=true;paint();report("LAN đã ghép đôi · "+r);
  statsTimer=setInterval(async()=>{if(gen!==g)return;try{const s=await lanFetch("status");if(gen===g)report("LAN sender="+s.sender+" receiver="+s.receiver+" sent="+lanStats.sent+" received="+lanStats.received+" dropped="+lanStats.dropped+" underrun="+lanStats.underrun);}catch(e){if(gen===g)report("LAN trạng thái: "+e.message);}},4000);
});
window.addEventListener("pagehide",()=>stopAll(false));
paint();report("Sẵn sàng chọn chế độ.");
