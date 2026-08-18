import Foundation
import SwiftUI

@MainActor
final class SmartSpendViewModel: ObservableObject {
    @Published var user: UserProfile?
    @Published var trackingMode: TrackingMode = .individual
    @Published var families: [Family] = []
    @Published var members: [FamilyMember] = []
    @Published var accounts: [LedgerAccount] = []
    @Published var categories: [Category] = []
    @Published var budgets: [Budget] = []
    @Published var entries: [LedgerEntry] = []
    @Published var message: String?
    @Published var busy = false
    @Published var shareURL: URL?
    @Published var lastSyncText = "Local only"
    @Published var pendingModeSwitch: TrackingMode?

    private let store = LocalLedgerStore()
    private let keychain = KeychainSessionStore()
    private let reportGenerator = ReportGenerator()
    private lazy var supabase: SupabaseClient? = try? SupabaseClient(config: SupabaseConfig.fromBundle())
    private var session: Session?

    var isSignedIn: Bool { user != nil && session != nil }
    var activeFamily: Family? { families.sorted { $0.updatedAt > $1.updatedAt }.first }
    var activeMembers: [FamilyMember] {
        guard let familyId = activeFamily?.id else { return [] }
        return members.filter { $0.familyId == familyId && $0.active }
    }

    var visibleEntries: [LedgerEntry] {
        entries
            .filter { !$0.tombstone && $0.mode == trackingMode }
            .sorted { $0.date > $1.date }
    }

    var expenses: [LedgerEntry] { visibleEntries.filter { $0.type == .expense } }
    var incomes: [LedgerEntry] { visibleEntries.filter { $0.type == .income } }

    var summary: DashboardSummary {
        let spending = expenses.reduce(0) { $0 + $1.amountMinor }
        let income = incomes.reduce(0) { $0 + $1.amountMinor }
        let budget = budgets.filter(\.active).reduce(0) { $0 + $1.amountMinor }
        let balance = accounts.reduce(0) { $0 + $1.balanceMinor } + income - spending
        return DashboardSummary(spendingMinor: spending, incomeMinor: income, budgetMinor: budget, balanceMinor: balance)
    }

    var budgetAlerts: [BudgetAlert] {
        budgetAlerts(now: .now)
    }

    func load() async {
        let cache = store.load()
        user = cache.user
        trackingMode = cache.trackingMode
        families = cache.families
        members = cache.members
        accounts = cache.accounts.isEmpty ? [LedgerAccount(id: "cash", name: "Cash Wallet", balanceMinor: 0, currency: "INR")] : cache.accounts
        categories = cache.categories.isEmpty ? standardCategories : cache.categories
        budgets = cache.budgets
        entries = cache.entries
        session = keychain.load()
        _ = await generateDueRecurringEntries(showMessage: false)
        if let session {
            user = session.user
            await syncFamilyAccess()
            await syncFamilyExpenses()
        }
        persist()
    }

