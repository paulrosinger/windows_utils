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
$sshPortArg = if ($Port -ne 22) { "-p $Port" } else { "" }

try {
    # Read public key content and pass it via echo — avoids broken type|pipe on Windows
    $pubkeyContent = Get-Content $publicKey -Raw
    $pubkeyContent = $pubkeyContent.Trim()

    $remoteCmd = "mkdir -p ~/.ssh && chmod 755 ~ && chmod 700 ~/.ssh && echo '$pubkeyContent' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"

    Write-Host "  Connecting to $User@$TargetHost (password required this one time)..." -ForegroundColor Gray
    ssh $sshPortArg "$User@$TargetHost" $remoteCmd

    if ($LASTEXITCODE -ne 0) { throw "Remote command exited with code $LASTEXITCODE" }
    Write-Host "  Public key installed on $TargetHost." -ForegroundColor Green
} catch {
    Write-Error "Failed to copy key: $_"
    exit 1
}

# ── 4/5: Test passwordless login ─────────────────────────────────────────────
Write-Host "4/5: Testing passwordless SSH..." -ForegroundColor Green
$testResult = ssh -o BatchMode=yes $sshPortArg "$User@$TargetHost" "echo OK" 2>&1
if ($testResult -match "OK") {
    Write-Host "  ✅ Passwordless SSH is working!" -ForegroundColor Green
} else {
    Write-Warning "  Test failed. Debug with: ssh -v $sshPortArg $User@$TargetHost"
    Write-Warning "  Output: $testResult"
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
