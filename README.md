# 가닥 (schedule-task)

여러 TF에 동시에 참여할 때 흩어지는 스레드, 할 일, 일정, 댓글, 파일을 한곳에 모으고 **지금 누구 차례인지** 알려 주는 맥 전용 앱입니다.

![오늘 화면](docs/images/today-light.png)

> 화면 속 이름과 내용은 모두 지어낸 예시입니다.

## 할 수 있는 일

| 화면 | 하는 일 |
| --- | --- |
| 오늘 | 내 차례인 스레드, 지난 마감, 오늘 할 일, 다시 확인할 스레드를 급한 순서로 보여 줍니다. |
| 캘린더 | 월, 주, 일 보기. 빈 곳을 끌어 만들고, 일정을 끌어 옮기고, 아래 끝을 끌어 길이를 바꿉니다. 맥 캘린더와 Google 캘린더 일정도 함께 보입니다. |
| 스레드 | 프로젝트를 나란히 놓고 내 차례, 답변 대기, 지켜보는 중으로 나눕니다. ‘흐름’에서는 언제 말이 오갔고 며칠째 조용한지 봅니다. |
| 할 일 | 날짜, 프로젝트, 코드별 목록과 보드. 마감이 바뀐 이력이 남습니다. |
| 댓글 | 나를 부른 글을 답하거나 처리할 때까지 모아 둡니다. |
| 파일 | 폴더를 지켜보며 `v2`, `v10` 같은 버전을 한 묶음으로 정리하고 스레드와 잇습니다. |
| 알림 | 일정, 마감, 아침 요약, 새로 내 차례가 된 스레드를 맥 알림으로 알려 줍니다. |

![스레드 화면](docs/images/threadDetail-light.png)
![흐름 화면](docs/images/flow-light.png)
![캘린더 화면](docs/images/week-light.png)
![어두운 모드](docs/images/today-dark.png)

### 빨리 적기

어느 앱을 쓰고 있든 `⌃⌥Space`를 누르고 말하듯 적으면 됩니다.

```
내일 오후 3시 주간회의 1시간 #봄행사      → 일정
금요일까지 안내서 검토 R-19 !!!           → 우선순위 높은 할 일
@김하나 시안 전달 12/28                  → 답을 기다리는 할 일
매주 월요일 10시 주간회의                 → 반복 일정
```

긴 공지 글은 `⌘⇧V`로 붙여 넣으면 담당자와 날짜를 읽어 내 몫만 할 일로 나눠 줍니다.

### 단축키

| 키 | 하는 일 |
| --- | --- |
| `⌃⌥Space` | 어디서나 빠른 추가 |
| `⌘N` | 빠른 추가 |
| `⌘K` | 모두 찾기 |
| `⌘1`~`⌘6` | 화면 바꾸기 |
| `⌘⇧V` | 공지 글에서 가져오기 |
| `⌘⇧N` | 새 프로젝트 |
| `⌘R` | 슬랙 지금 동기화 |
| `⌘Z` | 실행 취소 |

## 설치

macOS 26 이상, Xcode 26 이상, [XcodeGen](https://github.com/yonaskolb/XcodeGen)이 필요합니다.

```sh
brew install xcodegen
scripts/install.sh      # 만들어서 /Applications/Gadak.app에 넣습니다
```

인증서가 있으면 `Config/Local.xcconfig`에 적어 둡니다. 커밋되지 않는 파일입니다. 인증서 없이 만들면 새로 설치할 때마다 캘린더 권한을 다시 물을 수 있습니다.

```
CODE_SIGN_IDENTITY = Apple Development
DEVELOPMENT_TEAM = 팀 ID
```

## 연결

- **Google 캘린더**: 시스템 설정 > 인터넷 계정에서 Google 계정을 추가하고 캘린더를 켠 뒤, 앱의 설정 > 캘린더에서 연결합니다.
- **슬랙**: [docs/slack.md](docs/slack.md)를 보세요. 연결하지 않아도 나머지 기능은 모두 쓸 수 있습니다.

## 데이터

- 모든 데이터는 이 맥의 `~/Library/Application Support/Gadak`에만 있습니다. 날마다 `Backups`에 사본을 만듭니다.
- 슬랙 토큰은 키체인에만 저장합니다.
- 파일은 위치만 기억합니다. 옮기거나 지우지 않습니다.
- 설정 > 데이터에서 전체를 파일로 내보내고 가져올 수 있습니다.

## 개발

```
Package/Sources/GadakCore      화면을 모르는 로직: 저장, 해석, 스레드 판단, 알림 계획, 슬랙 동기화
Package/Sources/GadakUI        SwiftUI 화면과 캘린더, 알림, 파일 연동
Package/Sources/gadak-snapshot 창 없이 화면을 PNG로 뽑는 도구
App, Config, project.yml       앱 타깃
```

```sh
scripts/test.sh                          # 테스트
scripts/build.sh                         # build/Gadak.app
scripts/snapshot.sh /tmp/shots light     # 가상 데이터로 화면 그림 뽑기
GADAK_DATA_DIR=/tmp/gadak build/Gadak.app/Contents/MacOS/Gadak   # 다른 데이터 폴더로 실행
```

글꼴은 [SUIT](https://github.com/sun-typeface/SUIT)(SIL Open Font License 1.1), 저장소는 [GRDB](https://github.com/groue/GRDB.swift)를 씁니다.
