// Runs all models off the main thread so the microphone never stalls.
import { pipeline, env, Tensor } from 'https://cdn.jsdelivr.net/npm/@huggingface/transformers@3.8.1';

// Our own converted models live in this repo under models/; others come from Hugging Face.
env.allowLocalModels = true;
env.localModelPath = new URL('models/', self.location.href).href;

const MT_MODELS = { de: 'Xenova/opus-mt-de-en', ko: 'Xenova/opus-mt-ko-en', hr: 'opus-mt-zls-en' };
const NAMES = { de: 'German', hr: 'Croatian', ko: 'Korean', en: 'English' };

let asr = null, asrDevice = 'wasm';
const mt = {}, mtLoading = {};

const post = (type, data = {}) => self.postMessage({ type, ...data });

function progress(label) {
  const files = {};
  return p => {
    if (p.status === 'progress' && p.total) {
      files[p.file] = [p.loaded, p.total];
      let l = 0, t = 0; for (const [a, b] of Object.values(files)) { l += a; t += b; }
      post('progress', { label, loaded: l, total: t });
    }
  };
}

async function loadASR(model, device) {
  const t0 = performance.now();
  const dtype = device === 'webgpu' ? { encoder_model: 'fp16', decoder_model_merged: 'q4' } : 'q8';
  asr = await pipeline('automatic-speech-recognition', model, { device, dtype, progress_callback: progress('speech model') });
  asrDevice = device;
  post('ready', { model, device, ms: performance.now() - t0 });
}

function loadMT(lang) {
  if (mt[lang] || !MT_MODELS[lang]) return mtLoading[lang] || Promise.resolve(mt[lang]);
  if (!mtLoading[lang]) {
    const t0 = performance.now();
    // Our converted Croatian model trips an onnxruntime graph optimisation; 'basic' avoids it.
    const session_options = lang === 'hr' ? { graphOptimizationLevel: 'basic' } : undefined;
    mtLoading[lang] = pipeline('translation', MT_MODELS[lang], { device: 'wasm', dtype: 'q8', session_options, progress_callback: progress(`${NAMES[lang]} translator`) })
      .then(p => { mt[lang] = p; post('log', { text: `[mt-load] ${NAMES[lang]} translator ready in ${((performance.now() - t0) / 1000).toFixed(2)} s` }); return p; })
      .catch(e => { post('log', { text: `[mt-load] FAILED ${lang}: ${e.message || e}` }); delete mtLoading[lang]; return null; });
  }
  return mtLoading[lang];
}

// Encode the audio once, then reuse it for language detection and every decode.
async function encode(audio) {
  const { processor, model } = asr;
  const { input_features } = await processor(audio);
  const sess = model.sessions['model'];
  const feeds = {}; feeds[sess.inputNames[0]] = input_features.ort_tensor;
  const res = await sess.run(feeds);
  const encoder_outputs = new Tensor(res[sess.outputNames[0]]);
  return { input_features, encoder_outputs };
}

// Whisper often labels Croatian as Bosnian or Serbian; count those as Croatian.
let lastLang = null;
const ALIASES = { hr: ['hr', 'bs', 'sr'] };

async function detectLanguage(enc, candidates) {
  const { model } = asr;
  const sot = model.generation_config.decoder_start_token_id;
  const decoder_input_ids = new Tensor('int64', BigInt64Array.from([BigInt(sot)]), [1, 1]);
  const out = await model({ encoder_outputs: enc.encoder_outputs, decoder_input_ids });
  const logits = out.logits.data;
  const l2id = model.generation_config.lang_to_id;
  const raw = [];
  for (const c of candidates) for (const a of (ALIASES[c] || [c])) raw.push([c, logits[l2id[`<|${a}|>`]]]);
  const max = Math.max(...raw.map(r => r[1]));
  const probs = {};
  let sum = 0;
  for (const [c, v] of raw) { const e = Math.exp(v - max); probs[c] = (probs[c] || 0) + e; sum += e; }
  for (const c in probs) probs[c] /= sum;
  // Priors: English must clearly win before we skip it, and conversations rarely switch language.
  if (probs.en != null) probs.en *= 0.35;
  if (lastLang && probs[lastLang] != null) probs[lastLang] *= 1.6;
  const tot = Object.values(probs).reduce((a, b) => a + b, 0);
  for (const c in probs) probs[c] /= tot;
  const lang = Object.entries(probs).sort((a, b) => b[1] - a[1])[0][0];
  return { lang, probs };
}

