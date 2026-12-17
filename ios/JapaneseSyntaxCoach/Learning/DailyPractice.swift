import Foundation

struct DailyPractice: Codable, Equatable {
    static let goalRange = 1...100
    private(set) var goal = 10
    var remindersEnabled = false
    private var answersByDay: [String: Int] = [:]

    mutating func setGoal(_ value: Int) {
        goal = min(max(value, Self.goalRange.lowerBound), Self.goalRange.upperBound)
    }

    mutating func recordAnswer(at date: Date = .now, calendar: Calendar = Calendar(identifier: .gregorian)) {
        answersByDay[Self.dayKey(date, calendar), default: 0] += 1
    }

    func summary(at date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Summary {
        let todayCount = answersByDay[Self.dayKey(date, calendar), default: 0]
        var day = calendar.startOfDay(for: date)
        if todayCount == 0, let yesterday = calendar.date(byAdding: .day, value: -1, to: day) {
            day = yesterday
        }
        var streak = 0
        while answersByDay[Self.dayKey(day, calendar), default: 0] > 0 {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return Summary(answered: todayCount, goal: goal, streak: streak)
    }

    private static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    struct Summary: Equatable {
        let answered: Int
        let goal: Int
        let streak: Int
    }
}
