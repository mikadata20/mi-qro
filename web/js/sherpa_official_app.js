// Bridge between Sherpa-ONNX WebAssembly and Flutter Dart application
// Handles VFS initialization, audio chunk feeding, and IndexedDB model caching.

var Module = window.Module = window.Module || {};

Module.locateFile = function(path, scriptDirectory = '') {
  if (path.endsWith('.wasm')) {
    return '/wasm/' + path.replace(/^\/?wasm\//, '');
  }
  return scriptDirectory ? (scriptDirectory + path) : path;
};

let recognizer = null;
let recognizerStream = null;
let isRecognizerReady = false;
let isWasmLoaded = false;
let initializationError = '';
let lastResult = '';
const SAMPLE_RATE = 16000;

Module.printErr = function(text) {
  console.error('[Sherpa WASM Error]', text);
  if (!initializationError && text) {
    initializationError = String(text);
  }
};

Module.onAbort = function(what) {
  console.error('[Sherpa WASM Aborted]', what);
  initializationError = 'WASM aborted: ' + String(what || 'unknown');
};

Module.onRuntimeInitialized = function() {
  console.log('[Sherpa] WASM runtime initialized.');
  isWasmLoaded = true;
};

window.isWasmModuleLoaded = () => isWasmLoaded;
window.getOfficialSherpaError = () => initializationError;
window.isOfficialSherpaReady = () => isRecognizerReady;

let isWasmScriptInjected = false;
window.loadSherpaWasmRuntime = function() {
  if (isWasmScriptInjected || isWasmLoaded) return;
  isWasmScriptInjected = true;
  const s = document.createElement('script');
  s.src = '/js/sherpa-onnx-wasm-main-asr.js';
  s.async = true;
  s.onerror = function() {
    isWasmScriptInjected = false;
    initializationError = 'Failed to load Sherpa WebAssembly runtime script.';
    console.error('[Sherpa]', initializationError);
  };
  document.head.appendChild(s);
};

// Write asset bytes directly into Emscripten Virtual File System (VFS)
window.writeSherpaAssetToVFS = function(filename, bytes) {
  try {
    const cleanName = filename.replace(/^(\.\/|\/)/, '');
    const fullPath = '/' + cleanName;

    // 1. Emscripten Module.FS API
    if (Module.FS && Module.FS.writeFile) {
      try {
        if (Module.FS.analyzePath && Module.FS.analyzePath(fullPath).exists) {
          Module.FS.unlink(fullPath);
        }
      } catch (_) {}
      Module.FS.writeFile(fullPath, bytes);
      return true;
    }

    // 2. Emscripten FS_createDataFile / FS_unlink API
    if (Module.FS_createDataFile) {
      if (Module.FS_unlink) {
        try { Module.FS_unlink(fullPath); } catch (_) {}
      }
      Module.FS_createDataFile('/', cleanName, bytes, true, true, true);
      return true;
    }

    console.error('[Sherpa] No VFS API available on Module!');
    return false;
  } catch (e) {
    console.error(`[Sherpa] Failed to write ${filename} to VFS:`, e);
    return false;
  }
};

// Initialize the Sherpa OnlineRecognizer
window.initSherpaRecognizer = function(modelFilename, tokensFilename) {
  window.loadSherpaWasmRuntime();
  const cleanM = (modelFilename || 'zipformer_p_arabic_v3.int8.onnx').replace(/^(\.\/|\/)/, '');
  const cleanT = (tokensFilename || 'quran_tokens.txt').replace(/^(\.\/|\/)/, '');

  const fullM = '/' + cleanM;
  const fullT = '/' + cleanT;

  function cleanupVFS() {
    if (Module.FS && Module.FS.unlink) {
      try {
        if (Module.FS.analyzePath && Module.FS.analyzePath(fullM).exists) Module.FS.unlink(fullM);
      } catch (_) {}
    } else if (Module.FS_unlink) {
      try { Module.FS_unlink(fullM); } catch (_) {}
    }
  }

  try {
    Module.modelPath = fullM;
    Module.tokensPath = fullT;

    recognizer = createOnlineRecognizer(Module);
    if (!recognizer || !recognizer.handle) {
      throw new Error('OnlineRecognizer handle is invalid');
    }
    isRecognizerReady = true;
    console.log('[Sherpa] Recognizer created successfully.');

    // Release 72MB VFS memory immediately after C++ engine loads weights into memory
    cleanupVFS();
    return true;
  } catch (e) {
    console.error('[Sherpa] Failed to create recognizer:', e);
    cleanupVFS();
    return false;
  }
};

function primeRecognizer() {
  if (recognizer && recognizerStream) {
    const priming = new Float32Array(4800); // 300ms silence
    recognizerStream.acceptWaveform(SAMPLE_RATE, priming);
    while (recognizer.isReady(recognizerStream)) {
      recognizer.decode(recognizerStream);
    }
  }
}

// Feed audio samples from Dart AudioProcessor into the Sherpa recognizer
window.feedSherpaAudioChunk = function(chunk, isFinal) {
  if (!chunk) return;
  let samples = chunk;
  if (!(samples instanceof Float32Array)) {
    if (samples && samples.buffer) {
      samples = new Float32Array(samples.buffer, samples.byteOffset || 0, samples.length);
    } else {
      samples = new Float32Array(chunk);
    }
  }
  if (!samples || samples.length === 0) return;

  if (!isRecognizerReady || !recognizer) return;

  if (!recognizerStream) {
    recognizerStream = recognizer.createStream();
    primeRecognizer();
  }

  recognizerStream.acceptWaveform(SAMPLE_RATE, samples);

  if (isFinal) {
    try {
      recognizerStream.inputFinished();
    } catch (_) {}
  }

  while (recognizer.isReady(recognizerStream)) {
    recognizer.decode(recognizerStream);
  }

  const isEndpoint = recognizer.isEndpoint(recognizerStream);
  const fullResult = recognizer.getResult(recognizerStream);
  const resultText = (fullResult && fullResult.text) ? fullResult.text : '';

  if (resultText && resultText !== lastResult) {
    lastResult = resultText;
    if (window.dartSherpaOnResult) {
      window.dartSherpaOnResult(JSON.stringify(fullResult), false);
    }
  }

  if ((isEndpoint || isFinal) && window.dartSherpaOnResult) {
    window.dartSherpaOnResult(JSON.stringify(fullResult), true);
  }
};
globalThis.feedSherpaAudioChunk = window.feedSherpaAudioChunk;

window.resetOfficialSherpaBuffer = function() {
  if (recognizer && recognizerStream) {
    recognizer.reset(recognizerStream);
    primeRecognizer();
  }
  lastResult = '';
};

// --- IndexedDB Caching ---
var DB_NAME = window.SHERPA_DB_NAME || 'SherpaModelDB';
var STORE_NAME = 'models';

function openDB() {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = (e) => {
      const db = e.target.result;
      if (!db.objectStoreNames.contains(STORE_NAME)) db.createObjectStore(STORE_NAME);
    };
    req.onsuccess = (e) => resolve(e.target.result);
    req.onerror = (e) => reject(e.target.error);
  });
}

