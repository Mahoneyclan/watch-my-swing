// The lasting record of each saved swing, in versions, so records already on a device can always be read by
// a newer app (owner, 14 Dec 2026: before testers have data we can't migrate). A version is never edited
// once released: changes go in a new version with a migration stage. New fields are optional, and nil
// means "not known" (records rebuilt from a file name never get a guess). Field names are permanent.
import Foundation
import SwiftData

/// The current version: the rest of the app uses this.
typealias SavedSwing = SwingSchemaV2.SavedSwing

enum SwingSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [SavedSwing.self] }

    /// As first released (slice 4 phase A, 14 Dec 2026).
    @Model
    final class SavedSwing {
        @Attribute(.unique) var fileName: String
        var sessionID: String
        var savedAt: Date
        var clubRawValue: String
        var sideRawValue: String
        var number: Int
        var kept: Bool
        var bytes: Int64
        var impactInClip: Double?
        var momentInClip: Double?
        var otherFileName: String?
        var otherMomentInClip: Double?

        init(fileName: String, sessionID: String, savedAt: Date, clubRawValue: String, sideRawValue: String,
             number: Int, kept: Bool, bytes: Int64) {
            self.fileName = fileName
            self.sessionID = sessionID
            self.savedAt = savedAt
            self.clubRawValue = clubRawValue
            self.sideRawValue = sideRawValue
            self.number = number
            self.kept = kept
            self.bytes = bytes
        }
    }
}

enum SwingSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [SavedSwing.self] }

    /// V1, plus what swing analysis will need that's only known while filming (plan: analysis-ready.md).
    @Model
    final class SavedSwing {
        /// The clip's file name in the swings folder (never a full path: the app's folder moves on updates).
        @Attribute(.unique) var fileName: String
        /// Swings filmed in one session share this. Rebuilt records use "rebuilt-" and the first swing's name.
        var sessionID: String
        var savedAt: Date
        var clubRawValue: String
        var sideRawValue: String
        var number: Int
        var kept: Bool
        var bytes: Int64
        /// Seconds into the clip, in the picture's timeline; nil for records rebuilt from a file name.
        var impactInClip: Double?
        var momentInClip: Double?
        var otherFileName: String?
        var otherMomentInClip: Double?

        // Added in V2. Nil: not known (filmed before V2, or rebuilt from a file name).
        /// SwingView raw value: face-on or down-the-line, as set on the filming screen.
        var viewRawValue: String?
        /// Handedness raw value, from Settings.
        var handednessRawValue: String?
        /// The device's model identifier, e.g. "iPhone18,3".
        var deviceModel: String?
        /// The camera's AVCaptureDevice type, e.g. "AVCaptureDeviceTypeBuiltInWideAngleCamera".
        var cameraLens: String?
        var zoomFactor: Double?
        /// Gravity in the device's own axes (in g) when the clip was saved: the camera's true vertical.
        var gravityX: Double?
        var gravityY: Double?
        var gravityZ: Double?
        /// FramingAdvice raw value: the framing check's last answer before the swing.
        var framingRawValue: String?
        /// The golfer's tracked height as a share of the picture's height, last seen before the swing.
        var golferHeightInFrame: Double?
        /// ImpactSource raw value: heard or kept, here or on the other device.
        var impactSourceRawValue: String?
        /// The link's best clock-sync round trip (seconds) when the swing was saved: how exact the line-up is.
        var clockRoundTrip: Double?
        /// "1.0 (5)": the app's version and build.
        var appBuild: String?

        init(fileName: String, sessionID: String, savedAt: Date, club: ClubGroup, side: CameraSide, number: Int,
             kept: Bool, bytes: Int64) {
            self.fileName = fileName
            self.sessionID = sessionID
            self.savedAt = savedAt
            clubRawValue = club.rawValue
            sideRawValue = side.rawValue
            self.number = number
            self.kept = kept
            self.bytes = bytes
        }
    }
}

enum SwingMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SwingSchemaV1.self, SwingSchemaV2.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SwingSchemaV1.self, toVersion: SwingSchemaV2.self)]
    }
}

extension SwingSchemaV2 {
    /// The swing records' store: on the device at `url` (the default location when nil), or in memory.
    static func container(at url: URL? = nil, inMemory: Bool = false) throws -> ModelContainer {
        let configuration = if let url {
            ModelConfiguration(url: url)
        } else {
            ModelConfiguration(isStoredInMemoryOnly: inMemory)
        }
        return try ModelContainer(for: Schema(versionedSchema: SwingSchemaV2.self), migrationPlan: SwingMigrationPlan.self,
                                  configurations: configuration)
    }
}

extension SwingSchemaV2.SavedSwing {
    /// The V2 fields as one value. Unknown raw values (from a later app) read as nil.
    var facts: SwingFacts {
        get {
            SwingFacts(view: viewRawValue.flatMap(SwingView.init(rawValue:)),
                       handedness: handednessRawValue.flatMap(Handedness.init(rawValue:)),
                       deviceModel: deviceModel, cameraLens: cameraLens, zoomFactor: zoomFactor,
                       gravity: gravityX.flatMap { x in gravityY.flatMap { y in gravityZ.map { Gravity(x: x, y: y, z: $0) } } },
                       framing: framingRawValue.flatMap(FramingAdvice.init(rawValue:)),
                       golferHeightInFrame: golferHeightInFrame,
                       impactSource: impactSourceRawValue.flatMap(ImpactSource.init(rawValue:)),
                       clockRoundTrip: clockRoundTrip, appBuild: appBuild)
        }
        set {
            viewRawValue = newValue.view?.rawValue
            handednessRawValue = newValue.handedness?.rawValue
            deviceModel = newValue.deviceModel
            cameraLens = newValue.cameraLens
            zoomFactor = newValue.zoomFactor
            gravityX = newValue.gravity?.x
            gravityY = newValue.gravity?.y
            gravityZ = newValue.gravity?.z
            framingRawValue = newValue.framing?.rawValue
            golferHeightInFrame = newValue.golferHeightInFrame
            impactSourceRawValue = newValue.impactSource?.rawValue
            clockRoundTrip = newValue.clockRoundTrip
            appBuild = newValue.appBuild
        }
    }
}
