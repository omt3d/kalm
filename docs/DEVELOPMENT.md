# Kalm 개발 문서

쓰는 방법은 [홈페이지](https://omt3d.github.io/kalm/)에 있습니다.

macOS용 카카오톡 광고 차단기입니다. 메뉴 막대 앱 하나로 여러 카카오톡 앱(공식 앱, 이름을 바꾼 사본)에 적용합니다. 카카오톡 앱 파일은 고치지 않고, 화면을 덮는 오버레이도 쓰지 않습니다.

macOS 13 이상, Apple Silicon·Intel. 외부 프로그램(Python·mitmproxy 등)이 필요 없습니다.

## 구조

| 부분 | 위치 | 역할 |
|---|---|---|
| 화면 | `app/` (Swift) | 메뉴 막대, 설정 창, 설치 창. CLI만 호출하는 얇은 화면 |
| 엔진·CLI | `engine/` (Go) → `Contents/Helpers/kalm` | 로컬 프록시, 설치·제거, 상태, 설정 |
| 네트워크 도구 | `system/kalm_net.c` → `Contents/Helpers/kalm-net` | 모든 네트워크 서비스에 PAC 적용·복구 |
| 관리자 스크립트 | `system/root_*.sh` | 설치·제거 때 한 번씩 관리자 권한으로 실행 |
| 빌드·배포·개발 도구 | `scripts/` | 앱 빌드, DMG 만들기, 아이콘, 가짜 엔진(`mock_kalm`) |

화면과 엔진 사이의 규칙은 [cli-contract.md](cli-contract.md)에 있습니다.

## 차단 방식

macOS 자동 프록시 설정(PAC)이 `katalk.kakao.com`과 AdFit 광고 서버 4곳만 Kalm(`127.0.0.1:59117`)으로 보냅니다. Kalm은 연결을 만든 앱을 확인해서 **사용자가 켠 카카오톡에만** 작동하고, 나머지는 풀지 않고 그대로 통과시킵니다.

- **국가 변경**: 로그인 응답(`POST /mac/account/login.json`)의 `countryIso`를 `KR`에서 `US`로 바꿉니다. 카카오톡이 광고 영역을 만들지 않습니다. 다음 로그인부터 적용되므로 앱을 다시 열어야 합니다.
- **광고 서버 차단**: 광고 서버 요청에 빈 응답(204)을 돌려줍니다. 바로 적용되지만 빈 배너가 남을 수 있습니다.

각각 메인·보조·끔으로 정합니다. 메인은 항상 작동합니다. 보조는 다른 방식이 효과가 없을 때만 작동합니다(광고 서버 차단: 이번 실행에서 국가 변경이 안 된 앱. 국가 변경: 설정을 바꾼 뒤에도 광고 요청이 나온 앱). 다른 방식이 꺼져 있으면 보조도 메인처럼 작동합니다. 새로 설치하면 국가 변경은 메인, 광고 서버 차단은 보조입니다. 저장된 설정은 업데이트해도 바뀌지 않습니다.

> macOS는 PAC 프록시가 연결을 거절하거나 끊으면(403, 502, RST, 프록시 중지) PAC에 `DIRECT`가 없어도 직접 연결로 다시 시도합니다(2026-12-31 macOS 27.3에서 확인). 그래서 거절하는 방식의 광고 차단은 효과가 없고, 0.x 버전의 403 차단이 그랬습니다. 반대로 Kalm이 꺼져도 로그인이 막히지 않는 이유이기도 합니다.

## 안전장치

- 인증서는 Mac마다 새로 만들고 현재 사용자 계정에서만 신뢰합니다. 루트 키는 만들자마자 버립니다. 보관하는 발급 키(`ca/issuer.pem`, 0600)는 위 5개 호스트에만 쓸 수 있도록 이름 제약이 걸려 있습니다.
- 인증서가 신뢰되지 않거나, 앱이 인증서를 거부하거나, 앱을 구분하지 못하면 건드리지 않고 통과시킵니다.
- 로그에 응답 본문·헤더·계정 정보를 남기지 않습니다. `stats.json`에는 횟수와 시각만 있습니다.
- 비밀번호 없이 실행되는 것은 root 소유 헬퍼 `/Library/PrivilegedHelperTools/kalm/pac-all`(인자 없이만 허용, `/etc/sudoers.d/kalm`) 하나입니다.
- 이미 다른 프록시를 쓰는 네트워크 서비스는 건드리지 않습니다.
- 제거하면 PAC·인증서·헬퍼·자동 실행을 모두 되돌립니다. 원래 네트워크 설정은 `/Library/Application Support/Kalm/proxy-baselines/`(root 전용)에 저장합니다.

## 명령

```sh
kalm status [--json]
kalm set country|adfit main|backup|off
kalm set enabled|auto-include|launch-at-login on|off
kalm app add|remove|enable|disable <앱 경로>
kalm apply-all | restart | logs | setup | uninstall
```

`~/.local/bin`이 있으면 설치할 때 `kalm` 링크를 만듭니다.

## 빌드와 배포

Xcode Command Line Tools와 Go 1.27 이상이 필요합니다.

```sh
(cd engine && go test ./...)   # 엔진 시험
./scripts/build.sh             # Kalm.app (universal)
./scripts/install.sh           # 이 Mac에 설치(~/Applications)
./scripts/release.sh           # dist/Kalm.dmg, dist/SHA256SUMS
```

`KALM_SIGN_ID`, `KALM_NOTARY_PROFILE`을 넣으면 `scripts/release.sh`가 서명·공증·스테이플까지 합니다. 없으면 ad-hoc 서명입니다. DMG 창 배치는 `scripts/make_dmg.sh`가 Finder로 저장합니다.

화면 개발에는 `KALM_CLI=$PWD/scripts/mock_kalm`(가짜 엔진)과 `KALM_RENDER_DIR=<폴더>`(설정·설치 창을 PNG로 저장)를 씁니다.

## 홈페이지

`docs/index.html`이 https://omt3d.github.io/kalm/ 입니다. `main`에 올리면 GitHub Pages가 `docs/` 폴더를 그대로 공개합니다. 글자를 바꾸면 `./scripts/make_site_font.sh`로 글꼴 파일을 다시 만듭니다(페이지에 쓴 글자만 들어 있습니다). 글꼴은 Wanted Sans(SIL OFL 1.1, `docs/fonts/OFL.txt`)입니다.

## 확인한 것 (2026-12-31, macOS 27.3, Apple Silicon)

- 공식 앱과 `KakaoTalkNew.app`(26.11.0) 모두 자동 로그인으로 다시 열면 국가 변경이 적용되고 광고 웹 영역이 없습니다.
- 시험 앱으로 URLSession과 WKWebView의 광고 요청이 204를 받고, 카카오톡이 아닌 앱은 원래 서버 인증서로 통과합니다. 끔·보조·일시 정지·앱별 끄기도 각각 확인했습니다.
- 2027-01-01에 1.1.2를 완전히 제거한 뒤 공개 링크에서 다시 받아 `그래도 열기`부터 설치했고, 국가 변경과 광고 서버 차단이 실제 카카오톡에서 각각 적용됐습니다.
- DMG → 설치 → 취소 → 재설치 → 제거를 화면으로 진행했고, 제거 뒤 네트워크 설정·인증서·헬퍼·자동 실행이 남지 않았습니다.

확인하지 못한 것: Intel Mac과 macOS 13~26에서의 실행, 재부팅 직후 카카오톡이 Kalm보다 먼저 로그인하는 경우(이때는 설정에 `다시 열기 필요`가 표시됩니다), 전체 트래픽 VPN 사용 중 동작.

카카오톡이 로그인 응답 구조나 광고 서버를 바꾸면 규칙을 고쳐야 합니다.
