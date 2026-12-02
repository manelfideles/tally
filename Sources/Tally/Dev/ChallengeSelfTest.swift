// DEV TOOL — selftest checks for the Challenge module: day math, completion, counted days, streak, rough days, with a fixed clock.
import Combine
import Foundation

@MainActor
enum ChallengeSelfTest {
    static func run(_ check: (Bool, String) -> Void) {
        let cal = Calendar.current
        /// Dates come from the same calendar as the code under test, so the suite is stable in any time zone and across DST.
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
        }

        let hCheck = Habit(title: "Check")
        let hCount = Habit(title: "Count", kind: .counter, goal: 2, step: 0.5, unit: "L")
        let hPhoto = Habit(title: "Photo", kind: .photo)
        let start = at(2026, 1, 1)

        /// A Custom challenge on day `n`: the clock reads 15:00 on that day.
        func make(day n: Int, preset: Preset = .custom, hasPhoto: @escaping (String) -> Bool = { _ in true }) -> Challenge {
            let day = cal.date(byAdding: .day, value: n - 1, to: start)!
            let afternoon = cal.date(bySettingHour: 15, minute: 0, second: 0, of: day)!
            return Challenge(preset: preset, startDate: start, customHabits: [hCheck, hCount, hPhoto], now: { afternoon }, hasPhoto: hasPhoto)
        }
        func id(_ h: Habit) -> String { h.id.uuidString }

        /// Writes a complete log for day `d` straight into the state (keeps a mood already set).
        func finish(_ c: inout Challenge, _ d: Int) {
            var log = c.logs[c.key(d)] ?? DayLog()
            log.habits = c.habits
            log.progress[id(hCheck)] = 1
            log.progress[id(hCount)] = 2
            log.photos[id(hPhoto)] = "p\(d).jpg"
            c.logs[c.key(d)] = log
        }
        func setMood(_ c: inout Challenge, _ d: Int, _ m: Int) {
            var log = c.logs[c.key(d)] ?? DayLog(habits: c.habits)
            log.mood = m
            c.logs[c.key(d)] = log
        }
        /// Day 10: days 1 to 9 finished except 4 and 7, today open and not logged.
        func ten() -> Challenge {
            var c = make(day: 10)
            for d in 1...9 where d != 4 && d != 7 { finish(&c, d) }
            return c
        }

        // MARK: day math

        check(make(day: 1).today == 1, "today: day 1 on the start date")
        check(make(day: 10).today == 10, "today: counts calendar days from the start (day 10 after 9 days)")
        check(make(day: 75).today == 75, "today: day 75 on the last day")
        check(make(day: 200).today == 75, "today: clamps to 75 when the start was more than 75 days ago")
        let future = Challenge(preset: .custom, startDate: at(2026, 3, 1), customHabits: [hCheck], now: { at(2026, 1, 1, 15) })
        check(future.today == 1, "today: clamps to 1 when the start date is in the future")
        var fixed = at(2026, 1, 5, 15)
        let moving = Challenge(preset: .custom, startDate: start, customHabits: [hCheck], now: { fixed })
        let before = moving.today
        fixed = at(2026, 1, 6, 15)
        check(before == 5 && moving.today == before + 1, "today: follows the injected clock (moves one day when the clock moves a day)")

        let c0 = make(day: 10)
        check((1...75).allSatisfy { c0.date(of: $0) == cal.date(byAdding: .day, value: $0 - 1, to: start)! } && c0.endDate == c0.date(of: 75),
              "date(of:): day n is the start date plus n-1 days; endDate is day 75")
        check(c0.key(10) == "2026-01-10" && c0.key(1) == "2026-01-01", "key: a day key is yyyy-MM-dd of that day (2026-01-10 for day 10)")
        check(make(day: 1, preset: .hard75).habits == Habit.hard75 && make(day: 1, preset: .custom).habits == [hCheck, hCount, hPhoto],
              "habits: 75 Hard lists the fixed habits, Custom lists customHabits")

        // MARK: completion

