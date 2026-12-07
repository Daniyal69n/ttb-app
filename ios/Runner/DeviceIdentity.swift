import Foundation
import Security

enum DeviceIdentityError: LocalizedError {
  case invalidChallenge
  case keychain(OSStatus)
  case keyUnavailable(String)
  case invalidPublicKey

  var errorDescription: String? {
    switch self {
    case .invalidChallenge:
      return "The device challenge is invalid."
    case .keychain(let status):
      return "Secure device identity could not be loaded (Keychain status \(status))."
    case .keyUnavailable(let message):
      return "Secure Enclave device identity is unavailable: \(message)"
    case .invalidPublicKey:
      return "Secure Enclave returned an invalid P-256 public key."
    }
  }
}

final class SecureDeviceIdentity {
  private static let keyTag = Data("com.ttb.opsdesk.device_identity.p256".utf8)

  func publicKey() throws -> String {
    let privateKey = try loadOrCreatePrivateKey()
    guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
      throw DeviceIdentityError.invalidPublicKey
    }
    var error: Unmanaged<CFError>?
    guard let externalKey = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
      let message = error?.takeRetainedValue().localizedDescription ?? "Public-key export failed."
      throw DeviceIdentityError.keyUnavailable(message)
    }
    let subjectPublicKeyInfo = try Self.subjectPublicKeyInfo(for: externalKey)
    return subjectPublicKeyInfo.base64EncodedString()
  }

  func signChallenge(_ challenge: String) throws -> String {
    guard challenge.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil else {
      throw DeviceIdentityError.invalidChallenge
    }
    var error: Unmanaged<CFError>?
    guard let signature = SecKeyCreateSignature(
      try loadOrCreatePrivateKey(),
      .ecdsaSignatureMessageX962SHA256,
      Data(challenge.utf8) as CFData,
      &error
    ) else {
      let message = error?.takeRetainedValue().localizedDescription ?? "Challenge signing failed."
      throw DeviceIdentityError.keyUnavailable(message)
    }
    return (signature as Data).base64EncodedString()
  }

  static func subjectPublicKeyInfo(for uncompressedPoint: Data) throws -> Data {
    guard uncompressedPoint.count == 65, uncompressedPoint.first == 0x04 else {
      throw DeviceIdentityError.invalidPublicKey
    }

    var der = Data([
      0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d,
      0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01,
      0x07, 0x03, 0x42, 0x00,
    ])
    der.append(uncompressedPoint)
    return der
  }

  private func loadOrCreatePrivateKey() throws -> SecKey {
    let query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: Self.keyTag,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
      kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
      kSecReturnRef as String: true,
    ]

    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess {
      guard let privateKey = item as? SecKey else {
        throw DeviceIdentityError.keychain(status)
      }
      return privateKey
    }
    guard status == errSecItemNotFound else {
      throw DeviceIdentityError.keychain(status)
    }

    var accessError: Unmanaged<CFError>?
    guard let accessControl = SecAccessControlCreateWithFlags(
      nil,
      kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      .privateKeyUsage,
      &accessError
    ) else {
      let message = accessError?.takeRetainedValue().localizedDescription ?? "Key access policy creation failed."
      throw DeviceIdentityError.keyUnavailable(message)
    }

    let attributes: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeySizeInBits as String: 256,
      kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
      kSecPrivateKeyAttrs as String: [
        kSecAttrIsPermanent as String: true,
        kSecAttrApplicationTag as String: Self.keyTag,
        kSecAttrAccessControl as String: accessControl,
      ],
    ]

    var keyError: Unmanaged<CFError>?
    guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &keyError) else {
      let message = keyError?.takeRetainedValue().localizedDescription ?? "Secure Enclave key creation failed."
      throw DeviceIdentityError.keyUnavailable(message)
    }
    return privateKey
  }
}
