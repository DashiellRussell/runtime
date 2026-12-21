import Foundation

@main enum PreviewTests {
    static func main() {
        var count = 0
        var failed = [String]()
        func check(_ matches: Bool, _ name: String) {
            count += 1
            if !matches { failed.append(name) }
        }
        func decision(on: Bool = true, connected: Bool = true, time: Double? = 60,
                      floor: Int = 20, heatGuard: Bool = true, battery: Int = 70,
                      unplugged: Bool = true, heat: Heat = .nominal, lowPower: Bool = false,
                      missing: Bool = false) -> Watchdog.Decision {
            let values = Readings(battery: battery, onBattery: unplugged, heat: heat, lowPower: lowPower)
            return Watchdog(requested: on, connected: connected, remaining: time, floor: floor,
                            protectFromHeat: heatGuard, readings: missing ? nil : values).decision
        }
        check(decision() == .hold, "valid request")
        check(decision(on: false) == .release(.off), "manual stop")
        check(decision(connected: false) == .release(.disconnected), "lost connection")
        check(decision(connected: false, time: nil) == .release(.disconnected), "lost unlimited client")
        check(decision(time: 0) == .release(.expired), "deadline reached")
        check(decision(time: -1) == .release(.expired), "past deadline")
        check(decision(time: .nan) == .release(.invalidData), "invalid time")
        check(decision(time: nil) == .hold, "no user deadline")
        check(decision(battery: 20) == .hold, "floor is exclusive")
        check(decision(battery: 19) == .release(.battery), "below floor")
        check(decision(floor: 50, battery: 49, unplugged: false) == .release(.battery), "custom floor even on AC")
        check(decision(heat: .fair) == .hold, "fair")
        check(decision(heat: .serious) == .release(.thermal), "serious")
        check(decision(heatGuard: false, heat: .serious) == .hold, "serious opt-out")
        check(decision(heatGuard: false, heat: .critical) == .release(.thermal), "critical hard stop")
        check(decision(lowPower: true) == .release(.lowPower), "low power on battery")
        check(decision(unplugged: false, lowPower: true) == .hold, "low power on AC")
        check(decision(missing: true) == .release(.invalidData), "missing sensor")
        check(decision(battery: 101) == .release(.invalidData), "bad battery")
        check(decision(floor: 4) == .release(.invalidData), "bad floor")
        check(decision(floor: 22) == .release(.invalidData), "bad step")

        var s = PreviewSession()
        check(!s.enabled && s.floor == 20 && !s.closedLid, "startup defaults")
        s.tick(10)
        s.turn(true)
        check(s.timer == "1:00:00", "start")
        s.tick(11)
        check(s.timer == "59:59" && s.barText == "59:59", "tick")
        s.addHour()
        check(s.timer == "1:59:59", "extension preserves remaining time")
        s.addHour()
        check(s.timer == "2:59:59", "repeat extension")
        check(s.fraction > 0.99 && s.fraction < 1, "sand progress after extending")
        s.choose(.three)
        check(s.timer == "3:00:00", "new duration")
        s.skipToEnd()
        s.tick(21)
        check(!s.enabled && s.stopped == .expired, "expiration")
        s.addHour()
        check(!s.enabled && s.deadline == nil, "top-up cannot rearm an expired hold")
        s.choose(.unlimited)
        s.turn(true)
        s.tick(200_000)
        check(s.enabled && s.timer == "∞", "unlimited")
        s.update { $0.battery = 35 }
        s.changeFloor(40)
        check(!s.enabled && s.stopped == .battery, "raising floor releases")
        s.update { $0.battery = 80 }
        check(!s.enabled, "no automatic rearm")
        s.setAgents(true)
        check(s.enabled && s.agents && s.agent == .working, "agent begins")
        s.addHour()
        check(s.deadline == nil, "agent timer stays event-driven")
        s.simulate(.waiting)
        check(s.status == "Claude is waiting for you" && s.enabled, "waiting")
        s.simulate(.idle)
        s.tick(200_009)
        check(s.finishing && s.timer == "00:01", "grace")
        s.simulate(.working)
        s.tick(200_011)
        check(s.enabled && !s.finishing, "cancel grace")
        s.simulate(.idle)
        s.tick(200_021)
        check(!s.enabled && s.stopped == .idle, "grace expires")
        s.setAgents(false)
        check(s.preset == .unlimited && !s.enabled, "restore prior preset without rearming")
        s.turn(true)
        s.update { $0.heat = .critical }
        check(!s.enabled && s.stopped == .thermal, "critical cutoff in unlimited mode")
        s.turn(true)
        check(!s.enabled, "cannot start while unsafe")
        for (input, value) in [("90",5400), (" 1H 30m ",5400), ("1:30",5400), ("0:01:02",62),
                               ("25m15s",1515), ("1s",1), ("99:59:59",359999)] {
            check(DurationInput.seconds(input) == value, "parse " + input)
        }
        for bad in ["", "0", "-1", "1:60", "12:1", "1h1h", "30m2h", "9x", "100:00:00", "2.5", "1::2", "99999999999999999999"] {
            check(DurationInput.seconds(bad) == nil, "reject " + bad)
        }
        var edit = PreviewSession()
        check(edit.setDuration("25m") && !edit.enabled && edit.selectedDuration == 1500, "stage a duration while off")
        edit.turn(true)
        edit.tick(30)
        check(edit.timer == "24:30", "custom timer runs")
        check(!edit.setDuration("bad") && edit.timer == "24:30", "invalid edit leaves timer unchanged")
        check(edit.setDuration("1h 30m") && edit.timer == "1:30:00", "replace running timer")
        edit.addHour()
        check(edit.timer == "2:30:00", "top up custom timer")
        edit.setAgents(true)
        edit.setAgents(false)
        check(edit.selectedDuration == 5400 && !edit.enabled, "custom duration restored after agents")
        edit.update { $0.battery = 19 }
        check(edit.setDuration("1") && !edit.enabled, "editing does not bypass a cutoff")
        var temperatureDemo = PreviewSession()
        let now = Date()
        func sample(_ cpu: Double?, _ gpu: Double?, _ state: Heat = .nominal) -> Temperatures {
            Temperatures(cpu: cpu, gpu: gpu, thermal: state, sampled: now)
        }
        temperatureDemo.turn(true)
        temperatureDemo.apply(sample(74.9, 70))
        check(!temperatureDemo.warm && temperatureDemo.enabled, "below warning")
        temperatureDemo.apply(sample(75, 70))
        check(temperatureDemo.warm && temperatureDemo.enabled, "CPU warning")
        temperatureDemo.apply(sample(42, 85))
        check(!temperatureDemo.enabled && temperatureDemo.stopped == .thermal, "GPU at stop threshold")
        temperatureDemo.apply(sample(42, 50))
        check(!temperatureDemo.enabled, "cooling never restarts")
        temperatureDemo.turn(true)
        temperatureDemo.setBands(TemperatureBands(warning: 40, stop: 48))
        check(!temperatureDemo.enabled, "new limits apply immediately")
        temperatureDemo.setHeatProtection(false)
        temperatureDemo.turn(true)
        check(temperatureDemo.enabled, "opt out of degree cutoff")
        temperatureDemo.apply(sample(nil, nil, .critical))
        check(!temperatureDemo.enabled, "critical OS fallback with no degree readings")
        temperatureDemo.resetDemo()
        check(temperatureDemo.bands.stop == 48, "reset simulation preserves preferences")
        temperatureDemo.setBands(.init())
        temperatureDemo.apply(sample(nil, nil, .serious))
        temperatureDemo.turn(true)
        check(!temperatureDemo.enabled, "serious OS temperature overrides missing sensors")
        temperatureDemo.apply(sample(84.9, nil))
        temperatureDemo.turn(true)
        check(temperatureDemo.enabled && temperatureDemo.warm, "use one sensor when available")
        temperatureDemo.apply(sample(85, nil))
        check(!temperatureDemo.enabled, "single available sensor cutoff")
        temperatureDemo.useLiveThermal(false)
        temperatureDemo.turn(true)
        check(temperatureDemo.enabled, "simulate with separate test temperature")
        temperatureDemo.useLiveThermal(true)
        check(!temperatureDemo.enabled, "return to live checks immediately")
        check(TemperatureBands(warning: 99, stop: 72).warning == 71, "ordered limits")
        check(TemperatureBands(warning: 0, stop: 300) == TemperatureBands(warning: 30, stop: 105), "limit bounds")
        for name in failed { print("FAIL  \(name)") }
        print("\(count - failed.count)/\(count) checks passed")
        if !failed.isEmpty { exit(1) }
    }
}
