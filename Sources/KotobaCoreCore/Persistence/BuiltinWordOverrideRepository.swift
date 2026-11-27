import Foundation

public protocol BuiltinWordOverrideRepository {
    func upsertOverride(_ override: BuiltinWordOverride) throws
    func deleteOverride(builtinWordID: UUID) throws
    func fetchOverride(builtinWordID: UUID) throws -> BuiltinWordOverride?
    func fetchOverrides() throws -> [BuiltinWordOverride]
}
