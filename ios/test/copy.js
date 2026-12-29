// Runs in the simulator only: the website can't be reached.
addEventListener('load', () => setTimeout(() => webkit.messageHandlers.sound.postMessage({ do: 'print', text: `copy ${document.getElementById('ver').textContent}, ${location.href}, storage ${(() => { localStorage.setItem('x', 'works'); return localStorage.getItem('x'); })()}, secure ${isSecureContext}, app ${!!shell} END` }), 1500));
