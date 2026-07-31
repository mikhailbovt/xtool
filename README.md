# xtool

Cross-platform Xcode replacement. Build and deploy iOS apps with SwiftPM on Linux, Windows, and macOS.

## Overview

xtool is a cross-platform (Linux/WSL/macOS) tool that replicates Xcode functionality with open standards.

✅ Build a SwiftPM package into an iOS app

✅ Sign and install iOS apps

✅ Interact with Apple Developer Services programmatically

### Experimental App Store workflow

This fork can create an explicitly distribution-signed IPA, run deterministic
local App Store preflight checks, and upload the build through Apple's Build
Uploads API. It does not pretend that a device-installable IPA is automatically
store-ready: compiled Xcode assets, truthful SDK metadata, matching distribution
credentials, and Apple's own processing are still required.

See [Build and upload to App Store Connect](Documentation/xtool.docc/AppStore.md)
for the complete workflow and current limitations.

The same App Store Connect API-key login can inspect and start workflows that
already exist in Xcode Cloud:

```bash
xtool auth login --mode key
xtool xcode-cloud products
xtool xcode-cloud workflows PRODUCT_ID
xtool xcode-cloud start WORKFLOW_ID --git-reference GIT_REFERENCE_ID
```

Use `repositories` and `git-references` to discover source IDs, then `builds`,
`status`, `artifacts`, and `download` to follow a run and retrieve its output.
Apple requires the initial Xcode Cloud product and workflow to be configured in
Xcode; the public API has no product-create operation. Starting a build is
non-idempotent, so xtool sends the start request only once. After an ambiguous
response it reports matching candidate runs for manual inspection instead of
retrying the POST or claiming that another actor's run is its own. These
commands orchestrate builds and retrieve artifacts; they do not submit an app
for App Review. The linked guide documents the complete flow and download
safety protections.

## Getting Started

1. Follow the guide to install `xtool`
    - [Installation (Linux/Windows)](https://xtool.sh/documentation/xtooldocs/installation-linux)
    - [Installation (macOS)](https://xtool.sh/documentation/xtooldocs/installation-macos)
2. Create and run your first xtool-powered app by following the [tutorial](https://xtool.sh/tutorials/xtooldocs/first-app)!

## Examples

### Screenshot

![A screenshot of xtool being invoked from VSCode](Documentation/xtool.docc/Resources/Cover.png)

### Command line interface

```bash
$ xtool --help
OVERVIEW: Cross-platform Xcode replacement

USAGE: xtool <subcommand>

OPTIONS:
  -h, --help              Show help information.

CONFIGURATION SUBCOMMANDS:
  setup                   Set up xtool for iOS development
  auth                    Manage Apple Developer Services authentication
  sdk                     Manage the Darwin Swift SDK

DEVELOPMENT SUBCOMMANDS:
  new                     Create a new xtool SwiftPM project
  dev                     Build and run an xtool SwiftPM project
  ds                      Interact with Apple Developer Services

DEVICE SUBCOMMANDS:
  devices                 List devices
  install                 Install an ipa file to your device
  uninstall               Uninstall an installed app
  launch                  Launch an installed app

  See 'xtool help <subcommand>' for detailed help.
```

### Library

xtool includes a library that you can use to interact with Apple Developer Services, iOS devices, and more from your own app. You can use this by adding `XKit` as a SwiftPM dependency.

```swift
// package dependency:
.package(url: "https://github.com/xtool-org/xtool", .upToNextMinor(from: "1.2.0"))
// target dependency:
.product(name: "XKit", package: "xtool")
```
