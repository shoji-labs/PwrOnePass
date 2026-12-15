# The cache behind Get-OnePassSecret.
#
# Two levels, because the cost being avoided is a biometric prompt rather than
# a few milliseconds:
#
#   session   a hashtable in module scope, so repeated calls in one shell
#             resolve once.
#   file      DPAPI-encrypted under ~/.pwronepass, so a new shell on the same
#             machine does not prompt again.
#
# DPAPI is scoped to this user on this machine - the file is useless if copied
# elsewhere, which is the whole reason a cache on disk is acceptable here where
# plaintext would not be. It is Windows-only; everywhere else there is no file
# cache and secrets are resolved once per session, because the alternatives are
# a plaintext file (worse than prompting) or a key-derivation scheme with
# nowhere safe to keep the key.

function Get-OnePassCacheDirectory {
    [CmdletBinding()]
    param()

    $dir = Join-Path $HOME '.pwronepass'
    if (-not (Test-Path $dir)) {
        Write-Verbose "Creating cache directory '$dir'."
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        if ($IsLinux -or $IsMacOS) { & chmod 700 $dir }
    }
    $dir
}

function Get-OnePassCacheFile {
    <#
    .SYNOPSIS
    The cache file for one secret reference.

    .DESCRIPTION
    Named from a SHA-256 of the reference, so the vault, item and field never
    appear in a file name - a directory listing of the cache reveals nothing
    about which secrets this machine has read.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Reference
    )

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Reference))
    }
    finally {
        $sha.Dispose()
    }
    $name = ([BitConverter]::ToString($bytes) -replace '-', '').Substring(0, 32).ToLowerInvariant()

    Join-Path (Get-OnePassCacheDirectory) "$name.dat"
}

function Test-OnePassFileCacheSupported {
    [CmdletBinding()]
    param()

    # PS 5.1 is Windows-only, so the absence of $IsWindows means Windows.
    if ($PSVersionTable.PSVersion.Major -lt 6) { return $true }
    return [bool]$IsWindows
}

function Read-OnePassCachedSecret {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Reference
    )

    if ($script:OnePassSessionCache.ContainsKey($Reference)) {
        Write-Verbose 'Resolved from the session cache.'
        return $script:OnePassSessionCache[$Reference]
    }

    if (-not (Test-OnePassFileCacheSupported)) {
        Write-Verbose 'No file cache on this platform (DPAPI is Windows-only).'
        return $null
    }

    $path = Get-OnePassCacheFile -Reference $Reference
    if (-not (Test-Path $path)) { return $null }

    try {
        $secure = Get-Content -LiteralPath $path -Raw | ConvertTo-SecureString
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR(
            [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
        Write-Verbose "Resolved from the file cache '$path'."
        $script:OnePassSessionCache[$Reference] = $plain
        return $plain
    }
    catch {
        # A cache written by another user or machine cannot be decrypted, and
        # that is not worth failing on - fall through and resolve again.
        Write-Verbose "Ignoring an unreadable cache entry: $($_.Exception.Message)"
        return $null
    }
}

function Write-OnePassCachedSecret {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Reference,
        [Parameter(Mandatory)][string]$Secret
    )

    $script:OnePassSessionCache[$Reference] = $Secret

    if (-not (Test-OnePassFileCacheSupported)) {
        Write-Verbose 'Session cache only; no file cache on this platform.'
        return
    }

    $path = Get-OnePassCacheFile -Reference $Reference
    try {
        $secure = ConvertTo-SecureString -String $Secret -AsPlainText -Force
        ConvertFrom-SecureString -SecureString $secure | Set-Content -NoNewline -LiteralPath $path
        Write-Verbose "Cached to '$path' (DPAPI, this user on this machine)."
    }
    catch {
        Write-Warning "Could not write the cache, continuing without it: $($_.Exception.Message)"
    }
}

function Remove-OnePassCachedSecret {
    [CmdletBinding()]
    param(
        [string]$Reference
    )

    if ($Reference) {
        $script:OnePassSessionCache.Remove($Reference) | Out-Null
        if (Test-OnePassFileCacheSupported) {
            $path = Get-OnePassCacheFile -Reference $Reference
            if (Test-Path $path) {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
                Write-Verbose "Removed '$path'."
            }
        }
        return
    }

    $script:OnePassSessionCache = @{}
    if (Test-OnePassFileCacheSupported) {
        $dir = Join-Path $HOME '.pwronepass'
        if (Test-Path $dir) {
            Get-ChildItem -LiteralPath $dir -Filter '*.dat' -ErrorAction SilentlyContinue |
                Remove-Item -Force -ErrorAction SilentlyContinue
            Write-Verbose "Cleared every cache entry in '$dir'."
        }
    }
}
