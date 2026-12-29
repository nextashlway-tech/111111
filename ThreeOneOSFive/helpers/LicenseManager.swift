import Foundation
import SwiftUI
import UIKit
import CryptoKit
import Security
import Darwin

struct CreatedVaroxaKey: Identifiable {
    let id = UUID()
    let key: String
    let expiresAt: String?
    let maxDevices: Int?
}

enum VaroxaStringVault {
    static let m3sbAPIBaseURL = "https://api.m3sbcheats.com"
    static let m3sbVerifyPath = "/api/sdk/verify"
    static let varoxaDashClientSessionURL = "https://api.m3sbcheats.com/session"
    static let varoxaCreateKeyPath = "/keys/create"

    static let packageID = 207
    static let packageName = "NEXTASH"
    static let packageToken = "f04cdb796328de9160776959152527945e86c7cbf020c226723559c990ee"
    static let hmacSecret = "78eab6269766a7803a2ec0c66a80508d54499bb59ac569c198fe098eb2c996f3"
    static let signatureVersion = 3
    static let targetBundleID = "com.varoxa.external"

    static let responsePublicKeys: [String: String] = [
        "rs1": "cG9ZnwV1veHFvE-0DilDILO6EHGgH0NS1J-bT3KO9rA",
        "rs2": "X8mO8VvlIQRH29NMKBGhZPUbKzcbhjPJrt11UFijWuA"
    ]
}

