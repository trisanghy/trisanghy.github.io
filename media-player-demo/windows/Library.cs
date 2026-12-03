using System.IO;
using System.Text.RegularExpressions;
using System.Text.Json;
using System.Net.Http;
namespace OpenMediaPlayer;
record Entry(string Location,string Title,string Kind,string Group="") {
 public Uri Uri => new(Location);
 public string Name => string.IsNullOrWhiteSpace(Title) ? (Uri.IsFile?Path.GetFileName(Uri.LocalPath):Uri.Host) : Title;
 public static Entry From(Uri u,string title="",string group="") => new(u.AbsoluteUri,title,KindOf(u),group);
 public static string KindOf(Uri u) {
  if(!u.IsFile)return "IPTV / Streams";
  return Path.GetExtension(u.LocalPath).ToLowerInvariant() switch {
   ".mp4" or ".mkv" or ".mov" or ".avi" or ".webm" or ".m4v" or ".ts" or ".mpeg" or ".mpg" or ".wmv" or ".flv" or ".vob" or ".m2ts" or ".3gp" or ".iso"=>"Videos",
   ".mp3" or ".flac" or ".wav" or ".aac" or ".m4a" or ".ogg" or ".opus" or ".aiff" or ".wma" or ".alac" or ".ape" or ".mka"=>"Music",
   ".jpg" or ".jpeg" or ".png" or ".heic" or ".heif" or ".gif" or ".tiff" or ".bmp" or ".webp"=>"Photos",
   ".m3u" or ".m3u8"=>"Playlists",_=>"Other"};
 }
}
record Lyric(double Seconds,string Text);
record Subtitle(int Id,string Name,string Language,string Release,int Downloads);
static class Library {
 public static string Normalized(string text)=>string.Concat(text.ToLowerInvariant().Replace('đ','d').Normalize(System.Text.NormalizationForm.FormD).Where(c=>System.Globalization.CharUnicodeInfo.GetUnicodeCategory(c)!=System.Globalization.UnicodeCategory.NonSpacingMark)).Normalize(System.Text.NormalizationForm.FormC);
 public static bool Matches(string text,string query)=>Normalized(text).Contains(Normalized(query),StringComparison.Ordinal);
 public static bool Resumable(double seconds,double duration)=>double.IsFinite(seconds)&&double.IsFinite(duration)&&seconds>=5&&duration>15&&seconds<duration-8;

