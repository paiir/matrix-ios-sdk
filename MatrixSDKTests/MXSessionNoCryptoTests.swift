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

class MXSessionNoCryptoTests: XCTestCase {

    private let userId = "@nocrypto:domain"
    private var session: MXSession?
    private var enableCryptoWhenStartingMXSession = false

    override func setUp() {
        super.setUp()
        // Even when an app still asks for crypto, the session must not build it
        enableCryptoWhenStartingMXSession = MXSDKOptions.sharedInstance().enableCryptoWhenStartingMXSession
        MXSDKOptions.sharedInstance().enableCryptoWhenStartingMXSession = true
    }

    override func tearDown() {
        session?.close()
        session = nil
        MXSDKOptions.sharedInstance().enableCryptoWhenStartingMXSession = enableCryptoWhenStartingMXSession
        if let url = try? MXCryptoMachineStore.storeURL(for: userId) {
            try? FileManager.default.removeItem(at: url)
        }
        super.tearDown()
    }

    func testSessionCryptoStaysNilAfterStart() throws {
        // A crypto store left by a previous app version
        let legacyStoreURL = try MXCryptoMachineStore.storeURL(for: userId)
        try FileManager.default.createDirectory(at: legacyStoreURL, withIntermediateDirectories: true)

        let credentials = MXCredentials(homeServer: "https://localhost:1", userId: userId, accessToken: "token")
        credentials.deviceId = "DEVICE"
        let restClient = MXRestClientStub(credentials: credentials)
        let session = try XCTUnwrap(MXSession(matrixRestClient: restClient))
        self.session = session

        let storeReady = expectation(description: "store ready")
        session.setStore(MXMemoryStore()) { response in
            XCTAssertTrue(response.isSuccess, "setStore failed: \(String(describing: response.error))")
            storeReady.fulfill()
        }
        wait(for: [storeReady], timeout: 10)
        XCTAssertNil(session.crypto)

        session.start { _ in }
        XCTAssertNil(session.crypto)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyStoreURL.path), "start must delete the legacy crypto store")

        let backgroundSyncService = MXBackgroundSyncService(withCredentials: credentials)
        let properties = Mirror(reflecting: backgroundSyncService).children.compactMap { $0.label }
        XCTAssertFalse(properties.contains("crypto"))
    }
}
