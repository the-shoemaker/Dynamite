import Foundation
import IslandCore

/// Only one deadline is armed. Sleep and pause cancel it, and resuming
/// computes the next occurrence without replaying missed alerts.
final class DateTimeAlerts {
    var onShow: (() -> Void)?
    private var timer: Timer?
    private var schedule: DateTimeSchedule = .off
    private var minutes = 15

    func configure(schedule: DateTimeSchedule, minutes: Int) {
        guard self.schedule != schedule || self.minutes != minutes else { return }
        self.schedule = schedule
        self.minutes = minutes
        reschedule()
    }
    func reschedule() {
        timer?.invalidate()
        timer = nil
        guard let date = schedule.next(after: Date(), minutes: minutes) else { return }
        let next = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            self?.onShow?()
            self?.reschedule()
        }
        next.tolerance = 0.25
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }
    deinit { timer?.invalidate() }
}
