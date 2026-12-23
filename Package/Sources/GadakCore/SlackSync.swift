import Foundation

/// 채널 하나에서 받아 온 내용. 받는 동안 사용자가 앱을 계속 쓸 수 있게, 다 받은 뒤 한 번에 합친다.
public struct ChannelSnapshot: Equatable, Sendable {
    public struct Conversation: Equatable, Sendable {
        /// 원글이 맨 앞.
        public var messages: [SlackMessage]
        public init(messages: [SlackMessage]) { self.messages = messages }
    }

    public var channelID: String
    public var conversations: [Conversation]
    public var people: [Person]
    public var latestTS: String?

    public init(channelID: String, conversations: [Conversation], people: [Person], latestTS: String?) {
        self.channelID = channelID
        self.conversations = conversations
        self.people = people
        self.latestTS = latestTS
    }
}

public struct SlackSync: Sendable {
    public var client: SlackClient
    public var me: SlackClient.Identity

    public init(client: SlackClient, me: SlackClient.Identity) {
        self.client = client
        self.me = me
    }

    /// 오래된 스레드에 새로 달린 답글은 채널 목록만 봐서는 알 수 없다.
    /// 그래서 최근 원글의 마지막 답글 시각을 비교하고, 더 오래됐지만 아직 끝나지 않은 스레드는 직접 확인한다.
    public func fetch(
        channelID: String, data: Dataset, since: Date, progress: @Sendable (Int, Int) async -> Void = { _, _ in }
    ) async throws -> ChannelSnapshot {
        let known = Dictionary(
            data.threads.compactMap { thread in thread.slackChannelID == channelID ? thread.slackTS.map { ($0, thread) } : nil },
            uniquingKeysWith: { first, _ in first })
        // 앱에 처음 가져오는 스레드는 요약만 있고 답글 전체가 없을 수 있어 개수까지 비교한다.
        let stored = Dictionary(grouping: data.comments.filter { $0.origin == .slack }, by: \.threadID).mapValues(\.count)

        let dismissed = Dictionary(data.dismissals.map { ($0.id, $0.dismissedAt) }, uniquingKeysWith: { first, _ in first })

        let parents = try await client.history(channel: channelID, since: since).filter(\.isConversation)
        var singles: [SlackMessage] = []
        var pending: [String] = []
        for parent in parents {
            // 치운 스레드는 그 뒤에 답글이 더 달렸을 때만 다시 살펴본다.
            if known[parent.ts] == nil, let at = dismissed[Dismissal.thread(channel: channelID, ts: parent.ts)] {
                if let latest = parent.latestReply, SlackMessage.date(latest) > at { pending.append(parent.ts) }
                continue
            }
            if (parent.replyCount ?? 0) > 0 {
                if let thread = known[parent.ts], let latest = parent.latestReply, SlackMessage.date(latest) <= thread.lastActivityAt,
                    stored[thread.id, default: 0] > (parent.replyCount ?? 0)
                {
                    continue
                }
                pending.append(parent.ts)
            } else if known[parent.ts] != nil || mentionsMe(parent) {
                singles.append(parent)
            }
        }
        let listed = Set(parents.map(\.ts))
        pending += known.values.filter { $0.state != .done && !listed.contains($0.slackTS!) }.compactMap(\.slackTS)

        var conversations = singles.map { ChannelSnapshot.Conversation(messages: [$0]) }
        for (index, ts) in pending.enumerated() {
            await progress(index, pending.count)
            do {
                let messages = try await client.replies(channel: channelID, thread: ts).filter(\.isConversation)
                if !messages.isEmpty { conversations.append(.init(messages: messages)) }
            } catch SlackError.api("thread_not_found", _) {
                // 슬랙에서 지워진 스레드. 앱에 남은 기록은 그대로 둔다.
                continue
            }
        }

        var names = Dictionary(data.people.map { ($0.id, $0.name) }, uniquingKeysWith: { _, last in last })
        var added: [Person] = []
        let ids = Set(conversations.flatMap(\.messages).flatMap { message in [message.user].compactMap { $0 } + SlackMerge.mentionedIDs(in: message.text ?? "") })
        for id in ids.sorted() where names[id] == nil {
            let name = (try? await client.userName(id)) ?? id
            names[id] = name
            added.append(Person(id: id, name: name))
        }
        return ChannelSnapshot(channelID: channelID, conversations: conversations, people: added, latestTS: parents.map(\.ts).max())
    }

