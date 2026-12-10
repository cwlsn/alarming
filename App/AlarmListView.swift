import AlarmingCore
import SwiftUI

struct AlarmListView: View {
    /// Whether it is new is decided when the editor opens. Adding it, or a one-time alarm ringing
    /// and disappearing, must not turn the open editor into the other kind.
    private struct Editing: Identifiable {
        let alarm: AlarmDefinition
        let isNew: Bool
        var id: UUID { alarm.id }
    }

    let model: AlarmModel
    @State private var editing: Editing?
    @State private var errorMessage: String?
    @State private var savedCount = 0
    @Namespace private var zoom
    private static let addSource = "add"

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = max(context.date, .now)
            Group {
                if isEmpty {
                    EmptyAlarms(now: now) { entryBar(rimMinute: TimeText.minuteOfDay(now)) }
                } else {
                    list(now: now)
                }
            }
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            if !isEmpty { entryBar(rimMinute: nil).padding(.bottom, 12) }
        }
        .animation(.smooth(duration: 0.35), value: model.alarms)
        .sheet(item: $editing) { editing in
            AlarmEditorView(model: model, alarm: editing.alarm, isNew: editing.isNew) { savedCount += 1 } onError: { errorMessage = $0 }
                .navigationTransition(.zoom(sourceID: editing.isNew ? AnyHashable(Self.addSource) : AnyHashable(editing.id), in: zoom))
                .withoutAnimationsWhenUITesting()
        }
        .alert("Alarm not changed", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(errorMessage ?? "") }
        .sensoryFeedback(.success, trigger: savedCount)
    }

    private var isEmpty: Bool { model.alarms.isEmpty && !model.permissionDenied && !model.storageFailed }

    /// Pinned under the list, or the centerpiece of the empty screen, lit like the next alarm.
    private func entryBar(rimMinute: Int?) -> some View {
        QuickEntryBar(addSource: Self.addSource, zoom: zoom, rimMinute: rimMinute, create: create) {
            editing = Editing(alarm: blank(), isNew: true)
        }
    }

    private func list(now: Date) -> some View {
        let next = model.alarms.filter(\.isEnabled)
            .compactMap { alarm in alarm.nextOccurrence(after: now).map { (alarm.id, $0) } }
            .min { $0.1 < $1.1 }
        return List {
            if model.permissionDenied { permissionBanner }
            if model.storageFailed {
                Label("Your alarms could not be read. Alarms already set will still ring.", systemImage: "exclamationmark.triangle.fill")
                    .listRowBackground(Color.clear)
            }
            if !model.alarms.isEmpty { header(next?.1, now: now) }
            ForEach(model.alarms) { alarm in
                AlarmRow(alarm: alarm, now: now, isOn: binding(for: alarm)) { editing = Editing(alarm: alarm, isNew: false) }
                    .modifier(AlarmCard(alarm: alarm, isNext: alarm.id == next?.0))
                    .matchedTransitionSource(id: alarm.id, in: zoom) { $0.clipShape(AlarmCard.shape) }
                    // Outside the transition source, which clips to the card.
                    .background { if alarm.id == next?.0 { SkyRim(minute: alarm.hour * 60 + alarm.minute, shape: AlarmCard.shape, glows: true) } }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions { deleteButton(alarm) }
                    .contextMenu {
                        Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(alarm) }
                        deleteButton(alarm)
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Something under the glass cards for them to catch.
        .background { SkyBackdrop(minute: next.map { TimeText.minuteOfDay($0.1) } ?? TimeText.minuteOfDay(now)) }
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    private func header(_ next: Date?, now: Date) -> some View {
        AppHeader(next: next, now: now)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private func deleteButton(_ alarm: AlarmDefinition) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) { run { try await model.delete(alarm.id) } }
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Alarms are turned off", systemImage: "bell.slash.fill").font(.headline)
            Text("Allow Alarming to set alarms in Settings, or nothing will ring.").foregroundStyle(Color.quiet)
            Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                .buttonStyle(.plain)
                .fontWeight(.medium)
                .foregroundStyle(Color.accentText)
        }
        .padding(.vertical, 8)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func blank() -> AlarmDefinition {
        let now = Calendar.current.dateComponents([.hour, .minute], from: .now)
        return Services.newAlarms.apply(to: AlarmDefinition(hour: now.hour ?? 7, minute: now.minute ?? 0))
    }

    private func create(_ entry: QuickEntry.Result) async -> Bool {
        let alarm = Services.newAlarms.apply(to: entry.alarm)
        do {
            try await model.save(alarm)
            savedCount += 1
            return true
        } catch {
            errorMessage = ErrorText.message(for: error)
            return false
        }
    }

    private func duplicate(_ alarm: AlarmDefinition) {
        run {
            try await model.save(AlarmDefinition(
                hour: alarm.hour, minute: alarm.minute, days: alarm.days, label: alarm.label,
                tone: alarm.tone, snooze: alarm.snooze, isEnabled: alarm.isEnabled, isOneTime: alarm.isOneTime))
        }
    }

    private func binding(for alarm: AlarmDefinition) -> Binding<Bool> {
        Binding(
            get: { model.alarms.first { $0.id == alarm.id }?.isEnabled ?? false },
            set: { enabled in run { try await model.setEnabled(enabled, id: alarm.id) } })
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { errorMessage = ErrorText.message(for: error) }
        }
    }
}

