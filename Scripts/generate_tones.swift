// Writes the eight original tones. Run: swift -O Scripts/generate_tones.swift Resources/Sounds
// Every sound is synthesized here, so all of it is original and free to ship. Each tone keeps a repeating
// figure that reads as an alarm, set in a space of its own: a room, a hall, birdsong, the sea.
// Stereo, 44.1 kHz, 16-bit, under the 30 seconds iOS allows, and fading to silence so it loops cleanly.
import AVFoundation

let rate: Float = 44_100
let twoPi = 2 * Float.pi

func hz(_ midi: Float) -> Float { 440 * pow(2, (midi - 69) / 12) }
func frames(_ seconds: Float) -> Int { Int(seconds * rate) }

/// Seeded, so the files change only when this script does.
struct Random {
    var state: UInt64
    mutating func next() -> Float {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Float(Int64(bitPattern: state) >> 11) / Float(1 << 52)
    }
    mutating func range(_ low: Float, _ high: Float) -> Float { low + (next() * 0.5 + 0.5) * (high - low) }
}

// MARK: - Sounds, each a mono buffer

struct Partial { var ratio, level, decay: Float }

/// Struck objects: bars, bowls and bells, as sine partials that each die away at their own pace.
/// A slightly detuned twin of each partial gives the slow beating real metal and glass have.
func struck(_ freq: Float, _ seconds: Float, _ partials: [Partial], beat: Float = 0) -> [Float] {
    var out = [Float](repeating: 0, count: frames(seconds))
    for partial in partials where freq * partial.ratio < rate * 0.45 {
        for twin in beat > 0 ? [Float(1), 1 + beat] : [1] {
            let step = twoPi * freq * partial.ratio * twin / rate
            let level = partial.level / (beat > 0 ? 2 : 1)
            var phase: Float = 0
            for i in out.indices {
                let t = Float(i) / rate
                out[i] += sin(phase) * level * exp(-partial.decay * t) * min(t / 0.0015, 1)
                phase += step
                if phase > twoPi { phase -= twoPi }
            }
        }
    }
    return out
}

/// An electric piano: a sine bent by another at the same pitch, brightest as the key lands.
func electricPiano(_ freq: Float, _ seconds: Float) -> [Float] {
    var out = [Float](repeating: 0, count: frames(seconds))
    var carrier: Float = 0, modulator: Float = 0, tine: Float = 0
    for i in out.indices {
        let t = Float(i) / rate
        let index = 0.4 + 2.2 * exp(-t * 3)
        let bark = 0.35 * exp(-t * 18) * sin(tine)
        out[i] = sin(carrier + index * sin(modulator) + bark) * exp(-t * 0.9) * min(t / 0.004, 1)
        carrier += twoPi * freq / rate
        modulator += twoPi * freq / rate
        tine += twoPi * freq * 14 / rate
    }
    return out
}

/// Band-limited sawtooth and pulse waves, smoothed where they jump so they do not alias.
func blep(_ t: Float, _ dt: Float) -> Float {
    if t < dt { let x = t / dt; return x + x - x * x - 1 }
    if t > 1 - dt { let x = (t - 1) / dt; return x * x + x + x + 1 }
    return 0
}

func saw(_ phase: Float, _ dt: Float) -> Float { 2 * phase - 1 - blep(phase, dt) }

func pulse(_ phase: Float, _ dt: Float, duty: Float) -> Float {
    let shifted = (phase + 1 - duty).truncatingRemainder(dividingBy: 1)
    return saw(phase, dt) - saw(shifted, dt)
}

/// A two-pole filter whose cutoff may move every sample.
struct Filter {
    var ic1: Float = 0, ic2: Float = 0

    /// Returns (low, band, high).
    mutating func run(_ x: Float, cutoff: Float, q: Float = 0.7) -> (Float, Float, Float) {
        let g = tan(Float.pi * min(cutoff, rate * 0.45) / rate), k = 1 / q
        let a1 = 1 / (1 + g * (g + k)), a2 = g * a1, a3 = g * a2
        let v3 = x - ic2, v1 = a1 * ic1 + a2 * v3, v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        return (v2, v1, x - k * v1 - v2)
    }
}

