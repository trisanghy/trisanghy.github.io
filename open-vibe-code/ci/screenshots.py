import os, json, pathlib, copy
from playwright.sync_api import sync_playwright
root=pathlib.Path(__file__).resolve().parent.parent
out=pathlib.Path(os.environ.get('OVC_SCREENSHOTS',str(root/'screenshots')));out.mkdir(parents=True,exist_ok=True)
html=(root/'index.html').read_text()
base={'version':'0.2.0','theme':'light','ready':True,'running':False,'setup':'Sẵn sàng','selected':'1','chats':[{'id':'1','title':'Tối ưu Open Media Player','project':'~/Developer/open-media-player','model':'opencode/deepseek-v4.1-flash-free','messages':[]},{'id':'2','title':'Sửa giao diện Clipboard','project':'','model':'opencode/deepseek-v4.1-flash-free','messages':[]},{'id':'3','title':'Kiểm thử ứng dụng IPTV','project':'','model':'opencode/deepseek-v4.1-flash-free','messages':[]}]}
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
  if chat:page.locator('.tools summary').click()
  page.screenshot(path=str(out/(name+'.png')),animations='disabled');page.close()
 browser.close()
print('Captured 8 UI fixture screenshots:',out)
