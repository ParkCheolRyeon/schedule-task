import GadakCore
import SwiftUI

/// 답글과 메모를 시간순으로 한 실에 꿴 대화.
struct ConversationView: View {
    @Environment(AppModel.self) private var model
    var subject: Subject
    var tint: Color

    var body: some View {
        let comments = model.index.comments[subject] ?? []
        VStack(spacing: 0) {
            ForEach(comments) { comment in
                StrandRow(tint: tint, isFirst: comment.id == comments.first?.id, isLast: comment.id == comments.last?.id, knotCenter: 16) {
                    CommentKnot(comment: comment, tint: tint)
                } content: {
                    CommentBody(comment: comment).padding(.vertical, 7)
                }
            }
        }
    }
}

struct CommentKnot: View {
    var comment: Comment
    var tint: Color

    var body: some View {
        ZStack {
            Circle().fill(Palette.canvas).frame(width: 13, height: 13)
            if comment.needsMe {
                Circle().fill(Palette.signal).frame(width: 9, height: 9)
            } else if comment.origin == .memo {
                Image(systemName: "pencil").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.faint)
            } else {
                Circle().fill(comment.isMine ? tint : Palette.fainter).frame(width: 6, height: 6)
            }
        }
    }
}

struct CommentBody: View {
    @Environment(AppModel.self) private var model
    var comment: Comment
    var lineLimit: Int?
    var showsResolve = true
    @State private var isEditing = false
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(comment.origin == .memo ? "내 메모" : comment.isMine ? "나" : comment.authorName).style(.smallStrong)
                Text(model.clock.moment(comment.createdAt)).style(.small, Palette.fainter)
                Spacer(minLength: 0)
                if comment.needsMe, showsResolve {
                    Button("처리함") { model.resolve(comment) }
                        .buttonStyle(.plain).style(.smallStrong, Palette.accent)
                }
            }
            if isEditing {
                TextField("메모", text: $draft, prompt: .hint("메모"), axis: .vertical).accessibilityLabel("메모").fieldBox(isFocused: true)
                HStack {
                    Button("취소") { isEditing = false }.buttonStyle(SolidButtonStyle())
                    Button("저장") {
                        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty { model.change("메모 고치기") { $0.updateComment(comment.id) { $0.body = text } } }
                        isEditing = false
                    }
                    .buttonStyle(SolidButtonStyle(kind: .primary))
                }
            } else {
                Text(SlackText.styled(shownText)).style(.body).lineSpacing(3.5).lineLimit(lineLimit).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: lineLimit == nil).tint(Palette.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .contextMenu { CommentMenu(comment: comment) { draft = comment.body; isEditing = true } }
    }

    /// 몇 줄만 보여 줄 때는 빈 줄을 빼서 내용이 더 보이게 한다.
    private var shownText: String { lineLimit == nil ? comment.body : comment.body.replacing(/\n\s*\n/, with: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct CommentMenu: View {
    @Environment(AppModel.self) private var model
    var comment: Comment
    var edit: (() -> Void)?

    var body: some View {
        Button("할 일로 만들기") { model.makeTask(from: comment) }
        Button("글 복사") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(SlackText.plain(comment.body), forType: .string)
        }
        if comment.mentionsMe, !comment.isMine {
            Button(comment.resolvedAt == nil ? "처리함으로 표시" : "다시 처리할 글로 표시") {
                model.change("처리 표시") { $0.updateComment(comment.id) { $0.resolvedAt = $0.resolvedAt == nil ? .now : nil } }
            }
        }
        if comment.origin == .memo {
            Divider()
            if let edit { Button("고치기", action: edit) }
            Button("메모 삭제", role: .destructive) { model.change("메모 삭제") { data in data.comments.removeAll { $0.id == comment.id } } }
        }
    }
}

extension AppModel {
    /// 답글 하나를 내 할 일로 옮긴다. 글에 적힌 날짜와 코드도 가져온다.
    func makeTask(from comment: Comment) {
        let thread = comment.threadID.flatMap { index.threads[$0] }
        let parent = comment.taskID.flatMap { index.tasks[$0] }
        let text = SlackText.plain(comment.body)
        let phrase = DatePhrase(calendar: calendar, now: now)
        let day = phrase.days(in: text).last
        let time = day.flatMap { day in phrase.times(in: String(text[day.range.upperBound...])).first }
        let codes = WorkCode.find(in: text)
        let task = TaskItem(
            projectID: thread?.projectID ?? parent?.projectID, threadID: comment.threadID, title: ThreadEngine.title(from: text), notes: text,
            codes: codes.isEmpty ? thread?.codes ?? parent?.codes ?? [] : codes, ownerName: preferences.myName,
            dueAt: day.map { day in time.map { phrase.at($0, on: day.date) } ?? day.date }, dueHasTime: day != nil && time != nil)
        change("할 일로 만들기") { data in
            data.tasks.append(task)
            data.updateComment(comment.id) { if $0.needsMe { $0.resolvedAt = .now } }
        }
        show("할 일로 만들었습니다")
        select(.task(task.id))
    }

    func resolve(_ comment: Comment) { change("처리 표시") { $0.updateComment(comment.id) { $0.resolvedAt = .now } } }

    func addMemo(_ text: String, to subject: Subject) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        change("메모 추가") { $0.comments.append(Comment(subject: subject, authorName: preferences.myName, body: text)) }
    }
}

/// 메모와 슬랙 답글을 쓰는 칸. 기본은 나만 보는 메모이고, 슬랙으로 보내려면 직접 바꿔야 한다.
struct Composer: View {
    @Environment(AppModel.self) private var model
    var subject: Subject
    var thread: ThreadItem?
    @State private var text = ""
    @State private var goesToSlack = false
    @State private var isSending = false
    @FocusState private var isFocused: Bool

    private var placeholder: String { goesToSlack ? "슬랙 스레드에 답글 쓰기" : "메모 쓰기" }
    private var canReply: Bool { model.slack.isConnected && thread?.slackTS != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if canReply {
                SegmentPicker(selection: $goesToSlack, options: [(false, "나만 보는 메모"), (true, "슬랙 답글")])
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(placeholder, text: $text, prompt: .hint(placeholder), axis: .vertical).accessibilityLabel(placeholder)
                    .lineLimit(1...8).focused($isFocused).fieldBox(isFocused: isFocused).onSubmit(submit).disabled(isSending)
                Button(goesToSlack ? "보내기" : "추가", action: submit)
                    .buttonStyle(SolidButtonStyle(kind: .primary))
                    .disabled(isSending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .background(Palette.canvas)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
        .onChange(of: thread?.id) {
            text = ""
            goesToSlack = false
        }
    }

    private func submit() {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !isSending else { return }
        guard goesToSlack, canReply, let thread else {
            model.addMemo(message, to: subject)
            text = ""
            return
        }
        isSending = true
        Task {
            defer { isSending = false }
            do {
                try await model.sendReply(message, to: thread)
                text = ""
                model.show("슬랙에 답글을 보냈습니다")
            } catch {
                // 쓴 글은 지우지 않고 남겨 둔다.
                model.errorMessage = "답글을 보내지 못했습니다. \(error.localizedDescription)"
            }
        }
    }
}
