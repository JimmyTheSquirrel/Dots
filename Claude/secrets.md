# Secrets Management — sops-nix

**Module:** `Modules/Core/sops.nix`
**Flake input:** `sops-nix`

Uses **sops-nix** with age keys. Secrets decrypted at system activation, available at `/run/secrets/`.

## Files

- `.sops.yaml` — **at the repo ROOT** (not in `Secrets/`) — age public keys and path rules
- `Secrets/secrets.yaml` — encrypted secrets, rock's machines (safe to commit)
- `Secrets/kit-kat.yaml` — Elektra's machine only, its own recipients (see below)
- `Secrets/phone-apps.yaml` — `signing-key`, the key that signs the two Android apps on Asgard (`Claude/phone-apps.md`). A file of its own only because it was created where `secrets.yaml` couldn't be opened (a cloud session, with no private age key: sops can CREATE a file from the public keys, not edit one). Same recipients as `secrets.yaml` (the catch-all rule). ⛔ Never rotate it casually: Android only installs an update signed by the same key, so a new key means uninstalling both apps
- `Secrets/logins.yaml` — logins to other people's sites, for rock to fill in: the shops of the free games claimer, opensubtitles.com (2026-12-29, `sops Secrets/logins.yaml`). An empty one is skipped. A file of its own for the same reason as `phone-apps.yaml`, and same recipients. Each module that uses one declares it with `sopsFile`; only Asgard reads it. ⚠️ Claude never needs to open it
- `Secrets/music.yaml` — `kit-kat`, the password Kit-Kat's music login starts with (2026-12-30, `Claude/music.md`). Filled in already; a file of its own so it couldn't collide with rock filling in `logins.yaml`
- `Modules/Core/sops.nix` — sops-nix module config

## Key Locations

- PC key: `~/.config/sops/age/keys.txt`
- Apollo's own (`&apollo`): `/nix/keys/age-keys.txt` on the stick, and the copy `apollo-install`
  keeps on Sisyphus, `~/.local/share/apollo/Apollo/keys/age-keys.txt`

## ⭐ The off-machine backup — `Apollo Data/keys/age-keys.txt.age`

The three copies of a key that opens `secrets.yaml` are not three places: two of
them (`~/.config/sops/age/keys.txt` and `~/.local/share/apollo/Apollo/keys/`) are
on **the same disk**, so a Sisyphus wipe leaves exactly one — `/nix/keys/age-keys.txt`
on the stick, which is on **ext4**, root-owned and mode 0600, so Windows and macOS
cannot read it at all and Linux needs root. Recoverable, but not from a borrowed
laptop.

So the stick's **Storage** partition (`Apollo Data`, exFAT, mounts on anything)
carries a fourth copy, made 2026-12-28:

```
Apollo Data/
  README-recovery.txt        the whole recovery procedure, written for someone with nothing
  keys/
    age-keys.txt.age         BOTH private keys, passphrase-encrypted with `age -p`
    PUBLIC-KEYS.txt          the two public halves, so you can tell which is which
```

- **Both** keys are in the one file, not just Apollo's, so that dropping one from
  `.sops.yaml` and running `sops updatekeys` later cannot strand the backup.
- ⚠️ **Passphrase-encrypted on purpose.** Storage has no permissions and automounts
  on any machine — a plain key there would hand `tailscale-api-key` (admin),
  `mullvad-wg-private-key`, `cloudflare-tunnel`, `eclipse-ssh-key` and the Android
  `signing-key` to anyone who picks the stick up. The passphrase is **written down
  nowhere**; forget it and this copy is scrap.
- ⚠️ **Nothing writes it automatically** — rock's call, 2026-12-28. `age -p` needs a
  terminal for the passphrase, which `apollo-install` doesn't have when the noctalia
  panel drives it. To refresh it, from `~/Dots`:
  ```bash
  cat ~/.config/sops/age/keys.txt ~/.local/share/apollo/Apollo/keys/age-keys.txt \
    | age -p -o "/run/media/rock/Apollo Data/keys/age-keys.txt.age"
  ```
  No temp file: `age` reads the passphrase from `/dev/tty`, so piping the keys in
  on stdin is safe and nothing plaintext ever touches a disk.