 public static bool Network(Uri u)=>new[]{"http","https","rtsp","rtmp","rtmps"}.Contains(u.Scheme)&&!string.IsNullOrEmpty(u.Host)&&string.IsNullOrEmpty(u.UserInfo);
 public static bool Hls(string text)=>text.Split('\n').Any(x=>x.Trim().StartsWith("#EXT-X-",StringComparison.OrdinalIgnoreCase));
 public static List<Entry> Parse(string text,Uri origin) {
  var result=new List<Entry>();var seen=new HashSet<string>();string title="",group="";
  foreach(var line in text.Split('\n')){
   var s=line.Trim().TrimStart('\uFEFF');if(s.StartsWith("#EXTINF:",StringComparison.OrdinalIgnoreCase)){
    bool quoted=false;int comma=-1;for(int i=0;i<s.Length;i++){if(s[i]=='"')quoted=!quoted;if(s[i]==','&&!quoted){comma=i;break;}}
    title=comma<0?"":s[(comma+1)..].Trim();group=Regex.Match(s,"group-title=\"([^\"]*)\"").Groups[1].Value;continue;
   }
   if(s.StartsWith("#EXTGRP:",StringComparison.OrdinalIgnoreCase)){group=s[8..];continue;}
   if(s.Length==0||s.StartsWith('#'))continue;
   if(Uri.TryCreate(origin,s,out var u)&&(Network(u)||(origin.IsFile&&u.IsFile))&&Entry.KindOf(u)!="Playlists"&&seen.Add(u.AbsoluteUri))result.Add(Entry.From(u,title,group));
   title=group="";if(result.Count>=30000)break;
  }return result;
 }
 public static List<Entry> Scan(IEnumerable<string> folders){
  var result=new List<Entry>();var seen=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
  var opts=new EnumerationOptions{RecurseSubdirectories=true,IgnoreInaccessible=true,AttributesToSkip=FileAttributes.Hidden|FileAttributes.System|FileAttributes.ReparsePoint};
  foreach(var root in folders){try{foreach(var f in Directory.EnumerateFiles(root,"*",opts)){if(result.Count>=30000)return result;var e=Entry.From(new Uri(Path.GetFullPath(f)));if(e.Kind!="Other"&&seen.Add(e.Location))result.Add(e);}}catch(IOException){}catch(UnauthorizedAccessException){}}
  return result.OrderBy(x=>x.Name,StringComparer.CurrentCultureIgnoreCase).ToList();
 }
 public static string[] Sidecars(Uri u,params string[] extensions){
  if(!u.IsFile)return [];try{var stem=Path.GetFileNameWithoutExtension(u.LocalPath);return Directory.EnumerateFiles(Path.GetDirectoryName(u.LocalPath)!).Where(f=>extensions.Contains(Path.GetExtension(f),StringComparer.OrdinalIgnoreCase)&&(Path.GetFileNameWithoutExtension(f).Equals(stem,StringComparison.OrdinalIgnoreCase)||Path.GetFileNameWithoutExtension(f).StartsWith(stem+".",StringComparison.OrdinalIgnoreCase)||Path.GetFileNameWithoutExtension(f).StartsWith(stem+"-",StringComparison.OrdinalIgnoreCase))).Order().ToArray();}catch{return [];}
 }
 public static List<Lyric> Lrc(string text){
  var result=new List<Lyric>();double offset=0;var om=Regex.Match(text,@"\[offset:([+-]?\d+)\]");if(om.Success&&double.TryParse(om.Groups[1].Value,out var ms))offset=ms/1000;
  foreach(var line in text.Split('\n')){var matches=Regex.Matches(line,@"\[(\d{1,3}):(\d{2}(?:\.\d{1,3})?)\]");if(matches.Count==0)continue;var last=matches[^1];var value=line[(last.Index+last.Length)..].Trim();foreach(Match m in matches){if(double.TryParse(m.Groups[2].Value,System.Globalization.CultureInfo.InvariantCulture,out var sec)&&sec<60)result.Add(new(Math.Max(0,int.Parse(m.Groups[1].Value)*60+sec+offset),value));}}
  return result.OrderBy(x=>x.Seconds).ToList();
 }
 public static (string Title,string? Year) TitleYear(Uri u){var s=Regex.Replace(Path.GetFileNameWithoutExtension(u.LocalPath).Replace('.',' ').Replace('_',' '),@"(?i)\b(480p|720p|1080p|2160p|4k|bluray|brrip|web[- ]?dl|webrip|x264|x265|hevc|h264|h265)\b.*$","").Trim();var m=Regex.Match(s,@"\b(19|20)\d{2}\b");return m.Success&&m.Index>0?(s[..m.Index].Trim(' ','(',')','[',']','-'),m.Value):(s,null);}
}
sealed class Preferences {
 public string UiLanguage{get;set;}="en"; public string Theme{get;set;}="Graphite Purple"; public bool AutoRefresh{get;set;}=true; public Dictionary<string,double> Resume{get;set;}=new(); public List<Entry> History{get;set;}=new(); public bool DefaultPromptShown{get;set;} public List<string>? Folders{get;set;} public HashSet<string> Favorites{get;set;}=new();public bool Online{get;set;} public string Language{get;set;}="vi";
 static string FileName=>Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"OpenMediaPlayer","settings.json");
 public static Preferences Load(){try{return JsonSerializer.Deserialize<Preferences>(File.ReadAllText(FileName))??new();}catch{return new();}}
 public void Save(){try{Directory.CreateDirectory(Path.GetDirectoryName(FileName)!);File.WriteAllText(FileName,JsonSerializer.Serialize(this));}catch{}}
}
static class Providers {
 static readonly HttpClient Http=new(){Timeout=TimeSpan.FromSeconds(20)};
 static Providers(){Http.DefaultRequestHeaders.UserAgent.ParseAdd("OpenMediaPlayer/0.4");}
 public static string Query(string path,params (string,string)[] p)=>path+"?"+string.Join("&",p.Select(x=>Uri.EscapeDataString(x.Item1)+"="+Uri.EscapeDataString(x.Item2)));
 public static async Task<byte[]> Bytes(string url,CancellationToken token,Dictionary<string,string>? headers=null,string? body=null,int cap=8*1024*1024){
  if(!Uri.TryCreate(url,UriKind.Absolute,out var u)||u.Scheme!="https")throw new InvalidDataException("HTTPS required");
  using var req=new HttpRequestMessage(body==null?HttpMethod.Get:HttpMethod.Post,u);if(headers!=null)foreach(var h in headers)req.Headers.TryAddWithoutValidation(h.Key,h.Value);
  if(body!=null)req.Content=new StringContent(body,System.Text.Encoding.UTF8,"application/json");
  using var resp=await Http.SendAsync(req,HttpCompletionOption.ResponseHeadersRead,token);resp.EnsureSuccessStatusCode();if(resp.RequestMessage?.RequestUri?.Scheme!="https")throw new InvalidDataException("HTTPS required");
  using var stream=await resp.Content.ReadAsStreamAsync(token);using var output=new MemoryStream();var buffer=new byte[16384];int n;while((n=await stream.ReadAsync(buffer,token))>0){if(output.Length+n>cap)throw new InvalidDataException("Response too large");output.Write(buffer,0,n);}return output.ToArray();
 }
 public static async Task<JsonDocument> Json(string url,CancellationToken token,Dictionary<string,string>? headers=null,string? body=null)=>JsonDocument.Parse(await Bytes(url,token,headers,body));
 public static string Text(this JsonElement e,string key)=>e.TryGetProperty(key,out var v)&&v.ValueKind==JsonValueKind.String?v.GetString()??"":"";
 public static int Number(this JsonElement e,string key)=>e.TryGetProperty(key,out var v)&&v.TryGetInt32(out var n)?n:0;
}
