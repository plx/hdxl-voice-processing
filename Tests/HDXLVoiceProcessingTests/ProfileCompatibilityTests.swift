import Foundation
import HDXLVoiceProcessing
import Testing

/// Contract fixtures deliberately hold every scalar constant. Changing the
/// smoothing recipe alone must invalidate reuse, independently of the numbers.
@Test func changingOnlySmoothingRejectsStoredCalibrationAndActiveTarget() throws {
    let fixture = try TargetTestFixture(dataset: targetTestDataset())
    let model = try #require(fixture.evaluate(fixture.fit()).activated)
    let take = fixture.reference
    let recipe = try #require(take.profile.cpps)
    let settings = recipe.settings
    let changed = CPPSProfile(
        cepstrogram: recipe.cepstrogram,
        settings: try CPPSConfiguration(
            timeWindowSeconds: settings.timeWindowSeconds * 2,
            quefrencyWindowSeconds: settings.quefrencyWindowSeconds,
            subtractTrendBeforeSmoothing: settings.subtractTrendBeforeSmoothing,
            pitchTolerance: settings.pitchTolerance, prominence: settings.prominence))
    let before = try recipe.identity()
    let after = try changed.identity()
    #expect(before.identifier == after.identifier)
    #expect(before.sha256 != after.sha256)

    let schedule = try AnalysisScheduleProfile(
        inputFormat: take.profile.inputFormat, channels: take.profile.channels,
        levels: take.profile.levels, pitch: take.profile.pitch, cpps: changed,
        hnr: take.profile.hnr,
        swipePrime: take.profile.swipePrime)
    let revised = try targetTestCopy(take, profile: schedule)
    #expect(take.profileIdentity.identifier == revised.profileIdentity.identifier)
    #expect(take.profileIdentity.sha256 != revised.profileIdentity.sha256)

    let original = try #require(fixture.training[take.id])
    let cached = try JSONDecoder().decode(
        CalibrationAnalysisRecord.self, from: JSONEncoder().encode(original))
    let accepted = try PersonalTargetObservation(take: take, analysis: cached)
    #expect(model.prediction(for: accepted).predicted != nil)
    #expect(throws: CalibrationError.incompatibleDataset) {
        try PersonalTargetObservation(take: revised, analysis: cached)
    }

    let fresh = try PersonalTargetObservation(take: revised, analysis: targetTestRecord(revised))
    #expect(fresh.cpps == accepted.cpps)
    #expect(fresh.level == accepted.level)
    #expect(fresh.pitch == accepted.pitch)
    let prediction = model.prediction(for: fresh)
    #expect(prediction.predicted == nil)
    #expect(prediction.reasons == [.differentProfile])
    #expect(throws: PersonalTargetError.invalidValidationEvidence) {
        try PersonalTargetFitter.fit(
            dataset: fixture.dataset, split: fixture.split, trainingAnalyses: fixture.training,
            referenceTakeID: take.id, validation: targetTestValidation(schedule),
            policy: PersonalTargetPolicy())
    }
}
