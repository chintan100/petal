public struct ShortcutSettings: Hashable, Sendable {
    public var dictate: ShortcutSetting
    public var pasteLast: ShortcutSetting

    public init(dictate: ShortcutSetting = .off, pasteLast: ShortcutSetting = .off) {
        self.dictate = dictate
        self.pasteLast = pasteLast
    }

    public subscript(action: ShortcutAction) -> ShortcutSetting {
        get {
            switch action {
            case .dictate: dictate
            case .pasteLast: pasteLast
            }
        }
        set {
            switch action {
            case .dictate: dictate = newValue
            case .pasteLast: pasteLast = newValue
            }
        }
    }

    public func refusal(of trigger: ShortcutTrigger, for action: ShortcutAction) -> ShortcutRefusal? {
        if let refusal = action.refusal(of: trigger) { return refusal }
        let served = self.served
        return ShortcutAction.allCases
            .first { $0 != action && served[$0]?.conflicts(with: trigger) == true }
            .map(ShortcutRefusal.alsoFires)
    }

    public func service(of action: ShortcutAction) -> ShortcutService {
        guard let trigger = self[action].trigger, action.refusal(of: trigger) == nil else { return .off }
        let winner = ShortcutAction.allCases.first { other in
            guard other.outranks(action), case let .served(served) = service(of: other) else { return false }
            return served.conflicts(with: trigger)
        }
        return winner.map { .yields(trigger, to: $0) } ?? .served(trigger)
    }

    public var served: [ShortcutAction: ShortcutTrigger] {
        var served: [ShortcutAction: ShortcutTrigger] = [:]
        for action in ShortcutAction.allCases {
            if case let .served(trigger) = service(of: action) { served[action] = trigger }
        }
        return served
    }
}

private extension ShortcutAction {
    func outranks(_ other: Self) -> Bool {
        rank < other.rank
    }

    var rank: Int {
        switch self {
        case .dictate: 1
        case .pasteLast: 2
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
