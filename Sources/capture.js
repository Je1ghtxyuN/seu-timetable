(() => {
  if (window.__mplanScheduleAPICaptureInstalled) return;
  window.__mplanScheduleAPICaptureInstalled = true;
  const endpointPattern = /\/jwapp\/sys\/wdkb\/modules\/xskcb\/cxxszhxqkb\.do(?:[?#]|$)/;
  const maximumBytes = 10_000_000;
  let requestGeneration = 0;
  const requestURL = (input) => typeof input === 'string'
    ? input
    : (input && typeof input.url === 'string' ? input.url : '');
  const isScheduleRequest = (input) => endpointPattern.test(requestURL(input));
  const currentTermLabel = () =>
    (document.querySelector('#dqxnxq2')?.textContent || '').trim();
  const termIDFromLabel = (label) => {
    const years = String(label || '').match(/(20\d{2}).*(20\d{2})/);
    if (!years) return null;
    if (String(label).includes('暑期学校')) return `${years[1]}-${years[2]}-summer`;
    const season = String(label).match(/(秋季|春季)\s*学期/);
    if (season) {
      const kind = season[1] === '秋季' ? 'autumn' : 'spring';
      return `${years[1]}-${years[2]}-${kind}`;
    }
    const semester = String(label).match(
      /20\d{2}.*20\d{2}.*?(?:第)?\s*([一二12])\s*学期/
    );
    if (!semester) return null;
    const kind = ['一', '1'].includes(semester[1]) ? 'autumn' : 'spring';
    return `${years[1]}-${years[2]}-${kind}`;
  };
  const termIDFromCode = (value) => {
    const match = String(value || '').match(/(20\d{2})-(20\d{2})-([123])/);
    if (!match) return null;
    const kind = match[3] === '1' ? 'autumn' : match[3] === '2' ? 'spring' : 'summer';
    return `${match[1]}-${match[2]}-${kind}`;
  };
  const requestedTermID = (url, body) => {
    for (const value of [body, url]) {
      let code = null;
      if (value && typeof value.get === 'function') code = value.get('XNXQDM');
      else {
        const match = String(value || '').match(/(?:^|[?&])XNXQDM=([^&#]*)/i);
        if (match) {
          try { code = decodeURIComponent(match[1].replace(/\+/g, ' ')); }
          catch (_) { code = match[1]; }
        }
      }
      const termID = termIDFromCode(code);
      if (termID) return termID;
    }
    return null;
  };
  const requestBodyTermID = (input) => {
    if (typeof Request === 'undefined' || !(input instanceof Request)) {
      return Promise.resolve(null);
    }
    try {
      return input.clone().text()
        .then((body) => requestedTermID('', body))
        .catch(() => null);
    } catch (_) {
      return Promise.resolve(null);
    }
  };
  const signal = () =>
    window.webkit?.messageHandlers?.mplanScheduleStructureChanged?.postMessage(null);
  const begin = (url, body) => {
    const state = {
      generation: ++requestGeneration,
      termID: requestedTermID(url, body),
    };
    window.__mplanScheduleApiState = { ...state, status: 'pending', rows: [] };
    signal();
    return state;
  };
  const fail = (state) => {
    if (state.generation !== requestGeneration) return;
    window.__mplanScheduleApiState = {
      ...state,
      termID: state.termID || termIDFromLabel(currentTermLabel()),
      status: 'failed',
      rows: [],
    };
    signal();
  };
  const remember = (state, payload) => {
    if (state.generation !== requestGeneration) return;
    const rows = payload?.datas?.cxxszhxqkb?.rows;
    const code = payload?.datas?.cxxszhxqkb?.extParams?.code;
    if (!Array.isArray(rows) || ![1, '1'].includes(code)) {
      fail(state);
      return;
    }
    window.__mplanScheduleApiState = {
      ...state,
      termID: state.termID || termIDFromLabel(currentTermLabel()),
      status: 'ready',
      rows,
    };
    signal();
  };
  const rememberText = (state, value) => {
    if (typeof value !== 'string' || value.length > maximumBytes) {
      fail(state);
      return;
    }
    try { remember(state, JSON.parse(value)); } catch (_) { fail(state); }
  };
  const readBoundedJSON = async (response) => {
    const contentType = response.headers.get('content-type') || '';
    if (!/(?:application|text)\/[^;]*json/i.test(contentType)) return null;
    const rawLength = response.headers.get('content-length');
    const declaredLength = rawLength === null ? null : Number(rawLength);
    if (declaredLength !== null
        && Number.isFinite(declaredLength)
        && declaredLength > maximumBytes) return null;
    const clone = response.clone();
    if (!clone.body?.getReader) {
      if (declaredLength === null || !Number.isFinite(declaredLength)) return null;
      const text = await clone.text();
      return text.length <= maximumBytes ? JSON.parse(text) : null;
    }
    const reader = clone.body.getReader();
    const decoder = new TextDecoder();
    let total = 0;
    let text = '';
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maximumBytes) {
        await reader.cancel();
        return null;
      }
      text += decoder.decode(value, { stream: true });
    }
    text += decoder.decode();
    return JSON.parse(text);
  };
  if (typeof window.fetch === 'function') {
    const originalFetch = window.fetch;
    window.fetch = function(...args) {
      if (!isScheduleRequest(args[0])) return originalFetch.apply(this, args);
      const state = begin(requestURL(args[0]), args[1]?.body);
      const bodyTermID = state.termID
        ? Promise.resolve(state.termID)
        : requestBodyTermID(args[0]);
      return originalFetch.apply(this, args).then((response) => {
        if (response.ok) {
          Promise.all([readBoundedJSON(response), bodyTermID]).then(([payload, termID]) => {
            if (!state.termID) state.termID = termID;
            if (payload) remember(state, payload);
            else fail(state);
          }).catch(() => fail(state));
        } else fail(state);
        return response;
      }, (error) => {
        fail(state);
        throw error;
      });
    };
  }
  const xhr = window.XMLHttpRequest?.prototype;
  if (xhr?.open && xhr?.send) {
    const originalOpen = xhr.open;
    const originalSend = xhr.send;
    xhr.open = function(method, url, ...args) {
      this.__mplanScheduleRequest = isScheduleRequest(url);
      this.__mplanScheduleRequestURL = url;
      return originalOpen.call(this, method, url, ...args);
    };
    xhr.send = function(...args) {
      if (!this.__mplanScheduleRequest) return originalSend.apply(this, args);
      const state = begin(this.__mplanScheduleRequestURL, args[0]);
      this.addEventListener('load', () => {
        try {
          if (this.status < 200 || this.status >= 300) {
            fail(state);
            return;
          }
          if (this.responseType === 'json') remember(state, this.response);
          else if (!this.responseType || this.responseType === 'text') {
            rememberText(state, this.responseText);
          } else fail(state);
        } catch (_) { fail(state); }
      }, { once: true });
      this.addEventListener('error', () => fail(state), { once: true });
      this.addEventListener('abort', () => fail(state), { once: true });
      try {
        return originalSend.apply(this, args);
      } catch (error) {
        fail(state);
        throw error;
      }
    };
  }
})()
