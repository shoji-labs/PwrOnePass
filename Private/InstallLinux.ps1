# Installing the 1Password CLI on Linux, from 1Password's own repository.
#
# A repository rather than a downloaded binary on purpose: a tarball unpacked
# into a home directory is never updated again, and `op` is the thing holding
# the keys to everything else.
#
# The repository URLs and key location follow 1Password's published Linux
# install instructions. They are not something this module can verify in
# advance, so every step reports what it ran and the failure surfaces the
# command's own output rather than a generic message.

function Get-LinuxPrivilegePrefix {
    <#
    .SYNOPSIS
    Empty when already root, 'sudo' when it is available, otherwise a throw.
    #>
    [CmdletBinding()]
    param()

    $id = & id -u 2>$null
    if ($LASTEXITCODE -eq 0 -and $id -eq '0') {
        Write-Verbose 'Running as root.'
        return $null
    }

    $sudo = Get-Command 'sudo' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if ($sudo) {
        Write-Verbose 'Not root; using sudo.'
        return $sudo.Source
    }

    throw 'Installing the 1Password CLI on Linux needs root to add a package repository, and neither root nor sudo is available. Run this as root, or follow https://developer.1password.com/docs/cli/get-started/.'
}

function Invoke-PrivilegedShell {
    <#
    .SYNOPSIS
    Run a shell command as root, reporting it and failing loudly.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Command,
        [AllowNull()][string]$Sudo
    )

    Write-Verbose "root: $Command"

    if ($Sudo) {
        # -n so a password prompt fails fast rather than hanging a
        # non-interactive session waiting for input nobody will type.
        $output = & $Sudo -n sh -c $Command 2>&1
    }
    else {
        $output = & sh -c $Command 2>&1
    }

    if ($LASTEXITCODE -ne 0) {
        $text = ($output | Out-String).Trim()
        if ($Sudo -and $text -match 'password is required|no tty') {
            throw "sudo needs a password and none can be supplied non-interactively. Run 'sudo pwsh' and retry, or install as root. Command: $Command"
        }
        throw "Failed (exit $LASTEXITCODE): $Command`n$text"
    }

    $output | ForEach-Object { Write-Verbose $_ }
}

function Install-OnePassCliOnLinux {
    [CmdletBinding()]
    param()

    $sudo = Get-LinuxPrivilegePrefix

    $apt = Get-Command 'apt-get' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    $dnf = Get-Command 'dnf' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $dnf) {
        $dnf = Get-Command 'yum' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    }

    if ($apt) {
        Write-Warning "The 1Password CLI is not installed. Adding 1Password's apt repository and installing 1password-cli."

        $arch = (& dpkg --print-architecture 2>$null)
        if (-not $arch) {
            throw 'Could not determine the architecture with dpkg --print-architecture.'
        }
        Write-Verbose "Architecture: $arch"

        Invoke-PrivilegedShell -Sudo $sudo -Command 'install -d -m 0755 /usr/share/keyrings /etc/apt/sources.list.d'

        Invoke-PrivilegedShell -Sudo $sudo -Command (
            'curl -sS https://downloads.1password.com/linux/keys/1password.asc ' +
            '| gpg --dearmor --yes --output /usr/share/keyrings/1password-archive-keyring.gpg'
        )

        Invoke-PrivilegedShell -Sudo $sudo -Command (
            "echo 'deb [arch=${arch} signed-by=/usr/share/keyrings/1password-archive-keyring.gpg] " +
            "https://downloads.1password.com/linux/debian/${arch} stable main' " +
            '> /etc/apt/sources.list.d/1password.list'
        )

        Invoke-PrivilegedShell -Sudo $sudo -Command 'apt-get update'
        Invoke-PrivilegedShell -Sudo $sudo -Command 'DEBIAN_FRONTEND=noninteractive apt-get install -y 1password-cli'
        return
    }

    if ($dnf) {
        Write-Warning "The 1Password CLI is not installed. Adding 1Password's yum repository and installing 1password-cli."

        Invoke-PrivilegedShell -Sudo $sudo -Command 'rpm --import https://downloads.1password.com/linux/keys/1password.asc'

        $repo = @'
[1password]
name=1Password Stable Channel
baseurl=https://downloads.1password.com/linux/rpm/stable/$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://downloads.1password.com/linux/keys/1password.asc
'@
        # Written through a quoted heredoc so $basearch reaches the file
        # literally - yum expands it, and a shell expanding it first would
        # produce an empty path.
        Invoke-PrivilegedShell -Sudo $sudo -Command (
            "cat > /etc/yum.repos.d/1password.repo <<'REPOEOF'`n${repo}`nREPOEOF"
        )

        Invoke-PrivilegedShell -Sudo $sudo -Command "$($dnf.Name) install -y 1password-cli"
        return
    }

    throw 'Neither apt-get nor dnf/yum was found, so the 1Password CLI cannot be installed automatically. See https://developer.1password.com/docs/cli/get-started/.'
}
