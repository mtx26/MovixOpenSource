import Foundation
import Testing
@testable import MovixTV

struct ParentalRulesTests {
    @Test func onlyLooserLimitsNeedTheCode() {
        #expect(ParentalRules.loosens(from: 12, to: 0))
        #expect(ParentalRules.loosens(from: 12, to: 16))
        #expect(!ParentalRules.loosens(from: 12, to: 12))
        #expect(!ParentalRules.loosens(from: 12, to: 7))
        #expect(!ParentalRules.loosens(from: 0, to: 7))
        #expect(!ParentalRules.loosens(from: 0, to: 0))
        // Limite pas encore connue : le code est demandé.
        #expect(ParentalRules.loosens(from: nil, to: 7))
    }

    @Test func codesAreFourPlainDigits() {
        #expect(ParentalRules.isValid("0420"))
        for bad in ["", "123", "12345", "12a4", "١٢٣٤"] { #expect(!ParentalRules.isValid(bad)) }
    }

    @Test func serverAnswers() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("tests/fixtures/parental.json")
        struct Case: Decodable { let name: String; let status: Int; let code: String?; let outcome: String }
        struct Cases: Decodable { let answers: [Case] }
        for c in try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url)).answers where c.status != 200 {
            #expect(ParentalRules.outcome(refusal: c.code).rawValue == c.outcome, "\(c.name)")
        }
    }

    @Test func strictestLimitStaysAfterSignOut() {
        #expect(ParentalRules.limitAfterSignOut(profile: 12, local: 0) == 12)
        #expect(ParentalRules.limitAfterSignOut(profile: 12, local: 7) == 7)
        #expect(ParentalRules.limitAfterSignOut(profile: 0, local: 7) == 7)
        #expect(ParentalRules.limitAfterSignOut(profile: 0, local: 0) == 0)
        #expect(ParentalRules.limitAfterSignOut(profile: nil, local: 0) == AgeRules.unreadableLimit)
    }
}

@MainActor
struct ParentalLockTests {
    let suite = "movix.tests.parental.\(UUID().uuidString)"
    var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    @Test func codeIsCheckedAndKeptWithoutBeingReadable() async {
        let lock = ParentalLock(defaults: defaults)
        #expect(!lock.hasCode)
        #expect(!lock.guards(from: 12, to: 0))
        #expect(await lock.set("12") != .ok)
        #expect(!lock.hasCode)
        #expect(await lock.set("4821") == .ok)
        #expect(defaults.string(forKey: ParentalLock.codeKey)?.contains("4821") == false)
        let again = ParentalLock(defaults: defaults)
        #expect(again.hasCode)
        #expect(again.guards(from: 12, to: 0))
        #expect(again.locks(limit: 12))
        #expect(again.locks(limit: nil))
        #expect(!again.locks(limit: 0))
        #expect(await again.check("4822") == .wrong)
        #expect(await again.check("4821") == .ok)
        #expect(await again.remove("4821") == .ok)
        #expect(!ParentalLock(defaults: defaults).hasCode)
    }

    @Test func repeatedErrorsWaitEvenAfterRestart() async {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let lock = ParentalLock(defaults: defaults, now: { clock })
        await lock.set("4821")
        for _ in 1..<ParentalLock.maxFailures { #expect(await lock.check("0000") == .wrong) }
        #expect(await lock.check("0000") == .wait)
        // Même le bon code attend, appli relancée comprise.
        #expect(await ParentalLock(defaults: defaults, now: { clock }).check("4821") == .wait)
        clock += ParentalLock.pause + 1
        #expect(await lock.check("0000") == .wait)
        clock += ParentalLock.pause + 1
        #expect(await lock.check("4821") == .ok)
        #expect(await lock.check("0000") == .wrong)
    }

    /// Code du compte : le serveur répond, la télé suit.
    @Test func linkedTvAsksTheServer() async {
        var code: String?
        var answer: ParentalLock.Outcome?
        let lock = ParentalLock(defaults: defaults)
        lock.ask = { method, current, new in
            if let answer { return answer }
            guard code == nil || current == code else { return .wrong }
            if method == "PUT" { code = new }
            if method == "DELETE" { code = nil }
            return .ok
        }
        #expect(await lock.set("4821") == .ok)
        #expect(lock.ofAccount)
        #expect(await lock.set("2468", replacing: "0000") == .wrong)
        #expect(await lock.set("2468", replacing: "4821") == .ok)
        #expect(await lock.check("4821") == .wrong)
        #expect(await lock.check("2468") == .ok)
        // Serveur muet : refus, sauf pour accepter une nouvelle adresse (dernier code donné).
        answer = .offline
        #expect(await lock.check("2468") == .offline)
        #expect(await lock.check("2468", trustingCopy: true) == .ok)
        #expect(await lock.check("0000", trustingCopy: true) == .wrong)
        #expect(await lock.remove("2468") == .offline)
        #expect(lock.hasCode)
        answer = nil
        // Relancée, la télé sait encore que le compte a un code.
        #expect(ParentalLock(defaults: defaults).ofAccount)
        #expect(await lock.remove("2468") == .ok)
        #expect(!lock.hasCode)
    }

    @Test func accountCodeIsLearnedAndForgotten() async {
        let lock = ParentalLock(defaults: defaults)
        // Code de la télé seule : gardé tant que le compte n'en a pas.
        await lock.set("4821")
        lock.noteAccountCode(false)
        #expect(lock.hasCode && !lock.ofAccount)
        lock.noteAccountCode(true)
        #expect(lock.ofAccount)
        // Délié : le dernier code donné protège encore la télé.
        lock.noteUnlinked()
        #expect(lock.hasCode && !lock.ofAccount)
        #expect(await lock.check("4821") == .ok)
        // Retiré ailleurs : oublié ici aussi.
        lock.noteAccountCode(true)
        lock.noteAccountCode(false)
        #expect(!lock.hasCode)
    }

    @Test func lateAnswerDoesNotForgetANewCode() async {
        let lock = ParentalLock(defaults: defaults)
        lock.ask = { _, _, _ in .ok }
        let before = lock.version
        await lock.set("4821")
        lock.noteAccountCode(false, seen: before)
        #expect(lock.ofAccount)
        lock.noteAccountCode(false)
        #expect(!lock.ofAccount)
    }

    private func manager(limit: Int?) -> AccountManager {
        let account = Account(token: "t", userType: "oauth", userId: "1", profileId: "p1", profileName: "A", ageRestriction: limit)
        return AccountManager(api: AccountApi(session: .shared, hosts: ApiHostResolver(defaults: UserDefaults(suiteName: suite)!)),
                              vault: MemoryVault(account), defaults: defaults)
    }

    @Test func lostAccountKeepsTheLimitOnlyWithACode() async {
        let open = manager(limit: 12)
        open.signOutLocally()
        #expect(open.ageLimit == 0)
        // Code choisi sur la télé avant de la relier.
        await ParentalLock(defaults: defaults).set("4821")
        let locked = manager(limit: 12)
        locked.signOutLocally()
        #expect(locked.ageLimit == 12)
        #expect(locked.parental.locks(limit: locked.ageLimit))
    }
}
