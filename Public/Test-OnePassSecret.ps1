function Test-OnePassSecret {
    <#
    .SYNOPSIS
    Whether a 1Password reference can be read, without returning the secret.

    .DESCRIPTION
    For a module's own connectivity check: confirms the CLI is present and the
    reference resolves, and reports whether the answer came from the cache -
    so a caller can tell "this works without prompting" from "this works but
    will prompt".

    Returns an object rather than a bare boolean, because the interesting part
    is usually WHY it failed.

    .PARAMETER Reference
    An op:// reference.

    .EXAMPLE
    Test-OnePassSecret 'op://Private/immich-api/API_KEY'

    .EXAMPLE
    if ((Test-OnePassSecret $ref).Available) { ... }

    .LINK
    https://shoji-labs.github.io/docs/pwronepass/test-onepasssecret
    #>
    [CmdletBinding(HelpUri = 'https://shoji-labs.github.io/docs/pwronepass/test-onepasssecret')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline)]
        [ValidateNotNullOrEmpty()]
        [string]$Reference
    )

    process {
        $cached = $false
        try {
            $cached = [bool](Read-OnePassCachedSecret -Reference $Reference)
        }
        catch {
            $cached = $false
        }

        $available = $false
        $reason = $null
        try {
            # Deliberately through the public path so the cache is populated as
            # a side effect - a successful test leaves the next real call
            # prompt-free.
            $null = Get-OnePassSecret -Reference $Reference
            $available = $true
        }
        catch {
            $reason = $_.Exception.Message
        }

        [pscustomobject]@{
            PSTypeName = 'PwrOnePass.SecretTest'
            Reference  = $Reference
            Available  = $available
            FromCache  = $cached
            CliPresent = [bool](Get-Command 'op' -CommandType Application -ErrorAction Ignore)
            Reason     = $reason
        }
    }
}
