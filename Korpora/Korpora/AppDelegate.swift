import Cocoa
import KorporaEngine
import Sparkle

final class AppDelegate: NSObject, NSApplicationDelegate, SPUUpdaterDelegate {
    /// Updates (docs/sparkle.md). A Debug build, which is what runs from Xcode, never checks by itself (it
    /// would offer to replace the build being tried); "Check for Updates..." still works there.
    private lazy var updaterController: SPUStandardUpdaterController = {
        #if DEBUG
        let start = false
        #else
        let start = true
        #endif
        return SPUStandardUpdaterController(startingUpdater: start, updaterDelegate: self, userDriverDelegate: nil)
    }()

    #if DEBUG
    private var updaterStarted = false
    #endif

    @objc func checkForUpdates(_ sender: Any?) {
        #if DEBUG
        if !updaterStarted { updaterStarted = true; updaterController.startUpdater() }
        #endif
        updaterController.checkForUpdates(sender)
    }


    func applicationWillFinishLaunching(_ notification: Notification) {
        LaunchRestoration.begin()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A quit sent as an Apple Event (the Dock's Quit, a log-out, the system) is handled by AppKit itself, which
        // ignores it while a sheet is open; take it over, so it goes the way of ⌘Q (KorporaApplication.terminate).
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleQuitEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEQuitApplication))
        NSApp.mainMenu = makeMainMenu()
        // Help Viewer finds the help book (Korpora.help, docs/help.md) by its name once it is registered.
        NSHelpManager.shared.registerBooks(in: .main)
        #if DEBUG
        ScreenshotHook.applicationDidLaunch()
        #endif
        // The launch got as far as showing windows: if it hangs or crashes before this, the next launch drops the saved windows.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { RestorationGuard.finishLaunch() }
        _ = updaterController   // starts the scheduled checks in a release build
        AppSettings.shared.applyAppearance()
        AppSettings.shared.applyCorporaDirectory()  // before anything looks for a corpus
        // Early versions hid some folders next to the corpora; make them visible (nothing is deleted).
        if CorpusLibrary.baseDirectoryIsAvailable { CorpusLibrary.makeHiddenFoldersVisible(in: CorpusLibrary.baseDirectory) }
        CorpusResidencyManager.shared.start()
        // An app launched via Xcode's debugger can appear frontmost and
        // accept clicks/keyboard input while not being *fully* activated
        // from the window server's perspective - `.activeInKeyWindow`
        // NSTrackingAreas (used for the per-token KWIC hover tooltips and
        // the toolbar button tooltips) silently didn't fire until a real
        // Cmd-Tab away and back, even after clicking directly inside the
        // window (confirmed via manual testing, 2026-09-07). Explicitly
        // activating on launch is the standard fix for this exact class of
        // debug-launch quirk.
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func handleQuitEvent(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        #if DEBUG
        // A screenshot of Settings has nothing else in front of it.
        if ScreenshotHook.opensSettings { return false }
        #endif
        return true
    }

