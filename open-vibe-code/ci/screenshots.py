import os, json, pathlib, copy
from playwright.sync_api import sync_playwright
root=pathlib.Path(__file__).resolve().parent.parent
out=pathlib.Path(os.environ.get('OVC_SCREENSHOTS',str(root/'screenshots')));out.mkdir(parents=True,exist_ok=True)
html=(root/'index.html').read_text(encoding='utf-8')
base={'version':'0.28.0','theme':'light','ready':True,'running':False,'setup':'Sẵn sàng','selected':'1','chats':[{'id':'1','title':'Tối ưu Open Media Player','project':'~/Developer/open-media-player','model':'opencode/deepseek-v4.1-flash-free','messages':[]},{'id':'2','title':'Sửa giao diện Clipboard','project':'','model':'opencode/deepseek-v4.1-flash-free','messages':[]},{'id':'3','title':'Kiểm thử ứng dụng IPTV','project':'','model':'opencode/deepseek-v4.1-flash-free','messages':[]}]}
messages=[{'role':'user','text':'Kiểm tra lỗi video bị giật khi chuyển sang PiP. Tìm nguyên nhân, sửa và chạy kiểm thử nhé.'},{'role':'assistant','status':'done','text':'### Kết quả kiểm thử minh họa\nMình đã rà soát luồng chuyển video sang PiP.\n\n**Thay đổi đề xuất**\n• Đồng bộ kích thước cửa sổ với khung video.\n• Hạn chế cập nhật giao diện không cần thiết.\n• Kiểm tra lại trạng thái phát khi chuyển cửa sổ.\n\n**Trạng thái:** Đây là dữ liệu giả lập để kiểm tra giao diện, không phải kết quả sửa repo thật.','tools':['[Đọc mã nguồn] PlayerView.swift (giả lập)','[Kiểm thử] swift test (giả lập)','[Git] git diff --stat (giả lập)']}]
with sync_playwright() as p:
 browser=p.chromium.launch(headless=True,args=['--no-sandbox'],executable_path=os.environ.get('OVC_CHROMIUM') or None)
 for name,theme,chat,dialog,size in [('01-welcome-light','light',False,None,(1440,900)),('02-welcome-dark','dark',False,None,(1440,900)),('03-chat-light','light',True,None,(1440,900)),('04-chat-dark','dark',True,None,(1440,900)),('05-project','light',False,'project',(1440,900)),('06-models','dark',False,'settings',(1440,900)),('07-compact','light',True,None,(900,700)),('08-mobile','dark',False,None,(430,932))]:
  st=copy.deepcopy(base);st['theme']=theme
  if chat:st['chats'][0]['messages']=messages
  page=browser.new_page(viewport={'width':size[0],'height':size[1]},device_scale_factor=1)
  fixture='window.fetch=async function(url){const path=url.split("/").pop();return {ok:true,json:async()=>path==="state"?'+json.dumps(st,ensure_ascii=False)+':path==="models"?["opencode/deepseek-v4.1-flash-free","ollama/qwen3.5:9b","lmstudio/local-model"]:true}};'
  page.set_content(html.replace('<script>','<script>'+fixture,1));page.wait_for_selector('.welcome' if not chat else '.msg.assistant')
  if dialog:page.locator('#'+dialog).click();page.wait_for_selector('dialog[open]')
  if chat:assert not page.locator('.tools').is_visible()
  assert page.locator('#autoCheck').is_checked()
  for selector in ['#send','#attach','#settings','#new','#telegramBtn','#theme','#buildBtn']:
   assert page.locator(selector+' svg.ui-svg').count()>=1, selector
  assert page.locator('.logo svg.ui-svg').count()>=2
  assert page.locator('.ui-svg[shape-rendering="geometricPrecision"]').count()==page.locator('.ui-svg').count()
  if chat:assert page.locator('.chat svg[data-icon="chat"]').count()==3
  else:assert page.locator('.suggestion .ui-svg').count()==4
  page.screenshot(path=str(out/(name+'.png')),animations='disabled');page.close()
 for name,theme,status,percent,stage,message in [('09-build-running','light','running',48,'Đang tạo bản chạy thử','Ứng dụng đang tự làm việc.'),('10-build-error','dark','error',48,'Chạy thử chưa thành công','Bấm nút bên dưới để trợ lý kiểm tra, sửa và thử lại.'),('11-build-success','light','done',100,'Chạy thử thành công','Đã tạo bản chạy và các bài kiểm tra đã thành công.')]:
  st=copy.deepcopy(base);st['theme']=theme;st['running']=status=='running';st['build']={'status':status,'percent':percent,'stage':stage,'message':message,'canRepair':status=='error'}
  page=browser.new_page(viewport={'width':1440,'height':900},device_scale_factor=1)
  fixture='window.fetch=async function(url){const path=url.split("/").pop();return {ok:true,json:async()=>path==="state"?'+json.dumps(st,ensure_ascii=False)+':path==="models"?["opencode/deepseek-v4.1-flash-free"]:true}};'
  page.set_content(html.replace('<script>','<script>'+fixture,1));page.wait_for_selector('.welcome')
  if status=='done':page.evaluate("document.getElementById('buildDialog').showModal()")
  page.wait_for_selector('#buildDialog[open]')
  assert page.locator('#buildPercent').inner_text()==str(percent)+'%'
  assert page.locator('#buildSymbol svg').get_attribute('data-icon')=={'running':'clock','error':'alert','done':'check'}[status]
  assert page.locator('#buildRepair').is_visible()==(status=='error')
  page.screenshot(path=str(out/(name+'.png')),animations='disabled');page.close()
 for name,button in [('12-library','library'),('13-new-app','newApp'),('14-versions','versions'),('15-queue','queueBtn'),('16-compare','picturesBtn'),('17-tools','moreTools'),('18-remote','remoteBtn'),('19-telegram','telegramBtn')]:
  st=copy.deepcopy(base);st['projects']=[st['chats'][0]['project']];st['snapshots']=[{'id':'demo','project':st['chats'][0]['project'],'when':'12/12/2026 04:30:00'}];st['queue']=[{'text':'Thêm chế độ tối cho ứng dụng'}]
  page=browser.new_page(viewport={'width':1440,'height':900},device_scale_factor=1)
  fixture='window.fetch=async function(url){const path=url.split("/").pop();return {ok:true,json:async()=>path==="state"?'+json.dumps(st,ensure_ascii=False)+':path==="models"?["opencode/deepseek-v4.1-flash-free"]:true}};'
  page.set_content(html.replace('<script>','<script>'+fixture,1));page.wait_for_selector('.welcome')
  if button=='picturesBtn':page.locator('#moreTools').click()
  page.locator('#'+button).click();page.wait_for_selector('dialog[open]')
  page.screenshot(path=str(out/(name+'.png')),animations='disabled');page.close()
 page=browser.new_page(viewport={'width':1440,'height':900},device_scale_factor=2)
 st=copy.deepcopy(base);st['chats'][0]['messages']=messages
 fixture='window.fetch=async function(url){const path=url.split("/").pop();return {ok:true,json:async()=>path==="state"?'+json.dumps(st,ensure_ascii=False)+':path==="models"?["opencode/deepseek-v4.1-flash-free"]:true}};'
 page.set_content(html.replace('<script>','<script>'+fixture,1));page.wait_for_selector('.msg.assistant');page.screenshot(path=str(out/'20-svg-hidpi.png'),animations='disabled');page.close()
 page=browser.new_page(viewport={'width':1440,'height':900},device_scale_factor=2)
 st=copy.deepcopy(base);st['modelStats']={'opencode/deepseek-v4.1-flash-free':{'status':'limited','attempts':3,'limited':1,'input':1200,'output':300,'reportedSteps':2,'at':'2026-12-13T12:00:00Z'}}
 fixture='window.fetch=async function(url){const path=url.split("/").pop();return {ok:true,json:async()=>path==="state"?'+json.dumps(st,ensure_ascii=False)+':path==="models"?["opencode/deepseek-v4.1-flash-free","opencode/mimo-v2.6-flash-free"]:true}};'
 page.set_content(html.replace('<script>','<script>'+fixture,1));page.wait_for_selector('.welcome');page.locator('#chooseAI').click();page.wait_for_selector('#modelPicker[open]');assert page.locator('#modelRows').get_by_text('Đã gặp giới hạn',exact=True).count()==1;assert page.locator('#modelRows').get_by_text('Còn lại: chưa có dữ liệu',exact=False).count()>=1;page.screenshot(path=str(out/'21-model-picker.png'),animations='disabled');page.close()
 page=browser.new_page(viewport={'width':1440,'height':900},device_scale_factor=2)
 st=copy.deepcopy(base);st['autoUpdate']=True;st['update']={'version':'0.29.0','status':'staged','percent':100,'message':'Da tai va xac minh.'}
 fixture='window.fetch=async function(url){const path=url.split("/").pop();return {ok:true,json:async()=>path==="state"?'+json.dumps(st,ensure_ascii=False)+':path==="models"?["opencode/deepseek-v4.1-flash-free"]:true}};'
 page.set_content(html.replace('<script>','<script>'+fixture,1));page.wait_for_selector('.welcome');page.locator('#updateSide').click();page.wait_for_selector('#updateDialog[open]');assert page.locator('#autoUpdate').is_checked();assert page.locator('#updateProgress').get_attribute('value')=='100';assert page.locator('#installUpdate').is_enabled();page.screenshot(path=str(out/'22-auto-update.png'),animations='disabled');page.close()
 browser.close()
print('Captured 22 UI fixture screenshots:',out)
