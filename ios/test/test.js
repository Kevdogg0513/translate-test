// Runs in the simulator only: stands in for Google and presses Start.
localStorage.setItem('tt.gkey', 'TEST'); localStorage.setItem('tt.listen', 'pods');
(() => {
  const say = t => webkit.messageHandlers.sound.postMessage({ do: 'print', text: String(t) }), seen = { sent: 0 };
  addEventListener('error', e => say('ERROR ' + e.message)); addEventListener('unhandledrejection', e => say('ERROR ' + (e.reason && e.reason.message)));
  const tone = (() => { const n = 12000, u = new Uint8Array(2 * n), v = new DataView(u.buffer); for (let i = 0; i < n; i++) v.setInt16(2 * i, 6000 * Math.sin(i / 6), true); let s = ''; for (const c of u) s += String.fromCharCode(c); return btoa(s); })();
  window.WebSocket = class extends EventTarget {
    constructor(url) { super(); this.readyState = 0; this.bufferedAmount = 0; this.url = url; setTimeout(() => { this.readyState = 1; this.fire('open', {}); }, 100); }
    fire(k, d) { const e = Object.assign(new Event(k), d); this.dispatchEvent(e); if (this['on' + k]) this['on' + k](e); }
    give(o) { this.fire('message', { data: JSON.stringify(o) }); }
    send(t) {
      if (/"setup"/.test(t)) { say('setup'); setTimeout(() => this.give({ setupComplete: {} }), 100); let n = 0;
        const go = () => { if (++n > 12 || this.readyState !== 1) return; this.give({ serverContent: { inputTranscription: { text: n % 4 ? ' Hallo' : ' zusammen.', languageCode: 'de' } } }); this.give({ serverContent: { outputTranscription: { text: n % 4 ? ' hello' : ' everyone.' }, modelTurn: { parts: [{ inlineData: { mimeType: 'audio/pcm;rate=24000', data: tone } }] } } }); setTimeout(go, 500); }; setTimeout(go, 2500); }
      else seen.sent += t.length;
    }
    close() { this.readyState = 3; }
  };
  Object.assign(window.WebSocket, { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 });
  addEventListener('load', () => setTimeout(() => { say('page ' + document.getElementById('ver').textContent + ', ' + location.href + ', ' + innerWidth + ' x ' + innerHeight + ', top ' + getComputedStyle(document.documentElement).getPropertyValue('padding-top')); document.getElementById('go').click(); }, 1500));
  setTimeout(() => {
    say('facts ' + document.getElementById('facts').innerText.replace(/\n/g, ' ') + ' | status ' + document.getElementById('status').textContent + ' | sent ' + seen.sent);
    say('opens until ' + (mic.until ? new Date(mic.until).toISOString() : '-')); say('lines ' + [...document.querySelectorAll('.en')].map(e => e.textContent).join(' / ')); say(logLines.join('\n')); say('END');
  }, 16000);
})();
