import Foundation

extension KeyedDecodingContainer {
    /// Settings fall back one value at a time. A field written by a newer or older version
    /// (missing, mistyped or an unknown enum case) must not turn the whole file into "corrupt".
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        try? decodeIfPresent(type, forKey: key)
    }

    /// An unknown modifier would silently change the meaning of a chord, so reject the whole set instead.
    func lenientModifiers(forKey key: Key) -> Set<GestureModifier>? {
        guard let raw = lenient([String].self, forKey: key) else { return nil }
        let modifiers = raw.compactMap(GestureModifier.init(rawValue:))
        return modifiers.count == raw.count ? Set(modifiers) : nil
    }
}
