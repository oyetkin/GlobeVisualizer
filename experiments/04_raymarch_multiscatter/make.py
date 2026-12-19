#!/usr/bin/env python3
"""Same ray-marched volume, physically based lighting (Hillaire 2016; Wrenninge 2013; Jendersie & d'Eon 2023).

  ./make.py CLOUD.png [-o page.html] [--ground surface.jpg] [--exag 20]
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lab"))
import cloudlab
cloudlab.main(__file__, title="Ray march, multiple scattering", about="""The same ray-marched volume as experiment 03, lit the physically based way: energy-conserving integration of each step, several 'octaves' of scattering that reach deeper with less direction (why real clouds are white inside, not grey), a fitted Mie phase function for water droplets, and sky light from above.""", refs="""Hillaire, Physically Based Sky, Atmosphere and Cloud Rendering in Frostbite (SIGGRAPH 2016); Wrenninge, Kulla &amp; Lundqvist, Oz: The Great and Volumetric (SIGGRAPH 2013); Jendersie &amp; d'Eon, An Approximate Mie Scattering Function for Fog and Cloud Rendering (SIGGRAPH 2023).""")
