$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$rows=@(Get-Content build/m38/queue.json -Raw -Encoding utf8 | ConvertFrom-Json | Where-Object status -eq 'candidate')
for($i=0;$i -lt $rows.Count;$i+=45){
 $titles=($rows[$i..([Math]::Min($rows.Count-1,$i+44))] | ForEach-Object { "File:En-us-$($_.term).ogg" }) -join '|'
 if(Test-Path "build/m38/extended-rights-$i.json"){
  $prior=Get-Content "build/m38/extended-rights-$i.json" -Raw -Encoding utf8 | ConvertFrom-Json
  if(Compare-Object ($titles -split '\|') $prior.title -CaseSensitive){throw "Changed queue $i"}
  continue
 }
 $url='https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&prop=revisions%7Cimageinfo&rvprop=ids%7Ccontent&rvslots=main&iiprop=user%7Csha1%7Ctimestamp&iilimit=1&titles='+[uri]::EscapeDataString($titles)
 $r=Invoke-RestMethod -Uri $url -UserAgent 'EnglishTranslateApp/0.1 (https://github.com/zhangsir56-crypto/English-Translate-App-M0)' -TimeoutSec 30
 if(!$r.query.pages){throw 'missing'}
 $r.query.pages |ConvertTo-Json -Depth 12 |Set-Content "build/m38/extended-rights-$i.json" -Encoding utf8
 Start-Sleep -Seconds 2
}
