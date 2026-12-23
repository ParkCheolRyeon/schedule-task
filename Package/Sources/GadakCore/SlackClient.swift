import Foundation

public enum SlackError: LocalizedError, Equatable {
    /// 슬랙이 돌려준 오류 코드. missing_scope면 필요한 권한 이름이 함께 온다.
    case api(code: String, needed: String?)
    case http(status: Int)
    case unreadable

    public var errorDescription: String? {
        switch self {
        case .api("invalid_auth", _), .api("not_authed", _), .api("token_revoked", _), .api("token_expired", _), .api("account_inactive", _):
            "슬랙 토큰이 만료됐거나 올바르지 않습니다. 설정에서 토큰을 다시 넣어 주세요."
        case .api("missing_scope", let needed):
            "슬랙 앱에 권한이 부족합니다\(needed.map { " (\($0))" } ?? ""). 앱 권한을 추가하고 다시 설치한 뒤 새 토큰을 넣어 주세요."
        case .api("channel_not_found", _), .api("not_in_channel", _):
            "채널을 볼 수 없습니다. 채널 ID가 맞는지, 그 채널에 참여하고 있는지 확인해 주세요."
        case .api("ratelimited", _): "슬랙이 요청을 잠시 막았습니다. 몇 분 뒤에 다시 동기화해 주세요."
        case .api(let code, _): "슬랙이 요청을 거절했습니다 (\(code))."
        case .http(let status): "슬랙에 연결하지 못했습니다 (HTTP \(status))."
        case .unreadable: "슬랙이 보낸 응답을 읽지 못했습니다."
        }
    }
}

public struct SlackMessage: Decodable, Equatable, Sendable {
    public struct Reaction: Decodable, Equatable, Sendable {
        public var name: String
        public var users: [String]?
    }

    public struct File: Decodable, Equatable, Sendable {
        public var id: String
        public var name: String?
        public var size: Int64?
        public var user: String?
        public var timestamp: Double?
    }

    public var ts: String
    public var user: String?
    public var username: String?
    public var subtype: String?
    public var text: String?
    public var threadTs: String?
    public var replyCount: Int?
    public var latestReply: String?
    public var reactions: [Reaction]?
    public var files: [File]?

    public init(
        ts: String, user: String? = nil, username: String? = nil, subtype: String? = nil, text: String? = nil, threadTs: String? = nil,
        replyCount: Int? = nil, latestReply: String? = nil, reactions: [Reaction]? = nil, files: [File]? = nil
    ) {
        self.ts = ts
        self.user = user
        self.username = username
        self.subtype = subtype
        self.text = text
        self.threadTs = threadTs
        self.replyCount = replyCount
        self.latestReply = latestReply
        self.reactions = reactions
        self.files = files
    }

    public var sentAt: Date { Self.date(ts) }

    public static func date(_ ts: String) -> Date { Date(timeIntervalSince1970: Double(ts) ?? 0) }

    /// 입장, 주제 변경 같은 안내 글은 대화가 아니다.
    var isConversation: Bool {
        guard let subtype else { return true }
        return ["thread_broadcast", "file_share", "bot_message", "me_message"].contains(subtype)
    }
}

