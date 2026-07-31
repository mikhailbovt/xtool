import Foundation
import Testing
import XKit

@testable import XToolSupport

private let distributionCertificateBase64 = """
  MIIDizCCAnOgAwIBAgIUUXe4dKiJ702mkrP00DTbSkPZImIwDQYJKoZIhvcNAQELBQAwVTEhMB8G
  A1UEAwwYQXBwbGUgRGlzdHJpYnV0aW9uOiBUZXN0MRMwEQYDVQQLDApURUFNSUQxMjM0MQ4wDAYD
  VQQKDAVGT1JNQTELMAkGA1UEBhMCVVMwHhcNMjYwNzMxMDQzMDIxWhcNMzYwNzI4MDQzMDIxWjBV
  MSEwHwYDVQQDDBhBcHBsZSBEaXN0cmlidXRpb246IFRlc3QxEzARBgNVBAsMClRFQU1JRDEyMzQx
  DjAMBgNVBAoMBUZPUk1BMQswCQYDVQQGEwJVUzCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoC
  ggEBAMErqaxXuxkCjp6ahMyQ+MZdvvcm67D7PaJJKFsJAd+Zw4/Fg+DturLpaoWty+998lsvDdBp
  aQL905NtwUwWK+1hLVv0GYEonj2RHw51rUQD8KsTtXuksInObVos8kNoRw4a3X+rgY+1L3p4QiSg
  HXf8dIAP043xU1azsVhmGQZZMYCvR1+TxZuMSSiLmX/h+V3ib68516S///vjbzG5sTMMenAV7ShZ
  U13F/FUAFc9SU7TFA36MJZthG7RUwwUOfli4mF7QmMD/crGaB22FDKEsDL31bIqf7xgIffo6wEQ/
  dAziQoiI8GSqIBZNNmwr+vOaiH685ivU6/DcrIDLec8CAwEAAaNTMFEwHQYDVR0OBBYEFPZ6+1uQ
  P9gJ2oM/8YuCFWug09cUMB8GA1UdIwQYMBaAFPZ6+1uQP9gJ2oM/8YuCFWug09cUMA8GA1UdEwEB
  /wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAC/ejPSYFFnaPUXzVjdj5qTzyG9DVy+y99XjzwGI
  7/2jhGz22GJU3S+IONEL5zoVpCSo+9174hljxYNYY+oXp2Ci2t1bdK++9nfNsIMujFimYytranTf
  Ox/dX5gO61CnnKrcHHzvPfiJdDvkkMaSJFo6R8HrgE3MJVeolWm6b3u+vPl5KvBw9q5B6BX4GQJC
  MxYkqiDF5qJIb651/ZWuUBvaY+bAmDvRojN8yFk1h9bGq1YZ4mmxc6nr1nm4+Tjtw3X774erEj4c
  5lbmwOVcPSQni5edrZ/tqyeQpEzVXhjwA1J9UDVgecFMYiOgZ4/uWwTUMtAEulMSC8sMeqC/b5w=
  """

