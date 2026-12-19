#!/usr/bin/env python3
"""Stacked see-through layers that slice a baked cloud volume (the globe's Cloud depth, taken further).

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Stacked shells", about="""Horizontal see-through layers slice a small 3D texture that holds cloud density and its light, baked on the GPU whenever the sun or the shape changes. Fixed cost, no ray marching; slices show at grazing angles. It is the globe's current Cloud depth option taken further (more layers, real density, baked light).""", refs="""Kajiya &amp; Kay, Rendering Fur with Three Dimensional Textures (SIGGRAPH 1989); Lengyel et al., Real-Time Fur over Arbitrary Surfaces (I3D 2001); light baked as in Dobashi et al. (SIGGRAPH 2000).""")
