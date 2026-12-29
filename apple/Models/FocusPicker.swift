import Foundation

enum FocusPicker {
    /// Today's open items in the server's order, which puts the important ones first.
    static func candidates(_ today: TodayResponse?) -> [Item] {
        guard let today else { return [] }
        return (today.items + today.overdue).filter { !$0.isDone }
    }
}