private let distributionPrivateKeyBase64 = """
  LS0tLS1CRUdJTiBQUklWQVRFIEtFWS0tLS0tCk1JSUV2UUlCQURBTkJna3Foa2lHOXcwQkFRRUZB
  QVNDQktjd2dnU2pBZ0VBQW9JQkFRREJLNm1zVjdzWkFvNmUKbW9UTWtQakdYYjczSnV1dyt6MmlT
  U2hiQ1FIZm1jT1B4WVBnN2JxeTZXcUZyY3Z2ZmZKYkx3M1FhV2tDL2RPVApiY0ZNRml2dFlTMWI5
  Qm1CS0o0OWtSOE9kYTFFQS9DckU3VjdwTENKem0xYUxQSkRhRWNPR3QxL3E0R1B0Uzk2CmVFSWtv
  QjEzL0hTQUQ5T044Vk5XczdGWVpoa0dXVEdBcjBkZms4V2JqRWtvaTVsLzRmbGQ0bSt2T2Rla3Yv
  LzcKNDI4eHViRXpESHB3RmUwb1dWTmR4ZnhWQUJYUFVsTzB4UU4rakNXYllSdTBWTU1GRG41WXVK
  aGUwSmpBLzNLeAptZ2R0aFF5aExBeTk5V3lLbis4WUNIMzZPc0JFUDNRTTRrS0lpUEJrcWlBV1RU
  WnNLL3J6bW9oK3ZPWXIxT3Z3CjNLeUF5M25QQWdNQkFBRUNnZ0VBQkRrby9hc2NzZWh6NTNUTkRY
  bm43bno5NEFKdnFicThkMlZaRVZzZmp0ekUKNi9UdlhyQzVOeEI5Q0l6VnNNS1VxZzRHZVNBczJ4
  TmpRazI3MUZHSEhBQUJaclFZc0tjTGhVdG5IZXVsdDU4aAp3N2tXYTljY2JhUTFPNEQ3RDZLTkxI
  cEZqY3FEOW5rMEgxM1hZd2RGemFudEtYV1p5YU1xa0IwMVN6cE80V3dkCkVYRjFyWndqdEppdzdQ
  YjFpdkExMGhPTXBocitBam85bHJROGpDc2wrSkN0ZnpoKzZ5U3dHWEhMeElJVUMyamcKNlpuNVIx
  SmxUZXY1T1ZtZnFVN1Fhb0l6YnVzSTk5YzdHV1h2QVp4OUQ3Vis4RWJJWGYvNWg4UGcrTVlXWHFv
  awpUQ0J5UzY5VHF0eXgvRThRWFlqbVM1amo2dFpybitvM2ZuRlRqL2I0c1FLQmdRRGlUOUxIemI2
  OVdwbWFiZ3RxCklDYTFVd0pYd1FNZFhsbW1BTlJRRXNKWEdjSEkrYWFtMFJkOFpCdEN0VkplN1kz
  L2g3QkxVcE5DdHRlNXpwOHUKZEdocTE0cGtnQ3AvMU4vQ2RZQ0EvVVJqM0h6bWp3YXBlbG1WZExl
  a3JrQTFJc01mUEtNYzl2MkdFVEpZZ0hXOAp2ZDNvRUdGZmYveGVRRm9mY1AwdElmZkNNUUtCZ1FE
  YWd0MVBkMDJMMi8xbUN2T0RaVUU0UWtGdFB3RnZTUElwClZXZ05nbXRBaW9LaWVRYlJyUjRRSUFK
  NDVGZ1FYYzRvVVNIbkZCNXA0T0pGNE1zYmoyY0d1MWh3SG1pbi8wdUEKbU5KdXlYQW5ZTXlTdEdN
  YnFXUVFJaGlsUDJiaEhTcHk5Yy8vL3NjT2s1cWxtNnRYM1l0NTYyRUhzVXlWTTAxbgpaN0lkZjR2
  Ny93S0JnUUN4aDFDZnNBUWFZZ0h3cExhTGo2RU55SW9qOEtMUzNQcVNRRUJNZUFxL2JOTVpKczNX
  Ck9sdWtGcHRUM3cwNHJqMGY0SDZvOXlQUng4QytYeGw3eFpGTGpyMWZUVE1KaUNIblYybHd4anhw
  NGNLUTBrMjEKa09iSldQL2VUVnJNMC9JZ2hONm5rQkVjcEV6TUpDazMzL0U5WSt3ZWtEV1djZ0RB
  ZlUvOW9aSExZUUtCZ0c1Mwpza0syWWJIUEtiQW80U3NRU1lTVG1sZ01ma0V3YzV5SjNPelhmamxH
  elB3dWkwLzlZVEZ0dlZJNHZueW5yODJhCkZyV242aWhFMUovWElWZHhpL2hQUmtxSVZRaDVmRVlx
  L0ZlZDV1RkJncXE0SDFLZ3RFR2p1eW52ZjZkWEExclQKQXJDOHNRMmhlWkUzdmN2UjZPMWVIZE94
  d3JHN0dlcW85ZGNMNEUwcEFvR0FhcklxWGJzN2pEUzBGZm93QnRqcQpWdXJLVXlKdW5JUEFES2pM
  eTdiM2FTNTdFMVk1bVBvYk1mcmhCTW9pdzBmRjFLZ21hS2EzRktjbjU3YXpZSEdxCjJDTmU1TzRX
  ZnBxSFdoNDcyNExzQW9HWFh0NkZrOUEzSUhTZm8wa2Nsd3pEOG9DcjRuVWFtOHBJK1hRaGxCczcK
  cUJaTUd0SWFxSyticWZXdkp0MTFxQzg9Ci0tLS0tRU5EIFBSSVZBVEUgS0VZLS0tLS0K
  """

