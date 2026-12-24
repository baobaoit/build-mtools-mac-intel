import BaoEFIApplication
import BaoEFIDomain
import Foundation

// The app is in English, so dates are too, whatever the language of this Mac.
private let english = Locale(identifier: "en_GB")

extension Timestamp {
    var date: Date { Date(timeIntervalSince1970: TimeInterval(secondsSince1970)) }

    /// Such as "Today, 10:15" or "20 Dec 2026, 21:03".
    var text: String {
        "\(Calendar.current.isDateInToday(date) ? "Today" : day), \(time)"
    }

    /// Such as "20 Dec 2026".
    var day: String { date.formatted(Date.FormatStyle(locale: english).day().month(.abbreviated).year()) }

    /// Such as "10:15".
    var time: String { date.formatted(Date.FormatStyle(locale: english).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
}

extension Int {
    /// Such as "210 MB".
    var asFileSize: String { Int64(self).formatted(.byteCount(style: .file).locale(english)) }
}

extension FolderPath {
    /// Such as "~/Documents/OC".
    var shortened: String { (path as NSString).abbreviatingWithTildeInPath }
}
