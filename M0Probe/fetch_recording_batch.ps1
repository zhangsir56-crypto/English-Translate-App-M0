$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$rows=@(Get-Content build/m38/review.json -Raw -Encoding utf8 | ConvertFrom-Json | Where-Object { $_.status -eq 'listen' -and $_.term -ne 'potassium' })
if ($rows.Count -ne 178){throw 'Unexpected shortlist'}
$dir=New-Item -ItemType Directory -Force -Path 'build/m38/ogg'
$ua='EnglishTranslateApp/0.1 (https://github.com/zhangsir56-crypto/English-Translate-App-M0)'
$client=[Net.Http.HttpClient]::new()
$client.DefaultRequestHeaders.UserAgent.ParseAdd($ua)
$client.Timeout=[TimeSpan]::FromSeconds(25)
$client.MaxResponseContentBufferSize=250000
try {
foreach($row in $rows){
 $m=$row.metadata
 if($row.status -ne 'listen' -or $m.license -notin 'Public domain','CC0' -or $row.term -cnotmatch '^[a-z]{3,12}$' -or $m.url -cnotmatch '^https://upload\.wikimedia\.org/wikipedia/commons/[0-9a-f]/[0-9a-f]{2}/En-us-[a-z]+\.ogg$' -or !$m.url.EndsWith('/En-us-'+$row.term+'.ogg')){throw 'Unexpected file'}
 $file=Join-Path $dir.FullName ($row.term+'.ogg')
 if(Test-Path -LiteralPath $file){
  if((Get-FileHash -LiteralPath $file -Algorithm SHA1).Hash -ne $m.sha1){throw 'Cached file changed'}
  continue
 }
 try { $bytes=$client.GetByteArrayAsync([string]$m.url).GetAwaiter().GetResult() } catch { Write-Warning "$($row.term) $($_.Exception.Message)"; throw }
 if($bytes.Length -ne $m.size -or [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData($bytes)) -ne $m.sha1 -or [Text.Encoding]::ASCII.GetString($bytes,0,4) -ne 'OggS'){throw "Integrity error $($row.term)"}
 [IO.File]::WriteAllBytes($file,$bytes)
 Start-Sleep -Milliseconds 1100
}
}finally{$client.Dispose()}
(Get-ChildItem $dir -Filter *.ogg).Count
