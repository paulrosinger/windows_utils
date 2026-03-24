# Windows Utilities

A collection of PowerShell utilities for Windows.

---

## setup-passwordless-ssh.ps1

Automates passwordless SSH setup from Windows to a Linux machine. Generates an ed25519 key pair, installs the public key on the remote host, verifies the connection, and adds a convenient `~/.ssh/config` entry.

### Usage

```powershell
.\setup-passwordless-ssh.ps1 -User <username> -TargetHost <host-or-ip>
```

### Parameters

| Parameter | Required | Default | Description |
|-----------|----------|---------|-------------|
| `-User` | Yes | — | Remote username |
| `-TargetHost` | Yes | — | Hostname or IP of the target Linux machine (alias: `-Host`) |
| `-Port` | No | `22` | SSH port |
| `-KeyName` | No | `id_ed25519` | Key filename under `~/.ssh/` |

### Example

```powershell
# Connect to a Raspberry Pi on the default port
.\setup-passwordless-ssh.ps1 -User pi -TargetHost raspi

# Custom port and key name
.\setup-passwordless-ssh.ps1 -User admin -TargetHost 192.168.1.50 -Port 2222 -KeyName my_key
```

### What it does

1. Creates `~/.ssh` locally if it doesn't exist
2. Generates an ed25519 key pair (skips if the key already exists)
3. Connects to the remote host (password required this one time) and appends the public key to `~/.ssh/authorized_keys`
4. Verifies passwordless login works
5. Adds a `Host` block to `~/.ssh/config` so you can connect with just `ssh <hostname>`

### Requirements

- Windows 10/11 with OpenSSH client installed (`ssh` and `ssh-keygen` available in PATH)
- The remote Linux host must be reachable over SSH
