---
name: pwronepass-secrets
description: "Read before writing code that needs a token, API key or password from 1Password, or when adding credential handling to a Pwr* module. Covers Get-OnePassSecret and the rule that a module persists the op:// reference and never the secret, the two-level cache that pays the biometric unlock once per machine, the clear-on-401 rotation pattern instead of a TTL, why op cannot prompt over SSH and what to use instead, on-demand install on Windows/macOS/Linux, and the StrictMode and service-account traps."
---

# Secrets from 1Password with PwrOnePass

`PwrOnePass` is the credential layer for every `Pwr*` module. It was extracted
from `PwrImmich`, which had grown its own `op` invocation, DPAPI cache and
cache-clearing cmdlet - none of which was Immich-specific.

See **credentials-and-secrets** for the rules that apply to any credential,
above all that a value is never echoed into chat, a commit or a URL. This skill
is about the mechanism.

## The rule: persist the reference, never the secret

A module's config file holds an `op://` reference. The secret stays in
1Password.

```powershell
# In the module's config
SecretReference = 'op://Private/immich-api/API_KEY'

# At the point of use
$key = Get-OnePassSecret -Reference $config.SecretReference
```

Why it matters beyond the obvious: a config file holding a reference is safe to
read, diff, back up and paste into a question. One holding a key is none of
those, and the difference shows up the first time someone debugs a config by
printing it.

`Connect-*` cmdlets should therefore take `-OnePasswordItem` (storing a
reference) as the default parameter set and `-ApiKey` (storing plaintext) as
the fallback for a machine without `op`.

## Addressing a secret

```powershell
Get-OnePassSecret 'op://Private/immich-api/API_KEY'
Get-OnePassSecret -Item immich-api -Field API_KEY          # vault defaults
Get-OnePassSecret -Vault HomeOps -Item pangolin-api -Field API_KEY
Get-OnePassSecret $ref -AsSecureString
```

`-Vault` defaults to `$env:MyOnePassVault`, set in `PSModules/profile.ps1`
beside `$env:GitHubEmail`. Personal secrets need only an item and field; shared
infrastructure secrets live in `HomeOps` and are named explicitly, which keeps
"mine" and "the household's" from blurring.

A malformed reference is rejected before `op` is called, so a typo fails with
the expected form rather than a CLI error.

## Caching: the unlock is paid once per machine

| Level | Where | Survives |
|---|---|---|
| Session | module-scope hashtable | the shell |
| File | `~/.pwronepass/<hash>.dat`, DPAPI | new shells, same user and machine |

DPAPI is scoped to this user on this machine, so a copied file is useless -
which is why a cache on disk is acceptable here where plaintext would not be.
It is Windows-only; elsewhere secrets resolve once per session.

Cache file names are a SHA-256 of the reference, so a directory listing of the
cache reveals nothing about which vaults or items a machine has read.

**The thing being avoided is a biometric prompt, not milliseconds.** Resolve
once per cmdlet call and reuse the header - never once per item in a loop.

## Rotation: clear on 401, never a TTL

A secret is not stale on a clock; it is stale when it stops working. So there
is no expiry. The consuming module notices and reacts:

```powershell
try {
    $response = Invoke-RestMethod @callParams
}
catch {
    if ((Test-Unauthorized $_) -and -not $retried) {
        Clear-OnePassSecret -Reference $ref -Confirm:$false
        $headers = @{ 'x-api-key' = Get-OnePassSecret -Reference $ref -Force }
        $retried = $true
        continue
    }
    throw
}
```

Two details that matter:

- **Only a 401 invalidates.** A network blip must not discard a good cached
  key and trigger an unlock prompt, so match the status code rather than
  catching everything.
- **Retry once.** A persistently rejected key must fail, not loop against the
  API.

## Over SSH and headless, op cannot prompt

The desktop app integration needs a GUI session to show the unlock, so
`op read` cannot work over SSH - it fails or hangs waiting for something that
will never appear.

