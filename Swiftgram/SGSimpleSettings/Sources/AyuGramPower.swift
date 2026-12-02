import Foundation

public enum AyuGramPower {
    public static let didChange = Notification.Name("AyuGram.Power.didChange")
    private static let capKey = "ayuGram.power.cap60"
    private static var capValue: Bool = UserDefaults.standard.bool(forKey: AyuGramPower.capKey)

    public static var cap60: Bool {
        get {
            return AyuGramPower.capValue
        }
        set {
            AyuGramPower.capValue = newValue
            UserDefaults.standard.set(newValue, forKey: AyuGramPower.capKey)
            NotificationCenter.default.post(name: AyuGramPower.didChange, object: nil)
        }
    }
}
