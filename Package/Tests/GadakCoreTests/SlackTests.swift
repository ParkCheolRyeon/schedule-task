import Foundation
import Synchronization
import Testing
@testable import GadakCore

/// 슬랙 대신 답하는 가짜 서버. 요청을 기록하고 정해 둔 응답을 순서대로 돌려준다.
final class FakeSlack: Sendable {
    struct Reply { var status = 200; var headers: [String: String] = [:]; var json: String }
    private let state: Mutex<(replies: [String: [Reply]], calls: [String])>

    init(_ replies: [String: [Reply]]) { state = Mutex((replies, [])) }

    var calls: [String] { state.withLock { $0.calls } }

    func client(sleeps: @escaping @Sendable (Duration) -> Void = { _ in }) -> SlackClient {
        SlackClient(
            token: "xoxp-test",
            transport: { request in
                let method = request.url!.lastPathComponent
                let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer xoxp-test")
                let reply = self.state.withLock { state -> Reply in
                    state.calls.append("\(method)?\(body)")
                    guard var queue = state.replies[method], !queue.isEmpty else { return Reply(json: #"{"ok":false,"error":"no_fixture"}"#) }
                    let reply = queue.count == 1 ? queue[0] : queue.removeFirst()
                    state.replies[method] = queue
                    return reply
                }
                return (Data(reply.json.utf8), HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!)
            }, sleep: { sleeps($0) })
    }
}

@Suite struct SlackClientTests {
    @Test func 여러_쪽을_이어_받는다() async throws {
        let slack = FakeSlack(["conversations.history": [
            .init(json: #"{"ok":true,"messages":[{"ts":"2.0","text":"b"}],"response_metadata":{"next_cursor":"다음="}}"#),
            .init(json: #"{"ok":true,"messages":[{"ts":"1.0","text":"a"}],"response_metadata":{"next_cursor":""}}"#),
        ]])
        let messages = try await slack.client().history(channel: "C1", since: Date(timeIntervalSince1970: 1))
        #expect(messages.map(\.ts) == ["2.0", "1.0"])
        #expect(slack.calls.count == 2)
        #expect(slack.calls[1].contains("cursor=%EB%8B%A4%EC%9D%8C%3D"))
        #expect(slack.calls[0].contains("oldest=1.000000"))
    }

    @Test func 잠시_막히면_기다렸다_다시_한다() async throws {
        let waited = Mutex<[Duration]>([])
        let slack = FakeSlack(["auth.test": [
            .init(status: 429, headers: ["Retry-After": "7"], json: ""),
            .init(json: #"{"ok":true,"user_id":"ME","user":"me","team":"T","url":"https://t.slack.com/"}"#),
        ]])
        let me = try await slack.client(sleeps: { duration in waited.withLock { $0.append(duration) } }).identity()
        #expect(me.userId == "ME")
        #expect(waited.withLock { $0 } == [.seconds(7)])
    }

    @Test func 계속_막히면_포기한다() async {
        let slack = FakeSlack(["auth.test": [.init(status: 429, json: "")]])
        await #expect(throws: SlackError.api(code: "ratelimited", needed: nil)) { try await slack.client().identity() }
        #expect(slack.calls.count == 4)
    }

    @Test func 오류를_그대로_알린다() async {
        let scope = FakeSlack(["conversations.history": [.init(json: #"{"ok":false,"error":"missing_scope","needed":"groups:history"}"#)]])
        await #expect(throws: SlackError.api(code: "missing_scope", needed: "groups:history")) { try await scope.client().history(channel: "C", since: .now) }
        let down = FakeSlack(["auth.test": [.init(status: 503, json: "")]])
        await #expect(throws: SlackError.http(status: 503)) { try await down.client().identity() }
        let broken = FakeSlack(["auth.test": [.init(json: "<html>")]])
        await #expect(throws: SlackError.unreadable) { try await broken.client().identity() }
        #expect(SlackError.api(code: "missing_scope", needed: "groups:history").errorDescription!.contains("groups:history"))
    }
}

@Suite struct SlackSyncTests {
    let me = SlackClient.Identity(userId: "UME", user: "me", team: "T", url: "https://t.slack.com/")

    func base() -> Dataset {
        var data = Dataset()
        data.projects = [Project(name: "앱 개편", dye: .jjok, slackChannelID: "C1")]
        data.people = [Person(id: "UME", name: "홍길동"), Person(id: "U1", name: "김하나")]
        return data
    }

    func apply(_ messages: [[SlackMessage]], to data: inout Dataset) -> [RecordID] {
        SlackMerge.apply(
            ChannelSnapshot(channelID: "C1", conversations: messages.map { .init(messages: $0) }, people: [], latestTS: "100.0"), me: me, to: &data, now: Fixture.now)
    }

    @Test func 새_스레드를_만들고_내_차례를_알린다() throws {
        var data = base()
        let parent = SlackMessage(ts: "100.000100", user: "U1", text: "*`R-19` 의자 배치* <@UME> 확인 부탁드립니다", replyCount: 1, files: [.init(id: "F1", name: "배치_v2.xlsx", size: 10, user: "U1", timestamp: 100)])
        let reply = SlackMessage(ts: "101.0", user: "U1", text: "`Q-04`도 함께 봐 주세요", threadTs: parent.ts)
        let turns = apply([[parent, reply]], to: &data)
        let thread = data.threads[0]
        #expect(turns == [thread.id])
        #expect(thread.title == "의자 배치 확인 부탁드립니다")
        #expect(thread.codes == ["R-19", "Q-04"])
        #expect(thread.state == .myTurn)
        #expect(thread.projectID == data.projects[0].id)
        #expect(thread.permalink == "https://t.slack.com/archives/C1/p100000100")
        #expect(data.comments.count == 2 && data.comments[0].needsMe && data.comments[0].body.contains("@홍길동"))
        #expect(data.files.map(\.name) == ["배치_v2.xlsx"] && data.fileLinks.count == 1)
        #expect(data.cursors == [SlackCursor(id: "C1", latestTS: "100.0", syncedAt: Fixture.now)])
        // 저장소 규칙과도 맞아야 한다.
        let storage = try Storage()
        try storage.save(from: Dataset(), to: data)
        #expect(try storage.load().normalized == data.normalized)
    }

    @Test func 같은_내용을_다시_받아도_그대로다() {
        var data = base()
        let messages = [SlackMessage(ts: "100.0", user: "U1", text: "<@UME> 확인 부탁드려요"), SlackMessage(ts: "101.0", user: "UME", text: "했습니다")]
        _ = apply([messages], to: &data)
        let once = data
        #expect(apply([messages], to: &data).isEmpty)
        #expect(data == once)
        #expect(!data.comments[0].needsMe)
    }

    @Test func 지운_스레드는_나를_다시_부를_때만_돌아온다() {
        var data = base()
        let file = SlackMessage.File(id: "F1", name: "배치.xlsx", size: 10, user: "U1", timestamp: 100)
        let first = SlackMessage(ts: "100.0", user: "U1", text: "<@UME> 확인 부탁드려요", files: [file])
        _ = apply([[first]], to: &data)
        data.deleteFile(data.files[0].id, now: Date(timeIntervalSince1970: 102))
        _ = apply([[first]], to: &data)
        #expect(data.files.isEmpty)

        data.deleteThread(data.threads[0].id, now: Date(timeIntervalSince1970: 102))
        #expect(apply([[first, SlackMessage(ts: "103.0", user: "U1", text: "감사합니다")]], to: &data).isEmpty)
        #expect(data.threads.isEmpty && data.comments.isEmpty)
        #expect(apply([[first, SlackMessage(ts: "104.0", user: "U1", text: "<@UME> 하나만 더요")]], to: &data).count == 1)
        #expect(data.threads.count == 1 && data.files.isEmpty)
    }

    @Test func 완료한_스레드는_다시_부를_때만_돌아온다() {
        var data = base()
        let first = SlackMessage(ts: "100.0", user: "U1", text: "<@UME> 확인 부탁드려요")
        _ = apply([[first]], to: &data)
        let id = data.threads[0].id
        data.updateThread(id) { $0.title = "내가 고친 제목" }
        // 완료를 누르기 직전에 도착했지만 아직 받지 못한 답글(ts 105)이 있어도 놓치지 않는다.
        data.passThread(id, to: .done, now: Date(timeIntervalSince1970: 500))
        let thanks = SlackMessage(ts: "104.0", user: "U1", text: "감사합니다")
        #expect(apply([[first, thanks]], to: &data).isEmpty)
        #expect(data.threads[0].state == .done)
        #expect(data.unreadCount(of: data.threads[0]) == 1)
        let again = SlackMessage(ts: "105.0", user: "U1", text: "<@UME> 하나만 더요")
        #expect(apply([[first, thanks, again]], to: &data) == [id])
        #expect(data.threads[0].state == .myTurn)
        #expect(data.threads[0].title == "내가 고친 제목")
    }

    @Test func 필요한_스레드만_자세히_받는다() async throws {
        var data = base()
        _ = apply([[SlackMessage(ts: "100.0", user: "U1", text: "a", replyCount: 1), SlackMessage(ts: "101.0", user: "U1", text: "b")]], to: &data)
        _ = apply([[SlackMessage(ts: "50.0", user: "U1", text: "오래된 글 <@UME>")]], to: &data)
        let slack = FakeSlack([
            "conversations.history": [.init(json: """
                {"ok":true,"messages":[
                  {"ts":"300.0","user":"U1","subtype":"channel_join","text":"참여함"},
                  {"ts":"200.0","user":"U1","text":"새 스레드","reply_count":1,"latest_reply":"201.0"},
                  {"ts":"150.0","user":"U1","text":"혼잣말"},
                  {"ts":"140.0","user":"U9","text":"<@UME> 봐 주세요"},
                  {"ts":"100.0","user":"U1","text":"a","reply_count":1,"latest_reply":"101.0"}]}
                """)],
            "conversations.replies": [
                .init(json: #"{"ok":true,"messages":[{"ts":"200.0","user":"U1","text":"새 스레드","reply_count":1},{"ts":"201.0","user":"U9","text":"네"}]}"#),
                .init(json: #"{"ok":false,"error":"thread_not_found"}"#),
            ],
            "users.info": [.init(json: #"{"ok":true,"user":{"name":"chul","profile":{"display_name":"","real_name":"이철수"}}}"#)],
        ])
        let snapshot = try await SlackSync(client: slack.client(), me: me).fetch(channelID: "C1", data: data, since: Date(timeIntervalSince1970: 60))
        let asked = slack.calls.filter { $0.hasPrefix("conversations.replies") }
        #expect(asked.count == 2)
        #expect(asked[0].contains("ts=200.0") && asked[1].contains("ts=50.0"))
        #expect(snapshot.conversations.map { $0.messages[0].ts } == ["140.0", "200.0"])
        #expect(snapshot.people == [Person(id: "U9", name: "이철수")])
        #expect(snapshot.latestTS == "200.0")
    }
}
