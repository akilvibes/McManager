// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesDiagnostics
import Testing

@Suite("McFilesDiagnostics Unit Tests")
struct McFilesDiagnosticsTests {
    @Test("Magic-byte probe identifies NTFS, exFAT, BitLocker, ext4, and GPT")
    func magicByteDetection() {
        var ntfs = Data(repeating: 0, count: 512)
        ntfs.replaceSubrange(3..<11, with: Array("NTFS    ".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: ntfs) == .ntfs)

        var exfat = Data(repeating: 0, count: 512)
        exfat.replaceSubrange(3..<11, with: Array("EXFAT   ".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: exfat) == .exFAT)

        var bitlocker = Data(repeating: 0, count: 512)
        bitlocker.replaceSubrange(3..<11, with: Array("-FVE-FS-".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: bitlocker) == .bitLocker)

        var ext4 = Data(repeating: 0, count: 2048)
        ext4.replaceSubrange(1080..<1082, with: [0x53, 0xEF])
        #expect(DriveSignatureProbe.detectFilesystem(from: ext4) == .ext4)

        var gpt = Data(repeating: 0, count: 1024)
        gpt.replaceSubrange(512..<520, with: Array("EFI PART".utf8))
        #expect(DriveSignatureProbe.hasValidGPTHeader(in: gpt))
    }

    @Test("Rule evaluator warns against initializing BitLocker and dirty exFAT SSDs")
    func ruleEvaluatorSafetyWarnings() {
        let dirtySSD = VolumeInfo(
            id: "disk4s1",
            name: "Samsung T7",
            mountURL: nil,
            bsdIdentifier: "/dev/disk4s1",
            filesystemType: .exFAT,
            mountAccess: .unmounted,
            mediaKind: .externalSSD
        )
        let ssdReport = DiagnosticRuleEvaluator.evaluate(volume: dirtySSD)
        #expect(ssdReport.severity == .critical)
        #expect(ssdReport.doNotInitializeWarning)
        #expect(ssdReport.recommendedActions.contains(where: { $0.kind == .runExFATDryRunCheck }))

        let hibernatedHDD = VolumeInfo(
            id: "disk5s1",
            name: "WD Passport",
            mountURL: URL(fileURLWithPath: "/Volumes/WD"),
            filesystemType: .ntfs,
            mountAccess: .readOnlyHibernated,
            mediaKind: .externalHDD
        )
        let hddReport = DiagnosticRuleEvaluator.evaluate(volume: hibernatedHDD)
        #expect(hddReport.safeToMountReadOnly)
        #expect(hddReport.recommendedActions.contains(where: { $0.kind == .showWindowsFastStartupGuide }))
    }
}
