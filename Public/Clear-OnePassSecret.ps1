function Clear-OnePassSecret {
    <#
    .SYNOPSIS
    Forget a cached 1Password secret, or all of them.

    .DESCRIPTION
    The next Get-OnePassSecret for that reference reads from 1Password again,
    which means one unlock.

    Two reasons to call it: the secret was rotated, so the cached copy no
    longer works; or this machine should stop holding a usable credential at
    all.

    A caller that received a 401 from the service a secret authenticates
    against should clear that one reference and ask again - that turns a
    rotation into one failed request rather than a broken command.

    .PARAMETER Reference
    The op:// reference to forget. Omit to clear every cached secret.

    .EXAMPLE
    Clear-OnePassSecret 'op://Private/immich-api/API_KEY'

    .EXAMPLE
    Clear-OnePassSecret -Verbose

    .LINK
    https://shoji-labs.github.io/docs/pwronepass/clear-onepasssecret
    #>
    [CmdletBinding(SupportsShouldProcess, HelpUri = 'https://shoji-labs.github.io/docs/pwronepass/clear-onepasssecret')]
    param(
        [Parameter(Position = 0, ValueFromPipeline)]
        [string]$Reference
    )

    process {
        $target = if ($Reference) { $Reference } else { 'every cached secret' }

        if ($PSCmdlet.ShouldProcess($target, 'Remove cached 1Password secret')) {
            Remove-OnePassCachedSecret -Reference $Reference
            Write-Verbose "Cleared $target."
        }
    }
}
