import Foundation

/// Represents an identification entry to be added to CallKit.
public struct IdentificationEntry: Hashable, Comparable, Sendable {
    public let phoneNumber: Int64
    public let label: String

    public init(phoneNumber: Int64, label: String) {
        self.phoneNumber = phoneNumber
        self.label = label
    }

    public static func < (lhs: IdentificationEntry, rhs: IdentificationEntry) -> Bool {
        return lhs.phoneNumber < rhs.phoneNumber
    }
}