enum VaroxaDigest {
    static func hex(_ data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    static func sha256Hex(_ value: String) -> String {
        hex(Data(value.utf8))
    }

    static func hmacSHA256Hex(message: String, secret: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let authCode = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
        return Data(authCode)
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

private enum M3SBVerifySigner {
    static let responseFields = [
        "valid", "status", "license", "device_hash",
        "expires_at", "devices_left", "allow_inject", "ts"
    ]

    static func makeNonce() -> String {
        var random = [UInt8](repeating: 0, count: 18)
        _ = SecRandomCopyBytes(kSecRandomDefault, random.count, &random)
        return Data(random).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64URLData(_ value: String) -> Data? {
        var raw = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        raw += String(repeating: "=", count: (4 - raw.count % 4) % 4)
        return Data(base64Encoded: raw)
    }

    static func canonicalPayload(_ json: [String: Any]) -> String {
        responseFields.map { field -> String in
            guard let v = json[field], !(v is NSNull) else { return "\(field)=" }
            if CFGetTypeID(v as CFTypeRef) == CFBooleanGetTypeID() {
                return "\(field)=\(((v as? Bool) ?? false) ? "true" : "false")"
            }
            if let n = v as? NSNumber {
                return "\(field)=\(n.stringValue)"
            }
            return "\(field)=\(v)"
        }.joined(separator: "&")
    }

    static func verifyResponseV4(
        json: [String: Any],
        method: String,
        path: String,
        bodyHash: String,
        nonce: String,
        token: String,
        key: String,
        deviceID: String
    ) -> Bool {
        guard let version = json["response_signature_version"] as? Int, version == 4,
              let keyId = json["response_key_id"] as? String,
              let configuredKey = VaroxaStringVault.responsePublicKeys[keyId],
              let signature = json["response_signature"] as? String,
              let signatureData = base64URLData(signature),
              let publicKeyData = base64URLData(configuredKey),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData) else {
            return false
        }

        let canonical = [
            "M3SB-API-RESPONSE-SIGNATURE-V4",
            keyId,
            method.uppercased(),
            path,
            bodyHash,
            nonce,
            token,
            key,
            deviceID,
            canonicalPayload(json)
        ].joined(separator: "\n")

        return publicKey.isValidSignature(signatureData, for: Data(canonical.utf8))
    }

    static func hardwareModelIdentifier() -> String {
        var info = utsname()
        uname(&info)
        var chars = [CChar]()
        for child in Mirror(reflecting: info.machine).children {
            if let c = child.value as? CChar {
                if c == 0 { break }
                chars.append(c)
            }
        }
        let uChars = chars.map { UInt8(bitPattern: $0) }
        let decoded = String(bytes: uChars, encoding: .utf8) ?? ""
        return decoded.isEmpty ? AppInfo.machineName : decoded
    }
}

@MainActor
final class LicenseManager: ObservableObject {
    @Published var isActive: Bool = false
    @Published var isBusy: Bool = false
    @Published var statusMessage: String?
    @Published var message: String?
    @Published var expirationDate: Date?
    @Published var hasExpiryInformation: Bool = false
    @Published var expiryDateWasProvided: Bool = false
    @Published var lastCheckAttemptAt: Date?
    @Published var clientSessionRevision: Int = 0
    @Published var isCreatingKey: Bool = false
    @Published var keyManagementMessage: String?
    @Published var lastCreatedKey: CreatedVaroxaKey?

    private let savedKeyDefaultsKey = "varoxa.savedLicenseKey"
    private let sessionTokenDefaultsKey = "varoxa.clientSessionToken"
    private var silentCheckTask: Task<Void, Never>?

    var hasRememberedKey: Bool {
        guard let key = rememberedKey() else { return false }
        return !key.isEmpty
    }

    init() {
        if let saved = rememberedKey(), !saved.isEmpty {
            isActive = true
        }
    }

    private func setStatus(_ text: String?) {
        statusMessage = text
        message = text
    }

    func rememberedKey() -> String? {
        let value = UserDefaults.standard.string(forKey: savedKeyDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty == false) ? value : nil
    }

    func clientSessionToken() -> String? {
        let token = UserDefaults.standard.string(forKey: sessionTokenDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (token?.isEmpty == false) ? token : rememberedKey()
    }

    func beginLaunchSession() {
        silentCheckTask?.cancel()
        silentCheckTask = Task { [weak self] in
            guard let self else { return }
            await self.performVerify(key: self.rememberedKey(), silent: true)
        }
    }

    func cancelPendingSilentCheck() {
        silentCheckTask?.cancel()
        silentCheckTask = nil
    }

    func activate(key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            setStatus("Please enter a valid license key.")
            return
        }
        silentCheckTask?.cancel()
        silentCheckTask = Task { [weak self] in
            await self?.performVerify(key: trimmed, silent: false)
        }
    }

    func deactivate() {
        silentCheckTask?.cancel()
        silentCheckTask = nil
        UserDefaults.standard.removeObject(forKey: savedKeyDefaultsKey)
        UserDefaults.standard.removeObject(forKey: sessionTokenDefaultsKey)
        isActive = false
        expirationDate = nil
        hasExpiryInformation = false
        expiryDateWasProvided = false
        setStatus(nil)
        clientSessionRevision &+= 1
    }

    private func applyV3Signing(
        to request: inout URLRequest,
        method: String,
        path: String,
        bodyDict: [String: Any],
        token: String,
        key: String,
        deviceID: String
    ) {
        let now = String(Int(Date().timeIntervalSince1970))
        let nonce = M3SBVerifySigner.makeNonce()
        let bodyData = (try? JSONSerialization.data(
            withJSONObject: bodyDict,
            options: [.sortedKeys, .withoutEscapingSlashes]
        )) ?? Data()
        let bodyHash = VaroxaDigest.hex(bodyData)

        let canonical = [
            "M3SB-API-SIGNATURE-V3",
            method.uppercased(),
            path,
            now,
            nonce,
            bodyHash,
            token,
            key,
            deviceID
        ].joined(separator: "\n")

        let signature = VaroxaDigest.hmacSHA256Hex(message: canonical, secret: VaroxaStringVault.hmacSecret)

        request.httpMethod = method.uppercased()
        request.httpBody = bodyData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("M3SB API/3.0 (iOS)", forHTTPHeaderField: "X-M3SB-Client")
        request.setValue("3", forHTTPHeaderField: "X-M3SB-Signature-Version")
        request.setValue(now, forHTTPHeaderField: "X-M3SB-Timestamp")
        request.setValue(nonce, forHTTPHeaderField: "X-M3SB-Nonce")
        request.setValue(bodyHash, forHTTPHeaderField: "X-M3SB-Body-SHA256")
        request.setValue(signature, forHTTPHeaderField: "X-M3SB-Signature")
    }

    func createKey(customKey: String?, durationDays: Int, maxDevices: Int) {
        guard !isCreatingKey else { return }
        guard let baseURL = URL(string: VaroxaStringVault.m3sbAPIBaseURL) else {
            keyManagementMessage = "Invalid API base URL."
            return
        }

        isCreatingKey = true
        keyManagementMessage = nil

        Task {
            defer { isCreatingKey = false }
            do {
                let path = VaroxaStringVault.varoxaCreateKeyPath.hasPrefix("/")
                    ? VaroxaStringVault.varoxaCreateKeyPath
                    : "/" + VaroxaStringVault.varoxaCreateKeyPath
                let endpoint = baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
                var request = URLRequest(url: endpoint)
                request.timeoutInterval = 15

                let devID = deviceIdentifier()
                var body: [String: Any] = [
                    "duration_days": durationDays,
                    "max_devices": maxDevices,
                    "device_id": devID,
                    "package_id": VaroxaStringVault.packageID,
                    "package_name": VaroxaStringVault.packageName,
                    "token": VaroxaStringVault.packageToken,
                    "bundle_id": activeBundleID()
                ]
                if let customKey, !customKey.isEmpty {
                    body["key"] = customKey
                }

                applyV3Signing(
                    to: &request,
                    method: "POST",
                    path: path,
                    bodyDict: body,
                    token: VaroxaStringVault.packageToken,
                    key: customKey ?? "",
                    deviceID: devID
                )

                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    keyManagementMessage = "No HTTP response from server."
                    return
                }
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                if (200..<300).contains(http.statusCode) {
                    let generatedKey = (json?["key"] as? String)
                        ?? (json?["license_key"] as? String)
                        ?? customKey
                        ?? ""
                    if generatedKey.isEmpty {
                        keyManagementMessage = "Key created on server."
                    } else {
                        let exp = (json?["expires_at"] as? String) ?? (json?["expiry"] as? String)
                        let devices = (json?["max_devices"] as? Int) ?? maxDevices
                        lastCreatedKey = CreatedVaroxaKey(key: generatedKey, expiresAt: exp, maxDevices: devices)
                        keyManagementMessage = "Key added successfully."
                    }
                } else {
                    keyManagementMessage = (json?["message"] as? String)
                        ?? (json?["error"] as? String)
                        ?? "Server rejected request (\(http.statusCode))."
                }
            } catch {
                keyManagementMessage = error.localizedDescription
            }
        }
    }

    private func performVerify(key: String?, silent: Bool) async {
        guard let key, !key.isEmpty else {
            if !silent {
                setStatus("Please enter a license key.")
            }
            return
        }

        if !silent {
            isBusy = true
            setStatus(nil)
        }
        lastCheckAttemptAt = Date()
        defer {
            if !silent {
                isBusy = false
            }
        }

        guard let baseURL = URL(string: VaroxaStringVault.m3sbAPIBaseURL) else {
            if !silent {
                setStatus("Invalid API server URL.")
            }
            return
        }

        do {
            let verifyPath = VaroxaStringVault.m3sbVerifyPath.hasPrefix("/")
                ? VaroxaStringVault.m3sbVerifyPath
                : "/" + VaroxaStringVault.m3sbVerifyPath
            guard let url = URL(string: baseURL.absoluteString + verifyPath) else {
                if !silent {
                    setStatus("Invalid verify URL.")
                }
                return
            }

            let devID = deviceIdentifier()
            let payload: [String: Any] = [
                "token": VaroxaStringVault.packageToken,
                "key": key,
                "device_id": devID,
                "udid": VaroxaDigest.sha256Hex(devID),
                "device_name": UIDevice.current.name,
                "system_info": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
                "os_info": UIDevice.current.systemVersion,
                "model_identifier": M3SBVerifySigner.hardwareModelIdentifier(),
                "dylibs": "0",
                "dylib_names": [String](),
                "bundle_id": activeBundleID()
            ]

            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            applyV3Signing(
                to: &request,
                method: "POST",
                path: verifyPath,
                bodyDict: payload,
                token: VaroxaStringVault.packageToken,
                key: key,
                deviceID: devID
            )

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                if !silent {
                    setStatus("Invalid server response.")
                }
                return
            }

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                if !silent {
                    setStatus("Empty or invalid JSON response.")
                }
                return
            }

            let bodyHash = request.value(forHTTPHeaderField: "X-M3SB-Body-SHA256") ?? ""
            let nonce = request.value(forHTTPHeaderField: "X-M3SB-Nonce") ?? ""

            if json["response_signature"] != nil {
                let sigOK = M3SBVerifySigner.verifyResponseV4(
                    json: json,
                    method: "POST",
                    path: verifyPath,
                    bodyHash: bodyHash,
                    nonce: nonce,
                    token: VaroxaStringVault.packageToken,
                    key: key,
                    deviceID: devID
                )
                if !sigOK {
                    if !silent {
                        setStatus("Server response failed signature verification.")
                    }
                    return
                }
            }

            let statusStr = (json["status"] as? String)?.lowercased()
            let validFlag = (json["valid"] as? Bool) ?? false
            let isAllowed = (200..<300).contains(http.statusCode)
                && validFlag
                && statusStr != "expired"
                && statusStr != "banned"

            if isAllowed {
                UserDefaults.standard.set(key, forKey: savedKeyDefaultsKey)
                if let token = (json["session_token"] as? String) ?? (json["token"] as? String), !token.isEmpty {
                    UserDefaults.standard.set(token, forKey: sessionTokenDefaultsKey)
                }
                parseExpiration(from: json)
                isActive = true
                setStatus(nil)
                clientSessionRevision &+= 1
            } else {
                let serverMsg = (json["message"] as? String)
                    ?? (json["error"] as? String)
                    ?? "License key is invalid, expired, or not allowed."
                if !silent {
                    setStatus(serverMsg)
                }
                if http.statusCode == 401 || http.statusCode == 403 || json["valid"] as? Bool == false {
                    deactivate()
                }
            }
        } catch {
            if !silent {
                setStatus(error.localizedDescription)
            }
        }
    }

