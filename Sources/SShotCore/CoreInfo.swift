import Foundation

public enum CoreInfo {
    public static var version: String {
        AppVersion.displayString()
    }
}
