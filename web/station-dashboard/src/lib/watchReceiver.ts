// Both local receivers use the same visibility, freshness and reconnect rules.
// A slow tab drops old frames. Leaving the page releases the station reader.
export function watchReceiver<T extends { status: string; time?: number }>(
  name: 'radar' | 'gps',
  update: (frame?: T) => void,
  stationChanged: () => void,
  stationTime: () => number,
) {
  let source: EventSource | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  let backoff = 1500;
  function close() {
    clearTimeout(timer);
    source?.close();
    source = undefined;
  }
  function reconnect() {
    close();
    update(undefined);
    timer = setTimeout(connect, backoff);
    backoff = Math.min(backoff * 2, 12000);
  }
  function connect() {
    close();
    if (document.hidden) return;
    const connection = new EventSource('/dashboard/' + name);
    source = connection;
    // The server checks login on each event. Expiry can also happen while a
    // tab is asleep, in which case the next GET is rejected before opening.
    connection.addEventListener('expired', () => {
      if (source !== connection) return;
      // A password update replaces the cookie in this browser. Retry with
      // the new cookie if the state refresh still reports the same account.
      reconnect();
      stationChanged();
    });
    connection.addEventListener('station', stationChanged);
    connection.addEventListener('frame', (event) => {
      if (source !== connection) return;
      let frame: T;
      try {
        frame = JSON.parse((event as MessageEvent).data);
      } catch {
        return reconnect();
      }
      clearTimeout(timer);
      backoff = 1500;
      const age = frame.time === undefined ? 0 : Math.max(0, stationTime() - frame.time);
      update(age < 5000 ? frame : undefined);
      timer = setTimeout(reconnect, Math.max(500, 5200 - age));
    });
    connection.onerror = () => {
      if (source !== connection) return;
      if (connection.readyState === EventSource.CLOSED) stationChanged();
      reconnect();
    };
    timer = setTimeout(reconnect, 6000);
  }
  function visibility() {
    if (document.hidden) {
      close();
      update(undefined);
    } else {
      stationChanged();
      connect();
    }
  }
  document.addEventListener('visibilitychange', visibility);
  connect();
  return () => {
    document.removeEventListener('visibilitychange', visibility);
    close();
  };
}
