# Locating and invoking the 1Password CLI.

function Get-OpCommand {
    <#
    .SYNOPSIS
    The op executable, installing it first if it is missing.

    .DESCRIPTION
    Installing on demand is what makes a fresh machine need no setup step. It
    only ever runs when op is absent, so the normal path is a single
    Get-Command.
    #>
    [CmdletBinding()]
    param()

    # -CommandType Application matters: without it an alias or function named
    # `op` resolves instead and then fails on invocation.
    $op = Get-Command 'op' -CommandType Application -ErrorAction Ignore | Select-Object -First 1

    if (-not $op) {
        Write-Verbose 'op is not on PATH; attempting an install.'
        # -Confirm:$false because the caller asked for a secret, and the
        # install is the means to that end rather than a separate decision.
        # Install-OnePassCli still warns before it runs.
        Install-OnePassCli -Confirm:$false
        $op = Get-Command 'op' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    }

    if (-not $op) {
        throw "The 1Password CLI ('op') is not available and could not be installed. See https://developer.1password.com/docs/cli/get-started/."
    }

    $op.Source
}

function Invoke-OpRead {
    <#
    .SYNOPSIS
    Read one secret reference with `op read`.

    .DESCRIPTION
    Returns the secret. On failure, throws with op's own stderr, which is the
    actionable part - "authorization prompt dismissed", "item not found", or
    the service-account message when running headless.

    op's stderr is diagnostic, not secret, so it is safe to surface. The
    secret itself is never logged, and callers should not echo it either.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Reference
    )

    $remote = Get-OnePassRemote
    if ($remote) { return Invoke-OpReadRemote -Remote $remote -Reference $Reference }

    $op = Get-OpCommand
    Write-Verbose "op read '$Reference'"

    $output = & $op read $Reference 2>&1
    if ($LASTEXITCODE -ne 0 -or -not $output) {
        $message = ($output | Out-String).Trim()
        if (-not $message) { $message = "op exited $LASTEXITCODE with no output." }

        # Over SSH or in any session without a desktop, the app integration
        # cannot prompt. Naming the fix here saves the next person the hunt.
        if ($message -match 'prompt|authoriz|not signed in|connect') {
            $message += " (Over SSH or headless there is no desktop to unlock 1Password - set OP_SERVICE_ACCOUNT_TOKEN instead. Note service accounts cannot read personal vaults.)"
        }
        throw "Could not read '$Reference' from 1Password: $message"
    }

    ($output | Out-String).Trim()
}
