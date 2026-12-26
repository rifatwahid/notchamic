import Foundation

/// Switches between light and dark mode the way System Settings does, with a private function of macOS. Asking System
/// Events to do it would need the Automation permission.
enum Appearance {
    /// False if this macOS doesn't have the function.
    static func setDark(_ dark: Bool) -> Bool {
        guard let framework = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(framework, "SLSSetAppearanceThemeLegacy") else { return false }
        unsafeBitCast(symbol, to: (@convention(c) (Bool) -> Void).self)(dark)
        return true
    }
}
