// Runs in the simulator only: stands in for Google and keeps what the app really recorded. The build machine plays a recording into the simulator's microphone.
localStorage.setItem('tt.gkey', 'TEST'); localStorage.setItem('tt.listen', 'pods');
(() => {
  const send = m => webkit.messageHandlers.sound.postMessage(m), say = t => send({ do: 'print', text: String(t) }), wait = s => new Promise(r => setTimeout(r, s * 1000)), kept = []; let all = 0;
  addEventListener('error', e => say('ERROR ' + e.message)); addEventListener('unhandledrejection', e => say('ERROR ' + (e.reason && e.reason.message)));
  window.WebSocket = class extends EventTarget {
    constructor(url) { super(); this.readyState = 0; this.bufferedAmount = 0; this.url = url; setTimeout(() => { this.readyState = 1; this.fire('open', {}); }, 100); }
    fire(k, d) { const e = Object.assign(new Event(k), d); this.dispatchEvent(e); if (this['on' + k]) this['on' + k](e); }
    give(o) { this.fire('message', { data: JSON.stringify(o) }); }
    send(t) {
      if (/"setup"/.test(t)) { setTimeout(() => this.give({ setupComplete: {} }), 100);
        const go = () => { if (this.readyState !== 1) return; this.give({ serverContent: { inputTranscription: { text: ' ja', languageCode: 'de' } } }); this.give({ serverContent: { outputTranscription: { text: ' yes' } } }); setTimeout(go, 700); }; setTimeout(go, 1500); return; }
      const m = /"data":"([^"]+)"/.exec(t); if (!m) return; all += m[1].length * 3 / 8; kept.push(m[1]);
    }
    close() { this.readyState = 3; }
  };
  Object.assign(window.WebSocket, { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 });
  const samples = b => { const u = Uint8Array.from(atob(b), c => c.charCodeAt(0)); return new Int16Array(u.buffer); };
  const level = from => { let s = 0, n = 0; for (const b of kept.slice(from)) for (const x of samples(b)) { s += x * x; n++; } return `${(n / 16000).toFixed(1)} s at ${n ? (10 * Math.log10(s / n / 32768 ** 2 + 1e-12)).toFixed(0) : '-'} dB`; };
  const tone = (hz, s) => { const n = 24000 * s, f = new Float32Array(n); for (let i = 0; i < n; i++) f[i] = 0.3 * Math.sin(2 * Math.PI * hz * i / 24000); const u = new Uint8Array(f.buffer); let t = ''; for (let i = 0; i < u.length; i += 8192) t += String.fromCharCode(...u.subarray(i, i + 8192)); return btoa(t); };
  let told = 0; const news = () => { for (; told < logLines.length; told++) if (!/stream:/.test(logLines[told])) say('  ' + logLines[told]); };
  const part = async (name, s, act) => { const from = kept.length; if (act) act(); await wait(s); news(); say(`${name}: ${level(from)} | ${document.getElementById('facts').innerText.replace(/\s*\n\s*/g, ' ')} | ${document.getElementById('status').textContent}`); };
  addEventListener('load', async () => {
    await wait(1.5); say('page ' + document.getElementById('ver').textContent + ', ' + navigator.userAgent); document.getElementById('go').click();
    for (let i = 0; i < 100 && !kept.length; i++) await wait(0.1);
    say('PLAY'); await part('recording', 18); const mark = kept.length;
    await part('voice while recording', 3, () => send({ do: 'play', pcm: tone(1000, 2) })); const end = kept.length;
    await part('phone call', 6, () => send({ do: 'interrupt' }));
    await part('earpiece', 4, () => send({ do: 'open', way: 'ear' }));
    await part('voice in the earpiece', 3, () => send({ do: 'play', pcm: tone(1500, 2) }));
    await part('out loud', 5, () => send({ do: 'open', way: 'loud' }));
    await part('voice out loud', 3, () => send({ do: 'play', pcm: tone(2000, 2) }));
    await part('back to AirPods', 4, () => send({ do: 'open', way: 'pods' }));
    await part('stopped', 3, () => document.getElementById('go').click()); for (let i = 0; i < 200 && document.getElementById('goText').textContent !== 'Start listening'; i++) await wait(0.1);
    await part('started again', 5, () => document.getElementById('go').click());
    const text = kept.slice(0, end); for (const t of text) say('PCM ' + t);
    say('END');
  });
})();
