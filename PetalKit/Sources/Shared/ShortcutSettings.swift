public struct ShortcutSettings: Hashable, Sendable {
    public var dictate: ShortcutSetting
    public var pasteLast: ShortcutSetting
    public var cancel: ShortcutSetting

    public init(dictate: ShortcutSetting = .off, pasteLast: ShortcutSetting = .off, cancel: ShortcutSetting = .off) {
        self.dictate = dictate
        self.pasteLast = pasteLast
        self.cancel = cancel
    }

    public subscript(action: ShortcutAction) -> ShortcutSetting {
        get {
            switch action {
            case .dictate: dictate
            case .pasteLast: pasteLast
            case .cancel: cancel
            }
        }
        set {
            switch action {
            case .dictate: dictate = newValue
            case .pasteLast: pasteLast = newValue
            case .cancel: cancel = newValue
            }
        }
    }

    public func refusal(of trigger: ShortcutTrigger, for action: ShortcutAction) -> ShortcutRefusal? {
        if let refusal = action.refusal(of: trigger) { return refusal }
        return ShortcutAction.allCases
            .first { $0 != action && onePress(of: trigger, for: action, alsoFires: $0) }
            .map(ShortcutRefusal.alsoFires)
    }

    public func service(of action: ShortcutAction) -> ShortcutService {
        guard let trigger = self[action].trigger, action.refusal(of: trigger) == nil else { return .off }
        let winner = ShortcutAction.allCases.first { $0.outranks(action) && onePress(of: trigger, for: action, alsoFires: $0) }
        return winner.map { .yields(trigger, to: $0) } ?? .served(trigger)
    }

    public func served(whileRecording isRecording: Bool) -> [ShortcutAction: ShortcutTrigger] {
        var served: [ShortcutAction: ShortcutTrigger] = [:]
        for action in ShortcutAction.allCases where isRecording || !action.needsRecording {
            if case let .served(trigger) = service(of: action) { served[action] = trigger }
        }
        return served
    }

    private func onePress(of trigger: ShortcutTrigger, for action: ShortcutAction, alsoFires other: ShortcutAction) -> Bool {
        guard case let .served(served) = service(of: other) else { return false }
        return served.conflicts(with: trigger)
            || action.firesOnEveryEscape(servedOn: trigger) && served.onePress.key == .escape
            || other.firesOnEveryEscape(servedOn: served) && trigger.onePress.key == .escape
    }
}

private extension ShortcutAction {
    func firesOnEveryEscape(servedOn trigger: ShortcutTrigger) -> Bool {
        self == .cancel && trigger == .escape
    }

    var needsRecording: Bool {
        switch self {
        case .dictate, .pasteLast: false
        case .cancel: true
        }
    }

    func outranks(_ other: Self) -> Bool {
        rank < other.rank
    }

    var rank: Int {
        switch self {
        case .dictate: 1
        case .pasteLast: 2
        case .cancel: 3
        }
    }
}

public enum ShortcutService: Hashable, Sendable {
    case off
    case served(ShortcutTrigger)
    case yields(ShortcutTrigger, to: ShortcutAction)

    public var trigger: ShortcutTrigger? {
        switch self {
        case .off: nil
        case let .served(trigger), let .yields(trigger, _): trigger
        }
    }
}
