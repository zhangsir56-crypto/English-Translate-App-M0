param([int]$Limit=260)
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$rows=@(Get-Content build/m38/queue.json -Raw -Encoding utf8 | ConvertFrom-Json)
$dir=New-Item -ItemType Directory -Force -Path 'build/m38/extended'
$client=[Net.Http.HttpClient]::new()
$client.DefaultRequestHeaders.UserAgent.ParseAdd('EnglishTranslateApp/0.1 (https://github.com/zhangsir56-crypto/English-Translate-App-M0)')
$client.Timeout=[TimeSpan]::FromSeconds(25)
$client.MaxResponseContentBufferSize=250000
try {
 foreach($r in ($rows | Select-Object -First $Limit)){
  $m=$r.metadata
  if($r.term -cnotmatch '^[a-z]{3,12}$' -or $m.url -cnotmatch '^https://upload\.wikimedia\.org/wikipedia/commons/[0-9a-f]/[0-9a-f]{2}/En-us-[a-z]+\.ogg$' -or !$m.url.EndsWith('/En-us-'+$r.term+'.ogg')){throw 'unexpected file'}
  $file=Join-Path $dir.FullName ($r.term+'.ogg')
  if(Test-Path -LiteralPath $file){
   if ((Get-FileHash -LiteralPath $file -Algorithm SHA1).Hash -ne $m.sha1){throw "Cached file changed $($r.term)"}
   continue
  }
  $timer=[Diagnostics.Stopwatch]::StartNew()
  $resp=$client.GetAsync([string]$m.url).GetAwaiter().GetResult()
  try{
   if([int]$resp.StatusCode -eq 429){throw "Rate limited. Retry-After $($resp.Headers.RetryAfter)"}
   if([int]$resp.StatusCode -eq 404){Write-Warning $r.term}
   else{
    [void]$resp.EnsureSuccessStatusCode()
    $bytes=$resp.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
    if($bytes.Length -eq $m.size -and [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData($bytes)) -eq $m.sha1){
     [IO.File]::WriteAllBytes($file,$bytes)
    }else{Write-Warning "Changed $($r.term)"}
   }
  }finally{$resp.Dispose()}
  Start-Sleep -Milliseconds ([Math]::Max(1,1500-[int]$timer.ElapsedMilliseconds))
 }
}finally{$client.Dispose()}
(Get-ChildItem $dir -Filter *.ogg).Count
