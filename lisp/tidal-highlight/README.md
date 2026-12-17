# tidal-highlight

See which TidalCycles events are playing in Emacs. The active tokens inherit the current theme’s `highlight` face. Customize `tidal-highlight-event` with `M-x customize-face`.

## Install

Start with working TidalCycles, SuperDirt and the Emacs `tidal` package (available from MELPA). Tested with TidalCycles 1.10.1 and Emacs 30.2.

1. Download this repository and run `M-x package-install-file` on `tidal-highlight.el`.
2. Copy [BootTidal.hs](BootTidal.hs) to `~/.emacs.d/BootTidal-highlight.hs`. If you use a custom boot script, merge the editor target and OSCContext into your existing target list instead. Keep your own SuperDirt settings.
3. Add the following to your init file and restart Emacs and Tidal.

```elisp
(setq tidal-boot-script-path
      (expand-file-name "BootTidal-highlight.hs" user-emacs-directory))
(add-hook 'tidal-mode-hook #'tidal-highlight-mode)
```

Open a .tidal file, start Tidal with C-c C-s and evaluate this silent test with C-c C-e.

```haskell
once $ s "bd sn cp hh" # gain 0
```

C-c C-c evaluates a line. C-c C-e and C-Return evaluate a paragraph. Toggle with M-x tidal-highlight-mode. No Evil dependency.

Standalone hush clears all flashes. Use d1 silence or d1 $ silence on its own line to clear one channel. Start channel definitions with d1, d2, etc. Events over 150 ms late are discarded.

## Troubleshooting

The first evaluation opens UDP 127.0.0.1 port 6013. Only one Emacs instance can use it at a time. Check the *tidal* buffer for errors and verify that your boot script sends /editor/highlights to that port. M-x tidal-highlight-stop releases it.

The most recently evaluated buffer receives events. Highlights follow line insertions before a pattern. Re-evaluate after editing the pattern itself or cutting and pasting code. Quoted strings are wrapped in deltaContext, so plain Haskell strings such as parameter names may fail type checking. Disable the mode for those definitions.

## Tests

With the dependencies installed and activated, run M-x load-file on test/tidal-highlight-test.el and M-x ert with selector tidal-highlight-.

MIT license. See LICENSE.
