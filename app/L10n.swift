import Foundation

enum Lang: String { case ko, en }

/// Simple typed string table. Korean if the first preferred language is ko, else English.
enum L10n {
    /// Set by the render hook only.
    static var override: Lang?

    static var lang: Lang {
        if let o = override { return o }
        if let env = ProcessInfo.processInfo.environment["KALM_LANG"], let l = Lang(rawValue: env) { return l }
        let first = Locale.preferredLanguages.first ?? "en"
        return first.hasPrefix("ko") ? .ko : .en
    }

    private static func t(_ ko: String, _ en: String) -> String { lang == .ko ? ko : en }

    // MARK: Status
    static var statusBlocking: String { t("차단 중", "Blocking") }
    static var statusPaused: String { t("일시 중지", "Paused") }
    static var statusNeedsSetup: String { t("설치 필요", "Not set up") }
    static var statusNeedsRepair: String { t("복구 필요", "Needs repair") }
    static var statusEngineDown: String { t("엔진 중지", "Engine off") }
    static var statusNothing: String { t("차단 안 됨", "Not blocking") }
    static var statusUnavailable: String { t("확인 불가", "Unavailable") }

    // MARK: App states
    static var stateProtected: String { t("보호 중", "Protected") }
    static func adsBlocked(_ ads: Int) -> String { t("광고 요청 \(ads)번 차단", "\(ads) ad requests blocked") }
    static var stateNeedsRelaunch: String { t("다시 열기 필요", "Reopen needed") }
    static var stateWaiting: String { t("카카오톡 실행 대기 중", "Protected once opened") }
    static var stateOff: String { t("꺼짐", "Off") }
    static var stateUnknown: String { t("알 수 없음", "Unknown") }
    static var stateMissing: String { t("앱 없음", "App not found") }

    // MARK: Menu
    static var masterToggle: String { t("광고 차단", "Block Ads") }
    static var settingsItem: String { t("설정…", "Settings…") }
    static var quit: String { t("Kalm 종료", "Quit Kalm") }
    static var quitKeepsBlocking: String { t("Kalm 종료 (차단 유지)", "Quit Kalm (Keeps Blocking)") }
    static func menuToggle(on: Bool) -> String {
        on ? t("광고 차단 — 켜짐", "Block Ads — On") : t("광고 차단 — 꺼짐", "Block Ads — Off")
    }
    static func relaunchItem(_ name: String) -> String { t("\(name) 다시 열기…", "Reopen \(name)…") }
    static var setupItem: String { t("설치…", "Set Up…") }
    static var repairItem: String { t("복구…", "Repair…") }
    static func menuTooltip(_ status: String) -> String { "Kalm: \(status)" }

    static var about: String { t("Kalm에 관하여", "About Kalm") }
    static var editMenu: String { t("편집", "Edit") }
    static var windowMenu: String { t("윈도우", "Window") }
    static var selectAll: String { t("전체 선택", "Select All") }
    static var minimize: String { t("최소화", "Minimize") }

    // MARK: Methods
    static var methodsTitle: String { t("차단 방식", "Blocking Methods") }
    static var methodCountry: String { t("국가 변경", "Country Change") }
    static var methodAdfit: String { t("광고 서버 차단", "Ad Server Block") }
    static var methodMain: String { t("메인", "Main") }
    static var methodBackup: String { t("보조", "Backup") }
    static var methodOff: String { t("끔", "Off") }

    static var tagAlwaysActive: String { t("항상 작동", "Always active") }
    static func tagBackupFor(_ other: String) -> String { t("\(other) 실패 시 작동", "If \(other) fails") }
    static var tagBroken: String { t("작동 안 함", "Not working") }
    static var tagPaused: String { t("일시 중지", "Paused") }

    static var sceneChats: String { t("채팅", "Chats") }
    static var sceneAd: String { t("광고", "Ad") }
    static var sceneEmptyBanner: String { t("빈 배너", "Empty banner") }

    static var countryCapTitle: String { t("광고 자리까지 제거", "Removes the ad space too") }
    static var countryCapSub: String { t("카카오톡을 다시 열면 적용", "Applies after reopening KakaoTalk") }
    static var adfitCapTitle: String { t("광고 내용만 제거", "Removes ad content only") }
    static var adfitCapSub: String { t("바로 적용, 빈 배너가 남을 수 있음", "Applies right away; an empty box may remain") }
    static var offCapTitle: String { t("광고 그대로 표시", "Ads stay visible") }
    static var offCapSub: String { t("이 방식은 사용 안 함", "This method is not used") }