    private func parseExpiration(from json: [String: Any]) {
        let rawExpiry = json["expires_at"] ?? json["expiration"] ?? json["expiresAt"] ?? json["exp"]
        guard let rawExpiry else {
            hasExpiryInformation = true
            expiryDateWasProvided = false
            expirationDate = nil
            return
        }

        hasExpiryInformation = true
        expiryDateWasProvided = true

        if let timestamp = rawExpiry as? TimeInterval {
            expirationDate = Date(timeIntervalSince1970: timestamp > 1e11 ? timestamp / 1000.0 : timestamp)
            return
        }
        if let str = rawExpiry as? String {
            let iso = ISO8601DateFormatter()
            if let date = iso.date(from: str) {
                expirationDate = date
                return
            }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSSZ", "yyyy-MM-dd"] {
                formatter.dateFormat = format
                if let date = formatter.date(from: str) {
                    expirationDate = date
                    return
                }
            }
        }
        expirationDate = nil
    }

    private func activeBundleID() -> String {
        let bundle = Bundle.main.bundleIdentifier
        if let bundle, !bundle.isEmpty {
            return bundle
        }
        return VaroxaStringVault.targetBundleID
    }

    private func deviceIdentifier() -> String {
        if let vendor = UIDevice.current.identifierForVendor?.uuidString, !vendor.isEmpty {
            return vendor
        }
        return AppInfo.machineName
    }
}
