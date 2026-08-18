import Foundation

enum TrackingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case individual = "INDIVIDUAL"
    case family = "FAMILY"

    var id: String { rawValue }
    var title: String { self == .individual ? "Individual" : "Family" }
}

enum MemberRole: String, Codable, CaseIterable, Identifiable, Sendable {
    case owner = "OWNER"
    case admin = "ADMIN"
    case member = "MEMBER"
    case auditor = "AUDITOR"
    case viewer = "VIEWER"

    var id: String { rawValue }
    var title: String { "\(rawValue.prefix(1))\(rawValue.dropFirst().lowercased())" }
}

enum EntryType: String, Codable, CaseIterable, Identifiable, Sendable {
    case expense = "EXPENSE"
    case income = "INCOME"

    var id: String { rawValue }
}

enum PaymentMethod: String, Codable, CaseIterable, Identifiable, Sendable {
    case cash = "cash"
    case upi = "upi"
    case debitCard = "debit_card"
    case creditCard = "credit_card"
    case bankTransfer = "bank_transfer"
    case wallet = "wallet"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cash: "Cash"
        case .upi: "UPI"
        case .debitCard: "Debit Card"
        case .creditCard: "Credit Card"
        case .bankTransfer: "Bank Transfer"
        case .wallet: "Wallet"
        }
    }

    var icon: String {
        switch self {
        case .cash: "indianrupeesign.circle.fill"
        case .upi: "qrcode"
        case .debitCard, .creditCard: "creditcard.fill"
        case .bankTransfer: "building.columns.fill"
        case .wallet: "wallet.pass.fill"
        }
    }
}

enum RecurrenceRule: String, Codable, CaseIterable, Identifiable, Sendable {
    case none = "NONE"
    case weekly = "WEEKLY"
    case monthly = "MONTHLY"
    case yearly = "YEARLY"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "Does not repeat"
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .yearly: "Yearly"
        }
    }

    func nextDate(after date: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .none:
            nil
        case .weekly:
            calendar.date(byAdding: .weekOfYear, value: 1, to: date)
        case .monthly:
            calendar.date(byAdding: .month, value: 1, to: date)
        case .yearly:
            calendar.date(byAdding: .year, value: 1, to: date)
        }
    }
}

enum SyncStatus: String, Codable, Sendable {
    case localOnly = "LOCAL_ONLY"
    case pending = "PENDING"
    case synced = "SYNCED"
    case failed = "FAILED"
}

struct UserProfile: Codable, Equatable, Sendable {
    var id: String
    var email: String
    var displayName: String
}

struct Family: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var ownerUserId: String
    var updatedAt: Date = .now
}

struct FamilyMember: Identifiable, Codable, Equatable, Sendable {
    var id: String { "\(familyId)-\(userId)" }
    var familyId: String
    var userId: String
    var email: String
    var displayName: String
    var role: MemberRole
    var active: Bool
}

struct Category: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var icon: String
    var colorHex: String
    var essential: Bool
}

struct Budget: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var categoryId: String?
    var name: String
    var period: String
    var amountMinor: Int64
    var alertPercent: Int
    var active: Bool
}

struct LedgerAccount: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var balanceMinor: Int64
    var currency: String
}

struct LedgerEntry: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var familyId: String?
    var mode: TrackingMode
    var type: EntryType
    var amountMinor: Int64
    var currency: String
    var date: Date
    var categoryId: String
    var merchant: String
    var notes: String
    var paymentMethod: PaymentMethod? = nil
    var recurrence: RecurrenceRule? = nil
    var recurringTemplateId: String? = nil
    var paidByUserId: String
    var updatedAtMs: Int64
    var version: Int
    var tombstone: Bool
    var syncStatus: SyncStatus
}

struct Session: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAtMs: Int64
    var user: UserProfile
}