    static var useRecommended: String { t("추천값으로 변경", "Use Recommended") }
    static var useRecommendedHelp: String {
        t("국가 변경 메인, 광고 서버 차단 보조", "Country Change as Main, Ad Server Block as Backup")
    }
    static var recommended: String { t("추천", "Recommended") }
    static var bothOffWarning: String { t("하나 이상 켜기", "Turn on at least one") }
    static func flowOnly(_ name: String) -> String { t("\(name)만 항상 작동", "Only \(name) is active") }
    static var flowBothMain: String { t("두 방식 항상 함께 작동", "Both methods always run together") }
    static var flowBothBackup: String { t("한 방식으로 안 막히면 다른 방식 작동", "If one method misses an ad, the other steps in") }
    static func flowMainBackup(_ main: String, _ backup: String) -> String {
        t("평소에는 \(main), 광고가 안 막히면 \(backup)", "\(main) normally; \(backup) if an ad gets through")
    }

    // MARK: Apps
    static var appsTitle: String { t("카카오톡 앱", "KakaoTalk Apps") }
    static var noAppsTitle: String { t("카카오톡 앱 없음", "No KakaoTalk app found") }
    static var noAppsHint: String { t("이름을 바꾼 복사본은 직접 추가 가능", "You can add a renamed copy yourself.") }
    static var addApp: String { t("앱 추가", "Add App") }
    static var addAppPrompt: String { t("추가", "Add") }
    static var removeApp: String { t("목록에서 제거", "Remove") }
    static var relaunch: String { t("다시 열기", "Reopen") }
    static func relaunchLabel(_ name: String) -> String { t("\(name) 다시 열기", "Reopen \(name)") }
    static func removeLabel(_ name: String) -> String { t("\(name) 목록에서 제거", "Remove \(name) from list") }
    static func relaunchConfirmTitle(_ name: String) -> String { t("‘\(name)’ 다시 열기", "Reopen \(name)?") }
    static var relaunchConfirmBody: String {
        t("카카오톡 종료 후 다시 열기. 자동 로그인이 꺼져 있으면 재로그인 필요.",
          "KakaoTalk will quit. If auto-login is off, you may need to sign in again.")
    }
    static var cancel: String { t("취소", "Cancel") }
    static func didNotQuit(_ name: String) -> String {
        t("‘\(name)’ 종료 안 됨. 직접 종료 후 다시 시도.",
          "\(name) did not quit. Quit it yourself, then try again.")
    }
    static func reopenFailed(_ name: String) -> String {
        t("‘\(name)’ 다시 열기 실패", "Could not reopen \(name).")
    }

    // MARK: Network
    static var networkTitle: String { t("네트워크", "Network") }
    static func networksMissing(_ names: String) -> String { t("적용 안 됨: \(names)", "Not applied: \(names)") }
    static func networksConflicts(_ names: String) -> String { t("다른 프록시 사용 중이라 제외: \(names)", "Left alone, already using another proxy: \(names)") }

    // MARK: Manage & Info
    static var manageTitle: String { t("관리", "Manage") }
    static var launchAtLogin: String { t("Mac 로그인 시 자동 시작", "Start at login") }
    static var autoInclude: String { t("새 카카오톡 앱 자동 차단", "Block new KakaoTalk apps") }
    static var repair: String { t("복구", "Repair") }
    static var restartEngine: String { t("다시 시작", "Restart") }
    static var restartEngineHelp: String { t("광고 차단 엔진 다시 시작", "Restart the blocking engine") }
    static var viewLogs: String { t("로그 보기", "View Logs") }
    static var uninstall: String { t("제거", "Uninstall") }
    static var uninstallConfirmTitle: String { t("Kalm 제거", "Uninstall Kalm?") }
    static var uninstallConfirmBody: String {
        t("네트워크 설정 복원, 인증서와 엔진 삭제. Mac 암호 두 번 입력.",
          "Restores network settings and removes the certificate and engine. You are asked for your password twice.")
    }
    static var uninstallDoneTitle: String { t("제거 완료", "Uninstalled") }
    static var uninstallDoneBody: String { t("Kalm 앱도 휴지통으로 이동", "Move the Kalm app to the Trash too?") }
    static var moveToTrash: String { t("휴지통으로 옮기고 종료", "Move to Trash and Quit") }
    static var trashFailed: String { t("앱을 휴지통으로 옮기지 못함. 직접 옮기기.", "Could not move the app to the Trash. Please move it yourself.") }
    static var notNow: String { t("나중에", "Not Now") }

