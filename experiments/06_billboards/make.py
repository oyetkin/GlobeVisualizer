#!/usr/bin/env python3
"""Thousands of soft camera-facing sprites placed in the cloud volume, lit from the baked light (Dobashi; Harris & Lastra).

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Particle billboards", about="""The cloud is a few tens of thousands of soft sprites that always face the viewer, placed where the baked volume has cloud, coloured by its baked light and sorted back to front. The classic way to build clouds from satellite pictures; puffy and cheap per sprite, but overlapping sprites cost fill rate, and sorting costs CPU.""", refs="""Dobashi et al., Modeling of Clouds from Satellite Images Using Metaballs (Pacific Graphics 1998); Dobashi et al. (SIGGRAPH 2000); Harris &amp; Lastra, Real-Time Cloud Rendering (Eurographics 2001).""")