- ⚠️ **`apollo-install --wipe` erases Storage too**, so the copy must be remade after
  any wipe. `--update` (the default when Apollo is already on the stick) leaves it
  alone. The `keys/` folder on `/nix` is separately preserved across a wipe by
  `apollo-install` itself.
- The encrypted *files* were never the risk — `Secrets/*.yaml` are committed and
  pushed to `origin` (GitHub) and `asgard`. Only the key was a single point of
  failure.

**Elektra's `&kitkat` identity is deliberately not in the backup.** It is derived
from her machine's ssh host key, it only opens `kit-kat.yaml`, and either key above
opens that file anyway. The host key itself lives outside the repo at
`~/.local/share/apollo/Elektra/etc/ssh/ssh_host_ed25519_key` and is **not backed up**
— losing it means adding a new recipient and `sops updatekeys`, a nuisance rather
than a disaster.

## Adding a Secret

1. Edit encrypted file: `sops Secrets/secrets.yaml`
2. Add: `my-api-key: "the-actual-key"`
3. Save and exit (auto re-encrypts)
4. Reference in `sops.nix`:
   ```nix
   sops.secrets.my-api-key = { };
   ```
5. Available at `/run/secrets/my-api-key` after rebuild

**Editor:** `EDITOR` is `codium --wait` wherever `Modules/Apps/vscodium.nix` is imported
(Sisyphus, Elektra), so sops opens VSCodium there. Everywhere else it falls back to
`zsh.nix`'s `lib.mkDefault "nano"`. Asgard edits secrets in nano.

## Useful Commands

```bash
sops Secrets/secrets.yaml             # Edit (decrypts in editor, re-encrypts on save)
sops updatekeys Secrets/secrets.yaml  # Rotate keys (after adding new key to .sops.yaml)
sops -d Secrets/secrets.yaml          # View decrypted (read-only)
sops set Secrets/secrets.yaml '["my-key"]' '"value"'   # Replace one value, no editor
```

⚠️ Use `sops set`, **not** `sops --set` — the flag form mangles `$`.

⚠️ **`.sops.yaml` must live at the repo root.** sops resolves `path_regex` relative to the
directory holding `.sops.yaml`, so while it sat at `Secrets/.sops.yaml` the path it tested was
just `secrets.yaml` — and a rule mentioning `Secrets/` could never match. That, not letter case,
is why creating a new encrypted file always failed with "no matching creation rules".
Moved to the root 2026-10-02 and both rules verified working.

Two earlier attempts at this that did NOT fix it, for the record:
- `secrets/` -> `[Ss]ecrets/` (2026-09-19) — right instinct, wrong cause; the prefix was being
  stripped entirely, so neither spelling could match.
- leaving the bracket unquoted — `path_regex: [Ss]ecrets/...` is a YAML **flow sequence**, so the
  config failed to load outright (`did not find expected key`), which is strictly worse than the
  bug it was meant to fix. Both regexes are now single-quoted.

Editing an existing file always worked regardless, because sops reads recipients from that
file's own metadata and never consults `.sops.yaml` — which is why this hid for so long.

Also: never `git diff` a sops file — the output is noise.

## ⚠ Two secrets that are deliberately NOT system secrets — `wifi-ssid` / `wifi-password`

The house Wi-Fi credentials live in `Secrets/secrets.yaml` but are **not** declared in
`Modules/Core/sops.nix`, so they never appear under `/run/secrets` on an installed machine.
Apollo declares them for itself (`Hosts/Apollo/system.nix`): the rescue stick has to get online
in the house, and it already carries a key that opens this file. The only other consumer is `Resources/ESPHome/flash.sh`, which reads them on the *workstation* when
building bulb firmware:

