import Security
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {
  func testDeviceOnlyCredentials() throws {
    let store = CredentialStore(bundle: "dev.stol.thingviewer.dev")
    let reference = UUID().uuidString
    defer { _ = try? store.perform("delete", reference: reference) }
    XCTAssertNil(try store.perform("read", reference: reference))
    _ = try store.perform("add", reference: reference, value: "fixture")
    XCTAssertThrowsError(try store.perform("add", reference: reference, value: "replacement"))
    XCTAssertEqual(try store.perform("read", reference: reference), "fixture")
    XCTAssertNil(try CredentialStore(bundle: "dev.stol.thingviewer").perform("read", reference: reference))
    var query = store.query(reference)
    query[kSecReturnAttributes as String] = true
    var item: CFTypeRef?
    XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &item), errSecSuccess)
    let attributes = try XCTUnwrap(item as? [String: Any])
    XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
    _ = try store.perform("delete", reference: reference)
    XCTAssertNil(try store.perform("read", reference: reference))
  }

  func testLargeRecoveryItem() throws {
    let store = CredentialStore(bundle: "dev.stol.thingviewer.dev")
    let reference = UUID().uuidString
    defer { _ = try? store.perform("delete", reference: reference) }
    let raw = String(repeating: "recovery", count: 32768)
    _ = try store.perform("add", reference: reference, value: raw)
    XCTAssertTrue(try store.perform("read", reference: reference) == raw)
  }

  func testErrors() {
    for (status, expected) in [(errSecInteractionNotAllowed, CredentialStore.Failure.locked),
                               (errSecNotAvailable, .unavailable), (errSecParam, .failed)] {
      XCTAssertThrowsError(try CredentialStore.Failure.check(status)) { error in
        XCTAssertEqual(error as? CredentialStore.Failure, expected)
      }
    }
  }
}
