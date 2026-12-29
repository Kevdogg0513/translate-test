// Runs in the simulator only: stands in for Google and keeps what the app really recorded. The build machine leads the sound that the app plays back into the
// simulator's microphone, so this checks playing and recording at the same time.
localStorage.setItem('tt.gkey', 'TEST'); localStorage.setItem('tt.listen', 'pods');
(() => {
  const send = m => webkit.messageHandlers.sound.postMessage(m), say = t => send({ do: 'print', text: String(t) }), wait = s => new Promise(r => setTimeout(r, s * 1000)), kept = [], $ = id => document.getElementById(id);
  addEventListener('error', e => say('ERROR ' + e.message)); addEventListener('unhandledrejection', e => say('ERROR ' + (e.reason && e.reason.message)));
  window.WebSocket = class extends EventTarget {
    constructor(url) { super(); this.readyState = 0; this.bufferedAmount = 0; this.url = url; setTimeout(() => { this.readyState = 1; this.fire('open', {}); }, 100); }
    fire(k, d) { const e = Object.assign(new Event(k), d); this.dispatchEvent(e); if (this['on' + k]) this['on' + k](e); }
    give(o) { this.fire('message', { data: JSON.stringify(o) }); }
    send(t) {
      if (/"setup"/.test(t)) { setTimeout(() => this.give({ setupComplete: {} }), 100);
        const go = () => { if (this.readyState !== 1) return; this.give({ serverContent: { inputTranscription: { text: ' ja', languageCode: 'de' } } }); this.give({ serverContent: { outputTranscription: { text: ' yes' } } }); setTimeout(go, 700); }; setTimeout(go, 1500); return; }
      const m = /"data":"([^"]+)"/.exec(t); if (m) kept.push(m[1]);
    }
    close() { this.readyState = 3; }
  };
  Object.assign(window.WebSocket, { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 });
  const samples = b => new Int16Array(Uint8Array.from(atob(b), c => c.charCodeAt(0)).buffer);
  const level = from => { let s = 0, n = 0; for (const b of kept.slice(from)) for (const x of samples(b)) { s += x * x; n++; } return `${(n / 16000).toFixed(1)} s at ${n ? (10 * Math.log10(s / n / 32768 ** 2 + 1e-12)).toFixed(0) : '-'} dB`; };
  let told = 0; const news = () => { for (; told < logLines.length; told++) if (!/stream:/.test(logLines[told])) say('  ' + logLines[told]); };
  const part = async (name, s, act) => { const from = kept.length; if (act) act(); await wait(s); news(); say(`${name}: ${level(from)} | ${$('facts').innerText.replace(/\s*\n\s*/g, ' ')} | ${$('status').textContent}`); };
  addEventListener('load', async () => {
    await wait(1.5); say('page ' + $('ver').textContent + ', ' + navigator.userAgent);
    const b = await (await fetch('check/de.wav')).arrayBuffer(), v = new DataView(b); let at = 12; while (v.getUint32(at) !== 0x64617461) at += 8 + v.getUint32(at + 4, true);
    const speech = new Resampler(SR, 24000).push(Float32Array.from(new Int16Array(b.slice(at + 8, at + 8 + v.getUint32(at + 4, true))), x => x / 32768)).slice();
    const talk = () => { for (let i = 0; i < speech.length; i += 6000) { const x = speech.slice(i, i + 6000); send({ do: 'play', pcm: toBase64(new Uint8Array(x.buffer)) }); } };
    const go = async () => { const n = kept.length, t = Date.now(); $('go').click(); for (let i = 0; i < 200 && kept.length === n; i++) await wait(0.05); say(`first sound ${Date.now() - t} ms after the tap`); };
    await go(); await part('quiet', 2); const from = kept.length; await part('speech', 9, talk); const end = kept.length;
    await part('phone call', 6, () => send({ do: 'interrupt' })); await part('speech after the call', 9, talk);
    await part('out loud', 5, () => send({ do: 'open', way: 'loud' })); await part('speech out loud, should be removed', 9, talk);
    await part('earpiece', 4, () => send({ do: 'open', way: 'ear' })); await part('back to AirPods', 4, () => send({ do: 'open', way: 'pods' })); await part('speech at the end', 9, talk);
    $('go').click(); for (let i = 0; i < 300 && $('goText').textContent !== 'Start listening'; i++) await wait(0.1); news(); await wait(1);
    await go(); await part('started again', 3); await part('speech once more', 9, talk); $('go').click(); await wait(1);
    for (const t of kept.slice(from, end)) say('PCM ' + t); say('END');
  });
})();
