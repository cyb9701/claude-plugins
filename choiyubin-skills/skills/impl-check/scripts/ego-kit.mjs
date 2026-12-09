// impl-check 웹 검증용 ego-browser 보조 모듈.
//
// 검증 목록의 행마다 "콘솔 오류·실패한 요청 수집"과 "모바일 뷰포트"가 필요하다.
// ego-browser 에는 이 둘을 위한 고수준 API 가 없어 raw CDP 로 처리한다. 행마다 같은 코드를 다시 쓰지 않도록 여기에 모았다.
//
// 실측(ego lite 0.6.0.16·0.6.1.11, 가이드 v2.1.0)으로 정하고 v2.2.0(0.6.2.x)의 콘솔 숨김을 반영한 제약.
// 가이드 버전이 바뀌면 아래 가정이 깨질 수 있다:
// - CDP 이벤트 수집과 Emulation 설정은 ego-browser 프로세스(라운드)가 끝나면 꺼진다.
//   그래서 startRound() 는 라운드마다, 조작보다 먼저 부른다. 대신 사용자 탭에 뷰포트 설정이 남지 않는다.
// - page.events() 는 버퍼를 읽고 비운다. 같은 라운드에서 collectErrors() 와 따로 부르면 이벤트를 나눠 갖는다.
// - raw CDP 호출은 그 전에 찍은 snapshot 의 @N ref 를 무효로 만든다(실측: Stale ref).
//   SDK 는 waitForFunction()·waitForLoadState()·대화상자 처리 뒤에도 @N ref 를 무효로 만든다(SDK 코드 확인).
//   라운드를 넘는 대상은 snapshot 줄의 loc= 값으로 지정한다. loc= 는 startRound() 뒤에도 동작했다.
// - page.evaluate() 에는 timeout 옵션이 없고 SDK 의 안전 timeout(14초)만 있다. download.saveAs() 는 완료를 timeout 없이 기다린다.
//   그래서 startRound() 가 라운드 감시 타이머를 건다(아래 armWatchdog).
//
// 사용(스크립트 안에서):
//   const { startRound, collectErrors } = await import("file://<skill-dir>/scripts/ego-kit.mjs");
//   await startRound(page, { viewport: "mobile" });   // 오래 걸리는 라운드는 { timeoutMs: 110_000 }
//   ... 조작 ...
//   console.log(await collectErrors(page));

// 수집 경로 자가 점검용 표식.
// ego 업그레이드로 page.events() 의 형식이나 버퍼 동작이 바뀌면 collectErrors() 가 오류 없이 [] 를 돌려줄 수 있다.
// 그러면 "콘솔 오류 없음"이라는 거짓 확인이 나온다. startRound() 가 표식을 남기고, 그 뒤 첫 collectErrors() 가
// 표식을 찾지 못하면 예외를 던져 고장을 드러낸다. 키는 Page 핸들이 아니라 Space·라벨이다. 같은 Page 를 task.page() 로
// 다시 얻으면 핸들 객체가 달라지기 때문이다.
// 라벨이 없는 Page(관리되지 않는 탭)는 targetId 를 키로 쓴다. "undefined:undefined" 로 겹치면 두 번째 Page 의 표식 누락을 놓친다.
// 객체를 키로 쓰면 같은 탭을 다른 핸들로 다시 얻었을 때 점검이 조용히 빠진다. targetId 는 라운드 안에서만 쓴다.
const CANARY = "__impl_check_canary__";
const pendingCanary = new Set();
const pageKey = (page) => (page.label ? `${page.spaceId}:${page.label}` : (page.targetId ?? page));

const VIEWPORTS = {
  // 웹뷰 셸이나 모바일 우선 화면을 볼 때 쓴다. iPhone 14/15 의 CSS 크기다.
  mobile: { width: 390, height: 844, deviceScaleFactor: 3, mobile: true },
};

// 라운드 감시 타이머.
// 라운드가 Bash 도구의 기본 timeout(120초)을 넘으면 명령이 백그라운드로 넘어간다. 멈춘 라운드는 끝나지 않으므로
// 완료 알림도 오지 않는다(실측 2026-10-26: 다운로드 대기에서 멈춰 파이프라인이 약 1시간 정지).
// 그래서 라운드 프로세스가 기본 timeout 보다 먼저 스스로 끝나게 한다. 종료 코드 124 는 timeout(1) 의 관례를 따랐다.
// 한 라운드에서 startRound() 를 여러 번 불러도(새 탭) 타이머는 처음 한 번만 건다.
// unref() 이므로 라운드가 일찍 끝나면 타이머를 기다리지 않는다(실측).
// process.exit() 가 ego 런타임에서 라운드를 끝내고 종료 코드 124 가 ego-browser 로 전달되는지는 아직 실측하지 않았다
// (2026-10-27 감사, 일반 Node 에서만 확인). 확인 전에는 종료 코드가 아니라 아래 [ego-kit] 줄로 판정한다.
const ROUND_TIMEOUT_EXIT = 124;
let watchdog = null;

function armWatchdog(timeoutMs) {
  if (watchdog || !timeoutMs) return;
  watchdog = setTimeout(() => {
    console.log(
      `[ego-kit] 라운드가 ${timeoutMs}ms 를 넘어 프로세스를 끝냈다(종료 코드 ${ROUND_TIMEOUT_EXIT}). ` +
        "다음 라운드에서 snapshot 으로 현재 상태를 보고, 멈춘 동작을 빼거나 행을 나눠 다시 실행한다.",
    );
    process.exit(ROUND_TIMEOUT_EXIT);
  }, timeoutMs);
  watchdog.unref();
}

