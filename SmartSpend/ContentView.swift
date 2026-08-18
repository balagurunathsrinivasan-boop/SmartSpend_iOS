import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel

    var body: some View {
        Group {
            if viewModel.isSignedIn {
                MainShellView()
            } else {
                AuthView()
            }
        }
        .tint(.teal)
        .alert("Switch ledger?", isPresented: Binding(
            get: { viewModel.pendingModeSwitch != nil },
            set: { if !$0 { viewModel.pendingModeSwitch = nil } }
        )) {
            Button("Cancel", role: .cancel) {
                viewModel.pendingModeSwitch = nil
            }
            Button("Reset and switch", role: .destructive) {
                if let mode = viewModel.pendingModeSwitch {
                    viewModel.switchMode(mode, resetData: true)
                }
            }
        } message: {
            Text("Switching to \(viewModel.pendingModeSwitch?.title ?? "the selected mode") will reset the current local ledger data on this device.")
        }
    }
}

struct AuthView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel
    @State private var email = ""
    @State private var otp = ""
    @State private var otpRequested = false

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.05, green: 0.18, blue: 0.16), Color(red: 0.89, green: 0.96, blue: 0.91)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                VStack(alignment: .leading, spacing: 22) {
                    Spacer()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("SmartSpend")
                            .font(.system(size: 42, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("Private family expense tracking with secure email OTP.")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.86))
                    }
                    VStack(spacing: 14) {
                        TextField("Email address", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .smartField()
                        if otpRequested {
                            TextField("6-digit OTP", text: $otp)
                                .keyboardType(.numberPad)
                                .textContentType(.oneTimeCode)
                                .smartField()
                        }
                        Button {
                            Task {
                                if otpRequested {
                                    await viewModel.verifyOtp(email: email, token: otp)
                                } else {
                                    await viewModel.requestOtp(email: email)
                                    otpRequested = true
                                }
                            }
                        } label: {
                            Label(otpRequested ? "Sign in or sign up" : "Send OTP", systemImage: otpRequested ? "checkmark.seal.fill" : "paperplane.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(viewModel.busy)

                        Button("I already have OTP") {
                            otpRequested = true
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.teal)
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    if let message = viewModel.message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.white)
                    }
                    Spacer()
                }
                .padding(24)
            }
        }
    }
}

struct MainShellView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel

    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Home", systemImage: "house.fill") }
            EntriesView()
                .tabItem { Label("Entries", systemImage: "list.bullet.rectangle.fill") }
            FamilyView()
                .tabItem { Label("Family", systemImage: "person.3.fill") }
            ReportsView()
                .tabItem { Label("Reports", systemImage: "chart.bar.xaxis") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        .overlay(alignment: .top) {
            if viewModel.busy {
                ProgressView()
                    .padding(12)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 8)
            }
        }
    }
}

enum EntryListFilter: String, CaseIterable, Identifiable {
    case all
    case expenses
    case income

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .expenses: "Expenses"
        case .income: "Income"
        }
    }

    var type: EntryType? {
        switch self {
        case .all: nil
        case .expenses: .expense
        case .income: .income
        }
    }
}

struct DashboardView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("Mode", selection: Binding(get: { viewModel.trackingMode }, set: { viewModel.requestModeSwitch($0) })) {
                        ForEach(TrackingMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    SummaryHero(summary: viewModel.summary, mode: viewModel.trackingMode)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        MetricTile(title: "Spent", value: viewModel.summary.spendingMinor.rupees, icon: "arrow.up.right.circle.fill", color: .red)
                        MetricTile(title: "Income", value: viewModel.summary.incomeMinor.rupees, icon: "arrow.down.left.circle.fill", color: .green)
                        MetricTile(title: "Budget", value: viewModel.summary.budgetMinor.rupees, icon: "target", color: .indigo)
                        MetricTile(title: "Sync", value: viewModel.lastSyncText, icon: "arrow.triangle.2.circlepath", color: .teal)
                    }