/// Warm held chords: three detuned saws per note through a filter that opens as the pad swells.
func pad(_ notes: [Float], _ seconds: Float, attack: Float, cutoff: (Float) -> Float) -> [Float] {
    var out = [Float](repeating: 0, count: frames(seconds))
    for note in notes {
        for cents: Float in [-9, 0, 8] {
            let freq = hz(note + cents / 100), dt = freq / rate
            var phase = Float(abs(cents)) / 20, filter = Filter()
            for i in out.indices {
                let t = Float(i) / rate
                let swell = min(t / attack, 1) * min((seconds - t) / 1.2, 1)
                out[i] += filter.run(saw(phase, dt), cutoff: cutoff(t)).0 * swell * 0.12
                phase += dt
                if phase >= 1 { phase -= 1 }
            }
        }
    }
    return out
}

/// Filtered noise with its loudness and color shaped over time: air, wind, surf.
func noise(_ seconds: Float, seed: UInt64, cutoff: (Float) -> Float, level: (Float) -> Float, band: Bool = false) -> [Float] {
    var random = Random(state: seed), filter = Filter()
    return (0..<frames(seconds)).map { i in
        let t = Float(i) / rate
        let (low, mid, _) = filter.run(random.next(), cutoff: cutoff(t), q: band ? 2 : 0.7)
        return (band ? mid : low) * level(t)
    }
}

/// A bird's chirp: a quick upward sweep with a flutter.
func chirp(from: Float, to: Float, _ seconds: Float) -> [Float] {
    var phase: Float = 0
    return (0..<frames(seconds)).map { i in
        let t = Float(i) / rate, x = t / seconds
        phase += twoPi * (from + (to - from) * x * x) / rate
        return sin(phase) * sin(Float.pi * x) * (0.75 + 0.25 * sin(twoPi * 70 * t))
    }
}

/// A short tuned click, for mallets and drum hits.
func click(_ seconds: Float, cutoff: Float, seed: UInt64, decay: Float) -> [Float] {
    noise(seconds, seed: seed, cutoff: { _ in cutoff }, level: { exp(-decay * $0) }, band: true)
}

// MARK: - Mixing

struct Mix {
    var left, right: [Float]
    let seconds: Float

    init(_ seconds: Float) {
        self.seconds = seconds
        left = [Float](repeating: 0, count: frames(seconds))
        right = left
    }

    /// Places a sound at a time, panned from -1 (left) to 1 (right) at constant power.
    mutating func add(_ sound: [Float], at time: Float, gain: Float = 1, pan: Float = 0) {
        let angle = (pan + 1) * Float.pi / 4
        let (l, r) = (cos(angle) * gain, sin(angle) * gain)
        let start = frames(time)
        for (i, value) in sound.enumerated() where start + i < left.count {
            left[start + i] += value * l
            right[start + i] += value * r
        }
    }

    mutating func add(_ other: Mix, gain: Float = 1) {
        for i in left.indices where i < other.left.count {
            left[i] += other.left[i] * gain
            right[i] += other.right[i] * gain
        }
    }

    /// Echoes that bounce between the ears.
    mutating func pingPong(_ time: Float, feedback: Float, mix: Float) {
        let delay = frames(time)
        var echoL = [Float](repeating: 0, count: left.count), echoR = echoL
        for i in left.indices where i >= delay {
            echoL[i] = (right[i - delay] + echoR[i - delay]) * feedback
            echoR[i] = (left[i - delay] + echoL[i - delay]) * feedback
        }
        for i in left.indices {
            left[i] += echoL[i] * mix
            right[i] += echoR[i] * mix
        }
    }

    /// The space around the sound: Schroeder and Moorer's reverb as tuned in Freeverb.
    /// `size` stretches the delays for larger rooms, `room` sets how long the tail lasts.
    func reverb(size: Float, room: Float, damp: Float) -> Mix {
        var out = Mix(seconds)
        for (channel, spread) in [(0, 0), (1, 23)] {
            let input = channel == 0 ? left : right
            var combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617].map { Comb(length: Int(Float($0 + spread) * size)) }
            var passes = [556, 441, 341, 225].map { AllPass(length: Int(Float($0 + spread) * size)) }
            let feedback = room * 0.28 + 0.7
            var wet = [Float](repeating: 0, count: input.count)
            for i in input.indices {
                let x = input[i] * 0.015
                var y: Float = 0
                for c in combs.indices { y += combs[c].run(x, feedback: feedback, damp: damp * 0.4) }
                for a in passes.indices { y = passes[a].run(y) }
                wet[i] = y
            }
            if channel == 0 { out.left = wet } else { out.right = wet }
        }
        return out
    }
}

