import Foundation
import XKit

enum AppStoreSigningError: LocalizedError, Equatable {
  case invalidAppBundle(String)
  case nestedBundle(String)
  case invalidCertificate(String)
  case invalidPrivateKey(String)
  case invalidProfile(String)
  case certificateNotInProfile
  case teamMismatch(expected: String, actual: String)
  case applicationIdentifierMismatch(expected: String, actual: String)
  case wildcardApplicationIdentifier(String)
  case developmentEntitlements
  case deviceProvisioningProfile
  case enterpriseProvisioningProfile

  var errorDescription: String? {
    switch self {
    case .invalidAppBundle(let reason):
      "Invalid app bundle: \(reason)"
    case .nestedBundle(let path):
      """
      App Store signing does not yet support nested app, App Clip, or extension bundles. \
      A separate profile and entitlement mapping is required for '\(path)'.
      """
    case .invalidCertificate(let reason):
      "Invalid Apple Distribution certificate: \(reason)"
    case .invalidPrivateKey(let reason):
      "Invalid distribution private key: \(reason)"
    case .invalidProfile(let reason):
      "Invalid App Store provisioning profile: \(reason)"
    case .certificateNotInProfile:
      "The supplied certificate is not included in the provisioning profile."
    case .teamMismatch(let expected, let actual):
      "Team identifier mismatch: expected '\(expected)', found '\(actual)'."
    case .applicationIdentifierMismatch(let expected, let actual):
      "Application identifier mismatch: expected '\(expected)', found '\(actual)'."
    case .wildcardApplicationIdentifier(let identifier):
      """
      The provisioning profile uses wildcard application identifier '\(identifier)'. \
      App Store signing requires an explicit App ID and matching profile.
      """
    case .developmentEntitlements:
      "The provisioning profile permits debugging (get-task-allow is not false)."
    case .deviceProvisioningProfile:
      "Device or Ad Hoc provisioning profiles cannot be used for App Store signing."
    case .enterpriseProvisioningProfile:
      "Enterprise provisioning profiles cannot be used for App Store signing."
    }
  }
}

struct AppStoreSigningInput: Sendable {
  let certificateURL: URL
  let privateKeyURL: URL
  let profileURL: URL
}

struct ValidatedAppStoreSigningMaterial: Sendable {
  let certificate: Certificate
  let privateKey: PrivateKey
  let entitlements: Entitlements
}

enum AppStoreSigningPreflight {
  // App Store signing is a fail-fast sequence of independent trust and entitlement checks.
  // swiftlint:disable:next cyclomatic_complexity
  static func validate(
    app: URL,
    certificate: Certificate,
    privateKey: PrivateKey,
    profile: Mobileprovision.Digest,
    now: Date = Date()
  ) throws -> ValidatedAppStoreSigningMaterial {
    try rejectNestedBundles(in: app)
    let bundleIdentifier = try appBundleIdentifier(at: app)

    guard certificate.isValid(at: now) else {
      throw AppStoreSigningError.invalidCertificate("the certificate is not currently valid")
    }

    let identity: String
    do {
      identity = try certificate.developerIdentity()
    } catch {
      throw AppStoreSigningError.invalidCertificate("the subject common name is missing")
    }
    guard identity.hasPrefix("Apple Distribution:") || identity.hasPrefix("iPhone Distribution:")
    else {
      throw AppStoreSigningError.invalidCertificate(
        "the identity '\(identity)' is not an Apple Distribution identity"
      )
    }

    do {
      guard try certificate.matches(privateKey: privateKey) else {
        throw AppStoreSigningError.invalidPrivateKey(
          "the key does not match the certificate's public key"
        )
      }
    } catch let error as AppStoreSigningError {
      throw error
    } catch {
      throw AppStoreSigningError.invalidPrivateKey(
        "expected an unencrypted RSA PEM private key (\(error.localizedDescription))"
      )
    }

    guard profile.creationDate <= now, now < profile.expirationDate else {
      throw AppStoreSigningError.invalidProfile("the profile is not currently valid")
    }
    guard profile.devices.isEmpty else {
      throw AppStoreSigningError.deviceProvisioningProfile
    }
    guard !profile.provisionsAllDevices else {
      throw AppStoreSigningError.enterpriseProvisioningProfile
    }

    let suppliedCertificateData = try certificate.data()
    let profileContainsCertificate = try profile.certificates.contains {
      try $0.data() == suppliedCertificateData
    }
    guard profileContainsCertificate else {
      throw AppStoreSigningError.certificateNotInProfile
    }

    guard profile.teamIdentifiers.count == 1,
      let profileTeamIdentifier = profile.teamIdentifiers.first?.rawValue
    else {
      throw AppStoreSigningError.invalidProfile("expected exactly one team identifier")
    }

    let certificateTeamIdentifier: String
    do {
      certificateTeamIdentifier = try certificate.teamID()
    } catch {
      throw AppStoreSigningError.invalidCertificate("the subject team identifier is missing")
    }
    guard certificateTeamIdentifier == profileTeamIdentifier else {
      throw AppStoreSigningError.teamMismatch(
        expected: profileTeamIdentifier,
        actual: certificateTeamIdentifier
      )
    }

    let entitlements = try entitlementDictionary(profile.entitlements)
    guard
      let entitlementTeamIdentifier =
        entitlements[TeamIdentifierEntitlement.identifier] as? String
    else {
      throw AppStoreSigningError.invalidProfile("the team entitlement is missing")
    }
    guard entitlementTeamIdentifier == profileTeamIdentifier else {
      throw AppStoreSigningError.teamMismatch(
        expected: profileTeamIdentifier,
        actual: entitlementTeamIdentifier
      )
    }

    let expectedApplicationIdentifier = "\(profileTeamIdentifier).\(bundleIdentifier)"
    guard
      let applicationIdentifier =
        entitlements[ApplicationIdentifierEntitlement.identifier] as? String
    else {
      throw AppStoreSigningError.invalidProfile("the application-identifier entitlement is missing")
    }
    guard !applicationIdentifier.hasSuffix(".*") else {
      throw AppStoreSigningError.wildcardApplicationIdentifier(applicationIdentifier)
    }
    guard applicationIdentifier == expectedApplicationIdentifier else {
      throw AppStoreSigningError.applicationIdentifierMismatch(
        expected: expectedApplicationIdentifier,
        actual: applicationIdentifier
      )
    }

    guard entitlements[GetTaskAllowEntitlement.identifier] as? Bool == false else {
      throw AppStoreSigningError.developmentEntitlements
    }

    return ValidatedAppStoreSigningMaterial(
      certificate: certificate,
      privateKey: privateKey,
      entitlements: profile.entitlements
    )
  }

