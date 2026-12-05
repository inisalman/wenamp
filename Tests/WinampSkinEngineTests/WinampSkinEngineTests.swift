import Foundation
import Testing
@testable import WinampSkinEngine

@Test func zipHeaderCheckWorks() {
    #expect(WinampSkinEngineVersion.isValidZipHeader(Data([0x50, 0x4B, 0x03, 0x04])))
    #expect(!WinampSkinEngineVersion.isValidZipHeader(Data([0x00, 0x01, 0x02, 0x03])))
}
