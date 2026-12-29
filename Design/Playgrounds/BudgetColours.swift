// YueJi design preview for Swift Playgrounds on iPad.
// In Swift Playgrounds: New App, open ContentView.swift, replace everything in it with this file, and the preview shows on
// the right. It needs nothing from the app: it copies the one colour rule every budget now follows, with sample months.
import SwiftUI

/// The same rule as `BudgetTone` in the app: green while there is room, orange from 80 %, red once it is over.
enum BudgetTone {
    static func tint(spent: Int, budget: Int) -> Color {
        guard budget > 0 else { return .blue }
        if spent > budget { return .red }
        return spent * 5 >= budget * 4 ? .orange : .green
    }
}

struct SampleMonth: Identifiable {
    let id = UUID()
    let name: String
    let spent: Int
    let budget: Int
}

private let samples: [SampleMonth] = [
    SampleMonth(name: "October", spent: 82_000, budget: 150_000),
    SampleMonth(name: "November", spent: 128_500, budget: 150_000),
    SampleMonth(name: "December", spent: 140_140, budget: 150_000),
    SampleMonth(name: "January", spent: 163_000, budget: 150_000),
]

private func money(_ cents: Int) -> String {
    (Double(cents) / 100).formatted(.currency(code: "MYR").presentation(.narrow)).replacingOccurrences(of: "RM", with: "RM ")
}

/// The Overview's ring: the share used around it and in its middle.
struct MonthRing: View {
    let spent: Int
    let budget: Int
    var body: some View {
        let share = Double(spent) / Double(max(budget, 1))
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 12)
            Circle().trim(from: 0, to: min(share, 1))
                .stroke(BudgetTone.tint(spent: spent, budget: budget), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int((share * 100).rounded()))%").font(.title3.bold()).monospacedDigit()
                Text("used").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 92, height: 92)
    }
}

/// A month as the monthly review and the yearly budgets show it: the same colour as the ring.
struct BudgetRow: View {
    let month: SampleMonth
    var body: some View {
        let tint = BudgetTone.tint(spent: month.spent, budget: month.budget)
        let over = month.spent > month.budget
        HStack(spacing: 16) {
            MonthRing(spent: month.spent, budget: month.budget)
            VStack(alignment: .leading, spacing: 8) {
                Text(month.name).font(.headline)
                ProgressView(value: min(Double(month.spent) / Double(month.budget), 1)).tint(tint)
                Text(over ? "Over budget by \(money(month.spent - month.budget))" : "Under budget by \(money(month.budget - month.spent))")
                    .font(.footnote.weight(.medium)).foregroundStyle(tint)
            }
        }
        .padding(.vertical, 6)
    }
}

struct ContentView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(samples) { BudgetRow(month: $0) }
                } footer: {
                    Text("Green while there is room, orange from 80 %, red once it is over, on every page.")
                }
            }
            .navigationTitle("Budgets")
        }
    }
}

#Preview { ContentView() }
