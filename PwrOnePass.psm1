<#
.SYNOPSIS
    1Password secret references, read through the op CLI and cached so the
    unlock is paid once per machine rather than once per call.

.DESCRIPTION
    Extracted from PwrImmich, which had grown its own copy of this. Any module
    needing a credential should persist the op:// REFERENCE in its config and
    call Get-OnePassSecret, so no module stores a secret and they all share one
    cache and one set of failure messages.
#>
Set-StrictMode -Version Latest

# Initialised here, not lazily in the cache functions. Under StrictMode even
# testing an unassigned module variable for $null throws, which surfaced as
# "The variable '$script:OnePassSessionCache' cannot be retrieved because it has
# not been set" from inside a try/catch that then reported it as 1Password
# being unavailable.
$script:OnePassSessionCache = @{}

# The remote machine op runs on, probed once per session: $null until probed,
# then a host object or $false when there is none or it cannot run op.
$script:OnePassRemote = $null

foreach ($file in (Get-ChildItem (Join-Path $PSScriptRoot 'Private'), (Join-Path $PSScriptRoot 'Public') -Filter *.ps1 -ErrorAction Stop)) {
    . $file.FullName
}

Export-ModuleMember -Function (Get-ChildItem (Join-Path $PSScriptRoot 'Public') -Filter *.ps1).BaseName
