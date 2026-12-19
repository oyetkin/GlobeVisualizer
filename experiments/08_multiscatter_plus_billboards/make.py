#!/usr/bin/env python3
"""Overlay: experiment 04 (ray march, multiple scattering) with experiment 06 (billboards) blended over it.

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Multiple-scattering ray march + billboards", parts=["04_raymarch_multiscatter", "06_billboards"], about="""The full ray march of experiment 04 draws the clouds with its physically based light, and the soft sprites of experiment 06 are blended over them. The sprites take their light from the baked 3D texture, so the two layers are lit by slightly different models. The Merge slider goes from the volume alone (0) through both at full strength (0.5) to the sprites alone (1).""", refs="""Experiments 04 and 06: Hillaire (SIGGRAPH 2016); Wrenninge et al. (SIGGRAPH 2013); Jendersie &amp; d'Eon (SIGGRAPH 2023); Dobashi et al. (1998, 2000); Harris &amp; Lastra (2001).""")
