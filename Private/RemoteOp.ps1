# Reading secrets through op on the machine this session is remoted from.

function Get-OnePassRemote {
    <#
    .SYNOPSIS
    The machine to run op on: the RDP client, when one is reachable over SSH and has op.

    .DESCRIPTION
    A Windows session reached over Remote Desktop is usually driven from a Mac
    whose 1Password app can unlock with Touch ID, while the Windows side may
    have no 1Password app at all. When Get-RdpClientIp is available and names a
    machine that answers SSH in batch mode and has op, reads go there.
    Anything else returns $false and the caller uses the local op.

    The probe runs once per session; its result is kept in $script:OnePassRemote.
    #>
    [CmdletBinding()]
    param()

    if ($null -ne $script:OnePassRemote) { return $script:OnePassRemote }
    $script:OnePassRemote = $false

    $getClientIp = Get-Command Get-RdpClientIp -ErrorAction Ignore
    $ssh = Get-Command ssh -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $getClientIp -or -not $ssh) { return $false }

    $address = & $getClientIp 2>$null
    if (-not $address) { return $false }

    $probe = 'uname -s; command -v op || for p in /opt/homebrew/bin/op /usr/local/bin/op; do [ -x "$p" ] && echo "$p" && break; done'
    $lines = @(Invoke-OnePassSsh -SshPath $ssh.Source -Address "$address" -Script $probe -ConnectTimeoutSeconds 5 2>$null)
    if ($LASTEXITCODE -ne 0 -or $lines.Count -lt 2) {
        Write-Verbose "No usable op on $address; using the local op."
        return $false
    }

    Write-Verbose "Reading 1Password secrets through op on $address."
    $script:OnePassRemote = [pscustomobject]@{
        Address = "$address"
        SshPath = $ssh.Source
        IsMacOS = $lines[0].Trim() -eq 'Darwin'
        OpPath  = $lines[1].Trim()
    }
    $script:OnePassRemote
}

function Invoke-OnePassSsh {
    <#
    .SYNOPSIS
    Runs a POSIX shell script on a remote machine over SSH and returns its output lines.

    .DESCRIPTION
    The script goes over stdin to /bin/sh, so the remote login shell (pwsh, zsh
    or bash) does not matter, and nothing in it appears on a command line.
    BatchMode makes a missing key fail at once instead of prompting.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SshPath,
        [Parameter(Mandatory)][string]$Address,
        [Parameter(Mandatory)][string]$Script,
        [int]$ConnectTimeoutSeconds = 10
    )

    $scriptBytes = [Text.Encoding]::UTF8.GetBytes(($Script -replace "`r", '') + "`n")
    # Under a pwsh login shell a bare '/bin/sh -s' exits 1 for any failure; the
    # trailing exit passes the real code. sh/zsh/bash expand it to a bare 'exit'.
    # accept-new: the RDP client's address can change, so a new address is
    # trusted on first use, but a changed key for a known one is refused.
    $scriptBytes | & $SshPath -o BatchMode=yes -o LogLevel=ERROR -o StrictHostKeyChecking=accept-new -o "ConnectTimeout=$ConnectTimeoutSeconds" $Address '/bin/sh -s; exit $LASTEXITCODE' 2>&1 |
        ForEach-Object { "$_" }
}

function Invoke-OpReadRemote {
    <#
    .SYNOPSIS
    Reads one secret reference with op on the remote machine.

    .DESCRIPTION
    On macOS the read runs as a launchd job in the user's GUI session, which is
    where the 1Password app can show its Touch ID prompt; a plain SSH session
    has no desktop to prompt on. Elsewhere it runs directly over SSH.

    The job's files are created with umask 077 and removed before returning.
    The secret travels back only on the SSH channel.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Remote,
        [Parameter(Mandatory)][string]$Reference,
        [int]$TimeoutSeconds = 120
    )

    $quotedReference = "'" + ($Reference -replace "'", "'\''") + "'"
    $quotedOp = "'" + ($Remote.OpPath -replace "'", "'\''") + "'"

    $script = if ($Remote.IsMacOS) {
        @"
set -u
umask 077
label=com.pwronepass.`$`$.`$(date +%s)
base=/tmp/`$label
printf '%s\n' "$quotedOp read $quotedReference > \"`$base.out\" 2> \"`$base.err\"; echo \`$? > \"`$base.done\"" > "`$base.sh"
cat > "`$base.plist" <<PWRONEPASS_PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>`$label</string>
<key>ProgramArguments</key><array><string>/bin/sh</string><string>`$base.sh</string></array>
<key>RunAtLoad</key><true/></dict></plist>
PWRONEPASS_PLIST_EOF
if ! launchctl bootstrap "gui/`$(id -u)" "`$base.plist" 2>/dev/null; then
    rm -f "`$base".*
    echo "PWRONEPASS-ERROR: nobody is logged in to the remote Mac's desktop, so 1Password cannot prompt."
    exit 125
fi
i=0
while [ ! -f "`$base.done" ] && [ `$i -lt $($TimeoutSeconds * 10) ]; do sleep 0.1; i=`$((i+1)); done
launchctl bootout "gui/`$(id -u)/`$label" 2>/dev/null
if [ ! -f "`$base.done" ]; then
    rm -f "`$base".*
    echo "PWRONEPASS-ERROR: no answer from 1Password within $TimeoutSeconds seconds."
    exit 124
fi
rc=`$(cat "`$base.done")
if [ "`$rc" = 0 ]; then cat "`$base.out"; else echo "PWRONEPASS-ERROR: `$(cat "`$base.err")"; fi
rm -f "`$base".*
exit "`$rc"
"@
    }
    else {
        "$quotedOp read $quotedReference"
    }

    Write-Verbose "op read '$Reference' on $($Remote.Address)"
    $lines = @(Invoke-OnePassSsh -SshPath $Remote.SshPath -Address $Remote.Address -Script $script)
    $failure = $lines | Where-Object { $_ -like 'PWRONEPASS-ERROR: *' } | Select-Object -First 1
    if ($LASTEXITCODE -ne 0 -or $failure -or -not $lines) {
        $message = if ($failure) { $failure.Substring(18).Trim() } else { ($lines -join ' ').Trim() }
        if (-not $message) { $message = "op on $($Remote.Address) exited $LASTEXITCODE with no output." }
        throw "Could not read '$Reference' from 1Password on $($Remote.Address): $message"
    }
    ($lines -join "`n").Trim()
}
