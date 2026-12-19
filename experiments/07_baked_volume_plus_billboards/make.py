#!/usr/bin/env python3
"""Overlay: experiment 05 (baked volume) with experiment 06 (billboards) blended over it.

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Baked volume + billboards", parts=["05_baked_volume", "06_billboards"], about="""The baked-volume ray march of experiment 05 draws the clouds, and the soft sprites of experiment 06 are blended over them, lit from the same baked 3D texture. The volume gives solid shape and shadows; the sprites add a soft, puffy surface. The Merge slider goes from the volume alone (0) through both at full strength (0.5) to the sprites alone (1).""", refs="""Experiments 05 and 06: Schneider (SIGGRAPH 2023); Dobashi et al. (Pacific Graphics 1998, SIGGRAPH 2000); Harris &amp; Lastra (Eurographics 2001).""")