struct Comb {
    var buffer: [Float], index = 0, store: Float = 0
    init(length: Int) { buffer = [Float](repeating: 0, count: length) }
    mutating func run(_ x: Float, feedback: Float, damp: Float) -> Float {
        let y = buffer[index]
        store = y * (1 - damp) + store * damp
        buffer[index] = x + store * feedback
        index = index + 1 == buffer.count ? 0 : index + 1
        return y
    }
}

struct AllPass {
    var buffer: [Float], index = 0
    init(length: Int) { buffer = [Float](repeating: 0, count: length) }
    mutating func run(_ x: Float) -> Float {
        let stored = buffer[index]
        buffer[index] = x + stored * 0.5
        index = index + 1 == buffer.count ? 0 : index + 1
        return stored - x
    }
}

/// Dry sound plus its reverb, gently saturated so quiet detail carries.
/// A tone with a beat passes `loop`, its length in whole bars: whatever rings past the end is folded back
/// onto the start, so it repeats on the beat with no gap. Other tones fade out to silence.
func finish(_ dry: Mix, size: Float, room: Float, damp: Float, wet: Float, bed: Mix? = nil, loop: Float? = nil) -> Mix {
    var full = dry
    full.add(dry.reverb(size: size, room: room, damp: damp), gain: wet * 3)
    if let bed { full.add(bed) }
    var out = full
    if let loop {
        out = Mix(loop)
        for i in full.left.indices {
            out.left[i % out.left.count] += full.left[i]
            out.right[i % out.right.count] += full.right[i]
        }
    }
    let peak = zip(out.left, out.right).map { max(abs($0), abs($1)) }.max() ?? 1
    let drive: Float = 1.6, fadeIn = Float(frames(0.005)), fadeOut = Float(frames(0.8))
    for i in out.left.indices {
        let fade = loop != nil ? 1 : min(Float(i) / fadeIn, 1) * min(Float(out.left.count - i) / fadeOut, 1)
        out.left[i] = tanh(out.left[i] / peak * drive) / tanh(drive) * fade
        out.right[i] = tanh(out.right[i] / peak * drive) / tanh(drive) * fade
    }
    return out
}

// MARK: - The tones

let bar = [Partial(ratio: 1, level: 1, decay: 3.5), Partial(ratio: 3.93, level: 0.35, decay: 14), Partial(ratio: 9.2, level: 0.1, decay: 34)]
let glassPartials = [Partial(ratio: 1, level: 1, decay: 0.9), Partial(ratio: 2.32, level: 0.5, decay: 1.6),
                     Partial(ratio: 4.25, level: 0.25, decay: 2.8), Partial(ratio: 6.63, level: 0.12, decay: 4.5)]
/// A cast bell's hum, prime, minor-third tierce, quint, nominal and the partials above.
let bellPartials = [Partial(ratio: 0.5, level: 0.7, decay: 0.3), Partial(ratio: 1, level: 0.8, decay: 0.55),
                    Partial(ratio: 1.19, level: 0.6, decay: 0.8), Partial(ratio: 1.5, level: 0.3, decay: 1.2),
                    Partial(ratio: 2, level: 0.7, decay: 1), Partial(ratio: 2.66, level: 0.35, decay: 1.6),
                    Partial(ratio: 3.01, level: 0.25, decay: 2.2), Partial(ratio: 4.1, level: 0.15, decay: 3)]
let celesta = [Partial(ratio: 1, level: 1, decay: 2.2), Partial(ratio: 2, level: 0.3, decay: 5), Partial(ratio: 3, level: 0.08, decay: 9)]

