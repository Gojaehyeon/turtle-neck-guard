# 🐢 거북목 가드 (TurtleNeckGuard)

> 📚 본 프로젝트는 패스트캠퍼스(FastCampus) 강의 자료입니다.

거북목이 웹캠에 감지되면 **거북이가 화면을 덮어버리는** 킹받는 자세교정 Mac 앱.

![거북목 감지 시 거북이가 화면을 덮는 모습](docs/demo.png)

> 극단적인 거북목 자세가 2초 이상 유지되면 거북이가 오른쪽에서 헤엄쳐 들어와 화면 중앙을 덮고,
> 동시에 "삐삐" 경고음이 울린다. (위 이미지는 실제 오버레이 렌더링)

> 정면 웹캠은 옆모습 각도(craniovertebral angle)를 직접 못 잰다. 대신 **"바른 자세" 기준을
> 한 번 잡아두고, 화면 쪽으로 목을 빼서 얼굴이 커지거나(가까워짐) 아래로 내려가면** 거북목으로
> 판정한다. 모든 처리는 기기에서만 일어나고 영상은 저장·전송되지 않는다.

## 동작 방식

1. 메뉴바에 🐢 아이콘으로 상주 (Dock 아이콘 없음).
2. 실행 후 자동으로 2초간 현재 자세를 **기준(baseline)** 으로 캘리브레이션.
3. 매 프레임(~6fps) Vision `VNDetectFaceRectanglesRequest`로 얼굴 박스 추적.
   - 얼굴 면적이 기준보다 커지고(가까워짐) + 프레임에서 내려가면 → 거북목 점수 ↑
4. 거북목 점수 0→1에 비례해 **크로마키 제거된 실사 거북이 영상**이 화면 **오른쪽에서 헤엄쳐
   들어와 중앙으로** 이동하고, 점수가 오를수록 커져서 화면을 뒤덮는다 (1.0 = 화면 전체 점령).
5. 자세를 펴면 거북이가 다시 오른쪽으로 빠져나간다. 거북이의 움직임은 루프 재생되는 영상 자체.

### 거북이 영상 / 크로마키

원본 `turtle.mov`(그린스크린, `#0BFD00`)를 빌드 시 ffmpeg로 크로마키 제거 →
**알파 채널 ProRes 4444**(`Resources/turtle_alpha.mov`)로 변환해 번들에 넣는다.
macOS `AVPlayerLayer`가 알파를 네이티브로 합성하므로 런타임 픽셀 처리 없이 깨끗하게 투명 재생된다.

영상을 바꾸려면 `Resources/turtle_alpha.mov`를 교체하거나, 새 그린스크린 영상을 아래로 재변환:

```bash
ffmpeg -i 새영상.mov \
  -vf "chromakey=0x0BFD00:0.12:0.06,despill=type=green:mix=0.5:expand=0.3,format=yuva444p10le" \
  -c:v prores_ks -profile:v 4444 -pix_fmt yuva444p10le Resources/turtle_alpha.mov
```
(`0x0BFD00`은 배경 그린 색. 다른 영상이면 배경색에 맞게 바꿔라.)

메뉴바 아이콘: `🐢`(양호) → `😐🐢` → `🚨🐢`(거북목).

## 빌드 & 실행

```bash
./build.sh           # 컴파일 + .app 번들 생성 + ad-hoc 서명
open ./TurtleNeckGuard.app
```

첫 실행 시 카메라 권한을 묻는다 → 허용. 거부했다면
**시스템 설정 → 개인정보 보호 및 보안 → 카메라**에서 켜라.

메뉴바 🐢 → **"바른 자세로 기준 잡기"** 로 언제든 재캘리브레이션. **"종료"** 로 끝.

## 튜닝

`Sources/TurtleNeckGuard/PostureMonitor.swift` 상단 상수:

| 상수 | 의미 | 기본값 |
|------|------|--------|
| `deadzone` | 무시할 미세 움직임(얼굴 8% 커짐까지) | `0.08` |
| `fullCoverRange` | 화면 완전 점령에 필요한 추가 성장폭 | `0.37` |
| `smoothing` | EMA 민감도(클수록 즉각 반응·떨림↑) | `0.25` |

너무 예민하면 `deadzone`를 키우고, 둔하면 `fullCoverRange`를 줄여라.

## 구조

- `PostureMonitor.swift` — AVFoundation 웹캠 캡처 + Vision 얼굴 감지 → 거북목 점수(0~1)
- `OverlayWindow.swift` — 클릭 통과되는 전체화면 투명 오버레이, 오른쪽→중앙으로 헤엄치는 거북이(`AVPlayerLayer`)
- `main.swift` — 메뉴바 앱, 모니터↔오버레이 연결
- `Resources/turtle_alpha.mov` — 크로마키 제거된 알파 채널 거북이 영상
- `build.sh` — `.app` 번들링 (카메라 권한엔 Info.plist + 서명 필수, 영상 리소스 복사)

## 한계 / 다음 단계

- 정면 1대 웹캠이라 "거리/높이 변화" 기반 추정. 실제 각도가 아니다.
- 자세 외 요인(의자 높이 조절 등)으로 얼굴이 커지면 오탐 가능 → 재캘리브레이션으로 해결.
- TODO: 어깨-귀 관절(`VNDetectHumanBodyPoseRequest`) 병합으로 정확도↑, 거북목 지속시간 통계,
  알림/소리, 로그인 시 자동 실행.