async function getCachedModel(url) {
  try {
    const db = await openDB();
    return new Promise((resolve) => {
      const tx = db.transaction(STORE_NAME, 'readonly');
      const req = tx.objectStore(STORE_NAME).get(url);
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => resolve(null);
    });
  } catch (_) {
    return null;
  }
}

function extractModelFilename(url) {
  const defaultFile = 'zipformer_p_arabic_v3.int8.onnx';
  if (!url) return defaultFile;
  try {
    const u = new URL(url, window.location.origin);
    const param = u.searchParams.get('model');
    if (param && param.endsWith('.onnx')) return param.split('/').pop();
    const lastSeg = u.pathname.split('/').filter(Boolean).pop();
    if (lastSeg && lastSeg.endsWith('.onnx')) return lastSeg;
  } catch (_) {}
  return defaultFile;
}

async function cacheModel(url, buffer) {
  try {
    const db = await openDB();
    await new Promise((resolve) => {
      const timer = setTimeout(resolve, 2500);
      const done = () => {
        clearTimeout(timer);
        resolve();
      };
      const tx = db.transaction(STORE_NAME, 'readwrite');
      tx.oncomplete = done;
      tx.onerror = done;
      tx.onabort = done;
      tx.objectStore(STORE_NAME).put(buffer, url);
    });
    if (navigator.storage && navigator.storage.persist) {
      navigator.storage.persist().catch(() => {});
    }
  } catch (_) {}
}

// Check if model already exists locally in IndexedDB (> 50MB)
window.isSherpaModelCached = async function(modelFilename) {
  try {
    const filename = modelFilename || 'zipformer_p_arabic_v3.int8.onnx';
    const keys = [
      '/download-model?model=' + filename,
      '/model/' + filename,
    ];
    for (const key of keys) {
      const cached = await getCachedModel(key);
      if (cached && cached.byteLength > 50000000) {
        return true;
      }
    }
    return false;
  } catch (_) {
    return false;
  }
};

