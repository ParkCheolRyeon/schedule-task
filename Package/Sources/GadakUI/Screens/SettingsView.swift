import GadakCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("일반", systemImage: "gearshape") { GeneralSettings() }
            Tab("캘린더", systemImage: "calendar") { CalendarSettings() }
            Tab("알림", systemImage: "bell") { NotificationSettings() }
            Tab("슬랙", systemImage: "link") { SlackSettings() }
            Tab("데이터", systemImage: "externaldrive") { DataSettings() }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 500)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var preferences = model.preferences
        Form {
            Section {
                TextField("내 이름", text: $preferences.myName, prompt: Text("공지 글에 나오는 이름"))
                Toggle("로그인할 때 자동으로 열기", isOn: $opensAtLogin).onChange(of: opensAtLogin) { setLogin() }
                Toggle("\(HotKey.label)로 어디서나 빠르게 적기", isOn: $preferences.isHotKeyOn).onChange(of: preferences.isHotKeyOn) { model.applyHotKey() }
            }
            Section("시간") {
                Toggle("한 주를 월요일부터 시작", isOn: $preferences.startsOnMonday)
                Picker("업무 시작", selection: $preferences.workdayStart) { ForEach(5..<13, id: \.self) { Text("\($0):00").tag($0) } }
                Picker("업무 끝", selection: $preferences.workdayEnd) { ForEach(13..<24, id: \.self) { Text("\($0):00").tag($0) } }
                Picker("새 일정 길이", selection: $preferences.eventMinutes) { ForEach([15, 30, 45, 60, 90, 120], id: \.self) { Text(model.clock.duration($0)).tag($0) } }
            }
        }
    }

    private func setLogin() {
        guard opensAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if opensAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            model.errorMessage = "로그인 항목을 바꾸지 못했습니다. \(error.localizedDescription)"
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct CalendarSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var preferences = model.preferences
        Form {
            Section {
                Toggle("할 일 마감과 확인할 스레드도 캘린더에 표시", isOn: $preferences.showsTasksInCalendar)
            }
            if model.calendars.access == .granted {
                Section {
                    Picker("새 일정을 저장할 곳", selection: $preferences.defaultCalendarID) {
                        Text("가닥 안에만").tag("")
                        ForEach(model.calendars.calendars.filter(\.isWritable)) { Text("\($0.title) (\($0.account))").tag($0.id) }
                    }
                }
                ForEach(accounts, id: \.self) { account in
                    Section(account) {
                        ForEach(model.calendars.calendars.filter { $0.account == account }) { calendar in
                            Toggle(isOn: Binding(
                                get: { !preferences.hiddenCalendarIDs.contains(calendar.id) },
                                set: { isOn in
                                    if isOn { preferences.hiddenCalendarIDs.remove(calendar.id) } else { preferences.hiddenCalendarIDs.insert(calendar.id) }
                                    model.reschedule()
                                })
                            ) {
                                HStack { Circle().fill(Color(nsColor: calendar.color)).frame(width: 9, height: 9); Text(calendar.title) }
                            }
                        }
                    }
                }
            } else {
                Section {
                    LabeledContent("맥 캘린더") {
                        if model.calendars.access == .denied { Button("시스템 설정 열기") { CalendarService.openPrivacySettings() } } else { Button("연결") { Task { await model.calendars.requestAccess() } } }
                    }
                }
            }
            Section {
                LabeledContent("Google 캘린더") { Button("인터넷 계정 열기") { CalendarService.openInternetAccounts() } }
            } footer: {
                Text("시스템 설정의 인터넷 계정에서 Google 계정을 추가하고 캘린더를 켜면 여기에도 나타납니다. 가닥에서 고친 일정은 Google 캘린더에도 반영됩니다.")
            }
        }
    }

    private var accounts: [String] {
        var seen = Set<String>()
        return model.calendars.calendars.map(\.account).filter { seen.insert($0).inserted }
    }
}

private struct NotificationSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var preferences = model.preferences
        Form {
            Section {
                switch model.notifications.access {
                case .granted: LabeledContent("알림 켜짐, \(model.notifications.scheduledCount)개 예약됨") { Button("시험 알림 보내기") { model.notifications.sendTest() } }
                case .denied: LabeledContent("시스템 설정에서 알림이 꺼져 있습니다") { Button("시스템 설정 열기") { NotificationService.openSystemSettings() } }
                case .notAsked:
                    LabeledContent("알림이 꺼져 있습니다") {
                        Button("알림 켜기") {
                            Task {
                                await model.notifications.requestAccess()
                                model.reschedule()
                            }
                        }
                    }
                case .unavailable: Text("앱으로 실행하면 알림을 쓸 수 있습니다.")
                }
            }
            Section("아침 브리핑") {
                Toggle("하루 일을 모아서 알리기", isOn: $preferences.isBriefingOn)
                DatePicker("시각", selection: briefingTime, displayedComponents: .hourAndMinute).disabled(!preferences.isBriefingOn)
                Toggle("주말에는 쉬기", isOn: $preferences.skipsWeekendBriefing).disabled(!preferences.isBriefingOn)
            }
            Section {
                lead("일정 시작 전", $preferences.eventLead)
                lead("할 일 마감 전", $preferences.taskLead)
                Toggle("다시 확인할 스레드", isOn: $preferences.notifiesFollowUps)
                Toggle("스레드가 내 차례가 됐을 때", isOn: $preferences.notifiesTurns)
            } footer: {
                Text("시각이 없는 할 일은 아침 브리핑에 모아 알립니다. 시스템 캘린더에 이미 알림이 있는 일정은 두 번 알리지 않습니다.")
            }
        }
        .onChange(of: preferences.notificationRules) { model.reschedule() }
    }

    private var briefingTime: Binding<Date> {
        let calendar = model.calendar
        return Binding(
            get: { calendar.date(byAdding: .minute, value: model.preferences.briefingMinute, to: calendar.startOfDay(for: model.now)) ?? model.now },
            set: { date in
                let parts = calendar.dateComponents([.hour, .minute], from: date)
                model.preferences.briefingMinute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            })
    }

    private func lead(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            Text("알리지 않음").tag(-1)
            ForEach([0, 5, 10, 15, 30, 60, 120, 1440], id: \.self) { Text(model.clock.lead($0)).tag($0) }
        }
    }
}

