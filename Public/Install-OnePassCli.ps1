function Install-OnePassCli {
    <#
    .SYNOPSIS
    Install the 1Password CLI if it is not already present.

    .DESCRIPTION
    Windows uses winget, macOS uses Homebrew, Linux uses 1Password's own apt or
    dnf repository - the vendor-supported route on each, so `op` updates with
    everything else rather than becoming a stale binary nobody remembers
    installing. No tarball is downloaded to a home directory, which would
    never be updated again.

    Linux needs root, because adding a repository does. Running as root it
    proceeds; otherwise it uses sudo if present, and explains what to run by
    hand if neither applies.

    Idempotent: with op already on PATH it reports the version and does
    nothing. Get-OnePassSecret calls this automatically when op is missing,
    so a fresh machine needs no setup step.

    After installing, the new location is added to this session's PATH -
    a package manager updates the environment for FUTURE processes, so without
    that the install appears to succeed and `op` still is not found until the
    shell is restarted.

    .PARAMETER Force
    Install even if op is already present, upgrading it.

    .EXAMPLE
    Install-OnePassCli

    .EXAMPLE
    Install-OnePassCli -WhatIf

    .LINK
    https://shoji-labs.github.io/docs/pwronepass/install-onepasscli
    #>
    [CmdletBinding(SupportsShouldProcess, HelpUri = 'https://shoji-labs.github.io/docs/pwronepass/install-onepasscli')]
    param(
        [switch]$Force
    )

    $existing = Get-Command 'op' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if ($existing -and -not $Force) {
        $version = & $existing.Source --version 2>&1
        Write-Verbose "op $version already installed at '$($existing.Source)'."
        return
    }

    # $IsWindows and $IsMacOS exist only on PS6+; PS5.1 is Windows by
    # definition.
    $onWindows = $PSVersionTable.PSVersion.Major -lt 6 -or $IsWindows
    $onMac = $PSVersionTable.PSVersion.Major -ge 6 -and $IsMacOS

    if ($onWindows) {
        $manager = Get-Command 'winget' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if (-not $manager) {
            throw 'winget is not available, so the 1Password CLI cannot be installed automatically. Install it from https://developer.1password.com/docs/cli/get-started/ and re-run.'
        }
        $packageId = 'AgileBits.1Password.CLI'
        $installArgs = @('install', '--id', $packageId, '--exact', '--accept-package-agreements', '--accept-source-agreements')
        if ($Force) { $installArgs += '--force' }
    }
    elseif ($onMac) {
        $manager = Get-Command 'brew' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if (-not $manager) {
            throw 'Homebrew is not installed, so the 1Password CLI cannot be installed automatically. Install Homebrew from https://brew.sh or the CLI from https://developer.1password.com/docs/cli/get-started/ and re-run.'
        }
        $packageId = '1password-cli'
        # A cask, not a formula - the CLI ships as one so it can integrate with
        # the desktop app for biometric unlock.
        $installArgs = @('install', '--cask', $packageId)
        if ($Force) { $installArgs += '--force' }
    }
    elseif ($PSVersionTable.PSVersion.Major -ge 6 -and $IsLinux) {
        if (-not $PSCmdlet.ShouldProcess('1password-cli', 'Install from 1Password''s repository')) {
            return
        }
        Install-OnePassCliOnLinux
        Update-OnePassPath

        $installed = Get-Command 'op' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if (-not $installed) {
            throw "The install ran but 'op' is still not on PATH. See https://developer.1password.com/docs/cli/get-started/."
        }
        Write-Verbose "op $(& $installed.Source --version 2>&1) installed at '$($installed.Source)'."
        return
    }
    else {
        throw "PwrOnePass can install the 1Password CLI on Windows (winget), macOS (Homebrew) and Linux (apt or dnf). On this platform install it from https://developer.1password.com/docs/cli/get-started/ - the rest of the module then works normally."
    }

    if (-not $PSCmdlet.ShouldProcess($packageId, "Install with $($manager.Name)")) {
        return
    }

    Write-Warning "The 1Password CLI is not installed. Installing $packageId with $($manager.Name) - this may take a minute."
    Write-Verbose "$($manager.Source) $($installArgs -join ' ')"

    & $manager.Source @installArgs 2>&1 | ForEach-Object { Write-Verbose $_ }

    # winget returns a variety of non-zero codes that still mean success, such
    # as "already installed", so the install is judged by whether op is
    # reachable afterwards rather than by the exit code.
    $exit = $LASTEXITCODE
    Write-Verbose "$($manager.Name) exited $exit."

    Update-OnePassPath

    $installed = Get-Command 'op' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $installed) {
        throw "$($manager.Name) finished (exit $exit) but 'op' is still not on PATH. Open a new shell, or install it manually from https://developer.1password.com/docs/cli/get-started/."
    }

    $version = & $installed.Source --version 2>&1
    Write-Verbose "op $version installed at '$($installed.Source)'."
}