/// Sunrise: a pad opening like the light, a climbing figure growing louder, and birds waking.
func daybreak() -> Mix {
    let length: Float = 15
    var dry = Mix(length), bed = Mix(length)
    dry.add(pad([50, 57, 62, 66], length, attack: 3.5) { 300 + 2400 * min($0 / 11, 1) }, at: 0, gain: 0.55)
    let figure: [Float] = [62, 66, 69, 74, 76, 74, 69, 66]
    for step in 0..<24 {
        let time = 1 + Float(step) * 0.5
        let lift: Float = [0, 7, 12][step / 8]
        dry.add(struck(hz(figure[step % 8] + lift), 2.4, celesta), at: time, gain: 0.25 + 0.5 * Float(step) / 23,
                pan: step.isMultiple(of: 2) ? -0.35 : 0.35)
    }
    var random = Random(state: 7)
    for song in 0..<9 {
        let time = 2.5 + Float(song) * 1.25 + random.range(0, 0.4), pan = random.range(-0.8, 0.8)
        let base = random.range(2600, 3600)
        for note in 0..<Int(random.range(2, 5)) {
            dry.add(chirp(from: base, to: base * random.range(1.3, 1.6), random.range(0.05, 0.09)),
                    at: time + Float(note) * 0.11, gain: 0.08, pan: pan)
        }
    }
    bed.add(noise(length, seed: 3, cutoff: { 700 + 500 * $0 / length }, level: { 0.05 * min($0 / 3, 1) }), at: 0, pan: -0.3)
    bed.add(noise(length, seed: 4, cutoff: { 700 + 500 * $0 / length }, level: { 0.05 * min($0 / 3, 1) }), at: 0, pan: 0.3)
    return finish(dry, size: 1.2, room: 0.85, damp: 0.4, wet: 0.35, bed: bed)
}

/// A bouncing wooden riff in a warm room, low notes on the left and high on the right, as a player sees it.
func marimba() -> Mix {
    var dry = Mix(9)
    let riff: [Float] = [70, -1, 75, 79, 77, -1, 75, 72, 74, -1, 77, 82, 79, 77, 75, -1]
    for pass in 0..<2 {
        for (step, note) in riff.enumerated() where note > 0 {
            let time = Float(pass * 16 + step) * 0.24
            let pan = (note - 76) / 14
            dry.add(struck(hz(note), 1.6, bar), at: time, gain: 0.7, pan: pan)
            dry.add(click(0.02, cutoff: 2400, seed: UInt64(step + 1), decay: 300), at: time, gain: 0.25, pan: pan)
            if step.isMultiple(of: 4) { dry.add(struck(hz(note - 24), 1.6, bar), at: time, gain: 0.45, pan: -0.5) }
        }
    }
    return finish(dry, size: 0.8, room: 0.5, damp: 0.5, wet: 0.2, loop: 32 * 0.24)
}

/// Struck crystal ringing on in a wide space, over a low hum, with a scatter of sparkle.
func glass() -> Mix {
    let length: Float = 11
    var dry = Mix(length), bed = Mix(length)
    let phrases: [[Float]] = [[88, 83, 92], [88, 83, 91], [88, 83, 95]]
    for (index, phrase) in phrases.enumerated() {
        for (step, note) in phrase.enumerated() {
            dry.add(struck(hz(note), 4, glassPartials, beat: 0.0015), at: Float(index) * 3 + Float(step) * 0.55,
                    gain: 0.6, pan: [-0.4, 0.4, 0][step])
        }
    }
    var random = Random(state: 11)
    for _ in 0..<14 {
        dry.add(struck(hz(random.range(100, 106).rounded()), 1.5, celesta), at: random.range(0.5, 9), gain: 0.06, pan: random.range(-0.9, 0.9))
    }
    bed.add(pad([40, 52], length, attack: 2) { _ in 500 }, at: 0, gain: 0.14)
    return finish(dry, size: 1.4, room: 0.9, damp: 0.2, wet: 0.45, bed: bed)
}

/// A clean digital beep that climbs a step as it repeats, bouncing between the ears.
func pulseTone() -> Mix {
    var dry = Mix(6.5)
    for group in 0..<4 {
        for beep in 0..<4 {
            let note: Float = group < 2 ? 81 : (beep.isMultiple(of: 2) ? 81 : 86)
            let freq = hz(note), seconds: Float = 0.09
            var phase: Float = 0, filter = Filter()
            let tone = (0..<frames(seconds)).map { i -> Float in
                let t = Float(i) / rate
                let shape = min(t / 0.003, 1) * min((seconds - t) / 0.006, 1)
                let square = filter.run(pulse(phase, freq / rate, duty: 0.5), cutoff: 3200).0
                phase = (phase + freq / rate).truncatingRemainder(dividingBy: 1)
                return (square * 0.6 + sin(twoPi * freq / 2 * t) * 0.5) * shape
            }
            dry.add(tone, at: Float(group) * 1.4 + Float(beep) * 0.15, gain: 0.8)
        }
    }
    dry.pingPong(0.15, feedback: 0.3, mix: 0.3)
    return finish(dry, size: 0.6, room: 0.45, damp: 0.5, wet: 0.15, loop: 4 * 1.4)
}

