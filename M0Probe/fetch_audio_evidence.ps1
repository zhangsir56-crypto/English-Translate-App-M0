param([ValidateSet('history','english','grant','new','files','repair','versions')][string]$Mode='history')
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$root='build/m38'
$names=@(Get-Content "$root/$Mode-titles.json" -Raw -Encoding utf8 | ConvertFrom-Json)
$ua='EnglishTranslateApp/0.1 (https://github.com/zhangsir56-crypto/English-Translate-App-M0)'
$wiki=if ($Mode -in 'english','new','repair') {'en.wiktionary.org'} else {'commons.wikimedia.org'}
$extra=switch($Mode){
 'grant' {'&rvdir=newer&rvlimit=12&rvprop=ids%7Cuser%7Ctimestamp%7Ccontent'}
 'versions' {'&prop=imageinfo&iiprop=user%7Csha1%7Ctimestamp%7Curl%7Csize%7Cmime&iilimit=10'}
 'history' {'&rvdir=newer&rvprop=ids%7Cuser%7Ctimestamp%7Ccontent'}
 'files' {'&rvprop=ids%7Ccontent&prop=revisions%7Cimageinfo&iiprop=user%7Csha1%7Ctimestamp%7Curl%7Csize%7Cmime%7Cextmetadata&iilimit=1&iiextmetadatafilter=LicenseShortName%7CArtist%7CImageDescription%7CRestrictions'}
 default {'&rvprop=ids%7Ccontent'}
}
if($Mode -notin 'files','versions'){$extra+='&prop=revisions'}
$size=if($Mode -in 'history','grant','versions'){1}else{18}
for($i=0;$i -lt $names.Count;$i+=$size){
 $out="$root/$Mode-source-$i.json"
 if(Test-Path -LiteralPath $out){continue}
 $titles=$names[$i..([Math]::Min($names.Count-1,$i+$size-1))] -join '|'
 $url="https://$wiki/w/api.php?action=query&format=json&formatversion=2&maxlag=5&rvslots=main$extra&titles="+[uri]::EscapeDataString($titles)
 $r=Invoke-RestMethod -Uri $url -UserAgent $ua -TimeoutSec 35
 if(!$r.query.pages){throw "metadata unavailable $i $($r.error.code) $($r.error.info)"}
 ConvertTo-Json -InputObject @($r.query.pages) -Depth 14 | Set-Content $out -Encoding utf8
 Start-Sleep -Milliseconds 1100
}
Write-Output "$Mode $($names.Count)"