//
//  Date+Ext.swift
//  Ordered
//
//  Created by Kai Hin Hung on 12/8/2024.
//

import Foundation

extension Date {
    static func intToWeekAbbreviation(_ weekday: Int) -> String {
        let calendar = Calendar(identifier: .iso8601)
        return calendar.shortWeekdaySymbols[weekday % 7]
    }
    
    static func intToFullName(_ weekday: Int) -> String {
        var calendar = Calendar(identifier: .iso8601)
        calendar.locale = Locale(identifier: "en_US")
        return calendar.weekdaySymbols[(weekday) % 7]
    }
    
    func monthYYYY() -> String {
        return self.formatted(.dateTime.month(.wide).year())
    }
    
    func getWeekInt() -> Int {
        let calendar = Calendar(identifier: .iso8601)
        return calendar.component(.weekday, from: self) - 1
    }
    
    func weekDayAbbrev() -> String {
        return self.formatted(.dateTime .weekday(.abbreviated))
    }
    
    func dayNum() -> String{
        return self.formatted(.dateTime .day())
    }
    
    func getYYMMDD() -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyMMdd"
        return dateFormatter.string(from: self)
    }
    
    static func getDateFromYYMMDD(_ str: String) -> Date{
        let formatter = DateFormatter()
        formatter.dateFormat = "yyMMdd"
        
        let d = formatter.date(from: str)
        return d ?? Date()
    }
    
    func getHHMM() -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "HH:mm:ss"
        return dateFormatter.string(from: self)
    }
    
    static func getDateFromHHMM(_ str: String, currentDate: Date = Date()) -> Date{
        let dateFormatter = DateFormatter()
        
        let calendar = Calendar.current
        let year = calendar.component(.year, from: currentDate)
        let month = calendar.component(.month, from: currentDate)
        let day = calendar.component(.day, from: currentDate)
        
        let dateString = String(format: "%04d%02d%02d%@", year, month, day, str)
        
        dateFormatter.dateFormat = "yyyyMMddHH:mm:ss"
        
        return dateFormatter.date(from: dateString) ?? Date()
    }
    
    /// Core Data supplies ascending HH:mm:ss values. Rotate at the user's day
    /// boundary and resolve identical timestamps deterministically for sharing.
    static func dayOrdered<T>(_ entries: [T], startingAt hour: Int,
                              time: (T) -> String, id: (T) -> String) -> [T] {
        let boundary = String(format: "%02d:00:00", min(23, max(0, hour)))
        var sorted = entries
        var split = 0
        var start = 0
        while start < sorted.count {
            let clock = time(sorted[start])
            var end = start + 1
            while end < sorted.count && time(sorted[end]) == clock { end += 1 }
            if end - start > 1 {
                sorted[start..<end].sort { id($0) < id($1) }
            }
            if clock < boundary { split = end }
            start = end
        }
        guard split > 0 && split < sorted.count else { return sorted }
        return Array(sorted[split...] + sorted[..<split])
    }
}
