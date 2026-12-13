import AppKit
import PMailKit
import SwiftUI

/// Calendar: the sidebar with Create, a small month and the calendars, and the day, week, month or schedule.
struct CalendarScreen: View {
    let app: AppModel
    let session: AccountSession
    let model: CalendarViewModel

    var body: some View {
        ModuleFrame(app: app, title: model.title) {
            CalendarSidebar(app: app, model: model)
        } controls: {
            CalendarControls(model: model)
        } content: {
            VStack(spacing: 0) {
                if model.needsSignIn {
                    Banner(text: "\(session.account.email) needs to be signed in again.", symbol: "person.crop.circle.badge.exclamationmark",
                           actionTitle: "Sign In…") { app.sheet = .addAccount(session.account.kind) }
                } else if let error = model.error {
                    Banner(text: error, actionTitle: "Try Again") { model.start() }
                } else if model.isOffline || app.sync?.isOnline == false {
                    OfflineBanner()
                }
                let events = model.shownEvents(matching: app.searchText)
                Group {
                    switch model.mode {
                    case .day, .week: TimeGridView(app: app, model: model, days: model.visibleDays, events: withQuickDraft(events))
                    case .month: MonthGridView(app: app, model: model, events: withQuickDraft(events))
                    case .schedule: ScheduleView(app: app, model: model, events: events, searching: !app.searchText.isEmpty)
                    }
                }
                // The quick editor beside the event it's making or changing, the calendar in reach around it.
                .overlayPreferenceValue(QuickDraftPlace.self) { anchor in
                    GeometryReader { proxy in
                        QuickEditorLayer(app: app, model: model, block: anchor.map { proxy[$0] }, area: proxy.size)
                    }
                }
            }
        }
        .alert("Discard unsaved changes?", isPresented: Binding(get: { model.asksToDiscardQuickDraft },
                                                                set: { if !$0 { model.asksToDiscardQuickDraft = false } })) {
            Button("Cancel", role: .cancel) { model.keepQuickDraft() }
            Button("Discard", role: .destructive) { model.discardQuickDraft() }
        }
        // A repeating event dragged somewhere new: that time, or every time where the calendar can move them all.
        .confirmationDialog(model.pendingMove.map { "Move “\($0.event.shownTitle)”?" } ?? "",
                            isPresented: Binding(get: { model.pendingMove != nil }, set: { if !$0 { model.pendingMove = nil } }),
                            titleVisibility: .visible, presenting: model.pendingMove) { pending in
            Button("This Event") { model.move(pending.event, start: pending.start, end: pending.end, scope: .thisEvent) }
            if model.features.movesWholeSeries {
                Button("All Events") { model.move(pending.event, start: pending.start, end: pending.end, scope: .allEvents) }
            }
            Button("Cancel", role: .cancel) { model.pendingMove = nil }
        } message: { _ in
            Text(model.features.movesWholeSeries ? "It repeats: move just this one, or every time it happens?"
                                                 : "It repeats: just this one moves, since this calendar keeps the others’ own times.")
        }
    }

    /// The events with the quick editor's own in place of the one it's changing (or beside the rest, for a new one).
    private func withQuickDraft(_ events: [CalendarEvent]) -> [CalendarEvent] {
        guard let draft = model.quickDraft else { return events }
        return events.filter { $0.key != draft.original?.key } + [draft.preview]
    }
}

/// Today, the arrows and the view picker: frosted pills in the header on the backdrop, after the dates showing.
private struct CalendarControls: View {
    let model: CalendarViewModel
    @State private var modeMenu = PopUpMenu()

    var body: some View {
        let unit = model.mode == .month ? "month" : model.mode == .day ? "day" : "week"
        HStack(spacing: 8) {
            Button { model.goToday() } label: { Text("Today").frame(maxHeight: .infinity) }
                .help(model.formatting.eventTime(start: model.today(), end: model.today(), isAllDay: true))
            HStack(spacing: 6) {
                arrow("chevron.left", help: "Previous \(unit)") { model.step(-1) }
                arrow("chevron.right", help: "Next \(unit)") { model.step(1) }
            }
            Button { showModeMenu() } label: {
                HStack(spacing: 6) {
                    Text(model.mode.title)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .frame(maxHeight: .infinity)
            }
            .background(MenuAnchor(menu: modeMenu))
            .help("Day (D), Week (W), Month (M) or Schedule (A)")
            // Room kept for it, so the buttons don't move as the dates load.
            ZStack {
                if model.isLoading { ProgressView().controlSize(.small) }
            }
            .frame(width: 18)
        }
        .buttonStyle(PillButtonStyle(compact: true))
        // Every pill as tall as the tallest.
        .fixedSize()
    }

    private func arrow(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).frame(width: 12).frame(maxHeight: .infinity)
        }
        .help(help)
        .accessibilityLabel(help)
    }

    private func showModeMenu() {
        modeMenu.show(CalendarViewModel.Mode.allCases.map { mode in
            PopUpMenu.Item(title: mode.title, isChecked: model.mode == mode, key: mode.key) { model.mode = mode }
        })
    }
}

/// Create, a small month to jump around with, and the calendars and task lists to show, on the dark sidebar panel.
private struct CalendarSidebar: View {
    let app: AppModel
    let model: CalendarViewModel
    @State private var createMenu = PopUpMenu()
    @State private var subscribeMenu = PopUpMenu()

