import Foundation

enum VaroxaStringVault {
    static let m3sbAPIBaseURL = "https://api.m3sbcheats.com"
    static let m3sbVerifyPath = "/api/sdk/verify"
    static let varoxaDashClientSessionURL = "https://api.m3sbcheats.com"
    static let varoxaCreateKeyPath = "/api/keys/create"
}

struct VaroxaReleasePolicy: Decodable {
    let minimumBuild: Int
    let downloadURL: URL?
    let updateMessage: String?

    enum CodingKeys: String, CodingKey {
        case minimumBuild = "minimum_build"
        case downloadURL = "download_url"
        case updateMessage = "update_message"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        minimumBuild = (try? container.decode(Int.self, forKey: .minimumBuild)) ?? 0
        if let rawURL = try? container.decode(String.self, forKey: .downloadURL),
           let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
           !rawURL.isEmpty {
            downloadURL = url
        } else {
            downloadURL = nil
        }
        updateMessage = try? container.decode(String.self, forKey: .updateMessage)
    }

    var displayUpdateMessage: String {
        let trimmed = updateMessage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "IPA UPDATED, PLEASE DOWNLOAD NEW VERSION" : trimmed
    }
}

struct RemotePatch: Codable, Identifiable {
    let id: String
    let name: String
    let filename: String
    let sha256: String
    let bundle_id: String
    let target_path: String
    let target_paths: [String]?
    let category: String?
    let version: String
    let download_url: String
    let image_url: String?
    let status_text: String?
    let sort_order: Int?
    let game: String
    let enabled: Bool
    let paused: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case filename
        case sha256
        case bundle_id
        case target_path
        case target_paths
        case category
        case version
        case download_url
        case image_url
        case status_text
        case sort_order
        case game
        case enabled
        case paused
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? container.decode(String.self, forKey: .name)) ?? "PATCH"
        filename = (try? container.decode(String.self, forKey: .filename)) ?? "\(name).3105"
        sha256 = (try? container.decode(String.self, forKey: .sha256)) ?? ""
        bundle_id = (try? container.decode(String.self, forKey: .bundle_id)) ?? "com.dts.freefireth"
        target_path = (try? container.decode(String.self, forKey: .target_path)) ?? ""
        target_paths = try? container.decode([String].self, forKey: .target_paths)
        category = try? container.decode(String.self, forKey: .category)
        version = (try? container.decode(String.self, forKey: .version)) ?? "1.0"
        download_url = (try? container.decode(String.self, forKey: .download_url)) ?? ""
        image_url = try? container.decode(String.self, forKey: .image_url)
        status_text = try? container.decode(String.self, forKey: .status_text)
        sort_order = try? container.decode(Int.self, forKey: .sort_order)
        game = (try? container.decode(String.self, forKey: .game)) ?? (bundle_id == "com.dts.freefiremax" ? "max" : "normal")
        enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? true
        paused = (try? container.decode(Bool.self, forKey: .paused)) ?? false
    }

    var normalizedCategory: String {
        let raw = (category ?? "aim").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw.contains("skin") { return "skin" }
        if raw.contains("weap") { return "weapons" }
        if raw.contains("body") || raw.contains("holo") { return "body" }
        if raw.contains("esp") { return "esp" }
        return raw.isEmpty ? "aim" : raw
    }

    var normalizedOrder: Int {
        sort_order ?? 1000
    }

    var normalizedStatus: String {
        let trimmed = (status_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed.uppercased() }
        if paused { return "PAUSED" }
        return enabled ? "ACTIVE" : "DISABLED"
    }

    var displayStatusText: String {
        (status_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var normalizedTargetPaths: [String] {
        var paths: [String] = []
        if !target_path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            paths.append(target_path)
        }
        if let extra = target_paths {
            for item in extra where !item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if !paths.contains(item) {
                    paths.append(item)
                }
            }
        }
        return paths
    }
}

struct VaroxaRemoteManifest: Decodable {
    let global_paused: Bool
    let patches: [RemotePatch]
    let all_patches: [RemotePatch]?
    let package_passwords: [String]?

    enum CodingKeys: String, CodingKey {
        case global_paused
        case patches
        case all_patches
        case package_passwords
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        global_paused = (try? container.decode(Bool.self, forKey: .global_paused)) ?? false
        patches = (try? container.decode([RemotePatch].self, forKey: .patches)) ?? []
        all_patches = try? container.decode([RemotePatch].self, forKey: .all_patches)
        package_passwords = try? container.decode([String].self, forKey: .package_passwords)
    }
}

enum ManifestHTTPError: Error {
    case unauthorized
    case statusCode(Int)
}

enum VaroxaRemoteSync {
    private static var baseURLString: String {
        let raw = VaroxaStringVault.varoxaDashClientSessionURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasSuffix("/") {
            return String(raw.dropLast())
        }
        return raw.isEmpty ? "https://api.m3sbcheats.com" : raw
    }

    static func validImageURL(for remote: RemotePatch) -> URL? {
        guard let raw = remote.image_url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        if let direct = URL(string: raw), direct.scheme != nil {
            return direct
        }
        let cleaned = raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
        return URL(string: "\(baseURLString)/\(cleaned)")
    }

    static func fetchReleasePolicy() async throws -> VaroxaReleasePolicy {
        guard let url = URL(string: "\(baseURLString)/release-policy") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(VaroxaReleasePolicy.self, from: data)
    }

    static func fetchManifest(sessionToken: String) async throws -> VaroxaRemoteManifest {
        guard let url = URL(string: "\(baseURLString)/manifest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(sessionToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ManifestHTTPError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ManifestHTTPError.statusCode(http.statusCode)
        }
        return try JSONDecoder().decode(VaroxaRemoteManifest.self, from: data)
    }

    static func downloadPackageFile(
        for remote: RemotePatch,
        sessionToken: String,
        using session: URLSession,
        into directory: URL
    ) async throws -> URL {
        let resolvedURL: URL?
        if let direct = URL(string: remote.download_url.trimmingCharacters(in: .whitespacesAndNewlines)),
           direct.scheme != nil {
            resolvedURL = direct
        } else {
            let cleanedPath = remote.download_url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let pathPart = cleanedPath.isEmpty ? "patches/\(remote.id)/download" : cleanedPath
            resolvedURL = URL(string: "\(baseURLString)/\(pathPart)")
        }

        guard let url = resolvedURL else {
            throw PatchPackageError.remoteImportFailed
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(sessionToken)", forHTTPHeaderField: "Authorization")

        let (tempURL, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: tempURL)
            throw PatchPackageError.remoteImportFailed
        }

        let safeFilename = remote.filename.isEmpty ? "\(remote.id).3105" : remote.filename
        let destination = directory.appendingPathComponent(safeFilename)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }
}
