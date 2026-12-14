// Analysis results, kept apart from the swing records so they can be thrown away and made again when the
// checks improve: one per swing per analyzer, tagged with the analyzer's version. Clips are never changed.
import Foundation
import SwiftData

enum AnalysisSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [AnalysisRecord.self] }

    @Model
    final class AnalysisRecord {
        /// The swing's clip file name and the analyzer's name: one result each.
        @Attribute(.unique) var key: String
        var swingFileName: String
        var analyzer: String
        var analyzerVersion: Int
        var analysedAt: Date
        /// SwingAnalysis as JSON.
        var result: Data

        init(swingFileName: String, analyzer: String, analyzerVersion: Int, analysedAt: Date, result: Data) {
            key = swingFileName + "|" + analyzer
            self.swingFileName = swingFileName
            self.analyzer = analyzer
            self.analyzerVersion = analyzerVersion
            self.analysedAt = analysedAt
            self.result = result
        }
    }
}

enum AnalysisMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [AnalysisSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

@MainActor
final class AnalysisStore {
    private let context: ModelContext

    init(container: ModelContainer) {
        context = ModelContext(container)
    }

    /// Its own file beside the swing records; in memory when `url` is nil.
    static func container(at url: URL?) throws -> ModelContainer {
        let configuration = url.map { ModelConfiguration(url: $0) } ?? ModelConfiguration(isStoredInMemoryOnly: true)
        return try ModelContainer(for: Schema(versionedSchema: AnalysisSchemaV1.self),
                                  migrationPlan: AnalysisMigrationPlan.self, configurations: configuration)
    }

    static func onDeviceURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Analysis.store")
    }

    func save(_ analysis: SwingAnalysis, for swingFileName: String, by analyzer: any SwingAnalyzer) throws {
        let data = try JSONEncoder().encode(analysis)
        if let old = try record(for: swingFileName, analyzer: analyzer.name) { context.delete(old) }
        context.insert(AnalysisSchemaV1.AnalysisRecord(swingFileName: swingFileName, analyzer: analyzer.name,
                                                       analyzerVersion: analyzer.version, analysedAt: .now, result: data))
        try context.save()
    }

    /// The stored result and the analyzer version that made it; nil if never analysed.
    func analysis(for swingFileName: String, analyzer: String) throws -> (analysis: SwingAnalysis, version: Int)? {
        guard let record = try record(for: swingFileName, analyzer: analyzer) else { return nil }
        return (try JSONDecoder().decode(SwingAnalysis.self, from: record.result), record.analyzerVersion)
    }

    /// Called when swings are deleted.
    func remove(for swingFileNames: [String]) throws {
        let names = Set(swingFileNames)
        try context.delete(model: AnalysisSchemaV1.AnalysisRecord.self, where: #Predicate { names.contains($0.swingFileName) })
        try context.save()
    }

    func removeAll() throws {
        try context.delete(model: AnalysisSchemaV1.AnalysisRecord.self)
        try context.save()
    }

    private func record(for swingFileName: String, analyzer: String) throws -> AnalysisSchemaV1.AnalysisRecord? {
        let key = swingFileName + "|" + analyzer
        return try context.fetch(FetchDescriptor<AnalysisSchemaV1.AnalysisRecord>(predicate: #Predicate { $0.key == key })).first
    }
}