struct AppCache: Codable, Sendable {
    var user: UserProfile?
    var trackingMode: TrackingMode
    var families: [Family]
    var members: [FamilyMember]
    var accounts: [LedgerAccount]
    var categories: [Category]
    var budgets: [Budget]
    var entries: [LedgerEntry]
}

struct DashboardSummary: Sendable {
    var spendingMinor: Int64
    var incomeMinor: Int64
    var budgetMinor: Int64
    var balanceMinor: Int64
}

struct BudgetAlert: Identifiable, Equatable, Sendable {
    var id: String
    var budgetName: String
    var spentMinor: Int64
    var limitMinor: Int64
    var alertPercent: Int

    var percentUsed: Int {
        guard limitMinor > 0 else { return 0 }
        return Int((Double(spentMinor) / Double(limitMinor) * 100.0).rounded())
    }

    var overLimit: Bool { spentMinor > limitMinor }
}

struct ReportRow: Identifiable, Equatable, Sendable {
    var id: String { label }
    var label: String
    var amountMinor: Int64
    var detail: String
}

struct HighestSpendRow: Identifiable, Equatable, Sendable {
    var id: String { "\(period)-\(merchant)-\(amountMinor)" }
    var period: String
    var merchant: String
    var amountMinor: Int64
    var person: String
}

struct ExpenseReport: Sendable {
    var generatedAt: Date
    var totalMinor: Int64
    var personSpend: [ReportRow]
    var weeklySpend: [ReportRow]
    var biWeeklySpend: [ReportRow]
    var monthlySpend: [ReportRow]
    var highestWeekly: [HighestSpendRow]
    var highestBiWeekly: [HighestSpendRow]
    var highestMonthly: [HighestSpendRow]
    var categorySpend: [ReportRow]
}

let standardCategories: [Category] = [
    Category(id: "food", name: "Food", icon: "fork.knife", colorHex: "B45309", essential: false),
    Category(id: "groceries", name: "Groceries", icon: "cart.fill", colorHex: "15803D", essential: true),
    Category(id: "rent", name: "Rent", icon: "house.fill", colorHex: "4338CA", essential: true),
    Category(id: "utilities", name: "Utilities", icon: "bolt.fill", colorHex: "0369A1", essential: true),
    Category(id: "transportation", name: "Transport", icon: "tram.fill", colorHex: "0F766E", essential: true),
    Category(id: "fuel", name: "Fuel", icon: "fuelpump.fill", colorHex: "B91C1C", essential: true),
    Category(id: "shopping", name: "Shopping", icon: "bag.fill", colorHex: "BE185D", essential: false),
    Category(id: "health", name: "Health", icon: "cross.case.fill", colorHex: "047857", essential: true),
    Category(id: "education", name: "Education", icon: "graduationcap.fill", colorHex: "1D4ED8", essential: true),
    Category(id: "entertainment", name: "Fun", icon: "movieclapper.fill", colorHex: "7E22CE", essential: false),
    Category(id: "travel", name: "Travel", icon: "airplane", colorHex: "0891B2", essential: false),
    Category(id: "other", name: "Other", icon: "ellipsis.circle.fill", colorHex: "64748B", essential: false)
]

extension String {
    var normalizedEmail: String { trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    var isEmailLike: Bool {
        range(of: #"^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

extension Int64 {
    var rupees: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "INR"
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: Double(self) / 100.0)) ?? "₹0.00"
    }
}

func minorUnits(from amount: String) throws -> Int64 {
    let cleaned = amount.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
    guard let value = Decimal(string: cleaned), value >= 0 else {
        throw SmartSpendError.validation("Enter a valid amount.")
    }
    return NSDecimalNumber(decimal: value * Decimal(100)).rounding(accordingToBehavior: nil).int64Value
}

enum SmartSpendError: LocalizedError, Sendable {
    case validation(String)
    case configuration
    case network(String)

    var errorDescription: String? {
        switch self {
        case .validation(let message), .network(let message):
            return message
        case .configuration:
            return "Supabase is not configured for the iOS app."
        }
    }
}
