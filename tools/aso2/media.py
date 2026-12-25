"""Owner-authorized screen capture and timed photo live, adapted from ASO 1.0.36.
No capture without the local ASO2 screen-sharing opt-in and macOS permission.
"""
import contextlib, hashlib, json, os, pathlib, platform, re, shutil, ssl, subprocess, tempfile, threading, time, urllib.request, uuid, zipfile

MEDIA_COMMANDS = frozenset(['s','r5','r15','r30','r60','live','liveoff','livestatus','livei1','livei2','livei5','livep480','livep720','livep1080','liveq45','liveq65','liveq85','liveinfo'])
_FFMPEG_RECOVERY_LOCK = threading.Lock()

def live_minutes(action):
    if action=='live':return 0
    m=re.fullmatch(r'live(?:m|\s*)([0-9]{1,9})',action)
    if not m:return None
    n=int(m[1]);return n if 1<=n<=1440 else -1

def live_keyboard(interval,height,quality,details,minutes):
    def btn(label,action,selected=False):
        return {'text':('✓ ' if selected else '')+label,'callback_data':'a2:photo:'+action}
    return {'inline_keyboard':[
        [btn('1s','livei1',interval==1),btn('2s','livei2',interval==2),btn('5s','livei5',interval==5)],
        [btn(str(n)+'p','livep'+str(n),height==n) for n in (480,720,1080)],
        [btn('JPEG '+str(n)+'%','liveq'+str(n),quality==n) for n in (45,65,85)],
        [btn(str(n)+' phút','livem'+str(n),minutes==n) for n in (5,10,30)],
        [btn('Không giới hạn','live',minutes==0),btn('Info','liveinfo',details)],
        [btn('Dừng Live','liveoff')]
    ]}

def near_black_sample(rgb):
    # A 32x32 RGB sample: reject only uniformly very dark frames, not dark UI generally.
    if len(rgb)!=32*32*3:raise RuntimeError('Không kiểm tra được nội dung ảnh màn hình.')
    return max(rgb)<=8

def _runtime_dir():
    configured=os.environ.get('ASO2_RUNTIME_DIR','').strip()
    if configured:return pathlib.Path(configured)
    return pathlib.Path.home()/'Library'/'Application Support'/'ASO2'/'runtime'

def _probe_ffmpeg(candidate):
    try:
        resolved=pathlib.Path(candidate).resolve(strict=True)
        if not resolved.is_file() or not os.access(resolved,os.X_OK):return None
        probe=subprocess.run([str(resolved),'-hide_banner','-version'],stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=8,check=False)
        if probe.returncode==0 and b'ffmpeg version' in probe.stdout.lower():return str(resolved)
    except (OSError,RuntimeError,subprocess.SubprocessError):
        return None
    return None

def _ssl_context():
    try:
        import certifi
        return ssl.create_default_context(cafile=certifi.where())
    except Exception:
        return ssl.create_default_context()

def _download_ffmpeg_from_pypi(target_path):
    arch=platform.machine().lower()
    want_tokens=('arm64','aarch64') if arch in ('arm64','aarch64') else ('x86_64','intel')
    ctx=_ssl_context()
    req=urllib.request.Request('https://pypi.org/pypi/imageio-ffmpeg/json',headers={'User-Agent':'ASO2-AutoRecovery/1.0'})
    with urllib.request.urlopen(req,timeout=20,context=ctx) as resp:
        meta=json.loads(resp.read().decode('utf-8','replace'))
    wheel_url=None
    for item in meta.get('urls',[]):
        fn=item.get('filename','')
        if fn.endswith('.whl') and 'macosx' in fn and any(t in fn for t in want_tokens):
            wheel_url=item.get('url')
            break
    if not wheel_url:return None
    target_path.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=target_path.parent,prefix='.aso2-ff-',suffix='.whl',delete=False) as tf:
        whl_tmp=pathlib.Path(tf.name)
    bin_tmp=target_path.parent/('.aso2-ff-bin-'+uuid.uuid4().hex)
    try:
        wreq=urllib.request.Request(wheel_url,headers={'User-Agent':'ASO2-AutoRecovery/1.0'})
        with urllib.request.urlopen(wreq,timeout=60,context=ctx) as resp, open(whl_tmp,'wb') as out:
            shutil.copyfileobj(resp,out)
        with zipfile.ZipFile(whl_tmp,'r') as zf:
            member=next((n for n in zf.namelist() if n.startswith('imageio_ffmpeg/binaries/ffmpeg-')),None)
            if not member:return None
            with zf.open(member,'r') as src, open(bin_tmp,'wb') as dst:
                shutil.copyfileobj(src,dst)
        os.chmod(bin_tmp,0o755)
        os.replace(bin_tmp,target_path)
        return _probe_ffmpeg(target_path)
    finally:
        with contextlib.suppress(OSError):whl_tmp.unlink()
        with contextlib.suppress(OSError):bin_tmp.unlink()