    var body: some View {
        let expanded = app.isSidebarExpanded
        VStack(alignment: .leading, spacing: 0) {
            // An event, task, out of office or focus time.
            BigActionButton(title: "Create", symbol: "plus", collapsed: !expanded, isMenu: true) { showCreateMenu() }
            .background(MenuAnchor(menu: createMenu))
            #if DEBUG
            // `-PMCreateMenu YES` opens the menu.
            .onAppear {
                if UserDefaults.standard.bool(forKey: "PMCreateMenu") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showCreateMenu() } }
            }
            #endif
            .padding(.leading, 8)
            .padding(.bottom, 16)
            .help("Create an event (C), task, out of office or focus time")
            if expanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        MiniMonth(model: model)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 14)
                        if !model.myCalendars.isEmpty || !model.shownOtherAccounts.isEmpty { myCalendarsSection }
                        if !model.taskLists.isEmpty || model.tasksProblem != nil { taskSection }
                        otherCalendarsSection
                    }
                }
                .scrollIndicators(.never)
            }
            Spacer(minLength: 0)
        }
        .frame(width: expanded ? 256 : 80, alignment: .leading)
    }

    private func showCreateMenu() {
        createMenu.show(model.newTypes.map { type in PopUpMenu.Item(title: type.name, symbol: type.symbol) { create(type) } })
    }

    private func create(_ type: EventType) {
        if let draft = model.newDraft(type: type) { app.sheet = .eventEditor(draft) }
    }

    /// The task lists, and that the tasks couldn't be loaded if they couldn't (an account added before PMail showed
    /// tasks hasn't allowed them yet).
    private var taskSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.taskLists.isEmpty {
                SidebarHeading(title: "Tasks")
            } else {
                calendarSection("Tasks", model.taskLists).padding(.bottom, model.tasksProblem == nil ? 0 : -6)
            }
            if let problem = model.tasksProblem {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tasks couldn’t be loaded: \(problem)")
                        .font(.pm(11.5))
                        .foregroundStyle(Theme.onBackdropSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Sign In Again…") { app.sheet = .addAccount(model.account.kind) }
                        .buttonStyle(PillButtonStyle(compact: true))
                        .help("If this account was added before PMail showed tasks, sign in again to allow them.")
                }
                .padding(.leading, 20)
                .padding(.trailing, 16)
                .padding(.bottom, 14)
            }
        }
    }

    /// Calendars the account follows, with + to subscribe to another: someone's, or one from a web address.
    private var otherCalendarsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                SidebarHeading(title: "Other calendars")
                Spacer()
                IconButton(symbol: "plus", help: "Subscribe to a calendar, or import events", size: 26, iconSize: 12) { showSubscribeMenu() }
                    .background(MenuAnchor(menu: subscribeMenu))
                    .padding(.trailing, 14)
            }
            ForEach(model.otherCalendars) { calendar in
                CalendarRow(app: app, model: model, calendar: calendar)
                    .contextMenu {
                        if calendar.canUnsubscribe == true {
                            Button("Unsubscribe from “\(calendar.name)”") { model.unsubscribe(calendar) }
                        }
                    }
            }
        }
        .padding(.bottom, 14)
    }

    private func showSubscribeMenu() {
        var items: [PopUpMenu.Item] = []
        if model.canSubscribeToPeople {
            items.append(PopUpMenu.Item(title: "Subscribe to Calendar…", symbol: "person.crop.circle.badge.plus") {
                app.sheet = .subscribeToCalendar(.person)
            })
        }
        items.append(PopUpMenu.Item(title: "From URL…", symbol: "link") { app.sheet = .subscribeToCalendar(.address) })
        // Events from a file go into one of the account's own calendars.
        if !model.importTargets.isEmpty {
            items.append(PopUpMenu.Item(title: "Import…", symbol: "square.and.arrow.down") {
                if let file = ImportedEvents.choose(app: app) { app.sheet = .importEvents(file) }
            })
        }
        subscribeMenu.show(items)
    }

    /// The account's own calendars, then, with every account's calendars showing, each other account's under its address
    /// (shown here, changed only there).
    private var myCalendarsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeading(title: "My calendars")
            ForEach(model.myCalendars) { calendar in
                CalendarRow(app: app, model: model, calendar: calendar)
            }
            ForEach(model.shownOtherAccounts) { other in
                Text(other.account.email)
                    .font(.pm(11.5))
                    .foregroundStyle(Theme.onBackdropSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.leading, 20)
                    .padding(.trailing, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 2)
                    .help("\(other.account.email)’s calendars. Switch to that account to change their events.")
                ForEach(other.calendars) { calendar in
                    CalendarRow(app: app, model: model, calendar: calendar)
                }
            }
        }
        .padding(.bottom, 14)
    }

    private func calendarSection(_ title: String, _ calendars: [CalendarInfo]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeading(title: title)
            ForEach(calendars) { calendar in
                CalendarRow(app: app, model: model, calendar: calendar)
            }
        }
        .padding(.bottom, 14)
    }
}

/// A list's name in the sidebar, quieter than what's in it.
private struct SidebarHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.pm(12.5, .semibold))
            .foregroundStyle(Theme.onBackdropSecondary)
            .padding(.leading, 20)
            .padding(.vertical, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A calendar in the sidebar: its box to show or hide it, and, while pointed at, ⋯ for showing just it, its settings
/// and its color.
private struct CalendarRow: View {
    let app: AppModel
    let model: CalendarViewModel
    let calendar: CalendarInfo
    @State private var hovering = false
    @State private var showsMenu = false

    var body: some View {
        ZStack(alignment: .trailing) {
            CalendarToggleRow(name: calendar.name, color: model.color(for: calendar), isOn: model.isVisible(calendar)) {
                model.toggle(calendar)
            }
            if hovering || showsMenu {
                IconButton(symbol: "ellipsis", help: "Options for “\(calendar.name)”", size: 26, iconSize: 12) { showsMenu = true }
                    .padding(.trailing, 12)
                    .popover(isPresented: $showsMenu, arrowEdge: .trailing) {
                        CalendarRowMenu(app: app, model: model, calendar: calendar) { showsMenu = false }
                    }
            }
        }
        .onHover { hovering = $0 }
        #if DEBUG
        // `-PMCalendarMenu Family` opens that calendar's ⋯ menu.
        .onAppear {
            if UserDefaults.standard.string(forKey: "PMCalendarMenu") == calendar.name {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showsMenu = true }
            }
        }
        #endif
    }
}

