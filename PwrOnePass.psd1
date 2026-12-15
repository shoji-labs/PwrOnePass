#
# Module manifest for module 'PwrOnePass'
#

@{

RootModule = 'PwrOnePass.psm1'

ModuleVersion = '0.1.0'

GUID = 'a2f81c47-6d3b-4e95-9c1a-5f7b2e8d4a63'

Author = 'Shoji Labs'
CompanyName = 'Shoji Labs'
Copyright = 'Copyright (C) 2026 Shoji Labs'

Description = 'Reads 1Password secret references through the op CLI and caches them - session plus a DPAPI-encrypted file on Windows - so a biometric unlock is paid once per machine rather than once per call. Installs the CLI on demand via winget, Homebrew or 1Password''s apt/dnf repository. Modules persist the op:// reference, never the secret.'

# ConvertFrom-SecureString without -Key, used for the DPAPI file cache, and
# the rest of the module are fine on 5.1; 7.0 is the floor the other in-tree
# modules here use.
PowerShellVersion = '5.1'

FunctionsToExport = @(
    'Clear-OnePassSecret',
    'Get-OnePassSecret',
    'Install-OnePassCli',
    'Test-OnePassSecret'
)

CmdletsToExport = @()
VariablesToExport = @()
AliasesToExport = @()

FileList = 'README.md'

PrivateData = @{
    PSData = @{
        Tags = '1password','secrets','credentials','op','cli'
        ProjectUri = 'https://github.com/shoji-labs/PwrOnePass'
        LicenseUri = 'https://github.com/shoji-labs/PwrOnePass/blob/main/LICENSE'
    }
}

}