    static var infoTitle: String { t("정보", "Info") }
    static var infoEngine: String { t("엔진", "Engine") }
    static var engineRunning: String { t("실행 중", "Running") }
    static var engineStopped: String { t("중지됨", "Stopped") }
    static var engineRestarting: String { t("다시 시작 중", "Restarting") }
    static var infoNetworks: String { t("네트워크", "Networks") }
    static func networksApplied(_ n: Int) -> String { t("\(n)개 적용", "\(n) applied") }
    static var copyInfo: String { t("정보 복사", "Copy Info") }
    static var copied: String { t("복사됨", "Copied") }
    static var reportIssue: String { t("문제 신고", "Report Issue") }

    // MARK: Logs & Banner
    static var logsTitle: String { t("엔진 로그", "Engine Log") }
    static var copy: String { t("복사", "Copy") }
    static var refresh: String { t("새로고침", "Refresh") }
    static var close: String { t("닫기", "Close") }
    static var logsEmpty: String { t("로그 없음", "No log lines.") }
    static var dismiss: String { t("닫기", "Dismiss") }

    // MARK: Errors
    static var cliMissing: String { t("Kalm 엔진 없음. 앱 재설치 필요.", "Kalm engine not found. Please reinstall the app.") }
    static var cliLaunchFailed: String { t("Kalm 엔진 실행 실패", "Could not run the Kalm engine.") }
    static var cliTimeout: String { t("Kalm 엔진 응답 없음", "The Kalm engine is not responding.") }
    static var cliInvalid: String { t("Kalm 엔진 응답 오류", "Could not read the Kalm engine's reply.") }
    static func cliFailed(_ code: Int32) -> String { t("명령 실패 (코드 \(code))", "The command failed (code \(code)).") }

    // MARK: Setup
    static var setupTitle: String { t("Kalm 설치", "Set Up Kalm") }
    static var repairTitle: String { t("Kalm 복구", "Repair Kalm") }
    static var setupSentence: String { t("카카오톡 광고 차단을 위한 최초 1회 설정", "Kalm needs a little setup before it can remove KakaoTalk ads.") }
    static var repairSentence: String { t("빠진 구성 요소 다시 설치", "Some parts are missing. Set up again to fix them.") }
    static var fact1: String { t("카카오톡 로그인·광고 서버 전용 인증서 추가", "A certificate limited to KakaoTalk’s login and ad servers is added to this Mac.") }
    static var fact2: String { t("네트워크에 자동 프록시 설정 추가", "Automatic proxy settings are added to your network services.") }
    static var fact3: String { t("Mac 암호 두 번 입력 (인증서, 네트워크)", "You are asked for your password twice: for the certificate and the network settings.") }
    static var factRepair: String { t("암호 창이 나오면 Mac 암호 입력", "Enter your Mac password if you are asked for it.") }
    static var install: String { t("설치", "Set Up") }
    static var installing: String { t("설치 중. 암호 창이 나오면 입력.", "Setting up. Enter your password when asked.") }
    static var repairing: String { t("복구 중. 암호 창이 나오면 입력.", "Repairing. Enter your password when asked.") }
    static var retry: String { t("다시 시도", "Try Again") }
    static var setupDone: String { t("설치 완료", "Setup complete") }
    static var detectedApps: String { t("찾은 카카오톡 앱", "KakaoTalk apps found") }
    static var noAppsFound: String { t("카카오톡 앱 없음. 설정에서 직접 추가 가능.", "No KakaoTalk app found. You can add one in Settings.") }
    static var reopenToApply: String { t("열려 있는 카카오톡은 설정에서 다시 열기", "Reopen running KakaoTalk apps from Settings to apply.") }
    static var openSettings: String { t("설정 열기", "Open Settings") }
    static var finish: String { t("완료", "Done") }
    static var problemsPrefix: String { t("빠진 항목", "Missing") }
    static func problem(_ key: String) -> String {
        switch key {
        case "certificate": return t("인증서", "certificate")
        case "pac": return t("프록시 설정", "proxy settings")
        case "helper": return t("도우미", "helper")
        case "engine": return t("엔진", "engine")
        default: return key
        }
    }
}
