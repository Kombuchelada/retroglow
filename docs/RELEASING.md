# Releasing Retroglow

A release is a `v<version>` tag. Pushing one runs
[the release workflow](../.github/workflows/release.yml), which builds the notarized Mac
app, the Windows folder and the Linux packages, publishes them as one GitHub release, opens
the Homebrew cask pull request and has the Linux package repositories rebuilt.

## Steps

1. Set the version in `engine/Cargo.toml`, the one place it is written, and run
   `(cd engine && cargo check)` so `Cargo.lock` follows. The Mac app, the Windows app and the
   Linux packages all read it from there.
2. In `CHANGELOG.md`, give the version its section: `## [<version>] - <date>`. The
   release's notes are that section.
3. Merge that to `main`, with CI green.
4. Try the release without publishing: `gh workflow run release.yml`. It builds everything
   unsigned and shows the notes in the run's summary.
5. Tag and push: `git tag v<version> && git push origin v<version>`.
6. When the workflow finishes, merge the pull request it opened on
   [Kombuchelada/homebrew-tap](https://github.com/Kombuchelada/homebrew-tap), and check that
   [Kombuchelada/packages](https://github.com/Kombuchelada/packages/actions) published.

## Secrets

The workflow stops at its first step, naming what is missing, unless the repository has all
of these. `scripts/check-release-secrets.sh` is that check.

| Secret | What it is |
| --- | --- |
| `DEVELOPER_ID_APPLICATION_P12` | The Developer ID Application certificate with its private key, exported from Keychain Access as a `.p12`, base64-encoded |
| `DEVELOPER_ID_APPLICATION_PASSWORD` | The password that `.p12` was exported with |
| `NOTARY_KEY_P8` | An App Store Connect API key (`AuthKey_<key ID>.p8`) with the Developer role, for notarization |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER` | The Issuer ID shown above the keys in App Store Connect |
| `HOMEBREW_TAP_TOKEN` | A fine-grained token with Contents and Pull requests (read and write) on `Kombuchelada/homebrew-tap` |
| `PACKAGES_REPO_TOKEN` | A fine-grained token with Actions (read and write) on `Kombuchelada/packages` |

They are the same values Glowbar's release uses, without the installer certificate. GitHub
doesn't let a secret be read back or copied between repositories, so they are set again
here. `scripts/setup-release-secrets.sh`, run on the Mac that holds the certificate, asks
for each one in turn and stores it; a step can be skipped to keep what is already set.

## What a release holds

| File | For |
| --- | --- |
| `Retroglow-<version>.zip` | macOS: the notarized app. The Homebrew cask installs this |
| `Retroglow-<version>-x64.zip` | Windows: a folder that runs as it is. Not signed |
| `retroglow_<version>-1_<arch>.deb`, `retroglow-<version>-1.<arch>.rpm`, `retroglow-<version>-1-<arch>.pkg.tar.zst` | Linux, x86-64 and 64-bit ARM. Unsigned here: [Kombuchelada/packages](https://github.com/Kombuchelada/packages) signs them as it puts them in the apt, dnf and pacman repositories |

The Homebrew cask is kept in this repository, at
[packaging/homebrew/retroglow.rb](../packaging/homebrew/retroglow.rb). The workflow fills in
the version and the checksum of the zip and puts the result on the tap, so a change to the
cask is made here.

## Not yet part of a release

- **Microsoft Store.** The package is built and waits for an identity. `scripts/windows-app.ps1
  -Store` makes `Retroglow-<version>-x64.msix`, unsigned because the Store signs what it is
  sent. CI builds it on every push, and a release run keeps it as the artifact
  `microsoft-store-package`. In it the engine is also `retroglow-helper.exe`, which a startup
  task runs at sign-in when the window's checkbox has turned the task on.
  `scripts/windows-vm-try-store.sh <CI run id>` registers the package in a Windows guest and
  works that checkbox. What is left is the maintainer's, in
  [Partner Center](https://partner.microsoft.com/dashboard):
  1. Open a developer account and reserve the name "Retroglow".
  2. Copy the three values under Product identity into
     [windows/App/Store/Package.appxmanifest](../windows/App/Store/Package.appxmanifest):
     `Identity Name`, `Identity Publisher` and `PublisherDisplayName`. The ones there now are
     stand-ins, and the Store turns away a package that doesn't match.
  3. Start a submission and upload the `.msix` from a release run. The listing wants a
     description, pictures (`docs/images/windows-window.png` is the window) and a privacy
     page, which is <https://kombuchelada.github.io/retroglow/privacy/>. The package asks
     for `runFullTrust`, as every desktop program in the Store does, and the submission asks
     why: it is a desktop program that talks to a USB mouse.
  4. When the Store version is out, say on the privacy page that its settings are in the
     package's own storage, not `%APPDATA%\Retroglow`, and add the Store to the README.

  Not yet done: a run of the Windows App Certification Kit, which the Store runs on its side
  too, and a package for ARM (`-Arch arm64` builds one; nothing has run it).
- **winget.** A release run writes the manifest for
  [microsoft/winget-pkgs](https://github.com/microsoft/winget-pkgs) from
  [packaging/winget](../packaging/winget) and keeps it as the artifact `winget-manifest`;
  `scripts/winget-manifest.sh` is what fills it in. Nothing sends it. It describes the
  release's zip as a portable program, which has costs to weigh first: no Start menu entry
  (it is started as `retroglow` from a terminal), nothing signed, and the login helper's
  registry entry is left behind by `winget uninstall`. Once Retroglow is in the Microsoft
  Store, `winget install Retroglow --source msstore` works with no manifest at all, and is
  the better way in. To send the manifest anyway: after the release is public, copy the
  artifact's `manifests` folder into a fork of winget-pkgs and open a pull request there,
  which asks its author to sign Microsoft's contributor agreement.
- **Mac App Store.** The Mac app is sandboxed with the Store in mind. A Store build needs an
  App Store Connect record, a provisioning profile and the Store's own signing certificate.
