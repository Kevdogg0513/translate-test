// Runs in the simulator only: shows the screens one after the other for pictures.
localStorage.setItem('tt.gkey', 'TEST'); localStorage.setItem('tt.listen', 'pods');
(() => {
  const say = t => webkit.messageHandlers.sound.postMessage({ do: 'print', text: String(t) }), wait = s => new Promise(r => setTimeout(r, s * 1000)), $ = id => document.getElementById(id);
  const talk = [['Er sagt, der Zug nach Rosenheim fährt heute von Gleis 11.', 'He says the train to Rosenheim leaves from track 11 today.'], ['Wo wollen Sie denn hin?', 'Where do you want to go?'], ['Zum Marienplatz müssen Sie die S-Bahn nehmen, zwei Stationen.', 'For Marienplatz, you need to take the S-Bahn, two stops.']];
  const tone = (() => { const n = 12000, u = new Uint8Array(2 * n), v = new DataView(u.buffer); for (let i = 0; i < n; i++) v.setInt16(2 * i, 5000 * Math.sin(i / 9) * (0.4 + 0.6 * Math.abs(Math.sin(i / 1700))), true); let s = ''; for (const c of u) s += String.fromCharCode(c); return btoa(s); })();
  window.WebSocket = class extends EventTarget {
    constructor() { super(); this.readyState = 0; this.bufferedAmount = 0; setTimeout(() => { this.readyState = 1; this.fire('open', {}); }, 100); }
    fire(k, d) { const e = Object.assign(new Event(k), d); this.dispatchEvent(e); if (this['on' + k]) this['on' + k](e); }
    give(c) { this.fire('message', { data: JSON.stringify({ serverContent: c }) }); }
    async send(t) {
      if (!/"setup"/.test(t)) return; await wait(0.1); this.fire('message', { data: '{"setupComplete":{}}' }); await wait(1.5);
      for (const [o, e] of talk) { const a = o.split(' '), b = e.split(' '); for (let i = 0; i < Math.max(a.length, b.length); i += 2) { if (i < a.length) this.give({ inputTranscription: { text: ' ' + a.slice(i, i + 2).join(' '), languageCode: 'de' } }); this.give({ outputTranscription: { text: ' ' + b.slice(i, i + 2).join(' ') }, modelTurn: { parts: [{ inlineData: { mimeType: 'audio/pcm;rate=24000', data: tone } }] } }); await wait(0.35); } }
    }
    close() { this.readyState = 3; }
  };
  Object.assign(window.WebSocket, { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 });
  addEventListener('load', async () => {
    await wait(2); say('SHOT 1'); await wait(5); $('go').click(); await wait(8); say('SHOT 2'); await wait(5); $('facts').click(); await wait(1); say('SHOT 3'); await wait(5); $('howDone').click(); await wait(0.3); $('gear').click(); await wait(1); say('SHOT 4'); await wait(5); say('END');
  });
})();