/// 슬랙 Web API 중 읽기 네 가지와 답글 쓰기 하나만 쓴다.
public struct SlackClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    private let token: String
    private let transport: Transport
    private let sleep: Sleep

    public init(token: String, transport: @escaping Transport = SlackClient.urlSession, sleep: @escaping Sleep = { try await Task.sleep(for: $0) }) {
        self.token = token
        self.transport = transport
        self.sleep = sleep
    }

    public static let urlSession: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw SlackError.unreadable }
        return (data, response)
    }

    public struct Identity: Decodable, Equatable, Sendable {
        public var userId: String
        public var user: String
        public var team: String
        /// 워크스페이스 주소. 예: https://example.slack.com/
        public var url: String

        public init(userId: String, user: String, team: String, url: String) {
            self.userId = userId
            self.user = user
            self.team = team
            self.url = url
        }
    }

    private struct Status: Decodable {
        var ok: Bool
        var error: String?
        var needed: String?
    }

    private struct Page: Decodable {
        struct Metadata: Decodable { var nextCursor: String? }
        var messages: [SlackMessage]
        var responseMetadata: Metadata?
    }

    public func identity() async throws -> Identity { try await call("auth.test", [:]) }

    /// 채널의 원글을 최신순으로. 답글은 포함되지 않는다.
    public func history(channel: String, since: Date) async throws -> [SlackMessage] {
        try await pages("conversations.history", ["channel": channel, "oldest": Self.ts(since), "limit": "200"])
    }

    /// 원글과 답글을 시간순으로.
    public func replies(channel: String, thread ts: String) async throws -> [SlackMessage] {
        let messages = try await pages("conversations.replies", ["channel": channel, "ts": ts, "limit": "200"])
        // 여러 쪽을 받으면 쪽마다 원글이 맨 앞에 반복된다.
        var seen = Set<String>()
        return messages.filter { seen.insert($0.ts).inserted }.sorted { $0.sentAt < $1.sentAt }
    }

    public func userName(_ id: String) async throws -> String {
        struct Response: Decodable {
            struct User: Decodable {
                struct Profile: Decodable {
                    var displayName: String?
                    var realName: String?
                }
                var name: String?
                var profile: Profile?
            }
            var user: User
        }
        let user = try await (call("users.info", ["user": id]) as Response).user
        return [user.profile?.displayName, user.profile?.realName, user.name].compactMap { $0 }.first { !$0.isEmpty } ?? id
    }

    /// 스레드에 답글을 단다. 사용자가 보내기를 눌렀을 때만 부른다.
    public func reply(channel: String, thread ts: String, text: String) async throws -> SlackMessage {
        struct Response: Decodable { var message: SlackMessage }
        return try await (call("chat.postMessage", ["channel": channel, "thread_ts": ts, "text": text]) as Response).message
    }

    private func pages(_ method: String, _ parameters: [String: String]) async throws -> [SlackMessage] {
        var result: [SlackMessage] = []
        var cursor: String?
        repeat {
            var parameters = parameters
            parameters["cursor"] = cursor
            let page: Page = try await call(method, parameters)
            result += page.messages
            cursor = page.responseMetadata?.nextCursor.flatMap { $0.isEmpty ? nil : $0 }
        } while cursor != nil
        return result
    }

    private func call<T: Decodable>(_ method: String, _ parameters: [String: String]) async throws -> T {
        var request = URLRequest(url: URL(string: "https://slack.com/api/\(method)")!, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.form(parameters).utf8)

        // 요청이 많으면 슬랙이 얼마나 쉬라고 알려 준다. 그만큼 기다렸다가 세 번까지 다시 해 본다.
        for attempt in 0... {
            let (data, response) = try await transport(request)
            if response.statusCode == 429 {
                guard attempt < 3 else { throw SlackError.api(code: "ratelimited", needed: nil) }
                let wait = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init) ?? 30
                try await sleep(.seconds(min(max(wait, 1), 120)))
                continue
            }
            guard response.statusCode == 200 else { throw SlackError.http(status: response.statusCode) }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            guard let status = try? decoder.decode(Status.self, from: data) else { throw SlackError.unreadable }
            guard status.ok else { throw SlackError.api(code: status.error ?? "unknown_error", needed: status.needed) }
            do { return try decoder.decode(T.self, from: data) } catch { throw SlackError.unreadable }
        }
        throw SlackError.unreadable
    }

    static func form(_ parameters: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.formUnion(.init(charactersIn: "-._~"))
        // 한글은 alphanumerics에 들어 있어 그대로 남으므로 ASCII로 좁힌다.
        allowed.formIntersection(.init(charactersIn: Unicode.Scalar(0)..<Unicode.Scalar(128)))
        return parameters.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
    }

    static func ts(_ date: Date) -> String { String(format: "%.6f", date.timeIntervalSince1970) }
}
