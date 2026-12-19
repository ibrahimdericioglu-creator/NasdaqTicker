import Foundation

public enum MarketHoursHelper {
    public static let newYorkTimeZone: TimeZone = {
        TimeZone(identifier: "America/New_York") ?? TimeZone(secondsFromGMT: -5 * 3600)!
    }()

    private static var nyCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = newYorkTimeZone
        return calendar
    }

    public static func nyDateString(for date: Date = Date()) -> String {
        let components = nyCalendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func isRegularMarketHours(at date: Date = Date()) -> Bool {
        let components = nyCalendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = components.weekday,
              let hour = components.hour,
              let minute = components.minute else {
            return false
        }

        // Calendar weekday: 1 = Sunday, 2 = Monday ... 6 = Friday, 7 = Saturday
        guard (2...6).contains(weekday) else {
            return false
        }

        let minutesSinceMidnight = hour * 60 + minute
        // 09:30 (570) <= t < 16:00 (960)
        return minutesSinceMidnight >= 570 && minutesSinceMidnight < 960
    }
}
