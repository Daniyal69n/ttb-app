import Flutter
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {

  func testPublicKeyIsWrappedAsP256SubjectPublicKeyInfo() throws {
    let point = Data([0x04] + Array(repeating: 0x01, count: 64))

    let encoded = try SecureDeviceIdentity.subjectPublicKeyInfo(for: point)

    XCTAssertEqual(encoded.count, 91)
    XCTAssertEqual(
      Array(encoded.prefix(26)),
      [
        0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d,
        0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01,
        0x07, 0x03, 0x42, 0x00,
      ]
    )
    XCTAssertEqual(Array(encoded.suffix(65)), Array(point))
  }

  func testPublicKeyRejectsUnexpectedPointFormat() {
    XCTAssertThrowsError(
      try SecureDeviceIdentity.subjectPublicKeyInfo(for: Data(repeating: 0x01, count: 65))
    )
  }

  func testInvalidChallengeIsRejectedBeforeKeyAccess() {
    XCTAssertThrowsError(try SecureDeviceIdentity().signChallenge("not-a-challenge"))
  }

}