// --- Progress Reporting to Flutter ---
function reportSherpaModelProgress(loaded, total) {
  const currentTotal = (total && total > 0) ? total : 72705392;
  const fraction = Math.min(1.0, Math.max(0.0, loaded / currentTotal));
  if (typeof window.dartOnModelDownloadProgress === 'function') {
    try {
      window.dartOnModelDownloadProgress(loaded, currentTotal, fraction);
    } catch (_) {}
  }
}
window.reportSherpaModelProgress = reportSherpaModelProgress;

function buildCandidateUrls(url, filename) {
  const candidates = [];
  const encoded = encodeURIComponent(filename);
  if (url && !url.includes('pythonanywhere') && !url.includes('tathbeet')) {
    candidates.push(url);
  }
  candidates.push('/model/' + encoded);
  candidates.push('/download-model?model=' + encoded);
  candidates.push('https://tathbeet.pythonanywhere.com/api/recitation/model/');
  return [...new Set(candidates)];
}

function parseContentRangeTotal(headerVal) {
  if (!headerVal) return 0;
  const match = /\/\s*(\d+)\s*$/.exec(headerVal);
  return match ? parseInt(match[1], 10) : 0;
}

async function probeModelCandidate(candidateUrl) {
  try {
    const headRes = await fetch(candidateUrl, { method: 'HEAD', credentials: 'same-origin' });
    const cType = headRes.headers.get('content-type') || '';
    const cLen = parseInt(headRes.headers.get('content-length') || '0', 10);
    if (headRes.ok && !cType.includes('text/html') && (cLen === 0 || cLen > 50000000)) {
      return {
        ok: true,
        totalSize: cLen > 50000000 ? cLen : 72705392,
        supportsRanges: (headRes.headers.get('accept-ranges') || '').toLowerCase().includes('bytes'),
      };
    }
  } catch (_) {}

  // Fallback tiny 1-byte Range GET probe for endpoints rejecting HEAD
  try {
    const rangeRes = await fetch(candidateUrl, {
      method: 'GET',
      headers: { Range: 'bytes=0-0' },
      credentials: 'same-origin',
    });
    const cType = rangeRes.headers.get('content-type') || '';
    const rangeTotal = parseContentRangeTotal(rangeRes.headers.get('content-range'));
    const cLen = parseInt(rangeRes.headers.get('content-length') || '0', 10);
    await rangeRes.body?.cancel().catch(() => {});

    if (rangeRes.status === 206 && !cType.includes('text/html') && (!rangeTotal || rangeTotal > 50000000)) {
      return {
        ok: true,
        totalSize: rangeTotal > 50000000 ? rangeTotal : 72705392,
        supportsRanges: true,
      };
    }
    if (rangeRes.ok && !cType.includes('text/html') && cLen > 50000000) {
      return {
        ok: true,
        totalSize: cLen,
        supportsRanges: (rangeRes.headers.get('accept-ranges') || '').toLowerCase().includes('bytes'),
      };
    }
  } catch (_) {}

  return { ok: false };
}

function downloadChunks(activeUrl, totalSize) {
  const numChunks = 4;
  const chunkSize = Math.ceil(totalSize / numChunks);
  const chunkLoaded = new Array(numChunks).fill(0);

  const updateProgress = () => {
    const sum = chunkLoaded.reduce((a, b) => a + b, 0);
    reportSherpaModelProgress(sum, totalSize);
  };

  const chunkPromises = Array.from({ length: numChunks }, (_, i) => {
    const start = i * chunkSize;
    const end = Math.min(start + chunkSize - 1, totalSize - 1);
    const expectedSize = end - start + 1;

    return new Promise((resolve, reject) => {
      const xhr = new XMLHttpRequest();
      xhr.open('GET', activeUrl, true);
      xhr.responseType = 'arraybuffer';
      xhr.setRequestHeader('Range', `bytes=${start}-${end}`);

      xhr.onprogress = (e) => {
        chunkLoaded[i] = Math.min(e.loaded, expectedSize);
        updateProgress();
      };

      xhr.onload = () => {
        if (xhr.status === 206 && xhr.response) {
          chunkLoaded[i] = xhr.response.byteLength;
          updateProgress();
          resolve({ index: i, buffer: xhr.response });
        } else if (xhr.status === 200 && xhr.response && xhr.response.byteLength > 50000000) {
          chunkLoaded[i] = xhr.response.byteLength;
          updateProgress();
          resolve({ index: 0, fullBuffer: xhr.response });
        } else {
          reject(new Error(`Chunk ${i} HTTP ${xhr.status}`));
        }
      };
      xhr.onerror = () => reject(new Error(`Chunk ${i} network error`));
      xhr.send();
    });
  });

  return Promise.all(chunkPromises).then((results) => {
    const fullRes = results.find((r) => r && r.fullBuffer);
    if (fullRes) return fullRes.fullBuffer;

    results.sort((a, b) => a.index - b.index);
    const assembled = new Uint8Array(totalSize);
    let offset = 0;
    for (const r of results) {
      assembled.set(new Uint8Array(r.buffer), offset);
      offset += r.buffer.byteLength;
    }
    return assembled.buffer;
  });
}

