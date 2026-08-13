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

    func testRecurrenceRuleCalculatesNextDate() throws {
        let calendar = Calendar(identifier: .gregorian)
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 13)))

        XCTAssertEqual(
            RecurrenceRule.weekly.nextDate(after: start, calendar: calendar),
            calendar.date(from: DateComponents(year: 2026, month: 8, day: 20))
        )
        XCTAssertEqual(
            RecurrenceRule.monthly.nextDate(after: start, calendar: calendar),
            calendar.date(from: DateComponents(year: 2026, month: 9, day: 13))
        )
        XCTAssertNil(RecurrenceRule.none.nextDate(after: start, calendar: calendar))
    }

    @MainActor
    func testBudgetAlertsTriggerWhenMonthlySpendCrossesThreshold() throws {
        let viewModel = SmartSpendViewModel()
        viewModel.categories = standardCategories
        viewModel.budgets = [
            Budget(id: "budget-food", categoryId: "food", name: "Food", period: "Monthly", amountMinor: 10_000, alertPercent: 80, active: true)
        ]
        viewModel.trackingMode = .individual
        viewModel.entries = [
            LedgerEntry(id: "1", familyId: nil, mode: .individual, type: .expense, amountMinor: 8_500, currency: "INR", date: try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 13))), categoryId: "food", merchant: "Lunch", notes: "", paymentMethod: .upi, paidByUserId: "user-1", updatedAtMs: 1, version: 1, tombstone: false, syncStatus: .localOnly)
        ]

        let alerts = viewModel.budgetAlerts(now: try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 20))))

        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.budgetName, "Food")
        XCTAssertEqual(alerts.first?.percentUsed, 85)
    }

    @MainActor
    func testTransactionFilterSearchesPaymentMethodAndMerchant() {
        let viewModel = SmartSpendViewModel()
        viewModel.trackingMode = .individual
        viewModel.categories = standardCategories
        viewModel.entries = [
            LedgerEntry(id: "1", familyId: nil, mode: .individual, type: .expense, amountMinor: 1_000, currency: "INR", date: .now, categoryId: "food", merchant: "Cafe", notes: "", paymentMethod: .upi, paidByUserId: "user-1", updatedAtMs: 1, version: 1, tombstone: false, syncStatus: .localOnly),
            LedgerEntry(id: "2", familyId: nil, mode: .individual, type: .income, amountMinor: 50_000, currency: "INR", date: .now, categoryId: "other", merchant: "Salary", notes: "", paymentMethod: .bankTransfer, paidByUserId: "user-1", updatedAtMs: 1, version: 1, tombstone: false, syncStatus: .localOnly)
        ]

        XCTAssertEqual(viewModel.filteredEntries(searchText: "upi").map(\.id), ["1"])
        XCTAssertEqual(viewModel.filteredEntries(searchText: "salary", type: .income).map(\.id), ["2"])
    }
}