private struct CalendarToggleRow: View {
    let name: String
    let color: Color
    let isOn: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button(action: toggle) {
            HStack(spacing: 12) {
                CalendarTick(color: color, isOn: isOn)
                Text(name).font(.pm(13.5)).foregroundStyle(Theme.onBackdrop).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 12)
            // Clear of ⋯, which shows over the row's end.
            .padding(.trailing, 34)
            .frame(height: 32)
            .background(shape.fill(.white.opacity(hovering ? 0.1 : 0)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .onHover { hovering = $0 }
        .accessibilityLabel(name)
        .accessibilityValue(isOn ? "shown" : "hidden")
    }
}

/// A calendar's box, in its color: filled and ticked while the calendar shows. A light rim keeps a box in a dark or a
/// red calendar's color clear of the dark panel (3:1 or better).
private struct CalendarTick: View {
    let color: Color
    let isOn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        ZStack {
            shape.fill(isOn ? color : .clear)
            shape.inset(by: 1).strokeBorder(color, lineWidth: 2)
            shape.strokeBorder(.white.opacity(0.6), lineWidth: 1)
            if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white) }
        }
        .frame(width: 18, height: 18)
    }
}

private extension Theme {
    /// The small month's days from the months either side: 5.2:1 or better on the calendar's backdrop, and more on the
    /// darker sidebar panel over it.
    static let otherMonthDay = Color.white.opacity(0.7)
}

/// The small month in the sidebar: click a day to go to it. Today is a white circle, as the day showing is a frosted
/// one.
struct MiniMonth: View {
    let model: CalendarViewModel

    var body: some View {
        let weeks = model.grid.monthWeeks(of: model.miniMonth)
        let symbols = model.calendar.veryShortStandaloneWeekdaySymbols
        let first = model.calendar.firstWeekday - 1
        VStack(spacing: 2) {
            HStack {
                Text(monthTitle).font(.pm(13.5, .semibold)).foregroundStyle(Theme.onBackdrop)
                Spacer()
                IconButton(symbol: "chevron.left", help: "Previous month", size: 26, iconSize: 11) { shift(-1) }
                IconButton(symbol: "chevron.right", help: "Next month", size: 26, iconSize: 11) { shift(1) }
            }
            .padding(.leading, 8)
            .padding(.bottom, 4)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    Text(symbols[(index + first) % 7]).font(.pm(10.5, .medium)).foregroundStyle(Theme.onBackdropSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { day in
                        MiniDay(day: day, model: model)
                    }
                }
            }
        }
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMMy")
        return formatter.string(from: model.miniMonth)
    }

    private func shift(_ months: Int) {
        if let date = model.calendar.date(byAdding: .month, value: months, to: model.miniMonth) { model.miniMonth = date }
    }
}

private struct MiniDay: View {
    let day: Date
    let model: CalendarViewModel
    @State private var hovering = false

    var body: some View {
        let isToday = model.isToday(day)
        let isSelected = model.calendar.isDate(day, inSameDayAs: model.anchor) && !isToday
        let inMonth = model.grid.isSameMonth(day, model.miniMonth)
        Button { model.go(to: day) } label: {
            Text("\(model.calendar.component(.day, from: day))")
                .font(.pm(10.5, isToday ? .bold : .regular))
                // Today's number in PMail's blue on white (5.9:1); the rest white on the panel, and on the frosted
                // circle of the day showing (5.7:1 or better).
                .foregroundStyle(isToday ? Theme.pawPrint : (inMonth ? Theme.onBackdrop : Theme.otherMonthDay))
                .frame(width: 26, height: 26)
                .background(Circle().fill(isToday ? .white : .white.opacity(isSelected ? 0.2 : hovering ? 0.1 : 0)))
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(model.formatting.eventTime(start: day, end: day, isAllDay: true))
        .accessibilityAddTraits(model.calendar.isDate(day, inSameDayAs: model.anchor) ? .isSelected : [])
    }
}

// MARK: Day and week

/// The day or week view: a column per day, all-day events across the top, and timed events placed by the hour. An
/// event can be dragged to another time and day in the view, landing on a quarter hour.
struct TimeGridView: View {
    let app: AppModel
    let model: CalendarViewModel
    let days: [Date]
    let events: [CalendarEvent]
    private let hourHeight: CGFloat = 48
    private let gutter: CGFloat = 64
    /// The hours' own space, which dragging measures in.
    static let space = "timeGrid"
    @State private var drag: TimeDrag?
    @State private var scroller = EdgeScroller()

