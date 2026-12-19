#!/usr/bin/env python3
"""Overlay: experiment 05 (baked volume) cross-faded with experiment 04 (ray march, multiple scattering).

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Baked volume + multiple-scattering ray march", parts=["05_baked_volume", "04_raymarch_multiscatter"], about="""Two ray marchers draw the same clouds: experiment 05 from the baked 3D texture, experiment 04 from the full procedural volume with its own light march. Both fill the screen, so the Merge slider is a cross-fade of the two pictures: 0 is 05 alone, 1 is 04 alone, 0.5 an even mix (the fine edges of 04 with the deeper baked shadows of 05). In between, the page pays for both.""", refs="""Experiments 05 and 04; see their pages for references.""")
