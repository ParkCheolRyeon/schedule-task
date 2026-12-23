import GadakCore
import SwiftUI

/// 여러 스레드에 흩어진 답글과 메모를 한 줄기로 모은다.
struct CommentsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var scope = Scope.forMe
    @State private var query = ""

    enum Scope { case forMe, replies, memos }
    private static let limit = 200

    var body: some View {
        let comments = self.comments
        VStack(spacing: 0) {
            ScreenHeader(title: "댓글", subtitle: "나를 불렀는데 아직 처리하지 않은 글 \(model.commentsForMe.count)개") {
                TextField("내용으로 찾기", text: $query, prompt: .hint("내용으로 찾기")).accessibilityLabel("내용으로 찾기").fieldBox().frame(width: 180)
                SegmentPicker(selection: $scope, options: [(.forMe, "나를 부른 글"), (.replies, "모든 답글"), (.memos, "내 메모")])
            }
            if comments.isEmpty {
                EmptyState(emptyTitle, symbol: "text.bubble", message: emptyMessage)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(comments.prefix(Self.limit)) { CommentRow(comment: $0) }
                        if comments.count > Self.limit { Text("최근 \(Self.limit)개만 보입니다. 검색어로 좁혀 보세요.").style(.small, Palette.fainter).padding(10) }
                    }
                    .padding(.horizontal, 14).padding(.bottom, 28)
                    .frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var comments: [Comment] {
        let base: [Comment] = switch scope {
        case .forMe: model.commentsForMe
        case .replies: model.data.comments.filter { $0.origin == .slack && !$0.isMine }.sorted { $0.createdAt > $1.createdAt }
        case .memos: model.data.comments.filter { $0.origin == .memo }.sorted { $0.createdAt > $1.createdAt }
        }
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? base : base.filter { $0.body.localizedStandardContains(query) || $0.authorName.localizedStandardContains(query) }
    }

    private var emptyTitle: String {
        if !query.isEmpty { return "맞는 글이 없습니다" }
        return switch scope { case .forMe: "모두 처리했습니다"; case .replies: "아직 답글이 없습니다"; case .memos: "아직 메모가 없습니다" }
    }

    private var emptyMessage: String {
        switch scope {
        case .forMe: "스레드에서 나를 부른 글이 오면 여기에 남아 있다가, 답하거나 처리하면 사라집니다."
        case .replies: "슬랙을 연결하면 스레드에 달린 답글이 모입니다."
        case .memos: "스레드나 할 일의 상세 화면 아래에서 메모를 남길 수 있습니다."
        }
    }
}

private struct CommentRow: View {
    @Environment(AppModel.self) private var model
    var comment: Comment

    var body: some View {
        let thread = comment.threadID.flatMap { model.index.threads[$0] }
        let task = comment.taskID.flatMap { model.index.tasks[$0] }
        let project = model.project(thread?.projectID ?? task?.projectID)
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if let thread { model.select(.thread(thread.id)) } else if let task { model.select(.task(task.id)) }
            } label: {
                HStack(spacing: 6) {
                    ProjectDot(project: project)
                    Text(thread?.title ?? task?.title ?? "일정").style(.small, Palette.faint).lineLimit(1)
                    ForEach((thread?.codes ?? task?.codes ?? []).prefix(2), id: \.self) { Text($0).style(.tiny, Palette.fainter) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            CommentBody(comment: comment, lineLimit: 6, showsResolve: false)
            if comment.needsMe {
                HStack(spacing: 14) {
                    Button("처리함") { withAnimation(.snappy(duration: 0.25)) { model.resolve(comment) } }
                    Button("스레드 열기") { if let thread { model.select(.thread(thread.id)) } }
                    Button("할 일로 만들기") { model.makeTask(from: comment) }
                    if let url = thread?.permalink.flatMap(URL.init) { Link("슬랙에서 답하기", destination: url) }
                }
                .buttonStyle(.plain).style(.smallStrong, Palette.accent)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1).padding(.horizontal, 10) }
    }
}
