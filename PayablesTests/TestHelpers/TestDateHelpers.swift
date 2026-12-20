//
//  TestDateHelpers.swift
//  PayablesTests
//

import Foundation

func utcCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    return cal
}

func utcDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
    let cal = utcCalendar()
    var comps = DateComponents()
    comps.year = year
    comps.month = month
    comps.day = day
    comps.hour = 12
    return cal.date(from: comps)!
}