    var body: some View {
        let allDay = events.filter { $0.isAllDay || $0.end.timeIntervalSince($0.start) >= 86_400 }
        let timed = events.filter { !$0.isAllDay && $0.end.timeIntervalSince($0.start) < 86_400 }
        VStack(spacing: 0) {
            dayHeaders
            AllDayStrip(app: app, model: model, days: days, events: allDay, gutter: gutter)
            Divider().overlay(Theme.divider)
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 0) {
                        hourLabels
                        GeometryReader { geometry in
                            let columnWidth = geometry.size.width / CGFloat(max(days.count, 1))
                            ZStack(alignment: .topLeading) {
                                ForEach(0..<24, id: \.self) { hour in
                                    Rectangle().fill(Theme.divider).frame(height: 1).offset(y: CGFloat(hour) * hourHeight)
                                }
                                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                                    DayColumn(app: app, model: model, day: day, events: model.events(on: day, from: timed), hourHeight: hourHeight,
                                              draggedKey: drag?.event.key,
                                              onDrag: { event, value in dragChanged(event, value, columnWidth: columnWidth) },
                                              onDrop: dragEnded)
                                        .frame(width: columnWidth, height: hourHeight * 24)
                                        .offset(x: CGFloat(index) * columnWidth)
                                    Rectangle().fill(Theme.divider).frame(width: 1, height: hourHeight * 24).offset(x: CGFloat(index) * columnWidth)
                                }
                                if let drag { dropPreview(drag, columnWidth: columnWidth) }
                            }
                            .coordinateSpace(.named(Self.space))
                        }
                        .frame(height: hourHeight * 24)
                    }
                    .background(ScrollViewFinder { scroller.scrollView = $0 })
                    .overlay(alignment: .topLeading) {
                        // Invisible marks to scroll to.
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { hour in Color.clear.frame(height: hourHeight).id("hour-\(hour)") }
                        }
                        .allowsHitTesting(false)
                    }
                }
                .onAppear {
                    let hour = days.contains(where: model.isToday) ? max(0, model.calendar.component(.hour, from: model.today()) - 2) : 7
                    proxy.scrollTo("hour-\(min(hour, 16))", anchor: .top)
                }
            }
        }
        .onDisappear {
            drag = nil
            scroller.stop()
            model.dragEnded()
        }
    }

    // MARK: Dragging

    /// Follows the pointer while an event is dragged. The first move notes where in the event it was grabbed, and
    /// starts scrolling the hours when it nears their edge.
    private func dragChanged(_ event: CalendarEvent, _ value: DragGesture.Value, columnWidth: CGFloat) {
        if drag?.event.key != event.key {
            let grabbed = time(at: value.startLocation, columnWidth: columnWidth)
            drag = TimeDrag(event: event, grab: grabbed.timeIntervalSince(event.start), pointer: value.location, start: event.start)
            model.dragStarted()
            scroller.start { moved in
                // The hours moved under a pointer that stayed put.
                guard var current = drag else { return }
                current.pointer.y += moved
                drag = place(current, columnWidth: columnWidth)
            }
        }
        guard var current = drag else { return }
        current.pointer = value.location
        drag = place(current, columnWidth: columnWidth)
    }

    /// Lets go of a dragged event: it moves where it was shown landing (a repeating one asks first).
    private func dragEnded() {
        guard let finished = drag else { return }
        drag = nil
        scroller.stop()
        model.dragEnded()
        model.drop(finished.event, start: finished.start, end: finished.end)
    }

    /// Where a dragged event would land: in the day under the pointer, starting on the quarter hour nearest to where the
    /// pointer's place in it takes it, and starting within that day.
    private func place(_ drag: TimeDrag, columnWidth: CGFloat) -> TimeDrag {
        var drag = drag
        drag.day = column(at: drag.pointer.x, width: columnWidth)
        let dayStart = model.calendar.startOfDay(for: days[drag.day])
        let quarter: TimeInterval = 15 * 60
        let wanted = TimeInterval(drag.pointer.y / hourHeight * 3_600) - drag.grab
        drag.start = dayStart.addingTimeInterval(min(max((wanted / quarter).rounded() * quarter, 0), 24 * 3_600 - quarter))
        return drag
    }

    /// The time at a point in the hours.
    private func time(at point: CGPoint, columnWidth: CGFloat) -> Date {
        model.calendar.startOfDay(for: days[column(at: point.x, width: columnWidth)])
            .addingTimeInterval(TimeInterval(point.y / hourHeight * 3_600))
    }

    /// The day column under a point, or the nearest: an event lands only on a day the view shows.
    private func column(at x: CGFloat, width: CGFloat) -> Int {
        min(max(Int(floor(x / max(width, 1))), 0), days.count - 1)
    }

    /// The dragged event where it would land, with its new time.
    private func dropPreview(_ drag: TimeDrag, columnWidth: CGFloat) -> some View {
        let top = CGFloat(drag.start.timeIntervalSince(model.calendar.startOfDay(for: days[drag.day])) / 3_600) * hourHeight
        let height = max(CGFloat(drag.length / 3_600) * hourHeight, 20)
        return EventBlockFace(model: model, event: drag.event, start: drag.start, end: drag.end, height: height)
            .frame(width: max(columnWidth - 12, 20), height: max(height - 2, 18))
            .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
            .offset(x: CGFloat(drag.day) * columnWidth + 1, y: top + 1)
            .allowsHitTesting(false)
    }

    private var dayHeaders: some View {
        HStack(spacing: 0) {
            Text(timeZoneLabel).font(.pm(10)).foregroundStyle(Theme.textTertiary).frame(width: gutter, alignment: .bottomTrailing)
                .padding(.trailing, 8).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 4)
            ForEach(days, id: \.self) { day in
                let isToday = model.isToday(day)
                VStack(spacing: 2) {
                    Text(weekday(day)).font(.pm(11, .medium)).foregroundStyle(isToday ? Theme.accent : Theme.textSecondary)
                    Button {
                        model.go(to: day)
                        model.mode = .day
                    } label: {
                        Text("\(model.calendar.component(.day, from: day))")
                            .font(.system(size: 24, design: .rounded))
                            .foregroundStyle(isToday ? Theme.onAccent : Theme.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(isToday ? Theme.accent : .clear))
                    }
                    .buttonStyle(.plain)
                    .help("Show this day")
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 76)
        .padding(.trailing, 14)
    }

    private var hourLabels: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(hour == 0 ? "" : hourText(hour))
                    .font(.pm(10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: gutter - 10, height: hourHeight, alignment: .topTrailing)
                    .offset(y: -7)
            }
        }
        .frame(width: gutter, alignment: .trailing)
    }

    private func hourText(_ hour: Int) -> String {
        let date = model.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: model.anchor) ?? model.anchor
        let text = model.formatting.shortTime(date)
        return text.hasSuffix("am") || text.hasSuffix("pm") ? String(text.dropLast(2)) + " " + text.suffix(2).uppercased() : text
    }

    private func weekday(_ day: Date) -> String {
        let symbols = model.calendar.shortStandaloneWeekdaySymbols
        return symbols[model.calendar.component(.weekday, from: day) - 1].uppercased()
    }

    private var timeZoneLabel: String {
        let seconds = model.calendar.timeZone.secondsFromGMT(for: model.anchor)
        let hours = seconds / 3600, minutes = abs(seconds / 60) % 60
        return String(format: "GMT%@%02d%@", hours < 0 ? "-" : "+", abs(hours), minutes == 0 ? "" : String(format: ":%02d", minutes))
    }
}

/// One day's column of timed events, with the red line for now on today. Clicking an empty slot starts an event there
/// in the quick editor, or moves the one it has there; dragging an event is the view's to follow.
private struct DayColumn: View {
    let app: AppModel
    let model: CalendarViewModel
    let day: Date
    let events: [CalendarEvent]
    let hourHeight: CGFloat
    /// The event being dragged, shown faint where it was.
    var draggedKey: String?
    var onDrag: (CalendarEvent, DragGesture.Value) -> Void = { _, _ in }
    var onDrop: () -> Void = {}

