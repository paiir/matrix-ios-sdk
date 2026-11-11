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
@testable import MatrixSDK

class MXLegacyCryptoCleanupTests: XCTestCase {

    private let userId = "@t:p"

    override func tearDown() {
        if let url = try? MXCryptoMachineStore.storeURL(for: userId) {
            try? FileManager.default.removeItem(at: url)
        }
        super.tearDown()
    }

    func testDeleteStoreRemovesRealLayout() throws {
        let storeURL = try MXCryptoMachineStore.storeURL(for: userId)
        try FileManager.default.createDirectory(at: storeURL, withIntermediateDirectories: true)
        let sqliteURL = storeURL.appendingPathComponent("matrix-sdk-crypto.sqlite3")
        XCTAssertTrue(FileManager.default.createFile(atPath: sqliteURL.path, contents: Data("db".utf8)))

        XCTAssertTrue(MXLegacyCryptoCleanup.deleteStoreIfPresent(for: userId))

        XCTAssertFalse(FileManager.default.fileExists(atPath: sqliteURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.path))
        XCTAssertFalse(MXLegacyCryptoCleanup.deleteStoreIfPresent(for: userId))
    }
}
