# 스키마 예시 파일

[SPEC.md §5](../SPEC.md)에서 확정한 데이터 계약을 **실제 파일로** 보여주는 예시다.
주소와 이름은 모두 중립 예시(`@corp.example`)다.

| 파일 | 내용 | 행 수 |
|---|---|---|
| `menus_current.tsv` | **메뉴 한 줄 = 버튼 하나.** 받는 사람·참조·본문을 행이 직접 적는다 | 90 |
| `menuLevel_current.tsv` | `Z` 누름 횟수별 **이름만** (안내 문구용) | 3 |
| `emailGroup_current.tsv` | 수신자 그룹. **1행 = 1이메일** | 16 |
| `bodies_current.tsv` | 본문 메타데이터 (실제 HTML은 `bodies/` 폴더) | 2 |

**열 구분자는 탭이다.** 메모장으로 열면 열이 안 맞아 보이지만, 엑셀로 열면 정확히 칸이 나뉜다.
이메일 주소·사람 이름·메뉴 이름에 탭이 들어갈 일이 없으므로 구분자 충돌이 구조적으로 불가능하다.
셀 안에서 그룹을 여럿 나열할 때는 Outlook과 같은 `;`를 쓴다.

---

## 이 예시가 보여주는 것

### 1. 한 줄만 읽으면 그 버튼이 뭘 하는지 안다 (DEC-10)

```tsv
seq  level1                       level2            to_groups  to_emails  cc_groups              cc_emails     body_id  action
1    Approval Request - Team A    MailTemplate01    eRole1                grpComm1;grpA          member.a1@…   BODY1    forward
2    Approval Request - Team A    MailTemplate01    eRole2                grpComm1;grpA;eRole1   member.a1@…   BODY2    forward
```

같은 메뉴 항목이 `seq=1`과 `seq=2`에 **따로 적혀 있다.** 물려받는 것이 없다.

처음 설계는 `menuLevel_current.tsv`가 단계별 받는 사람·본문을 쥐고 메뉴 행은 예외일 때만 적는
방식이었다. 중복이 없다는 장점이 있었지만 **읽는 사람이 두 표를 머릿속으로 합쳐야 했고,
실제로 틀렸다** — `Tools > Insert Body 2` 행이 자기 본문을 잃고 단계 본문을
물려받아, 1번 단계에서 고르면 본문 1이 붙었다. 버튼 이름과 동작이 달랐다.

지금 구조에서는 그 결함이 **생길 수 없다.** 행에 `BODY2`라고 적혀 있으면 언제나 `BODY2`다.

### 2. 중복이 비싸지 않은 이유: 칸에 든 것은 주소가 아니라 그룹 이름

`to_groups`에 `eRole1`이 수십 줄 반복되지만, `eRole1`이 바뀌어도 그 줄들은
**한 글자도 고치지 않는다.** `emailGroup_current.tsv`의 한 줄만 바꾸면 전부 따라온다.

반복되는 것이 주소였다면 중복은 사고의 원인이 됐을 것이다. 반복되는 것이 이름이라서
중복은 그냥 반복일 뿐이다.

### 3. 결재선 통일 (DEC-02)

결정(DEC-02)에 따라 **2단계 승인 시 `eRole1`을 항상 참조에 넣는다.** 그래서 `seq=2`의 모든
`forward` 행 `cc_groups` 끝에 `eRole1`이 붙어 있다.

1.0.1에서 이 참조가 팀마다 갈렸던 사고(일부 행만 포함, 나머지 행은 누락)는
**눈으로 확인할 방법이 없어서** 생겼다. 이제 미리보기 표에서 모든 조합의 참조를
한눈에 볼 수 있고, 한 줄이라도 빠지면 바로 보인다.

다른 조직이 팀별 차이를 유지해야 하면 그 행에서 빼면 된다. 단계 표를 거치지 않으므로
행 단위로 자유롭다 (INV-08).

### 3.1 To와 겹치는 주소는 Cc에서 알아서 빠진다