```bash
sops -d --extract '["wifi-ssid"]' Secrets/secrets.yaml
```

They are here because an ESPHome OTA replaces the whole image, so the firmware must carry
its own Wi-Fi credentials — Athom's stock config carries none, and a bulb that comes back
without Wi-Fi needs a USB-serial flash to recover.

⚠ **The compiled binary contains the password in clear.** `flash.sh` therefore writes
`secrets.yaml` and builds inside a `mktemp -d` with mode 700 and deletes it on exit
(trap), and nothing it produces is ever written into the repo. Don't "tidy" that build
into the working tree, and don't add these two to `sops.secrets` to make them "consistent"
— that would put the house Wi-Fi password on every host's filesystem to serve a script
that runs on one.

## Path Fix

`defaultSopsFile` is a path **relative to the module file**. The module now lives at
`Modules/Core/sops.nix`, so it is `../../Secrets/secrets.yaml`. If the module moves, the
path must move with it. One `../` too many resolves outside the flake source
(`/nix/store/Secrets`) and breaks pure evaluation.

## rock's login password

`Modules/Core/sops.nix` wires `users.users.<activeUser>.hashedPasswordFile` to the
`user-password-hash` secret (`neededForUsers`), on every host that imports `sops`
(Sisyphus, Asgard). With `users.mutableUsers` at its default (`true`),
nixpkgs' `update-users-groups.pl` applies that hash **only when the account is
created**:

- On an existing machine nothing changes. The current `/etc/shadow` hash is kept,
  `passwd` still works and survives rebuilds, and editing the secret does **not**
  change an existing password.
- On a fresh install the account is born with the secret's password instead of a
  locked one. That needs the age key in place at first activation; without it the
  file does not exist and the account gets no password.

A host must not also set `initialPassword`/`password`. nixpkgs warns at eval time
when a user has more than one password option. `hashedPasswordFile` wins the
precedence either way.

## Per-machine secrets (Elektra)

sops encrypts a **whole file to every recipient**, so adding a machine as a recipient
of `Secrets/secrets.yaml` gives it everything in there — including
`mullvad-wg-private-key`, `cloudflare-tunnel`, `eclipse-ssh-key`, `anthropic-api-key`
and `tailscale-api-key` (an **admin** key that can rewrite tailnet ACLs and mint auth
keys). So another person's machine gets its own file:

- `Secrets/kit-kat.yaml` — holds only `user-password-hash`.
- `.sops.yaml` has a **separate creation rule for it, listed FIRST**. sops uses the
  first matching rule, so the `[Ss]ecrets/.*\.yaml$` catch-all would otherwise
  swallow it and encrypt it without her key.
- `Modules/Core/sops.nix` defines a second module, `sops-kitkat`, pointing at that file.
  Both modules import one shared `sopsCommon` (the sops-nix module + the `sops`/`age`
  CLI). Only the file, the key source and the secrets differ.

Her identity is **derived from the machine's ssh host key**, not a hand-copied age key:

```bash
ssh-to-age -i /etc/ssh/ssh_host_ed25519_key.pub     # → the &kitkat age recipient
```

with `sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ]` on her host. Pair
that with `nixos-anywhere --extra-files` planting a **pre-generated** host key during
the install and sops decrypts on the very first activation — no copying a key by
hand, no install-then-reinstall. See `Claude/elektra.md`.

`Modules/Core/sops.nix`'s original module still uses the old pattern
(`age.keyFile = /home/<user>/.config/sops/age/keys.txt`, one shared key copied to every
machine by hand). The ssh-host-key approach above is the better one; rock's hosts have
not been migrated to it.

⚠️ Never put the age **private** key in an ISO or any other world-readable store path.
It decrypts everything in `secrets.yaml`. Apollo's is a file on the stick, outside the store and
mode 0600, put there by `apollo-install` (`Claude/deploy.md`).
