# Outlook Template — 기본값과 프리셋

## `default_data/`

설치 프로그램이 **처음 한 번** 설정 폴더에 깔아 주는 기본값입니다.
이미 설정이 있으면 덮어쓰지 않습니다.

```
menuLevel_current.tsv    결재 단계
menus_current.tsv        메뉴 항목
emailGroup_current.tsv   수신자 그룹 (이메일 주소)
bodies_current.tsv       본문 서식
bodies/*.html            본문 HTML
```

주소는 전부 `corp.example` 예시입니다. 실제 주소는 들어 있지 않습니다.

## 변형을 여러 벌 두고 싶다면

설정 폴더 아래 `presets/` 에 **표별 폴더**가 있습니다. 거기에 파일을 넣습니다.
폴더 이름은 표 이름에서 `_` 앞부분입니다. 앱이 처음 실행될 때 빈 폴더로 만들어 둡니다.

```
UserSetting\
   menuLevel_current.tsv  menus_current.tsv  emailGroup_current.tsv  bodies_current.tsv
   bodies\
   presets\
      menuLevel\  menus\  emailGroup\  bodies\     <- 사람이 파일을 넣는 곳
      _asinstalled\                                <- 앱이 관리: 설치 때의 공장 상태
      _snapshots\<날짜-시각>\                      <- 앱이 관리: 덮어쓰기 직전 상태
```

예를 들면 이런 식입니다.

```
UserSetting\presets\emailGroup\emailGroup_company.tsv
                   \menus\     menus_sales.tsv
                   \bodies\    bodies_formal.tsv
                   \menuLevel\ menuLevel_onestep.tsv
```

설정 화면의 **[프리셋 불러오기]** 로 고릅니다. 네 칸 각각 `(바꾸지 않음)` 이
기본이라, 수신자 그룹만 최신으로 받아 오는 것도 됩니다.

★ 고르자마자 적용되지 않습니다. 무엇이 달라지는지 먼저 보여드리고,
받아들이신 뒤 **[저장]** 을 눌러야 파일에 들어갑니다.

★ 어느 파일을 쓸지는 **사람이 고릅니다.** 날짜로 자동 선택하지 않습니다 —
복사만 했는데 설정이 바뀌면 안 되니까요.

### `_` 로 시작하는 두 폴더는 앱이 관리합니다

- `_asinstalled\` : 설치할 때 깔린 **공장 상태** 네 장입니다. 바뀌지 않습니다.
- `_snapshots\` : 앱이 설정 파일을 덮어쓰기 직전의 상태를 날짜·시각 폴더에 한 벌씩 남깁니다.
  안의 `README.txt` 에 되돌리는 방법이 적혀 있습니다.

이 두 폴더의 파일은 설정 화면의 프리셋 목록에 **나타나지 않습니다.**
고르는 목록에는 위의 표별 폴더(`menuLevel`, `menus`, `emailGroup`, `bodies`)에
넣은 파일만 보입니다. 그래서 이 두 폴더에는 파일을 넣지 마세요.
