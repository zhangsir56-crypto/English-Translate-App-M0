param([int]$Limit=2168,[switch]$Phrases,[switch]$Readings,[switch]$Speakers,[ValidateSet("rights","repair","external")][string]$Batch)
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$inputList=if($Batch){"build/m38/$Batch-inspect.json"}elseif($Speakers){'build/m38/speaker-inspect.json'}elseif($Readings){'build/m38/reading-inspect.json'}elseif($Phrases){'build/m38/phrase-inspect.json'}else{'build/m38/inspect.json'}
$rows=@(Get-Content $inputList -Raw -Encoding utf8 | ConvertFrom-Json)
$dir=New-Item -ItemType Directory -Force -Path 'build/m38/originals'
$client=[Net.Http.HttpClient]::new()
$client.DefaultRequestHeaders.UserAgent.ParseAdd('EnglishTranslateApp/0.1 (https://github.com/zhangsir56-crypto/English-Translate-App-M0)')
$client.Timeout=[TimeSpan]::FromSeconds(25)
$client.MaxResponseContentBufferSize=500000
$failures=0
try {
 foreach($r in ($rows | Select-Object -First $Limit)){
  $m=$r.metadata
  if($m.sha1 -cnotmatch '^[a-f0-9]{40}$' -or $m.url -cnotmatch '^https://upload\.wikimedia\.org/wikipedia/commons/[a-f0-9]/[a-f0-9]{2}/[^/]+$'){throw 'file'}
  $file=Join-Path $dir.FullName ($m.sha1+'.audio')
  if(Test-Path -LiteralPath $file){continue}
  $timer=[Diagnostics.Stopwatch]::StartNew()
  try {
   $resp=$client.GetAsync([string]$m.url).GetAwaiter().GetResult()
   $failures=0
  } catch {
   Write-Warning "Skipped $($r.term): $($_.Exception.GetBaseException().Message)"
   if((++$failures) -ge 5){throw}
   Start-Sleep -Seconds 3
   continue
  }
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
(Get-ChildItem $dir -Filter *.audio).Count
