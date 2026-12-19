#!/usr/bin/env python3
"""Overlay: experiment 02 (stacked shells) with experiment 06 (billboards) blended over it.

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Stacked shells + billboards", parts=["02_shells", "06_billboards"], about="""The stacked layers of experiment 02 draw the clouds, and the soft sprites of experiment 06 are blended over them; both read the same baked 3D texture. The sprites hide the terraces that the layers show at low angles, without any ray marching. The Merge slider goes from the volume alone (0) through both at full strength (0.5) to the sprites alone (1).""", refs="""Experiments 02 and 06: Kajiya &amp; Kay (SIGGRAPH 1989); Lengyel et al. (I3D 2001); Dobashi et al. (1998, 2000); Harris &amp; Lastra (2001).""")