/// The app's name beside how long until the next alarm.
private struct AppHeader: View {
    let next: Date?
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var markSize = 24

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            // The same size as the countdown: the name is there to be known, not to stand out.
            HStack(spacing: 6) {
                ClockMark(size: min(markSize, 48), knockout: true)
                Text("Alarming")
                    .font(.custom("ArbutusSlab-Regular", size: 19, relativeTo: .headline))
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            countdown
        }
    }

    private var countdown: some View {
        let text = next.map { TimeText.countdown(to: $0, now: now) } ?? "Off"
        return Label {
            Text(text)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: text)
        } icon: {
            Image(systemName: next == nil ? "bell.slash.fill" : "bell.fill")
                .foregroundStyle(next == nil ? Color.quiet : Color.accentText)
                .contentTransition(.symbolEffect(.replace))
        }
        .labelStyle(CountdownLabelStyle())
        .font(.headline)
        .foregroundStyle(next == nil ? Color.quiet : Color.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(next.map { TimeText.ringsIn($0, now: now) } ?? "No alarms on")
        .accessibilityIdentifier("countdown")
    }
}

/// A tighter icon gap than the default label.
private struct CountdownLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

/// Type a whole alarm in one line, or open the wheel.
private struct QuickEntryBar: View {
    let addSource: String
    let zoom: Namespace.ID
    /// Draws the sky rim of this minute around the field.
    let rimMinute: Int?
    let create: (QuickEntry.Result) async -> Bool
    let openWheel: () -> Void
    @State private var text = ""
    @State private var isSaving = false
    @FocusState private var focused: Bool

    private var entry: QuickEntry.Result? {
        QuickEntry.parse(text, now: .now, uses24Hour: TimeText.uses24Hour)
    }

