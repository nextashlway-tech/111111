import SwiftUI
import UIKit
import AVFoundation

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appLanguage) private var appLanguage
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var licenseManager: LicenseManager
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @State private var profileKeyText = ""
    @State private var isProfileKeyVisible = false
    @State private var remoteSyncTask: Task<Void, Never>?
    @State private var fileSafety: [String: Bool] = [:]
    @StateObject private var patchStore = PatchProjectStore()
    @State private var patchOperationBusy = false
    @State private var injectingRemotePatchKey: String?
    @State private var restoringPatchKey: String?
    @State private var patchEnabled: [String: Bool] = [:]
    @State private var activeQuickOptions: [String: String] = [:]
    @State private var restoringQuickOptionKey: String?
    @State private var lastActivatedBannerText = "AIM HEAD ACTIVATED"
    @State private var isAimActivationNoticeVisible = false
    @State private var patchDiagnosticText: String? = nil
    @State private var aimActivationNoticeID = UUID()
    @State private var selectedAppTab = 0
    @State private var tabContentOpacity = 1.0
    @State private var rainbowTick = 0
    @AppStorage(AppTheme.rainbowKey) private var rainbowEnabled = false
    @AppStorage("varoxa.selectedPatchGame") private var selectedPatchGame = "normal"
    @AppStorage("varoxa.selectedBodyWeaponsCategory") private var selectedBodyWeaponsCategory = "body"
    @AppStorage("keepPatchesActiveAfterExit") private var keepPatchesActiveAfterExit = true
    private let fileNames: [String] = []
    private let normalPatchFiles: [String] = []
    private let maxPatchFiles: [String] = []

    private let aimTargetPaths: [String] = [
        "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.dPZCmLmuumo4oaLW5H6oNbHz1EI~3D"
    ]

    private let bodyTargetPaths: [String] = [
        "Documents/contentcache/Optional/ios/optionalavatarres/gameassetbundles/optionalavatarres_commonab_shader.huQJngnFgzzlKb4FSl7L9fg0arE~3D"
    ]

    private let weaponsTargetPaths: [String] = [
        "Documents/contentcache/Optional/ios/gameassetbundles/shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D"
    ]

    private func targetPaths(for group: String) -> [String] {
        switch group.lowercased() {
        case "aim":
            return aimTargetPaths
        case "body":
            return bodyTargetPaths
        case "weapons":
            return weaponsTargetPaths
        case "hologram":
            return selectedBodyWeaponsCategory.lowercased() == "weapons" ? weaponsTargetPaths : bodyTargetPaths
        case "skin":
            return []
        default:
            return []
        }
    }

    private func matchesGroupPaths(_ item: PatchLibraryItem, group: String) -> Bool {
        let targets = targetPaths(for: group)
        guard !targets.isEmpty else { return true }
        let paths = projectPaths(item).map { $0.lowercased() }
        return targets.contains { target in
            let lowerTarget = target.lowercased()
            return paths.contains { p in
                p.contains(lowerTarget) || lowerTarget.contains(p)
            }
        }
    }

    private var selectedPatchBundleID: String {
        selectedPatchGame == "max" ? "com.dts.freefiremax" : "com.dts.freefireth"
    }

    private var selectedPatchGameTitle: String {
        selectedPatchGame == "max" ? "FREE FIRE MAX" : "FF NORMAL"
    }

    private var selectedPatchTargetTitle: String {
        selectedPatchGame == "max" ? "FREE FIRE • MAX" : "FREE FIRE • NORMAL"
    }

    private var selectedAimPatchIsActive: Bool {
        let bundleID = selectedPatchBundleID
        let remoteIsActive = patchStore.remoteEntries(category: "aim", bundleID: bundleID)
            .contains { patchStore.isRemotePatchActive($0) }
        let quickAimActive = activeQuickOptions[groupSelectionKey(group: "aim")] != nil
        return remoteIsActive || quickAimActive
    }

    var body: some View {
        TabView(selection: $selectedAppTab) {
            appTab(title: appLanguage.text("AIM"), tabTitle: appLanguage.text("AIM"), icon: "scope") { aimTab }
                .tag(0)
            appTab(title: appLanguage.text("HOLOGRAM"), tabTitle: "HOLOGRAM", icon: "cube.transparent") { bodyWeaponsTab }
                .tag(1)
            appTab(title: appLanguage.text("SKIN MOD"), tabTitle: appLanguage.text("SKIN MODE"), icon: "sparkles") { skinModTab }
                .tag(2)
            appTab(title: appLanguage.text("COMPATIBILITY"), tabTitle: appLanguage.text("COMPATIBILITY"), icon: "iphone") { supportedDeviceTab }
                .tag(3)
            appTab(title: appLanguage.text("MORE"), tabTitle: appLanguage.text("MORE"), icon: "ellipsis.circle") { moreTab }
                .tag(4)
        }
        .preferredColorScheme(.dark)
        .tint(AppTheme.accent)
        .toolbarBackground(AppTheme.consoleBackground.opacity(0.96), for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        .overlay {
            if patchStore.isRemoteDisabled {
                RemotePauseView()
            }
        }
        .sheet(item: $patchStore.passwordRequest, onDismiss: patchStore.cancelUnlock) { _ in
            PatchUnlockPrompt(store: patchStore)
        }
        .onAppear {
            patchStore.refreshBundledPackages()
            syncPatchStates()
            patchStore.syncVaroxaRemote(sessionToken: licenseManager.clientSessionToken(), showCompletionAlert: false)
            startRemoteStateChecks()
        }
        .onReceive(Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()) { date in
            guard rainbowEnabled else { return }
            AppTheme.rainbowHue = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 7) / 7
            rainbowTick &+= 1
        }
        .onChange(of: patchStore.isBusy) { isBusy in
            if !isBusy { syncPatchStates() }
        }
        .onChange(of: selectedAppTab) { _ in
            tabContentOpacity = 0
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                withAnimation(.easeOut(duration: 0.30)) {
                    tabContentOpacity = 1
                }
            }
        }
        .onChange(of: licenseManager.clientSessionRevision) { _ in
            patchStore.syncVaroxaRemote(sessionToken: licenseManager.clientSessionToken(), showCompletionAlert: false)
        }
        .onDisappear {
            remoteSyncTask?.cancel()
            remoteSyncTask = nil
            if keepPatchesActiveAfterExit {
                log("patch: leaving app without automatic restore")
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                patchStore.discardPreparedRemoteProjects()
                restoreActivePatches()
                return
            }
            guard phase == .active, !patchOperationBusy else { return }
            syncPatchStates()
            patchStore.syncVaroxaRemote(sessionToken: licenseManager.clientSessionToken(), showCompletionAlert: false)
        }
    }

    private func startRemoteStateChecks() {
        guard remoteSyncTask == nil else { return }
        remoteSyncTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                guard scenePhase == .active, !patchOperationBusy else { continue }
                patchStore.syncVaroxaRemote(sessionToken: licenseManager.clientSessionToken(), showCompletionAlert: false)
            }
        }
    }

    private struct RemotePauseView: View {
        var body: some View {
            ZStack {
                AppTheme.pageBackground.opacity(0.96).ignoresSafeArea()
                VStack(spacing: 18) {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(AppTheme.secondaryAccent)
                    Text("SERVICE PAUSED")
                        .font(.system(size: 26, weight: .black, design: .rounded))
                    Text("This IPA has been paused by the administrator. Try again later.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.horizontal, 28)
                }
                .foregroundStyle(.white)
            }
            .allowsHitTesting(true)
        }
    }

    private func appTab<Content: View>(title: String, tabTitle: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            ZStack {
                AnimatedHyperBackdrop().ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        brandHeader
                        content()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
        }
        .tabItem {
            Label {
                Text(verbatim: tabTitle)
            } icon: {
                Image(systemName: icon)
            }
        }
        .opacity(tabContentOpacity)
    }

    // MARK: - Isolated Option & Exact .3105 File Matching

    private func groupSelectionKey(group: String) -> String {
        "\(selectedPatchBundleID)::\(group.lowercased())"
    }

    private func quickOptionKey(group: String, option: String) -> String {
        "\(selectedPatchBundleID)::\(group.lowercased())::\(option.uppercased())"
    }

    private func projectPaths(_ item: PatchLibraryItem) -> [String] {
        guard let project = item.project else { return [] }
        return project.rules.map(\.relativePath) + project.directories.map(\.relativePath)
    }

    private func matchesAimPaths(_ item: PatchLibraryItem) -> Bool {
        let paths = projectPaths(item).map { $0.lowercased() }
        return aimTargetPaths.contains { target in
            let lowerTarget = target.lowercased()
            return paths.contains { p in
                p.contains(lowerTarget) || lowerTarget.contains(p)
            }
        }
    }

    private func matchingRemotePatch(group: String, option: String) -> RemotePatch? {
        let normalizedOption = option.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let categoriesToCheck: [String]
        switch group.lowercased() {
        case "aim":
            categoriesToCheck = ["aim"]
        case "hologram":
            categoriesToCheck = ["hologram", "body", "weapons"]
        case "skin":
            categoriesToCheck = ["skin"]
        default:
            categoriesToCheck = [group.lowercased()]
        }

        let candidates = categoriesToCheck.flatMap {
            patchStore.remoteEntries(category: $0, bundleID: selectedPatchBundleID)
        }

        if let exact = candidates.first(where: {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == normalizedOption
        }) {
            return exact
        }
        return candidates.first(where: {
            $0.name.uppercased().contains(normalizedOption)
        })
    }

    private func candidateFilenames(for group: String, option: String) -> [String] {
        let upper = option.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch group.lowercased() {
        case "aim":
            if upper.contains("DRAG") { return ["Drag.3105", "DRAG.3105", "DRAGM.3105"] }
            if upper.contains("NECK") { return ["Neck.3105", "NECK.3105", "NECKM.3105"] }
            if upper.contains("BODY") { return ["OBB.3105", "OBBM.3105"] }
            if upper.contains("MAGIC") { return ["Magic.3105", "MAGIC.3105", "MAGICM.3105"] }
            if upper.contains("HEAD") { return ["Drag.3105", "Neck.3105", "Magic.3105", "HEAD.3105", "HEADM.3105"] }
            if upper.contains("SILENT") || upper.contains("SALIENT") { return ["Magic.3105", "SILENT.3105", "SILENTM.3105", "SALIENT.3105", "SALIENTM.3105", "AIMSILENT.3105", "AIM_SILENT.3105"] }
            return []
        case "skin":
            return []
        case "body":
            if upper.contains("PINK") || upper.contains("GHOZA") || upper.contains("GOZA") { return ["Goza.3105"] }
            if upper.contains("BLUE") || upper.contains("ZR9A") { return ["Zr9a.3105"] }
            return ["Goza.3105", "Zr9a.3105"]
        case "weapons":
            if upper.contains("PINK") || upper.contains("GHOZA") || upper.contains("GOZA") { return ["Sla7ghoza.3105"] }
            if upper.contains("SLA7ZR9O") || upper.contains("ZR9O") || upper.contains("ZR9A") || upper.contains("BLUE") { return ["Sla7zr9o.3105"] }
            return ["Sla7ghoza.3105", "Sla7zr9o.3105"]
        case "hologram":
            if selectedBodyWeaponsCategory.lowercased() == "weapons" {
                return candidateFilenames(for: "weapons", option: option)
            } else {
                return candidateFilenames(for: "body", option: option)
            }
        default:
            return []
        }
    }

    private func findBundledPackage(for group: String, option: String) -> PatchLibraryItem? {
        let candidates = candidateFilenames(for: group, option: option)
        guard !candidates.isEmpty else { return nil }
        patchStore.refreshBundledPackages()

        let allItems = patchStore.items
        let bundleItems = allItems.filter { matchesTargetBundle($0, targetBundleID: selectedPatchBundleID) }
        let primaryPool = bundleItems.isEmpty ? allItems : bundleItems
        let pathFiltered = primaryPool.filter { matchesGroupPaths($0, group: group) }
        let searchPools = [pathFiltered, primaryPool, allItems].filter { !$0.isEmpty }

        for pool in searchPools {
            for candidate in candidates {
                let cleanCandidate = candidate.replacingOccurrences(of: " ", with: "").lowercased()
                if let exact = pool.first(where: { item in
                    let actual = item.packageURL.lastPathComponent.lowercased()
                    return actual == candidate.lowercased()
                        || actual.replacingOccurrences(of: " ", with: "") == cleanCandidate
                }) {
                    return exact
                }
            }
        }

        let groupKeyword = group.lowercased()
        let optionTokens = option
            .uppercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && $0 != groupKeyword.uppercased() }

        for pool in searchPools {
            if let fuzzy = pool.first(where: { item in
                let name = item.packageURL.lastPathComponent.uppercased()
                let matchesGroup = name.contains(groupKeyword.uppercased())
                let matchesToken = optionTokens.contains { name.contains($0) }
                return matchesGroup || matchesToken
            }) {
                return fuzzy
            }
        }
        return nil
    }


    private func rawPatchFolderURL(option: String, original: Bool = false) -> URL? {
        let cleanOption = option.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = original ? "Original " : ""
        let folderName = "\(prefix)\(cleanOption)"
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Patches", isDirectory: true).appendingPathComponent(folderName, isDirectory: true),
            Bundle.main.resourceURL?.appendingPathComponent("Patches", isDirectory: true).appendingPathComponent(folderName, isDirectory: true)
        ].compactMap { $0 }

        for url in candidates {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return url
            }
        }
        return nil
    }

    private func rawPayloadFiles(in folderURL: URL) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: folderURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        var results: [URL] = []
        for case let fileURL as URL in enumerator {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: fileURL.path, isDirectory: &isDir), !isDir.boolValue {
                let name = fileURL.lastPathComponent.lowercased()
                // Skip .identifier sidecar files if present unless no other file exists
                if !name.hasSuffix(".identifier") {
                    results.append(fileURL)
                }
            }
        }
        return results
    }

    private func resolveGameDestinationFile(for rawFilename: String, bundleID: String) -> URL? {
        let fm = FileManager.default
        let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first
        let libraryURL = fm.urls(for: .libraryDirectory, in: .userDomainMask).first
        let containerRoot = docsURL?.deletingLastPathComponent()

        let baseRoots = [docsURL, libraryURL, containerRoot].compactMap { $0 }
        for root in baseRoots {
            guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
                continue
            }
            for case let candidateURL as URL in enumerator {
                if candidateURL.lastPathComponent == rawFilename {
                    return candidateURL
                }
            }
        }
        return nil
    }

    private func targetBundleIDs(forApply bundleID: String) -> [String] {
        [bundleID]
    }

    private func isQuickOptionInjected(group: String, option: String) -> Bool {
        activeQuickOptions[groupSelectionKey(group: group)] == option.uppercased()
    }

    private func isQuickOptionRestoring(group: String, option: String) -> Bool {
        restoringQuickOptionKey == quickOptionKey(group: group, option: option)
    }

    private func effectiveGroup(for group: String) -> String {
        if group.lowercased() == "hologram" {
            return selectedBodyWeaponsCategory.lowercased() == "weapons" ? "weapons" : "body"
        }
        return group.lowercased()
    }

    private func triggerQuickInject(group: String, option: String) {
        guard !patchOperationBusy else { return }
        let resolvedGroup = effectiveGroup(for: group)
        let bundleID = selectedPatchBundleID
        let groupKey = groupSelectionKey(group: resolvedGroup)
        let optionUpper = option.uppercased()
        let currentlySelected = activeQuickOptions[groupKey]
        let isTurningOff = (currentlySelected == optionUpper)

        if let remote = matchingRemotePatch(group: resolvedGroup, option: option) {
            let remoteKey = patchStore.remotePatchKey(for: remote)
            let stateBinding = patchBinding(for: remoteKey, targetBundleID: bundleID)
            if isTurningOff {
                activeQuickOptions[groupKey] = nil
                togglePatch(
                    packageFilename: remoteKey,
                    state: stateBinding,
                    targetBundleID: bundleID,
                    category: resolvedGroup,
                    remote: remote
                )
            } else {
                activeQuickOptions[groupKey] = optionUpper
                lastActivatedBannerText = "\(optionUpper) ACTIVATED"
                if !patchStore.hasPreparedRemoteProject(for: remote) && !patchStore.isRemotePatchActive(remote) {
                    injectRemotePatch(remote, targetBundleID: bundleID)
                } else {
                    togglePatch(
                        packageFilename: remoteKey,
                        state: stateBinding,
                        targetBundleID: bundleID,
                        category: resolvedGroup,
                        remote: remote
                    )
                }
            }
            return
        }

        let item = findBundledPackage(for: resolvedGroup, option: option)

        if isTurningOff {
            patchOperationBusy = true
            let optKey = quickOptionKey(group: resolvedGroup, option: option)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                restoringQuickOptionKey = optKey
            }
            let projectID = item?.id
            DispatchQueue.global(qos: .userInitiated).async {
                var restoredAny = false
                var lastRestoreError: String? = nil
                if let projectID {
                    for targetID in targetBundleIDs(forApply: bundleID) {
                        if let receipt = DevicePatchService.latestReceipt(projectID: projectID, targetBundleID: targetID) {
                            do {
                                try DevicePatchService.restore(receipt: receipt)
                                restoredAny = true
                            } catch {
                                lastRestoreError = error.localizedDescription
                                log("patch: restore failed for \(option) target=\(targetID): \(error.localizedDescription)")
                            }
                        } else {
                            log("patch: no receipt found on restore for \(option) target=\(targetID) projectID=\(projectID)")
                        }
                    }
                }
                DispatchQueue.main.async {
                    if let errMsg = lastRestoreError {
                        self.patchDiagnosticText = "ERR [RESTORE_FAIL]: \(option) -> \(errMsg)"
                    } else if !restoredAny {
                        self.patchDiagnosticText = "WARN [NO_RECEIPT]: \(option) (turned off UI state)"
                    } else {
                        self.patchDiagnosticText = nil
                    }
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                        self.activeQuickOptions[groupKey] = nil
                        self.restoringQuickOptionKey = nil
                    }
                    PatchAudioFeedback.originalRestored()
                    self.patchOperationBusy = false
                }
            }
            return
        }

        let finishActivation: (Bool) -> Void = { applied in
            withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                self.activeQuickOptions[groupKey] = optionUpper
                self.lastActivatedBannerText = applied ? "\(optionUpper) ACTIVATED" : "\(optionUpper) (NO .3105 FOUND)"
            }
            if group.lowercased() == "aim" {
                self.presentAimActivationNotification()
            }
            PatchAudioFeedback.bypassActivated()
            self.patchOperationBusy = false
        }

        guard let item else {
            let msg = "ERR [NO_FILE]: group=\(group) opt=\(option) bundle=\(bundleID) totalItems=\(patchStore.items.count)"
            self.patchDiagnosticText = msg
            log("patch: \(msg)")
            finishActivation(false)
            return
        }

        patchOperationBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var projectToApply = item.project
            if projectToApply == nil {
                DispatchQueue.main.async {
                    self.patchStore.refreshBundledPackages()
                }
                Thread.sleep(forTimeInterval: 0.25)
                DispatchQueue.main.sync {
                    projectToApply = self.patchStore.items.first(where: { $0.id == item.id })?.project
                }
            }

            guard let project = projectToApply else {
                let msg = "ERR [PROJECT_NIL/LOCKED]: file=\(item.packageURL.lastPathComponent)"
                DispatchQueue.main.async { self.patchDiagnosticText = msg }
                log("patch: \(msg)")
                DispatchQueue.main.async {
                    finishActivation(false)
                }
                return
            }

            var appliedOk = false
            do {
                _ = try DevicePatchService.apply(project: project)
                appliedOk = true
                DispatchQueue.main.async { self.patchDiagnosticText = nil }
            } catch {
                let msg = "ERR [APPLY_FAIL]: file=\(item.packageURL.lastPathComponent) -> \(error.localizedDescription)"
                DispatchQueue.main.async { self.patchDiagnosticText = msg }
                log("patch: \(msg)")
            }
            log("patch: quick inject \(option) file=\(item.packageURL.lastPathComponent) applied=\(appliedOk)")
            DispatchQueue.main.async {
                finishActivation(appliedOk)
            }
        }
    }

    private func quickOptionsCard(title: String, icon: String, group: String, options: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                panelTitle(title, icon: icon)
                Spacer()
                Text("SELECT PATCH")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
            }

            if let diag = patchDiagnosticText {
                Text(diag)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            let activeGroup = effectiveGroup(for: group)
            ForEach(options, id: \.self) { item in
                let isOn = isQuickOptionInjected(group: activeGroup, option: item)
                let isRestoring = isQuickOptionRestoring(group: activeGroup, option: item)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item)
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Text(isOn ? "INJECTED" : selectedPatchTargetTitle)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .tracking(0.8)
                            .foregroundStyle(isOn ? .green : AppTheme.accent.opacity(0.9))
                        Text("SAFE")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.secondaryAccent.opacity(0.85))
                    }
                    Spacer()
                    Button {
                        triggerQuickInject(group: group, option: item)
                    } label: {
                        Text(isRestoring ? "RESTORING…" : (isOn ? "INJECTED" : "INJECT"))
                            .font(.system(size: 9, weight: .black, design: .rounded))
                            .lineLimit(1)
                            .frame(width: 92, height: 32, alignment: .center)
                            .foregroundStyle(isOn ? .green : AppTheme.secondaryAccent)
                            .background(
                                (isOn ? Color.green : AppTheme.secondaryAccent).opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke((isOn ? Color.green : AppTheme.secondaryAccent).opacity(0.72), lineWidth: 1.1)
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(patchOperationBusy)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .background(
                    LinearGradient(
                        colors: [AppTheme.referenceCard.opacity(0.96), AppTheme.consoleBackground.opacity(0.82)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke((isOn ? Color.green : AppTheme.accent).opacity(isOn ? 0.5 : 0.28), lineWidth: 1)
                )
            }
        }
        .padding(14)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.25), lineWidth: 1))
    }

    private var aimTab: some View {
        VStack(spacing: 16) {
            gameIntro(
                title: "AIM",
                subtitle: "ONLINE AIM PATCHES",
                icon: "scope",
                status: selectedAimPatchIsActive ? "ACTIVATED" : nil
            )
            if isAimActivationNoticeVisible {
                Label(lastActivatedBannerText, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Color.green.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(Color.green.opacity(0.42), lineWidth: 1))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            patchGameSelector
            quickOptionsCard(title: "AIM MODES", icon: "scope", group: "aim", options: ["AIM DRAG", "AIM NECK", "AIM BODY", "MAGIC"])
            patchOptions(
                files: [],
                category: "aim",
                sectionTitle: selectedPatchGameTitle,
                targetTitle: selectedPatchTargetTitle,
                targetBundleID: selectedPatchBundleID
            )
        }
    }

    private var hologramOptionsForCurrentType: [String] {
        if selectedBodyWeaponsCategory == "weapons" {
            return ["HOLOGRAM PINK", "SLA7ZR9O"]
        }
        return ["HOLOGRAM PINK", "HOLOGRAM BLUE"]
    }

    private var bodyWeaponsTab: some View {
        VStack(spacing: 16) {
            gameIntro(title: "HOLOGRAM", subtitle: "ONLINE HOLOGRAM PATCHES", icon: "cube.transparent")
            patchGameSelector
            quickOptionsCard(title: "HOLOGRAM", icon: "cube.transparent", group: "hologram", options: hologramOptionsForCurrentType)
            bodyWeaponsCategorySelector
            patchOptions(
                files: [],
                category: selectedBodyWeaponsCategory == "weapons" ? "weapons" : "body",
                sectionTitle: selectedPatchGameTitle,
                targetTitle: selectedPatchTargetTitle,
                targetBundleID: selectedPatchBundleID
            )
        }
    }

    private var bodyWeaponsCategorySelector: some View {
        HStack(spacing: 8) {
            bodyWeaponsCategoryButton(title: "BODY", category: "body", icon: "person.fill")
            bodyWeaponsCategoryButton(title: "WEAPONS", category: "weapons", icon: "scope")
        }
        .padding(6)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.24), lineWidth: 1))
    }

    private func bodyWeaponsCategoryButton(title: String, category: String, icon: String) -> some View {
        let isSelected = selectedBodyWeaponsCategory == category
        return Button {
            selectedBodyWeaponsCategory = category
        } label: {
            VStack(spacing: 4) {
                Label(title, systemImage: icon)
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(isSelected ? "SELECTED" : "PATCH TYPE")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .tracking(0.8)
            }
            .foregroundStyle(isSelected ? AppTheme.paper : AppTheme.paper.opacity(0.58))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isSelected ? AppTheme.accent.opacity(0.20) : Color.clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(isSelected ? AppTheme.accent.opacity(0.78) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var skinModTab: some View {
        VStack(spacing: 16) {
            gameIntro(title: "SKIN MOD", subtitle: "ONLINE SKIN PATCHES", icon: "sparkles")
            patchGameSelector
            quickOptionsCard(title: "SKIN MOD", icon: "sparkles", group: "skin", options: ["SKIN 1", "SKIN 2", "SKIN 3", "SKIN 4"])
            patchOptions(files: [], category: "skin", sectionTitle: selectedPatchGameTitle, targetTitle: selectedPatchTargetTitle, targetBundleID: selectedPatchBundleID)
        }
    }

    private var patchGameSelector: some View {
        HStack(spacing: 8) {
            patchGameButton(title: "FREE FIRE", subtitle: "NORMAL", game: "normal")
            patchGameButton(title: "FREE FIRE MAX", subtitle: "MAX", game: "max")
        }
        .padding(6)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.24), lineWidth: 1))
    }

    private func patchGameButton(title: String, subtitle: String, game: String) -> some View {
        let isSelected = selectedPatchGame == game
        return Button {
            selectedPatchGame = game
        } label: {
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .tracking(1)
            }
            .foregroundStyle(isSelected ? AppTheme.paper : AppTheme.paper.opacity(0.58))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isSelected ? AppTheme.accent.opacity(0.20) : Color.clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(isSelected ? AppTheme.accent.opacity(0.78) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var developerTab: some View {
        VStack(spacing: 16) {
            developerCard
            tiktokCard
            telegramCard
            ownerCard
        }
    }

    private var moreTab: some View {
        VStack(spacing: 16) {
            gameIntro(title: appLanguage.text("varoxa.tab.more"), subtitle: appLanguage.text("settings.more_subtitle"), icon: "ellipsis.circle")
            moreLink(title: appLanguage.text("varoxa.tab.profile"), subtitle: appLanguage.text("varoxa.profile.subtitle"), icon: "person.crop.circle") {
                ScrollView(showsIndicators: false) { profileTab.padding(.horizontal, 16).padding(.vertical, 14) }
                    .background(AppTheme.pageBackground.ignoresSafeArea())
                    .navigationTitle(appLanguage.text("varoxa.tab.profile"))
            }
            moreLink(title: appLanguage.text("varoxa.tab.developer"), subtitle: "VAROXA", icon: "hammer.circle") {
                ScrollView(showsIndicators: false) { developerTab.padding(.horizontal, 16).padding(.vertical, 14) }
                    .background(AppTheme.pageBackground.ignoresSafeArea())
                    .navigationTitle(appLanguage.text("varoxa.tab.developer"))
            }
            moreLink(title: appLanguage.text("settings.title"), subtitle: appLanguage.text("settings.more_detail"), icon: "gearshape.fill") {
                SettingsView()
            }
        }
    }

    private func moreLink<Destination: View>(title: String, subtitle: String, icon: String, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(AppTheme.ink)
                    .frame(width: 44, height: 44)
                    .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 15, weight: .black, design: .rounded)).foregroundStyle(AppTheme.paper)
                    Text(subtitle).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(AppTheme.paper.opacity(0.62))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(AppTheme.accent)
            }
            .padding(16)
            .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var profileTab: some View {
        VStack(spacing: 16) {
            gameIntro(title: appLanguage.text("varoxa.profile.title"), subtitle: appLanguage.text("varoxa.profile.subtitle"), icon: "person.crop.circle")
            licenseStatusCard
            profileKeyCard
            VaroxaAddKeyCardView(licenseManager: licenseManager)
            profileSupportCard
            profileLanguageCard
            profileSignOutButton
        }
        .onAppear(perform: refreshProfileKey)
        .onChange(of: licenseManager.isActive) { _ in refreshProfileKey() }
        .onDisappear { isProfileKeyVisible = false }
    }

    private var licenseStatusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.badge.checkmark")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 42, height: 42)
                .background(AppTheme.ink, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                Text(appLanguage.text("varoxa.profile.license_time_left"))
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(AppTheme.secondaryAccent)
                if let expiry = licenseManager.expirationDate {
                    TimelineView(.periodic(from: Date(), by: 1)) { timeline in
                        Text(licenseTimeRemaining(until: expiry, now: timeline.date))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.paper)
                    }
                    Text(appLanguage.text("varoxa.profile.expires", expiry.formatted(date: .abbreviated, time: .shortened)))
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.paper.opacity(0.56))
                } else if licenseManager.hasExpiryInformation && licenseManager.expiryDateWasProvided {
                    Text(appLanguage.text("varoxa.profile.expiry_unreadable"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.paper.opacity(0.72))
                } else if licenseManager.hasExpiryInformation {
                    Text(appLanguage.text("varoxa.profile.no_expiry"))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.paper)
                } else {
                    Text(appLanguage.text(licenseManager.isBusy ? "varoxa.profile.checking" : "varoxa.profile.expiry_unavailable"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.paper.opacity(0.72))
                }
                if let lastCheck = licenseManager.lastCheckAttemptAt {
                    Text(appLanguage.text("varoxa.profile.last_check", lastCheck.formatted(date: .abbreviated, time: .standard)))
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.paper.opacity(0.56))
                } else {
                    Text(appLanguage.text("varoxa.profile.silent_check"))
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.paper.opacity(0.56))
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.28), lineWidth: 1))
    }

    private func licenseTimeRemaining(until expiry: Date, now: Date) -> String {
        let seconds = Int(expiry.timeIntervalSince(now))
        guard seconds > 0 else { return "EXPIRED" }
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        let remainingSeconds = seconds % 60
        if days > 0 { return appLanguage.text("varoxa.time.days", days, hours, minutes, remainingSeconds) }
        if hours > 0 { return appLanguage.text("varoxa.time.hours", hours, minutes, remainingSeconds) }
        if minutes > 0 { return appLanguage.text("varoxa.time.minutes", minutes, remainingSeconds) }
        return appLanguage.text("varoxa.time.seconds", remainingSeconds)
    }

    private var profileKeyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            panelTitle(appLanguage.text("varoxa.profile.access_key"), icon: "key.fill")
            HStack(spacing: 10) {
                Text(profileKeyText.isEmpty ? appLanguage.text("varoxa.profile.key_not_found") : (isProfileKeyVisible ? profileKeyText : String(repeating: "•", count: max(8, min(profileKeyText.count, 24)))))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(AppTheme.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Spacer(minLength: 4)
                Button {
                    isProfileKeyVisible.toggle()
                } label: {
                    Image(systemName: isProfileKeyVisible ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 36, height: 36)
                        .background(AppTheme.ink, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isProfileKeyVisible ? "Hide access key" : "Show access key")
            }
            Text(appLanguage.text("varoxa.profile.key_saved"))
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.paper.opacity(0.58))
        }
        .padding(16)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.25), lineWidth: 1))
    }

    private var profileSupportCard: some View {
        Button {
            guard let url = URL(string: "https://t.me/NextashX") else { return }
            UIApplication.shared.open(url)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "questionmark.bubble.fill")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AppTheme.ink)
                    .frame(width: 44, height: 44)
                    .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(appLanguage.text("varoxa.profile.owner_support"))
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(AppTheme.secondaryAccent)
                    Text(appLanguage.text("varoxa.profile.contact_owner"))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.paper)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
            }
            .padding(14)
            .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Contact owner support")
    }

    private var profileLanguageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            panelTitle(appLanguage.text("varoxa.profile.language"), icon: "globe")
            Picker(appLanguage.text("varoxa.profile.choose_language"), selection: $languageCode) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.displayName).tag(language.rawValue)
                }
            }
            .pickerStyle(.menu)
            .tint(AppTheme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.25), lineWidth: 1))
    }

    private var profileSignOutButton: some View {
        Button {
            licenseManager.deactivate()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                Text(appLanguage.text("varoxa.profile.sign_out"))
            }
            .font(.system(size: 12, weight: .black, design: .rounded))
            .tracking(1)
            .foregroundStyle(AppTheme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(AppTheme.secondaryAccent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.paper.opacity(0.72), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Removes the saved key from this device and returns to Enter Key")
    }

    private func refreshProfileKey() {
        profileKeyText = licenseManager.rememberedKey() ?? ""
        isProfileKeyVisible = false
    }

    private var supportedDeviceTab: some View {
        VStack(spacing: 16) {
            gameIntro(title: "COMPATIBILITY", subtitle: "DEVICE REQUIREMENTS", icon: "iphone")
            devicePanel
            VStack(alignment: .leading, spacing: 12) {
                panelTitle("SUPPORTED IOS VERSIONS", icon: "checkmark.seal.fill")
                Text("iOS 17.0–17.7.x  •  iOS 18.0–18.7.1  •  iOS 26.0–26.6.1")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.paper)
                    .fixedSize(horizontal: false, vertical: true)
                Text("iOS 27.0 Developer Beta 1–4 and Public Beta 1–2")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryAccent)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Compatibility is checked using this device and its installed iOS version/build.")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundStyle(AppTheme.paper.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.accent.opacity(0.38), lineWidth: 1))
        }
    }

    private func gameIntro(title: String, subtitle: String, icon: String, status: String? = nil) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 25, weight: .black))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 54, height: 54)
                .background(AppTheme.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundStyle(AppTheme.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(AppTheme.secondaryAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            if let status {
                Label(status, systemImage: "checkmark.seal.fill")
                    .font(.system(size: 8, weight: .black, design: .rounded))
                    .tracking(0.4)
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(Color.green.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(Color.green.opacity(0.4), lineWidth: 1))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            LinearGradient(colors: [AppTheme.referenceCard, AppTheme.ink.opacity(0.88)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.28), lineWidth: 1))
        .shadow(color: AppTheme.secondaryAccent.opacity(0.12), radius: 18, y: 8)
    }

    private var brandHeader: some View {
        HStack(spacing: 14) {
            Image("VaroxaExternalLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 54, height: 54)
                .background(AppTheme.pageBackground, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.72), lineWidth: 1))
            VStack(alignment: .leading, spacing: 3) {
                Text("VAROXA")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(AppTheme.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
                Text("VAROXA • OFFICIAL INFO")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(AppTheme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            Spacer()
            ZStack {
                Circle().fill(AppTheme.accent.opacity(0.16)).frame(width: 54, height: 54).blur(radius: 9)
                Image(systemName: "bolt.horizontal.fill")
                    .font(.system(size: 22, weight: .black))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(AppTheme.accent.opacity(0.65), lineWidth: 1))
                    .shadow(color: AppTheme.accent.opacity(0.45), radius: 12)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial.opacity(0.72), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.accent.opacity(0.28), lineWidth: 1))
        .shadow(color: AppTheme.accent.opacity(0.14), radius: 18, y: 7)
    }

    private var devicePanel: some View {
        VStack(spacing: 0) {
            panelTitle("CURRENT DEVICE STATUS", icon: "shield.lefthalf.filled")
            statusRow(icon: "apple.logo", title: "iOS", value: AppInfo.osVersion, color: AppTheme.secondaryAccent)
            statusRow(icon: "iphone", title: "Device", value: AppInfo.displayMachineName, color: AppTheme.secondaryAccent)
            statusRow(icon: "checkmark.seal.fill", title: "Support", value: appState.isSupported ? "SUPPORTED" : "UNSUPPORTED", color: appState.isSupported ? .green : .red)
            Text(appState.isSupported ? "This device and iOS build are within the verified support range." : "This device or iOS build is outside the verified support range.")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.paper.opacity(0.62))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
        }
        .padding(16)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.32), lineWidth: 1))
    }

    private func patchOptions(
        files: [String],
        category: String,
        sectionTitle: String,
        targetTitle: String,
        targetBundleID: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let remotePatches = patchStore.remoteEntries(category: category, bundleID: targetBundleID)
            if !remotePatches.isEmpty {
                HStack {
                    let categoryIcon = category == "skin" ? "sparkles" : (category == "esp" ? "eye.fill" : (category == "body" ? "person.fill" : (category == "weapons" ? "scope" : (category == "hologram" ? "cube.transparent" : "bolt.fill"))))
                    panelTitle(sectionTitle, icon: categoryIcon)
                    Spacer()
                    Text("SELECT PATCH")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                }

                VStack(spacing: 8) {
                    ForEach(Array(remotePatches.enumerated()), id: \.element.id) { index, remote in
                        let color = index.isMultiple(of: 2) ? AppTheme.accent : AppTheme.secondaryAccent
                        let remoteKey = patchStore.remotePatchKey(for: remote)
                        patchCard(
                            name: remote.name,
                            target: targetTitle,
                            package: remoteKey,
                            category: category,
                            color: color,
                            imageURL: VaroxaRemoteSync.validImageURL(for: remote),
                            statusText: remote.displayStatusText,
                            state: patchBinding(for: remoteKey, targetBundleID: targetBundleID),
                            targetBundleID: targetBundleID,
                            remote: remote
                        )
                    }
                }
            }
        }
    }

    private func injectRemotePatch(_ remote: RemotePatch, targetBundleID: String) {
        guard !patchOperationBusy else { return }
        let remoteKey = patchStore.remotePatchKey(for: remote)
        patchOperationBusy = true
        injectingRemotePatchKey = remoteKey

        Task { @MainActor in
            do {
                try await patchStore.prepareRemoteProject(
                    for: remote,
                    sessionToken: licenseManager.clientSessionToken()
                )
                guard let project = patchStore.preparedRemoteProject(for: remote) else {
                    throw PatchPackageError.remoteImportFailed
                }
                patchStore.rememberRemoteProject(remote, projectID: project.id)
                _ = try await Task.detached(priority: .userInitiated) {
                    try DevicePatchService.apply(project: project)
                }.value

                patchStore.finishRemoteActivation(remote)
                setPatchState(for: remoteKey, targetBundleID: targetBundleID, enabled: true)
                syncPatchStates()
                if remote.normalizedCategory == "aim" {
                    presentAimActivationNotification()
                }
                PatchAudioFeedback.bypassActivated()
            } catch {
                patchStore.discardRemoteProjectMapping(for: remote)
                log("patch: remote inject failed for \(remote.name): \(error)")
            }
            injectingRemotePatchKey = nil
            patchOperationBusy = false
        }
    }

    private func patchCard(
        name: String,
        target: String,
        package: String,
        category: String,
        color: Color,
        imageURL: URL?,
        statusText: String,
        state: Binding<Bool>,
        targetBundleID: String,
        remote: RemotePatch? = nil
    ) -> some View {
        let stateKey = patchStateKey(package, targetBundleID: targetBundleID)
        return PatchOptionCard(
            name: name,
            target: target,
            color: color,
            imageURL: imageURL,
            statusText: statusText,
            isEnabled: state,
            isRestoring: restoringPatchKey == stateKey,
            isBusy: patchOperationBusy
        ) {
            if let remote,
               !patchStore.hasPreparedRemoteProject(for: remote),
               !patchStore.isRemotePatchActive(remote) {
                injectRemotePatch(remote, targetBundleID: targetBundleID)
            } else {
                togglePatch(
                    packageFilename: package,
                    state: state,
                    targetBundleID: targetBundleID,
                    category: category,
                    remote: remote
                )
            }
        }
    }

    private func patchBinding(for filename: String, targetBundleID: String) -> Binding<Bool> {
        let key = patchStateKey(filename, targetBundleID: targetBundleID)
        return Binding(
            get: { patchEnabled[key, default: false] },
            set: { patchEnabled[key] = $0 }
        )
    }

    private func patchStateKey(_ filename: String, targetBundleID: String) -> String {
        "\(targetBundleID)::\(filename)"
    }

    private var developerCard: some View {
        VStack(spacing: 12) {
            Image("VaroxaDeveloperBanner")
                .resizable()
                .aspectRatio(16.0 / 9.0, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .frame(height: 176)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.65), lineWidth: 1))
            VStack(spacing: 4) {
                Text("VAROXA")
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(AppTheme.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("Developer information and official social links")
                    .font(.system(size: 11, weight: .regular, design: .rounded))
                    .foregroundStyle(AppTheme.paper.opacity(0.66))
                Text("developed by @NextashX")
                    .font(.system(size: 10, weight: .light, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(AppTheme.secondaryAccent)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.accent.opacity(0.42), lineWidth: 1))
    }

    private var tiktokCard: some View {
        Button {
            guard let url = URL(string: "www.tiktok.com/@__simo98") else { return }
            UIApplication.shared.open(url)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 20, weight: .black))
                    .foregroundStyle(AppTheme.paper)
                    .frame(width: 48, height: 48)
                    .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("OFFICIAL TIKTOK")
                        .font(.system(size: 9, weight: .black, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(AppTheme.secondaryAccent)
                    Text("@YOUR_HANDLE_HERE")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.paper)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.secondaryAccent)
            }
            .padding(15)
            .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.48), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var telegramCard: some View {
        Button {
            guard let url = URL(string: "https://t.me/zoldik_f") else { return }
            UIApplication.shared.open(url)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 20, weight: .black))
                    .foregroundStyle(AppTheme.ink)
                    .frame(width: 48, height: 48)
                    .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("OFFICIAL TELEGRAM CHANNEL")
                        .font(.system(size: 9, weight: .black, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(AppTheme.secondaryAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("VAROXA • COMMUNITY")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.paper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.secondaryAccent)
            }
            .padding(15)
            .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.48), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var ownerCard: some View {
        Button {
            guard let url = URL(string: "https://t.me/NextashX") else { return }
            UIApplication.shared.open(url)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 20, weight: .black))
                    .foregroundStyle(AppTheme.ink)
                    .frame(width: 48, height: 48)
                    .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("OWNER CONTACT")
                        .font(.system(size: 9, weight: .black, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(AppTheme.secondaryAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("OWNER • TELEGRAM")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.paper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
            }
            .padding(15)
            .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.accent.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func panelTitle(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 12, weight: .black, design: .rounded))
            .tracking(1.4)
            .foregroundStyle(AppTheme.accent)
    }

    private func statusRow(icon: String, title: String, value: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundStyle(color).frame(width: 24)
            Text(title).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.58))
            Spacer()
            Text(value).font(.system(size: 14, weight: .black, design: .rounded)).foregroundStyle(.white)
        }
        .padding(.top, 14)
    }

    private func restoreActivePatches() {
        guard !keepPatchesActiveAfterExit else { return }
        var restoredReceipts = Set<UUID>()
        for item in patchStore.items {
            guard let bundleID = patchStore.remoteBundleID(for: item),
                  let receipt = DevicePatchService.latestReceipt(projectID: item.id, targetBundleID: bundleID),
                  restoredReceipts.insert(receipt.id).inserted else { continue }
            let filename = item.packageURL.lastPathComponent
            Task.detached(priority: .utility) {
                try? DevicePatchService.restore(receipt: receipt)
            }
            setPatchState(for: filename, targetBundleID: bundleID, enabled: false)
        }
        for remote in patchStore.remoteEntries {
            guard let projectID = patchStore.remoteProjectID(for: remote),
                  let receipt = DevicePatchService.latestReceipt(
                    projectID: projectID,
                    targetBundleID: remote.bundle_id
                  ),
                  restoredReceipts.insert(receipt.id).inserted else { continue }
            let remoteKey = patchStore.remotePatchKey(for: remote)
            Task.detached(priority: .utility) {
                do {
                    try DevicePatchService.restore(receipt: receipt)
                    await patchStore.finishRemoteRestore(remote)
                    await MainActor.run {
                        self.syncPatchStates()
                    }
                } catch {
                    log("patch: automatic remote restore failed: \(error.localizedDescription)")
                }
            }
            setPatchState(for: remoteKey, targetBundleID: remote.bundle_id, enabled: false)
        }
    }

    private func syncPatchStates() {
        for remote in patchStore.remoteEntries {
            let key = patchStore.remotePatchKey(for: remote)
            patchEnabled[patchStateKey(key, targetBundleID: remote.bundle_id)] = patchStore.isRemotePatchActive(remote)
        }
    }

    private func matchesTargetBundle(_ item: PatchLibraryItem, targetBundleID: String) -> Bool {
        if let remoteBundleID = patchStore.remoteBundleID(for: item) {
            return remoteBundleID == targetBundleID
        }
        return item.project?.allBundleIdentifiers.contains(targetBundleID) == true
    }

    private enum PatchActionResult {
        case applied
        case restored
        case unavailable(String)
    }

    private func setPatchState(for packageFilename: String, targetBundleID: String, enabled: Bool) {
        patchEnabled[patchStateKey(packageFilename, targetBundleID: targetBundleID)] = enabled
    }

    private func togglePatch(
        packageFilename: String,
        state: Binding<Bool>,
        targetBundleID: String = "com.dts.freefireth",
        category: String = "aim",
        remote: RemotePatch? = nil
    ) {
        guard !patchOperationBusy else { return }
        patchStore.refreshBundledPackages()
        let remoteProject = remote.flatMap { patchStore.preparedRemoteProject(for: $0) }
        let projectID = remoteProject?.id ?? remote.flatMap { patchStore.remoteProjectID(for: $0) }
        let wasEnabled = state.wrappedValue

        guard let projectID else { return }
        if !wasEnabled, remoteProject == nil { return }

        patchOperationBusy = true
        if wasEnabled {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) {
                restoringPatchKey = patchStateKey(packageFilename, targetBundleID: targetBundleID)
            }
        }
        if !wasEnabled, let remote {
            patchStore.rememberRemoteProject(remote, projectID: projectID)
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let result: PatchActionResult
            do {
                if wasEnabled {
                    guard let receipt = DevicePatchService.latestReceipt(
                        projectID: projectID,
                        targetBundleID: targetBundleID
                    ) else {
                        result = .unavailable("NO ACTIVE RECEIPT")
                        DispatchQueue.main.async {
                            if let remote { self.patchStore.finishRemoteRestore(remote) }
                            self.syncPatchStates()
                            withAnimation(.easeOut(duration: 0.24)) {
                                self.setPatchState(for: packageFilename, targetBundleID: targetBundleID, enabled: false)
                                self.restoringPatchKey = nil
                            }
                            self.patchOperationBusy = false
                        }
                        return
                    }
                    try DevicePatchService.restore(receipt: receipt)
                    result = .restored
                } else {
                    guard let project = remoteProject else {
                        result = .unavailable("PATCH DATA NOT PREPARED")
                        DispatchQueue.main.async {
                            if let remote { self.patchStore.discardRemoteProjectMapping(for: remote) }
                            self.patchOperationBusy = false
                        }
                        return
                    }
                    _ = try DevicePatchService.apply(project: project)
                    result = .applied
                }
            } catch {
                result = .unavailable("FAILED — \(error.localizedDescription)")
            }

            DispatchQueue.main.async {
                switch result {
                case .applied:
                    self.setPatchState(for: packageFilename, targetBundleID: targetBundleID, enabled: true)
                    if category == "aim" {
                        self.presentAimActivationNotification()
                    }
                    if let remote {
                        self.patchStore.finishRemoteActivation(remote)
                        self.syncPatchStates()
                    }
                    PatchAudioFeedback.bypassActivated()
                case .restored:
                    if let remote {
                        self.patchStore.finishRemoteRestore(remote)
                        self.syncPatchStates()
                    }
                    withAnimation(.spring(response: 0.48, dampingFraction: 0.74)) {
                        self.setPatchState(for: packageFilename, targetBundleID: targetBundleID, enabled: false)
                        self.restoringPatchKey = nil
                    }
                    PatchAudioFeedback.originalRestored()
                case .unavailable(let message):
                    if let remote, !wasEnabled { self.patchStore.discardRemoteProjectMapping(for: remote) }
                    log("patch: action unavailable: \(message)")
                    withAnimation(.easeOut(duration: 0.2)) {
                        self.restoringPatchKey = nil
                    }
                }
                self.patchOperationBusy = false
            }
        }
    }

    private func presentAimActivationNotification() {
        let noticeID = UUID()
        aimActivationNoticeID = noticeID
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            isAimActivationNoticeVisible = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard aimActivationNoticeID == noticeID else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                isAimActivationNoticeVisible = false
            }
        }
    }

    private func openGame(scheme: String) {
        guard let url = URL(string: "\(scheme)://") else { return }
        UIApplication.shared.open(url, options: [:]) { success in
            log("launch: \(scheme) success=\(success)")
        }
    }
}

