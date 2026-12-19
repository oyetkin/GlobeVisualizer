#!/usr/bin/env python3
"""Ray march through a baked volume: density and light precomputed into a 3D texture (Nubis Cubed 2023; Dobashi 2000).

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Baked volume", about="""Density and its lighting (sun, scattered light, open sky) are baked on the GPU into a small 3D texture whenever the sun or the shape changes. Each pixel then needs only a few dozen steps of one texture read each, with optional fine noise at the edges. A fraction of the cost of experiments 03 and 04 for a similar look: the candidate for the headset.""", refs="""Schneider, Nubis Cubed: Methods (and Madness) to Model and Render Immersive Real-Time Voxel-Based Clouds (SIGGRAPH 2023); Dobashi et al., A Simple, Efficient Method for Realistic Animation of Clouds (SIGGRAPH 2000); Harris &amp; Lastra, Real-Time Cloud Rendering (Eurographics 2001).""")