        check(!make(day: 1).isComplete(1), "isComplete: false with no log")
        var full = make(day: 1)
        finish(&full, 1)
        check(full.isComplete(1), "isComplete: true when every habit is done (check, counter at goal, photo)")
        var short = make(day: 1)
        finish(&short, 1)
        short.logs[short.key(1)]?.progress[id(hCount)] = 1.5
        check(!short.isComplete(1), "isComplete: one habit short keeps the day open")
        var near = make(day: 1)
        finish(&near, 1)
        near.logs[near.key(1)]?.progress[id(hCount)] = 1.99995
        check(near.isComplete(1), "isComplete: a counter within 0.0001 of its goal is done")
        var gone = make(day: 1, hasPhoto: { _ in false })
        finish(&gone, 1)
        check(!gone.isComplete(1), "isComplete: a photo whose file is gone is not done (hasPhoto false)")
        let empty = Challenge(preset: .custom, startDate: start, customHabits: [], logs: [:], now: { at(2026, 1, 1, 15) })
        check(!empty.isComplete(1), "isComplete: a day with no habits is never complete")

        var half = make(day: 1)
        half.logs[half.key(1)] = DayLog(habits: half.habits, progress: [id(hCheck): 1, id(hCount): 1])
        check(abs(half.fraction(1) - 0.5) < 0.0001, "fraction: mean of the habit fractions (1, 0.5 and 0 give 0.5)")
        var over = make(day: 1)
        finish(&over, 1)
        over.logs[over.key(1)]?.progress[id(hCount)] = 5
        check(empty.fraction(1) == 0 && abs(full.fraction(1) - 1) < 0.0001 && abs(over.fraction(1) - 1) < 0.0001,
              "fraction: 0 with no habits, 1 for a complete day, and a counter over its goal counts as 1")
        var two = make(day: 1)
        two.logs[two.key(1)] = DayLog(habits: two.habits, progress: [id(hCheck): 1, id(hCount): 2])
        check(two.doneCount(1) == 2 && make(day: 1).doneCount(1) == 0, "doneCount: counts the done habits (2 of 3)")
        var moody = make(day: 1)
        setMood(&moody, 1, 3)
        check(moody.mood(1) == 3 && make(day: 1).mood(1) == nil, "mood: reads the day's mood, nil when unset")

        // MARK: aggregates (scenario "ten")

        let t = ten()
        check(t.streak == 9, "streak: today open counts back from yesterday (every past day counts, so 9 on day 10)")
        var t21 = ten()
        finish(&t21, 10)
        check(t21.streak == 10, "streak: finishing today adds it (10), and the half-logged days 4 and 7 do not end it")
        var t22 = ten()
        t22.logs[t22.key(9)] = nil
        check(t22.streak == 9, "streak: a past day with no log at all still counts (9)")
        var d1 = make(day: 1)
        let d1Open = d1.streak
        finish(&d1, 1)
        check(d1Open == 0 && d1.streak == 1, "streak: day 1 open is 0, day 1 done is 1")
        var all = make(day: 75)
        for d in 1...75 { finish(&all, d) }
        check(all.streak == 75, "streak: all 75 days done on day 75 gives 75")
        check(make(day: 75).streak == 74, "streak: day 75 open is 74")

        check(t.isCounted(4) && t.isCounted(7) && !t.isComplete(4) && !t.isComplete(7),
              "isCounted: a past day that is not complete still counts (days 4 and 7)")
        check(t.isCounted(9) && !t.isCounted(10) && !t.isComplete(10), "isCounted: today counts only when it is complete")
        var c33 = ten()
        finish(&c33, 10)
        check(c33.isCounted(10), "isCounted: a complete today counts")
        check(!make(day: 1).isCounted(1), "isCounted: day 1 open does not count")
        var c34 = ten()
        c34.logs[c34.key(9)] = nil
        check(c34.isCounted(9) && !c34.isComplete(9), "isCounted: a past day with no log at all counts")
        var c35 = ten()
        let before35 = (c35.isCounted(4), c35.completedDays)
        c35.toggle(hCheck.id, on: 4)
        c35.setMood(1, on: 4)
        check(before35 == (true, 9) && c35.isCounted(4) && c35.completedDays == 9, "isCounted: editing a past day does not change whether it counts")

