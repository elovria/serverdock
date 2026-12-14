import Foundation
import Security
import Testing
@testable import ServerDockCore

#if os(macOS)
@Suite("Keychain deletion")
struct KeychainDeletionTests {
    private func query(service: String, id: UUID, kind: SecretKind = .sshPassword) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: KeychainStore.account(id, kind),
         kSecAttrSynchronizable as String: false]
    }

    @Test("Only invalid-owner errors invoke the compatibility fallback",
          arguments: [errSecSuccess, errSecItemNotFound, errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed])
    func otherStatusesAreUnchanged(status: OSStatus) {
        var lookedUp = false
        var legacyDeleted = false
        let actual = KeychainStore.deleteItem(
            matching: query(service: "synthetic-unused", id: UUID()),
            performDelete: { _ in status },
            copyMatching: { _, _ in lookedUp = true; return errSecParam },
            performLegacyDelete: { _ in legacyDeleted = true; return errSecParam })
        #expect(actual == status)
        #expect(!lookedUp)
        #expect(!legacyDeleted)
    }

    @Test("Reference fallback remains scoped to the exact service, server and kind")
    func exactReferenceScope() throws {
        let service = "com.mujh.ServerDock.KeychainDeletionTests." + UUID().uuidString
        let otherService = service + ".other"
        let store = KeychainStore(service: service)
        let otherStore = KeychainStore(service: otherService)
        let target = UUID(), otherServer = UUID()
        defer {
            try? store.deleteSecrets(for: target)
            try? store.deleteSecrets(for: otherServer)
            try? otherStore.deleteSecrets(for: target)
        }
        try store.save("synthetic-target", for: target, kind: .sshPassword)
        try store.save("synthetic-other-kind", for: target, kind: .privateKeyPassphrase)
        try store.save("synthetic-other-server", for: otherServer, kind: .sshPassword)
        try otherStore.save("synthetic-other-service", for: target, kind: .sshPassword)
        var lookups = 0
        let status = KeychainStore.deleteItem(matching: query(service: service, id: target),
            performDelete: { _ in errSecInvalidOwnerEdit },
            copyMatching: { attributes, result in
                lookups += 1
                let values = attributes as NSDictionary
                #expect(values[kSecAttrService] as? String == service)
                #expect(values[kSecAttrAccount] as? String == KeychainStore.account(target, .sshPassword))
                #expect(values[kSecAttrSynchronizable] as? Bool == false)
                #expect(values[kSecReturnRef] as? Bool == true)
                #expect(values[kSecMatchLimit] as? String == kSecMatchLimitOne as String)
                #expect(values[kSecReturnData] == nil)
                #expect(values[kSecReturnAttributes] == nil)
                return SecItemCopyMatching(attributes, result)
            })
        #expect(status == errSecSuccess)
        #expect(lookups == 1)
        #expect(!store.contains(target, kind: .sshPassword))
        #expect(store.contains(target, kind: .privateKeyPassphrase))
        #expect(store.contains(otherServer, kind: .sshPassword))
        #expect(otherStore.contains(target, kind: .sshPassword))
    }

    @Test("Reference lookup errors are propagated without attempting deletion")
    func lookupErrorsAreNotSwallowed() {
        var legacyDeleted = false
        let status = KeychainStore.deleteItem(
            matching: query(service: "synthetic-unused", id: UUID()),
            performDelete: { _ in errSecInvalidOwnerEdit },
            copyMatching: { _, _ in errSecInteractionNotAllowed },
            performLegacyDelete: { _ in legacyDeleted = true; return errSecSuccess })
        #expect(status == errSecInteractionNotAllowed)
        #expect(!legacyDeleted)
    }

    @Test("Unexpected reference types are rejected without attempting deletion")
    func unexpectedReferenceIsRejected() {
        var legacyDeleted = false
        let status = KeychainStore.deleteItem(
            matching: query(service: "synthetic-unused", id: UUID()),
            performDelete: { _ in errSecInvalidOwnerEdit },
            copyMatching: { _, result in result?.pointee = Data("synthetic".utf8) as CFData; return errSecSuccess },
            performLegacyDelete: { _ in legacyDeleted = true; return errSecSuccess })
        #expect(status == errSecInvalidItemRef)
        #expect(!legacyDeleted)
    }

    @Test("The legacy API's authorization refusal is preserved")
    func legacyAuthorizationErrorIsNotSwallowed() throws {
        let service = "com.mujh.ServerDock.KeychainDeletionTests." + UUID().uuidString
        let store = KeychainStore(service: service)
        let id = UUID()
        defer { try? store.deleteSecrets(for: id) }
        try store.save("synthetic-preserved", for: id, kind: .sshPassword)
        let status = KeychainStore.deleteItem(matching: query(service: service, id: id),
            performDelete: { _ in errSecInvalidOwnerEdit },
            performLegacyDelete: { _ in errSecAuthFailed })
        #expect(status == errSecAuthFailed)
        #expect(store.contains(id, kind: .sshPassword))
    }

    @Test("Public deletion keeps the same server's other credential kinds")
    func publicDeletionScope() throws {
        let store = KeychainStore(service: "com.mujh.ServerDock.KeychainDeletionTests." + UUID().uuidString)
        let id = UUID()
        defer { try? store.deleteSecrets(for: id) }
        try store.save("synthetic-password", for: id, kind: .sshPassword)
        try store.save("synthetic-passphrase", for: id, kind: .privateKeyPassphrase)
        try store.delete(id, kind: .sshPassword)
        #expect(!store.contains(id, kind: .sshPassword))
        #expect(store.contains(id, kind: .privateKeyPassphrase))
        try store.delete(id, kind: .sshPassword)
    }
}
#endif
