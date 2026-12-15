function Update-OnePassPath {
    <#
    .SYNOPSIS
    Make a just-installed op reachable in THIS session.

    .DESCRIPTION
    A package manager updates the environment for future processes, not the
    one that called it. Without this an install appears to succeed and `op` is
    still "not found" until the shell is restarted - which reads as a failed
    install.

    On Windows the machine and user PATH are re-read from the registry. On
    macOS and Linux the known install locations are probed and prepended,
    because there is no equivalent to re-read: a login shell would have picked
    them up, this process did not.
    #>
    [CmdletBinding()]
    param()

    $onWindows = $PSVersionTable.PSVersion.Major -lt 6 -or $IsWindows

    if ($onWindows) {
        $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
        $user = [Environment]::GetEnvironmentVariable('Path', 'User')
        $combined = @($machine, $user) | Where-Object { $_ }
        if ($combined) {
            $env:PATH = ($combined -join ';')
            Write-Verbose 'Re-read PATH from the registry.'
        }
        return
    }

    $candidates = @(
        '/opt/homebrew/bin'   # Homebrew on Apple silicon
        '/usr/local/bin'      # Homebrew on Intel, and many Linux installs
        '/usr/bin'            # distro packages
    )

    $separator = [IO.Path]::PathSeparator
    $current = ($env:PATH -split $separator)

    foreach ($dir in $candidates) {
        if (-not (Test-Path (Join-Path $dir 'op'))) { continue }
        if ($current -contains $dir) { continue }

        $env:PATH = "${dir}${separator}$($env:PATH)"
        Write-Verbose "Prepended '$dir' to PATH for this session."
    }
}
