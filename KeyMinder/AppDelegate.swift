import Cocoa
import Carbon
import ServiceManagement

private func accessibilityFocusChangeCallback(
    observer: AXObserver,
    element: AXUIElement,
    notification: CFString,
    contextData: UnsafeMutableRawPointer?
) {
    guard let contextData = contextData else { return }
    let monitor = Unmanaged<WindowMonitor>.fromOpaque(contextData).takeUnretainedValue()

    // AX callbacks can fire off the main thread
    if notification == kAXFocusedUIElementChangedNotification as CFString {
        DispatchQueue.main.async {
            monitor.handleFocusChange(observedElement: element, for: observer)
        }
    }
}

@main
class AppDelegate: NSObject, NSApplicationDelegate {

    var statusItem: NSStatusItem?
    var inputSourceManager: InputSourceManager!
    var windowMonitor: WindowMonitor!
    var isPerApplication = false
    var defaultInputSource: TISInputSource?
    var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: ["ShowMenuBarIcon": true])
        settingsWindow = NSApplication.shared.windows.first

        inputSourceManager = InputSourceManager()
        loadDefaultInputSource()

        if UserDefaults.standard.bool(forKey: "ShowMenuBarIcon") {
            setupStatusBar()
        }

        windowMonitor = WindowMonitor()
        windowMonitor.delegate = self
        windowMonitor.defaultInputSource = defaultInputSource

        requestAccessibilityPermissions()

        windowMonitor.startMonitoring()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            if AXIsProcessTrusted() {
                self.windowMonitor.startAXFocusMonitoring()
            }
        }

        LoginItem.removeLegacyAgent()

        if !UserDefaults.standard.bool(forKey: "HasShownSettings") {
            UserDefaults.standard.set(true, forKey: "HasShownSettings")
            showSettings()
        }
    }

    func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "KeyMinder")
            button.action = #selector(statusBarButtonClicked)
            button.target = self
        }

        setupMenu()
    }

    func setupMenu() {
        let menu = NSMenu()

        let defaultSourceItem = NSMenuItem(title: "Default Input Source", action: nil, keyEquivalent: "")
        let defaultSourceSubmenu = NSMenu()

        guard let inputSourceManager = inputSourceManager else { return }

        let inputSources = inputSourceManager.getAllInputSources()
        let currentDefaultID = getDefaultInputSourceID()

        for inputSource in inputSources {
            if let name = inputSourceManager.getInputSourceName(inputSource),
               let id = inputSourceManager.getInputSourceID(inputSource) {

                let item = NSMenuItem(title: name, action: #selector(setDefaultInputSource(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = inputSource

                if id.trimmingCharacters(in: .whitespacesAndNewlines) == currentDefaultID?.trimmingCharacters(in: .whitespacesAndNewlines) {
                    item.state = .on
                }
                defaultSourceSubmenu.addItem(item)
            }
        }

        defaultSourceItem.submenu = defaultSourceSubmenu
        menu.addItem(defaultSourceItem)

        menu.addItem(NSMenuItem.separator())

        let modeTitle = isPerApplication ? "Switch to Per-Window Mode" : "Switch to Per-Application Mode"
        let modeItem = NSMenuItem(title: modeTitle, action: #selector(toggleMode), keyEquivalent: "")
        modeItem.target = self
        modeItem.tag = 1 // Tag for easy identification
        menu.addItem(modeItem)

        menu.addItem(NSMenuItem.separator())

        let clearItem = NSMenuItem(title: "Clear All Mappings", action: #selector(clearMappings), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)

        menu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    // Menu is shown automatically by NSStatusItem; this only satisfies the button's target/action requirement
    @objc func statusBarButtonClicked() {}

    // Shows or hides the menu bar icon, persisting the choice
    func setMenuBarIconVisible(_ visible: Bool) {
        UserDefaults.standard.set(visible, forKey: "ShowMenuBarIcon")
        if visible {
            setupStatusBar()
        } else if let statusItem = statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    // Brings the settings window to front; also the escape hatch when the menu bar icon is hidden
    @objc func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    @objc func toggleMode() {
        isPerApplication.toggle()
        windowMonitor.isPerApplication = isPerApplication
        windowMonitor.clearMappings()

        // Update the title in place instead of rebuilding the whole menu
        if let menu = statusItem?.menu,
           let modeItem = menu.items.first(where: { $0.tag == 1 }) {
            modeItem.title = isPerApplication ? "Switch to Per-Window Mode" : "Switch to Per-Application Mode"
        }
    }

    @objc func setDefaultInputSource(_ sender: NSMenuItem) {
        // TISInputSource is a CF-bridged type; `as?` always "succeeds" without a real
        // runtime check (no public TypeID accessor exists), so `as!` is the honest cast here.
        let inputSource = sender.representedObject as! TISInputSource

        defaultInputSource = inputSource
        windowMonitor.defaultInputSource = defaultInputSource

        if let id = inputSourceManager.getInputSourceID(inputSource) {
            UserDefaults.standard.set(id, forKey: "DefaultInputSourceID")
        }

        // Rebuild to refresh the checkmark
        setupMenu()
    }

    @objc func clearMappings() {
        windowMonitor.clearMappings()
    }

    // Loads the saved default input source, or falls back to whatever is currently active
    func loadDefaultInputSource() {
        if let savedID = UserDefaults.standard.string(forKey: "DefaultInputSourceID") {
            defaultInputSource = inputSourceManager.getInputSourceByID(savedID)
        }

        if defaultInputSource == nil {
            defaultInputSource = inputSourceManager.getCurrentInputSource()

            if let currentSource = defaultInputSource,
               let id = inputSourceManager.getInputSourceID(currentSource) {
                UserDefaults.standard.set(id, forKey: "DefaultInputSourceID")
            }
        }
    }

    func getDefaultInputSourceID() -> String? {
        if let defaultSource = defaultInputSource {
            return inputSourceManager.getInputSourceID(defaultSource)
        }
        return nil
    }

    func requestAccessibilityPermissions() {
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
    }
}

// MARK: - Login Item
// Thin wrapper over SMAppService for the "launch at login" toggle
enum LoginItem {
    static let legacyPlistURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/com.alextuby.KeyMinder.plist")

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    // Removes the legacy hand-rolled LaunchAgent plist from older versions of the app.
    // Returns whether a legacy agent was found and removed.
    @discardableResult
    static func removeLegacyAgent() -> Bool {
        guard FileManager.default.fileExists(atPath: legacyPlistURL.path) else { return false }
        try? FileManager.default.removeItem(at: legacyPlistURL)
        return true
    }
}

// MARK: - WindowMonitorDelegate
extension AppDelegate: WindowMonitorDelegate {
    func windowDidChange(identifier: String) {
        // AX/NSWorkspace callbacks aren't guaranteed to land on the main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            if let inputSource = self.windowMonitor.getInputSource(for: identifier) {
                self.inputSourceManager.switchToInputSource(inputSource)
            } else if let defaultSource = self.defaultInputSource {
                self.inputSourceManager.switchToInputSource(defaultSource)
                self.windowMonitor.setInputSource(defaultSource, for: identifier)
            }
        }
    }

    func windowDidClose(identifier: String) {
        windowMonitor.removeMapping(for: identifier)
    }
}

// MARK: - Input Source Manager
class InputSourceManager {

    func getCurrentInputSource() -> TISInputSource? {
        guard let inputSource = TISCopyCurrentKeyboardInputSource() else {
            print("Failed to get current keyboard input source")
            return nil
        }
        return inputSource.takeUnretainedValue()
    }

    func getAllInputSources() -> [TISInputSource] {
        guard let inputSources = TISCreateInputSourceList(nil, false) else {
            print("Failed to get input source list")
            return []
        }

        let inputSourceArray = inputSources.takeUnretainedValue() as! [TISInputSource]
        return inputSourceArray.filter { isKeyboardInputSource($0) }
    }

    private func isKeyboardInputSource(_ inputSource: TISInputSource) -> Bool {
        guard let category = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceCategory) else {
            return false
        }

        let categoryString = Unmanaged<CFString>.fromOpaque(category).takeUnretainedValue()
        let targetCategory = kTISCategoryKeyboardInputSource

        return CFStringCompare(categoryString, targetCategory, []) == .compareEqualTo
    }

    func getInputSourceByID(_ id: String) -> TISInputSource? {
        let inputSources = getAllInputSources()
        return inputSources.first { getInputSourceID($0) == id }
    }

    func switchToInputSource(_ inputSource: TISInputSource) {
        // Set the flag before switching so our own change notification gets ignored below
        if let windowMonitor = (NSApp.delegate as? AppDelegate)?.windowMonitor {
            windowMonitor.isCurrentlySwitching = true
        }

        let result = TISSelectInputSource(inputSource)
        if result != noErr {
            print("Failed to switch input source with error: \(result)")
        }

        // Clear the flag after a short delay to let our own change notification pass through and be ignored
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if let windowMonitor = (NSApp.delegate as? AppDelegate)?.windowMonitor {
                windowMonitor.isCurrentlySwitching = false
                windowMonitor.expectedInputSourceID = nil
            }
        }
    }

    func getInputSourceName(_ inputSource: TISInputSource) -> String? {
        guard let nameProperty = TISGetInputSourceProperty(inputSource, kTISPropertyLocalizedName) else {
            return nil
        }

        let cfString = Unmanaged<CFString>.fromOpaque(nameProperty).takeUnretainedValue()
        return cfString as String
    }

    func getInputSourceID(_ inputSource: TISInputSource) -> String? {
        guard let idProperty = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceID) else {
            return nil
        }

        let cfString = Unmanaged<CFString>.fromOpaque(idProperty).takeUnretainedValue()
        return cfString as String
    }
}

