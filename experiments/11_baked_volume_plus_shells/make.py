#!/usr/bin/env python3
"""Overlay: experiment 05 (baked volume) with experiment 02 (stacked shells) blended over it.

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Baked volume + stacked shells", parts=["05_baked_volume", "02_shells"], about="""The baked-volume ray march of experiment 05 draws the clouds and the stacked layers of experiment 02 are blended over them; both read the same baked 3D texture. The Merge slider goes from the ray march alone (0) through both at full strength (0.5) to the layers alone (1).""", refs="""Experiments 05 and 02; see their pages for references.""")