                    if !viewModel.budgetAlerts.isEmpty {
                        SectionHeader("Budget alerts")
                        ForEach(viewModel.budgetAlerts) { alert in
                            BudgetAlertCard(alert: alert)
                        }
                    }

                    SectionHeader("Recent activity")
                    ForEach(viewModel.visibleEntries.prefix(5)) { entry in
                        EntryRow(entry: entry, categories: viewModel.categories)
                    }
                }
                .padding()
            }
            .navigationTitle("Dashboard")
            .toolbar {
                Menu {
                    Button {
                        Task { await viewModel.generateDueRecurringEntries() }
                    } label: {
                        Label("Add due recurring entries", systemImage: "calendar.badge.clock")
                    }
                    Button {
                        Task { await viewModel.syncFamilyExpenses() }
                    } label: {
                        Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle.fill")
                }
            }
        }
    }
}

struct EntriesView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel
    @State private var showingForm = false
    @State private var editing: LedgerEntry?
    @State private var searchText = ""
    @State private var filter: EntryListFilter = .all

    var body: some View {
        let entries = viewModel.filteredEntries(searchText: searchText, type: filter.type)
        NavigationStack {
            List {
                Picker("Filter", selection: $filter) {
                    ForEach(EntryListFilter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                ForEach(entries) { entry in
                    Button {
                        editing = entry
                        showingForm = true
                    } label: {
                        EntryRow(entry: entry, categories: viewModel.categories)
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        Task { await viewModel.deleteEntry(entries[index]) }
                    }
                }
            }
            .navigationTitle("Transactions")
            .searchable(text: $searchText, prompt: "Search merchant, notes, category, method")
            .toolbar {
                Button {
                    editing = nil
                    showingForm = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
            .sheet(isPresented: $showingForm) {
                EntryFormView(entry: editing)
            }
        }
    }
}

struct EntryFormView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel
    @Environment(\.dismiss) private var dismiss
    let entry: LedgerEntry?
    @State private var type: EntryType
    @State private var amount: String
    @State private var categoryId: String
    @State private var merchant: String
    @State private var notes: String
    @State private var date: Date
    @State private var paymentMethod: PaymentMethod
    @State private var recurrence: RecurrenceRule

    init(entry: LedgerEntry?) {
        self.entry = entry
        _type = State(initialValue: entry?.type ?? .expense)
        _amount = State(initialValue: entry.map { String(format: "%.2f", Double($0.amountMinor) / 100.0) } ?? "")
        _categoryId = State(initialValue: entry?.categoryId ?? "food")
        _merchant = State(initialValue: entry?.merchant ?? "")
        _notes = State(initialValue: entry?.notes ?? "")
        _date = State(initialValue: entry?.date ?? .now)
        _paymentMethod = State(initialValue: entry?.paymentMethod ?? .cash)
        _recurrence = State(initialValue: entry?.recurrence ?? .none)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $type) {
                    ForEach(EntryType.allCases) { item in
                        Text(item.rawValue.capitalized).tag(item)
                    }
                }
                TextField("Amount", text: $amount)
                    .keyboardType(.decimalPad)
                Picker("Category", selection: $categoryId) {
                    ForEach(viewModel.categories) { category in
                        Label(category.name, systemImage: category.icon).tag(category.id)
                    }
                }
                TextField(type == .income ? "Source" : "Merchant", text: $merchant)
                TextField("Notes", text: $notes, axis: .vertical)
                Picker("Payment method", selection: $paymentMethod) {
                    ForEach(PaymentMethod.allCases) { method in
                        Label(method.title, systemImage: method.icon).tag(method)
                    }
                }
                Picker("Repeat", selection: $recurrence) {
                    ForEach(RecurrenceRule.allCases) { rule in
                        Text(rule.title).tag(rule)
                    }
                }
                DatePicker("Date", selection: $date, displayedComponents: .date)
            }
            .navigationTitle(entry == nil ? "Add Entry" : "Edit Entry")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await viewModel.saveEntry(existingId: entry?.id, type: type, amount: amount, categoryId: categoryId, merchant: merchant, notes: notes, date: date, paymentMethod: paymentMethod, recurrence: recurrence)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

struct FamilyView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel
    @State private var familyName = ""
    @State private var inviteEmail = ""
    @State private var inviteRole: MemberRole = .member

    var body: some View {
        NavigationStack {
            Form {
                Section("Family ledger") {
                    if let family = viewModel.activeFamily {
                        Label(family.name, systemImage: "house.and.flag.fill")
                        Text("Members can share expenses across their own devices after OTP sign-in.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        TextField("Family name", text: $familyName)
                        Button {
                            Task { await viewModel.createFamily(name: familyName) }
                        } label: {
                            Label("Create family", systemImage: "plus")
                        }
                    }
                }
                Section("Invite member") {
                    TextField("Email address", text: $inviteEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                    Picker("Role", selection: $inviteRole) {
                        ForEach([MemberRole.admin, .member, .auditor, .viewer]) { role in
                            Text(role.title).tag(role)
                        }
                    }
                    Button {
                        Task { await viewModel.inviteMember(email: inviteEmail, role: inviteRole) }
                    } label: {
                        Label("Send invite with OTP", systemImage: "envelope.badge.fill")
                    }
                }
                Section("Members") {
                    ForEach(viewModel.activeMembers) { member in
                        HStack {
                            Image(systemName: member.role == .owner ? "crown.fill" : "person.crop.circle.fill")
                                .foregroundStyle(.teal)
                            VStack(alignment: .leading) {
                                Text(member.displayName)
                                Text("\(member.email) • \(member.role.title)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Family")
        }
    }
}

struct ReportsView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel

    var body: some View {
        let report = viewModel.currentReport()
        NavigationStack {
            List {
                Section("Export") {
                    HStack {
                        Button {
                            viewModel.exportReport(format: .csv)
                        } label: {
                            Label("Excel CSV", systemImage: "tablecells.fill")
                        }
                        Spacer()
                        Button {
                            viewModel.exportReport(format: .pdf)
                        } label: {
                            Label("PDF", systemImage: "doc.richtext.fill")
                        }
                    }
                    if let url = viewModel.shareURL {
                        ShareLink(item: url) {
                            Label("Share report", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                ReportSection(title: "Person spend", rows: report.personSpend)
                ReportSection(title: "Weekly report", rows: report.weeklySpend)
                ReportSection(title: "Bi-weekly report", rows: report.biWeeklySpend)
                ReportSection(title: "Monthly report", rows: report.monthlySpend)
                ReportSection(title: "Category report", rows: report.categorySpend)
                Section("Highest spend") {
                    ForEach(report.highestWeekly + report.highestBiWeekly + report.highestMonthly) { row in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(row.merchant)
                                Text("\(row.period) • \(row.person)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(row.amountMinor.rupees)
                                .fontWeight(.semibold)
                        }
                    }
                }
            }
            .navigationTitle("Reports")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var viewModel: SmartSpendViewModel
    @State private var balance = ""
    @State private var categoryName = ""
    @State private var categoryIcon = "tag.fill"
    @State private var budgetAmount = ""
    @State private var selectedBudgetCategory = "food"
    @State private var alertPercent = 80.0

    var body: some View {
        NavigationStack {
            Form {
                Section("Account balance") {
                    TextField("Opening balance", text: $balance)
                        .keyboardType(.decimalPad)
                    Button("Save balance") { viewModel.setBalance(balance) }
                    Button("Reset balance to zero", role: .destructive) { viewModel.clearBalance() }
                }
                Section("Categories") {
                    TextField("New category", text: $categoryName)
                    Picker("Icon", selection: $categoryIcon) {
                        ForEach(["tag.fill", "cart.fill", "car.fill", "gift.fill", "sparkles", "creditcard.fill"], id: \.self) { icon in
                            Label(icon, systemImage: icon).tag(icon)
                        }
                    }
                    Button("Add category") { viewModel.addCategory(name: categoryName, icon: categoryIcon) }
                    ForEach(viewModel.categories) { category in
                        HStack {
                            Label(category.name, systemImage: category.icon)
                            Spacer()
                            if !category.essential {
                                Button(role: .destructive) {
                                    viewModel.deleteCategory(category)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                }
                Section("Budgets") {
                    Picker("Category", selection: $selectedBudgetCategory) {
                        ForEach(viewModel.categories) { category in
                            Text(category.name).tag(category.id)
                        }
                    }
                    TextField("Budget amount", text: $budgetAmount)
                        .keyboardType(.decimalPad)
                    Slider(value: $alertPercent, in: 50...100, step: 5) {
                        Text("Alert")
                    }
                    Text("Alert at \(Int(alertPercent))%")
                    Button("Save budget") {
                        viewModel.saveBudget(categoryId: selectedBudgetCategory, amount: budgetAmount, alertPercent: Int(alertPercent))
                    }
                    ForEach(viewModel.budgets) { budget in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(budget.name)
                                Text("\(budget.period) • Alert \(budget.alertPercent)%")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(budget.amountMinor.rupees)
                            Button(role: .destructive) {
                                viewModel.deleteBudget(budget)
                            } label: {
                                Image(systemName: "trash")
                            }
                        }
                    }
                }
                Section("Session") {
                    Text(viewModel.user?.email ?? "")
                    Button("Sign out", role: .destructive) {
                        viewModel.signOut()
                    }
                }
                if let message = viewModel.message {
                    Section("Status") {
                        Text(message)
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

struct SummaryHero: View {
    let summary: DashboardSummary
    let mode: TrackingMode

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(mode.title, systemImage: mode == .family ? "person.3.fill" : "person.fill")
                Spacer()
                Text("INR")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white.opacity(0.85))
            Text(summary.balanceMinor.rupees)
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Available balance after income and expenses")
                .foregroundStyle(.white.opacity(0.78))
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.02, green: 0.31, blue: 0.27), Color(red: 0.21, green: 0.55, blue: 0.43)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct BudgetAlertCard: View {
    let alert: BudgetAlert

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(alert.budgetName, systemImage: alert.overLimit ? "exclamationmark.triangle.fill" : "bell.badge.fill")
                    .font(.headline)
                Spacer()
                Text("\(alert.percentUsed)%")
                    .font(.headline.monospacedDigit())
            }
            ProgressView(value: min(Double(alert.percentUsed), 100), total: 100)
                .tint(alert.overLimit ? .red : .orange)
            Text("\(alert.spentMinor.rupees) spent from \(alert.limitMinor.rupees) limit. Alert starts at \(alert.alertPercent)%.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct EntryRow: View {
    let entry: LedgerEntry
    let categories: [Category]

    var body: some View {
        let category = categories.first { $0.id == entry.categoryId }
        let method = entry.paymentMethod ?? .cash
        let recurrenceText = entry.recurrence.map { " • \($0.title)" } ?? ""
        HStack(spacing: 12) {
            Image(systemName: category?.icon ?? "tag.fill")
                .foregroundStyle(entry.type == .expense ? .red : .green)
                .frame(width: 34, height: 34)
                .background(Color(.tertiarySystemBackground), in: Circle())
            VStack(alignment: .leading) {
                Text(entry.merchant.isEmpty ? category?.name ?? "Transaction" : entry.merchant)
                    .fontWeight(.semibold)
                Text("\(category?.name ?? entry.categoryId) • \(entry.date.formatted(date: .abbreviated, time: .omitted)) • \(method.title)\(recurrenceText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(entry.amountMinor.rupees)
                .foregroundStyle(entry.type == .expense ? .red : .green)
                .fontWeight(.bold)
        }
        .padding(.vertical, 4)
    }
}

struct ReportSection: View {
    let title: String
    let rows: [ReportRow]

    var body: some View {
        Section(title) {
            if rows.isEmpty {
                Text("No expenses available.")
                    .foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                HStack {
                    VStack(alignment: .leading) {
                        Text(row.label)
                        Text(row.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(row.amountMinor.rupees)
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

struct SectionHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.headline)
            .padding(.top, 4)
    }
}

private extension View {
    func smartField() -> some View {
        padding(14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .textFieldStyle(.plain)
    }
}
