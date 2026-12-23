# S-Shot Release Guide

> English | [繁體中文](RELEASING_zh.md)

Pushing a `vX.Y.Z` tag triggers `.github/workflows/release.yml` on GitHub Actions (`macos-26`) to run tests, build a Universal (`arm64` + `x86_64`) DMG via `scripts/package-dmg.sh`, publish a GitHub Release with `SHA256SUMS.txt`, and update the Homebrew tap `hahaicanfly/homebrew-sshot` via `scripts/render-cask.sh`.

## Release Pipeline Overview

1. Validate the tag (`vX.Y.Z`) or `workflow_dispatch` inputs (`version` and `dry_run`).
2. Run `swift test` across all test targets.
3. Configure signing mode based on configured GitHub Secrets:
   - **Route B (`notarized`)**: Developer ID Application certificate + Hardened Runtime + `notarytool` + `stapler` + `spctl`.
   - **Route A (`self-signed`)**: Fixed self-signed `"S-Shot Local Signing"` certificate (free; keeps TCC Screen Recording permission across updates).
   - **Dry-run (`ad-hoc`)**: Allowed only when `workflow_dispatch` is run with `dry_run: true` and no signing secrets are set.
4. Build the Universal `S-Shot.app` (`com.sshot.app`), verify both architectures and `codesign --verify --strict`, package the `.dmg`, and compute `SHA256SUMS.txt` (recomputed after stapling in Route B).
5. Create the GitHub Release and push `sshot.rb` to `hahaicanfly/homebrew-sshot`.

## Signing Modes

| Mode | Trigger Secrets | User First-Launch Experience | TCC Permission Across Updates |
|---|---|---|---|
| **Route A (`self-signed`)** | `SSHOT_SIGNING_P12`, `SSHOT_SIGNING_P12_PASSWORD` | Once in System Settings ("Open Anyway") or `xattr` | Preserved (same certificate + `com.sshot.app`) |
| **Route B (`notarized`)** | `APPLE_DEVELOPER_CERT_P12` + 5 Apple secrets | Opens directly with zero Gatekeeper prompts | Preserved (Developer ID + `com.sshot.app`) |

## One-Time Setup (Route A — Free)

### 1. Export the Fixed Self-Signing Identity

Using the same `"S-Shot Local Signing"` certificate in CI ensures every public release shares the same code-signing designated requirement, so users do not need to re-grant Screen Recording permission on updates.

1. If your local keychain does not have it yet, run `scripts/create-signing-cert.sh`.
2. Open **Keychain Access** > **login** > **My Certificates**, right-click **S-Shot Local Signing** > **Export**, save as a `.p12` file outside this repository, and set a strong export password. (Do not export all identities with `security export -t identities`.)
3. Upload the GitHub Secrets and delete the local `.p12` immediately:

```bash
base64 -i ~/Desktop/sshot-signing.p12 | gh secret set SSHOT_SIGNING_P12 -R hahaicanfly/S-Shot
gh secret set SSHOT_SIGNING_P12_PASSWORD -R hahaicanfly/S-Shot
rm ~/Desktop/sshot-signing.p12
```

**Security note**: macOS identifies the app for Screen Recording permission using `com.sshot.app` plus this certificate. Anyone holding the private key could sign binaries reusing that permission, so keep the `.p12` only in GitHub Secrets and your login keychain.

### 2. Create the Homebrew Tap Repository

1. Create a **public** GitHub repository named `hahaicanfly/homebrew-sshot` (initialize with a README so the default branch exists).
2. Create a fine-grained Personal Access Token scoped only to `hahaicanfly/homebrew-sshot` with **Contents: Read and write**.
3. Save the token as `HOMEBREW_TAP_TOKEN`:

```bash
gh secret set HOMEBREW_TAP_TOKEN -R hahaicanfly/S-Shot
```

If `HOMEBREW_TAP_TOKEN` is unset, the workflow skips pushing and prints the generated `sshot.rb` cask definition in the workflow job summary so you can commit it manually.

## Upgrading to Apple Notarization (Route B)

Whenever you enroll in the Apple Developer Program, you can upgrade to full notarization without changing any workflow code—simply add these 6 GitHub Secrets:

| Secret Name | Value |
|---|---|
| `APPLE_DEVELOPER_CERT_P12` | Base64-encoded `.p12` of your `Developer ID Application` certificate |
| `APPLE_DEVELOPER_CERT_PASSWORD` | Export password of that `.p12` |
| `APPLE_DEVELOPER_IDENTITY` | Exact certificate common name (e.g. `Developer ID Application: Your Name (TEAMID)`) |
| `APPLE_API_KEY_BASE64` | Base64-encoded App Store Connect API `.p8` key |
| `APPLE_API_KEY_ID` | App Store Connect API Key ID |
| `APPLE_API_ISSUER` | App Store Connect Issuer ID |

The workflow automatically detects all 6 secrets, enables `--options runtime --timestamp`, notarizes and staples the `.dmg`, verifies with `spctl`, and passes `--notarized` to `scripts/render-cask.sh`. Note that switching signing identity changes the designated requirement once, so users upgrading from Route A to Route B will re-grant Screen Recording permission one time.

## Cutting a Release

```bash
git checkout master && git pull
git tag v1.0.0
git push origin v1.0.0
```

- Version comes from `SSHOT_VERSION` or the latest `vX.Y.Z` tag (`0.0.0` if none exists).
- Build number comes from `SSHOT_BUILD` (`github.run_number` in CI) or the git commit count locally.
- To test CI packaging before tagging, run the **Release** workflow manually via GitHub Actions `workflow_dispatch` with `dry_run: true`.
- Make sure the repository is **public** before announcing Homebrew installation, since Homebrew downloads the `.dmg` from GitHub Releases.
