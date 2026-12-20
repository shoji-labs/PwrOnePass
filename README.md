# PwrOnePass

Reads 1Password secret references through the `op` CLI and caches them, so a
biometric unlock is paid **once per machine** instead of once per call.

**Documentation:** [shoji-labs.github.io/docs/pwronepass](https://shoji-labs.github.io/docs/pwronepass/). `Get-Help <command> -Online` opens a command's page.

Extracted from PwrImmich, which had grown its own copy of this. A module that
needs a credential persists the `op://` **reference** in its config and calls
`Get-OnePassSecret` - so no module stores a secret, and they share one cache
and one set of failure messages.

## Use

```powershell
Get-OnePassSecret 'op://Private/immich-api/API_KEY'
Get-OnePassSecret -Vault HomeOps -Item pangolin-api -Field API_KEY
Get-OnePassSecret $ref -AsSecureString
```

## Caching

| Level | Where | Survives |
|---|---|---|
| Session | module-scope hashtable | the shell |
| File | `~/.pwronepass/<hash>.dat`, DPAPI | new shells on the same machine, same user |

DPAPI is scoped to this user on this machine, so a copied file is useless -
which is why a cache on disk is acceptable here where plaintext would not be.
It is Windows-only; elsewhere secrets are resolved once per session.

Cache files are named from a SHA-256 of the reference, so a directory listing
reveals nothing about which vaults or items this machine has read.

## Rotation

There is no TTL, deliberately: a secret is not stale on a clock, it is stale
when it stops working. The pattern is for the caller to notice:

```powershell
try   { Invoke-RestMethod ... -Headers @{ 'x-api-key' = Get-OnePassSecret $ref } }
catch { if ($_ is 401) { Clear-OnePassSecret $ref; <retry once> } }
```

That turns a rotation into one failed request rather than a broken command.

## Over SSH and headless

The desktop app integration needs a GUI session to show the unlock prompt, so
`op read` cannot work over SSH. Set `OP_SERVICE_ACCOUNT_TOKEN` in the remote
environment instead - **service accounts cannot read personal vaults**, so the
item has to live in a shared vault. `Invoke-OpRead` adds that hint to the error
when the failure looks like a prompt problem.

`Test-OnePassSecret` reports whether a reference resolves and whether the
answer came from the cache - so a setup check can tell "works without
prompting" from "works but will prompt".

## From a Remote Desktop session

When `Get-RdpClientIp` names a machine that answers SSH and has `op`, reads run
there; on a Mac, inside its GUI session, so the unlock is that machine's Touch
ID. Otherwise the local `op` is used.

## Related

`PwrImmich` is the first consumer. Nothing here is Immich-specific.
