# Build and upload to App Store Connect

Create a distribution-signed IPA, validate it locally, and upload it with the
official App Store Connect Build Uploads API.

> Important:
> This workflow is experimental. Local validation catches deterministic
> packaging mistakes, but only Apple's upload processing is authoritative.

## Prepare the project

App Store builds require an explicit bundle identifier, a release version, and
an asset catalog compiled by Apple's `actool`. Configure the compiled output in
`xtool.yml`:

```yaml
version: 1
bundleID: com.example.my-app
product: MyApp
infoPath: Configuration/Info.plist
compiledAssetsDirectoryPath: AppStoreAssets/compiled
compiledAssetInfoPath: AppStoreAssets/asset-info.plist
appIconName: AppIcon
```

See <doc:Control> for an `actool` example. The directory must be the clean,
dedicated output of `actool --compile`; xtool copies both `Assets.car` and its
generated root app icon PNGs. Do not substitute a loose PNG or an uncompiled
`.xcassets` directory for this output; they are not equivalent. The legacy
single-file `compiledAssetsPath` remains supported, but cannot carry generated
icon PNGs and is therefore not recommended for production submissions.

When building on Linux or WSL, rebuild the Darwin Swift SDK with this version
of xtool so the SDK records its Xcode provenance and the linker receives the
real iOS SDK version:

```bash
xtool sdk build /path/to/Xcode.xip ./SDKOutput
xtool sdk install ./SDKOutput/darwin.xtoolsdk
```

## Sign a release IPA

Create an App Store provisioning profile for the app's explicit bundle ID.
Export the matching Apple Distribution certificate as a DER `.cer` file and
the matching unencrypted RSA private key as PEM. Then build and sign:

```bash
xtool dev build \
  --configuration release \
  --ipa \
  --app-store-certificate /secure/path/distribution.cer \
  --app-store-private-key /secure/path/distribution-key.pem \
  --app-store-profile /secure/path/app-store.mobileprovision
```

xtool authenticates the provisioning profile against Apple's pinned public
roots and dedicated profile-signing certificate, then refuses development, Ad
Hoc, device, enterprise, wildcard, expired, and mismatched signing material.
App extensions, App Clips, and other nested app bundles are deliberately
rejected in this first version because every nested bundle needs its own profile
and entitlement mapping.

> Note:
> Apple's provisioning-profile signer contract and trust chain can rotate.
> Maintainers should verify genuine current profiles before changing the pinned
> roots, subject/issuer contract, or private profile-signing extension check.

Never commit certificates, private keys, provisioning profiles, or App Store
Connect API keys. Revoke temporary credentials after the upload has finished
processing.

## Validate before upload

Run the same deterministic preflight independently when inspecting an existing
artifact:

```bash
xtool app-store validate .build/MyApp.ipa
```

The validator checks the IPA shape, app metadata, compiled assets, SDK and
deployment stamps, authentic embedded provisioning profile, exact App ID, and
code-signing resources. It does not replace Apple's final CodeDirectory and
server-side validation. Warnings describe non-blocking gaps; errors stop an
upload.

To inspect a bundle before distribution signing, use `--unsigned`. Missing
signing artifacts are then reported as warnings rather than upload blockers:

```bash
xtool app-store validate --unsigned .build/MyApp.app
```

## Upload the build

Authenticate with an App Store Connect API key that can access the app and
upload builds:

```bash
xtool auth login --mode key
xtool app-store upload .build/MyApp.ipa
```

The upload command resolves the app by the IPA's exact bundle identifier,
finishes the strict local preflight before reserving anything, creates a Build
Upload, transfers only the byte ranges requested by Apple's presigned
operations, commits the file checksum, and waits for processing.
Large files and multipart ranges stay file-backed instead of being loaded into
memory. Presigned upload URLs are handled by an isolated HTTP session and are
never printed.

xtool prints the Build Upload ID immediately after Apple reserves it. Keep that
ID: if the final commit response is lost or the process is interrupted after
commit may have reached Apple, resume monitoring without creating a duplicate
upload:

```bash
xtool app-store status BUILD_UPLOAD_ID
```

If an interrupted upload remains in `AWAITING_UPLOAD`, status exits with an
actionable error instead of polling for the full timeout. Cancel that orphaned
reservation explicitly, then restart the upload:

```bash
xtool app-store cancel BUILD_UPLOAD_ID
xtool app-store upload .build/MyApp.ipa
```

`cancel` first verifies that Apple still reports `AWAITING_UPLOAD` and refuses
to delete processing or completed uploads. If a request fails before commit,
xtool also attempts to delete its reservation automatically. Once a commit may
have reached Apple, the reservation is preserved and reconciled through status
polling because deleting or blindly recreating it could race a valid upload.
Both `upload` and `status` accept `--poll-interval` and `--timeout`.

Use `xtool auth logout` when a temporary API key is no longer needed, and revoke
the key in App Store Connect after the build has finished processing. On POSIX
systems xtool restricts its local credential directory and file to the current
user, but the fallback store is not encrypted at rest; prefer a narrowly scoped
key and do not treat local persistence as a secret manager.

## Use an existing Xcode Cloud workflow

The `xcode-cloud` commands are a separate build-orchestration path. They use the
official App Store Connect API, but do not create the initial Xcode Cloud
product, connect its repository, or configure its workflow. Apple requires the
first product and workflow to be bootstrapped in Xcode and doesn't expose a
product-create API. Complete Apple's
[first-workflow setup](https://developer.apple.com/documentation/xcode/configuring-your-first-xcode-cloud-workflow),
then authenticate with an App Store Connect API key that can access Xcode Cloud:

```bash
xtool auth login --mode key
```

Discover the existing product, workflow, repository, and Git reference IDs:

```bash
xtool xcode-cloud products
xtool xcode-cloud workflows PRODUCT_ID
xtool xcode-cloud repositories PRODUCT_ID
xtool xcode-cloud git-references REPOSITORY_ID
```

Inspect recent runs, start a build, and follow its status:

```bash
xtool xcode-cloud builds WORKFLOW_ID
xtool xcode-cloud start WORKFLOW_ID --git-reference GIT_REFERENCE_ID
xtool xcode-cloud status BUILD_RUN_ID
```

Pass `--clean` to `start` when the existing workflow should run without its
cached build data.

Starting a build is non-idempotent. xtool sends exactly one start POST. If a
lost response or server error makes the result ambiguous, it does not repeat
the POST. It compares recent runs and reports matching new manual-run IDs for
inspection, but never claims that a candidate was created by its request: Apple
does not accept a caller correlation key, so even one candidate could belong to
another actor. Inspect `builds` and `status` before deliberately issuing another
`start` command.

After the run produces artifacts, list and download them by ID:

```bash
xtool xcode-cloud artifacts BUILD_RUN_ID
xtool xcode-cloud download ARTIFACT_ID
xtool xcode-cloud download ARTIFACT_ID --output ./MyApp.xcarchive.zip
```

Artifact downloads are streamed to disk. Apple's time-limited signed URL is
never printed. The downloader requires HTTPS, refuses redirects and existing
output files, enforces Apple's declared size and an 8 GiB safety cap, aborts on
an overrun, verifies the exact final byte count, and stages the file beside its
destination before moving it into place. On POSIX systems the staged and final
files are restricted to the current user. To prevent another local user from
swapping the verified staging file, POSIX output directories that are writable
by the group or everyone must have the sticky bit set; standard sticky temporary
directories such as `/tmp` remain supported.

This workflow starts existing Xcode Cloud builds and retrieves their artifacts.
It does not submit a build for App Review.
