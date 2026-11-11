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

import Foundation
import Realm

/// Deletes the end-to-end encryption stores left on disk by previous app versions.
///
/// Crypto is no longer initialised, so the Rust crypto stores (`MXCryptoStore/`) and the
/// legacy Realm crypto stores (`MXRealmCryptoStore/`) of every user who ever logged in are dead data.
@objcMembers
public class MXLegacyCryptoCleanup: NSObject {

    private static let log = MXNamedLog(name: "MXLegacyCryptoCleanup")

    private static let cryptoMachineStoreFolder = "MXCryptoStore"
    private static let realmCryptoStoreFolder = "MXRealmCryptoStore"

    /// Delete the legacy crypto stores of all users.
    ///
    /// The whole `MXCryptoStore/` and `MXRealmCryptoStore/` folders are removed, not only those of `userId`,
    /// so stores of accounts that logged out before the upgrade are wiped too.
    ///
    /// - Parameter userId: the user starting a session; the cleanup is skipped if it is empty.
    /// - Returns: `true` if at least one store folder existed and was deleted.
    @objc(deleteStoreIfPresentForUserId:)
    @discardableResult
    public static func deleteStoreIfPresent(for userId: String) -> Bool {
        guard !userId.isEmpty else {
            return false
        }

        var deleted = false
        for url in legacyStoreFolderURLs() where FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
                deleted = true
            } catch {
                log.error("Failed deleting legacy crypto store folder", context: error)
            }
        }
        if deleted {
            log.debug("Deleted legacy crypto stores")
        }
        return deleted
    }

    private static func legacyStoreFolderURLs() -> [URL] {
        [cryptoMachineStoreFolderURL(), realmCryptoStoreFolderURL()].compactMap { $0 }
    }

    /// Same location as the removed `MXCryptoMachineStore` root folder (parent of `storeURL(for:)`).
    private static func cryptoMachineStoreFolderURL() -> URL? {
        let container: URL
        if let sharedContainerURL = FileManager.default.applicationGroupContainerURL() {
            container = sharedContainerURL
        } else if let url = platformDirectoryURL() {
            container = url
        } else {
            return nil
        }
        return container.appendingPathComponent(cryptoMachineStoreFolder)
    }

    private static func platformDirectoryURL() -> URL? {
        #if os(OSX)
        guard
            let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
            let identifier = Bundle.main.bundleIdentifier
        else {
            return nil
        }
        return applicationSupport.appendingPathComponent(identifier)
        #else
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        #endif
    }

    /// Same location as the removed `MXRealmCryptoStore storeFolderURL`.
    private static func realmCryptoStoreFolderURL() -> URL? {
        if let sharedContainerURL = FileManager.default.applicationGroupContainerURL() {
            return sharedContainerURL.appendingPathComponent(realmCryptoStoreFolder)
        }
        return RLMRealmConfiguration.default().fileURL?
            .deletingLastPathComponent()
            .appendingPathComponent(realmCryptoStoreFolder)
    }
}