protocol WindowMonitorDelegate: AnyObject {
    func windowDidChange(identifier: String)
    func windowDidClose(identifier: String)
}

// MARK: - Window Monitor
// Monitors app/window focus, termination, and input source changes
class WindowMonitor {
    weak var delegate: WindowMonitorDelegate?
    var isPerApplication = false
    var defaultInputSource: TISInputSource?
    var isCurrentlySwitching = false
    var isFirstManualSwitch = true
    var expectedInputSourceID: String?

    private let mappingQueue = DispatchQueue(label: "com.KeyMider.mappings", attributes: .concurrent)
    private var _inputSourceMappings: [String: TISInputSource] = [:]
    private var currentIdentifier: String?

    private var appObservers: [pid_t: AXObserver] = [:]
    private var activeAppPIDs: Set<pid_t> = []
    var systemWideObserver: AXObserver?
    private let systemWideElement = AXUIElementCreateSystemWide()

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        stopAXFocusMonitoring()
    }

    func startMonitoring() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(applicationDidActivate),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(applicationDidTerminate),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(inputSourceDidChange),
            name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil
        )
    }

    // Switching input source once seems to be required for macOS to start firing
    // TISNotifySelectedKeyboardInputSourceChanged reliably; this "primes" that.
    private func primeNotificationSystem() {
        guard let inputSourceManager = (delegate as? AppDelegate)?.inputSourceManager,
              let currentSource = inputSourceManager.getCurrentInputSource() else {
            return
        }

        let allSources = inputSourceManager.getAllInputSources()

        if let otherSource = allSources.first(where: { source in
            inputSourceManager.getInputSourceID(source) != inputSourceManager.getInputSourceID(currentSource)
        }) {
            TISSelectInputSource(otherSource)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                TISSelectInputSource(currentSource)
            }
        }
    }

    func startAXFocusMonitoring() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleApplicationLaunch(_:)),
            name: NSWorkspace.didLaunchApplicationNotification,
            object: nil
        )

        for app in NSWorkspace.shared.runningApplications {
            // .accessory includes menu bar apps, which also need focus tracking
            if app.activationPolicy == .regular || app.activationPolicy == .accessory {
                addAXObserver(for: app)
            }
        }
    }

    func stopAXFocusMonitoring() {
        if let observer = systemWideObserver {
            let notification = kAXFocusedUIElementChangedNotification as CFString
            AXObserverRemoveNotification(observer, systemWideElement, notification)
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
            systemWideObserver = nil
        }

        NSWorkspace.shared.notificationCenter.removeObserver(
            self,
            name: NSWorkspace.didLaunchApplicationNotification,
            object: nil
        )

        for (_, observer) in appObservers {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        appObservers.removeAll()
        activeAppPIDs.removeAll()
    }

    func handleFocusChange(observedElement: AXUIElement, for observer: AXObserver) {
        var pid: pid_t = 0
        let getPidResult = AXUIElementGetPid(observedElement, &pid)

        guard getPidResult == .success, pid != 0 else {
            print("❌ handleFocusChange: Could not get PID for focused element.")
            return
        }

        guard let app = NSRunningApplication(processIdentifier: pid) else {
            print("❌ handleFocusChange: Could not find running application for pid: \(pid)")
            return
        }

        let newIdentifier = createIdentifier(for: app)

        // Skip redundant work when the identifier hasn't actually changed
        if currentIdentifier != newIdentifier {
            currentIdentifier = newIdentifier
            delegate?.windowDidChange(identifier: newIdentifier)
        }
        if isFirstManualSwitch == true {
            self.primeNotificationSystem()
            isFirstManualSwitch = false
        }
    }

    @objc func handleApplicationLaunch(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if app.activationPolicy == .regular {
            addAXObserver(for: app)
        }
    }

    @objc func applicationDidActivate(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }

        let identifier = createIdentifier(for: app)
        if appObservers[app.processIdentifier] == nil {
            addAXObserver(for: app)
        }

        if currentIdentifier != identifier {
            currentIdentifier = identifier
            delegate?.windowDidChange(identifier: identifier)
        }
    }

    @objc func applicationDidTerminate(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let identifier = createIdentifier(for: app)

        removeAXObserver(for: app.processIdentifier)
        delegate?.windowDidClose(identifier: identifier)
    }

    private func addAXObserver(for app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard appObservers[pid] == nil else { return }

        // Skip apps like loginwindow that don't participate in normal focus
        guard app.activationPolicy != .prohibited else { return }

        var observer: AXObserver?
        let context = Unmanaged.passUnretained(self).toOpaque()

        let createResult = AXObserverCreate(pid, accessibilityFocusChangeCallback, &observer)

        guard createResult == .success, let axObserver = observer else {
            print("❌ Failed to create AXObserver for PID \(pid) (\(app.localizedName ?? "Unknown")): \(createResult.rawValue)")
            return
        }

        appObservers[pid] = axObserver
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(axObserver), .defaultMode)

        let appElement = AXUIElementCreateApplication(pid)
        let notification = kAXFocusedUIElementChangedNotification as CFString
        let addResult = AXObserverAddNotification(axObserver, appElement, notification, context)

        if addResult == .success {
            activeAppPIDs.insert(pid)
        } else {
            print("❌ Failed to add AX notification for app: \(app.localizedName ?? "Unknown") (PID: \(pid)). Error: \(addResult.rawValue)")
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(axObserver), .defaultMode)
            appObservers.removeValue(forKey: pid)
        }
    }

    private func removeAXObserver(for pid: pid_t) {
        guard let observer = appObservers[pid] else { return }
        guard activeAppPIDs.contains(pid) else { return }

        let appElement = AXUIElementCreateApplication(pid)
        let notification = kAXFocusedUIElementChangedNotification as CFString

        // Removal can fail if the app already quit - that's fine, nothing left to clean up on its end
        AXObserverRemoveNotification(observer, appElement, notification)

        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
        appObservers.removeValue(forKey: pid)
        activeAppPIDs.remove(pid)
    }

    @objc func inputSourceDidChange(_ notification: Notification) {
        if isCurrentlySwitching {
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self else { return }

            guard let inputSourceManager = (self.delegate as? AppDelegate)?.inputSourceManager,
                  let newInputSource = inputSourceManager.getCurrentInputSource(),
                  let newInputSourceID = inputSourceManager.getInputSourceID(newInputSource) else {
                return
            }

            // Our own programmatic switches land here too; ignore if this matches what we expect
            if let expectedID = self.expectedInputSourceID,
               expectedID == newInputSourceID {
                return
            }

            guard let currentId = self.currentIdentifier else { return }
            self.setInputSource(newInputSource, for: currentId)
        }
    }

    private func createIdentifier(for app: NSRunningApplication) -> String {
        let bundleID = app.bundleIdentifier ?? "unknown"
        if isPerApplication {
            return bundleID
        } else {
            return "\(bundleID)-\(app.processIdentifier)"
        }
    }

    func getInputSource(for identifier: String) -> TISInputSource? {
        return mappingQueue.sync {
            return _inputSourceMappings[identifier]
        }
    }

    func setInputSource(_ inputSource: TISInputSource, for identifier: String) {
        mappingQueue.async(flags: .barrier) { [weak self] in
            self?._inputSourceMappings[identifier] = inputSource
        }
    }

    func removeMapping(for identifier: String) {
        mappingQueue.async(flags: .barrier) { [weak self] in
            self?._inputSourceMappings.removeValue(forKey: identifier)
        }
    }

    func clearMappings() {
        mappingQueue.async(flags: .barrier) { [weak self] in
            self?._inputSourceMappings.removeAll()
        }
    }
}
