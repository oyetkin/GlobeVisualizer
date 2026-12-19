#!/usr/bin/env python3
"""Ray-marched procedural volume with Nubis lighting (Schneider, Horizon Zero Dawn, SIGGRAPH 2015/2017).

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Ray march, Nubis style", about="""Every pixel marches through the cloud layer. Density comes from the satellite maps (used like the game's weather map), a vertical profile, and Perlin-Worley noise that erodes the edges; each sample marches again toward the sun. Lighting follows Nubis: Beer's law with a floor, darker thin edges (the 'powder' look), a Henyey-Greenstein phase with a silver-lining lobe. Best detail, highest cost.""", refs="""Schneider &amp; Vos, The Real-Time Volumetric Cloudscapes of Horizon Zero Dawn (SIGGRAPH 2015 Advances in Real-Time Rendering); Schneider, Nubis: Authoring Real-Time Volumetric Cloudscapes with the Decima Engine (SIGGRAPH 2017).""")