function downloadStream(activeUrl, totalSize) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open('GET', activeUrl, true);
    xhr.responseType = 'arraybuffer';
    xhr.onprogress = (e) => {
      reportSherpaModelProgress(e.loaded, e.total || totalSize);
    };
    xhr.onload = () => {
      const cType = xhr.getResponseHeader('content-type') || '';
      if (xhr.status >= 200 && xhr.status < 300 && !cType.includes('text/html') && xhr.response && xhr.response.byteLength > 50000000) {
        reportSherpaModelProgress(xhr.response.byteLength, xhr.response.byteLength);
        resolve(xhr.response);
      } else {
        reject(new Error(`HTTP ${xhr.status} (${xhr.response ? xhr.response.byteLength : 0} bytes)`));
      }
    };
    xhr.onerror = () => reject(new Error('Network error'));
    xhr.send();
  });
}

// --- Multi-Chunk Downloader with Live Progress Tracking ---
let activeModelDownloadPromise = null;

window.fetchSherpaModel = async function(url) {
  window.loadSherpaWasmRuntime();
  if (activeModelDownloadPromise) return activeModelDownloadPromise;

  initializationError = '';
  const filename = extractModelFilename(url);
  const canonicalCacheKey = '/download-model?model=' + filename;

  activeModelDownloadPromise = (async () => {
    try {
      for (const key of [canonicalCacheKey, '/model/' + filename]) {
        const cached = await getCachedModel(key);
        if (cached && cached.byteLength > 50000000) {
          reportSherpaModelProgress(cached.byteLength, cached.byteLength);
          return new Uint8Array(cached);
        }
      }

      // Initial progress report (0%)
      reportSherpaModelProgress(0, 72705392);

      const candidates = buildCandidateUrls(url, filename);
      let arrayBuffer = null;
      let lastErr = '';

      for (const candidateUrl of candidates) {
        const probe = await probeModelCandidate(candidateUrl);
        if (!probe.ok) {
          lastErr = `Mirror ${candidateUrl} unavailable`;
          continue;
        }

        const totalSize = probe.totalSize || 72705392;
        if (probe.supportsRanges && totalSize > 10000000) {
          try {
            arrayBuffer = await downloadChunks(candidateUrl, totalSize);
          } catch (chunkErr) {
            console.warn(`[Sherpa] Chunked download failed on ${candidateUrl}, retrying single stream:`, chunkErr);
            arrayBuffer = null;
          }
        }

        if (!arrayBuffer) {
          try {
            arrayBuffer = await downloadStream(candidateUrl, totalSize);
          } catch (streamErr) {
            lastErr = streamErr?.message || String(streamErr);
            console.warn(`[Sherpa] Stream download failed on ${candidateUrl}:`, lastErr);
            arrayBuffer = null;
          }
        }

        if (arrayBuffer && arrayBuffer.byteLength > 50000000) {
          break;
        }
        arrayBuffer = null;
      }

      if (!arrayBuffer || arrayBuffer.byteLength <= 50000000) {
        throw new Error(lastErr || 'No valid ONNX model mirror responded');
      }

      await cacheModel(canonicalCacheKey, arrayBuffer);
      reportSherpaModelProgress(arrayBuffer.byteLength, arrayBuffer.byteLength);
      return new Uint8Array(arrayBuffer);
    } catch (err) {
      initializationError = err?.message || String(err);
      console.error('[Sherpa] Model download failed:', err);
      return null;
    } finally {
      activeModelDownloadPromise = null;
    }
  })();

  return activeModelDownloadPromise;
};
