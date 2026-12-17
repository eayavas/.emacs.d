:set -fno-warn-orphans -Wno-type-defaults -XMultiParamTypeClasses -XOverloadedStrings
:set prompt ""

import Sound.Tidal.Boot

default (Rational, Integer, Double, Pattern String)

-- Keep editor timestamps aligned with the audio target.
let editorTarget = Target { oName = "editor", oAddress = "127.0.0.1", oPort = 6013, oLatency = oLatency (fst (head mkOscMap)), oSchedule = Pre BundleStamp, oWindow = Nothing, oHandshake = False, oBusPort = Nothing }
let editorShape = OSCContext "/editor/highlights"

tidalInst <- mkTidalWith (mkOscMap ++ [(editorTarget, [editorShape])]) defaultConfig

instance Tidally where tidal = tidalInst

:set prompt "tidal> "
:set prompt-cont ""