        var t30 = ten()
        let before30 = t30.completedDays
        finish(&t30, 10)
        check(before30 == 9 && t30.completedDays == 10, "completedDays: counts every past day, and today once done (9, then 10)")
        var t31 = ten()
        finish(&t31, 11)
        finish(&t31, 12)
        check(t31.completedDays == 9, "completedDays: ignores logs on days after today")

        var t32 = ten()
        check(t32.daysToGo == 66, "daysToGo: today open counts today (66 on day 10)")
        finish(&t32, 10)
        check(t32.daysToGo == 65, "daysToGo: today done does not count it (65 on day 10)")
        check(make(day: 1).daysToGo == 75, "daysToGo: day 1 open is 75")
        var last = make(day: 75)
        let lastOpen = last.daysToGo
        finish(&last, 75)
        check(lastOpen == 1 && last.daysToGo == 0, "daysToGo: day 75 open is 1, day 75 done is 0")

        var r36 = ten()
        setMood(&r36, 1, 1); setMood(&r36, 2, 2); setMood(&r36, 3, 4)
        check(r36.roughDays == 2, "roughDays: counts counted days with mood 2 or lower")
        var r37 = r36
        setMood(&r37, 4, 1)   // day 4 is past and half logged
        check(!r37.isComplete(4) && r37.roughDays == 3, "roughDays: a past day with a missed goal and a low mood counts")
        var r39 = ten()
        setMood(&r39, 10, 1)   // today is open
        check(r39.roughDays == 0, "roughDays: an open today with a low mood does not count")
        var r38 = ten()
        setMood(&r38, 1, 2); setMood(&r38, 2, 3)
        check(r38.roughDays == 1, "roughDays: mood 2 counts, mood 3 does not")
        check(ten().roughDays == 0, "roughDays: an unset mood does not count")
        var r40 = ten()
        finish(&r40, 10)
        setMood(&r40, 10, 1)
        check(r40.roughDays == 1, "roughDays: today counts when it is complete and rough")

        // MARK: past-day copies and deleted habits

        var p41 = ten()
        p41.logs[p41.key(2)]?.habits = [hCheck]
        check(p41.habits(on: 2) == [hCheck], "habits(on:): a past day with a log keeps its own copy of the habits")
        check(ten().habits(on: 4) == ten().habits, "habits(on:): a past day with no log falls back to the current habits")
        var p43 = ten()
        finish(&p43, 10)
        p43.logs[p43.key(10)]?.habits = [hCheck]
        check(p43.habits(on: 10) == p43.habits, "habits(on:): today always uses the current habits")

        var del = ten()
        del.customHabits.removeAll { $0.id == hCount.id }
        check(del.isComplete(2) && del.habits(on: 2).contains { $0.id == hCount.id },
              "deleted habit: a past day stays complete and still lists it")
        var today45 = ten()
        today45.logs[today45.key(10)] = DayLog(habits: today45.habits, progress: [id(hCheck): 1], photos: [id(hPhoto): "p10.jpg"])
        let open45 = !today45.isComplete(10)
        today45.customHabits.removeAll { $0.id == hCount.id }
        check(open45 && today45.isComplete(10), "deleted habit: today follows the remaining habits (removing the open one completes today)")
        var s46 = ten()
        finish(&s46, 10)
        let streakBefore = s46.streak
        s46.customHabits.removeAll { $0.id == hCount.id }
        check(streakBefore == 10 && s46.streak == streakBefore, "deleted habit: the streak over past days does not change")

        // MARK: log edits (scenario "ten")