def _install_ffmpeg_via_brew():
    brew=next((p for p in ('/opt/homebrew/bin/brew','/usr/local/bin/brew',shutil.which('brew') or '') if p and os.access(p,os.X_OK)),None)
    if not brew:return None
    env=os.environ.copy()
    env['HOMEBREW_NO_AUTO_UPDATE']='1'
    env['NONINTERACTIVE']='1'
    try:
        subprocess.run([brew,'install','ffmpeg'],stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,env=env,timeout=300,check=False)
    except (OSError,subprocess.SubprocessError):
        return None
    for p in ('/opt/homebrew/bin/ffmpeg','/usr/local/bin/ffmpeg',shutil.which('ffmpeg') or ''):
        if p:
            ok=_probe_ffmpeg(p)
            if ok:return ok
    return None

def _auto_recover_ffmpeg():
    with _FFMPEG_RECOVERY_LOCK:
        target=_runtime_dir()/'ffmpeg'
        existing=_probe_ffmpeg(target)
        if existing:return existing
        recovered=None
        try:
            recovered=_download_ffmpeg_from_pypi(target)
        except Exception:
            recovered=None
        if not recovered:
            recovered=_install_ffmpeg_via_brew()
        return recovered

def resolve_ffmpeg(auto_install=True):
    # Telegram runs in a separate process and does not inherit the RTMP
    # override configured by the desktop Live-stream launcher.
    candidates=[]
    configured=os.environ.get('RTMP_FFMPEG','').strip()
    if configured:candidates.append(pathlib.Path(configured))
    candidates.append(_runtime_dir()/'ffmpeg')
    try:
        import imageio_ffmpeg
        candidates.append(pathlib.Path(imageio_ffmpeg.get_ffmpeg_exe()))
    except Exception:
        pass
    for p in ('/opt/homebrew/bin/ffmpeg','/usr/local/bin/ffmpeg'):
        candidates.append(pathlib.Path(p))
    discovered=shutil.which('ffmpeg')
    if discovered:candidates.append(pathlib.Path(discovered))
    seen=set()
    for candidate in candidates:
        key=str(candidate)
        if key in seen:continue
        seen.add(key)
        ok=_probe_ffmpeg(candidate)
        if ok:
            os.environ['RTMP_FFMPEG']=ok
            return ok
    if auto_install:
        recovered=_auto_recover_ffmpeg()
        if recovered:
            os.environ['RTMP_FFMPEG']=recovered
            return recovered
    raise RuntimeError('Không tìm thấy FFmpeg hoạt động và không thể tự tải lại. Kiểm tra kết nối mạng rồi thử lại.')

def check_screen_frame(path):
    ffmpeg=resolve_ffmpeg()
    for attempt in range(2):
        try:
            result=subprocess.run([ffmpeg,'-nostdin','-v','error','-i',str(path),'-vf','scale=32:32:flags=area','-frames:v','1','-f','rawvideo','-pix_fmt','rgb24','pipe:1'],stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=5,check=True)
            break
        except (OSError,subprocess.SubprocessError):
            if attempt==0:
                os.environ.pop('RTMP_FFMPEG',None)
                ffmpeg=resolve_ffmpeg(auto_install=True)
                continue
            raise RuntimeError('Không kiểm tra được nội dung ảnh màn hình.') from None
    if near_black_sample(result.stdout):
        raise RuntimeError('Ảnh màn hình gần như đen hoàn toàn. Có thể màn hình đang ngủ/khóa hoặc capture không có hình. Thử /awake30, mở khóa Mac nếu cần, rồi /s.')

