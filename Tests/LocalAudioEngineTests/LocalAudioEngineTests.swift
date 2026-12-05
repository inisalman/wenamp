import Testing
@testable import LocalAudioEngine

@Test func localAudioExtensionsIncludeFlacAndMp3() {
    #expect(LocalAudioEngineVersion.supportedExtensions.contains("flac"))
    #expect(LocalAudioEngineVersion.supportedExtensions.contains("mp3"))
}
