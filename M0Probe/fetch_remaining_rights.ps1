$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$names=Get-Content build/m38/remaining.json -Raw -Encoding utf8 | ConvertFrom-Json
for($i=0;$i -lt $names.Count;$i+=24){
 $out="build/m38/remaining-rights-$i.json"
 if(Test-Path $out){continue}
 $titles=($names[$i..([Math]::Min($names.Count-1,$i+23))] | ForEach-Object { "File:$_" }) -join '|'
 $url='https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&prop=revisions%7Cimageinfo&rvprop=ids%7Ccontent&rvslots=main&iiprop=user%7Csha1%7Ctimestamp&iilimit=1&titles='+[uri]::EscapeDataString($titles)
 $r=Invoke-RestMethod -Uri $url -UserAgent 'EnglishTranslateApp/0.1 (https://github.com/zhangsir56-crypto/English-Translate-App-M0)' -TimeoutSec 30
 if(!$r.query.pages){throw 'missing'}
 $r.query.pages |ConvertTo-Json -Depth 12 |Set-Content $out -Encoding utf8
 Start-Sleep -Milliseconds 1300
}
