// Runs in the simulator only: does the app keep working while another one is open? The build machine opens the settings app and later comes back.
localStorage.setItem('tt.gkey', 'TEST'); localStorage.setItem('tt.listen', 'pods');
(() => {
  const send = m => webkit.messageHandlers.sound.postMessage(m), say = t => send({ do: 'print', text: String(t) }), wait = s => new Promise(r => setTimeout(r, s * 1000)); let got = 0, sent = 0, beats = 0;
  addEventListener('error', e => say('ERROR ' + e.message)); addEventListener('unhandledrejection', e => say('ERROR ' + (e.reason && e.reason.message)));
  window.WebSocket = class extends EventTarget {
    constructor(url) { super(); this.readyState = 0; this.bufferedAmount = 0; setTimeout(() => { this.readyState = 1; this.fire('open', {}); }, 100); }
    fire(k, d) { const e = Object.assign(new Event(k), d); this.dispatchEvent(e); if (this['on' + k]) this['on' + k](e); }
    give(o) { this.fire('message', { data: JSON.stringify(o) }); }
    send(t) {
      if (/"setup"/.test(t)) return setTimeout(() => this.give({ setupComplete: {} }), 100);
      if (++sent % 7 === 0) { this.give({ serverContent: { inputTranscription: { text: ' ja', languageCode: 'de' } } }); this.give({ serverContent: { outputTranscription: { text: ' yes' } } }); }
    }
    close() { this.readyState = 3; }
  };
  Object.assign(window.WebSocket, { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 });
  addEventListener('load', async () => {
    const real = window.shellEvent; window.shellEvent = (k, v) => { if (k === 'pcm') got++; real(k, v); };
    await wait(1.5); document.getElementById('go').click(); setInterval(() => beats++, 100); const t0 = Date.now(); let last = [0, 0, 0];
    const line = () => { const s = [got, sent, beats]; say(`${Math.round((Date.now() - t0) / 1000)} s, ${document.visibilityState}: ${s.map((x, i) => x - last[i]).join(' / ')} pieces heard / sent / beats of the clock`); last = s; };
    let told = Date.now(); const hear = window.shellEvent; window.shellEvent = (k, v) => { hear(k, v); if (Date.now() - told > 4900) { told = Date.now(); line(); } };      // counts by the arriving sound, not by a clock that may stop
    await wait(8); say('AWAY');
  });
})();
