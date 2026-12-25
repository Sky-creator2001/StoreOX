# StoreOX activation

StoreOX is sold with a product key. A new installation asks for the key before
anything else: until it is activated, the till, the catalogue and the reports
cannot be opened.

- **Brand:** Aventech
- **CEO:** Gagandeep Singh
- **Contact:** 8360717294

## The product key

A key reads `STOX-ABCDE-FGHJK-LMNPQ-RSTUV`: the fixed prefix `STOX` and twenty
characters from an alphabet that leaves out `I`, `O`, `0` and `1`, so keys can
be read out over the phone without being misheard. The last character is a
check character over the rest, so a mistyped key is caught immediately, before
StoreOX compares it with anything.

Five keys were issued for StoreOX v1. They live in
`licenses/storeox-keys-v1.txt`, which **is not in version control** —
`licenses/` is listed in `.gitignore`. Keep that file off shared drives and
out of email.

### Issuing more keys

```sh
dart run tool/generate_license_keys.dart --count 5 --out licenses/storeox-keys-v2.txt
```

The tool prints five `_digestN` constants. Paste them into
`issuedKeyDigests` in `lib/core/licensing/license_key.dart` and rebuild. Old
keys stop working the moment their digests are removed, so keep the digests of
keys already in the field.

## What the application carries

The application never contains a product key. It contains only the
HMAC-SHA256 **digest** of each issued key. A digest cannot be turned back into
a key, so reading the strings of `StoreOX.exe` gives nobody a working key.
`test/license_key_test.dart` fails if a full-length key ever appears in the
source.

## How a licence is tied to one computer

When a key is accepted, StoreOX reads two identifiers that belong to the
computer rather than to the StoreOX installation:

| Platform | Identifiers |
|---|---|
| Windows | `HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid`, and the serial number of the system volume |
| macOS | `IOPlatformUUID` and `IOPlatformSerialNumber` from `ioreg` |

It stores a keyed hash of each one, never the identifier itself. At every
launch it reads the identifiers again:

- **Both match** — StoreOX opens.
- **One matches** — the same computer with a part replaced. StoreOX opens and
  quietly re-binds the licence to what the machine reports now, so a disk
  swap does not lock a shop out of its own till.
- **Neither matches** — a different computer. StoreOX asks for a product key.

Copying the installed folder, the `storeox.sqlite` database or the activation
record to another computer therefore does not carry the activation with it.

### What this does and does not stop

It stops the ordinary case: an installed copy handed to another shop on a
pen drive will not run there. It cannot stop someone who patches the compiled
binary, and with no activation server StoreOX cannot know that one key has
been used on six computers — it can only make each installation
hardware-bound. Hard per-key device limits need a small activation service;
the record format already carries a key digest, so that can be added later
without reissuing keys.

## Where the activation record is kept

Not in the StoreOX database. A StoreOX backup exports every table, so an
activation kept there would travel to any computer that imported the backup
file. It is kept in two places instead:

| Platform | Primary | Second copy |
|---|---|---|
| Windows | `%APPDATA%\Aventech\StoreOX\StoreOX\.storeox-state` (hidden) | `HKCU\Software\Aventech\StoreOX`, value `InstallState` |
| macOS | `<app support>/StoreOX/.storeox-state` | `~/Library/Preferences/.in.aventech.storeox.state` |

Either copy restores the other, so deleting one does not clear the
activation. The record is written as an opaque envelope — masked bytes with a
keyed tag — so the file holds no readable text and an edited file is rejected
rather than half-read.

Deleting both copies leaves StoreOX asking for a key again **on that same
computer**, where the customer's own key still activates it.

> On Windows the application support folder is named after the `CompanyName`
> and `ProductName` in the executable's version resource. Those were
> `com.example` / `storeox` before this release and are now
> `Aventech` / `StoreOX`, so the folder holding the database and the
> activation record moved with them. Nothing needs to be migrated for a new
> installation; a machine that ran a pre-release build keeps its old data
> under `%APPDATA%\com.example\storeox\StoreOX` and should either be given
> a fresh start or have that folder copied across.

## Support tasks

### A customer cannot activate

1. Ask them to read the error on the activation screen.
   - *"not complete"* — a typo; have them read the key back group by group.
   - *"not valid for StoreOX"* — the key is well-formed but was not issued.
     Check it against `licenses/storeox-keys-v1.txt`.
   - *"could not save the activation"* — StoreOX could not write to the
     application support folder or the registry. Have them run StoreOX as the
     computer's own user, not a restricted or roaming account.

### Moving a licence to another computer

Have the customer enter the same product key on the new computer. It binds
there. If the old computer is still in use, ask them to stop using StoreOX on
it — offline, StoreOX cannot enforce that by itself.

### Reading a computer's code

The activation screen and **Settings → Licence** both show a short code for
the machine, such as `WK4Q-D9MW-XR4P`. It is a hash of the identifiers above,
so it names a computer without exposing its serial numbers. Ask for it when
you record which machine a key went to.

### Clearing an activation

`LicenseService.deactivate()` removes both copies of the record. It is not
wired to a button, so that no one clears a licence by accident.

## Where the code lives

| File | What it does |
|---|---|
| `lib/core/licensing/license_key.dart` | Key format, check character, issued digests |
| `lib/core/licensing/device_fingerprint.dart` | Reads the computer's identifiers |
| `lib/core/licensing/license_record.dart` | What is stored for an activation |
| `lib/core/licensing/license_store.dart` | The two copies and their envelope |
| `lib/core/licensing/license_service.dart` | Activation and the launch check |
| `lib/features/activation/presentation/activation_screen.dart` | The screen |
| `tool/generate_license_keys.dart` | Issues keys (never shipped) |
