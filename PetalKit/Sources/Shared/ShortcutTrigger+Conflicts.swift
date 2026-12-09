import Carbon.HIToolbox

extension ShortcutTrigger {
    func conflicts(with other: ShortcutTrigger) -> Bool {
        let (mine, theirs) = (onePress, other.onePress)
        switch (mine.key, theirs.key) {
        case let (key?, otherKey?):
            // A Carbon hot key fires whether or not fn is down, so fn does not tell two keys apart.
            return key == otherKey && SidedModifier.allCases.allSatisfy { group in
                switch (mine.modifiers[group], theirs.modifiers[group]) {
                case (nil, nil): true
                case let (side?, otherSide?): side.canBeSameKey(as: otherSide)
                default: false
                }
            }
        case (nil, _?):
            return firesOnOnePress && theirs.alwaysHolds(mine.modifiers)
        case (_?, nil):
            return other.firesOnOnePress && mine.alwaysHolds(theirs.modifiers)
        case (nil, nil):
            return mine.alwaysHolds(theirs.modifiers) || theirs.alwaysHolds(mine.modifiers)
        }
    }
}

private extension ShortcutTrigger {
    var firesOnOnePress: Bool {
        if case .chord = self { true } else { false }
    }
}

private extension KeyChord {
    func alwaysHolds(_ needed: ModifierSet) -> Bool {
        // fn as a trigger means an Apple keyboard, where F1 to F12 need fn unless the user changed a setting.
        let holdsFn = !needed.function || modifiers.function || key.map(KeyCode.functionRow.contains) == true
        return holdsFn && SidedModifier.allCases.allSatisfy { group in
            guard let side = needed[group] else { return true }
            guard let held = modifiers[group] else { return false }
            return side == .either || held == side
        }
    }
}

private extension KeyCode {
    static let functionRow = Set([
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
    ].compactMap { KeyCode(rawValue: UInt16($0)) })
}

private extension ModifierSide {
    func canBeSameKey(as other: ModifierSide) -> Bool {
        self == .either || other == .either || self == other
    }
}