`eRole1`은 `grpComm1` 그룹에도 들어 있다 (`eRole1`이 공통 검토자이기도 하므로).
그래서 `seq=1` 행은 같은 주소가 To와 Cc 양쪽 토큰에 나타난다.

| | `seq=1` (`to_groups = eRole1`) | `seq=2` (`to_groups = eRole2`) |
|---|---|---|
| `eRole1` 주소 | To에 있으므로 **Cc에서 자동 제외** | To에 없으므로 **Cc에 남음** |
| 결과 | `eRole1`이 받는 사람, 중복 없음 | `eRole2`가 받는 사람, `eRole1`은 참조 |

행을 적는 사람이 "이 단계에서는 `eRole1`이 To니까 Cc에서 빼야지"를 **생각할 필요가 없다.**
토큰을 그대로 적어두면 프로그램이 정리한다.

### 4. 전달이 아닌 행은 수신자 칸을 비운다

```tsv
seq  level1  level2                     to_groups  to_emails  cc_groups  cc_emails  body_id  action        target
1    Tools   Insert Body 2                                                          BODY2    pastesnippet
1    Tools   Open the document portal                                                        openurl       https://portal.corp.example
```

`pastesnippet`은 커서 자리에 서식만 붙여넣고, `openurl`은 브라우저를 연다.
둘 다 **메일을 만들지 않으므로** 받는 사람·참조가 없다. 미리보기 표에서도 그 칸은
`(안 씀)`으로 보인다.

`seq`가 1·2·3에 모두 들어 있어서 **어느 단계에서 열어도 같은 도구를 쓸 수 있다.**
그리고 `body_id`를 행이 직접 적으므로, 1번 단계에서 `Insert Body 2`를 골라도
본문 2가 붙는다.

### 5. 담당자 본인 주소는 주소 칸에 바로 적는다

그룹 칸(`to_groups`·`cc_groups`)에는 **그룹 이름만**, 주소 칸(`to_emails`·`cc_emails`)에는 **이메일 주소만** 적는다.
`cc_groups`에 `grpComm1;grpA`, `cc_emails`에 `member.a1@corp.example`처럼 공통 참조선은 그룹으로 가리키고
담당자 본인 주소는 바로 적는다. 본인 주소까지 그룹으로 만들 필요가 없다.

칸에 맞지 않는 글자(그룹 칸의 주소, 주소 칸의 주소 아닌 글자)는 검증이 막는다. 그룹 칸의 이름에 아직 주소가
없으면 막지 않고 "주소가 필요한 그룹"으로 알리며, 주소를 넣을 때까지 그 메뉴는 전달하지 않는다.

1.5.0 까지는 칸이 둘뿐이라 한 칸에 섞어 적었다. 그 모양도 읽을 때 저절로 나뉜다 (SPEC §5.3).

### 6. 같은 담당자가 여러 메뉴에 나올 수 있다

`member.a1@corp.example`는 `Approval Request - Team A`와 `Payment Request - Team A`에 모두 있다 (`MailTemplate01`과 `MailTemplate16`).
참조선이 다르므로(`grpComm1` vs `grpComm2`) 별개 행이 맞다.

### 7. 구분선과 순서

- `level1=[sep]`이 `Approval Request` 계열과 `Payment Request` 계열 사이 구분선이다. **구분선도 `seq`를 가진다** —
  단계마다 메뉴 모양이 다를 수 있기 때문이다
- 1단 메뉴 순서는 **같은 `seq` 안에서** `level1`이 처음 등장한 순서다:
  Approval Request - Team A → Team B → Team C → Team D|E → (구분선) → Payment Request - Team A → Team B → Others →
  (구분선) → Tools

### 8. 행 번호 열이 없다

엑셀에서 행을 위아래로 옮기면 번호 열은 바로 어긋난다. 그래서 두지 않는다.
**순서는 행의 물리적 위치**이고, 그것이 유일한 진실이다.
