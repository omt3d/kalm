<p align="center">
  <img src="docs/images/icon.png" width="112" alt="Kalm 아이콘">
</p>
<h1 align="center">Kalm</h1>
<p align="center">맥용 카카오톡 광고 차단 앱</p>
<p align="center">
  <a href="https://github.com/onemorething3d/kalm/releases/latest/download/Kalm.dmg"><b>⬇️ Kalm 다운로드</b></a><br>
  <sub>무료 · macOS 13 이상 · Apple Silicon·Intel</sub>
</p>
<p align="center">
  <a href="#설치">설치</a> ·
  <a href="#사용법">사용법</a> ·
  <a href="#문제-해결">문제 해결</a> ·
  <a href="#업데이트">업데이트</a> ·
  <a href="#제거">제거</a> ·
  <a href="#개인정보와-보안">개인정보와 보안</a>
</p>

<p align="center">
  <img src="docs/images/settings.png" width="600" alt="Kalm 설정 창">
</p>

- **광고 자리까지 제거**: 배너가 있던 빈칸도 남지 않음
- **한 번만 설치**: 맥을 켤 때마다 자동 실행
- **앱마다 켜고 끄기**: 카카오톡이 여러 개여도 따로 설정
- **카카오톡은 그대로**: 앱 파일을 수정하지 않음

> [!IMPORTANT]
> 카카오와 무관한 비공식 앱. 로그인 응답의 국가 값을 바꾸는 방식이라 카카오 이용약관에 어긋날 수 있고, 국가에 따라 달라지는 기능에 영향을 줄 수 있음

## 설치

### 1. 앱 옮기기