private struct SlackSettings: View {
    @Environment(AppModel.self) private var model
    @State private var token = ""
    @State private var isConnecting = false
    @State private var failure: String?

    var body: some View {
        @Bindable var preferences = model.preferences
        Form {
            if let me = model.slack.identity {
                Section {
                    LabeledContent("\(me.team)에 \(me.user)(으)로 연결됨") {
                        Button("연결 끊기") { model.attempt { try model.slack.disconnect() } }
                    }
                    LabeledContent(status) { Button("지금 동기화") { Task { await model.syncSlack() } }.disabled(model.slackChannels.isEmpty) }
                }
                Section {
                    Picker("동기화 간격", selection: $preferences.slackSyncMinutes) { ForEach([2, 5, 10, 30], id: \.self) { Text("\($0)분").tag($0) } }
                        .onChange(of: preferences.slackSyncMinutes) { model.restartSlackTimer() }
                    Picker("처음 가져올 기간", selection: $preferences.slackLookbackDays) { ForEach([14, 45, 90, 180], id: \.self) { Text("최근 \($0)일").tag($0) } }
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("1. 슬랙 앱 설정을 복사합니다.")
                        Button("설정 복사") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(SlackService.manifest, forType: .string)
                            model.show("슬랙 앱 설정을 복사했습니다")
                        }
                        Text("2. 슬랙에서 ‘Create New App’, ‘From a manifest’를 차례로 고르고 YAML 칸에 붙여 넣습니다.")
                        Link("슬랙 앱 만들기 열기", destination: URL(string: "https://api.slack.com/apps?new_app=1")!)
                        Text("3. ‘Install to Workspace’를 누른 뒤 ‘OAuth & Permissions’의 User OAuth Token을 아래에 넣습니다.")
                    }
                    SecureField("토큰", text: $token, prompt: Text("xoxp-"))
                    HStack {
                        if let failure { Text(failure).foregroundStyle(Palette.signal).font(.callout) }
                        Spacer()
                        if isConnecting { ProgressView().controlSize(.small) }
                        Button("연결", action: connect).disabled(token.trimmingCharacters(in: .whitespaces).isEmpty || isConnecting)
                    }
                } footer: {
                    Text("토큰은 이 맥의 키체인에만 저장합니다. 회사 워크스페이스에서는 앱 설치에 관리자 승인이 필요할 수 있습니다.")
                }
            }
            Section("동기화할 채널") {
                ForEach(model.activeProjects) { project in
                    LabeledContent { Text(project.slackChannelID ?? "채널 없음").foregroundStyle(.secondary) } label: {
                        HStack { Circle().fill(project.dye.color).frame(width: 9, height: 9); Text(project.name) }
                    }
                }
                Text("프로젝트 화면의 ‘프로젝트 고치기’에서 채널 ID를 바꿀 수 있습니다.").foregroundStyle(.secondary).font(.callout)
            }
        }
    }

    private var status: String {
        switch model.slack.status {
        case .disconnected: "연결 안 됨"
        case .idle: model.slack.lastSyncedAt.map { "\(model.clock.moment($0))에 동기화함" } ?? "아직 동기화하지 않음"
        case .syncing(let done, let total): "가져오는 중 \(done)/\(total)"
        case .failed(let reason): reason
        }
    }

    private func connect() {
        isConnecting = true
        failure = nil
        Task {
            defer { isConnecting = false }
            do {
                try await model.slack.connect(token: token)
                token = ""
                await model.syncSlack()
                model.restartSlackTimer()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

private struct DataSettings: View {
    @Environment(AppModel.self) private var model
    @State private var isImporting = false
    @State private var isExporting = false

    var body: some View {
        Form {
            Section {
                LabeledContent("스레드 \(model.data.threads.count)개, 할 일 \(model.data.tasks.count)개, 일정 \(model.data.events.count)개, 파일 \(model.data.files.count)개") {
                    if let folder = model.supportFolder { Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting([folder]) } }
                }
            } footer: {
                Text("모든 데이터는 이 맥에만 있습니다. 매일 한 번 사본을 만들어 최근 14일 치를 보관합니다.")
            }
            Section {
                LabeledContent("다른 맥이나 백업으로 옮기기") { Button("내보내기…") { isExporting = true } }
                LabeledContent("내보낸 파일 합치기") { Button("가져오기…") { isImporting = true } }
            } footer: {
                Text("가져오기는 지금 데이터를 지우지 않고 없는 것만 더합니다.")
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): model.importBundle(from: url)
            case .failure(let error): model.errorMessage = error.localizedDescription
            }
        }
        .onChange(of: isExporting) {
            guard isExporting else { return }
            isExporting = false
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "가닥 백업.gadak.json"
            if panel.runModal() == .OK, let url = panel.url { model.exportBundle(to: url) }
        }
    }
}