    private func mentionsMe(_ message: SlackMessage) -> Bool {
        SlackMerge.mentionedIDs(in: message.text ?? "").contains(me.userId)
    }
}

public enum SlackMerge {
    static func mentionedIDs(in text: String) -> [String] {
        text.matches(of: /<@([UW][A-Z0-9]+)(?:\|[^>]*)?>/).map { String($0.1) }
    }

    /// 새로 내 차례가 된 스레드의 ID를 돌려준다. 알림은 이것만 보낸다.
    @discardableResult
    public static func apply(_ snapshot: ChannelSnapshot, me: SlackClient.Identity, to data: inout Dataset, now: Date) -> [RecordID] {
        for person in snapshot.people where !data.people.contains(where: { $0.id == person.id }) { data.people.append(person) }
        let names = Dictionary(data.people.map { ($0.id, $0.name) }, uniquingKeysWith: { _, last in last })
        let projectID = data.projects.first { $0.slackChannelID == snapshot.channelID }?.id
        var newTurns: [RecordID] = []

        for conversation in snapshot.conversations {
            guard let parent = conversation.messages.first, let last = conversation.messages.last else { continue }
            let existing = data.threads.first { $0.slackChannelID == snapshot.channelID && $0.slackTS == parent.ts }
            let text = conversation.messages.first?.text ?? ""

            // 치운 스레드는 그 뒤에 나를 다시 불렀을 때만 되살린다.
            let key = Dismissal.thread(channel: snapshot.channelID, ts: parent.ts)
            if existing == nil, let dismissal = data.dismissals.first(where: { $0.id == key }) {
                guard conversation.messages.contains(where: { $0.sentAt > dismissal.dismissedAt && $0.user != me.userId && mentionedIDs(in: $0.text ?? "").contains(me.userId) })
                else { continue }
                data.restore(key)
            }

            var thread =
                existing
                ?? ThreadItem(
                    projectID: projectID, title: ThreadEngine.title(from: SlackText.readable(text, people: names)),
                    codes: WorkCode.find(in: SlackText.plain(text)), authorName: author(of: parent, names),
                    permalink: permalink(me.url, snapshot.channelID, parent.ts), slackChannelID: snapshot.channelID, slackTS: parent.ts,
                    createdAt: parent.sentAt)
            // 답글에서만 언급된 코드도 이 스레드에서 다루는 일이다.
            for code in conversation.messages.flatMap({ WorkCode.find(in: SlackText.plain($0.text ?? "")) }) where !thread.codes.contains(code) {
                thread.codes.append(code)
            }
            thread.replyCount = max(conversation.messages.count - 1, parent.replyCount ?? 0)
            thread.lastActivityAt = max(last.sentAt, existing?.lastActivityAt ?? .distantPast)

            let messages = conversation.messages.map { message in
                ThreadEngine.Message(
                    authorID: message.user ?? "", authorName: author(of: message, names), text: SlackText.readable(message.text ?? "", people: names),
                    sentAt: message.sentAt, mentions: mentionedIDs(in: message.text ?? "").map { Person(id: $0, name: names[$0] ?? $0) },
                    isAcknowledged: isAcknowledged(message, by: me.userId))
            }
            if let verdict = ThreadEngine.judge(messages: messages, me: me.userId, current: existing?.state, settledAt: existing?.settledAt) {
                if verdict.state == .myTurn, existing?.state != .myTurn { newTurns.append(thread.id) }
                thread.state = verdict.state
                thread.waitingOn = verdict.waitingOn
                thread.settledAt = last.sentAt
            }

            if let index = data.threads.firstIndex(where: { $0.id == thread.id }) { data.threads[index] = thread } else { data.threads.append(thread) }

            let myLast = conversation.messages.last { $0.user == me.userId }?.sentAt
            for message in conversation.messages {
                merge(message, threadID: thread.id, me: me.userId, myLast: myLast, names: names, into: &data)
                for file in message.files ?? [] { merge(file, from: message, threadID: thread.id, projectID: projectID, names: names, into: &data) }
            }
        }

        let latest = snapshot.latestTS ?? data.cursors.first { $0.id == snapshot.channelID }?.latestTS ?? ""
        let cursor = SlackCursor(id: snapshot.channelID, latestTS: latest, syncedAt: now)
        if let index = data.cursors.firstIndex(where: { $0.id == cursor.id }) { data.cursors[index] = cursor } else { data.cursors.append(cursor) }
        return newTurns
    }