private struct PatchOptionCard: View {
    let name: String
    let target: String
    let color: Color
    let imageURL: URL?
    let statusText: String
    @Binding var isEnabled: Bool
    let isRestoring: Bool
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                if let imageURL {
                    AsyncImage(url: imageURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else if phase.error != nil {
                            Image(systemName: "photo").foregroundStyle(color)
                        } else {
                            ProgressView().tint(color)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .background(AppTheme.pageBackground.opacity(0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(height: 20, alignment: .leading)
                    Text(isEnabled ? "INJECTED" : target)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(color.opacity(0.9))
                        .frame(height: 12, alignment: .leading)
                    if !statusText.isEmpty {
                        Text(statusText)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.secondaryAccent.opacity(0.82))
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 8)
                Button(action: action) {
                    Text(isRestoring ? "RESTORING…" : (isEnabled ? "INJECTED" : "INJECT"))
                        .font(.system(size: 9, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .frame(width: 92, height: 32, alignment: .center)
                        .foregroundStyle(AppTheme.secondaryAccent)
                        .background(
                            AppTheme.secondaryAccent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(AppTheme.secondaryAccent.opacity(0.72), lineWidth: 1.1)
                        }
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .padding(.horizontal, 14)
        .background(
            LinearGradient(
                colors: [AppTheme.referenceCard.opacity(0.96), AppTheme.consoleBackground.opacity(0.82)],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(color.opacity(0.32), lineWidth: 1))
    }
}

enum EmbeddedAppResources {
    private static let payloadMagic = Array("VSPRPAY1".utf8)
    private static let footerMagic = Array("VSPRFTR1".utf8)
    private static let footerSize = 24
    private static let resources = loadResources()

    static func data(named name: String) -> Data? {
        resources[name]
    }

    private static func readUInt64(_ bytes: [UInt8], at offset: Int) -> UInt64? {
        guard offset >= 0, offset + 8 <= bytes.count else { return nil }
        var value: UInt64 = 0
        for byte in bytes[offset..<(offset + 8)] {
            value = (value << 8) | UInt64(byte)
        }
        return value
    }

    private static func loadResources() -> [String: Data] {
        guard let executableURL = Bundle.main.executableURL,
              let handle = try? FileHandle(forReadingFrom: executableURL) else { return [:] }
        defer { try? handle.close() }

        do {
            let fileSize = try handle.seekToEnd()
            guard let (payloadOffset, payloadSize) = try findPayload(handle: handle, fileSize: fileSize),
                  payloadSize <= 16_000_000 else { return [:] }
            try handle.seek(toOffset: payloadOffset)
            guard let payloadData = try handle.read(upToCount: Int(payloadSize)),
                  payloadData.count == Int(payloadSize) else { return [:] }
            let bytes = [UInt8](payloadData)
            guard Array(bytes.prefix(payloadMagic.count)) == payloadMagic,
                  bytes.count >= payloadMagic.count + 4 else { return [:] }

            var cursor = payloadMagic.count
            guard let recordCount = readUInt32(bytes, at: cursor) else { return [:] }
            cursor += 4
            guard recordCount == 7 else { return [:] }
            var result: [String: Data] = [:]

            for _ in 0..<recordCount {
                guard let nameSize = readUInt16(bytes, at: cursor),
                      let contentSize = readUInt64(bytes, at: cursor + 2) else { return [:] }
                cursor += 10
                guard nameSize > 0, contentSize <= UInt64(bytes.count),
                      cursor + Int(nameSize) <= bytes.count else { return [:] }
                let nameEnd = cursor + Int(nameSize)
                guard let name = String(bytes: bytes[cursor..<nameEnd], encoding: .utf8) else { return [:] }
                let contentStart = nameEnd
                let contentEnd = contentStart + Int(contentSize)
                guard contentEnd <= bytes.count else { return [:] }
                result[name] = Data(bytes[contentStart..<contentEnd])
                cursor = contentEnd
            }
            guard cursor == bytes.count,
                  Set(result.keys) == Set(["ACTIVADA.m4a", "DESACTIVADA.m4a", "Assets.car", "PkgInfo", "Info.plist", "AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png"]) else { return [:] }
            return result
        } catch {
            log("audio: could not read embedded resources: \(error)")
            return [:]
        }
    }

    private static func findPayload(handle: FileHandle, fileSize: UInt64) throws -> (UInt64, UInt64)? {
        let blockSize: UInt64 = 1_048_576
        var scanEnd = fileSize
        while scanEnd > 0 {
            let scanStart = scanEnd > blockSize ? scanEnd - blockSize : 0
            try handle.seek(toOffset: scanStart)
            let blockData = try handle.read(upToCount: Int(scanEnd - scanStart)) ?? Data()
            let block = [UInt8](blockData)
            if block.count >= footerSize {
                for position in stride(from: block.count - footerSize, through: 0, by: -1) {
                    guard Array(block[position..<(position + footerMagic.count)]) == footerMagic,
                          let payloadOffset = readUInt64(block, at: position + footerMagic.count),
                          let payloadSize = readUInt64(block, at: position + footerMagic.count + 8),
                          payloadSize > 0,
                          payloadOffset + payloadSize == scanStart + UInt64(position) else { continue }
                    return (payloadOffset, payloadSize)
                }
            }
            if scanStart == 0 { break }
            scanEnd = scanStart + UInt64(footerSize - 1)
        }
        return nil
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> Int? {
        guard offset >= 0, offset + 2 <= bytes.count else { return nil }
        return (Int(bytes[offset]) << 8) | Int(bytes[offset + 1])
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> Int? {
        guard offset >= 0, offset + 4 <= bytes.count else { return nil }
        return (Int(bytes[offset]) << 24) | (Int(bytes[offset + 1]) << 16)
            | (Int(bytes[offset + 2]) << 8) | Int(bytes[offset + 3])
    }
}

private enum PatchAudioFeedback {
    private static var player: AVAudioPlayer?

    static func bypassActivated() { play(resource: "ACTIVADA", ext: "m4a") }
    static func originalRestored() { play(resource: "DESACTIVADA", ext: "m4a") }

    private static func play(resource: String, ext: String) {
        let resourceName = "\(resource).\(ext)"
        guard let audioData = EmbeddedAppResources.data(named: resourceName) else {
            log("audio: missing embedded resource \(resourceName)")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true, options: [])
            player = try AVAudioPlayer(data: audioData)
            player?.prepareToPlay()
            player?.play()
        } catch {
            log("audio: failed to play \(resource): \(error)")
        }
    }
}

private struct PatchUnlockPrompt: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: PatchProjectStore
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Package password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.done)
                        .onSubmit(unlock)
                        .onChange(of: password) { _ in store.clearUnlockError() }
                    if let errorKey = store.unlockErrorKey {
                        Text(AppLanguage.english.text(errorKey))
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text("Enter the password once to unlock this 3105 package on this device.")
                }
            }
            .navigationTitle("Unlock package")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Unlock", action: unlock)
                        .disabled(password.isEmpty || store.isBusy)
                }
            }
        }
    }

    private func unlock() {
        guard !password.isEmpty else { return }
        store.unlock(password: password)
    }
}

struct AnimatedHyperBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [AppTheme.pageBackground, AppTheme.consoleBackground, AppTheme.referenceCard],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(colors: [AppTheme.accent.opacity(0.12), .clear], center: .topTrailing, startRadius: 8, endRadius: 260)
        }
    }
}

struct VaroxaAddKeyCardView: View {
    @ObservedObject var licenseManager: LicenseManager
    @State private var keyInput = ""
    @State private var statusMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("ADD / UPDATE KEY", systemImage: "key.badge.plus")
                .font(.system(size: 11, weight: .black, design: .rounded))
                .tracking(1)
                .foregroundStyle(AppTheme.accent)

            HStack(spacing: 8) {
                TextField("Enter license key", text: $keyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(AppTheme.paper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(AppTheme.ink.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    let trimmed = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    Task { @MainActor in
                        _ = await licenseManager.activate(key: trimmed)
                        statusMessage = licenseManager.isActive ? "Key updated" : "Invalid key"
                        if licenseManager.isActive {
                            keyInput = ""
                        }
                    }
                } label: {
                    Text("SAVE")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .foregroundStyle(AppTheme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || licenseManager.isBusy)
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryAccent)
            }
        }
        .padding(14)
        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.secondaryAccent.opacity(0.25), lineWidth: 1))
    }
}