class Media:
    def __init__(self,root,folder,token,api,opener,read,write,alive):
        self.root=root;self.folder=folder;self.token=token;self.api=api;self.opener=opener;self.read=read;self.write=write;self.alive=alive
        self.cancel=threading.Event();self.thread=None;self.mode='';self.interval=5;self.height=720;self.quality=65;self.details=False;self.minutes=0;self.deadline=float('inf');self.lock=threading.Lock();self.auto_request=None
    def authorized(self,uid):
        d=self.read(self.root/'settings.json')
        if self.auto_request is not None and not self.auto_valid(uid,self.auto_request):return False
        return self.alive() and not (self.folder/'stop-media').exists() and not (self.folder/'update-pending').exists() and d.get('remote') is True and d.get('owner')==uid and d.get('token')==self.token and self.read(self.root/'media-consent.json').get('enabled') is True
    def auto_valid(self,uid,request):
        cfg=self.read(self.root/'auto-capture.json');ready=self.read(self.folder/'auto-ready.json')
        now=time.time()
        return (type(uid) is int and request.get('owner')==uid and cfg.get('owner')==uid and
                cfg.get('enabled') is True and cfg.get('binding')==hashlib.sha256(self.token.encode()).hexdigest() and
                isinstance(cfg.get('id'),str) and request.get('id')==cfg.get('id')==ready.get('id') and
                request.get('kind') in ('launch','wake') and type(request.get('expires')) in (int,float) and now<request['expires']<=now+20 and
                type(ready.get('time')) in (int,float) and 0<=now-ready['time']<3)
    def automatic(self,request):
        uid=request.get('owner')
        if self.running() or not self.authorized(uid) or not self.auto_valid(uid,request):return False
        self.auto_request=request;self.cancel=threading.Event();self.mode='tự chụp màn hình'
        self.state('Đang tự chụp màn hình sau khởi động/thức dậy.',True)
        self.reply(uid,'ASO2: gửi một ảnh màn hình tự động theo cài đặt trên Mac.')
        self.thread=threading.Thread(target=self.work,args=(uid,False,0),daemon=True);self.thread.start()
        return True
    def state(self,message,active=False):
        with contextlib.suppress(OSError):
            self.write(self.folder/'media-state.json',{'message':message,'active':active})
    def reply(self,uid,text):
        if self.alive() and self.read(self.root/'settings.json').get('owner')==uid:
            with contextlib.suppress(Exception):self.api('sendMessage',{'chat_id':uid,'text':text})
    def running(self):return self.thread is not None and self.thread.is_alive()
    def stop(self):self.cancel.set()
    def capture(self,uid,args,path,timeout):
        if not self.authorized(uid) or self.cancel.is_set():raise RuntimeError('Đã dừng chia sẻ màn hình.')
        p=subprocess.Popen(args,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        try:
            end=time.monotonic()+timeout
            while p.poll() is None:
                if self.cancel.wait(.15) or not self.authorized(uid) or time.monotonic()>end:
                    raise RuntimeError('Đã dừng hoặc quá thời gian chụp/quay.')
            if p.returncode or not path.is_file():raise RuntimeError('Không ghi được màn hình; kiểm tra quyền Screen Recording trên Mac.')
        finally:
            if p.poll() is None:
                p.terminate()
                try:p.wait(timeout=2)
                except subprocess.TimeoutExpired:p.kill();p.wait()
    def check_frame(self,path):
        check_screen_frame(path)
    def upload(self,uid,path,seconds=0,mid=None,caption=''):
        if not self.authorized(uid) or self.cancel.is_set():raise RuntimeError('Đã dừng chia sẻ màn hình.')
        size=path.stat().st_size
        if not 0<size<=45*1024*1024:raise RuntimeError('Tệp màn hình trống hoặc vượt 45 MB.')
        fields={'chat_id':str(uid)}
        if mid is not None:
            method,field,mime='editMessageMedia','frame','image/jpeg'
            fields.update(message_id=str(mid),media=json.dumps({'type':'photo','media':'attach://frame','caption':caption},ensure_ascii=False))
        elif seconds:method,field,mime='sendVideo','video','video/quicktime'
        elif size<9*1024*1024:
            method,field,mime='sendPhoto','photo','image/jpeg' if path.suffix=='.jpg' else 'image/png'
            if caption:fields['caption']=caption
        else:method,field,mime='sendDocument','document','image/png'
        if caption and (mid is not None or method=='sendPhoto'):
            fields['reply_markup']=json.dumps(live_keyboard(self.interval,self.height,self.quality,self.details,self.minutes),ensure_ascii=False)
        boundary='aso2-'+uuid.uuid4().hex
        parts=[]
        for key,value in fields.items():parts.append(('--'+boundary+'\r\nContent-Disposition: form-data; name="'+key+'"\r\n\r\n'+value+'\r\n').encode())
        parts.append(('--'+boundary+'\r\nContent-Disposition: form-data; name="'+field+'"; filename="'+path.name+'"\r\nContent-Type: '+mime+'\r\n\r\n').encode()+path.read_bytes()+b'\r\n')
        body=b''.join(parts)+('--'+boundary+'--\r\n').encode()
        req=urllib.request.Request('https://api.telegram.org/bot'+self.token+'/'+method,data=body,headers={'Content-Type':'multipart/form-data; boundary='+boundary},method='POST')
        try:
            with self.opener.open(req,timeout=25 if not seconds else 90) as response:result=json.loads(response.read(1000000))
        except (OSError,ValueError):raise RuntimeError('Không tải được ảnh/video lên Telegram.') from None
        if not result.get('ok'):raise RuntimeError('Telegram từ chối ảnh/video.')
        new_id=result.get('result',{}).get('message_id')
        if type(new_id) is not int or (mid is not None and new_id!=mid):raise RuntimeError('Telegram chưa xác nhận đúng tin nhắn.')
        return new_id
    def command(self,uid,action):
        minutes=live_minutes(action)
        if action not in MEDIA_COMMANDS and minutes is None:return False
        if minutes==-1:
            self.reply(uid,'Thời lượng hợp lệ: 1–1440 phút. /live để chạy không giới hạn.');return True
        if action=='liveoff':
            self.stop();self.reply(uid,'Đã yêu cầu dừng Live ảnh.' if self.running() else 'Live ảnh đã tắt.');return True
        if action=='livestatus':
            self.reply(uid,('Đang '+self.mode if self.running() else 'Live ảnh đã tắt')+' · '+str(self.interval)+'s · '+str(self.height)+'p · JPEG '+str(self.quality)+'% · '+('Không giới hạn' if self.minutes==0 else str(self.minutes)+' phút'));return True
        if not self.authorized(uid):
            self.reply(uid,'Hãy bật quyền Chụp/quay/Live ảnh trong cửa sổ ASO2 trên Mac.');return True
        if action in ('livei1','livei2','livei5'):
            self.interval=int(action[5:]);self.reply(uid,'Live ảnh: mỗi '+str(self.interval)+' giây');return True
        elif action in ('livep480','livep720','livep1080'):
            self.height=int(action[5:]);self.reply(uid,'Live ảnh: '+str(self.height)+'p');return True
        elif action.startswith('liveq'):
            self.quality=int(action[5:]);self.reply(uid,'JPEG '+str(self.quality)+'%');return True
        elif action=='liveinfo':
            self.details=not self.details;self.reply(uid,'Thông tin Live ảnh: '+('bật' if self.details else 'tắt'));return True
        live=minutes is not None
        if self.running():
            if live and self.mode=='Live ảnh' and not self.cancel.is_set():
                with self.lock:
                    self.minutes=minutes;self.deadline=time.monotonic()+60*minutes if minutes else float('inf')
                self.reply(uid,'Đã đặt lại thời lượng phiên Live: '+(str(minutes)+' phút' if minutes else 'không giới hạn')+'.')
            else:self.reply(uid,'Đang có phiên chụp/quay hoặc đang dừng; thử lại khi đã dừng.')
            return True
        if live:
            with self.lock:
                self.minutes=minutes;self.deadline=time.monotonic()+60*minutes if minutes else float('inf')
        self.cancel=threading.Event();self.mode='Live ảnh' if live else ('chụp màn hình' if action=='s' else 'quay màn hình')
        self.state('Đang '+self.mode,True);self.reply(uid,'Đang '+self.mode+' trên Mac.'+(' '+(str(minutes)+' phút.' if minutes else 'Không giới hạn; /liveoff để dừng.') if live else ''))
        self.thread=threading.Thread(target=self.work,args=(uid,live,0 if live or action=='s' else int(action[1:])),daemon=True);self.thread.start()
        return True
    def work(self,uid,live,seconds):
        mid=None;last=None;failures=0
        try:
            with tempfile.TemporaryDirectory(prefix='aso2-media-',dir=self.folder) as td:
                path=pathlib.Path(td)/('screen.jpg' if live else 'screen.mov' if seconds else 'screen.png')
                if not live:
                    args=['/usr/sbin/screencapture','-x']+(['-v','-V',str(seconds)] if seconds else ['-m','-t','png'])+[str(path)]
                    self.capture(uid,args,path,seconds+20)
                    if not seconds:self.check_frame(path)
                    self.upload(uid,path,seconds);return
                while self.authorized(uid) and not self.cancel.is_set() and time.monotonic()<self.deadline:
                    started=time.monotonic()
                    try:
                        path.unlink(missing_ok=True)
                        self.capture(uid,['/usr/sbin/screencapture','-x','-m','-t','jpg',str(path)],path,10)
                        self.check_frame(path)
                        self.capture(uid,['/usr/bin/sips','-Z',str({480:854,720:1280,1080:1920}[self.height]),'-s','formatOptions',str(self.quality),str(path)],path,10)
                        data=path.read_bytes()
                        if not 0<len(data)<9*1024*1024:raise RuntimeError('Ảnh quá lớn hoặc trống.')
                        digest=(hashlib.sha256(data).digest(),self.interval,self.height,self.quality,self.details,self.minutes,self.deadline)
                        if digest!=last and time.monotonic()<self.deadline:
                            caption='ASO2 · Live ảnh · '+time.strftime('%H:%M:%S')+'\n'+('Không giới hạn' if self.minutes==0 else str(self.minutes)+' phút')
                            if self.details:caption+='\n'+str(self.height)+'p · '+str(self.interval)+'s · JPEG '+str(self.quality)+'% · '+str(round(len(data)/1024))+' KB'
                            mid=self.upload(uid,path,mid=mid,caption=caption);last=digest
                        failures=0
                    except (OSError,RuntimeError) as e:
                        if self.cancel.is_set() or not self.authorized(uid):break
                        failures+=1
                        if failures>=3:raise RuntimeError(str(e) if isinstance(e,RuntimeError) else 'Lỗi ghi màn hình.')
                        self.cancel.wait(5)
                    self.cancel.wait(max(.1,min(self.interval-(time.monotonic()-started),self.deadline-time.monotonic())))
        except (OSError,RuntimeError) as e:
            if self.authorized(uid) and not self.cancel.is_set():self.reply(uid,str(e) if isinstance(e,RuntimeError) else 'Không ghi được màn hình.')
        finally:
            self.auto_request=None
            self.state('Chia sẻ ảnh/video đã dừng.')
            if live and self.authorized(uid):
                if mid is not None:
                    with contextlib.suppress(Exception):self.api('editMessageCaption',{'chat_id':uid,'message_id':mid,'caption':'ASO2 · Live ảnh đã kết thúc.','reply_markup':{'inline_keyboard':[]}})
                self.reply(uid,'Live ảnh đã dừng.')
def selftest():
    original=os.environ.get('RTMP_FFMPEG')
    try:
        os.environ['RTMP_FFMPEG']='/__aso2_missing_ffmpeg__'
        resolved=resolve_ffmpeg()
        assert pathlib.Path(resolved).is_file() and os.access(resolved,os.X_OK)
        print('ASO2_MEDIA_FFMPEG_BUNDLED_RECOVERY_PASS '+resolved,flush=True)
    finally:
        if original is None:os.environ.pop('RTMP_FFMPEG',None)
        else:os.environ['RTMP_FFMPEG']=original
    assert {'s','r60','liveoff','liveq85'}<=MEDIA_COMMANDS
    assert 'exec' not in MEDIA_COMMANDS
    assert near_black_sample(bytes(3072))
    assert near_black_sample(bytes([8])*3072)
    assert not near_black_sample(bytes([9])*3072)
    assert not near_black_sample(bytes(3069)+bytes([255,255,255]))
    try:near_black_sample(b'')
    except RuntimeError:pass
    else:raise AssertionError('invalid frame accepted')
    with tempfile.TemporaryDirectory() as td:
        root=pathlib.Path(td)
        d={'settings.json':{'owner':8,'token':'test','remote':True},'media-consent.json':{'enabled':True}}
        m=Media(root,root,'test',lambda *a:None,None,lambda p:d.get(p.name,{}),lambda *a:None,lambda:True)
        assert m.authorized(8) and not m.authorized(9)
        d['media-consent.json']['enabled']=False
        assert not m.authorized(8)
        d['media-consent.json']['enabled']=True
        replies=[]; captures=[]; uploads=[]
        m.api=lambda method,params:replies.append((method,params))
        def fake_capture(uid,args,path,timeout):
            captures.append(args);path.write_bytes(b'synthetic test')
        def fake_upload(uid,path,seconds=0,mid=None,caption=''):
            uploads.append((uid,seconds,mid));return 42
        m.capture=fake_capture;m.upload=fake_upload;m.check_frame=lambda path:None
        def black_frame(path):raise RuntimeError('black frame')
        m.check_frame=black_frame
        assert m.command(8,'s');m.thread.join(3)
        assert not m.running() and not uploads and any(x[1].get('text')=='black frame' for x in replies)
        m.check_frame=lambda path:None
        assert m.command(8,'s');m.thread.join(3);assert not m.running() and uploads[-1]==(8,0,None)
        for seconds in (5,15,30,60):
            assert m.command(8,'r'+str(seconds));m.thread.join(3)
            assert not m.running() and uploads[-1]==(8,seconds,None)
        assert live_minutes('live')==0 and live_minutes('live1')==1 and live_minutes('live 10')==10 and live_minutes('live480')==480
        assert live_minutes('livei1') is None and live_minutes('live1441')==-1
        assert m.command(8,'livei1')
        assert m.command(8,'live') and m.deadline==float('inf')
        deadline=time.monotonic()+3
        while len(uploads)<6 and time.monotonic()<deadline:time.sleep(.01)
        assert len(uploads)>=6
        assert m.command(8,'live5') and m.minutes==5 and 295<m.deadline-time.monotonic()<=300
        assert m.command(8,'liveoff');m.thread.join(3);assert not m.running()
        keys=live_keyboard(1,720,65,False,0)['inline_keyboard']
        assert keys[0][0]['text']=='✓ 1s' and keys[-1][0]['callback_data']=='a2:photo:liveoff'
        assert all(x[0]==8 for x in uploads)
        assert any('-V' in args for args in captures)
        print('ASO2_MEDIA_MOCK_CAPTURE_RECORD_LIVE_STOP_PASS',flush=True)

def auto_capture_selftest():
    with tempfile.TemporaryDirectory() as td:
        root=pathlib.Path(td);now=time.time();id='test-id'
        cfg={'enabled':True,'owner':8,'binding':hashlib.sha256(b'test').hexdigest(),'id':id}
        d={'settings.json':{'owner':8,'token':'test','remote':True},'media-consent.json':{'enabled':True},'auto-capture.json':cfg,'auto-ready.json':{'id':id,'time':now}}
        media=Media(root,root,'test',lambda *a:None,None,lambda p:d.get(p.name,{}),lambda *a:None,lambda:True)
        req={'owner':8,'kind':'wake','id':id,'expires':now+19}
        assert media.auto_valid(8,req) and not media.auto_valid(9,req)
        assert not media.auto_valid(8,dict(req,expires=now-1))
        d['auto-ready.json']['time']=now-4;assert not media.auto_valid(8,req)
        d['auto-ready.json']['time']=time.time();cfg['enabled']=False;assert not media.auto_valid(8,req)
        print('ASO2_AUTO_CAPTURE_SCOPE_PASS',flush=True)
