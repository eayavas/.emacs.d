// Evaluate this block once after main-with-distortion-chain.scd.
// Absolute MIDI CC. Run ~dropLearn.(), move one knob, then turn it fully down.
// ~dropMode.(\lift);   ~dropMode.(\roll);   ~dropMode.(\spiral);
// ~dropBpm.(168);     ~dropCC.(90);        ~dropOff.();
(
var master = ~master, fx, mode = \lift, bpm = 140, last = 0;
var source, channel, number, learning = false, armed = false;
var ready = false, closed = false, cutoff = 19;
var reset, control, handle, modes = [\lift, \roll, \spiral];

if(master.isNil or: { s.serverRunning.not }) {
    Error("Start main-with-distortion-chain.scd first.").throw;
};
~dropUnload.value;

reset = {
    if(fx.notNil) { fx.free; fx = nil };
    last = 0;
};
control = { |value|
    var cc = value.asInteger.clip(0, 127);
    // Remove the entire processor, including delay buffers, on the first low CC.
    if((cc <= cutoff) or: { ready.not }) {
        reset.value;
    } {
        var amount = (cc - cutoff) / (127 - cutoff);
        last = cc;
        if(fx.isNil) {
            fx = Synth.before(master, ("drop_" ++ mode).asSymbol,
                [\amount, amount, \bpm, bpm]);
        } {
            fx.set(\amount, amount);
        };
    };
};
handle = { |val, num, chan, src|
    if(learning and: { num < 120 }) {
        source = src; channel = chan; number = num;
        learning = false;
        "Drop FX learned source %, channel %, CC %. Return knob to zero."
            .format(src, chan + 1, num).postln;
    };
    if((src == source) and: { (chan == channel) and: { num == number } }) {
        if(armed.not and: { val <= cutoff }) {
            armed = true;
            "Drop FX armed, bypassed.".postln;
        };
        if(armed) { control.value(val) };
    };
};

~dropOff = { learning = false; armed = false; reset.value };
~dropUnload = {
    ~dropOff.value;
    closed = true;
    ready = false;
    MIDIdef.all.at(\dropKnob).notNil.if { MIDIdef(\dropKnob).free };
    "Drop FX unloaded.".postln;
};
~dropLearn = {
    ~dropOff.value;
    learning = true;
    "Move one absolute CC knob, then return to zero.".postln;
};
~dropCC = control;
~dropMode = { |name|
    if(modes.includes(name)) {
        var previous = last;
        if(mode != name) {
            reset.value;
            mode = name;
            control.value(previous);
        };
        mode.postln;
    } { "Choose lift, roll or spiral.".warn };
};
~dropBpm = { |tempo|
    bpm = tempo.clip(40, 300);
    if(fx.notNil) { fx.set(\bpm, bpm) };
};

// Each row sets beat division, feedback ceiling, echo, flange, pitch,
// reverb, final high-pass Hz, remaining direct level and LFO cycles/beat.
modes.do { |name|
    var p = switch(name,
        \lift,   { [0.75, 0.49, 0.37, 0.22, 0.44, 0.62, 1100, 0.25, 0.10] },
        \roll,   { [0.50, 0.62, 0.54, 0.32, 0.16, 0.29,  540, 0.53, 0.20] },
        \spiral, { [0.25, 0.55, 0.41, 0.42, 0.47, 0.43, 1450, 0.21, 0.32] }
    );
    SynthDef(("drop_" ++ name).asSymbol, { |amount = 0, bpm = 140|
        var dry = In.ar(0, 2);
        var x = Lag.kr(amount.clip(0, 1), 0.055);
        var beat = 60 / Lag.kr(bpm.clip(40, 300), 0.15);
        var ramp = { |lo, hi|
            var t = ((x - lo) / (hi - lo)).clip(0, 1);
            t.squared * (3 - (2 * t))
        };
        // Bring the sends in early without advancing pitch or bass removal.
        var early = ramp.(0, 0.23);
        var flangeDepth = (0.55 * early) + (0.45 * ramp.(0, 0.58));
        var sweep = flangeDepth * (1 - (0.48 * ramp.(0.62, 1)));
        var repeats = (0.42 * early) + (0.58 * ramp.(0.035, 0.72));
        var space = (0.18 * early) + (0.82 * ramp.(0.18, 0.98));
        var rise = ramp.(0.38, 1);
        var pull = ramp.(0.29, 1);
        var filtered = HPF.ar(dry, pull.linexp(0, 1, 32, p[6]));
        var core = dry + ((filtered - dry) * ramp.(0.19, 0.61));
        var send = LPF.ar(HPF.ar(core, 190), 10500);
        var speed = (p[8] / beat) * (1 + (rise * 2.2));
        var lfo = SinOsc.kr(speed, [0, 1.1]);
        var ms = 0.48 + ((lfo + 1) * (0.65 + (sweep * 1.8)));
        var flange = DelayC.ar(send, 0.008, ms * 0.001) * sweep * p[3];
        var feedback = 0.18 + ((p[1] - 0.18) * ramp.(0.12, 0.94));
        var loop = LocalIn.ar(2).reverse * feedback;
        var input = send + flange + loop;
        var duration = (beat * p[0]) - ControlDur.ir;
        var tap = DelayC.ar(input, 1.15, duration);
        var echo = LPF.ar(HPF.ar(tap, 280), 6800).tanh;
        var ratio = switch(name,
            \lift, { 2.0 },
            \roll, { 0.5 },
            \spiral, { (rise * 12).midiratio }
        );
        var voice = PitchShift.ar(send + (echo * 0.55), 0.105, ratio, 0.002, 0.006);
        var pitched = HPF.ar(voice, 210) * rise * p[4];
        var delay = echo * repeats * p[2] * (1 - (rise * 0.23));
        var feed = send + delay + (pitched * 1.4);
        var hall = FreeVerb2.ar(feed[0], feed[1], 1, 0.54 + (space * 0.39), 0.44);
        var tail = HPF.ar(hall, 240) * space * p[5];
        var direct = core * (1 - (space * (1 - p[7])));
        var returns = flange + delay + pitched + tail;
        var result = direct + (LeakDC.ar(returns).tanh * (1 - (0.15 * repeats)));

        // One block of LocalIn latency is subtracted above. The pitch and
        // reverb returns never feed back. The existing master limits the sum.
        LocalOut.ar(echo);
        ReplaceOut.ar(0, dry + ((result - dry) * Line.kr(0, 1, 0.012)));
    }).add;
};

fork {
    s.sync;
    if(closed.not) {
        ready = true;
        MIDIIn.connectAll(false);
        MIDIdef.cc(\dropKnob, handle);
        "Drop FX ready. Run ~dropLearn.() then turn your knob down.".postln;
    };
};
)