    private static func merge(_ message: SlackMessage, threadID: RecordID, me: String, myLast: Date?, names: [String: String], into data: inout Dataset) {
        let body = SlackText.readable(message.text ?? "", people: names)
        let isMine = message.user == me
        let mentionsMe = mentionedIDs(in: message.text ?? "").contains(me)
        // 내가 확인 표시를 했거나 그 뒤에 답했으면 처리한 것으로 본다.
        let handled = isAcknowledged(message, by: me) || (myLast.map { $0 > message.sentAt } ?? false)
        if let index = data.comments.firstIndex(where: { $0.threadID == threadID && $0.slackTS == message.ts }) {
            data.comments[index].body = body
            data.comments[index].authorName = author(of: message, names)
            data.comments[index].isMine = isMine
            data.comments[index].mentionsMe = mentionsMe
            if handled, mentionsMe, data.comments[index].resolvedAt == nil { data.comments[index].resolvedAt = myLast ?? message.sentAt }
        } else {
            data.comments.append(
                Comment(
                    subject: .thread(threadID), origin: .slack, authorName: author(of: message, names), isMine: isMine, mentionsMe: mentionsMe,
                    body: body, slackTS: message.ts, resolvedAt: handled && mentionsMe ? (myLast ?? message.sentAt) : nil, createdAt: message.sentAt))
        }
    }

    private static func merge(
        _ file: SlackMessage.File, from message: SlackMessage, threadID: RecordID, projectID: RecordID?, names: [String: String], into data: inout Dataset
    ) {
        guard let name = file.name, !name.isEmpty else { return }
        let id: RecordID
        if let existing = data.files.first(where: { $0.slackFileID == file.id }) {
            id = existing.id
        } else if data.dismissals.contains(where: { $0.id == Dismissal.slackFile(file.id) }) {
            return
        } else {
            let sharer = file.user ?? message.user
            let item = FileItem(
                projectID: projectID, name: name, slackFileID: file.id, sizeBytes: file.size,
                modifiedAt: file.timestamp.map { Date(timeIntervalSince1970: $0) } ?? message.sentAt, sharedBy: sharer.flatMap { names[$0] },
                addedAt: message.sentAt)
            data.files.append(item)
            id = item.id
        }
        data.link(file: id, to: .thread(threadID))
    }

    private static func author(of message: SlackMessage, _ names: [String: String]) -> String {
        message.user.map { names[$0] ?? $0 } ?? message.username ?? "앱"
    }

    private static func isAcknowledged(_ message: SlackMessage, by me: String) -> Bool {
        (message.reactions ?? []).contains { ThreadEngine.acknowledgingReactions.contains($0.name) && ($0.users ?? []).contains(me) }
    }

    public static func permalink(_ workspace: String, _ channel: String, _ ts: String) -> String {
        (workspace.hasSuffix("/") ? workspace : workspace + "/") + "archives/\(channel)/p" + ts.replacingOccurrences(of: ".", with: "")
    }
}
