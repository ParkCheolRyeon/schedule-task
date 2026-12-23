import Foundation
import GadakCore
import Observation

/// 슬랙 연결 상태와 동기화 진행을 관리한다.
@Observable
final class SlackService {
    enum Status: Equatable {
        case disconnected
        case idle
        case syncing(done: Int, total: Int)
        case failed(String)
    }

    private(set) var identity: SlackClient.Identity?
    private(set) var status: Status = .disconnected
    private(set) var lastSyncedAt: Date?

    @ObservationIgnored private let keychain: Keychain?
    @ObservationIgnored private var client: SlackClient?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var isSyncing = false

    var isConnected: Bool { identity != nil }

    /// keychain이 nil이면 연결하지 않는다(화면 확인, 테스트).
    init(keychain: Keychain?) { self.keychain = keychain }

    /// 저장해 둔 토큰이 있으면 다시 연결한다.
    func restore() async {
        guard let keychain else { return }
        do {
            guard let token = try keychain.read() else { return }
            try await connect(client: SlackClient(token: token))
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// 새 토큰을 확인하고, 쓸 수 있을 때만 키체인에 저장한다.
    func connect(token: String) async throws {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        try await connect(client: SlackClient(token: token))
        try keychain?.write(token)
    }

    private func connect(client: SlackClient) async throws {
        let identity = try await client.identity()
        self.client = client
        self.identity = identity
        status = .idle
    }

    func disconnect() throws {
        timer?.cancel()
        try keychain?.delete()
        client = nil
        identity = nil
        status = .disconnected
    }

    /// 채널을 차례로 받아 온다. 하나라도 실패하면 받은 것까지는 반영하고 이유를 남긴다.
    func sync(channels: [String], since: Date, data: () -> Dataset, apply: (ChannelSnapshot, SlackClient.Identity) -> Void) async {
        guard let client, let identity, !isSyncing, !channels.isEmpty else { return }
        isSyncing = true
        defer { isSyncing = false }
        status = .syncing(done: 0, total: 0)
        do {
            for channel in channels {
                let snapshot = try await SlackSync(client: client, me: identity).fetch(channelID: channel, data: data(), since: since) { [weak self] done, total in
                    await self?.report(done, total)
                }
                apply(snapshot, identity)
            }
            lastSyncedAt = .now
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func report(_ done: Int, _ total: Int) { status = .syncing(done: done, total: total) }

    func reply(channel: String, thread ts: String, text: String) async throws -> SlackMessage {
        guard let client else { throw SlackError.api(code: "not_authed", needed: nil) }
        return try await client.reply(channel: channel, thread: ts, text: text)
    }

    func startTimer(minutes: Int, _ action: @escaping () async -> Void) {
        timer?.cancel()
        guard minutes > 0 else { return }
        timer = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(minutes * 60))
                if Task.isCancelled { return }
                await action()
            }
        }
    }

    /// 슬랙에서 앱을 만들 때 그대로 붙여 넣는 설정. 읽기 권한과 답글 쓰기만 요청한다.
    static let manifest = """
        display_information:
          name: 가닥
          description: 내 스레드와 할 일을 맥에서 한눈에
          background_color: "#2f4f9e"
        oauth_config:
          scopes:
            user:
              - channels:history
              - groups:history
              - users:read
              - files:read
              - chat:write
        settings:
          org_deploy_enabled: false
          socket_mode_enabled: false
          token_rotation_enabled: false
        """
}
