//
// Copyright 2026 Pinderis
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//

import XCTest
import Realm
@testable import MatrixSDK

class MXLegacyCryptoCleanupTests: XCTestCase {

    private let userId = "@t:p"
    private let otherUserId = "@other:p"

    /// Location the removed Rust crypto store used: `<app group or documents>/MXCryptoStore/<userId>`.
    static func legacyCryptoMachineStoreURL(for userId: String) throws -> URL {
        let container: URL
        if let sharedContainerURL = FileManager.default.applicationGroupContainerURL() {
            container = sharedContainerURL
        } else {
            container = try XCTUnwrap(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first)
        }
        return container
            .appendingPathComponent("MXCryptoStore")
            .appendingPathComponent(userId)
    }

    /// Location the removed Realm crypto store used: `<app group or default realm dir>/MXRealmCryptoStore`.
    private func legacyRealmCryptoStoreFolderURL() throws -> URL {
        if let sharedContainerURL = FileManager.default.applicationGroupContainerURL() {
            return sharedContainerURL.appendingPathComponent("MXRealmCryptoStore")
        }
        return try XCTUnwrap(RLMRealmConfiguration.default().fileURL)
            .deletingLastPathComponent()
            .appendingPathComponent("MXRealmCryptoStore")
    }

    override func tearDown() {
        for id in [userId, otherUserId] {
            if let url = try? Self.legacyCryptoMachineStoreURL(for: id) {
                try? FileManager.default.removeItem(at: url)
            }
            if let folder = try? legacyRealmCryptoStoreFolderURL() {
                for name in ["\(id).realm", "\(id).realm.lock", "\(id).readonly.realm"] {
                    try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
                }
            }
        }
        super.tearDown()
    }

    func testDeleteStoreRemovesRealLayout() throws {
        let storeURL = try Self.legacyCryptoMachineStoreURL(for: userId)
        try FileManager.default.createDirectory(at: storeURL, withIntermediateDirectories: true)
        let sqliteURL = storeURL.appendingPathComponent("matrix-sdk-crypto.sqlite3")
        XCTAssertTrue(FileManager.default.createFile(atPath: sqliteURL.path, contents: Data("db".utf8)))

        XCTAssertTrue(MXLegacyCryptoCleanup.deleteStoreIfPresent(for: userId))

        XCTAssertFalse(FileManager.default.fileExists(atPath: sqliteURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.path))
        XCTAssertFalse(MXLegacyCryptoCleanup.deleteStoreIfPresent(for: userId))
    }

    func testDeleteStoreRemovesRealmCryptoStore() throws {
        let folder = try legacyRealmCryptoStoreFolderURL()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let realmURLs = ["\(userId).realm", "\(userId).realm.lock", "\(userId).readonly.realm"]
            .map { folder.appendingPathComponent($0) }
        for url in realmURLs {
            XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: Data("realm".utf8)))
        }

        XCTAssertTrue(MXLegacyCryptoCleanup.deleteStoreIfPresent(for: userId))

        for url in realmURLs {
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "\(url.lastPathComponent) must be deleted")
        }
        XCTAssertFalse(MXLegacyCryptoCleanup.deleteStoreIfPresent(for: userId))
    }

    func testDeleteStoreRemovesOtherUsersStores() throws {
        let otherStoreURL = try Self.legacyCryptoMachineStoreURL(for: otherUserId)
        try FileManager.default.createDirectory(at: otherStoreURL, withIntermediateDirectories: true)
        let otherSqliteURL = otherStoreURL.appendingPathComponent("matrix-sdk-crypto.sqlite3")
        XCTAssertTrue(FileManager.default.createFile(atPath: otherSqliteURL.path, contents: Data("db".utf8)))

        let realmFolder = try legacyRealmCryptoStoreFolderURL()
        try FileManager.default.createDirectory(at: realmFolder, withIntermediateDirectories: true)
        let otherRealmURL = realmFolder.appendingPathComponent("\(otherUserId).realm")
        XCTAssertTrue(FileManager.default.createFile(atPath: otherRealmURL.path, contents: Data("realm".utf8)))

        XCTAssertTrue(MXLegacyCryptoCleanup.deleteStoreIfPresent(for: userId))

        XCTAssertFalse(FileManager.default.fileExists(atPath: otherStoreURL.path), "another user's crypto store must be deleted")
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherStoreURL.deletingLastPathComponent().path), "MXCryptoStore must be deleted")
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherRealmURL.path), "another user's realm crypto store must be deleted")
        XCTAssertFalse(FileManager.default.fileExists(atPath: realmFolder.path), "MXRealmCryptoStore must be deleted")
        XCTAssertFalse(MXLegacyCryptoCleanup.deleteStoreIfPresent(for: userId))
    }
}
