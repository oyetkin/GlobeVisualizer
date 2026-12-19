#!/usr/bin/env python3
"""Baseline: the cloud top as a displaced, shaded surface (what the globe does today).

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Height field (baseline)", about="""The cloud top is a single surface pushed up to the measured height and shaded like a landscape, with noise feathering its edges. This is what the globe draws today (Soft clouds). Cheapest by far, but hollow from the side.""", refs="""After Gardner, Visual Simulation of Clouds (SIGGRAPH 1985): textured surfaces standing in for volumes.""")
