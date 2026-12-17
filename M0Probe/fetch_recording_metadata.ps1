Set-Location $PSScriptRoot
$ErrorActionPreference='Stop'
# Only public file titles are sent. Reuse completed batches for this snapshot.
$rows=Get-Content build/m38/candidates.json -Raw -Encoding utf8 | ConvertFrom-Json
$names=@($rows | ForEach-Object { $f=$_.file.Replace('_',' '); 'File:'+$f.Substring(0,1).ToUpperInvariant()+$f.Substring(1) } | Sort-Object -CaseSensitive -Unique)
$ua='EnglishTranslateApp/0.1 (https://github.com/zhangsir56-crypto/English-Translate-App-M0)'
for($i=0;$i -lt $names.Count;$i+=50){
 $titles=$names[$i..([Math]::Min($names.Count-1,$i+49))] -join '|'
 $out="build/m38/commons-$i.json"
 if(Test-Path $out){
  $cached=(Get-Content $out -Raw -Encoding UTF8 | ConvertFrom-Json).pages.title
  if(Compare-Object ($titles -split '\|') $cached -CaseSensitive){throw "Stale batch $i"}
  continue
 }
 $url='https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&maxlag=5&prop=imageinfo&iiprop=url%7Csha1%7Cmime%7Csize%7Cextmetadata&iiextmetadatafilter=LicenseShortName%7CLicenseUrl%7CArtist%7CAttributionRequired%7CImageDescription%7CRestrictions&titles='+[uri]::EscapeDataString($titles)
 $response=Invoke-RestMethod -Uri $url -UserAgent $ua -TimeoutSec 30
 if(!$response.query.pages){throw "metadata unavailable $i $($response.error.code)"}
 $response.query | ConvertTo-Json -Depth 12 | Set-Content $out -Encoding utf8
 if($i%500 -eq 0){Write-Output "$i pages $($response.query.pages.Count)"}
 Start-Sleep -Milliseconds 1100
}
