import Foundation

/// User-selectable action in the Dashboard UI.
public enum RuleActionType: String, CaseIterable, Identifiable, Codable, Sendable {
    case block = "🚫 自动挂断"
    case identify = "🏷️ 标记提醒"
    case allow = "✓ 允许来电"
    public var id: String { rawValue }
}

/// A persisted rule item for user-defined wildcard or exact number rules.
public struct ActiveRuleItem: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var pattern: String
    public var action: RuleActionType
    public var label: String?
    public var count: Int
    public var createdAt: Date
    public var updatedAt: Date { revision ?? createdAt }
    private var revision: Date?

    public init(
        id: UUID = UUID(),
        pattern: String,
        action: RuleActionType,
        label: String? = nil,
        count: Int = 1,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.pattern = pattern
        self.action = action
        self.label = label
        self.count = count
        self.createdAt = createdAt
        self.revision = updatedAt
    }
}