/// An upbeat chip tune: square lead, triangle bass and noise drums, with a bouncing echo.
func arcade() -> Mix {
    var dry = Mix(8)
    let lead: [Float] = [72, 76, 79, 84, 83, 79, 76, 79, 81, 77, 74, 77, 79, 74, 71, 74,
                         72, 76, 79, 84, 86, 84, 83, 81, 79, 76, 77, 74, 72, -1, 84, -1]
    let bass: [Float] = [48, 48, 53, 55, 48, 48, 53, 43]
    for (step, note) in lead.enumerated() where note > 0 {
        let freq = hz(note), seconds: Float = 0.19
        var phase: Float = 0
        let tone = (0..<frames(seconds)).map { i -> Float in
            let t = Float(i) / rate
            let bend = 1 + 0.004 * sin(twoPi * 6 * t) * min(t / 0.08, 1)
            phase = (phase + freq * bend / rate).truncatingRemainder(dividingBy: 1)
            return pulse(phase, freq / rate, duty: 0.25) * min((seconds - t) / 0.02, 1) * exp(-t * 2)
        }
        dry.add(tone, at: Float(step) * 0.2, gain: 0.32)
    }
    for (beat, note) in bass.enumerated() {
        let freq = hz(note)
        let tone = (0..<frames(0.75)).map { i -> Float in
            let t = Float(i) / rate, x = (freq * t).truncatingRemainder(dividingBy: 1)
            return (4 * abs(x - 0.5) - 1) * min((0.75 - t) / 0.03, 1)
        }
        dry.add(tone, at: Float(beat) * 0.8, gain: 0.45)
    }
    for step in 0..<64 {
        let snare = step % 8 == 4
        dry.add(click(snare ? 0.12 : 0.04, cutoff: snare ? 1800 : 8000, seed: UInt64(step + 40), decay: snare ? 30 : 120),
                at: Float(step) * 0.1, gain: snare ? 0.5 : (step.isMultiple(of: 2) ? 0.18 : 0.1), pan: snare ? 0 : 0.3)
    }
    dry.pingPong(0.3, feedback: 0.3, mix: 0.25)
    return finish(dry, size: 0.7, room: 0.5, damp: 0.5, wet: 0.1, loop: 32 * 0.2)
}

/// A peal of tower bells rung down the scale and back, then the tenor, carried on the wind.
func bellTower() -> Mix {
    let length: Float = 16
    var dry = Mix(length), bed = Mix(length)
    let rounds: [Float] = [67, 65, 64, 62, 60, 67, 64, 65, 60, 62, 64, 67, 62, 65, 60]
    for (step, note) in rounds.enumerated() {
        dry.add(struck(hz(note), 5, bellPartials, beat: 0.002), at: Float(step) * 0.6, gain: 0.5,
                pan: (note - 63.5) / 8)
        dry.add(click(0.03, cutoff: 1200, seed: UInt64(step + 90), decay: 120), at: Float(step) * 0.6, gain: 0.15)
    }
    for strike in 0..<2 {
        dry.add(struck(hz(43), 6, bellPartials, beat: 0.0015), at: 9.6 + Float(strike) * 2, gain: 0.7)
    }
    bed.add(noise(length, seed: 21, cutoff: { 380 + 140 * sin($0 * 0.7) }, level: { 0.25 * (0.6 + 0.4 * sin($0 * 0.45)) }, band: true),
            at: 0, pan: -0.5)
    bed.add(noise(length, seed: 22, cutoff: { 420 + 160 * sin($0 * 0.55 + 1) }, level: { 0.25 * (0.6 + 0.4 * sin($0 * 0.5 + 2)) }, band: true),
            at: 0, pan: 0.5)
    return finish(dry, size: 1.6, room: 0.92, damp: 0.3, wet: 0.5, bed: bed)
}

