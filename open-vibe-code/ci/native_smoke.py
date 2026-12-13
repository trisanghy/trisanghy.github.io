"""Run the packaged executable and verify that its real system WebView rendered the live local UI."""
import os, pathlib, platform, subprocess, tempfile, time
root=pathlib.Path(__file__).resolve().parent.parent
exe=root/'dist'/('OpenVibeCode.exe' if platform.system()=='Windows' else 'Open Vibe Code.app/Contents/MacOS/OpenVibeCode')
with tempfile.TemporaryDirectory(prefix='ovc-native-') as folder:
 marker=pathlib.Path(folder)/'ready.txt'
 env={**os.environ,'OVC_NATIVE_SMOKE':str(marker)}
 proc=subprocess.Popen([str(exe)],cwd=exe.parent,env=env)
 try:
  deadline=time.monotonic()+60
  while not marker.exists() and proc.poll() is None and time.monotonic()<deadline:
   time.sleep(.25)
  if not marker.exists():
   log=pathlib.Path(folder)/'config/startup-error.log'
   raise RuntimeError('Native WebView failed to render: '+(log.read_text(encoding='utf-8') if log.exists() else str(proc.poll())))
  assert marker.read_text(encoding='utf-8')=='WEBVIEW_UI_READY 0.26.0'
  print('PASS: actual system WebView rendered authenticated local application UI',flush=True)
  assert proc.wait(timeout=25)==0
  print('PASS: actual system WebView rendered authenticated local application UI and closed')
 finally:
  if proc.poll() is None:
   proc.kill()
   proc.wait(timeout=10)
