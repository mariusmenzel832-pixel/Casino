// Ton-System fuer alle Slots: Musik und Effekte werden live im Browser erzeugt (Web Audio),
// es werden also keine Audio-Dateien gebraucht. Alles kostenlos.
// Benutzung: Sound.unlock() beim ersten Klick, Sound.music("candy" | "book" | "pirots" | "xmas" | "western" | "abyss"),
// Sound.mood("bonus" | "base"), Sound.sfx("win", 2) usw.
(function (global) {
  "use strict";
  const NOTE = m => 440 * Math.pow(2, (m - 69) / 12);
  const rnd = (a, b) => a + Math.random() * (b - a);

  // ---------------------------------------------------------------- Engine
  function makeEngine(ctx, dest) {
    const out = ctx.createGain(); out.gain.value = 0.9;
    const comp = ctx.createDynamicsCompressor();
    comp.threshold.value = -16; comp.knee.value = 20; comp.ratio.value = 5; comp.attack.value = 0.004; comp.release.value = 0.22;
    out.connect(comp); comp.connect(dest || ctx.destination);

    const musicBus = ctx.createGain(); musicBus.gain.value = 0.5; musicBus.connect(out);
    const sfxBus = ctx.createGain(); sfxBus.gain.value = 0.85; sfxBus.connect(out);

    // einfacher Hall (Echo mit Tiefpass)
    const echo = ctx.createDelay(1.0); echo.delayTime.value = 0.27;
    const echoLp = ctx.createBiquadFilter(); echoLp.type = "lowpass"; echoLp.frequency.value = 2600;
    const echoFb = ctx.createGain(); echoFb.gain.value = 0.32;
    const echoWet = ctx.createGain(); echoWet.gain.value = 0.3;
    echo.connect(echoLp); echoLp.connect(echoFb); echoFb.connect(echo); echoLp.connect(echoWet); echoWet.connect(out);
    const send = ctx.createGain(); send.gain.value = 1; send.connect(echo);

    const nbuf = ctx.createBuffer(1, ctx.sampleRate * 2, ctx.sampleRate);
    { const d = nbuf.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1; }

    let bus = musicBus;            // aktuelles Ziel der Instrumente
    const E = { ctx, musicBus, sfxBus };

    function amp(t, peak, a, dur, curve) {
      const g = ctx.createGain();
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(Math.max(peak, 0.0002), t + a);
      g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      return g;
    }
    function route(g, wet) { g.connect(bus); if (wet) { const s = ctx.createGain(); s.gain.value = wet; g.connect(s); s.connect(send); } }

    // ---- Instrumente
    E.pluck = (t, m, dur, vol, o) => {
      o = o || {};
      const f = NOTE(m), g = amp(t, vol, 0.004, dur);
      const osc = ctx.createOscillator(); osc.type = o.type || "triangle"; osc.frequency.setValueAtTime(f, t);
      let n = osc;
      if (o.lp) {
        const bq = ctx.createBiquadFilter(); bq.type = "lowpass"; bq.Q.value = o.q || 1;
        bq.frequency.setValueAtTime(o.lp, t); bq.frequency.exponentialRampToValueAtTime(Math.max(180, o.lp * 0.22), t + dur);
        osc.connect(bq); n = bq;
      }
      n.connect(g); route(g, o.wet);
      osc.start(t); osc.stop(t + dur + 0.05);
      if (o.h2) {
        const g2 = amp(t, vol * (o.h2v || 0.3), 0.003, dur * 0.5);
        const o2 = ctx.createOscillator(); o2.type = "sine"; o2.frequency.setValueAtTime(f * o.h2, t);
        o2.connect(g2); route(g2, o.wet); o2.start(t); o2.stop(t + dur * 0.5 + 0.05);
      }
      if (o.vib) {
        const l = ctx.createOscillator(); l.frequency.value = 5.5; const lg = ctx.createGain(); lg.gain.value = f * 0.006;
        l.connect(lg); lg.connect(osc.frequency); l.start(t); l.stop(t + dur + 0.05);
      }
    };
    E.bell = (t, m, vol, dur) => {
      dur = dur || 1.1;
      const f = NOTE(m);
      [[1, 1, dur], [2.76, 0.35, dur * 0.5], [5.4, 0.15, dur * 0.28]].forEach(p => {
        const g = amp(t, vol * p[1], 0.002, p[2]);
        const o = ctx.createOscillator(); o.type = "sine"; o.frequency.setValueAtTime(f * p[0], t);
        o.connect(g); route(g, 0.5); o.start(t); o.stop(t + p[2] + 0.05);
      });
    };
    E.pad = (t, notes, dur, vol, lp) => {
      notes.forEach(m => [-6, 6].forEach(det => {
        const o = ctx.createOscillator(); o.type = "sawtooth"; o.frequency.setValueAtTime(NOTE(m), t); o.detune.value = det;
        const bq = ctx.createBiquadFilter(); bq.type = "lowpass"; bq.frequency.value = lp || 900;
        const g = ctx.createGain();
        g.gain.setValueAtTime(0.0001, t); g.gain.linearRampToValueAtTime(vol, t + dur * 0.35);
        g.gain.linearRampToValueAtTime(vol * 0.7, t + dur * 0.8); g.gain.linearRampToValueAtTime(0.0001, t + dur);
        o.connect(bq); bq.connect(g); route(g, 0.2); o.start(t); o.stop(t + dur + 0.05);
      }));
    };
    E.noise = (t, dur, vol, o) => {
      o = o || {};
      const s = ctx.createBufferSource(); s.buffer = nbuf; s.loop = true;
      const bq = ctx.createBiquadFilter(); bq.type = o.type || "highpass"; bq.Q.value = o.q || 0.8;
      bq.frequency.setValueAtTime(o.f || 6000, t);
      if (o.f2) bq.frequency.exponentialRampToValueAtTime(o.f2, t + dur);
      const g = amp(t, vol, o.a || 0.002, dur);
      s.connect(bq); bq.connect(g); route(g, o.wet);
      s.start(t, Math.random()); s.stop(t + dur + 0.05);
    };
    E.tone = (t, f, f2, dur, vol, type, o) => {
      o = o || {};
      const osc = ctx.createOscillator(); osc.type = type || "sine"; osc.frequency.setValueAtTime(f, t);
      if (f2 && f2 !== f) osc.frequency.exponentialRampToValueAtTime(f2, t + dur * (o.glide || 0.9));
      const g = amp(t, vol, o.a || 0.004, dur);
      let n = osc;
      if (o.lp) { const bq = ctx.createBiquadFilter(); bq.type = "lowpass"; bq.frequency.value = o.lp; osc.connect(bq); n = bq; }
      n.connect(g); route(g, o.wet); osc.start(t); osc.stop(t + dur + 0.05);
    };
    E.kick = (t, v) => E.tone(t, 150, 42, 0.16, v, "sine", { glide: 0.7 });
    E.hat = (t, v) => E.noise(t, 0.04, v, { f: 7500 });
    E.clap = (t, v) => { E.noise(t, 0.07, v, { type: "bandpass", f: 1800, q: 0.9 }); E.noise(t + 0.012, 0.06, v * 0.7, { type: "bandpass", f: 2200, q: 0.9 }); };
    E.conga = (t, hi, v) => { E.tone(t, hi ? 330 : 200, hi ? 240 : 130, 0.14, v, "sine", { glide: 0.5 }); E.noise(t, 0.02, v * 0.5, { f: 2500 }); };
    E.doum = (t, v) => { E.tone(t, 110, 62, 0.22, v, "sine", { glide: 0.6 }); E.noise(t, 0.02, v * 0.4, { type: "lowpass", f: 800 }); };
    E.tek = (t, v) => { E.noise(t, 0.05, v, { type: "bandpass", f: 3200, q: 1.6 }); E.tone(t, 900, 700, 0.04, v * 0.4, "triangle"); };

    // ------------------------------------------------------------ Themen
    const MEL = {
      candyA: [
        [76,0,79,0,81,79,0,76, 0,74,0,72,0,0,0,0],
        [76,0,72,0,76,0,79,0, 81,0,79,76,0,0,0,0],
        [77,0,81,0,84,81,0,77, 0,79,0,77,0,76,0,0],
        [79,0,74,0,79,83,0,79, 0,81,79,0,76,74,0,0]],
      candyB: [
        [84,0,81,0,79,0,76,0, 79,0,81,0,84,0,0,0],
        [81,0,79,0,76,0,72,0, 76,0,79,0,81,0,0,0],
        [84,0,81,0,77,0,81,0, 84,0,88,0,84,0,81,0],
        [83,0,79,0,74,0,79,0, 83,0,86,0,83,0,79,0]],
      book: [
        [74,0,0,75, 0,78,0,75, 74,0,0,0, 0,0,0,0],
        [75,0,78,0, 79,0,78,0, 75,0,74,0, 0,0,0,0],
        [81,0,0,79, 0,78,0,75, 78,0,0,75, 74,0,0,0],
        [75,0,74,0, 72,0,74,0, 75,0,0,0, 74,0,0,0]],
      xmas: [
        [72,0,76,0, 79,0,76,0, 77,0,81,0, 79,0,0,0],
        [76,0,79,0, 84,0,79,0, 81,0,79,0, 77,0,0,0],
        [74,0,77,0, 81,0,77,0, 79,0,83,0, 81,0,0,0],
        [72,0,79,0, 76,0,72,0, 67,0,71,0, 72,0,0,0]],
      abyss: [
        [69,0,0,72, 0,0,76,0, 74,0,0,0, 72,0,71,0],
        [69,0,0,72, 0,0,77,0, 76,0,0,0, 72,0,69,0],
        [67,0,0,71, 0,0,74,0, 72,0,0,0, 71,0,67,0],
        [64,0,0,67, 0,0,71,0, 69,0,0,0, 0,0,0,0]],
      western: [
        [64,0,0,67, 0,0,69,0, 71,0,0,0, 69,0,67,0],
        [64,0,0,67, 0,0,71,0, 74,0,0,0, 71,0,69,0],
        [69,0,0,72, 0,0,71,0, 69,0,0,0, 67,0,64,0],
        [67,0,0,64, 0,0,66,0, 64,0,0,0, 0,0,0,0]],
      pirots: [
        [79,0,81,0, 83,0,0,79, 0,81,0,83, 86,0,0,0],
        [84,0,83,0, 81,0,0,79, 0,81,0,84, 83,0,0,0],
        [79,0,83,0, 86,0,0,83, 0,86,0,88, 86,0,0,0],
        [84,0,0,81, 79,0,81,0, 83,0,0,0, 79,0,0,0]]
    };

    const THEMES = {
      // Suesse, huepfende Spieluhr-Musik in C-Dur
      candy: {
        bpm: 108,
        step(k, t, sp, bonus) {
          const bar = Math.floor(k / 16) % 8, s = k % 16, pr = bar % 4;
          const prog = [[48, [60,64,67]], [45, [57,60,64]], [41, [57,60,65]], [43, [59,62,67]]];
          const root = prog[pr][0], tri = prog[pr][1];
          if (s === 0 || s === 3 || s === 8 || s === 11 || s === 14)
            E.pluck(t, root + (s === 14 ? 7 : 0), sp * 3, 0.34, { type: "triangle", lp: 700, h2: 2, h2v: 0.25 });
          if (s === 2 || s === 6 || s === 10 || s === 14)
            tri.forEach((n, i) => E.pluck(t + i * 0.006, n, sp * 2.2, 0.06, { type: "triangle", lp: 3200, wet: 0.15 }));
          const mel = (bar < 4 ? MEL.candyA : MEL.candyB)[pr][s];
          if (mel) E.bell(t, mel + (bonus ? 0 : 0), 0.15);
          if (s % 2 === 0) E.hat(t, s % 4 === 2 ? 0.045 : 0.025);
          if (s === 0 || s === 8) E.kick(t, 0.3);
          if (s === 4 || s === 12) E.clap(t, 0.05);
          if (bonus) {
            E.pluck(t, tri[s % 3] + 24, sp * 1.4, 0.05, { type: "sine", wet: 0.3 });
            if (s % 4 === 0) E.kick(t, 0.22);
            if (s % 4 === 2) E.hat(t, 0.05);
          }
        }
      },
      // Orientalisch, mysterioes: D phrygisch-dominant, Trommel und Oud-Melodie
      book: {
        bpm: 96,
        step(k, t, sp, bonus) {
          const bar = Math.floor(k / 16) % 8, s = k % 16, pr = bar % 4;
          const roots = [38, 39, 38, 36];                       // D, Eb, D, C
          const chords = [[50,54,57], [51,55,58], [50,54,57], [48,52,55]];
          if (s === 0) E.pad(t, chords[pr], sp * 16, 0.035, 700);
          if (s === 0 || s === 8) E.pluck(t, roots[pr], sp * 4, 0.3, { type: "sine", h2: 2, h2v: 0.3 });
          if (s === 6 || s === 14) E.pluck(t, roots[pr] + 12, sp * 1.5, 0.12, { type: "triangle", lp: 900 });
          [0, 6, 8].includes(s) && E.doum(t, s === 0 ? 0.42 : 0.3);
          [4, 10, 12, 14].includes(s) && E.tek(t, 0.11);
          (s === 2 || s === 15) && E.tek(t, 0.05);
          const mel = MEL.book[pr][s];
          if (mel) E.pluck(t, mel, sp * 3.2, 0.17, { type: "sawtooth", lp: 2300, q: 3, h2: 2, h2v: 0.15, vib: true, wet: 0.3 });
          if (bonus) {
            const arp = [62, 66, 69, 74];
            E.bell(t, arp[(k >> 1) % 4] + 12 * ((k >> 3) % 2), 0.06, 0.5);
            if (s % 4 === 0) E.tek(t, 0.09);
          }
        }
      },
      // Tropisch-abenteuerlich: G-Dur, Marimba, Bongos, Steeldrum
      pirots: {
        bpm: 118,
        step(k, t, sp, bonus) {
          const bar = Math.floor(k / 16) % 8, s = k % 16, pr = bar % 4;
          const prog = [[43, [55,59,62]], [48, [60,64,67]], [43, [55,59,62]], [50, [57,62,66]]];
          const root = prog[pr][0], tri = prog[pr][1];
          if ([0, 3, 6, 8, 11, 14].includes(s)) {
            const n = tri[[0, 1, 2, 1, 2, 1][[0, 3, 6, 8, 11, 14].indexOf(s)]] + 12;
            E.pluck(t, n, sp * 2.4, 0.11, { type: "triangle", lp: 2800, h2: 3, h2v: 0.35, wet: 0.2 });
          }
          if (s === 0 || s === 6 || s === 8 || s === 10) E.pluck(t, root + (s === 10 ? 7 : 0), sp * 2.6, 0.32, { type: "sine", h2: 2, h2v: 0.3 });
          const mel = MEL.pirots[pr][s];
          if (mel) E.tone(t, NOTE(mel), NOTE(mel), sp * 2.4, 0.12, "triangle", { lp: 3600, wet: 0.35 }),
                   E.tone(t, NOTE(mel + 12), NOTE(mel + 12), sp * 1.2, 0.04, "sine", { wet: 0.4 });
          if (s === 2 || s === 5 || s === 10 || s === 13) E.conga(t, true, 0.12);
          if (s === 0 || s === 7 || s === 8 || s === 15) E.conga(t, false, 0.14);
          if (s % 2 === 1) E.hat(t, 0.028);
          if (s === 4 || s === 12) E.clap(t, 0.04);
          if (bonus) {
            E.pluck(t, tri[s % 3] + 24, sp * 1.3, 0.045, { type: "sine", wet: 0.3 });
            if (s % 4 === 0) E.kick(t, 0.24);
          }
        }
      },
      // Tiefsee: A-Moll, tiefer Puls, Sonar, glasige Glocken und weite Pads
      abyss: {
        bpm: 92,
        step(k, t, sp, bonus) {
          const bar = Math.floor(k / 16) % 8, s = k % 16, pr = bar % 4;
          const roots = [33, 29, 31, 28];                       // A, F, G, E
          const chord = [[57,60,64], [53,57,60], [55,59,62], [52,56,59]][pr];
          if (s === 0) E.pad(t, chord, sp * 16, 0.04, 650);
          if (s === 0 || s === 10) E.pluck(t, roots[pr], sp * 5, 0.34, { type: "sine", h2: 2, h2v: 0.25 });
          if (s === 0) E.kick(t, 0.32);
          if (s === 3 || s === 11) E.kick(t, 0.16);
          if (s === 8) E.tone(t, 1760, 1760, sp * 6, 0.025, "sine", { wet: 0.8 });
          if (s % 4 === 2) E.noise(t, 0.06, 0.018, { type: "bandpass", f: 5000, q: 2 });
          const mel = MEL.abyss[pr][s];
          if (mel) E.bell(t, mel + 12, 0.1, 1.8);
          if (s === 4 || s === 12) E.pluck(t, chord[(s >> 2) % 3] + 12, sp * 3, 0.06, { type: "triangle", lp: 1600, wet: 0.5 });
          if (bonus) {
            E.pluck(t, chord[s % 3] + 24, sp * 1.2, 0.05, { type: "sine", wet: 0.4 });
            if (s % 4 === 0) E.kick(t, 0.2);
            if (s % 2 === 1) E.hat(t, 0.03);
          }
        }
      },
      // Western: E-Moll, Twang-Gitarre im Galopp, Pfeif-Melodie, Trommel wie ein Herzschlag
      western: {
        bpm: 100,
        step(k, t, sp, bonus) {
          const bar = Math.floor(k / 16) % 8, s = k % 16, pr = bar % 4;
          const roots = [40, 45, 43, 40];                       // E, A, G, E
          const chord = [[52,55,59], [57,60,64], [55,59,62], [52,55,59]][pr];
          const root = roots[pr];
          if (s === 0) E.pad(t, chord.map(n => n - 12), sp * 16, 0.028, 800);
          // Galopp-Gitarre: Achtel, Achtel, Pause (kurz-kurz-lang)
          if ([0, 1, 3, 4, 6, 8, 9, 11, 12, 14].includes(s))
            E.pluck(t, (s % 3 === 0 ? root + 12 : chord[s % 3] - 12 + 12), sp * 1.4, 0.13, { type: "sawtooth", lp: 1700, q: 2, h2: 2, h2v: 0.12, wet: 0.2 });
          if (s === 0 || s === 6 || s === 8 || s === 14) E.pluck(t, root, sp * 3, 0.32, { type: "sine", h2: 2, h2v: 0.3 });
          if (s === 0 || s === 8) E.kick(t, 0.34);
          if (s === 6 || s === 14) E.kick(t, 0.2);
          if (s === 4 || s === 12) E.clap(t, 0.07);
          if (s % 2 === 0) E.hat(t, 0.02);
          const mel = MEL.western[pr][s];
          if (mel) E.pluck(t, mel + 12, sp * 4.2, 0.15, { type: "sine", h2: 2, h2v: 0.2, vib: true, wet: 0.45 });
          if (s === 15 && bar % 4 === 3) E.tone(t, 330, 330, sp * 2, 0.04, "triangle", { wet: 0.4 });
          if (bonus) {
            if (s % 2 === 0) E.tek(t, 0.07);
            if (s === 0 || s === 10) E.bell(t, 88, 0.07, 1.6);
          }
        }
      },
      // Winterlich: C-Dur, Glockenspiel, Schlittenglocken
      xmas: {
        bpm: 112,
        step(k, t, sp, bonus) {
          const bar = Math.floor(k / 16) % 8, s = k % 16, pr = bar % 4;
          const prog = [[48, [60,64,67]], [45, [57,60,64]], [41, [60,65,69]], [43, [59,62,67]]];
          const root = prog[pr][0], tri = prog[pr][1];
          if (s === 0) E.pad(t, tri.map(n => n - 12), sp * 15, 0.03, 900);
          if (s === 0 || s === 6 || s === 8 || s === 14) E.pluck(t, root, sp * 3, 0.3, { type: "sine", h2: 2, h2v: 0.25 });
          if (s % 2 === 0) E.noise(t, 0.05, s % 4 === 0 ? 0.05 : 0.03, { type: "highpass", f: 7500 });      // Schlittenglocken
          if (s % 4 === 2) E.bell(t, tri[(s >> 2) % 3] + 24, 0.05, 0.5);
          const mel = MEL.xmas[(bar < 4 ? pr : (pr + 1) % 4)][s];
          if (mel) E.bell(t, mel, 0.16, 1.3);
          if (s === 0 || s === 8) E.kick(t, 0.22);
          if (s === 4 || s === 12) E.clap(t, 0.035);
          if (bonus) {
            E.bell(t, tri[s % 3] + 36, 0.05, 0.4);
            if (s % 2 === 1) E.noise(t, 0.04, 0.035, { type: "highpass", f: 8500 });
          }
        }
      }
    };

    // --------------------------------------------------------- Sequencer
    let theme = null, themeBus = null, k = 0, nextT = 0, tempoMul = 1, isBonus = false, timer = null;
    const spStep = () => 60 / (theme.bpm * tempoMul) / 4;
    E.schedule = until => {
      while (theme && nextT < until) { bus = themeBus; theme.step(k, nextT, spStep(), isBonus); nextT += spStep(); k++; }
      bus = musicBus;
    };
    E.startMusic = (name, at) => {
      E.stopMusic(0.4);
      theme = THEMES[name]; if (!theme) return;
      themeBus = ctx.createGain(); themeBus.gain.value = 1; themeBus.connect(musicBus);
      k = 0; isBonus = false; tempoMul = 1; nextT = (at || ctx.currentTime) + 0.08;
    };
    E.stopMusic = fade => {
      if (timer) { clearInterval(timer); timer = null; }
      if (themeBus) {
        const b = themeBus;
        b.gain.setValueAtTime(b.gain.value, ctx.currentTime);
        b.gain.linearRampToValueAtTime(0, ctx.currentTime + (fade || 0.3));
        setTimeout(() => { try { b.disconnect(); } catch (e) {} }, (fade || 0.3) * 1000 + 300);
      }
      theme = null; themeBus = null;
    };
    E.live = () => { if (timer) clearInterval(timer); timer = setInterval(() => E.schedule(ctx.currentTime + 0.45), 90); };
    E.setMood = m => { isBonus = m === "bonus"; tempoMul = isBonus ? 1.12 : 1; };
    E.musicLevel = v => { musicBus.gain.setTargetAtTime(v, ctx.currentTime, 0.05); };
    E.sfxLevel = v => { sfxBus.gain.setTargetAtTime(v, ctx.currentTime, 0.05); };
    E.hasTheme = () => !!theme;

    // ------------------------------------------------------------- Effekte
    const PENTA = [72, 74, 76, 79, 81, 84, 86, 88, 91];
    const SFX = {
      click: t => E.tone(t, 900, 700, 0.05, 0.12, "triangle"),
      spin: t => { E.noise(t, 0.45, 0.22, { type: "bandpass", f: 300, f2: 2400, q: 1.2, a: 0.05 }); E.tone(t, 180, 420, 0.3, 0.1, "triangle"); },
      stop: t => { E.tone(t, 150, 55, 0.14, 0.4, "sine"); E.noise(t, 0.03, 0.15, { f: 2000 }); },
      drop: t => { E.tone(t, 130, 70, 0.1, 0.18, "sine"); },
      pop: t => { E.tone(t, rnd(500, 700), rnd(1000, 1300), 0.07, 0.12, "sine"); E.noise(t, 0.03, 0.06, { f: 5000 }); },
      tumble: t => { E.noise(t, 0.3, 0.1, { type: "bandpass", f: 2500, f2: 500, q: 0.8 }); },
      win: (t, lvl) => { const n = 3 + Math.min(lvl || 1, 4) * 1; for (let i = 0; i < n; i++) E.bell(t + i * 0.075, PENTA[i], 0.17, 0.9); },
      big: t => {
        [60, 64, 67, 72, 76].forEach((m, i) => { E.bell(t + i * 0.1, m + 12, 0.2, 1.8); E.tone(t + i * 0.1, NOTE(m), NOTE(m), 0.6, 0.1, "sawtooth", { lp: 1800 }); });
        E.noise(t, 1.2, 0.08, { type: "bandpass", f: 800, f2: 7000, q: 0.6, a: 0.4, wet: 0.3 });
      },
      scatter: t => { for (let i = 0; i < 5; i++) E.bell(t + i * 0.06, 84 + i * 3, 0.16, 1.2); },
      bonus: t => {
        [60, 64, 67, 72, 79, 84].forEach((m, i) => { E.bell(t + i * 0.12, m + 12, 0.18, 1.6); E.tone(t + i * 0.12, NOTE(m), NOTE(m), 0.5, 0.09, "square", { lp: 1400 }); });
        E.noise(t, 1.4, 0.1, { type: "bandpass", f: 400, f2: 6000, q: 0.7, a: 0.6, wet: 0.3 });
      },
      levelup: (t, lvl) => { E.tone(t, 260, 1100 + (lvl || 2) * 200, 0.55, 0.16, "sawtooth", { lp: 2400, a: 0.02 }); for (let i = 0; i < 4; i++) E.bell(t + 0.3 + i * 0.07, 79 + i * 4, 0.16, 1); },
      explode: t => { E.noise(t, 0.7, 0.4, { type: "lowpass", f: 3000, f2: 90, q: 0.7 }); E.tone(t, 110, 30, 0.5, 0.5, "sine"); },
      coin: t => { E.tone(t, 1318, 1318, 0.07, 0.14, "square", { lp: 4000 }); E.tone(t + 0.07, 1760, 1760, 0.22, 0.14, "square", { lp: 4000 }); E.bell(t + 0.07, 93, 0.1, 0.7); },
      feather: t => { E.noise(t, 0.4, 0.09, { type: "bandpass", f: 1500, f2: 6000, q: 0.8, a: 0.1 }); E.tone(t + 0.1, 2400, 3200, 0.2, 0.08, "triangle"); },
      chirp: t => { [0, 0.11].forEach((d, i) => E.tone(t + d, rnd(2000, 2600), rnd(3000, 3800), 0.09, 0.07, "sine")); },
      fly: t => { E.tone(t, 500, 1600, 0.25, 0.07, "triangle", { wet: 0.3 }); },
      fire: t => { E.noise(t, 0.9, 0.25, { type: "bandpass", f: 500, f2: 2500, q: 0.9, a: 0.1 }); for (let i = 0; i < 6; i++) E.noise(t + i * 0.12, 0.05, 0.12, { f: 3500 }); },
      zap: t => { for (let i = 0; i < 5; i++) E.tone(t + i * 0.07, 1400 - i * 150, 200, 0.08, 0.14, "sawtooth", { lp: 3000 }); },
      forest: t => { for (let i = 0; i < 5; i++) E.pluck(t + i * 0.09, 60 + [0, 4, 7, 12, 16][i], 0.5, 0.14, { type: "triangle", wet: 0.3 }); },
      gold: t => { for (let i = 0; i < 8; i++) E.tone(t + i * 0.06, 1200 + rnd(0, 700), 1800, 0.08, 0.1, "square", { lp: 4500 }); },
      expand: t => { E.tone(t, 150, 900, 0.6, 0.18, "sawtooth", { lp: 2200, a: 0.05 }); E.bell(t + 0.45, 86, 0.18, 1.4); },
      book: t => { E.pad(t, [50, 51, 57], 2.2, 0.06, 1200); E.bell(t + 0.2, 86, 0.12, 2); E.noise(t, 1.6, 0.06, { type: "bandpass", f: 400, f2: 2400, q: 0.6, a: 0.5, wet: 0.4 }); },
      jingle: t => { for (let i = 0; i < 6; i++) E.bell(t + i * 0.05, 91 + (i % 3) * 3, 0.1, 0.7); E.noise(t, 0.25, 0.06, { type: "highpass", f: 8000 }); },
      sleigh: t => { for (let i = 0; i < 18; i++) E.noise(t + i * 0.1, 0.06, 0.06, { type: "highpass", f: 7000 + (i % 3) * 800 }); [79, 84, 88, 91, 96].forEach((m, i) => E.bell(t + i * 0.28, m, 0.13, 1.2)); E.tone(t, 200, 700, 1.6, 0.05, "triangle", { wet: 0.3 }); },
      thud: t => { E.tone(t, 160, 60, 0.18, 0.3, "sine"); E.noise(t, 0.05, 0.1, { type: "lowpass", f: 1200 }); },
      run: t => { for (let i = 0; i < 9; i++) E.tone(t + i * 0.055, 110 + (i % 2) * 30, 70, 0.06, 0.2, "sine"); E.noise(t, 0.5, 0.07, { type: "bandpass", f: 1800, f2: 4500, q: 1 }); },
      tree: t => { [67, 72, 76, 79, 84].forEach((m, i) => E.bell(t + i * 0.08, m + 12, 0.13, 1.2)); E.tone(t, 300, 900, 0.4, 0.06, "triangle", { wet: 0.3 }); },
      mult: t => { [72, 76, 79, 84, 88].forEach((m, i) => E.bell(t + i * 0.07, m + 12, 0.17, 1.4)); E.tone(t, 200, 1200, 0.4, 0.08, "sawtooth", { lp: 2600 }); },
      shot: t => {
        E.noise(t, 0.35, 0.55, { type: "lowpass", f: 5000, f2: 120, q: 0.6, wet: 0.5 });
        E.tone(t, 220, 40, 0.3, 0.5, "sine", { glide: 0.7 });
        E.noise(t, 0.04, 0.4, { f: 3000 });
        E.noise(t + 0.09, 0.6, 0.1, { type: "bandpass", f: 900, f2: 300, q: 0.6, wet: 0.7 });
      },
      ricochet: t => { E.tone(t, 2400, 700, 0.35, 0.09, "sawtooth", { lp: 3500, wet: 0.4 }); E.noise(t, 0.04, 0.1, { f: 4500 }); },
      toll: t => { E.bell(t, 55, 0.28, 3.0); E.bell(t, 62, 0.1, 2.4); },
      tense: t => { E.tone(t, 90, 140, 1.6, 0.09, "sawtooth", { lp: 400, a: 0.4 }); for (let i = 0; i < 6; i++) E.tek(t + i * 0.26, 0.05); },
      draw: t => { E.noise(t, 0.12, 0.2, { type: "bandpass", f: 3000, f2: 7000, q: 2 }); E.tone(t, 800, 1400, 0.1, 0.07, "triangle"); },
      whistle: t => { [76, 79, 83, 79, 76].forEach((m, i) => E.tone(t + i * 0.18, NOTE(m), NOTE(m + 1), 0.22, 0.09, "sine", { wet: 0.5, a: 0.03 })); },
      spurs: t => { for (let i = 0; i < 5; i++) E.bell(t + i * 0.05, 96 + (i % 2) * 5, 0.07, 0.5); },
      wind: t => { E.noise(t, 1.2, 0.12, { type: "bandpass", f: 300, f2: 1100, q: 1.2, a: 0.5, wet: 0.3 }); },
      fall: t => { E.tone(t, 300, 70, 0.5, 0.2, "triangle", { glide: 0.9 }); E.thud && E.noise(t + 0.4, 0.08, 0.2, { type: "lowpass", f: 900 }); },
      bubble: t => { for (let i = 0; i < 4; i++) E.tone(t + i * 0.05, rnd(500, 800), rnd(1100, 1700), 0.07, 0.08, "sine"); },
      sonar: t => { E.tone(t, 1500, 1480, 1.2, 0.07, "sine", { wet: 0.8 }); E.tone(t + 0.02, 3000, 2960, 0.5, 0.02, "sine", { wet: 0.8 }); },
      roar: t => { E.tone(t, 90, 40, 1.4, 0.4, "sawtooth", { lp: 380, a: 0.1 }); E.noise(t, 1.4, 0.18, { type: "lowpass", f: 600, f2: 120, q: 0.8, a: 0.2, wet: 0.4 }); E.tone(t + 0.3, 140, 50, 1.0, 0.2, "square", { lp: 300 }); },
      splash: t => { E.noise(t, 0.5, 0.2, { type: "bandpass", f: 900, f2: 4000, q: 0.7, a: 0.05, wet: 0.4 }); },
      multup: (t, lvl) => { const b = 72 + Math.min(lvl || 0, 12); [0, 4, 7].forEach((d, i) => E.bell(t + i * 0.06, b + d + 12, 0.14, 1.1)); },
      lose: t => E.tone(t, 330, 220, 0.25, 0.07, "triangle"),
      tick: t => E.tone(t, 1200, 1200, 0.025, 0.07, "square", { lp: 3000 })
    };
    E.sfx = (name, a, delay) => { const f = SFX[name]; if (!f) return; bus = sfxBus; try { f(ctx.currentTime + (delay || 0) + 0.005, a); } finally { bus = musicBus; } };
    E.sfxAt = (t, name, a) => { const f = SFX[name]; if (!f) return; bus = sfxBus; try { f(t, a); } finally { bus = musicBus; } };
    E.themes = Object.keys(THEMES);
    return E;
  }

  // ----------------------------------------------------- Oeffentliche API
  let eng = null, wantTheme = null, wantMood = "base";
  const store = {
    get(k, d) { try { const v = localStorage.getItem(k); return v === null ? d : v === "1"; } catch (e) { return d; } },
    set(k, v) { try { localStorage.setItem(k, v ? "1" : "0"); } catch (e) {} }
  };
  let musicOn = store.get("casino_music", true), sfxOn = store.get("casino_sfx", true);
  const listeners = [];

  const Sound = {
    make: makeEngine,
    get musicOn() { return musicOn; },
    get sfxOn() { return sfxOn; },
    unlock() {
      if (!eng) {
        const AC = global.AudioContext || global.webkitAudioContext;
        if (!AC) return false;
        eng = makeEngine(new AC());
        eng.musicLevel(musicOn ? 0.5 : 0); eng.sfxLevel(sfxOn ? 0.85 : 0);
      }
      if (eng.ctx.state === "suspended") eng.ctx.resume();
      if (wantTheme && !eng.hasTheme() && musicOn) { eng.startMusic(wantTheme); eng.setMood(wantMood); eng.live(); }
      return true;
    },
    music(name) {
      wantTheme = name;
      if (eng && musicOn) { eng.startMusic(name); eng.setMood(wantMood); eng.live(); }
    },
    mood(m) { wantMood = m; if (eng) eng.setMood(m); },
    stop() { wantTheme = null; if (eng) eng.stopMusic(0.5); },
    sfx(name, a, delay) { if (eng && sfxOn && eng.ctx.state === "running") eng.sfx(name, a, delay); },
    toggleMusic() {
      musicOn = !musicOn; store.set("casino_music", musicOn);
      if (eng) {
        eng.musicLevel(musicOn ? 0.5 : 0);
        if (musicOn && wantTheme && !eng.hasTheme()) { eng.startMusic(wantTheme); eng.setMood(wantMood); eng.live(); }
        if (!musicOn) eng.stopMusic(0.2);
      }
      listeners.forEach(f => f()); return musicOn;
    },
    toggleSfx() {
      sfxOn = !sfxOn; store.set("casino_sfx", sfxOn);
      if (eng) eng.sfxLevel(sfxOn ? 0.85 : 0);
      listeners.forEach(f => f()); return sfxOn;
    },
    // Zwei kleine Knoepfe (Musik / Effekte) in einen Container setzen
    controls(container) {
      const mk = (label, get, toggle) => {
        const b = document.createElement("button");
        b.type = "button"; b.className = "snd-btn";
        const upd = () => { b.textContent = label[0] + (get() ? "" : "̸"); b.title = label[1] + (get() ? " ausschalten" : " einschalten"); b.setAttribute("aria-pressed", String(get())); b.style.opacity = get() ? 1 : .55; };
        b.onclick = () => { Sound.unlock(); toggle(); upd(); };
        listeners.push(upd); upd(); container.appendChild(b);
      };
      mk(["🎵", "Musik"], () => musicOn, Sound.toggleMusic);
      mk(["🔊", "Effekte"], () => sfxOn, Sound.toggleSfx);
    }
  };

  // Der Browser erlaubt Ton erst nach einem Klick: beim ersten Klick starten wir ihn.
  if (typeof document !== "undefined") {
    const first = () => { Sound.unlock(); document.removeEventListener("pointerdown", first, true); document.removeEventListener("keydown", first, true); };
    document.addEventListener("pointerdown", first, true);
    document.addEventListener("keydown", first, true);
  }
  global.Sound = Sound;
})(typeof window !== "undefined" ? window : globalThis);