/// Soft electric piano chords over the sea, rising slowly from a murmur.
func drift() -> Mix {
    let length: Float = 17
    var dry = Mix(length), bed = Mix(length)
    let chords: [[Float]] = [[50, 57, 61, 64, 66], [47, 54, 57, 61, 62], [43, 50, 54, 57, 59], [45, 52, 54, 59, 61]]
    let melody: [Float] = [78, 76, 74, 81, 78, 76, 73, 74, 71, 74, 78, 79, 76, 73, 76, 81]
    for (index, chord) in chords.enumerated() {
        let time = Float(index) * 3.8, swell = 0.35 + 0.65 * Float(index) / 3
        for (voice, note) in chord.enumerated() {
            dry.add(electricPiano(hz(note), 4.5), at: time + Float(voice) * 0.04, gain: 0.22 * swell, pan: Float(voice) / 4 - 0.5)
        }
        for beat in 0..<4 {
            dry.add(electricPiano(hz(melody[index * 4 + beat]), 2.5), at: time + Float(beat) * 0.95, gain: 0.3 * swell,
                    pan: beat.isMultiple(of: 2) ? 0.3 : -0.3)
        }
    }
    for (seed, pan) in [(UInt64(31), Float(-0.6)), (32, 0.6)] {
        let offset = Float(seed) * 1.7
        bed.add(noise(length, seed: seed, cutoff: { 400 + 900 * pow(sin(($0 + offset) * 0.6) * 0.5 + 0.5, 2) },
                      level: { 0.35 * (0.25 + 0.75 * pow(sin(($0 + offset) * 0.6) * 0.5 + 0.5, 2)) }), at: 0, pan: pan)
    }
    return finish(dry, size: 1.2, room: 0.8, damp: 0.45, wet: 0.3, bed: bed)
}

/// A rising wail of two voices a fifth apart, echoing off buildings across the street.
func siren() -> Mix {
    let length: Float = 7
    var dry = Mix(length)
    for (ratio, gain, pan) in [(Float(1), Float(0.6), Float(-0.25)), (1.5, 0.3, 0.25)] {
        var phase: Float = 0, filter = Filter()
        // A little longer than the loop, fading at both ends, so the seam is a crossfade rather than a click.
        let wail = (0..<frames(6.05)).map { i -> Float in
            let t = Float(i) / rate, cycle = t.truncatingRemainder(dividingBy: 1.2) / 1.2
            let sweep = cycle < 0.8 ? pow(cycle / 0.8, 0.6) : 1 - (cycle - 0.8) / 0.2 * 0.9
            let freq = (520 + 780 * sweep) * ratio
            phase = (phase + freq / rate).truncatingRemainder(dividingBy: 1)
            let tremolo = 0.85 + 0.15 * sin(twoPi * 16 * t)
            return filter.run(saw(phase, freq / rate), cutoff: 2600).0 * tremolo * min(t / 0.05, 1) * min((6.05 - t) / 0.05, 1)
        }
        dry.add(wail, at: 0, gain: gain, pan: pan)
    }
    dry.pingPong(0.19, feedback: 0.25, mix: 0.3)
    return finish(dry, size: 0.9, room: 0.6, damp: 0.3, wet: 0.2, loop: 5 * 1.2)
}

let tones: [(String, () -> Mix)] = [
    ("daybreak", daybreak), ("marimba", marimba), ("glass", glass), ("pulse", pulseTone),
    ("arcade", arcade), ("bell-tower", bellTower), ("drift", drift), ("siren", siren),
]

let folder = URL(filePath: CommandLine.arguments[1])
for (name, make) in tones {
    let mix = make()
    let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(mix.left.count))!
    buffer.frameLength = buffer.frameCapacity
    for i in mix.left.indices {
        buffer.floatChannelData![0][i] = mix.left[i] * 0.89
        buffer.floatChannelData![1][i] = mix.right[i] * 0.89
    }
    let file = try AVAudioFile(
        forWriting: folder.appending(path: name + ".caf"),
        settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Double(rate), AVNumberOfChannelsKey: 2,
                   AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false])
    try file.write(from: buffer)
    print(name, String(format: "%.2fs", mix.seconds))
}