// A syntactically valid CMS envelope signed by an unrelated self-signed root.
// It must never be accepted as an Apple-issued provisioning profile.
private let forgedProvisioningProfileBase64 = """
  MIIGKwYJKoZIhvcNAQcCoIIGHDCCBhgCAQExDTALBglghkgBZQMEAgEwgYUGCSqGSIb3DQEHAaB4
  BHY8P3htbCB2ZXJzaW9uPSIxLjAiIGVuY29kaW5nPSJVVEYtOCI/PjxwbGlzdCB2ZXJzaW9uPSIx
  LjAiPjxkaWN0PjxrZXk+TmFtZTwva2V5PjxzdHJpbmc+Rm9yZ2VkPC9zdHJpbmc+PC9kaWN0Pjwv
  cGxpc3Q+oIIDKzCCAycwggIPoAMCAQICFAjOlsRkukUxsyTRhRCOYYl+lv0TMA0GCSqGSIb3DQEB
  CwUAMCMxITAfBgNVBAMMGFVudHJ1c3RlZC1Qcm9maWxlLVNpZ25lcjAeFw0yNjA3MzEwNTM4MDFa
  Fw0zNjA3MjgwNTM4MDFaMCMxITAfBgNVBAMMGFVudHJ1c3RlZC1Qcm9maWxlLVNpZ25lcjCCASIw
  DQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBANhR3GMCUMTHhGveWH51XGrX7Isuv+KwVkP1yOX4
  avhtAcjXYrfL5XftQup03vwhU2n3YqgA+BOli9K9jNpAou3c4HoaFQt2BaSrC/UYCbAYDkT00HPv
  QvNryABTGIVZ971rhnbPqO9cOjDEVrAzjfeDq7Q2REH/IgumoxLxGhhqcaoiQH7QfyZkTOi0F69p
  Gnejaon5KQiiE8VDaT60/FD0GJtX3jkkiBc9mmFRyXN8vKE7Q8C4tqtgJBRHh6M5E0c5MFRqhbIE
  4uQyIzOoXsqjzH1owPcgYfDI7KxWAPT+bkrnO1AU0KC9nP2vfHAsUw8PBfoy3aHdjCcRNmGiVpkC
  AwEAAaNTMFEwHQYDVR0OBBYEFPfreA3sCJkxOT8wHIlNbL6fjXsJMB8GA1UdIwQYMBaAFPfreA3s
  CJkxOT8wHIlNbL6fjXsJMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAIr0dhPr
  HgNkdC5WZ1pT1/jvzquG+w3V0xAVKOjc4U8l2b4I8GQRw5zXfMC2H1H+5xdHNheDZsh0rT3NeGbS
  S9iH8sLJls8tIFs+pBmlRoXcW3AgQG1vNiAA+LSeaFK/S1td4fjzts1dRhPqvwr2OLmpFnqkHUPa
  CKdyZQObZrC4S65M3QBuG1O9wu49zEHhi+YlXJcnZQq3xsplwyKaPWAObSPz+CgiAgJ0skL4BK6j
  UWiTZTTttV3PV6gqnTGPhqSI3nv1rBdYzIyAeBxeT/ICVA34y6b3yFfpue4TOfiopb5ESF5YPdQM
  zWETOmneTn3x10Qgmypi+VVEij78LX4xggJLMIICRwIBATA7MCMxITAfBgNVBAMMGFVudHJ1c3Rl
  ZC1Qcm9maWxlLVNpZ25lcgIUCM6WxGS6RTGzJNGFEI5hiX6W/RMwCwYJYIZIAWUDBAIBoIHkMBgG
  CSqGSIb3DQEJAzELBgkqhkiG9w0BBwEwHAYJKoZIhvcNAQkFMQ8XDTI2MDczMTA1MzgwMVowLwYJ
  KoZIhvcNAQkEMSIEIG4WZzc4/pglwRjwgI8/No4YepozKPzgNR4xk9LHe6coMHkGCSqGSIb3DQEJ
  DzFsMGowCwYJYIZIAWUDBAEqMAsGCWCGSAFlAwQBFjALBglghkgBZQMEAQIwCgYIKoZIhvcNAwcw
  DgYIKoZIhvcNAwICAgCAMA0GCCqGSIb3DQMCAgFAMAcGBSsOAwIHMA0GCCqGSIb3DQMCAgEoMA0G
  CSqGSIb3DQEBAQUABIIBAAKvjBTvi90x5Td7OHad2bQpi5yyOKprURUF7JGQG6KBaeGXeGl35YMu
  7VS3w9XU/s/q+y6LuvWBdC7I3Q/KGsfzOUXBPiUhXWfDBghl2sRLU3cYdWunCXTA9BoxT1Y7mzAn
  GXbJfvVYGaDivDsplOvGtfjaAjWD0XGYYbFkHurJnQizQABuCvky9J6n3W+mk3B9h+l3gHstdBF6
  O+0o8EL2U3M503Jnjefzc2McpO1wh4gI4c0oFnt8eaMscxTlz/yxK72SbwBG2ElJGoo19Nv6j6P7
  8ImBvFbmVG95v2fCtYpMn7cPJdb3e+aCQ03eUvc7RtS1Xdvl0/mc4DWSxzY=
  """