    /// The app must be closable at any time - by the user, by a script, by the system at logout or shutdown - with no
    /// alert and nothing left pending. A concordance never asks to be saved (`ConcordanceDocument.canClose` answers
    /// yes) and AppKit autosaves the ones with a query as drafts, which come back at the next launch.
    ///
    /// One deliberate exception: a running corpus import (see `ActiveImportTracker`) can represent hours of compile
    /// work on a real corpus - quitting through it silently, the same way every other window does, would be a much
    /// worse surprise than one confirmation dialog. `CorpusImportSheetController` already cancels its own import
    /// (terminating the `pando-index` subprocess cleanly) on `willTerminateNotification` regardless of the answer
    /// here - this alert only decides whether that's allowed to happen at all.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard ActiveImportTracker.shared.isImporting else { return .terminateNow }
        // The user may take their time over this question: no watchdog while it is up.
        (NSApp as? KorporaApplication)?.stopQuitWatchdog()
        let alert = NSAlert()
        alert.messageText = "A corpus import is in progress"
        alert.informativeText = "Quitting now will stop the compile. It can’t be resumed - you’ll need to start over."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            (NSApp as? KorporaApplication)?.startQuitWatchdog()
            return .terminateNow
        }
        (NSApp as? KorporaApplication)?.stopQuitWatchdog()
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        RestorationGuard.finishLaunch()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    @objc private func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.showWindow(nil)
        SettingsWindowController.shared.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appMenuItem = NSMenuItem()
        main.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(withTitle: "About Korpora", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let updatesItem = NSMenuItem(title: "Check for Updates\u{2026}", action: #selector(checkForUpdates(_:)), keyEquivalent: "")
        updatesItem.target = self
        appMenu.addItem(updatesItem)
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Korpora", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Korpora", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileMenuItem = NSMenuItem()
        main.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu
        // As in Safari: a new concordance in a window, or in a tab of the front window (docs/windows-and-tabs.md).
        // AppKit adds Close Window and Close Tab, the tab items of the View and Window menus, and the window list.
        fileMenu.addItem(withTitle: "New Window", action: #selector(KorporaDocumentController.newWindow(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "New Tab", action: #selector(KorporaDocumentController.newTab(_:)), keyEquivalent: "t")
        fileMenu.addItem(withTitle: "Open…", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        // The document items of an app that autosaves (as TextEdit has them): Save names an untitled concordance
        // and otherwise saves now; Duplicate, with Save As… under ⌥; Rename, Move To, Revert To (AppKit turns
        // Revert to Saved into its Revert To submenu). Save writes only the concordance document itself; other
        // formats are Export (docs/project-plan.md, "Save and Export").
        fileMenu.addItem(withTitle: "Save…", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        let duplicate = fileMenu.addItem(withTitle: "Duplicate", action: #selector(NSDocument.duplicate(_:)), keyEquivalent: "S")
        duplicate.keyEquivalentModifierMask = [.command, .shift]
        let saveAs = fileMenu.addItem(withTitle: "Save As…", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "S")
        saveAs.keyEquivalentModifierMask = [.command, .shift, .option]
        saveAs.isAlternate = true
        fileMenu.addItem(withTitle: "Rename…", action: #selector(NSDocument.rename(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Move To…", action: #selector(NSDocument.move(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Revert to Saved", action: #selector(NSDocument.revertToSaved(_:)), keyEquivalent: "")
        fileMenu.addItem(.separator())
        // One Export… for every window of results (`ResultsExporting`, resolved through the responder chain, so it
        // is disabled where nothing implements it): the concordance, frequencies, collocations.
        fileMenu.addItem(withTitle: "Export…", action: #selector(ResultsExporting.exportResults(_:)), keyEquivalent: "e")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Print…", action: #selector(ConcordanceViewController.printWindowContents(_:)), keyEquivalent: "p")

        let editMenuItem = NSMenuItem()
        main.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        // \u{2318}. is the classic Mac "stop what you're doing"; enabled only while
        // the frontmost concordance window is searching.
        let queryMenuItem = NSMenuItem()
        main.addItem(queryMenuItem)
        let queryMenu = NSMenu(title: "Query")
        queryMenuItem.submenu = queryMenu
        // Every toolbar action is also a command here (HIG: toolbar items must be reachable from the menu bar).
        typealias VC = ConcordanceViewController
        queryMenu.addItem(withTitle: "History…", action: #selector(VC.historyTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(.separator())
        queryMenu.addItem(withTitle: "Sort…", action: #selector(VC.sortTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(withTitle: "Shuffle", action: #selector(VC.shuffleTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(withTitle: "Sample…", action: #selector(VC.sampleTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(.separator())
        queryMenu.addItem(withTitle: "Context…", action: #selector(VC.contextTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(withTitle: "Attributes…", action: #selector(VC.attributesTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(.separator())
        queryMenu.addItem(withTitle: "Collocations…", action: #selector(VC.collocationsTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(withTitle: "Frequencies…", action: #selector(VC.frequenciesTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(withTitle: "Dispersion", action: #selector(VC.dispersionTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(.separator())
        queryMenu.addItem(withTitle: "Operations…", action: #selector(VC.operationsTapped(_:)), keyEquivalent: "")
        queryMenu.addItem(.separator())
        queryMenu.addItem(withTitle: "Cancel Search", action: #selector(ConcordanceViewController.cancelSearch(_:)), keyEquivalent: ".")

        let viewMenuItem = NSMenuItem()
        main.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu
        // The selected line's sentence as a tree (a corpus with dependencies), in its extended context window.
        viewMenu.addItem(withTitle: "Show Tree", action: #selector(ConcordanceViewController.showTree(_:)), keyEquivalent: "T")
        // A dependency query drawn as a tree under the query field (a check mark: shown or not).
        viewMenu.addItem(withTitle: "Show Query Tree", action: #selector(ConcordanceViewController.toggleQueryTree(_:)),
                         keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Hide Toolbar", action: #selector(NSWindow.toggleToolbarShown(_:)), keyEquivalent: "t").keyEquivalentModifierMask = [.command, .option]
        viewMenu.addItem(withTitle: "Customize Toolbar…", action: #selector(NSWindow.runToolbarCustomizationPalette(_:)), keyEquivalent: "")

        let windowMenuItem = NSMenuItem()
        main.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenuItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu
        WindowsMenuList.shared.install(in: windowMenu)

        // Help: the help book (docs/help.md); as NSApp.helpMenu it gets the system's search field.
        let helpMenuItem = NSMenuItem()
        main.addItem(helpMenuItem)
        let helpMenu = HelpMenuController.shared.makeMenu()
        helpMenuItem.submenu = helpMenu
        NSApp.helpMenu = helpMenu

        return main
    }
}

// MARK: Updates

extension AppDelegate {
    /// AppKit won't quit while a sheet (New Concordance, an import, ...) is open: "App termination blocked by modal
    /// sheet". Sparkle's "Install and Relaunch" then did nothing on the first press (seen in the 0.5 to 0.5.1 update
    /// test). Closes every sheet; returns whether there was one.
    @discardableResult
    static func endAllSheets() -> Bool {
        var found = false
        for window in NSApp.windows {
            // A sheet can carry a sheet of its own: close from the top, and never loop for ever.
            for _ in 0..<8 {
                var top = window
                while let next = top.attachedSheet { top = next }
                guard top !== window, let parent = top.sheetParent else { break }
                parent.endSheet(top, returnCode: .cancel)
                found = true
            }
        }
        return found
    }

    /// Sparkle is ready to relaunch: close the sheets first, and go on in the next turn of the run loop, when
    /// AppKit lets the app quit.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard Self.endAllSheets() else { return false }
        DispatchQueue.main.async(execute: installHandler)
        return true
    }
}
