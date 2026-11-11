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
/// Crypto is no longer initialised, so the Rust crypto store (`MXCryptoStore/<userId>`)
/// and the legacy Realm crypto store (`MXRealmCryptoStore/<userId>.realm`) are dead data.
@objcMembers
public class MXLegacyCryptoCleanup: NSObject {

    private static let log = MXNamedLog(name: "MXLegacyCryptoCleanup")

    private static let cryptoMachineStoreFolder = "MXCryptoStore"
    private static let realmCryptoStoreFolder = "MXRealmCryptoStore"
    private static let realmFileSuffixes = ["", ".lock", ".note", ".management"]

    /// Delete the legacy crypto stores of the given user.
    ///
    /// - Parameter userId: the user whose crypto stores must be deleted.
    /// - Returns: `true` if at least one store item existed and was deleted.
    @objc(deleteStoreIfPresentForUserId:)
    @discardableResult
    public static func deleteStoreIfPresent(for userId: String) -> Bool {
        guard !userId.isEmpty else {
            return false
        }

        var deleted = false
        for url in legacyStoreURLs(for: userId) where FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
                deleted = true
            } catch {
                log.error("Failed deleting legacy crypto store item", context: error)
            }
        }
        if deleted {
            log.debug("Deleted legacy crypto stores")
        }
        return deleted
    }

    private static func legacyStoreURLs(for userId: String) -> [URL] {
        var urls = [URL]()
        if let cryptoMachineFolder = cryptoMachineStoreFolderURL() {
            urls.append(cryptoMachineFolder.appendingPathComponent(userId))
        }

        if let realmFolder = realmCryptoStoreFolderURL() {
            for realmFileName in ["\(userId).realm", "\(userId).readonly.realm"] {
                for suffix in realmFileSuffixes {
                    urls.append(realmFolder.appendingPathComponent(realmFileName + suffix))
                }
            }
        }
        return urls
    }

    /// Same location as the removed `MXCryptoMachineStore storeURL(for:)` parent folder.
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
