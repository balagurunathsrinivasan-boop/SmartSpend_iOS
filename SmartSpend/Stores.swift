import Foundation
import Security

final class LocalLedgerStore {
    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(fileManager: FileManager = .default) {
        let base = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        fileURL = base.appendingPathComponent("smartspend-ios-cache.json")
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    func load() -> AppCache {
        guard let data = try? Data(contentsOf: fileURL),
              let cache = try? decoder.decode(AppCache.self, from: data) else {
            return AppCache(
                user: nil,
                trackingMode: .individual,
                families: [],
                members: [],
                accounts: [LedgerAccount(id: "cash", name: "Cash Wallet", balanceMinor: 0, currency: "INR")],
                categories: standardCategories,
                budgets: [
                    Budget(id: "budget-groceries", categoryId: "groceries", name: "Groceries", period: "Monthly", amountMinor: 1_800_000, alertPercent: 80, active: true),
                    Budget(id: "budget-food", categoryId: "food", name: "Food", period: "Monthly", amountMinor: 800_000, alertPercent: 80, active: true)
                ],
                entries: []
            )
        }
        return cache
    }

    func save(_ cache: AppCache) {
        guard let data = try? encoder.encode(cache) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }
}

final class KeychainSessionStore {
    private let service = "com.balagurunath.smartspend.ios.session"
    private let account = "supabase"
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    func save(_ session: Session) throws {
        let data = try encoder.encode(session)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let insertStatus = SecItemAdd(insert as CFDictionary, nil)
            guard insertStatus == errSecSuccess else { throw SmartSpendError.network("Could not store the secure session.") }
            return
        }
        throw SmartSpendError.network("Could not update the secure session.")
    }

    func load() -> Session? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? decoder.decode(Session.self, from: data)
    }

    func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

struct ReportGenerator {
    func build(entries: [LedgerEntry], members: [FamilyMember], categories: [Category], now: Date = .now) -> ExpenseReport {
        let visibleExpenses = entries.filter { !$0.tombstone && $0.type == .expense }
        let memberNames = Dictionary(uniqueKeysWithValues: members.map { ($0.userId, $0.displayName.isEmpty ? $0.email.components(separatedBy: "@").first ?? $0.email : $0.displayName) })
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })

        return ExpenseReport(
            generatedAt: now,
            totalMinor: visibleExpenses.reduce(0) { $0 + $1.amountMinor },
            personSpend: sumRows(visibleExpenses) { memberNames[$0.paidByUserId] ?? $0.paidByUserId },
            weeklySpend: sumRows(visibleExpenses) { periodLabel($0.date, period: .weekly) },
            biWeeklySpend: sumRows(visibleExpenses) { periodLabel($0.date, period: .biWeekly) },
            monthlySpend: sumRows(visibleExpenses) { periodLabel($0.date, period: .monthly) },
            highestWeekly: highestRows(visibleExpenses, memberNames: memberNames, period: .weekly),
            highestBiWeekly: highestRows(visibleExpenses, memberNames: memberNames, period: .biWeekly),
            highestMonthly: highestRows(visibleExpenses, memberNames: memberNames, period: .monthly),
            categorySpend: sumRows(visibleExpenses) { categoryNames[$0.categoryId] ?? $0.categoryId }
        )
    }

    private enum Period { case weekly, biWeekly, monthly }

    private func sumRows(_ entries: [LedgerEntry], label: (LedgerEntry) -> String) -> [ReportRow] {
        Dictionary(grouping: entries, by: label)
            .map { key, rows in
                ReportRow(label: key, amountMinor: rows.reduce(0) { $0 + $1.amountMinor }, detail: "\(rows.count) transaction\(rows.count == 1 ? "" : "s")")
            }
            .sorted { $0.amountMinor > $1.amountMinor }
    }

    private func highestRows(_ entries: [LedgerEntry], memberNames: [String: String], period: Period) -> [HighestSpendRow] {
        Dictionary(grouping: entries) { periodLabel($0.date, period: period) }
            .compactMap { key, rows -> HighestSpendRow? in
                guard let entry = rows.max(by: { $0.amountMinor < $1.amountMinor }) else { return nil }
                return HighestSpendRow(
                    period: key,
                    merchant: entry.merchant.isEmpty ? entry.categoryId : entry.merchant,
                    amountMinor: entry.amountMinor,
                    person: memberNames[entry.paidByUserId] ?? entry.paidByUserId
                )
            }
            .sorted { $0.period > $1.period }
    }

    private func periodLabel(_ date: Date, period: Period) -> String {
        let calendar = Calendar(identifier: .iso8601)
        let year = calendar.component(.year, from: date)
        switch period {
        case .weekly:
            let week = calendar.component(.weekOfYear, from: date)
            return "\(year) W\(String(format: "%02d", week))"
        case .biWeekly:
            let day = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
            return "\(year) B\(String(format: "%02d", ((day - 1) / 14) + 1))"
        case .monthly:
            let month = calendar.component(.month, from: date)
            return "\(year)-\(String(format: "%02d", month))"
        }
    }
}

