# Passwordless SSH setup from Windows to Linux
# Usage:
#   .\setup-passwordless-ssh.ps1 -User pi -TargetHost raspi

param(
    [Parameter(Mandatory=$true)]
    [string]$User,

    [Parameter(Mandatory=$true)]
    [Alias("Host")]
    [string]$TargetHost,

    [int]$Port = 22,

    [string]$KeyName = "id_ed25519"
)

$ErrorActionPreference = "Stop"

$sshDir     = "$env:USERPROFILE\.ssh"
$privateKey = "$sshDir\$KeyName"
$publicKey  = "$sshDir\$KeyName.pub"

# ── 1/5: Local .ssh directory ────────────────────────────────────────────────
Write-Host "1/5: Ensuring ~/.ssh directory exists locally..." -ForegroundColor Green
if (-not (Test-Path $sshDir)) {
    New-Item -Path $sshDir -ItemType Directory -ErrorAction SilentlyContinue | Out-Null
}

# ── 2/5: Generate key pair ───────────────────────────────────────────────────
Write-Host "2/5: Generating SSH key pair (ed25519)..." -ForegroundColor Green
if (Test-Path $privateKey) {
    Write-Host "  Key already exists: $privateKey" -ForegroundColor Yellow
} else {
    try {
        $keygen = "ssh-keygen -t ed25519 -f `"$privateKey`" -N `"`" -C `"Windows to $TargetHost`""
        Write-Host "  Running: $keygen" -ForegroundColor Gray
        cmd /c $keygen
        if ($LASTEXITCODE -ne 0) { throw "ssh-keygen exited with code $LASTEXITCODE" }
    } catch {
        Write-Error "ssh-keygen failed: $_"
        exit 1
    }
}

if (-not (Test-Path $publicKey)) {
    Write-Error "Public key not found: $publicKey"
    exit 1
}

# ── 3/5: Copy public key to remote ──────────────────────────────────────────
Write-Host "3/5: Copying public key to $User@${TargetHost}:$Port..." -ForegroundColor Green

function Build-SshArgs {
    param(
        [string[]]$ExtraOptions,
        [string]$RemoteSpec,
        [string]$RemoteCommand
    )
    $argList = [System.Collections.Generic.List[string]]::new()
    foreach ($o in $ExtraOptions) { $argList.Add($o) | Out-Null }
    if ($Port -ne 22) {
        $argList.Add("-p") | Out-Null
        $argList.Add("$Port") | Out-Null
    }
    $argList.Add($RemoteSpec) | Out-Null
    if ($null -ne $RemoteCommand -and $RemoteCommand -ne "") {
        $argList.Add($RemoteCommand) | Out-Null
    }
    return ,$argList.ToArray()
}

try {
    # Read public key content and pass it via echo — avoids broken type|pipe on Windows
    $pubkeyContent = Get-Content $publicKey -Raw
    $pubkeyContent = $pubkeyContent.Trim()

    $remoteCmd = "mkdir -p ~/.ssh && chmod 755 ~ && chmod 700 ~/.ssh && echo '$pubkeyContent' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"

    Write-Host "  Connecting to $User@$TargetHost (password required this one time)..." -ForegroundColor Gray
    $copyArgs = Build-SshArgs -ExtraOptions @() -RemoteSpec "$User@$TargetHost" -RemoteCommand $remoteCmd
    & ssh @copyArgs

    if ($LASTEXITCODE -ne 0) { throw "Remote command exited with code $LASTEXITCODE" }
    Write-Host "  Public key installed on $TargetHost." -ForegroundColor Green
} catch {
    Write-Error "Failed to copy key: $_"
    exit 1
}

# ── 4/5: Test passwordless login ─────────────────────────────────────────────
# Windows ssh often hangs here when: GSSAPI tries Kerberos, or stdin stays open under PowerShell
# capture. Use -n, disable GSSAPI, force public-key, explicit -i, and a hard process timeout.
Write-Host "4/5: Testing passwordless SSH..." -ForegroundColor Green
$verifyOpts = @(
    "-n",
    "-o", "BatchMode=yes",
    "-o", "ConnectTimeout=15",
    "-o", "GSSAPIAuthentication=no",
    "-o", "PreferredAuthentications=publickey",
    "-i", $privateKey
)
$verifyArgs = Build-SshArgs -ExtraOptions $verifyOpts -RemoteSpec "$User@$TargetHost" -RemoteCommand "echo OK"

$outFile = [System.IO.Path]::GetTempFileName()
$errFile = [System.IO.Path]::GetTempFileName()
$testResult = ""
try {
    $proc = Start-Process -FilePath "ssh" -ArgumentList $verifyArgs -PassThru -NoNewWindow `
        -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $null = Wait-Process -InputObject $proc -Timeout 30 -ErrorAction SilentlyContinue
    if (-not $proc.HasExited) {
        Stop-Process -InputObject $proc -Force -ErrorAction SilentlyContinue
        Write-Warning "  SSH verify timed out after 30s (connection or server not responding)."
    } else {
        $stdout = if (Test-Path $outFile) { (Get-Content -LiteralPath $outFile -Raw) } else { "" }
        $stderr = if (Test-Path $errFile) { (Get-Content -LiteralPath $errFile -Raw) } else { "" }
        if ($null -eq $stdout) { $stdout = "" }
        if ($null -eq $stderr) { $stderr = "" }
        $testResult = "$stdout$stderr"
    }
} finally {
    Remove-Item -LiteralPath $outFile, $errFile -Force -ErrorAction SilentlyContinue
}

if ($testResult -match "OK") {
    Write-Host "  ✅ Passwordless SSH is working!" -ForegroundColor Green
} else {
    $dbgPort = if ($Port -ne 22) { "-p $Port " } else { "" }
    Write-Warning "  Test failed. Debug with: ssh -v $dbgPort$User@$TargetHost"
    if ($testResult.Trim().Length -gt 0) {
        Write-Warning "  Output: $($testResult.Trim())"
    }
}

# ── 5/5: Write ~/.ssh/config entry ───────────────────────────────────────────
Write-Host "5/5: Writing SSH config entry..." -ForegroundColor Green
$sshConfig   = "$env:USERPROFILE\.ssh\config"
$configEntry = @"

Host $TargetHost
    HostName $TargetHost
    User $User
    IdentityFile ~/.ssh/$KeyName
    Port $Port
"@

$existingConfig = if (Test-Path $sshConfig) { Get-Content $sshConfig -Raw } else { "" }
if ($existingConfig -match "(?m)^Host\s+$([regex]::Escape($TargetHost))\s*$") {
    Write-Host "  SSH config entry for '$TargetHost' already exists, skipping." -ForegroundColor Yellow
} else {
    Add-Content -Path $sshConfig -Value $configEntry
    Write-Host "  Added SSH config entry for '$TargetHost'." -ForegroundColor Green
}

Write-Host ""
Write-Host "Done. Connect with: ssh $TargetHost" -ForegroundColor Cyan
