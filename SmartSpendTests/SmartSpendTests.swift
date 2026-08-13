import XCTest
@testable import SmartSpend

final class SmartSpendTests: XCTestCase {
    func testMinorUnitConversion() throws {
        XCTAssertEqual(try minorUnits(from: "125.50"), 12_550)
        XCTAssertEqual(try minorUnits(from: "1,000"), 100_000)
    }

    func testReportGroupsSpendByPersonAndCategory() {
        let userId = "user-1"
        let entries = [
            LedgerEntry(id: "1", familyId: "family-1", mode: .family, type: .expense, amountMinor: 10_000, currency: "INR", date: Date(timeIntervalSince1970: 1_788_528_000), categoryId: "food", merchant: "Cafe", notes: "", paidByUserId: userId, updatedAtMs: 1, version: 1, tombstone: false, syncStatus: .synced),
            LedgerEntry(id: "2", familyId: "family-1", mode: .family, type: .expense, amountMinor: 25_000, currency: "INR", date: Date(timeIntervalSince1970: 1_788_614_400), categoryId: "groceries", merchant: "Market", notes: "", paidByUserId: userId, updatedAtMs: 2, version: 1, tombstone: false, syncStatus: .synced),
            LedgerEntry(id: "3", familyId: nil, mode: .individual, type: .income, amountMinor: 90_000, currency: "INR", date: .now, categoryId: "salary", merchant: "Salary", notes: "", paidByUserId: userId, updatedAtMs: 3, version: 1, tombstone: false, syncStatus: .localOnly)
        ]
        let members = [FamilyMember(familyId: "family-1", userId: userId, email: "person@example.com", displayName: "Person", role: .owner, active: true)]
        let report = ReportGenerator().build(entries: entries, members: members, categories: standardCategories)

        XCTAssertEqual(report.totalMinor, 35_000)
        XCTAssertEqual(report.personSpend.first?.label, "Person")
        XCTAssertEqual(report.categorySpend.first?.label, "Groceries")
        XCTAssertEqual(report.highestMonthly.first?.merchant, "Market")
    }

    func testEmailValidation() {
        XCTAssertTrue("balagurunath.work01@gmail.com".isEmailLike)
        XCTAssertFalse("not-an-email".isEmailLike)
    }
}