async function decode(enc, language, task) {
  const { model, tokenizer } = asr;
  const ids = await model.generate({ inputs: enc.input_features, encoder_outputs: enc.encoder_outputs, language, task, max_new_tokens: 128 });
  return tokenizer.batch_decode(ids, { skip_special_tokens: true })[0].trim();
}

// Translate sentence by sentence: these models drop sentences when given several at once.
// Glossary: names/terms are swapped for numbers the models copy unchanged, then swapped back.
let glossary = []; // [{ out, forms: [lowercase strings] }]
const CODES = ['7351', '4862', '5937', '6148', '8273', '9314', '3627', '2759'];
function protect(text) {
  const used = [];
  for (const g of glossary) {
    for (const f of g.forms) {
      const re = new RegExp(`(^|[^\\p{L}])(${f.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')})(?=$|[^\\p{L}])`, 'giu');
      if (re.test(text) && used.length < CODES.length) {
        const code = CODES[used.length]; used.push([code, g.out]);
        text = text.replace(re, `$1${code}`);
      }
    }
  }
  return { text, used };
}
const restore = (text, used) => used.reduce((t, [code, out]) => t.split(code).join(out), text);

async function translateText(m, raw) {
  const { text, used } = protect(raw);
  const parts = text.match(/[^.!?。？！]+[.!?。？！]*\s*/g)?.map(x => x.trim()).filter(Boolean) || [text];
  const out = [];
  for (const p of parts) out.push((await m(p, { max_new_tokens: 200 }))[0].translation_text.trim().replace(/^[-–]\s*/, ''));
  return restore(out.join(' '), used);
}

const LANG_WORD = { de: 'german', hr: 'croatian', ko: 'korean', en: 'english' };

const encCache = new Map(); // id -> encoded audio, kept briefly for background originals

async function process(id, audio, candidates, forced) {
  const t = { start: performance.now() };
  const enc = await encode(audio);
  t.encode = performance.now();
  let lang, probs = {};
  if (forced) lang = forced;
  else ({ lang, probs } = await detectLanguage(enc, candidates));
  t.detect = performance.now();
  post('detected', { id, lang, probs });
  if (!forced) lastLang = lang;
  const word = LANG_WORD[lang] || lang;

  if (lang === 'en') {
    const original = await decode(enc, 'english', 'transcribe');
    t.end = performance.now();
    post('result', { id, lang, probs, original, english: '', skip: true, t });
    return;
  }

  let original = '', english = '';
  if (MT_MODELS[lang]) {
    original = await decode(enc, word, 'transcribe'); t.asr = performance.now();
    post('partial', { id, lang, original });
    const m = await loadMT(lang);
    english = m && original ? await translateText(m, original)
                            : await decode(enc, word, 'translate');
  } else {
    // No browser translator for this language: Whisper translates straight to English.
    english = await decode(enc, word, 'translate'); t.asr = performance.now();
    encCache.set(id, { enc, word });
    if (encCache.size > 6) encCache.delete(encCache.keys().next().value);
  }
  t.end = performance.now();
  post('result', { id, lang, probs, original, english, t, needOriginal: !MT_MODELS[lang] });
}

// Background: fill in the original text for languages that were translated directly.
async function original(id) {
  const c = encCache.get(id); if (!c) return;
  encCache.delete(id);
  post('original', { id, original: await decode(c.enc, c.word, 'transcribe') });
}

let busy = Promise.resolve();
self.onmessage = e => {
  const m = e.data;
  busy = busy.then(async () => {
    try {
      if (m.type === 'glossary') glossary = m.items;
      else if (m.type === 'load') { await loadASR(m.model, m.device); loadMT('de'); }
      else if (m.type === 'process') await process(m.id, m.audio, m.candidates, m.forced);
      else if (m.type === 'original') await original(m.id);
      else if (m.type === 'mt') {
        const t0 = performance.now();
        const tr = await loadMT(m.lang);
        const english = tr ? await translateText(tr, m.text) : '';
        post('mtResult', { id: m.id, english, ms: performance.now() - t0, missing: !tr });
      }
    } catch (err) {
      post('error', { id: m.id, where: m.type, message: String(err && err.message || err) });
    }
  });
};
