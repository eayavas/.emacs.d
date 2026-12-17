// Evaluate this block after SuperDirt starts.
(
SynthDef(\psylead, { |out = 0, freq = 370, sustain = 0.16, pan = 0.5,
    voice = 0.48, detune = 0.04|
    var brightness, pitch, spread, noteLength, attack, sweep, ampEnv;
    var pulseWidth, core, fm, signal, cutoff, body, formant;

    brightness = voice.clip(0, 1);
    pitch = freq.clip(45, 5000);
    spread = detune.clip(0, 0.3);
    noteLength = sustain.max(0.008);
    attack = 0.003;
    sweep = EnvGen.kr(Env.perc(0.002, (noteLength * 0.50).clip(0.012, 0.22)));
    ampEnv = EnvGen.ar(Env.perc(attack, noteLength - attack, 1, -4), doneAction: 2);

    pitch = pitch * (1 + SinOsc.kr(5.2, 0, 0.003) + (sweep * 0.003));
    pulseWidth = SinOsc.kr(2.1 + (brightness * 5), 0, 0.15, 0.39);
    core = (Pulse.ar(pitch, pulseWidth) * 0.44)
        + (Saw.ar(pitch * spread.neg.midiratio) * 0.23)
        + (Saw.ar(pitch * spread.midiratio) * 0.23);
    fm = SinOsc.ar(pitch, SinOsc.ar(pitch * 2, 0, sweep * (0.6 + (brightness * 2.5))));
    signal = (core + (fm * (0.15 + (brightness * 0.26)))) * 1.75;
    signal = LeakDC.ar(signal.tanh);

    cutoff = ((pitch * 2.4) + 420 + (brightness * 2400) + (sweep * 3300))
        * SinOsc.kr(3.2 + (brightness * 6), 0, 0.16, 1);
    body = RLPF.ar(signal, cutoff.clip(220, 9500), 0.33 - (brightness * 0.14));
    formant = BPF.ar(signal, SinOsc.kr(3.7, 0, 420, 1550) + (sweep * 700), 0.19);
    signal = HPF.ar(((body * 0.89) + (formant * 0.58)).tanh, 130) * 0.40;

    Out.ar(out, DirtPan.ar(signal, ~dirt.numChannels, pan, ampEnv));
}).add;
)
