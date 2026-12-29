import Foundation
import CryptoKit

enum VaroxaStringVault {
    static let m3sbAPIBaseURL = "https://api.m3sbcheats.com"
    static let m3sbVerifyPath = "/api/verify"
    static let varoxaDashClientSessionURL = "https://api.m3sbcheats.com/session"
    static let varoxaCreateKeyPath = "/keys/create"
}

enum VaroxaDigest {
    static func hex(_ data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

struct VaroxaReleasePolicy {
    let minimumBuild: Int
    let downloadURL: URL?
    let displayUpdateMessage: String
}

enum VaroxaRemoteSync {
    static func fetchReleasePolicy() async throws -> VaroxaReleasePolicy? {
        guard let baseURL = URL(string: VaroxaStringVault.m3sbAPIBaseURL) else {
            return nil
        }
        let policyURL = baseURL.appendingPathComponent("release-policy")
        let (data, response) = try await URLSession.shared.data(from: policyURL)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return nil
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let minBuild = json["minimum_build"] as? Int ?? 0
        let urlString = json["download_url"] as? String
        let downloadURL = urlString.flatMap { URL(string: $0) }
        let message = (json["message"] as? String) ?? "IPA UPDATED, PLEASE DOWNLOAD NEW VERSION"
        return VaroxaReleasePolicy(
            minimumBuild: minBuild,
            downloadURL: downloadURL,
            displayUpdateMessage: message
        )
    }

    static func validImageURL(for remote: RemotePatch) -> URL? {
        let mirror = Mirror(reflecting: remote)
        for child in mirror.children {
            guard let label = child.label?.lowercased(),
                  label.contains("image") || label.contains("icon") || label.contains("url") else {
                continue
            }
            if let url = child.value as? URL, url.scheme?.hasPrefix("http") == true {
                return url
            }
            if let str = child.value as? String,
               let url = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines)),
               url.scheme?.hasPrefix("http") == true {
                return url
            }
        }
        return nil
    }
}

extension PatchProjectStore {
    func syncVaroxaRemote(sessionToken: String?, showCompletionAlert: Bool) {
        _ = sessionToken
        _ = showCompletionAlert
        refreshBundledPackages()
    }
}