private let teamIdentifier = "TEAMID1234"
private let bundleIdentifier = "com.example.forma"
private let validationDate = Date(timeIntervalSince1970: 1_800_000_000)

private func decodeBase64(_ value: String) -> Data {
  Data(base64Encoded: value, options: .ignoreUnknownCharacters)!
}

private func makeCertificate() throws -> Certificate {
  try Certificate(data: decodeBase64(distributionCertificateBase64))
}

private func makePrivateKey() -> PrivateKey {
  PrivateKey(data: decodeBase64(distributionPrivateKeyBase64))
}

private func makeEntitlements(
  applicationIdentifier: String = "\(teamIdentifier).\(bundleIdentifier)",
  entitlementTeamIdentifier: String = teamIdentifier,
  getTaskAllow: Bool = false
) throws -> Entitlements {
  let data = try PropertyListSerialization.data(
    fromPropertyList: [
      ApplicationIdentifierEntitlement.identifier: applicationIdentifier,
      TeamIdentifierEntitlement.identifier: entitlementTeamIdentifier,
      GetTaskAllowEntitlement.identifier: getTaskAllow,
    ],
    format: .xml,
    options: 0
  )
  return try PropertyListDecoder().decode(Entitlements.self, from: data)
}

private func makeProfile(
  certificate: Certificate,
  applicationIdentifier: String = "\(teamIdentifier).\(bundleIdentifier)",
  entitlementTeamIdentifier: String = teamIdentifier,
  getTaskAllow: Bool = false,
  devices: [String] = [],
  provisionsAllDevices: Bool = false
) throws -> Mobileprovision.Digest {
  try Mobileprovision.Digest(
    name: "FORMA App Store",
    uuid: "00000000-0000-0000-0000-000000000001",
    teamIdentifiers: [.init(rawValue: teamIdentifier)],
    creationDate: validationDate.addingTimeInterval(-3_600),
    expirationDate: validationDate.addingTimeInterval(3_600),
    devices: devices,
    provisionsAllDevices: provisionsAllDevices,
    certificates: [certificate],
    entitlements: makeEntitlements(
      applicationIdentifier: applicationIdentifier,
      entitlementTeamIdentifier: entitlementTeamIdentifier,
      getTaskAllow: getTaskAllow
    )
  )
}