    var body: some View {
        GeometryReader { geometry in
            // The quick editor's event is drawn over the rest, which keep their places.
            let others = events.filter { $0.id != EventDraft.previewID }
            // By key: the same meeting in two calendars (yours, and that of someone you follow) shows side by side.
            let placements = EventLayout.layout(others.map { ($0.key, max($0.start, startOfDay), min($0.end, endOfDay)) })
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { location in clicked(at: location.y) }
                ForEach(others, id: \.key) { event in
                    let placement = placements[event.key] ?? EventLayout.Placement(column: 0, columns: 1, span: 1)
                    let top = y(for: max(event.start, startOfDay))
                    let bottom = y(for: min(event.end, endOfDay))
                    let width = (geometry.size.width - 10) / CGFloat(placement.columns)
                    EventBlock(app: app, model: model, event: event, height: max(bottom - top, 20),
                               onDrag: model.canMove(event) ? { onDrag(event, $0) } : nil, onDrop: onDrop)
                        .opacity(event.key == draggedKey ? 0.35 : 1)
                        .frame(width: max(width * CGFloat(placement.span) - 2, 20), height: max(bottom - top - 2, 18))
                        .offset(x: width * CGFloat(placement.column) + 1, y: top + 1)
                }
                if let draft = events.first(where: { $0.id == EventDraft.previewID }) {
                    draftBlock(draft, width: geometry.size.width)
                }
                if model.isToday(day) {
                    let nowY = y(for: model.today())
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Theme.now).frame(height: 2)
                        Circle().fill(Theme.now).frame(width: 12, height: 12).offset(x: -6)
                    }
                    .offset(y: nowY - 1)
                    .allowsHitTesting(false)
                }
            }
        }
    }

    private var startOfDay: Date { model.calendar.startOfDay(for: day) }
    private var endOfDay: Date { model.calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay }

    private func y(for date: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(startOfDay) / 3600) * hourHeight
    }

    /// A click on an empty slot: the half hour it's in.
    private func clicked(at y: CGFloat) {
        let minutes = Int((y / hourHeight * 60 / 30).rounded(.down)) * 30
        guard let start = model.calendar.date(byAdding: .minute, value: minutes, to: startOfDay) else { return }
        model.clicked(.time(start))
    }

    /// The quick editor's event: across the column, over the others, in its calendar's color.
    private func draftBlock(_ event: CalendarEvent, width: CGFloat) -> some View {
        let top = y(for: max(event.start, startOfDay))
        let bottom = y(for: min(event.end, endOfDay))
        return EventBlockFace(model: model, event: event, start: event.start, end: event.end, height: max(bottom - top, 20))
            .frame(width: max(width - 8, 20), height: max(bottom - top - 2, 18))
            .contentShape(Rectangle())
            // A click on it isn't a click on the time under it.
            .onTapGesture {}
            .modifier(QuickDraftMark(isDraft: true))
            .offset(x: 2, y: top + 1)
            .accessibilityLabel("\(eventTitleString(event)), \(model.formatting.eventTime(start: event.start, end: event.end, isAllDay: false))")
    }
}

/// A timed event in the day or week view: its color, title and time. Click for its details, or drag it somewhere else.
private struct EventBlock: View {
    let app: AppModel
    let model: CalendarViewModel
    let event: CalendarEvent
    let height: CGFloat
    /// Following a drag of it, for an event that can move.
    var onDrag: ((DragGesture.Value) -> Void)?
    var onDrop: () -> Void = {}

    var body: some View {
        Button { model.select(event) } label: {
            EventBlockFace(model: model, event: event, start: event.start, end: event.end, height: height)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(TimeGridView.space))
            .onChanged { onDrag?($0) }
            .onEnded { _ in onDrop() }, including: onDrag == nil ? .subviews : .all)
        .popover(isPresented: model.detailsBinding(for: event), arrowEdge: .trailing) {
            EventDetailsView(app: app, model: model, event: event)
        }
        .accessibilityLabel("\(event.type == .event ? "" : event.type.name + ": ")\(event.title), \(model.formatting.eventTime(start: event.start, end: event.end, isAllDay: false))\(AnswerLook(event).spoken)")
    }
}

/// How a timed event looks in the day or week view, at a time (its own, or where it's being dragged): its color,
/// title, time and place, as the height fits.
private struct EventBlockFace: View {
    let model: CalendarViewModel
    let event: CalendarEvent
    let start: Date
    let end: Date
    let height: CGFloat

    var body: some View {
        let color = model.color(for: event)
        let look = AnswerLook(event)
        VStack(alignment: .leading, spacing: 1) {
            if height < 34 {
                (eventTitle(event).fontWeight(.semibold) + Text(", " + model.formatting.shortTime(start)))
                    .font(.pm(11))
                    .strikethrough(look.isStruckThrough)
                    .lineLimit(1)
            } else {
                eventTitle(event).font(.pm(11.5, .semibold)).lineLimit(height < 60 ? 1 : 2)
                    .strikethrough(look.isStruckThrough)
                Text(model.formatting.eventTime(start: start, end: end, isAllDay: false))
                    .font(.pm(10.5))
                    .strikethrough(look.isStruckThrough)
                    .lineLimit(1)
                if height > 70, let location = event.location, !location.isEmpty {
                    Text(location).font(.pm(10.5)).strikethrough(look.isStruckThrough).lineLimit(1)
                }
            }
        }
        .foregroundStyle(look.textColor(on: color))
        .padding(.horizontal, 6)
        .padding(.vertical, height < 34 ? 2 : 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // A faint color sits on the page's own, so the hour lines don't run through the words.
        .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(look.fillOpacity)))
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(look == .pending ? color : Theme.surface, lineWidth: look == .pending ? 1.5 : 0.75))
        .contentShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// All-day and multi-day events across the top of the day or week view, as bars over the days they cover. A bar can
/// be dragged to other days in the view.
private struct AllDayStrip: View {
    let app: AppModel
    let model: CalendarViewModel
    let days: [Date]
    let events: [CalendarEvent]
    let gutter: CGFloat
    static let space = "allDayStrip"
    @State private var drag: DayDrag?