        var e59 = ten()
        e59.toggle(hCheck.id, on: 10)
        let checkOn = e59.logs[e59.key(10)]?.progress[id(hCheck)] == 1
        e59.toggle(hCheck.id, on: 10)
        check(checkOn && e59.logs[e59.key(10)]?.progress[id(hCheck)] == 0, "toggle: a check habit goes done, and a second toggle clears it")
        var e60 = ten()
        e60.toggle(hCount.id, on: 10)
        let atGoal = e60.logs[e60.key(10)]?.progress[id(hCount)] == 2
        e60.toggle(hCount.id, on: 10)
        check(atGoal && e60.logs[e60.key(10)]?.progress[id(hCount)] == 0, "toggle: a counter goes between 0 and its goal")
        var e61 = ten()
        let logCount = e61.logs.count
        let unknown = e61.toggle(UUID(), on: 10)
        let unknownAdjust = e61.adjust(UUID(), 1, on: 10)
        check(unknown == .unchanged && unknownAdjust == .unchanged && e61.logs.count == logCount && e61.logs[e61.key(10)] == nil,
              "toggle: an unknown habit id returns unchanged and writes nothing")
        var e62 = ten()
        e62.adjust(hCount.id, 1, on: 10)
        let step = e62.logs[e62.key(10)]?.progress[id(hCount)] == 0.5
        e62.adjust(hCount.id, 100, on: 10)
        let top = e62.logs[e62.key(10)]?.progress[id(hCount)] == 2
        e62.adjust(hCount.id, -100, on: 10)
        check(step && top && e62.logs[e62.key(10)]?.progress[id(hCount)] == 0, "adjust: adds sign times step and clamps at 0 and at the goal")
        var e63 = ten()
        e63.setMood(2, on: 5)
        check(e63.mood(5) == 2 && e63.mood(3) == nil && e63.mood(10) == nil, "setMood: stores the mood on that day only")
        var e64 = make(day: 10)
        e64.toggle(hCheck.id, on: 10)
        var e64past = ten()
        e64past.toggle(hCheck.id, on: 4)
        check(e64.logs[e64.key(10)]?.habits == e64.habits && e64past.logs[e64past.key(4)]?.habits == e64past.habits,
              "edit: the first edit of a day stores a copy of that day's habits")

        var e65 = ten()
        let r1 = e65.toggle(hCheck.id, on: 10)
        let r2 = e65.adjust(hCount.id, 100, on: 10)
        let r3 = e65.edit(day: 10) { $0.photos[id(hPhoto)] = "p10.jpg" }
        check(r1 == .logged && r2 == .logged && r3 == .completedDay && e65.isComplete(10), "edit: returns completedDay only for the edit that completes the day")
        let r4 = e65.setMood(3, on: 10)
        let r5 = e65.edit(day: 10) { $0.photos[id(hPhoto)] = "again.jpg" }
        check(r4 == .logged && r5 == .logged && e65.isComplete(10), "edit: a later edit on a complete day returns logged, not completedDay")
        var e67 = ten()
        e67.logs[e67.key(2)]?.habits = [hCheck]
        let past1 = e67.toggle(hCount.id, on: 2)
        let past2 = e67.toggle(hCheck.id, on: 2)
        check(past1 == .unchanged && past2 == .logged && e67.logs[e67.key(2)]?.habits == [hCheck],
              "edit: an edit on a past day uses that day's own habits")
        var e68 = ten()
        e68.toggle(hCheck.id, on: 7)
        e68.adjust(hCount.id, 100, on: 7)
        let fill = e68.edit(day: 7) { $0.photos[id(hPhoto)] = "p7.jpg" }
        check(fill == .completedDay && e68.isComplete(7) && e68.isCounted(7) && e68.streak == 9, "backfill: finishing day 7 completes it and the streak stays 9")

        // MARK: recordTodayHabits

        var k69 = ten()
        finish(&k69, 10)
        k69.logs[k69.key(10)]?.habits = [hCheck]
        let stamped = k69.recordTodayHabits()
        check(stamped && k69.logs[k69.key(10)]?.habits == k69.habits, "recordTodayHabits: stamps today's log when its copy differs and returns true")
        var k70 = ten()
        finish(&k70, 10)
        let same = k70.recordTodayHabits()
        check(!same && k70.logs[k70.key(10)]?.habits == k70.habits, "recordTodayHabits: returns false and changes nothing when the copy is equal")
        var k71 = ten()
        let none = k71.recordTodayHabits()
        check(!none && k71.logs[k71.key(10)] == nil, "recordTodayHabits: returns false when today has no log")
        var k72 = ten()
        finish(&k72, 10)
        k72.logs[k72.key(10)]?.habits = [hCheck]
        k72.logs[k72.key(2)]?.habits = [hCount]
        k72.recordTodayHabits()
        check(k72.logs[k72.key(2)]?.habits == [hCount], "recordTodayHabits: never rewrites a past day's copy")

        // MARK: Store log edits and save

