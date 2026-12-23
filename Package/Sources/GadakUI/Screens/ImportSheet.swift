import GadakCore
import SwiftUI

/// 긴 공지 글을 붙여 넣으면 담당자별 할 일로 나눈다. 넣기 전에 고르고 고칠 수 있다.
struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    var close: () -> Void
    @State private var text: String
    @State private var candidates: [MessageImporter.Candidate] = []
    @State private var chosen: Set<String> = []
    @State private var projectID: RecordID?
    @State private var showsOthers = true
    @FocusState private var isFocused: Bool

    init(text: String = "", close: @escaping () -> Void) {
        self.close = close
        _text = State(initialValue: text)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("공지 글에서 할 일 가져오기").style(.title)
                    Text("담당자, 날짜, 코드를 읽어 할 일로 나눕니다. 글은 이 맥에서만 처리합니다.").style(.small, Palette.faint)
                }
                Spacer()
                IconButton(name: "닫기", symbol: "xmark", action: close)
            }
            .padding(18)
            HStack(spacing: 0) {
                TextEditor(text: $text).focused($isFocused).accessibilityLabel("공지 글").font(TextStyle.body.font).scrollContentBackground(.hidden).padding(12)
                    .background(Palette.sunken, in: .rect(cornerRadius: Radius.panel))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("슬랙 글을 복사해 여기에 붙여 넣으세요.\n\n@홍길동 님\n• 12/28(월): 안내 페이지 교체 R-09\n• 12/30(수) 17:00까지: 문구 검수").style(.body, Palette.fainter).lineSpacing(4)
                                .padding(.horizontal, 17).padding(.vertical, 12).allowsHitTesting(false)
                        }
                    }
                    .frame(width: 330).padding(.leading, 14)
                results.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 12) {
                ProjectMenu(selection: projectID) { projectID = $0 }
                if candidates.contains(where: { !$0.isMine }) { Toggle("다른 사람 몫도 보기", isOn: $showsOthers).font(TextStyle.body.font) }
                Spacer()
                Button("취소", action: close).buttonStyle(SolidButtonStyle()).keyboardShortcut(.cancelAction)
                Button("할 일 \(chosen.count)개 추가", action: add).buttonStyle(SolidButtonStyle(kind: .primary)).disabled(chosen.isEmpty).keyboardShortcut(.return, modifiers: .command)
            }
            .padding(14)
        }
        .background(Palette.canvas, in: .rect(cornerRadius: Radius.sheet))
        .clipShape(.rect(cornerRadius: Radius.sheet))
        .onAppear {
            projectID = defaultProject
            if !text.isEmpty { parse() }
        }
        // 열자마자 붙여 넣을 수 있게 한다.
        .task { isFocused = true }
        .onChange(of: text, parse)
    }

    /// 보고 있던 프로젝트나 스레드의 프로젝트를 미리 고른다.
    private var defaultProject: RecordID? {
        if case .project(let id) = model.screen { return id }
        if case .thread(let id) = model.selection { return model.index.threads[id]?.projectID }
        return nil
    }

    @ViewBuilder private var results: some View {
        let shown = candidates.filter { $0.isMine || showsOthers }
        if shown.isEmpty {
            EmptyState(
                text.isEmpty ? "붙여 넣으면 여기에 나타납니다" : "할 일로 볼 만한 줄이 없습니다", symbol: "text.badge.checkmark",
                message: text.isEmpty
                    ? (model.preferences.myName.isEmpty ? "설정에서 내 이름을 적어 두면 내 몫만 먼저 골라 드립니다." : "‘\(model.preferences.myName)’ 님 몫을 먼저 골라 드립니다.")
                    : "줄 앞에 •나 -가 있는 목록이나 날짜가 적힌 줄을 할 일로 읽습니다.")
        } else {
            ScrollView {
                VStack(spacing: 0) { ForEach(shown) { row($0) } }.padding(.horizontal, 8).padding(.vertical, 10)
            }
        }
    }

    private func row(_ candidate: MessageImporter.Candidate) -> some View {
        let isOn = chosen.contains(candidate.id)
        let isKnown = existing(candidate) != nil
        return HStack(alignment: .top, spacing: 10) {
            CheckBox(isOn: isOn, tint: Palette.accent) { toggle(candidate) }.padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(candidate.title).style(.strong).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 7) {
                    Text(candidate.isMine ? "나" : candidate.ownerName.isEmpty ? "담당자 없음" : candidate.ownerName).style(.smallStrong, candidate.isMine ? Palette.accent : Palette.faint)
                    if let due = candidate.dueAt { Text(candidate.dueHasTime ? model.clock.moment(due) : model.clock.day(due)).style(.small, Palette.faint).monospacedDigit() }
                    ForEach(candidate.codes, id: \.self) { Text($0).style(.tiny, Palette.faint) }
                    if isKnown { Text("이미 있음, 마감만 맞춤").style(.small, Palette.fainter) }
                    if candidate.isDone { Text("완료된 일").style(.small, Palette.fainter) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8).contentShape(.rect).modifier(HoverFill())
        .onTapGesture { toggle(candidate) }
    }

    private func toggle(_ candidate: MessageImporter.Candidate) { if chosen.remove(candidate.id) == nil { chosen.insert(candidate.id) } }

    private func parse() {
        candidates = MessageImporter(calendar: model.calendar, now: model.now, myName: model.preferences.myName).candidates(in: text)
        chosen = Set(candidates.filter { $0.isMine && !$0.isDone }.map(\.id))
    }

    /// 같은 공지를 다시 붙여 넣어도 할 일이 두 번 생기지 않게 한다.
    private func existing(_ candidate: MessageImporter.Candidate) -> TaskItem? {
        model.data.tasks.first { $0.title == candidate.title && Set($0.codes) == Set(candidate.codes) && $0.projectID == projectID }
    }

    private func add() {
        let picked = candidates.filter { chosen.contains($0.id) }
        var added = 0
        model.change("공지 글에서 가져오기") { data in
            for candidate in picked {
                if let known = existing(candidate) {
                    data.updateTask(known.id, reason: "공지 글에서 바뀜") {
                        $0.dueAt = candidate.dueAt
                        $0.dueHasTime = candidate.dueHasTime
                    }
                    continue
                }
                added += 1
                data.tasks.append(
                    TaskItem(
                        projectID: projectID, title: candidate.title, notes: candidate.notes, codes: candidate.codes,
                        status: candidate.isDone ? .done : candidate.isMine ? .todo : .waiting,
                        ownerName: candidate.isMine ? model.preferences.myName : candidate.ownerName, isMine: candidate.isMine, dueAt: candidate.dueAt,
                        dueHasTime: candidate.dueHasTime))
            }
        }
        close()
        model.show("할 일 \(added)개를 추가했습니다" + (picked.count > added ? ". \(picked.count - added)개는 마감만 맞췄습니다" : ""))
    }
}