    var body: some View {
        let rows = layoutRows()
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter)
            GeometryReader { geometry in
                let width = geometry.size.width / CGFloat(max(days.count, 1))
                ZStack(alignment: .topLeading) {
                    ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                        Color.clear
                            .contentShape(Rectangle())
                            .frame(width: width, height: geometry.size.height)
                            .offset(x: CGFloat(index) * width)
                            .onTapGesture { model.clicked(.allDay(day)) }
                    }
                    ForEach(rows, id: \.event.key) { row in
                        AllDayBar(app: app, model: model, event: row.event)
                            .opacity(drag?.event.key == row.event.key ? 0.35 : 1)
                            .frame(width: CGFloat(row.span) * width - 4, height: 22)
                            .modifier(QuickDraftMark(isDraft: row.event.id == EventDraft.previewID))
                            .offset(x: CGFloat(row.first) * width + 2, y: CGFloat(row.row) * 24 + 2)
                            .simultaneousGesture(dayDrag(of: row.event, width: width), including: model.canMove(row.event) ? .all : .subviews)
                    }
                    // Where the dragged bar would land.
                    if let drag, let row = rows.first(where: { $0.event.key == drag.event.key }) {
                        AllDayBar(app: app, model: model, event: row.event, isPreview: true)
                            .frame(width: CGFloat(row.span) * width - 4, height: 22)
                            .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                            .offset(x: CGFloat(row.first + drag.shift(in: model.calendar)) * width + 2, y: CGFloat(row.row) * 24 + 2)
                            .allowsHitTesting(false)
                    }
                }
                .coordinateSpace(.named(Self.space))
            }
            .clipped()
        }
        .frame(height: max(CGFloat(rows.map(\.row).max().map { $0 + 1 } ?? 0) * 24 + 6, 12))
        .padding(.trailing, 14)
    }

    private struct Row {
        let event: CalendarEvent
        let first: Int
        let span: Int
        let row: Int
    }

    /// Dragging a bar: it follows the day under the pointer, and moves by as many days when let go.
    private func dayDrag(of event: CalendarEvent, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                let over = day(at: value.location.x, width: width)
                if drag?.event.key != event.key {
                    drag = DayDrag(event: event, from: day(at: value.startLocation.x, width: width), to: over, pointer: value.location)
                    model.dragStarted()
                }
                drag?.to = over
                drag?.pointer = value.location
            }
            .onEnded { _ in
                guard let finished = drag else { return }
                drag = nil
                model.dragEnded()
                let moved = finished.moved(in: model.calendar)
                model.drop(finished.event, start: moved.start, end: moved.end)
            }
    }

    /// The day under a point, or the nearest the view shows.
    private func day(at x: CGFloat, width: CGFloat) -> Date {
        days[min(max(Int(floor(x / max(width, 1))), 0), days.count - 1)]
    }

    /// Which day each bar starts on, how many days it covers, and which row it takes so bars don't overlap.
    private func layoutRows() -> [Row] {
        var rows: [Row] = []
        var taken: [[Bool]] = []
        let calendar = model.calendar
        for event in events.sorted(by: { ($0.start, $1.end) < ($1.start, $0.end) }) {
            guard let first = days.firstIndex(where: { day in
                let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                return event.start < end && event.end > day
            }) else { continue }
            let last = days.lastIndex(where: { day in
                let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                return event.start < end && event.end > day
            }) ?? first
            var row = 0
            while row < taken.count, taken[row][first...last].contains(true) { row += 1 }
            if row == taken.count { taken.append(Array(repeating: false, count: days.count)) }
            for index in first...last { taken[row][index] = true }
            rows.append(Row(event: event, first: first, span: last - first + 1, row: row))
        }
        return rows
    }
}

/// An all-day event as a colored bar; a task with its check circle, struck through once it's done.
struct AllDayBar: View {
    let app: AppModel
    let model: CalendarViewModel
    let event: CalendarEvent
    /// A copy showing where a dragged bar would land, with nothing on it to click.
    var isPreview = false

