import Foundation

/// Phase 0 scaffold for local audio playback and CUE sheet support (full port in Phase 5).
public enum LocalAudioEngineVersion {
    public static let moduleName = "LocalAudioEngine"
    public static let supportedExtensions: Set<String> = ["mp3", "aac", "m4a", "flac", "wav", "aiff", "alac"]
}
