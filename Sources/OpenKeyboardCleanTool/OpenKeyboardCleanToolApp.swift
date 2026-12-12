import AppKit
import SwiftUI

private let windowCornerRadius: CGFloat = 28
private let windowSize = NSSize(width: 500, height: 720)
private let unlockInstruction = "左右のCommandを押しながら、トラックパッドを10秒押し続けると解除"

// The app runs on a plain AppKit lifecycle. A SwiftUI `App` needs at least one
// scene, and the empty `Settings` scene used for that opened a blank 900×450
// Settings window behind the cleaning window at every launch on macOS 26.
@main
enum OpenKeyboardCleanToolMain {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.mainMenu = makeMainMenu()
        // NSApplication holds its delegate weakly.
        withExtendedLifetime(delegate) {
            application.run()
        }
    }

    @MainActor
    private static func makeMainMenu() -> NSMenu {
        let appName = ProcessInfo.processInfo.processName
        let appMenu = NSMenu(title: appName)
        appMenu.addItem(
            withTitle: "About \(appName)",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Hide \(appName)",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        let hideOthers = appMenu.addItem(
            withTitle: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(
            withTitle: "Show All",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit \(appName)",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu
        let mainMenu = NSMenu()
        mainMenu.addItem(appMenuItem)
        return mainMenu
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: BorderlessWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let session = CleaningSession()
        let rootView = CleaningView()
            .environmentObject(session)
            .frame(width: windowSize.width, height: windowSize.height)

        let window = BorderlessWindow(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(rootView: rootView)
        // The surface fills the window, so anything drawn outside its rounded
        // shape (such as the shadow Liquid Glass adds while the window is key)
        // would show up in the four corners. Clipping the root layer keeps the
        // corners transparent and lets the window server shape the shadow to it.
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = windowCornerRadius
        hostingView.layer?.cornerCurve = .continuous
        hostingView.layer?.masksToBounds = true
        window.contentView = hostingView
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        self.window = window
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

private final class BorderlessWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct CleaningView: View {
    @EnvironmentObject private var session: CleaningSession
    @AppStorage(CleaningPreferences.Key.lockOnLaunch) private var lockOnLaunch = false
    @AppStorage(CleaningPreferences.Key.quitAfterCleaning) private var quitAfterCleaning = CleaningPreferences.defaultQuitAfterCleaning
    @AppStorage(CleaningPreferences.Key.autoUnlockEnabled) private var autoUnlockEnabled = false
    @AppStorage(CleaningPreferences.Key.autoUnlockMinutes) private var autoUnlockMinutes = CleaningPreferences.defaultAutoUnlockMinutes
    @State private var didHandleLaunch = false

    var body: some View {
        adaptiveSurface
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                // A click on this button quits, which would clear the lock.
                if session.state != .locked {
                    closeButton
                        .padding(18)
                }
            }
            .onAppear {
                autoUnlockMinutes = CleaningPreferences.clampMinutes(autoUnlockMinutes)
                guard !didHandleLaunch else { return }
                didHandleLaunch = true
                session.launch(autoLock: lockOnLaunch)
            }
    }

    @ViewBuilder
    private var adaptiveSurface: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 12) {
                content
                    .glassEffect(
                        .regular.tint(stateColor.opacity(0.1)),
                        in: RoundedRectangle(cornerRadius: windowCornerRadius, style: .continuous)
                    )
            }
        } else {
            content
                .background(
                    .ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: windowCornerRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: windowCornerRadius, style: .continuous)
                        .stroke(.white.opacity(0.16), lineWidth: 1)
                }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 34)

            symbol

            Text(title)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .padding(.top, 20)

            Text(message)
                .font(.system(size: 14.5))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            controls
                .padding(.top, 24)

            Spacer(minLength: 24)

            if session.state != .locked {
                preferences
                    .padding(.horizontal, 28)
                    .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(
                colors: [stateColor.opacity(0.13), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: windowCornerRadius, style: .continuous))
    }

    private var symbol: some View {
        ZStack {
            Circle()
                .fill(stateColor.opacity(0.12))
                .frame(width: 88, height: 88)

            Image(systemName: iconName)
                .font(.system(size: 40, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(stateColor)
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch session.state {
        case .idle:
            primaryButton("Start Cleaning") { session.startCleaning() }
        case .checkingPermission:
            ProgressView()
                .controlSize(.large)
                .frame(height: 44)
        case .awaitingPermission:
            VStack(spacing: 10) {
                primaryButton("Open System Settings") {
                    session.openAccessibilitySettings()
                }
                secondaryButton("Check Again") { session.checkPermissionAgain() }
            }
        case .locked:
            lockProgress
        case .failed:
            VStack(spacing: 10) {
                primaryButton("Try Again") { session.checkPermissionAgain() }
                secondaryButton("Quit") { session.finishAndQuit() }
            }
        }
    }

    private var preferences: some View {
        VStack(spacing: 0) {
            preferenceRow(
                title: "Lock immediately on launch",
                detail: "Start cleaning as soon as the app opens.",
                isOn: $lockOnLaunch
            )

            preferenceDivider

            preferenceRow(
                title: "Quit after cleaning",
                detail: "Close the app when the lock ends.",
                isOn: $quitAfterCleaning
            )

            preferenceDivider

            preferenceRow(
                title: "Auto-unlock timer",
                detail: "Safety unlock if the hold cannot be completed. Off unless you turn it on.",
                isOn: $autoUnlockEnabled
            )

            if autoUnlockEnabled {
                preferenceDivider
                autoUnlockDurationRow
            }
        }
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
    }

    private var preferenceDivider: some View {
        Divider()
            .padding(.leading, 16)
    }

    private var autoUnlockDurationRow: some View {
        Stepper(
            value: $autoUnlockMinutes,
            in: CleaningPreferences.minimumAutoUnlockMinutes...CleaningPreferences.maximumAutoUnlockMinutes
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Unlock after \(autoUnlockMinutes) min")
                    .font(.subheadline.weight(.medium))
                Text("The lock ends when this time runs out.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    @ViewBuilder
    private var lockProgress: some View {
        VStack(spacing: 8) {
            if let progress = session.unlockHoldProgress {
                ProgressView(value: progress, total: 1)
                    .tint(stateColor)
                    .frame(width: 280)
                Text(holdCaption(progress))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let remaining = session.autoUnlockSecondsRemaining {
                Text("Auto-unlock in \(autoUnlockClock(remaining))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 44)
    }

    private func holdCaption(_ progress: Double) -> String {
        let seconds = min(10, Int((progress * 10).rounded(.down)))
        return "\(seconds) / 10"
    }

    private func autoUnlockClock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func preferenceRow(
        title: String,
        detail: String,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    @ViewBuilder
    private var closeButton: some View {
        Button {
            session.finishAndQuit()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .background(.primary.opacity(0.07), in: Circle())
        .contentShape(Circle())
        .help("Quit")
    }

    @ViewBuilder
    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        if #available(macOS 26.0, *) {
            Button(title, action: action)
                .buttonStyle(.glassProminent)
                .tint(stateColor)
                .controlSize(.large)
        } else {
            Button(title, action: action)
                .buttonStyle(.borderedProminent)
                .tint(stateColor)
                .controlSize(.large)
        }
    }

    @ViewBuilder
    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        if #available(macOS 26.0, *) {
            Button(title, action: action)
                .buttonStyle(.glass)
                .controlSize(.large)
        } else {
            Button(title, action: action)
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
    }

    private var title: String {
        switch session.state {
        case .idle: "Clean Your Keyboard"
        case .checkingPermission: "Getting Ready"
        case .awaitingPermission: "Permission Needed"
        case .locked: "Input Locked"
        case .failed: "Couldn’t Lock Input"
        }
    }

    private var message: String {
        switch session.state {
        case .idle:
            "Locks the keyboard, mouse, and trackpad. Unlock by holding both Command keys and the trackpad for 10 seconds. Turn on the auto-unlock timer first if you might not be able to do that."
        case .checkingPermission:
            "Starting input protection…"
        case .awaitingPermission:
            "Allow Accessibility access so keyboard and pointer input can be blocked, then return here and check again."
        case .locked:
            unlockInstruction
        case .failed(let reason):
            reason
        }
    }

    private var iconName: String {
        switch session.state {
        case .idle, .checkingPermission: "keyboard"
        case .awaitingPermission: "lock.open"
        case .locked: "lock.fill"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var stateColor: Color {
        switch session.state {
        case .idle, .checkingPermission: .blue
        case .awaitingPermission: .orange
        case .locked: .green
        case .failed: .red
        }
    }
}