private func withTestApp(
  nestedBundle: String? = nil,
  _ body: (URL) throws -> Void
) throws {
  let app = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true)
    .appendingPathExtension("app")
  try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: app) }

  let info = try PropertyListSerialization.data(
    fromPropertyList: ["CFBundleIdentifier": bundleIdentifier],
    format: .xml,
    options: 0
  )
  try info.write(to: app.appendingPathComponent("Info.plist"))

  if let nestedBundle {
    try FileManager.default.createDirectory(
      at: app.appendingPathComponent(nestedBundle, isDirectory: true),
      withIntermediateDirectories: true
    )
  }
  try body(app)
}

@Test func mobileprovisionDigestAllowsMissingProvisionedDevices() throws {
  let certificate = try makeCertificate()
  let plist: [String: Any] = [
    "Name": "FORMA App Store",
    "UUID": "00000000-0000-0000-0000-000000000001",
    "TeamIdentifier": [teamIdentifier],
    "CreationDate": validationDate.addingTimeInterval(-3_600),
    "ExpirationDate": validationDate.addingTimeInterval(3_600),
    "DeveloperCertificates": [try certificate.data()],
    "Entitlements": [
      ApplicationIdentifierEntitlement.identifier: "\(teamIdentifier).\(bundleIdentifier)",
      TeamIdentifierEntitlement.identifier: teamIdentifier,
      GetTaskAllowEntitlement.identifier: false,
    ],
  ]
  let data = try PropertyListSerialization.data(
    fromPropertyList: plist,
    format: .xml,
    options: 0
  )

  let digest = try PropertyListDecoder().decode(Mobileprovision.Digest.self, from: data)

  #expect(digest.devices.isEmpty)
  #expect(!digest.provisionsAllDevices)
}

@Test func appStorePreflightAcceptsMatchingDistributionMaterial() throws {
  let certificate = try makeCertificate()
  let profile = try makeProfile(certificate: certificate)

  try withTestApp { app in
    let result = try AppStoreSigningPreflight.validate(
      app: app,
      certificate: certificate,
      privateKey: makePrivateKey(),
      profile: profile,
      now: validationDate
    )
    #expect(try result.certificate.data() == certificate.data())
  }
}

@Test func appStorePreflightRejectsMismatchedPrivateKey() throws {
  let certificate = try makeCertificate()
  let profile = try makeProfile(certificate: certificate)
  let unrelatedKey = try Keypair().privateKey()

  try withTestApp { app in
    #expect(
      throws: AppStoreSigningError.invalidPrivateKey(
        "the key does not match the certificate's public key"
      )
    ) {
      try AppStoreSigningPreflight.validate(
        app: app,
        certificate: certificate,
        privateKey: unrelatedKey,
        profile: profile,
        now: validationDate
      )
    }
  }
}

@Test func appStorePreflightRejectsDeviceAndEnterpriseProfiles() throws {
  let certificate = try makeCertificate()

  try withTestApp { app in
    #expect(throws: AppStoreSigningError.deviceProvisioningProfile) {
      try AppStoreSigningPreflight.validate(
        app: app,
        certificate: certificate,
        privateKey: makePrivateKey(),
        profile: makeProfile(certificate: certificate, devices: ["test-device"]),
        now: validationDate
      )
    }
    #expect(throws: AppStoreSigningError.enterpriseProvisioningProfile) {
      try AppStoreSigningPreflight.validate(
        app: app,
        certificate: certificate,
        privateKey: makePrivateKey(),
        profile: makeProfile(certificate: certificate, provisionsAllDevices: true),
        now: validationDate
      )
    }
  }
}