    var body: some View {
        let color = model.color(for: event)
        let look = event.isTask ? AnswerLook.solid : AnswerLook(event)
        HStack(spacing: 0) {
            if event.isTask {
                TaskCheck(model: model, task: event, size: 12)
                    .padding(.leading, 6)
            }
            Button { model.select(event) } label: {
                eventTitle(event)
                    .font(.pm(11.5, .medium))
                    .strikethrough((event.isTask && event.isCompleted) || look.isStruckThrough)
                    .foregroundStyle(look.textColor(on: color))
                    .lineLimit(1)
                    .padding(.leading, event.isTask ? 5 : 8)
                    .padding(.trailing, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(RoundedRectangle(cornerRadius: 4).fill(color.opacity(event.isTask && event.isCompleted ? 0.55 : look.fillOpacity)))
        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(look == .pending ? color : .clear, lineWidth: 1.5))
        .allowsHitTesting(!isPreview)
        .popover(isPresented: isPreview ? .constant(false) : model.detailsBinding(for: event), arrowEdge: .bottom) {
            EventDetailsView(app: app, model: model, event: event)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: Month

/// The month view: whole weeks, each day with as many events as fit and "N more" for the rest. An event can be dragged
/// to another day in the view, keeping its time.
struct MonthGridView: View {
    let app: AppModel
    let model: CalendarViewModel
    let events: [CalendarEvent]
    static let space = "monthGrid"
    @State private var drag: DayDrag?

    var body: some View {
        let weeks = model.grid.monthWeeks(of: model.anchor)
        let symbols = model.calendar.shortStandaloneWeekdaySymbols
        let first = model.calendar.firstWeekday - 1
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    Text(symbols[(index + first) % 7].uppercased())
                        .font(.pm(11, .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 28)
            GeometryReader { geometry in
                let rowHeight = geometry.size.height / CGFloat(max(weeks.count, 1))
                let columnWidth = geometry.size.width / 7
                let cells = Cells(weeks: weeks, rowHeight: rowHeight, columnWidth: columnWidth)
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        ForEach(weeks, id: \.first) { week in
                            HStack(spacing: 0) {
                                ForEach(week, id: \.self) { day in
                                    MonthDay(app: app, model: model, day: day, events: model.events(on: day, from: events), height: rowHeight,
                                             draggedKey: drag?.event.key,
                                             onDrag: { event, value in dragChanged(event, value, cells: cells) },
                                             onDrop: dragEnded)
                                        .frame(maxWidth: .infinity)
                                        .overlay(alignment: .leading) { Rectangle().fill(Theme.divider).frame(width: 1) }
                                }
                            }
                            .frame(height: rowHeight)
                            .overlay(alignment: .top) { Rectangle().fill(Theme.divider).frame(height: 1) }
                        }
                    }
                    if let drag, let cell = cells.position(of: drag.to) { dropPreview(drag, cell: cell, cells: cells) }
                }
                .coordinateSpace(.named(Self.space))
            }
        }
    }

    /// The days' places in the grid.
    private struct Cells {
        let weeks: [[Date]]
        let rowHeight: CGFloat
        let columnWidth: CGFloat

        /// The day under a point, or the nearest: an event lands only on a day the view shows.
        func day(at point: CGPoint) -> Date? {
            guard !weeks.isEmpty else { return nil }
            let row = min(max(Int(floor(point.y / max(rowHeight, 1))), 0), weeks.count - 1)
            let week = weeks[row]
            guard !week.isEmpty else { return nil }
            return week[min(max(Int(floor(point.x / max(columnWidth, 1))), 0), week.count - 1)]
        }

        func position(of day: Date) -> (row: Int, column: Int)? {
            for (row, week) in weeks.enumerated() {
                if let column = week.firstIndex(of: day) { return (row, column) }
            }
            return nil
        }
    }

    private func dragChanged(_ event: CalendarEvent, _ value: DragGesture.Value, cells: Cells) {
        guard let over = cells.day(at: value.location) else { return }
        if drag?.event.key != event.key {
            drag = DayDrag(event: event, from: cells.day(at: value.startLocation) ?? over, to: over, pointer: value.location)
            model.dragStarted()
        }
        drag?.to = over
        drag?.pointer = value.location
    }

    /// Lets go of a dragged event: it moves by as many days as it was dragged (a repeating one asks first).
    private func dragEnded() {
        guard let finished = drag else { return }
        drag = nil
        model.dragEnded()
        let moved = finished.moved(in: model.calendar)
        model.drop(finished.event, start: moved.start, end: moved.end)
    }

    /// The day a dragged event would land on, outlined, and the event under the pointer.
    @ViewBuilder
    private func dropPreview(_ drag: DayDrag, cell: (row: Int, column: Int), cells: Cells) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Theme.accent.opacity(0.08))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.accent, lineWidth: 2))
            .frame(width: max(cells.columnWidth - 4, 0), height: max(cells.rowHeight - 4, 0))
            .offset(x: CGFloat(cell.column) * cells.columnWidth + 2, y: CGFloat(cell.row) * cells.rowHeight + 2)
            .allowsHitTesting(false)
        MonthEventChip(app: app, model: model, event: drag.event, isPreview: true)
            .frame(width: max(cells.columnWidth - 8, 40))
            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.surfaceRaised))
            .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
            .position(x: drag.pointer.x, y: drag.pointer.y)
            .allowsHitTesting(false)
    }
}

private struct MonthDay: View {
    let app: AppModel
    let model: CalendarViewModel
    let day: Date
    let events: [CalendarEvent]
    let height: CGFloat
    /// The event being dragged, shown faint where it was.
    var draggedKey: String?
    var onDrag: (CalendarEvent, DragGesture.Value) -> Void = { _, _ in }
    var onDrop: () -> Void = {}
    @State private var showsAll = false

    var body: some View {
        let isToday = model.isToday(day)
        let inMonth = model.grid.isSameMonth(day, model.anchor)
        let fits = max(0, Int((height - 34) / 22))
        // The quick editor's event first, so it's never under "N more".
        let events = events.filter { $0.id == EventDraft.previewID } + events.filter { $0.id != EventDraft.previewID }
        let shown = events.count > fits ? Array(events.prefix(max(0, fits - 1))) : events
        VStack(spacing: 2) {
            Button {
                model.go(to: day)
                model.mode = .day
            } label: {
                Text(dayNumber)
                    .font(.pm(12, isToday ? .semibold : .medium))
                    .foregroundStyle(isToday ? Theme.onAccent : (inMonth ? Theme.textPrimary : Theme.textTertiary))
                    .padding(.horizontal, dayNumber.count > 2 ? 6 : 0)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(Capsule().fill(isToday ? Theme.accent : .clear))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            ForEach(shown, id: \.key) { event in
                MonthEventChip(app: app, model: model, event: event, onDrag: model.canMove(event) ? { onDrag(event, $0) } : nil, onDrop: onDrop)
                    .opacity(event.key == draggedKey ? 0.35 : 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(event.id == EventDraft.previewID ? Theme.surfaceRaised : .clear))
                    .modifier(QuickDraftMark(isDraft: event.id == EventDraft.previewID))
            }
            if events.count > shown.count {
                Button("\(events.count - shown.count) more") { showsAll = true }
                    .buttonStyle(.plain)
                    .font(.pm(11.5, .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 8)
                    .popover(isPresented: $showsAll) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.formatting.eventTime(start: day, end: day, isAllDay: true)).font(.pm(13, .medium)).padding(.bottom, 4)
                            ForEach(events, id: \.key) { event in MonthEventChip(app: app, model: model, event: event) }
                        }
                        .padding(14)
                        .frame(width: 260)
                        .background(Theme.surfaceRaised)
                    }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(height: height)
        .contentShape(Rectangle())
        .onTapGesture { model.clicked(.day(day)) }
    }

    private var dayNumber: String {
        let number = model.calendar.component(.day, from: day)
        guard number == 1 else { return "\(number)" }
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: day)
    }
}

