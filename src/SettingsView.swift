import SwiftUI
import ServiceManagement

extension View {
    /// macOS 14 で追加された2引数版 onChange を使いつつ、macOS 13 でも動作する互換ヘルパー。
    @ViewBuilder
    func onChangeCompat<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
        if #available(macOS 14.0, *) {
            self.onChange(of: value) { _, newValue in
                action(newValue)
            }
        } else {
            self.onChange(of: value, perform: action)
        }
    }
}

class AppSettings: ObservableObject {
    static let shared = AppSettings()
    
    @Published var defaultBrowserID: String {
        didSet {
            UserDefaults.standard.set(defaultBrowserID, forKey: "defaultBrowserID")
        }
    }
    
    @Published var defaultProfileName: String {
        didSet {
            UserDefaults.standard.set(defaultProfileName, forKey: "defaultProfileName")
        }
    }
    
    @Published var profileOrder: [String] {
        didSet {
            UserDefaults.standard.set(profileOrder, forKey: "profileOrder")
        }
    }

    /// リンクを開く際のポップアップに表示しないブラウザ・プロファイルのID集合。
    /// BrowserProfile.id (例: "Google Chrome_Default") を保持する。
    @Published var hiddenProfileIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(hiddenProfileIDs), forKey: "hiddenProfileIDs")
        }
    }
    
    init() {
        self.defaultBrowserID = UserDefaults.standard.string(forKey: "defaultBrowserID") ?? KnownBrowser.chrome.id
        self.defaultProfileName = UserDefaults.standard.string(forKey: "defaultProfileName") ?? "Default"
        self.profileOrder = UserDefaults.standard.stringArray(forKey: "profileOrder") ?? []
        self.hiddenProfileIDs = Set(UserDefaults.standard.stringArray(forKey: "hiddenProfileIDs") ?? [])
    }

    func isProfileHidden(_ profile: BrowserProfile) -> Bool {
        hiddenProfileIDs.contains(profile.id)
    }

    func setProfileHidden(_ profile: BrowserProfile, hidden: Bool) {
        if hidden {
            hiddenProfileIDs.insert(profile.id)
        } else {
            hiddenProfileIDs.remove(profile.id)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var availableProfiles: [BrowserProfile] = []
    
    // Generalタブ: 「Default Browser」「Default Profile」は明示的な保存ボタンを
    // 押すまでUserDefaultsへ反映しない（保存漏れ・意図しない上書きを防ぐため）。
    // Picker類はこのpending値にバインドし、Saveボタン押下時にsettingsへ反映する。
    @State private var pendingBrowserID: String = ""
    @State private var pendingProfileName: String = ""
    private enum SaveStatus: Equatable {
        case saved
        case unsaved
    }
    // pending値と実際にUserDefaultsへ反映済みの値を比較して算出する。
    // @Stateで別管理すると、初期化時のPicker onChangeが非同期に発火する
    // タイミング次第で「未保存」に誤って上書きされるバグがあったため、
    // 単純比較のcomputed propertyにして常に正しい状態を保証する。
    private var saveStatus: SaveStatus {
        (pendingBrowserID == settings.defaultBrowserID && pendingProfileName == settings.defaultProfileName)
            ? .saved : .unsaved
    }
    
    // カスタムブラウザ管理用
    @State private var customBrowsers: [CustomBrowser] = []
    
    // プロファイル並び替え用
    @State private var allProfilesForOrdering: [BrowserProfile] = []
    
    // ログイン時自動起動管理用 (macOS 13+)
    @State private var isLaunchAtLoginEnabled: Bool = false
    
    // データアクセス許可管理用 (プロファイル対応ブラウザのうちインストール済みのもの)
    @State private var installedProfileBrowsers: [KnownBrowser] = []
    @State private var accessGrantVersion = 0 // 許可状態の変化を再描画に伝えるためのトリガー
    
    // タブ切り替え用
    // 注意: SwiftUIの標準 TabView はmacOS 26以降でツールバー統合型の
    // デザインに変更され、独自生成のNSWindow（トゥールバー無し）に
    // ホストするとタブ切り替えUIが表示されない問題があるため、
    // 自前のセグメントコントロールでタブ切り替えを実装している。
    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case customBrowsers = "Custom Browsers"
        case ordering = "Ordering"
        case dataAccess = "Data Access"
        
        var id: String { rawValue }
    }
    @State private var selectedTab: SettingsTab = .general

    // App Sandbox配下（Mac App Store版）ではプロファイル指定機能自体が
    // 実現できないため、フォルダアクセス許可を扱う「Data Access」タブは
    // 表示する意味がなく、非表示にする。
    private var visibleTabs: [SettingsTab] {
        AppEnvironment.isSandboxed ? SettingsTab.allCases.filter { $0 != .dataAccess } : SettingsTab.allCases
    }
    
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedTab) {
                ForEach(visibleTabs) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top])
            .padding(.bottom, 8)
            
            Divider()
            
            Group {
                switch selectedTab {
                case .general:
                    generalTab
                case .customBrowsers:
                    customBrowsersTab
                case .ordering:
                    orderingTab
                case .dataAccess:
                    dataAccessTab
                }
            }
        }
        .frame(width: 500, height: 350)
        // 共通の閉じるボタンはウィンドウ枠を使う想定だが、念のため配置
        .overlay(
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button("Close") {
                        let localizedTitle = NSLocalizedString("Erabu-kun Settings", comment: "")
                        if let window = NSApplication.shared.windows.first(where: { $0.title == localizedTitle }) {
                            window.close()
                        }
                    }
                    .padding()
                }
            }
        )
        .onAppear {
            self.customBrowsers = ProfileScanner.getCustomBrowsers()
            self.pendingBrowserID = settings.defaultBrowserID
            self.pendingProfileName = settings.defaultProfileName
            loadProfiles()
            
            let scanned = ProfileScanner.scanAll()
            let order = settings.profileOrder
            self.allProfilesForOrdering = scanned.sorted { p1, p2 in
                let idx1 = order.firstIndex(of: p1.id) ?? Int.max
                let idx2 = order.firstIndex(of: p2.id) ?? Int.max
                if idx1 == idx2 { return p1.name < p2.name }
                return idx1 < idx2
            }
            
            if #available(macOS 13.0, *) {
                self.isLaunchAtLoginEnabled = SMAppService.mainApp.status == .enabled
            }
            
            self.installedProfileBrowsers = KnownBrowser.allCases.filter { browser in
                guard browser.supportsProfiles,
                      let bundleId = browser.bundleIdentifier,
                      let appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
                    return false
                }
                return FileManager.default.fileExists(atPath: appUrl.path)
            }
        }
    }
    
    // MARK: - General Tab
    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            Form {
                Picker("Default Browser", selection: $pendingBrowserID) {
                    // 既知のブラウザ
                    ForEach(KnownBrowser.allCases) { browser in
                        Text(browser.displayName).tag(browser.id)
                    }
                    
                    // カスタムブラウザ
                    if !customBrowsers.isEmpty {
                        Divider()
                        ForEach(customBrowsers, id: \.id) { custom in
                            Text(custom.displayName).tag(custom.id)
                        }
                    }
                }
                .onChangeCompat(of: pendingBrowserID) { _ in
                    loadProfiles()
                    if let first = availableProfiles.first {
                        pendingProfileName = first.directoryName
                    }
                }
                
                Picker("Default Profile", selection: $pendingProfileName) {
                    if availableProfiles.isEmpty {
                        Text("No Profiles Found").tag("Default")
                    } else {
                        ForEach(availableProfiles, id: \.directoryName) { profile in
                            Text(profile.name).tag(profile.directoryName)
                        }
                    }
                }
                
                if #available(macOS 13.0, *) {
                    Divider()
                    
                    Toggle("Launch at Login", isOn: $isLaunchAtLoginEnabled)
                        .onChangeCompat(of: isLaunchAtLoginEnabled) { newValue in
                            toggleLaunchAtLogin(enabled: newValue)
                        }
                }
                Text(AppVersion.description)
                    .foregroundColor(.secondary)
            }
            .padding()
            
            Spacer()
            
            HStack {
                Button("Save") {
                    settings.defaultBrowserID = pendingBrowserID
                    settings.defaultProfileName = pendingProfileName
                }
                .disabled(saveStatus == .saved)
                
                saveStatusLabel
                
                Spacer()
            }
            .padding(.horizontal)
            
            HStack {
                Button("Set as Default Browser") {
                    setAsDefaultBrowser()
                }
                
                Spacer()
            }
            .padding()
        }
    }
    
    // MARK: - Custom Browsers Tab
    private var customBrowsersTab: some View {
        VStack(alignment: .leading) {
            Text("Add unlisted browsers (.app files) to the selection popup.")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding([.top, .horizontal])
            
            List {
                ForEach(customBrowsers, id: \.id) { browser in
                    HStack {
                        Image(nsImage: browser.icon)
                            .resizable()
                            .frame(width: 24, height: 24)
                        Text(browser.displayName)
                        Spacer()
                        Text(URL(fileURLWithPath: browser.appPath).lastPathComponent)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .onDelete(perform: removeCustomBrowser)
            }
            .border(Color.secondary.opacity(0.2))
            .padding(.horizontal)
            
            HStack {
                Button(action: selectAppAndAdd) {
                    Label("Add Browser...", systemImage: "plus")
                }
                
                Spacer()
                // 削除用ヒント
                if !customBrowsers.isEmpty {
                    Text("Select and press Delete key to remove")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
        }
    }
    
    // MARK: - Profile Order Tab
    private var orderingTab: some View {
        VStack(alignment: .leading) {
            Text("Drag and drop to reorder profiles in the popup window. Use the eye icon to hide a profile from the popup.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding([.top, .horizontal])
            
            List {
                ForEach(allProfilesForOrdering) { profile in
                    HStack {
                        Image(nsImage: profileIcon(for: profile))
                            .resizable()
                            .frame(width: 24, height: 24)
                            .clipShape(Circle())
                            .opacity(settings.isProfileHidden(profile) ? 0.4 : 1.0)
                        Text(profile.name)
                            .foregroundColor(settings.isProfileHidden(profile) ? .secondary : .primary)
                        Spacer()
                        if profile.name != profile.browserName {
                            Text(profile.browserName)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Button {
                            settings.setProfileHidden(profile, hidden: !settings.isProfileHidden(profile))
                        } label: {
                            Image(systemName: settings.isProfileHidden(profile) ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)
                        .help(settings.isProfileHidden(profile) ? "Show in popup" : "Hide from popup")
                    }
                }
                .onMove(perform: moveProfiles)
            }
            .border(Color.secondary.opacity(0.2))
            .padding(.horizontal)
            .padding(.bottom)
        }
    }
    
    // MARK: - Data Access Tab
    private var dataAccessTab: some View {
        VStack(alignment: .leading) {
            Text("Chrome系ブラウザのプロファイル一覧・アイコンを表示するには、プロファイルデータフォルダへのアクセスを許可してください。一度許可すれば、後から追加されたプロファイルも自動的に読み込まれます。")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding([.top, .horizontal])
            
            List {
                ForEach(installedProfileBrowsers, id: \.id) { browser in
                    HStack {
                        Image(nsImage: browser.icon)
                            .resizable()
                            .frame(width: 24, height: 24)
                        Text(browser.displayName)
                        Spacer()
                        
                        if BrowserAccessStore.shared.hasAccess(for: browser.id) {
                            Label("許可済み", systemImage: "checkmark.circle.fill")
                                .foregroundColor(.green)
                                .font(.caption)
                            
                            Button("変更...") {
                                grantAccess(for: browser)
                            }
                        } else {
                            Button("アクセスを許可...") {
                                grantAccess(for: browser)
                            }
                        }
                    }
                    .id("\(browser.id)_\(accessGrantVersion)")
                }
            }
            .border(Color.secondary.opacity(0.2))
            .padding(.horizontal)
            .padding(.bottom)
            
            if installedProfileBrowsers.isEmpty {
                Text("プロファイル対応ブラウザ（Chrome, Edge, Brave, Vivaldi 等）が見つかりませんでした。")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                    .padding(.bottom)
            }
        }
    }
    
    private func loadProfiles() {
        // KnownBrowserかCustomBrowserかを探す（未保存の選択中ブラウザを基準にする）
        if let known = KnownBrowser.allCases.first(where: { $0.id == pendingBrowserID }) {
            self.availableProfiles = ProfileScanner.scan(knownBrowser: known)
        } else if let custom = customBrowsers.first(where: { $0.id == pendingBrowserID }) {
            self.availableProfiles = ProfileScanner.scan(customBrowser: custom)
        } else {
            self.availableProfiles = []
        }
    }

    private var saveStatusLabel: some View {
        Group {
            switch saveStatus {
            case .saved:
                Label("Saved", systemImage: "checkmark.circle.fill")
                    .foregroundColor(.secondary)
            case .unsaved:
                Label("Unsaved changes", systemImage: "exclamationmark.circle.fill")
                    .foregroundColor(.orange)
            }
        }
        .font(.caption)
    }

    private func setAsDefaultBrowser() {
        guard let appURL = Bundle.main.bundleURL as URL? else { return }
        let bundleID = Bundle.main.bundleIdentifier ?? "unknown"

        for scheme in ["http", "https"] {
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: scheme) { error in
                if let error = error {
                    print("Failed to set default handler for \(scheme): \(error)")
                }
            }
        }
        print("Set \(bundleID) as default browser.")
    }
    
    private func toggleLaunchAtLogin(enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                    print("Registered for launch at login")
                } else {
                    try SMAppService.mainApp.unregister()
                    print("Unregistered from launch at login")
                }
            } catch {
                print("Failed to change launch at login status: \(error)")
            }
        }
    }
    
    // MARK: - Custom Browser Actions
    
    private func selectAppAndAdd() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Browser"
        
        if panel.runModal() == .OK, let url = panel.url {
            let appName = (url.lastPathComponent as NSString).deletingPathExtension
            ProfileScanner.addCustomBrowser(name: appName, path: url.path)
            // リストを再読み込み
            self.customBrowsers = ProfileScanner.getCustomBrowsers()
        }
    }
    
    private func removeCustomBrowser(at offsets: IndexSet) {
        for index in offsets {
            let browser = customBrowsers[index]
            ProfileScanner.removeCustomBrowser(id: browser.id)
            
            // もし削除されたブラウザが現在のデフォルトだった場合、Chromeに戻す
            if settings.defaultBrowserID == browser.id {
                settings.defaultBrowserID = KnownBrowser.chrome.id
            }
        }
        self.customBrowsers = ProfileScanner.getCustomBrowsers()
    }
    
    private func moveProfiles(from source: IndexSet, to destination: Int) {
        allProfilesForOrdering.move(fromOffsets: source, toOffset: destination)
        settings.profileOrder = allProfilesForOrdering.map { $0.id }
    }
    
    // MARK: - Data Access Actions
    
    private func grantAccess(for browser: KnownBrowser) {
        let granted = BrowserAccessStore.shared.requestAccess(for: browser)
        if granted {
            // 許可状態が変わったので、関連する画面を再読み込みする
            accessGrantVersion += 1
            loadProfiles()
            let scanned = ProfileScanner.scanAll()
            let order = settings.profileOrder
            self.allProfilesForOrdering = scanned.sorted { p1, p2 in
                let idx1 = order.firstIndex(of: p1.id) ?? Int.max
                let idx2 = order.firstIndex(of: p2.id) ?? Int.max
                if idx1 == idx2 { return p1.name < p2.name }
                return idx1 < idx2
            }
        }
    }
    
    private func profileIcon(for profile: BrowserProfile) -> NSImage {
        if let data = profile.profileImageData, let image = NSImage(data: data) {
            return image
        }
        if let path = profile.appPath, !path.isEmpty {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return NSImage(named: NSImage.applicationIconName) ?? NSImage()
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
    }
}