@Test func appStorePreflightRejectsDevelopmentAndWrongApplicationIdentifier() throws {
  let certificate = try makeCertificate()

  try withTestApp { app in
    #expect(throws: AppStoreSigningError.developmentEntitlements) {
      try AppStoreSigningPreflight.validate(
        app: app,
        certificate: certificate,
        privateKey: makePrivateKey(),
        profile: makeProfile(certificate: certificate, getTaskAllow: true),
        now: validationDate
      )
    }
    #expect(
      throws: AppStoreSigningError.applicationIdentifierMismatch(
        expected: "\(teamIdentifier).\(bundleIdentifier)",
        actual: "\(teamIdentifier).com.example.wrong"
      )
    ) {
      try AppStoreSigningPreflight.validate(
        app: app,
        certificate: certificate,
        privateKey: makePrivateKey(),
        profile: makeProfile(
          certificate: certificate,
          applicationIdentifier: "\(teamIdentifier).com.example.wrong"
        ),
        now: validationDate
      )
    }
  }
}

@Test func appStorePreflightRequiresExplicitApplicationIdentifier() throws {
  let certificate = try makeCertificate()

  try withTestApp { app in
    #expect(throws: AppStoreSigningError.wildcardApplicationIdentifier("\(teamIdentifier).*")) {
      try AppStoreSigningPreflight.validate(
        app: app,
        certificate: certificate,
        privateKey: makePrivateKey(),
        profile: makeProfile(
          certificate: certificate,
          applicationIdentifier: "\(teamIdentifier).*"
        ),
        now: validationDate
      )
    }
  }
}

@Test func appStorePreflightRejectsNestedBundles() throws {
  let certificate = try makeCertificate()
  let profile = try makeProfile(certificate: certificate)

  for nestedBundle in ["PlugIns/Widget.appex", "AppClips/Example.app"] {
    try withTestApp(nestedBundle: nestedBundle) { app in
      #expect(throws: AppStoreSigningError.nestedBundle(nestedBundle)) {
        try AppStoreSigningPreflight.validate(
          app: app,
          certificate: certificate,
          privateKey: makePrivateKey(),
          profile: profile,
          now: validationDate
        )
      }
    }
  }
}

@Test func mobileprovisionRejectsCMSOutsideAppleTrustChain() throws {
  let profile = try Mobileprovision(data: decodeBase64(forgedProvisioningProfileBase64))
  #expect(throws: Mobileprovision.Error.untrustedProfile) {
    try profile.verifiedDigest()
  }
}

@Test func appStorePreflightIgnoresRegularFilesWithBundleExtensions() throws {
  let certificate = try makeCertificate()
  let profile = try makeProfile(certificate: certificate)

  try withTestApp { app in
    let directory = app.appendingPathComponent("Resources", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data("not a nested bundle".utf8).write(
      to: directory.appendingPathComponent("Example.app")
    )

    _ = try AppStoreSigningPreflight.validate(
      app: app,
      certificate: certificate,
      privateKey: makePrivateKey(),
      profile: profile,
      now: validationDate
    )
  }
}

@Test func appStoreCLIRequiresCompleteReleaseIPAOptions() throws {
  #expect(throws: (any Error).self) {
    try DevBuildCommand.parse([
      "--app-store-certificate", "distribution.cer",
    ])
  }
  #expect(throws: (any Error).self) {
    try DevBuildCommand.parse([
      "--configuration", "release",
      "--ipa",
      "--sign",
      "--app-store-certificate", "distribution.cer",
      "--app-store-private-key", "distribution.pem",
      "--app-store-profile", "app-store.mobileprovision",
    ])
  }
  #expect(throws: (any Error).self) {
    try DevBuildCommand.parse([
      "--ipa",
      "--app-store-certificate", "distribution.cer",
      "--app-store-private-key", "distribution.pem",
      "--app-store-profile", "app-store.mobileprovision",
    ])
  }

  let command = try DevBuildCommand.parse([
    "--configuration", "release",
    "--ipa",
    "--app-store-certificate", "distribution.cer",
    "--app-store-private-key", "distribution.pem",
    "--app-store-profile", "app-store.mobileprovision",
  ])
  #expect(command.appStoreCertificate == "distribution.cer")
  #expect(command.appStorePrivateKey == "distribution.pem")
  #expect(command.appStoreProfile == "app-store.mobileprovision")
}