/// An event in the month view: a bar for all-day events, a dot, time and title for the rest. One that can move can be
/// dragged to another day.
private struct MonthEventChip: View {
    let app: AppModel
    let model: CalendarViewModel
    let event: CalendarEvent
    /// Following a drag of it, for an event that can move.
    var onDrag: ((DragGesture.Value) -> Void)?
    var onDrop: () -> Void = {}
    /// A copy following the pointer while it's dragged, with nothing on it to click.
    var isPreview = false
    @State private var hovering = false

    var body: some View {
        chip
            .simultaneousGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(MonthGridView.space))
                .onChanged { onDrag?($0) }
                .onEnded { _ in onDrop() }, including: onDrag == nil ? .subviews : .all)
    }

    @ViewBuilder private var chip: some View {
        if event.isAllDay {
            AllDayBar(app: app, model: model, event: event, isPreview: isPreview).frame(height: 20)
        } else {
            Button { model.select(event) } label: {
                let look = AnswerLook(event)
                HStack(spacing: 5) {
                    AnswerDot(look: look, color: model.color(for: event), size: 8)
                    Text(model.formatting.shortTime(event.start)).font(.pm(11.5)).foregroundStyle(Theme.textSecondary)
                        .strikethrough(look.isStruckThrough)
                    eventTitle(event).font(.pm(11.5, .medium))
                        .foregroundStyle(look.isStruckThrough ? Theme.textSecondary : Theme.textPrimary)
                        .strikethrough(look.isStruckThrough)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .frame(height: 20)
                .background(RoundedRectangle(cornerRadius: 4).fill(hovering ? Theme.hover : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .allowsHitTesting(!isPreview)
            .popover(isPresented: isPreview ? .constant(false) : model.detailsBinding(for: event), arrowEdge: .trailing) {
                EventDetailsView(app: app, model: model, event: event)
            }
        }
    }
}

// MARK: Schedule

/// The schedule: the next thirty days' events as a list, a day at a time (or everything the search finds).
struct ScheduleView: View {
    let app: AppModel
    let model: CalendarViewModel
    let events: [CalendarEvent]
    let searching: Bool

    var body: some View {
        let days = scheduleDays
        if days.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: searching ? "magnifyingglass" : "calendar").font(.system(size: 36, weight: .light)).foregroundStyle(Theme.textTertiary)
                Text(searching ? "No events matched your search." : "Nothing planned for the next 30 days.").font(.pm(14)).foregroundStyle(Theme.textSecondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(days, id: \.day) { entry in
                        HStack(alignment: .top, spacing: 0) {
                            let isToday = model.isToday(entry.day)
                            HStack(spacing: 10) {
                                Text("\(model.calendar.component(.day, from: entry.day))")
                                    .font(.system(size: 22, design: .rounded))
                                    .foregroundStyle(isToday ? Theme.onAccent : Theme.textPrimary)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(isToday ? Theme.accent : .clear))
                                Text(dayLabel(entry.day)).font(.pm(11, .medium)).foregroundStyle(isToday ? Theme.accent : Theme.textSecondary)
                            }
                            .frame(width: 150, alignment: .leading)
                            .padding(.top, 6)
                            VStack(spacing: 0) {
                                ForEach(entry.events, id: \.key) { event in ScheduleRow(app: app, model: model, event: event) }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 6)
                        Divider().overlay(Theme.divider)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }

    private var scheduleDays: [(day: Date, events: [CalendarEvent])] {
        let source = searching ? events : events.filter { $0.end > model.anchor && $0.start < model.visibleInterval.end }
        var days: [Date: [CalendarEvent]] = [:]
        for event in source {
            let day = model.calendar.startOfDay(for: max(event.start, searching ? event.start : model.anchor))
            days[day, default: []].append(event)
        }
        return days.keys.sorted().map { day in
            (day, days[day]!.sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) })
        }
    }

    private func dayLabel(_ day: Date) -> String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(searching ? "MMMyEEE" : "MMMEEE")
        return formatter.string(from: day).uppercased()
    }
}

private struct ScheduleRow: View {
    let app: AppModel
    let model: CalendarViewModel
    let event: CalendarEvent
    @State private var hovering = false

    var body: some View {
        // A task's check circle is its own button, beside the one that shows the details.
        HStack(spacing: 0) {
            if event.isTask {
                TaskCheck(model: model, task: event, size: 13, color: model.color(for: event))
                    .frame(width: 11)
                    .padding(.leading, 10)
            }
            Button { model.selectedEventKey = event.key } label: {
                let look = event.isTask ? AnswerLook.solid : AnswerLook(event)
                HStack(spacing: 14) {
                    if !event.isTask {
                        AnswerDot(look: look, color: model.color(for: event), size: 11)
                    }
                    Text(event.isTask ? "Task" : event.isAllDay ? "All day" : model.formatting.eventTime(start: event.start, end: event.end, isAllDay: false))
                        .font(.pm(13))
                        .foregroundStyle(Theme.textSecondary)
                        .strikethrough(look.isStruckThrough)
                        .frame(width: 170, alignment: .leading)
                    eventTitle(event).font(.pm(13.5, .medium))
                        .foregroundStyle((event.isTask && event.isCompleted) || look.isStruckThrough ? Theme.textSecondary : Theme.textPrimary)
                        .strikethrough((event.isTask && event.isCompleted) || look.isStruckThrough)
                        .lineLimit(1)
                    if let conference = event.conference {
                        Image(systemName: conference.kind == .faceTime ? "video.fill" : "video").font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                }
                .padding(.leading, event.isTask ? 14 : 10)
                .padding(.trailing, 10)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(hovering ? Theme.hover : .clear))
        .onHover { hovering = $0 }
        .popover(isPresented: model.detailsBinding(for: event), arrowEdge: .leading) {
            EventDetailsView(app: app, model: model, event: event)
        }
    }
}

extension CalendarViewModel {
    /// Whether an event's details popover is showing, as a binding for `.popover`.
    func detailsBinding(for event: CalendarEvent) -> Binding<Bool> {
        Binding(get: { [weak self] in self?.selectedEventKey == event.key },
                set: { [weak self] showing in if !showing, self?.selectedEventKey == event.key { self?.selectedEventKey = nil } })
    }
}
