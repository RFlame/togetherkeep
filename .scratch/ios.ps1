param([ValidateSet("setup","doctor","sync","build","run","model","test","screenshot","logs","pack")][string]$Action="doctor")
$ErrorActionPreference="Stop"
function Assert-ToolSuccess {
    if ($LASTEXITCODE -ne 0) { throw "Command failed ($LASTEXITCODE)" }
}
$opt=@("-o","BatchMode=yes","-o","StrictHostKeyChecking=yes")
if ($Action -eq "setup") {
    $ts="$env:ProgramFiles\Tailscale\tailscale.exe"
    $ip=(& $ts ip -4 | Select-Object -First 1)
    Assert-ToolSuccess
    if ($ip -notmatch '^100\.\d+\.\d+\.\d+$') { throw "Sign into Tailscale first." }
    $key="$HOME/.ssh/tk_mac_ed25519"
    if (!(Test-Path $key)) {
        ssh-keygen -t ed25519 -f $key -C "togetherkeep-windows"
        Assert-ToolSuccess
    }
    $pub=(Get-Content -Raw "$key.pub").Trim()
    if ($pub -notmatch '^ssh-ed25519 [A-Za-z0-9+/=]+ togetherkeep-windows$') { throw "Unexpected public key" }
    $entry='from="' + $ip + '",restrict ' + $pub
    $encoded=[Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("`n$entry`n"))
    ssh -o HostKeyAlgorithms=ssh-ed25519 -o StrictHostKeyChecking=ask tk-mac "umask 077 && mkdir -p ~/.ssh && cd ~/.ssh && touch authorized_keys && (grep -qF '$pub' authorized_keys || echo '$encoded' | base64 -D >> authorized_keys)"
    Assert-ToolSuccess
    $Action="doctor"
}
if ($Action -eq "doctor") {
    ssh @opt tk-mac 'whoami && scutil --get LocalHostName && sw_vers && xcodebuild -version && xcrun simctl list devices available'
    Assert-ToolSuccess
    return
}
Push-Location (Split-Path $PSScriptRoot)
try {
    $dir=".scratch/ios-output"
    New-Item -ItemType Directory -Force $dir | Out-Null
    $base=".togetherkeep-win"
    if ($Action -in "pack","sync","build","run","model","test") {
        $files=@(git -c core.quotepath=false ls-files --cached --others --exclude-standard -- TogetherKeepiOS service/server.py service/beta.py service/beta_page.html)
        Assert-ToolSuccess
        $files=@($files | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
        if (!$files.Count) { throw "Empty source list" }
        [IO.File]::WriteAllLines("$PWD/$dir/files.txt",[string[]]$files,[Text.UTF8Encoding]::new($false))
        tar -czf "$dir/src.tgz" -T "$dir/files.txt" .scratch/ios-mac.sh
        Assert-ToolSuccess
        if ($Action -eq "pack") { return }
        $job=[guid]::NewGuid().ToString("N")
        ssh @opt tk-mac "umask 077 && mkdir -p $base && mkdir $base/$job"
        Assert-ToolSuccess
        scp @opt "$dir/src.tgz" "tk-mac:$base/$job/src.tgz"
        Assert-ToolSuccess
        ssh @opt tk-mac "cd $base/$job && tar -xzf src.tgz && bash .scratch/ios-mac.sh $Action"
        Assert-ToolSuccess
    } else {
        ssh @opt tk-mac "cd $base/current && bash .scratch/ios-mac.sh $Action"
        Assert-ToolSuccess
    }
    if ($Action -eq "screenshot") {
        scp @opt "tk-mac:$base/current/screen.png" "$dir/screen.png"
        Assert-ToolSuccess
        Write-Output "$PWD/$dir/screen.png"
    }
} finally { Pop-Location }
