import Foundation
import UIKit

enum ReportExportFormat: String, CaseIterable, Identifiable {
    case csv
    case pdf

    var id: String { rawValue }
    var title: String { self == .csv ? "Excel CSV" : "PDF" }
}

final class ReportExporter {
    func export(report: ExpenseReport, format: ReportExportFormat) throws -> URL {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let stamp = SmartSpendDateText.fileStamp(report.generatedAt)
        switch format {
        case .csv:
            let url = directory.appendingPathComponent("smartspend-report-\(stamp).csv")
            try csv(report).write(to: url, atomically: true, encoding: .utf8)
            return url
        case .pdf:
            let url = directory.appendingPathComponent("smartspend-report-\(stamp).pdf")
            try pdf(report, url: url)
            return url
        }
    }

    private func csv(_ report: ExpenseReport) -> String {
        var lines = [
            "SmartSpend Expense Report",
            "Generated,\(SmartSpendDateText.display(report.generatedAt))",
            "Total,\(report.totalMinor.rupees.csvEscaped())",
            ""
        ]
        appendRows(title: "Individual person spend", rows: report.personSpend, to: &lines)
        appendRows(title: "Weekly report", rows: report.weeklySpend, to: &lines)
        appendRows(title: "Bi-weekly report", rows: report.biWeeklySpend, to: &lines)
        appendRows(title: "Monthly report", rows: report.monthlySpend, to: &lines)
        appendRows(title: "Category report", rows: report.categorySpend, to: &lines)
        appendHighest(title: "Highest spend for week", rows: report.highestWeekly, to: &lines)
        appendHighest(title: "Highest spend for bi-weekly period", rows: report.highestBiWeekly, to: &lines)
        appendHighest(title: "Highest spend for month", rows: report.highestMonthly, to: &lines)
        return lines.joined(separator: "\n")
    }

    private func appendRows(title: String, rows: [ReportRow], to lines: inout [String]) {
        lines.append(title)
        lines.append("Name,Amount,Details")
        for row in rows {
            lines.append("\(row.label.csvEscaped()),\(row.amountMinor.rupees.csvEscaped()),\(row.detail.csvEscaped())")
        }
        lines.append("")
    }

    private func appendHighest(title: String, rows: [HighestSpendRow], to lines: inout [String]) {
        lines.append(title)
        lines.append("Period,Merchant,Amount,Person")
        for row in rows {
            lines.append("\(row.period.csvEscaped()),\(row.merchant.csvEscaped()),\(row.amountMinor.rupees.csvEscaped()),\(row.person.csvEscaped())")
        }
        lines.append("")
    }

    private func pdf(_ report: ExpenseReport, url: URL) throws {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
        try renderer.writePDF(to: url) { context in
            context.beginPage()
            var y: CGFloat = 44
            let title = [NSAttributedString.Key.font: UIFont.boldSystemFont(ofSize: 20), .foregroundColor: UIColor(red: 0.06, green: 0.14, blue: 0.12, alpha: 1)]
            let heading = [NSAttributedString.Key.font: UIFont.boldSystemFont(ofSize: 14), .foregroundColor: UIColor(red: 0.08, green: 0.28, blue: 0.24, alpha: 1)]
            let body = [NSAttributedString.Key.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.darkGray]

            func line(_ text: String, attributes: [NSAttributedString.Key: Any] = body) {
                if y > 790 {
                    context.beginPage()
                    y = 44
                }
                text.draw(at: CGPoint(x: 42, y: y), withAttributes: attributes)
                y += 18
            }

            func section(_ titleText: String, rows: [ReportRow]) {
                y += 8
                line(titleText, attributes: heading)
                if rows.isEmpty { line("No expenses available.") }
                for row in rows {
                    line("\(row.label)    \(row.amountMinor.rupees)    \(row.detail)")
                }
            }

            func highest(_ titleText: String, rows: [HighestSpendRow]) {
                y += 8
                line(titleText, attributes: heading)
                if rows.isEmpty { line("No expenses available.") }
                for row in rows {
                    line("\(row.period)    \(row.merchant)    \(row.amountMinor.rupees)    \(row.person)")
                }
            }

            line("SmartSpend Expense Report", attributes: title)
            line("Generated: \(SmartSpendDateText.display(report.generatedAt))")
            line("Total spend: \(report.totalMinor.rupees)")
            section("Individual person spend", rows: report.personSpend)
            section("Weekly report", rows: report.weeklySpend)
            section("Bi-weekly report", rows: report.biWeeklySpend)
            section("Monthly report", rows: report.monthlySpend)
            section("Category report", rows: report.categorySpend)
            highest("Highest spend for week", rows: report.highestWeekly)
            highest("Highest spend for bi-weekly period", rows: report.highestBiWeekly)
            highest("Highest spend for month", rows: report.highestMonthly)
        }
    }
}

private extension String {
    func csvEscaped() -> String {
        "\"\(replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}

enum SmartSpendDateText {
    static func display(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func fileStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return formatter.string(from: date)
    }
}
