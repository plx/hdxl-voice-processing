enum GuideError: Error {
    case check(String)
}

@main
enum VoiceGuide {
    static func main() async throws {
        try await checkOffline()
        try await checkComparison()
        print("Passed offline, unavailable, profiles, spectrum, cepstrum and replay")
    }
}
