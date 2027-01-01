<p align="center">
  <img src="docs/images/icon.png" width="96" alt="Kalm 아이콘">
</p>

<h1 align="center">Kalm</h1>

<p align="center">
  <b>맥용 카카오톡 광고 차단 앱</b><br>
  배너가 있던 빈칸까지 제거해요
</p>

<p align="center">
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT">
  <img src="https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%7C%20Intel-444444" alt="Apple Silicon | Intel">
  <a href="https://github.com/omt3d/kalm/releases/latest"><img src="https://img.shields.io/github/v/release/omt3d/kalm?label=Release&color=2EA043" alt="Latest Release"></a>
</p>

<p align="center">
  <a href="https://github.com/omt3d/kalm/releases/latest/download/Kalm.dmg"><b>Kalm 다운로드</b></a>
  &nbsp;·&nbsp;
  <a href="https://omt3d.github.io/kalm/"><b>홈페이지</b></a>
  &nbsp;·&nbsp;
  <a href="https://omt3d.github.io/kalm/#ask"><b>문제 해결</b></a>
</p>

<p align="center">
  <a href="https://omt3d.github.io/kalm/"><img src="docs/images/banner.png" width="860" alt="카카오톡 광고, 빈칸까지 제거. 광고가 있던 자리까지 대화로 채워진 채팅창"></a>
</p>

<p align="center">
  <a href="#주요-기능">주요 기능</a> · <a href="#설치-방법">설치 방법</a> · <a href="#설정-화면">설정 화면</a> · <a href="#쓰기-전에">쓰기 전에</a> · <a href="#제거">제거</a> · <a href="#도움과-개발">도움과 개발</a>
</p>

---

## 주요 기능

| 항목 | 설명 |
| --- | --- |
| **광고 자리까지 제거** | 배너가 사라진 만큼 채팅 목록이 넓어져요 |
| **한 번만 설치** | 맥을 켤 때마다 자동으로 실행되고, Kalm을 종료해도 차단이 유지돼요 |
| **앱마다 켜고 끄기** | 카카오톡이 여러 개여도 따로 설정할 수 있어요 |
| **카카오톡은 그대로** | 카카오톡 앱 파일을 수정하지 않아요 |
| **외부 전송 없음** | 로그인 정보와 대화를 저장하지 않고, 카카오톡 연결은 맥 안에서만 처리해요 |

---

## 설치 방법

1. [Kalm.dmg](https://github.com/omt3d/kalm/releases/latest/download/Kalm.dmg)를 열고 **Kalm**을 **Applications** 폴더로 드래그
2. Kalm 더블 클릭 후 **완료** 클릭 → **시스템 설정 → 개인정보 보호 및 보안** 맨 아래 **그래도 열기** 클릭 → 한 번 더 **그래도 열기** 클릭 후 Mac 암호 입력
3. Kalm에서 **설치** 클릭 후 Mac 암호 두 번 입력
4. 카카오톡 옆 **다시 열기** 클릭, **보호 중**으로 바뀌면 끝

> [!TIP]
> 막히는 곳이 있으면 [그림으로 보는 설치](https://omt3d.github.io/kalm/#install)에서 단계별로 확인할 수 있어요

---

## 설정 화면

<p align="center">
  <img src="docs/images/settings.png" width="520" alt="Kalm 설정 창. 차단 방식 두 가지와 카카오톡 앱 목록">
</p>

> [!NOTE]
> 차단 방식, 상태 표시, 메뉴 막대 기능은 [사용법](https://omt3d.github.io/kalm/#use)에서 확인할 수 있어요

---

## 쓰기 전에

> [!IMPORTANT]
> 카카오와 무관한 비공식 앱이에요
> 로그인 응답의 국가 값을 바꾸는 방식이라 카카오 이용약관에 어긋날 수 있고, 국가에 따라 달라지는 기능에 영향을 줄 수 있어요

- 회사 네트워크나 VPN처럼 다른 프록시를 쓰는 환경에서는 작동하지 않을 수 있어요

---

## 제거

1. Kalm 설정 맨 아래 **제거** 클릭
2. 완료된 뒤 앱을 휴지통으로 이동

> [!WARNING]
> 앱을 휴지통에 바로 버리면 네트워크 설정과 인증서가 남아요

---

## 도움과 개발

- **문제 신고**: 설정의 **정보 복사** 클릭 후 [이슈 작성](https://github.com/omt3d/kalm/issues/new/choose)
- **개발 문서**: 구조, 차단 방식, 빌드 안내는 [DEVELOPMENT.md](docs/DEVELOPMENT.md)에서 확인할 수 있어요

---

## 라이선스와 출처

[MIT License](LICENSE)

광고 자리를 없애는 방식은 [NoAdKakaoMacV2](https://github.com/abruption/NoAdKakaoMacV2)(© 2026 abruption, MIT)의 동작을 분석해 참고했고 코드는 새로 작성했어요
자세한 고지는 [NOTICE](NOTICE)에서 확인할 수 있어요
