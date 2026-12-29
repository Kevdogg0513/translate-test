// Runs in the simulator only: the website can't be reached, so the copy inside the app has to do.
(() => {
  const say = t => webkit.messageHandlers.sound.postMessage({ do: 'print', text: t }); addEventListener('error', e => say('copy ERROR ' + e.message));
  addEventListener('load', () => setTimeout(async () => {
    let stored = 'fails'; try { localStorage.setItem('x', 'works'); stored = localStorage.getItem('x'); } catch (e) { stored = e.message; }
    const net = await fetch('version.json?' + Date.now()).then(r => r.text(), e => e.message);
    say(`copy ${document.getElementById('ver').textContent}, ${location.href}, storage ${stored}, secure ${isSecureContext}, network ${net}, app ${!!shell} END`);
  }, 1500));
})();