    var body: some View {
        let entry = entry
        // Pinned to the bottom, the preview rises above the field. In the middle of the empty screen it hangs
        // below instead, as an overlay, so the field stays put while typing.
        let hangsBelow = rimMinute != nil
        VStack(spacing: 8) {
            if !text.isEmpty && !hangsBelow {
                previewCard(entry).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(spacing: 10) {
                TextField("7:30 weekdays gym", text: $text)
                    .focused($focused)
                    .submitLabel(.done)
                    .autocorrectionDisabled()
                    .onSubmit(submit)
                    .accessibilityLabel("Quick add")
                    .padding(.horizontal, 18)
                    .frame(minHeight: 50)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .background { if let rimMinute { SkyRim(minute: rimMinute, shape: Capsule(), glows: true) } }
                    .overlay { if let rimMinute { SkyRim(minute: rimMinute, shape: Capsule(), glows: false).allowsHitTesting(false) } }
                Button {
                    if entry == nil {
                        // Otherwise the field takes the focus back, and the keyboard returns, when the wheel closes.
                        focused = false
                        openWheel()
                    } else {
                        submit()
                    }
                } label: {
                    Image(systemName: entry == nil ? "plus" : "arrow.up")
                        .font(.system(size: 19, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(.white)
                        .frame(width: 50, height: 50)
                }
                .buttonStyle(SpringyButtonStyle())
                .glassEffect(.regular.tint(.accentFill).interactive(), in: .circle)
                .matchedTransitionSource(id: addSource, in: zoom)
                .accessibilityLabel(entry == nil ? "Add alarm" : "Create alarm")
                .disabled(isSaving)
            }
            if hangsBelow {
                // Takes no height, so the field stays where it is while the preview comes and goes beneath it.
                Color.clear.frame(height: 0).overlay(alignment: .top) {
                    if !text.isEmpty {
                        previewCard(entry)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: entry)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: text.isEmpty)
    }

    private func previewCard(_ entry: QuickEntry.Result?) -> some View {
        preview(entry)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    @ViewBuilder private func preview(_ entry: QuickEntry.Result?) -> some View {
        if let entry {
            let alarm = entry.alarm
            let next = alarm.nextOccurrence(after: .now) ?? .now
            VStack(alignment: .leading, spacing: 2) {
                Text("\(ClockText.string(next)) · \(alarm.displayLabel) · \(alarm.repeatSummary())")
                    .font(.subheadline.weight(.semibold))
                Text(TimeText.ringsIn(next, now: .now)).font(.footnote).foregroundStyle(Color.quiet)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("quick-preview")
        } else {
            Text("Add a time, like 7:30 or in 20m").font(.subheadline).foregroundStyle(Color.quiet)
        }
    }

    private func submit() {
        guard let entry, !isSaving else { return }
        isSaving = true
        Task {
            if await create(entry) {
                text = ""
                focused = false
            }
            isSaving = false
        }
    }
}

/// A soft sky fading down from the top of the screen. With nothing else on screen it reaches further, with more stars.
private struct SkyBackdrop: View {
    let minute: Int
    var isFull = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if colorScheme == .dark {
                LivingSky(minute: minute, starryNight: isFull).opacity(isFull ? 0.85 : 0.6)
            } else {
                // Night colors look gray on white, so light mode keeps a soft morning.
                LinearGradient(colors: [.dusk.opacity(0.22), .accentFill.opacity(0.12), .cyan.opacity(0.16)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: isFull ? 0.35 : 0),
                                     .init(color: .clear, location: isFull ? 0.95 : 0.5)],
                             startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
    }
}

/// The header, a word of welcome and the quick-add field, centered under a starry sky.
private struct EmptyAlarms<Entry: View>: View {
    let now: Date
    @ViewBuilder let entry: Entry

    var body: some View {
        ZStack {
            SkyBackdrop(minute: TimeText.minuteOfDay(now), isFull: true)
            ScrollView {
                VStack(spacing: 30) {
                    VStack(spacing: 8) {
                        Text("No alarms yet").font(.title2.weight(.semibold)).tracking(-0.4)
                        Text("Start typing, or press + to create").foregroundStyle(Color.quiet)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    entry
                }
                .padding(.vertical, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.center, for: .alignment)
            // Laid over the top rather than inset, so the middle stays centered on the screen.
            .overlay(alignment: .top) {
                AppHeader(next: nil, now: now)
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
            }
        }
    }
}

/// The pane of glass each alarm sits on, lit by its sky.
private struct AlarmCard: ViewModifier {
    static let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    let alarm: AlarmDefinition
    let isNext: Bool

    func body(content: Content) -> some View {
        content
            .padding(.leading, 16)
            .padding(.trailing, 18)
            .background { RowGlow(alarm: alarm, isNext: isNext).clipShape(Self.shape) }
            // Not interactive: that glass reacts to touches itself, on top of the switch inside the card.
            .glassEffect(.regular, in: Self.shape)
            .overlay { if isNext { SkyRim(minute: alarm.hour * 60 + alarm.minute, shape: AlarmCard.shape, glows: false).allowsHitTesting(false) } }
            .animation(.smooth(duration: 0.5), value: isNext)
            .contentShape(.contextMenuPreview, Self.shape)
    }
}

/// The next alarm's sky as a slowly turning rim, with its light spilling out around the card.
private struct SkyRim<Outline: InsettableShape>: View {
    let minute: Int
    var shape: Outline
    /// The soft light behind the card, or the sharp rim over it.
    let glows: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let sky = SkyPalette(minuteOfDay: minute)
        // Sky colors are dark enough for white text, so they are lifted to read as light.
        let colors = [sky.horizon, sky.middle, sky.top, sky.middle, sky.horizon].map { Color($0).mix(with: .white, by: 0.4) }
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || Services.isUITesting)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10) * 36
            let gradient = AngularGradient(colors: colors, center: .center, angle: .degrees(turn))
            if glows {
                shape.stroke(gradient, lineWidth: 12)
                    .blur(radius: 16)
                    .opacity(colorScheme == .dark ? 0.9 : 0.7)
            } else {
                shape.strokeBorder(gradient, lineWidth: 2)
            }
        }
        .transition(.opacity)
        .accessibilityHidden(true)
    }
}

/// A trace of the alarm's sky, spreading from the switch when it turns on.
private struct RowGlow: View {
    let alarm: AlarmDefinition
    let isNext: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let diameter = 2.2 * hypot(proxy.size.width, proxy.size.height)
            SkyGradient(minute: alarm.hour * 60 + alarm.minute)
                .opacity(isNext ? 0.16 : 0.06)
                .mask {
                    Circle()
                        .frame(width: diameter, height: diameter)
                        .scaleEffect(alarm.isEnabled || reduceMotion ? 1 : 0.001)
                        .position(x: proxy.size.width - 50, y: proxy.size.height / 2)
                }
                .opacity(alarm.isEnabled || !reduceMotion ? 1 : 0)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .smooth(duration: 0.55), value: alarm.isEnabled)
        .animation(.smooth, value: isNext)
    }
}

private struct AlarmRow: View {
    let alarm: AlarmDefinition
    let now: Date
    @Binding var isOn: Bool
    let edit: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var timeSize = 28

    private var next: Date { alarm.nextOccurrence(after: now) ?? now }
    private var snoozePolicy: SnoozePolicy { alarm.effectiveSnooze }
    private var wake: Date? { snoozePolicy.isEnabled ? snoozePolicy.projectedWake(from: next) : nil }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: edit) {
                HStack(spacing: 14) {
                    Capsule()
                        .fill(isOn ? AnyShapeStyle(bar) : AnyShapeStyle(Color.hairline))
                        .frame(width: 3)
                        .frame(maxHeight: 50)
                        .accessibilityHidden(true)
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(TimeText.display(next, size: min(timeSize, 60)))
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .contentTransition(.numericText())
                                .foregroundStyle(isOn ? Color.primary : Color.quiet)
                            subtitle
                                .font(.footnote)
                                .foregroundStyle(Color.quiet)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if snoozePolicy.isEnabled { snooze }
                    }
                }
                .padding(.vertical, 20)
                .contentShape(.rect)
            }
            .buttonStyle(SpringyButtonStyle(scale: 0.98))
            .accessibilityValue(snoozePolicy.summary)
            .accessibilityHint("Edits this alarm")
            .accessibilityIdentifier("alarm-row")
            Toggle("\(alarm.displayLabel) on", isOn: $isOn).labelsHidden().tint(.accentFill)
        }
        .animation(.smooth(duration: 0.35), value: isOn)
        .animation(.spring(duration: 0.5, bounce: 0.25), value: alarm)
        .sensoryFeedback(trigger: isOn) { _, on in on ? .impact(flexibility: .soft) : .impact(weight: .light) }
    }

    private var subtitle: Text {
        let text = "\(alarm.displayLabel) · \(alarm.repeatSummary())"
        return alarm.isOneTime ? Text("\(text) \(Image(decorative: "Poof"))") : Text(text)
    }

    private var bar: LinearGradient {
        let sky = SkyPalette(minuteOfDay: alarm.hour * 60 + alarm.minute)
        let colors = [Color(sky.middle), Color(sky.horizon)].map { $0.mix(with: .white, by: 0.3) }
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private var snooze: some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 8) {
            Text(wake.map { "Up by \(ClockText.string($0))" } ?? "No limit")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(isOn && wake != nil ? Color.accentText : Color.quiet)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            SnoozeLadder(intervals: snoozePolicy.intervals, height: 4,
                         style: isOn ? nil : AnyShapeStyle(Color.secondary.opacity(0.4)))
                .frame(width: 84)
        }
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
    }
}

enum ErrorText {
    static func message(for error: any Error) -> String {
        switch error {
        case AlarmModelError.permissionDenied: "Allow Alarming to set alarms in Settings, then try again."
        case AlarmModelError.storageUnavailable: "Your saved alarms could not be read. Unlock your iPhone and try again."
        default: isLimit(error)
            ? "iOS has reached its limit for alarms. Turn one off and try again."
            : "iOS could not set this alarm. Please try again."
        }
    }
}

import AlarmKit

private func isLimit(_ error: any Error) -> Bool {
    error as? AlarmManager.AlarmError == .maximumLimitReached
}
