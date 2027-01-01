#if os(iOS)
import Foundation
import Testing
@testable import MovixTV

/// Règles propres à l'appli iPhone : notifications, commentaires et téléchargements.
@MainActor
struct PhoneRulesTests {
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func alertsComeTheDayBeforeOrTheSameDay() {
        func moment(_ now: String) -> Date? { AlertNotifications.moment("2027-01-12", now: date(now), calendar: utc) }
        #expect(moment("2027-01-05T08:00:00Z") == date("2027-01-11T10:00:00Z"))
        #expect(moment("2027-01-11T12:00:00Z") == date("2027-01-12T10:00:00Z"))
        #expect(moment("2027-01-12T12:00:00Z") == nil)
        #expect(AlertNotifications.moment("bientôt") == nil)
    }

    @Test func commentsAreReadAsTheServerSendsThem() throws {
        let data = Data(#"{"comments":[{"id":4,"profile_id":"p1","username":"Nina","avatar":null,"content":"Bien","is_spoiler":1,"is_vip":0,"is_admin":0,"is_edited":1,"created_at":1798800000000,"repliesCount":2,"reactions":3,"userReaction":true},{"id":5}],"total":2,"hasMore":true}"#.utf8)
        let page = try CommentPage(data, .comment)
        let first = try #require(page.items.first)
        #expect(page.items.count == 1 && page.total == 2 && page.hasMore)
        #expect(first.spoiler && first.edited && first.liked && !first.vip)
        #expect(first.replies == 2 && first.likes == 3 && first.date == Date(timeIntervalSince1970: 1_798_800_000))
        #expect(throws: (any Error).self) { try CommentPage(Data("[]".utf8), .comment) }
    }

    @Test func aDownloadStaysInsideItsProfileAndAgeLimit() {
        func item(_ limit: Int) -> Download {
            Download(key: "k", type: .movie, tmdbId: 1, title: "A", source: "", profile: "p1", limit: limit)
        }
        #expect(item(0).isOpen(profile: "p1", limit: 0))
        #expect(!item(0).isOpen(profile: "p2", limit: 0))
        #expect(!item(0).isOpen(profile: "p1", limit: 12))
        #expect(!item(16).isOpen(profile: "p1", limit: 12))
        #expect(item(12).isOpen(profile: "p1", limit: 16))
        #expect(!item(0).isOpen(profile: "p1", limit: nil))
    }
}
#endif
