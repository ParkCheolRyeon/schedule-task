import GadakCore
import SwiftUI

/// 말하듯 적으면 날짜, 시간, 프로젝트를 알아서 나눠 담는 입력칸.
struct QuickAddField: View {
    @Environment(AppModel.self) private var model
    var isLarge: Bool
    var onAdd: () -> Void
    @State private var text: String
    @State private var forcedKind: QuickEntry.Kind?
    @FocusState private var isFocused: Bool

    init(isLarge: Bool = false, text: String = "", onAdd: @escaping () -> Void = {}) {
        self.isLarge = isLarge
        self.onAdd = onAdd
        _text = State(initialValue: text)
    }

    private var entry: QuickEntry {
        var entry = QuickParser(calendar: model.calendar, now: model.now, projects: model.data.projects, defaultEventMinutes: model.preferences.eventMinutes).parse(text)
        if let forcedKind { entry.kind = forcedKind }
        return entry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: isLarge ? 16 : 12, weight: .bold)).foregroundStyle(Palette.accent)
                TextField("내일 오후 3시 주간회의 1시간 #프로젝트", text: $text, prompt: .hint("내일 오후 3시 주간회의 1시간 #프로젝트")).textFieldStyle(.plain).font(isLarge ? Fonts.suit(18, .medium) : TextStyle.body.font)
                    .focused($isFocused).onSubmit(add)
                    .accessibilityLabel("빠른 추가")
                if !text.isEmpty { Button("추가", action: add).buttonStyle(SolidButtonStyle(kind: .primary)).disabled(entry.title.isEmpty && entry.codes.isEmpty) }
            }
            if !text.trimmingCharacters(in: .whitespaces).isEmpty { preview(entry) }
        }
        .padding(.horizontal, 14).padding(.vertical, isLarge ? 16 : 9)
        .background(Palette.surface, in: .rect(cornerRadius: isLarge ? Radius.sheet : Radius.panel))
        .overlay { RoundedRectangle(cornerRadius: isLarge ? Radius.sheet : Radius.panel).strokeBorder(isFocused && !isLarge ? Palette.accent : Palette.line, lineWidth: isFocused && !isLarge ? 1.5 : 1) }
        .task { if isLarge { isFocused = true } }
    }

    private func preview(_ entry: QuickEntry) -> some View {
        FlowLayout(spacing: 6) {
            SegmentPicker(selection: Binding(get: { entry.kind }, set: { forcedKind = $0 }), options: [(.task, "할 일"), (.event, "일정")])
            if let start = entry.startAt {
                chip("clock", entry.kind == .event ? model.clock.range(start, entry.endAt ?? start, isAllDay: false) : "\(model.clock.moment(start))까지")
            } else if let day = entry.day {
                chip("calendar", entry.kind == .event ? "\(model.clock.day(day)) 종일" : "\(model.clock.day(day))까지")
            } else {
                chip("calendar", entry.kind == .event ? "오늘 종일" : "날짜 없음")
            }
            if let recurrence = entry.recurrence { chip("repeat", recurrence.frequency.label) }
            if let project = model.project(entry.projectID) { chip("circle.fill", project.name, project.dye.color) }
            if let owner = entry.ownerName { chip("person", "\(owner) 님에게 기다림") }
            if entry.priority != .none { chip("arrow.up", "우선순위 \(entry.priority.label)") }
            if entry.isImportant { chip("star.fill", "중요", Dye.chija.color) }
            ForEach(entry.codes, id: \.self) { chip("number", $0) }
            ForEach(entry.remindBefore, id: \.self) { chip("bell", model.clock.lead($0)) }
        }
    }

    private func chip(_ symbol: String, _ title: String, _ color: Color = Palette.faint) -> some View {
        Label(title, systemImage: symbol).labelStyle(TightLabelStyle(color: color)).padding(.horizontal, 8).frame(height: 24).background(Palette.sunken, in: .rect(cornerRadius: Radius.block))
    }

    private func add() {
        let entry = entry
        guard !entry.title.isEmpty || !entry.codes.isEmpty else { return }
        model.add(entry)
        text = ""
        forcedKind = nil
        onAdd()
    }
}

/// ⌘K. 이름, 코드, 내용으로 모든 것을 찾는다.
struct SearchPalette: View {
    @Environment(AppModel.self) private var model
    var close: () -> Void
    @State private var query: String
    @State private var highlighted = 0
    @FocusState private var isFocused: Bool

    init(query: String = "", close: @escaping () -> Void) {
        self.close = close
        _query = State(initialValue: query)
    }

