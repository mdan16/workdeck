import Testing
@testable import WorkdeckCore

struct BlockIDTests {
    @Test func format() throws {
        let generator = BlockIDGenerator()
        for _ in 0..<200 {
            let id = try generator.generate(avoiding: [])
            #expect(id.count == 5)
            #expect(id.first == "t")
            #expect(id.dropFirst().allSatisfy { BlockIDGenerator.alphabet.contains($0) })
        }
    }

    @Test func retriesOnCollision() throws {
        let candidates = SequenceCandidates(["t8f3a", "t8f3a", "tnew1"])
        #expect(try candidates.generator.generate(avoiding: ["t8f3a"]) == "tnew1")
    }

    @Test func givesUpEventually() {
        let generator = BlockIDGenerator { "t0000" }
        #expect(throws: VaultError.blockIDExhausted) {
            try generator.generate(avoiding: ["t0000"])
        }
    }
}