export async function startRound(page, { viewport, timeoutMs = 90_000 } = {}) {
  armWatchdog(timeoutMs);
  // 같은 Page 에서 collectErrors() 전에 다시 부르면(뷰포트만 바꾸려는 경우 등) 버퍼를 비우지 않는다.
  // 비우면 그 사이에 난 오류가 아무 표시 없이 사라진다.
  const key = pageKey(page);
  if (!pendingCanary.has(key)) {
    // 가이드 v2.2.0 부터 Page 세션은 사이트가 자동화를 알아채지 못하게 콘솔 메시지를 CDP 에서 숨긴다.
    // 끄지 않으면 표식도 오지 않아 collectErrors() 가 매 행 자가 점검 실패를 던진다(실측 2026-11-04, ego lite 0.6.2.x).
    // 세션마다 다시 숨겨지므로 라운드마다 끈다. v2.1 은 이 메서드를 모를 수 있어 실패를 무시한다. 수집 여부는 표식이 판정한다.
    await page.cdp("egoAutomated.disable").catch(() => {});
    for (const domain of ["Runtime.enable", "Log.enable", "Network.enable"]) {
      await page.cdp(domain);
    }
    // Runtime.enable 과 Log.enable 은 현재 문서에 이미 쌓인 콘솔 메시지를 다시 보낸다.
    // 비우지 않으면 이전 라운드의 오류가 이번 행의 오류로 잡힌다(실측: enable 직후 버퍼에 이전 오류가 있었다).
    await page.events();
    await page.evaluate((marker) => console.debug(marker), CANARY);
    pendingCanary.add(key);
  }
  if (viewport) {
    const metrics = typeof viewport === "string" ? VIEWPORTS[viewport] : viewport;
    if (!metrics) throw new Error(`알 수 없는 viewport: ${viewport}`);
    await page.cdp("Emulation.setDeviceMetricsOverride", { mobile: false, deviceScaleFactor: 1, ...metrics });
  }
}

// 콘솔 오류, 잡히지 않은 예외, 실패하거나 4xx·5xx 로 끝난 요청만 남긴다.
// 취소된 요청(canceled)은 뺀다. Next.js 의 prefetch 중단처럼 정상 동작에서도 생긴다.
export async function collectErrors(page, { limit = 30 } = {}) {
  const errors = [];
  const seen = new Set();
  const push = (item) => {
    const key = JSON.stringify(item);
    if (!seen.has(key)) {
      seen.add(key);
      errors.push(item);
    }
  };
  const events = await page.events();
  if (!Array.isArray(events)) {
    throw new Error("ego-kit 자가 점검 실패: page.events() 가 배열이 아니다. ego 가이드를 다시 읽고 수집 방법을 확인한다.");
  }
  const urls = new Map();
  let canarySeen = false;
  for (const { method, params } of events) {
    if (method === "Runtime.consoleAPICalled" && params.args?.[0]?.value === CANARY) {
      canarySeen = true;
    } else if (method === "Network.requestWillBeSent") {
      urls.set(params.requestId, params.request.url);
    } else if (method === "Runtime.consoleAPICalled" && (params.type === "error" || params.type === "assert")) {
      const text = params.args.map((a) => a.value ?? a.description ?? "").join(" ");
      push({ kind: "console", text: text.slice(0, 300) });
    } else if (method === "Runtime.exceptionThrown") {
      const d = params.exceptionDetails;
      push({ kind: "exception", text: (d.exception?.description ?? d.text ?? "").slice(0, 300) });
    } else if (method === "Network.responseReceived" && params.response.status >= 400) {
      push({ kind: "http", status: params.response.status, type: params.type, url: params.response.url });
    } else if (method === "Network.loadingFailed" && !params.canceled) {
      push({ kind: "network", type: params.type, text: params.errorText, url: urls.get(params.requestId) });
    } else if (method === "Log.entryAdded" && params.entry.level === "error" && params.entry.source !== "network") {
      // network 출처는 위의 http 항목과 겹친다. CSP 위반 같은 브라우저 오류만 남긴다.
      push({ kind: "browser", text: params.entry.text.slice(0, 300), url: params.entry.url });
    }
  }
  const key = pageKey(page);
  if (pendingCanary.has(key)) {
    if (!canarySeen) {
      throw new Error(
        "ego-kit 자가 점검 실패: startRound() 뒤의 표식 이벤트를 찾지 못했다. 오류 수집이 동작하지 않으므로 '오류 없음'으로 판정하지 않는다. " +
          "SDK 는 Page 마다 CDP 이벤트를 10,000개까지만 보관하고 오래된 것부터 버린다. 이벤트가 많은 라운드이면 행을 나눠 다시 실행한다. 그래도 실패하면 ego 가이드를 다시 읽는다.",
      );
    }
    pendingCanary.delete(key);
  }
  // 자른 사실을 남긴다. 조용히 자르면 "오류 30건"이 실제 개수로 보고된다.
  if (errors.length <= limit) return errors;
  return [...errors.slice(0, limit), { kind: "truncated", dropped: errors.length - limit }];
}
