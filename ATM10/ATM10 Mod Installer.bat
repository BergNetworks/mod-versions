@echo off
setlocal
title ATM10 Mod Installer
set "SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SELF);& ([scriptblock]::Create($t.Substring($t.IndexOf('#PS'+'START'))))"
echo.
pause
exit /b
#PSSTART
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$listUrl='https://raw.githubusercontent.com/BergNetworks/mod-versions/main/ATM10/client-mods.txt'
$allowed='https://cdn.modrinth.com/','https://mediafilez.forgecdn.net/','https://edge.forgecdn.net/','https://raw.githubusercontent.com/BergNetworks/'
$packId=925200
$saved=Join-Path $env:APPDATA 'ATM10ModInstaller.txt'
[Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Test-Pack($dir){
    $f=Join-Path $dir 'minecraftinstance.json'
    (Test-Path -LiteralPath $f) -and ([IO.File]::ReadAllText($f) -match "`"projectID`"\s*:\s*$packId\b")
}

function Find-Packs{
    $roots=@("$env:USERPROFILE\curseforge\minecraft\Instances")
    $reg=(Get-ItemProperty 'HKCU:\Software\Overwolf\CurseForge' -ErrorAction SilentlyContinue).minecraft_root
    if($reg){$roots+="$reg\Instances"}
    foreach($d in [IO.DriveInfo]::GetDrives()){
        if($d.DriveType -eq 'Fixed'){$roots+="$($d.Name)curseforge\minecraft\Instances"}
    }
    $found=foreach($r in $roots){
        if(Test-Path -LiteralPath $r){
            Get-ChildItem -LiteralPath $r -Directory|Where-Object{Test-Pack $_.FullName}|ForEach-Object{$_.FullName}
        }
    }
    @($found|Sort-Object -Unique)
}

function Select-Pack{
    if(Test-Path -LiteralPath $saved){
        $p=[IO.File]::ReadAllText($saved).Trim()
        if($p -and (Test-Path -LiteralPath (Join-Path $p 'mods'))){return $p}
    }
    $packs=@(Find-Packs)
    if($packs.Count -eq 1){return $packs[0]}
    if($packs.Count -gt 1){
        Write-Host 'You have more than one All the Mods 10 profile:'
        for($i=0;$i -lt $packs.Count;$i++){Write-Host "  $($i+1). $($packs[$i])"}
        $n=0
        while($n -lt 1 -or $n -gt $packs.Count){[void][int]::TryParse((Read-Host 'Type the number of the one you play on'),[ref]$n)}
        $p=$packs[$n-1]
    }else{
        Write-Host 'All the Mods 10 was not found. Pick its profile folder in the window that opened.'
        Write-Host 'In CurseForge: right-click the profile and choose Open Folder to see where it is.'
        Add-Type -AssemblyName System.Windows.Forms
        $b=New-Object Windows.Forms.FolderBrowserDialog
        $b.Description='Pick your All the Mods 10 profile folder'
        if($b.ShowDialog() -ne 'OK'){throw 'No folder was picked.'}
        $p=$b.SelectedPath
        if((Split-Path $p -Leaf) -eq 'mods'){$p=Split-Path $p}
        if(!(Test-Path -LiteralPath (Join-Path $p 'mods'))){throw 'That folder has no mods folder inside it.'}
    }
    [IO.File]::WriteAllText($saved,$p)
    $p
}

function Get-ModId($jar){
    $z=[IO.Compression.ZipFile]::OpenRead($jar)
    try{
        $e=$z.GetEntry('META-INF/neoforge.mods.toml')
        if(!$e){return $null}
        $r=New-Object IO.StreamReader($e.Open())
        try{$t=$r.ReadToEnd()}finally{$r.Dispose()}
        $m=[regex]::Match($t,'(?ms)^\s*\[\[mods\]\].*?^\s*"?modId"?\s*=\s*["'']([^"'']+)')
        if($m.Success){$m.Groups[1].Value}
    }finally{$z.Dispose()}
}

function Move-Out($file){
    [void][IO.Directory]::CreateDirectory($old)
    $to=Join-Path $old (Split-Path $file -Leaf)
    if(Test-Path -LiteralPath $to){[IO.File]::Delete($to)}
    [IO.File]::Move($file,$to)
}

try{
    $pack=Select-Pack
    $mods=Join-Path $pack 'mods'
    $old=Join-Path $pack 'old-mods'
    Write-Host "Profile: $pack"
    Write-Host ''
    $list=(Invoke-WebRequest $listUrl -UseBasicParsing).Content -split "`r?`n"|ForEach-Object{$_.Trim()}|Where-Object{$_ -and !$_.StartsWith('#')}
    $changed=0
    $failed=0
    $ids=$null
    foreach($line in $list){
        $tmp=$null
        $name=$line
        try{
            $remove=$line -match '^remove\s+(.+)$'
            if($remove){$name=$Matches[1]}
            else{
                if(!($allowed|Where-Object{$line.StartsWith($_)})){throw 'this link is not from an allowed site'}
                $name=[Uri]::UnescapeDataString(([Uri]$line).AbsolutePath.Split('/')[-1])
            }
            if($name -notmatch '^[\w.+()\[\] -]+\.jar$'){throw 'this is not a .jar file name'}
            $target=Join-Path $mods $name
            $have=Test-Path -LiteralPath $target
            if($remove){
                if($have){
                    Move-Out $target
                    Write-Host "Removed    $name" -ForegroundColor Yellow
                    $changed++
                }
                continue
            }
            if($have){
                Write-Host "Up to date $name"
                continue
            }
            Write-Host "Getting    $name"
            $tmp=Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString()+'.tmp')
            Invoke-WebRequest $line -UseBasicParsing -OutFile $tmp
            $id=Get-ModId $tmp
            if(!$id){throw 'the download is not a NeoForge mod'}
            if($null -eq $ids){
                $ids=@{}
                foreach($j in [IO.Directory]::GetFiles($mods,'*.jar')){
                    try{$ids[$j]=Get-ModId $j}catch{}
                }
            }
            foreach($j in @($ids.Keys|Where-Object{$ids[$_] -eq $id})){
                Move-Out $j
                $ids.Remove($j)
                Write-Host "Replaced   $(Split-Path $j -Leaf)" -ForegroundColor Yellow
            }
            [IO.File]::Move($tmp,$target)
            $ids[$target]=$id
            Write-Host "Installed  $name" -ForegroundColor Green
            $changed++
        }catch{
            $failed++
            $e=$_.Exception
            while($e.InnerException){$e=$e.InnerException}
            Write-Host "Failed     ${name}: $($e.Message)" -ForegroundColor Red
        }finally{
            if($tmp -and (Test-Path -LiteralPath $tmp)){[IO.File]::Delete($tmp)}
        }
    }
    Write-Host ''
    if($failed){Write-Host 'Some mods failed. Close Minecraft, check your internet and run this again.' -ForegroundColor Red}
    elseif($changed){Write-Host 'Done. Restart Minecraft if it is open.' -ForegroundColor Green}
    else{Write-Host 'You already have everything.' -ForegroundColor Green}
}catch{
    Write-Host "Could not finish: $($_.Exception.Message)" -ForegroundColor Red
}