  private static func appBundleIdentifier(at app: URL) throws -> String {
    let infoURL = app.appendingPathComponent("Info.plist", isDirectory: false)
    let data: Data
    do {
      data = try Data(contentsOf: infoURL)
    } catch {
      throw AppStoreSigningError.invalidAppBundle("Info.plist could not be read")
    }

    let propertyList: Any
    do {
      propertyList = try PropertyListSerialization.propertyList(
        from: data,
        options: [],
        format: nil
      )
    } catch {
      throw AppStoreSigningError.invalidAppBundle("Info.plist is not a valid property list")
    }

    guard let dictionary = propertyList as? [String: Any],
      let identifier = dictionary["CFBundleIdentifier"] as? String,
      !identifier.isEmpty
    else {
      throw AppStoreSigningError.invalidAppBundle("CFBundleIdentifier is missing")
    }
    return identifier
  }

  private static func rejectNestedBundles(in app: URL) throws {
    let resolvedApp = app.resolvingSymlinksInPath()
    let appPathComponents = resolvedApp.pathComponents
    guard
      let enumerator = FileManager.default.enumerator(
        at: app,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles]
      )
    else {
      throw AppStoreSigningError.invalidAppBundle("the bundle could not be enumerated")
    }

    for case let child as URL in enumerator {
      guard ["app", "appex"].contains(child.pathExtension.lowercased()) else { continue }
      do {
        guard try child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
          continue
        }
        let childPathComponents = child.resolvingSymlinksInPath().pathComponents
        guard
          childPathComponents.count > appPathComponents.count,
          childPathComponents.starts(with: appPathComponents)
        else {
          throw AppStoreSigningError.invalidAppBundle(
            "nested bundle resolved outside the application bundle"
          )
        }
        throw AppStoreSigningError.nestedBundle(
          childPathComponents.dropFirst(appPathComponents.count).joined(separator: "/")
        )
      } catch let error as AppStoreSigningError {
        throw error
      } catch {
        throw AppStoreSigningError.invalidAppBundle(
          "nested bundle metadata could not be read"
        )
      }
    }
  }

  private static func entitlementDictionary(_ entitlements: Entitlements) throws -> [String: Any] {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    let data = try encoder.encode(entitlements)
    let propertyList = try PropertyListSerialization.propertyList(
      from: data,
      options: [],
      format: nil
    )
    guard let dictionary = propertyList as? [String: Any] else {
      throw AppStoreSigningError.invalidProfile("the entitlements payload is malformed")
    }
    return dictionary
  }
}

struct AppStoreSigningOperation: Sendable {
  let input: AppStoreSigningInput

  func sign(app: URL) async throws {
    let certificate: Certificate
    do {
      certificate = try Certificate(contentsOf: input.certificateURL)
    } catch {
      throw AppStoreSigningError.invalidCertificate(
        "expected an Apple .cer file in DER format (\(error.localizedDescription))"
      )
    }

    let privateKey: PrivateKey
    do {
      privateKey = PrivateKey(data: try Data(contentsOf: input.privateKeyURL))
    } catch {
      throw AppStoreSigningError.invalidPrivateKey("the PEM file could not be read")
    }

    let profileData: Data
    let profile: Mobileprovision.Digest
    do {
      profileData = try Data(contentsOf: input.profileURL)
      profile = try Mobileprovision(data: profileData).verifiedDigest()
    } catch Mobileprovision.Error.untrustedProfile {
      throw AppStoreSigningError.invalidProfile(
        "the CMS signature is not from Apple's provisioning service"
      )
    } catch {
      throw AppStoreSigningError.invalidProfile(
        "the mobileprovision file could not be decoded (\(error.localizedDescription))"
      )
    }

    let material = try AppStoreSigningPreflight.validate(
      app: app,
      certificate: certificate,
      privateKey: privateKey,
      profile: profile
    )

    let embeddedProfile = app.appendingPathComponent(
      "embedded.mobileprovision",
      isDirectory: false
    )
    try profileData.write(to: embeddedProfile, options: .atomic)

    print("Applying App Store profile and signing...")
    let signer = try Signer.first()
    try await signer.sign(
      app: app,
      identity: .real(material.certificate, material.privateKey),
      entitlementMapping: [app: material.entitlements]
    ) { progress in
      guard let progress else {
        print("\rSigning...", terminator: "")
        return
      }
      print("\rSigning... \(Int(progress * 100))%", terminator: "")
    }
    print()
  }
}