    private struct Hit: Identifiable {
        var id: String
        var title: String
        var detail: String
        var symbol: String
        var tint: Color
        var rank: Int
        var open: () -> Void
    }

    var body: some View {
        let hits = self.hits
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.faint)
                TextField("스레드, 할 일, 일정, 파일, 코드 찾기", text: $query, prompt: .hint("스레드, 할 일, 일정, 파일, 코드 찾기")).accessibilityLabel("스레드, 할 일, 일정, 파일, 코드 찾기").textFieldStyle(.plain).font(Fonts.suit(18, .medium)).focused($isFocused)
                    .onSubmit { if hits.indices.contains(highlighted) { choose(hits[highlighted]) } }
                    .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(0, hits.count - 1)); return .handled }
                    .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
            }
            .padding(16)
            Rectangle().fill(Palette.line).frame(height: 1)
            if hits.isEmpty {
                Text(query.isEmpty ? "찾을 말을 적어 주세요" : "“\(query)”에 맞는 항목이 없습니다").style(.body, Palette.faint).frame(maxWidth: .infinity, minHeight: 90)
            } else {
                ScrollViewReader { scroller in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                                Button { choose(hit) } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: hit.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(hit.tint).frame(width: 18)
                                        Text(hit.title).style(.strong).lineLimit(1)
                                        Spacer(minLength: 8)
                                        Text(hit.detail).style(.small, Palette.faint).lineLimit(1)
                                    }
                                    .padding(.horizontal, 10).frame(height: 34)
                                    .background(index == highlighted ? Palette.selected : .clear, in: .rect(cornerRadius: Radius.block))
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain).id(hit.id)
                                .onHover { if $0 { highlighted = index } }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 380)
                    .onChange(of: highlighted) { if hits.indices.contains(highlighted) { scroller.scrollTo(hits[highlighted].id) } }
                }
            }
        }
        .background(Palette.surface, in: .rect(cornerRadius: Radius.sheet))
        .overlay { RoundedRectangle(cornerRadius: Radius.sheet).strokeBorder(Palette.line) }
        .task { isFocused = true }
        .onChange(of: query) { highlighted = 0 }
    }

    private func choose(_ hit: Hit) {
        close()
        hit.open()
    }

    private var hits: [Hit] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        /// 제목에 있으면 0, 내용에만 있으면 1, 없으면 nil.
        func rank(_ title: String, _ rest: String) -> Int? {
            let (title, all) = (title.lowercased(), (title + " " + rest).lowercased())
            guard words.allSatisfy({ all.contains($0) }) else { return nil }
            return words.allSatisfy { title.contains($0) } ? 0 : 1
        }
        var result: [Hit] = []
        for thread in model.data.threads {
            let body = (model.index.comments[.thread(thread.id)] ?? []).map(\.body).joined(separator: " ")
            if let rank = rank(thread.title + " " + thread.codes.joined(separator: " "), thread.summary + " " + body) {
                result.append(Hit(id: "t" + thread.id, title: thread.title, detail: (thread.codes + [thread.state.label]).joined(separator: ", "), symbol: "bubble.left.and.bubble.right", tint: model.project(thread.projectID).tint, rank: rank * 2 + (thread.state == .done ? 1 : 0)) { model.open(.thread(thread.id)) })
            }
        }
        for task in model.data.tasks {
            if let rank = rank(task.title + " " + task.codes.joined(separator: " "), task.notes + " " + task.ownerName) {
                result.append(Hit(id: "k" + task.id, title: task.title, detail: (task.codes + [model.clock.due(task) ?? task.status.label]).joined(separator: ", "), symbol: task.isDone ? "checkmark.square" : "square", tint: model.project(task.projectID).tint, rank: rank * 2 + (task.isDone ? 1 : 0)) { model.open(.task(task.id)) })
            }
        }
        for event in model.data.events {
            if let rank = rank(event.title, event.location + " " + event.notes) {
                result.append(Hit(id: "e" + event.id, title: event.title, detail: model.clock.range(event.startAt, event.endAt, isAllDay: event.isAllDay), symbol: "calendar", tint: model.project(event.projectID).tint, rank: rank * 2) { model.calendarDate = event.startAt; model.screen = .calendar })
            }
        }
        for file in model.data.files {
            if let rank = rank(file.name, file.sharedBy ?? "") {
                result.append(Hit(id: "f" + file.id, title: file.name, detail: file.isLocal ? "이 맥" : "슬랙", symbol: "doc", tint: model.project(file.projectID).tint, rank: rank * 2 + 1) { model.open(.file(file.id)) })
            }
        }
        return Array(result.sorted { ($0.rank, $0.title) < ($1.rank, $1.title) }.prefix(60))
    }
}