        let cel = Store(persistence: MemoryPersistence())
        cel.preset = .custom
        cel.customHabits = [Habit(title: "A"), Habit(title: "B")]
        let first = cel.customHabits[0].id, second = cel.customHabits[1].id
        cel.toggle(first)
        let quiet = cel.celebration == nil
        cel.toggle(second)
        check(quiet && cel.celebration?.day == cel.today, "store: completing the day starts the celebration for that day")
        let pic = Store(persistence: MemoryPersistence())
        pic.preset = .custom
        pic.customHabits = [Habit(title: "Pic", kind: .photo)]
        let quietPic = pic.celebration == nil
        pic.setPhoto(pic.customHabits[0].id, SelfTest.bigImage())
        check(quietPic && pic.isComplete(pic.today) && pic.celebration?.day == pic.today, "store: a photo that completes the day starts the celebration")

        let saver = Store(persistence: DiskPersistence(dir: SelfTest.scratchDir("challenge")))
        saver.preset = .custom
        saver.toggle(saver.customHabits[0].id)
        saver.customHabits[0].title = "Renamed"
        let stale = saver.logs[saver.key(saver.today)]?.habits != saver.habits
        saver.save()
        check(stale && saver.logs[saver.key(saver.today)]?.habits == saver.habits, "store: save records today's habits in today's log")
        var resaved = 0
        let watch = saver.objectWillChange.sink { resaved += 1 }
        saver.save()
        watch.cancel()
        check(resaved == 0, "store: a second save with nothing to change sends no objectWillChange")

        // MARK: Store characterization (day 23 of 75 Hard, numbers worked out by hand from Store.sample())

        let s = Store.sample()
        check(s.today == 23, "store: sample() today is day 23")
        check(s.completedDays == 22, "store: sample() completedDays is 22 (every past day counts, today is open)")
        check(s.daysToGo == 53, "store: sample() daysToGo is 53")
        check(s.streak == 22, "store: sample() streak is 22 (days 1 to 22 all count)")
        check(s.roughDays == 7, "store: sample() roughDays is 7 (days 5, 6, 7, 12, 13, 17, 22; day 17 is a missed goal)")
        check((1...s.today).allSatisfy { d in s.isComplete(d) == (!s.entries(d).isEmpty && s.entries(d).allSatisfy(\.isDone)) },
              "store: entries and isComplete agree on every day of sample()")
        check((1...s.today).allSatisfy { d in
            let e = s.entries(d)
            return abs(s.fraction(d) - (e.isEmpty ? 0 : e.map(\.fraction).reduce(0, +) / Double(e.count))) < 0.0001
        }, "store: fraction agrees with the mean of entry fractions on every day of sample()")

        // MARK: Store wiring

        let todayStart = cal.startOfDay(for: .now)
        let fourDaysAgo = cal.date(byAdding: .day, value: -4, to: todayStart)!
        let live = Store(persistence: MemoryPersistence())
        live.startDate = fourDaysAgo
        check(live.today == 5 && live.today == Challenge(startDate: live.startDate, now: { .now }).today,
              "store: real clock gives the same today as a Challenge on the real clock")
        let mover = Store(persistence: MemoryPersistence())
        mover.selectedDay = 1
        mover.startDate = fourDaysAgo
        check(mover.selectedDay == mover.today && mover.today == 5, "store: changing startDate moves the selected day to today")
        let custom = Store(persistence: MemoryPersistence())
        custom.preset = .custom
        let habitCount = custom.habits.count
        custom.customHabits.append(Habit(title: "Extra"))
        check(custom.habits.count == habitCount + 1, "store: editing customHabits changes habits on the Custom preset")
        let signals = Store(persistence: MemoryPersistence())
        var sent = 0
        let sub = signals.objectWillChange.sink { sent += 1 }
        var grew: [Bool] = []
        func write(_ f: () -> Void) { let n = sent; f(); grew.append(sent > n) }
        write { signals.preset = .custom }
        write { signals.startDate = fourDaysAgo }
        write { signals.customHabits.append(Habit(title: "Another")) }
        write { signals.logs["2026-01-01"] = DayLog() }
        sub.cancel()
        check(grew == [true, true, true, true], "store: writing preset, startDate, customHabits and logs sends objectWillChange")
    }
}
