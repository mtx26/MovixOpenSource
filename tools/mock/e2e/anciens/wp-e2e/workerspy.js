(() => {
  const Real = window.Worker;
  window.Worker = function (url, opts) {
    const w = new Real(url, opts);
    let lastMaster = '';
    const post = w.postMessage.bind(w);
    w.postMessage = (msg, ...rest) => {
      if (msg?.type === 'master-state') {
        const k = Math.floor(Date.now() / 1000);
        if (k !== lastMaster) { lastMaster = k; console.debug(`WRK in master isPlaying=${msg.state.isPlaying} pos=${(+msg.state.position).toFixed(2)} upd=${msg.state.updatedAt % 100000}`); }
      } else if (msg?.type === 'schedule') console.debug(`WRK in schedule ${msg.event.action} pos=${(+msg.event.position).toFixed(2)} at=${msg.event.scheduledAt % 100000} now=${Date.now() % 100000}`);
      else if (msg?.type && msg.type !== 'local-state' && msg.type !== 'probe-result') console.debug(`WRK in ${msg.type} ${msg.mode ?? ''}`);
      return post(msg, ...rest);
    };
    w.addEventListener('message', (e) => {
      const d = e.data;
      if (d?.type === 'command' && d.action !== 'setPlaybackRate') console.debug(`WRK out ${d.action} ${d.value ?? ''}`);
      else if (d?.type === 'engine') console.debug(`WRK engine ${d.implementation}`);
    });
    return w;
  };
  window.Worker.prototype = Real.prototype;
})();
