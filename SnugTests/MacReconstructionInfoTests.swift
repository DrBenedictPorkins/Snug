import Testing
import Foundation
@testable import Snug

@Suite struct MacReconstructionInfoTests {
    @Test func toolLinkPointsAtPublicMacToolFolder() {
        let url = MacReconstructionInfo.toolURL
        #expect(url.scheme == "https")
        #expect(url.host() == "github.com")
        #expect(url.path() == "/DrBenedictPorkins/Snug/tree/main/MacTool")
    }

    @Test func howSectionNamesTheExportButton() {
        let how = MacReconstructionInfo.sections.first { $0.title == "How" }
        #expect(how?.body.contains("Export photos above") == true)
    }
}
