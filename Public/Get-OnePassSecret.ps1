function Get-OnePassSecret {
    <#
    .SYNOPSIS
    Read a secret from 1Password, caching it so the unlock is paid once.

    .DESCRIPTION
    Resolves an op:// secret reference through the 1Password CLI and returns it
    as a string. The result is cached in this session and, on Windows, in a
    DPAPI-encrypted file under ~/.pwronepass - so a biometric unlock happens
    once per machine rather than once per call.

    The cache is keyed by a hash of the reference, so the vault, item and field
    never appear in a file name.

    A caller that gets a 401 or similar from the service the secret
    authenticates against should call Clear-OnePassSecret for that reference
    and ask again, which handles a rotated secret in one failed request. That
    is the pattern rather than a TTL: a secret is not stale on a clock, it is
    stale when it stops working.

    NOTHING HERE WRITES A SECRET ANYWHERE ELSE. The reference is the thing
    worth persisting in config; the secret stays in 1Password and in the
    encrypted cache.

    .PARAMETER Reference
    An op:// reference, as 1Password addresses secrets:
    op://<vault>/<item>/<field>.

    .PARAMETER Vault
    With -Item and -Field, builds the reference instead of passing one.

    Defaults to $env:MyOnePassVault, set in PSModules/profile.ps1 alongside
    $env:GitHubEmail - so personal secrets need only an item and field. Shared
    infrastructure secrets live in another vault and are named explicitly,
    which keeps "mine" and "the household's" from blurring.

    .PARAMETER Item
    Item title or id.

    .PARAMETER Field
    Field label. Defaults to 'password'.

    .PARAMETER Force
    Bypass the cache and read from 1Password again, refreshing the cache.

    .PARAMETER AsSecureString
    Return a SecureString instead of a plain string.

    .EXAMPLE
    Get-OnePassSecret 'op://Private/immich-api/API_KEY'

    .EXAMPLE
    # Vault defaults to $env:MyOnePassVault
    Get-OnePassSecret -Item immich-api -Field API_KEY

    .EXAMPLE
    # A shared vault, named explicitly
    Get-OnePassSecret -Vault HomeOps -Item pangolin-api -Field API_KEY

    .EXAMPLE
    # After rotating the secret
    Clear-OnePassSecret 'op://Private/immich-api/API_KEY'
    Get-OnePassSecret 'op://Private/immich-api/API_KEY'

    .LINK
    https://shoji-labs.github.io/docs/pwronepass/get-onepasssecret
    #>
    [CmdletBinding(DefaultParameterSetName = 'Reference', HelpUri = 'https://shoji-labs.github.io/docs/pwronepass/get-onepasssecret')]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Reference', ValueFromPipeline)]
        [ValidateNotNullOrEmpty()]
        [string]$Reference,

        [Parameter(ParameterSetName = 'Parts')]
        [ValidateNotNullOrEmpty()]
        [string]$Vault = $env:MyOnePassVault,

        [Parameter(Mandatory, ParameterSetName = 'Parts')]
        [ValidateNotNullOrEmpty()]
        [string]$Item,

        [Parameter(ParameterSetName = 'Parts')]
        [ValidateNotNullOrEmpty()]
        [string]$Field = 'password',

        [switch]$Force,

        [switch]$AsSecureString
    )

    process {
        if ($PSCmdlet.ParameterSetName -eq 'Parts') {
            if (-not $Vault) {
                throw 'No -Vault given and $env:MyOnePassVault is not set. Set it in PSModules/profile.ps1, or pass -Vault.'
            }
            $Reference = "op://${Vault}/${Item}/${Field}"
            Write-Verbose "Built reference '$Reference'."
        }

        if ($Reference -notmatch '^op://[^/]+/[^/]+/.+$') {
            throw "'$Reference' is not an op:// reference. The form is op://<vault>/<item>/<field>."
        }

        $secret = $null
        if ($Force) {
            Write-Verbose 'Bypassing the cache.'
            Remove-OnePassCachedSecret -Reference $Reference
        }
        else {
            $secret = Read-OnePassCachedSecret -Reference $Reference
        }

        if (-not $secret) {
            $secret = Invoke-OpRead -Reference $Reference
            Write-OnePassCachedSecret -Reference $Reference -Secret $secret
        }

        if ($AsSecureString) {
            return (ConvertTo-SecureString -String $secret -AsPlainText -Force)
        }
        $secret
    }
}