Use a **service account token** instead: set `OP_SERVICE_ACCOUNT_TOKEN` in the
remote environment. The catch that wastes an hour if you miss it:

> **Service accounts cannot read personal vaults.** A secret that needs to be
> reachable headlessly has to live in a shared vault such as `HomeOps`, not in
> `Private`.

Not solutions, despite the name: the **1Password SSH agent** serves SSH
authentication keys to your SSH client and does nothing for `op read` on the
far side, and agent forwarding likewise only carries key auth.

`Test-OnePassSecret` reports whether a reference resolves *and* whether the
answer came from the cache - so a setup check can distinguish "works without
prompting" from "works but will prompt".

## From a Remote Desktop session, reads run on the RDP client

When `Get-RdpClientIp` is available and names a machine that answers SSH in
batch mode and has `op`, `Invoke-OpRead` runs `op read` there instead of
locally. On a Mac it runs as a launchd job in the GUI session, so the 1Password
app shows its Touch ID prompt on the machine in front of you; the job's files
are created with umask 077 and removed. The probe runs once per session
(`$script:OnePassRemote`). No RDP client, no SSH, or no `op` there falls back
to the local `op`. A reachable client whose `op` fails (prompt dismissed, item
not found) throws instead of falling back. The SSH user and keys come from the
normal SSH config; host keys are `accept-new`.

On the Mac, grant `op` Full Disk Access (System Settings → Privacy & Security),
or macOS asks "op would like to access data from other apps" before every
1Password prompt.

## The CLI installs itself

`Get-OnePassSecret` calls `Install-OnePassCli` when `op` is missing, so a fresh
machine needs no setup step:

| Platform | Route |
|---|---|
| Windows | `winget install AgileBits.1Password.CLI` |
| macOS | `brew install --cask 1password-cli` |
| Linux | 1Password's own apt or dnf repository, needs root or `sudo -n` |

A repository rather than a tarball unpacked into a home directory, because that
would never be updated again - and `op` holds the keys to everything else.

**After installing, PATH must be refreshed in-process.** A package manager
updates the environment for *future* processes, so without that the install
succeeds and `op` is still "not found" until the shell restarts, which reads as
a failed install. `Update-OnePassPath` re-reads PATH from the registry on
Windows and probes the known bin directories elsewhere.

## Traps found the hard way

- **`Set-StrictMode -Version Latest` throws on an unassigned module
  variable - even testing it for `$null`.** A lazily-initialised
  `$script:Cache` surfaced as "The variable '$script:OnePassSessionCache'
  cannot be retrieved because it has not been set", from inside a `try/catch`
  that then reported it as *1Password being unavailable*. Initialise module
  state in the `.psm1` at load time, not on first use.
- **`op`'s stderr is the actionable part.** "authorization prompt dismissed",
  "isn't an item in the vault", the service-account message - surface it.
  Stderr is diagnostic, not secret; the secret is stdout and must not be
  logged.
- **`Get-Command op` needs `-CommandType Application`.** Without it an alias or
  function named `op` resolves and then fails on invocation.
- **winget's exit code lies.** "Already installed" and other benign outcomes
  return non-zero, so judge an install by whether `op` is reachable afterwards,
  not by the exit code.
- **Search items by title *and* username.** An account's login is often titled by
  the service ("AppleConnect"), with the account name only in the username, which
  `op item list --format json` returns as `additional_information`. A title-only
  search reported a service account's credentials as missing when they were in the
  vault (2026-12-09). Match `"$($_.title) $($_.additional_information)"`, and inspect
  an item's fields by label (`op item get <id> --format json`, `.fields.label`)
  without `--reveal`.

## Related

**credentials-and-secrets** for the never-echo rules and where personal
passwords live. **pwr-module-extension** for adding a new module that needs
this. `PwrImmich` is the reference consumer - its `ImmichConfig.ps1` shows the
reference-plus-401-retry shape end to end.