1. [Kalm.dmg](https://github.com/onemorething3d/kalm/releases/latest/download/Kalm.dmg) 다운로드 후 더블 클릭
2. **Kalm**을 옆의 **Applications** 폴더로 드래그

<img src="docs/images/dmg.png" width="480" alt="Kalm 아이콘을 오른쪽 Applications 폴더로 드래그하는 창">

### 2. 처음 열기

1. **응용 프로그램** 폴더에서 **Kalm** 더블 클릭
2. "열지 않음" 창에서 **완료** 클릭 (**휴지통으로 이동** 아님)
3. **시스템 설정 → 개인정보 보호 및 보안** 맨 아래로 이동
4. Kalm 옆 **그래도 열기** 클릭
5. 다시 **그래도 열기** 클릭 후 Mac 암호 입력

**그래도 열기**가 없으면 Kalm을 다시 더블 클릭한 뒤 확인

### 3. 설치 클릭

1. **설치** 클릭
2. 암호 창이 두 번 나오면 Mac 암호 입력
3. **설치 완료** 확인

<img src="docs/images/setup.png" width="440" alt="Kalm 설치 창">

### 4. 카카오톡 다시 열기

1. Kalm 설정에서 카카오톡 옆 **다시 열기** 클릭
2. **보호 중** 표시 확인

자동 로그인이 꺼져 있으면 카카오톡 재로그인

## 사용법

설정 열기: **Kalm 앱 실행** 또는 메뉴 막대의 Kalm 아이콘 → **설정…**

| 하고 싶은 일 | 방법 |
|---|---|
| 광고 차단 잠깐 끄기 | 메뉴 막대의 Kalm 아이콘 → 맨 위 **광고 차단** 클릭 |
| 특정 카카오톡만 끄기 | 메뉴 막대의 Kalm 아이콘 → 해당 앱 클릭 |
| 이름을 바꾼 카카오톡 추가 | 설정 → 카카오톡 앱 오른쪽 **+** 클릭 |
| 메뉴 막대 아이콘 숨기기 | 설정 → **Mac 로그인 시 자동 시작** 끄기 → 메뉴에서 **Kalm 종료** |

메뉴 막대 아이콘을 숨기거나 Kalm을 종료해도 광고 차단은 유지

### 상태 표시

메뉴 막대 아이콘: 채워진 원은 차단 중, 테두리만 있는 흐린 원은 꺼짐

| 카카오톡 앱 표시 | 뜻 |
|---|---|
| 보호 중 | 정상 작동 |
| 다시 열기 필요 | **다시 열기**를 클릭하면 적용 |
| 카카오톡 실행 대기 중 | 카카오톡을 켜면 적용 |
| 꺼짐 | 이 앱은 차단 안 함 |

### 차단 방식

추천: 국가 변경 **메인**, 광고 서버 차단 **보조**. 다른 값이면 설정의 **추천값으로 변경** 클릭

| 방식 | 효과 | 적용 시점 |
|---|---|---|
| 국가 변경 | 광고 자리까지 제거 | 카카오톡을 다시 열면 |
| 광고 서버 차단 | 광고 내용만 제거, 빈 배너가 남을 수 있음 | 바로 |

- **메인**: 항상 사용
- **보조**: 다른 방식이 효과 없을 때만 사용
- **끔**: 사용 안 함

## 문제 해결

<details>
<summary><b>광고가 다시 보임</b></summary>

1. 상태가 **다시 열기 필요**면 **다시 열기** 클릭
2. 그래도 보이면 설정의 **다시 시작** 클릭 후 카카오톡 다시 열기

채팅 목록의 `(광고)` 채널 메시지는 차단 대상 아님. 카카오톡에서 해당 채널 차단
</details>

<details>
<summary><b>카카오톡 로그인이 안 됨</b></summary>

Kalm 설정의 맨 위 스위치를 끄고 다시 로그인. 끄면 로그인이 될 경우 [문제 신고](https://github.com/onemorething3d/kalm/issues/new/choose)
</details>

<details>
<summary><b>메뉴 막대에 아이콘이 없음</b></summary>

**응용 프로그램** 폴더에서 Kalm을 열면 설정 창 표시. Bartender 같은 메뉴 막대 정리 앱이 숨겼는지 확인
</details>

<details>
<summary><b>"다른 프록시 사용 중이라 제외" 표시</b></summary>

회사 네트워크나 다른 앱이 이미 프록시를 사용 중. 해당 네트워크에서는 광고가 보일 수 있음. VPN 사용 중에도 작동하지 않을 수 있음
</details>

<details>
<summary><b>"손상되었기 때문에 열 수 없습니다" 표시</b></summary>

이 페이지에서 받은 파일인지 확인 후 **터미널**에서 실행

```sh
xattr -dr com.apple.quarantine /Applications/Kalm.app
```
</details>

해결되지 않으면 설정의 **정보 복사** 클릭 후 [문제 신고](https://github.com/onemorething3d/kalm/issues/new/choose)에 붙여넣기

## 업데이트

1. 메뉴 막대에서 **Kalm 종료** 클릭
2. 새 [Kalm.dmg](https://github.com/onemorething3d/kalm/releases/latest/download/Kalm.dmg)를 받아 **Applications** 폴더로 드래그
3. **대치** 클릭 후 Kalm 실행

열리지 않으면 [처음 열기](#2-처음-열기) 반복

## 제거

> [!WARNING]
> 앱을 휴지통에 바로 버리지 말 것. 네트워크 설정과 인증서가 남음

1. Kalm 설정 맨 아래 **제거** 클릭
2. 암호 창이 두 번 나오면 Mac 암호 입력
3. **휴지통으로 옮기고 종료** 클릭
4. 카카오톡 다시 열기

## 개인정보와 보안

- **외부 전송 없음**: 로그인 정보와 대화는 저장하지 않음. 횟수·시각과 작동 기록만 이 맥에 저장
- **카카오톡만 처리**: 켜 둔 카카오톡과 로그인 서버(`katalk.kakao.com`)·광고 서버 사이의 연결만 맥 안에서 처리. 로그인 연결 포함. 다른 앱과 웹사이트는 열어 보지 않음
- **전용 인증서**: 맥마다 새로 생성. 카카오톡 로그인·광고 서버 주소 5개로 제한
- **소스 전체 공개**: 구조는 [개발 문서](docs/DEVELOPMENT.md) 참고

<details>
<summary><b>받은 파일 확인</b></summary>

아래 결과를 [릴리스 페이지](https://github.com/onemorething3d/kalm/releases/latest)의 `SHA256SUMS`와 비교

```sh
shasum -a 256 ~/Downloads/Kalm.dmg
```
</details>

## 확인한 환경

macOS 27.3, Apple Silicon, 카카오톡 26.11.0. Intel 맥과 macOS 13~26은 미확인

## 라이선스와 출처

[MIT](LICENSE). 광고 자리를 없애는 방식은 [NoAdKakaoMacV2](https://github.com/abruption/NoAdKakaoMacV2)(© 2026 abruption, MIT)의 동작을 분석해 참고했고 코드는 새로 작성. 자세한 고지는 [NOTICE](NOTICE)