    func filteredEntries(searchText: String, type: EntryType? = nil, categoryId: String? = nil) -> [LedgerEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name.lowercased()) })
        return visibleEntries.filter { entry in
            let matchesType = type == nil || entry.type == type
            let matchesCategory = categoryId == nil || entry.categoryId == categoryId
            let matchesText = query.isEmpty
                || entry.merchant.lowercased().contains(query)
                || entry.notes.lowercased().contains(query)
                || categoryNames[entry.categoryId, default: entry.categoryId].contains(query)
                || (entry.paymentMethod?.title.lowercased().contains(query) ?? false)
            return matchesType && matchesCategory && matchesText
        }
    }

    func budgetAlerts(now: Date) -> [BudgetAlert] {
        guard let month = Calendar.current.dateInterval(of: .month, for: now) else { return [] }
        let monthlyExpenses = visibleEntries.filter {
            $0.type == .expense && $0.date >= month.start && $0.date < month.end
        }
        return budgets
            .filter { $0.active && $0.amountMinor > 0 }
            .compactMap { budget -> BudgetAlert? in
                let spent = monthlyExpenses
                    .filter { budget.categoryId == nil || $0.categoryId == budget.categoryId }
                    .reduce(0) { $0 + $1.amountMinor }
                guard spent > 0 else { return nil }
                let percent = Int((Double(spent) / Double(budget.amountMinor) * 100.0).rounded())
                guard percent >= budget.alertPercent else { return nil }
                return BudgetAlert(
                    id: budget.id,
                    budgetName: budget.name,
                    spentMinor: spent,
                    limitMinor: budget.amountMinor,
                    alertPercent: budget.alertPercent
                )
            }
            .sorted { $0.percentUsed > $1.percentUsed }
    }

    func requestOtp(email: String) async {
        await perform("OTP sent. Check your email.") {
            let normalized = email.normalizedEmail
            guard normalized.isEmailLike else { throw SmartSpendError.validation("Enter a valid email address.") }
            guard let supabase else { throw SmartSpendError.configuration }
            try await supabase.requestOtp(email: normalized)
        }
    }

    func verifyOtp(email: String, token: String) async {
        await perform("Signed in successfully.") {
            let normalized = email.normalizedEmail
            guard let supabase else { throw SmartSpendError.configuration }
            let session = try await supabase.verifyOtp(email: normalized, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
            self.session = session
            self.user = session.user
            try keychain.save(session)
            trackingMode = .individual
            persist()
            await acceptPendingInvites()
            await syncFamilyAccess()
        }
    }

    func signOut() {
        keychain.clear()
        session = nil
        user = nil
        message = "Signed out."
        persist()
    }

    func requestModeSwitch(_ mode: TrackingMode) {
        guard mode != trackingMode else { return }
        if !visibleEntries.isEmpty {
            pendingModeSwitch = mode
        } else {
            switchMode(mode, resetData: false)
        }
    }

    func switchMode(_ mode: TrackingMode, resetData: Bool) {
        trackingMode = mode
        pendingModeSwitch = nil
        if resetData {
            entries.removeAll()
            accounts = [LedgerAccount(id: "cash", name: "Cash Wallet", balanceMinor: 0, currency: "INR")]
            budgets = [
                Budget(id: "budget-groceries", categoryId: "groceries", name: "Groceries", period: "Monthly", amountMinor: 1_800_000, alertPercent: 80, active: true),
                Budget(id: "budget-food", categoryId: "food", name: "Food", period: "Monthly", amountMinor: 800_000, alertPercent: 80, active: true)
            ]
        }
        message = mode == .individual ? "Individual tracking enabled." : "Family tracking enabled."
        persist()
    }

    func setBalance(_ amount: String) {
        do {
            let minor = try minorUnits(from: amount)
            if accounts.isEmpty {
                accounts = [LedgerAccount(id: "cash", name: "Cash Wallet", balanceMinor: minor, currency: "INR")]
            } else {
                accounts[0].balanceMinor = minor
            }
            message = "Balance updated."
            persist()
        } catch {
            message = error.localizedDescription
        }
    }

    func clearBalance() {
        if accounts.isEmpty {
            accounts = [LedgerAccount(id: "cash", name: "Cash Wallet", balanceMinor: 0, currency: "INR")]
        } else {
            accounts[0].balanceMinor = 0
        }
        message = "Balance reset to zero."
        persist()
    }

    func addCategory(name: String, icon: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count >= 2 else {
            message = "Enter a category name."
            return
        }
        let id = cleaned.lowercased().replacingOccurrences(of: " ", with: "-")
        guard !categories.contains(where: { $0.id == id || $0.name.caseInsensitiveCompare(cleaned) == .orderedSame }) else {
            message = "Category already exists."
            return
        }
        categories.append(Category(id: id, name: cleaned, icon: icon, colorHex: "0F766E", essential: false))
        message = "Category added."
        persist()
    }

    func deleteCategory(_ category: Category) {
        guard !category.essential else {
            message = "Essential categories cannot be deleted."
            return
        }
        guard !entries.contains(where: { $0.categoryId == category.id && !$0.tombstone }) else {
            message = "This category is used by transactions."
            return
        }
        categories.removeAll { $0.id == category.id }
        persist()
    }

    func saveBudget(categoryId: String?, amount: String, alertPercent: Int) {
        do {
            let minor = try minorUnits(from: amount)
            let name = categories.first(where: { $0.id == categoryId })?.name ?? "Overall"
            if let index = budgets.firstIndex(where: { $0.categoryId == categoryId }) {
                budgets[index].amountMinor = minor
                budgets[index].alertPercent = alertPercent
                budgets[index].active = true
            } else {
                budgets.append(Budget(id: UUID().uuidString, categoryId: categoryId, name: name, period: "Monthly", amountMinor: minor, alertPercent: alertPercent, active: true))
            }
            message = "Budget saved."
            persist()
        } catch {
            message = error.localizedDescription
        }
    }

    func deleteBudget(_ budget: Budget) {
        budgets.removeAll { $0.id == budget.id }
        persist()
    }

    func saveEntry(existingId: String? = nil, type: EntryType, amount: String, categoryId: String, merchant: String, notes: String, date: Date, paymentMethod: PaymentMethod, recurrence: RecurrenceRule) async {
        do {
            let minor = try minorUnits(from: amount)
            guard let user else { throw SmartSpendError.validation("Sign in first.") }
            let existing = existingId.flatMap { id in entries.first { $0.id == id } }
            let familyId = trackingMode == .family ? activeFamily?.id : nil
            if trackingMode == .family, familyId == nil {
                throw SmartSpendError.validation("Create or join a family before adding shared expenses.")
            }
            let entry = LedgerEntry(
                id: existing?.id ?? UUID().uuidString,
                familyId: familyId,
                mode: trackingMode,
                type: type,
                amountMinor: minor,
                currency: "INR",
                date: date,
                categoryId: categoryId,
                merchant: merchant,
                notes: notes,
                paymentMethod: paymentMethod,
                recurrence: recurrence == .none ? nil : recurrence,
                recurringTemplateId: existing?.recurringTemplateId,
                paidByUserId: existing?.paidByUserId ?? user.id,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                version: (existing?.version ?? 0) + 1,
                tombstone: false,
                syncStatus: trackingMode == .family && type == .expense ? .pending : .localOnly
            )
            upsert(entry)
            persist()
            if trackingMode == .family { await syncFamilyExpenses() }
        } catch {
            message = error.localizedDescription
        }
    }

    @discardableResult
    func generateDueRecurringEntries(now: Date = .now, showMessage: Bool = true) async -> Int {
        var generated: [LedgerEntry] = []
        let templates = entries.filter { !$0.tombstone && ($0.recurrence ?? .none) != .none }
        for template in templates {
            guard let rule = template.recurrence, rule != .none else { continue }
            let lastDate = entries
                .filter { $0.id == template.id || $0.recurringTemplateId == template.id }
                .map(\.date)
                .max() ?? template.date
            var nextDate = rule.nextDate(after: lastDate)
            var guardCount = 0
            while let dueDate = nextDate, dueDate <= now, guardCount < 36 {
                generated.append(
                    LedgerEntry(
                        id: UUID().uuidString,
                        familyId: template.familyId,
                        mode: template.mode,
                        type: template.type,
                        amountMinor: template.amountMinor,
                        currency: template.currency,
                        date: dueDate,
                        categoryId: template.categoryId,
                        merchant: template.merchant,
                        notes: template.notes,
                        paymentMethod: template.paymentMethod,
                        recurrence: nil,
                        recurringTemplateId: template.id,
                        paidByUserId: template.paidByUserId,
                        updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                        version: 1,
                        tombstone: false,
                        syncStatus: template.mode == .family && template.type == .expense ? .pending : .localOnly
                    )
                )
                nextDate = rule.nextDate(after: dueDate)
                guardCount += 1
            }
        }
        guard !generated.isEmpty else {
            if showMessage { message = "No recurring entries are due." }
            return 0
        }
        entries.append(contentsOf: generated)
        persist()
        if generated.contains(where: { $0.mode == .family && $0.type == .expense }) {
            await syncFamilyExpenses()
        }
        if showMessage {
            message = "\(generated.count) recurring entr\(generated.count == 1 ? "y" : "ies") added."
        }
        return generated.count
    }

    func deleteEntry(_ entry: LedgerEntry) async {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            if entry.mode == .family && entry.type == .expense {
                entries[index].tombstone = true
                entries[index].syncStatus = .pending
                entries[index].updatedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
                entries[index].version += 1
            } else {
                entries.remove(at: index)
            }
            persist()
            await syncFamilyExpenses()
        }
    }

    func createFamily(name: String) async {
        await perform("Family created.") {
            guard let user, let token = session?.accessToken, let supabase else { throw SmartSpendError.validation("Sign in first.") }
            let family = Family(id: "family-\(UUID().uuidString)", name: name.trimmingCharacters(in: .whitespacesAndNewlines), ownerUserId: user.id)
            guard !family.name.isEmpty else { throw SmartSpendError.validation("Enter a family name.") }
            try await supabase.createFamily(family, token: token)
            try await supabase.upsertMembers([
                SupabaseFamilyMemberDTO(familyId: family.id, userId: user.id, email: user.email, role: MemberRole.owner.rawValue, active: true)
            ], token: token)
            trackingMode = .family
            await syncFamilyAccess()
        }
    }

    func inviteMember(email: String, role: MemberRole) async {
        await perform("Invite sent.") {
            guard let user, let family = activeFamily, let token = session?.accessToken, let supabase else {
                throw SmartSpendError.validation("Create a family first.")
            }
            let normalized = email.normalizedEmail
            guard normalized.isEmailLike else { throw SmartSpendError.validation("Enter a valid email address.") }
            let invite = SupabaseFamilyInviteDTO(familyId: family.id, email: normalized, role: role.rawValue, invitedBy: user.id, accepted: false)
            try await supabase.upsertInvite(invite, token: token)
            try await supabase.sendInviteEmail(familyId: family.id, familyName: family.name, email: normalized, role: role, token: token)
        }
    }

    func syncFamilyAccess() async {
        guard let token = session?.accessToken, let supabase else { return }
        do {
            let remoteFamilies = try await supabase.families(token: token)
            families = remoteFamilies.map { Family(id: $0.id, name: $0.name, ownerUserId: $0.ownerUserId) }
            var syncedMembers: [FamilyMember] = []
            for family in remoteFamilies {
                let rows = try await supabase.members(familyId: family.id, token: token)
                syncedMembers.append(contentsOf: rows.map {
                    FamilyMember(
                        familyId: $0.familyId,
                        userId: $0.userId,
                        email: $0.email,
                        displayName: $0.email.components(separatedBy: "@").first ?? $0.email,
                        role: MemberRole(rawValue: $0.role) ?? .member,
                        active: $0.active
                    )
                })
            }
            members = syncedMembers
            if !families.isEmpty, trackingMode == .family {
                lastSyncText = "Family access synced."
            }
            persist()
        } catch {
            lastSyncText = "Family sync failed."
            message = error.localizedDescription
        }
    }

    func syncFamilyExpenses() async {
        guard let token = session?.accessToken, let supabase else { return }
        do {
            for family in families {
                let pending = entries
                    .filter { $0.mode == .family && $0.type == .expense && $0.familyId == family.id && $0.syncStatus == .pending }
                    .map { SupabaseExpenseDTO(entry: $0) }
                if !pending.isEmpty {
                    _ = try await supabase.upsertExpenses(pending, token: token)
                }
                let remote = try await supabase.expenses(familyId: family.id, token: token)
                merge(remote: remote)
            }
            lastSyncText = "Synced just now."
            persist()
        } catch {
            lastSyncText = "Sync failed."
            message = error.localizedDescription
        }
    }

    func exportReport(format: ReportExportFormat) {
        let report = reportGenerator.build(entries: visibleEntries, members: activeMembers, categories: categories)
        do {
            shareURL = try ReportExporter().export(report: report, format: format)
            message = "Report ready to share."
        } catch {
            message = error.localizedDescription
        }
    }

    func currentReport() -> ExpenseReport {
        reportGenerator.build(entries: visibleEntries, members: activeMembers, categories: categories)
    }

    private func acceptPendingInvites() async {
        guard let user, let token = session?.accessToken, let supabase else { return }
        do {
            let invites = try await supabase.invites(email: user.email.normalizedEmail, token: token)
            for invite in invites {
                try await supabase.upsertMembers([
                    SupabaseFamilyMemberDTO(familyId: invite.familyId, userId: user.id, email: user.email, role: invite.role, active: true)
                ], token: token)
                try? await supabase.markInviteAccepted(familyId: invite.familyId, email: user.email.normalizedEmail, token: token)
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func upsert(_ entry: LedgerEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
    }

    private func merge(remote rows: [SupabaseExpenseDTO]) {
        for row in rows {
            let entry = LedgerEntry(dto: row)
            if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                if entries[index].version <= entry.version || entries[index].updatedAtMs <= entry.updatedAtMs {
                    entries[index] = entry
                }
            } else {
                entries.append(entry)
            }
        }
        for index in entries.indices where entries[index].mode == .family && entries[index].type == .expense {
            if entries[index].syncStatus == .pending {
                entries[index].syncStatus = .synced
            }
        }
    }

    private func persist() {
        store.save(AppCache(user: user, trackingMode: trackingMode, families: families, members: members, accounts: accounts, categories: categories, budgets: budgets, entries: entries))
    }

    private func perform(_ successMessage: String, operation: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do {
            try await operation()
            message = successMessage
            persist()
        } catch {
            message = error.localizedDescription
        }
    }
}

extension SupabaseExpenseDTO {
    init(entry: LedgerEntry) {
        self.init(
            id: entry.id,
            familyId: entry.familyId ?? "",
            amountMinor: entry.amountMinor,
            currency: entry.currency,
            expenseDate: SmartSpendDateOnly.string(from: entry.date),
            categoryId: entry.categoryId,
            accountId: entry.paymentMethod?.rawValue ?? PaymentMethod.cash.rawValue,
            merchant: entry.merchant,
            notes: entry.notes,
            updatedAtMs: entry.updatedAtMs,
            updatedBy: entry.paidByUserId,
            version: entry.version,
            tombstone: entry.tombstone
        )
    }
}

extension LedgerEntry {
    init(dto: SupabaseExpenseDTO) {
        self.init(
            id: dto.id,
            familyId: dto.familyId,
            mode: .family,
            type: .expense,
            amountMinor: dto.amountMinor,
            currency: dto.currency,
            date: SmartSpendDateOnly.date(from: dto.expenseDate) ?? .now,
            categoryId: dto.categoryId,
            merchant: dto.merchant,
            notes: dto.notes,
            paymentMethod: PaymentMethod(rawValue: dto.accountId),
            recurrence: nil,
            recurringTemplateId: nil,
            paidByUserId: dto.updatedBy,
            updatedAtMs: dto.updatedAtMs,
            version: dto.version,
            tombstone: dto.tombstone,
            syncStatus: .synced
        )
    }
}

enum SmartSpendDateOnly {
    static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter.string(from: date)
    }

    static func date(from value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter.date(from: value)
    }
}
