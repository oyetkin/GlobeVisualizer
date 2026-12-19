#!/usr/bin/env python3
"""Rebuild ../cloud_experiment_results.pdf from the stills in this folder (pip install reportlab pillow)."""
import io, pathlib
from PIL import Image as PI
from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import Image, PageBreak, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle, KeepTogether

HERE = pathlib.Path(__file__).resolve().parent
F = "/usr/share/fonts/truetype/dejavu/DejaVuSans"
try:
    pdfmetrics.registerFont(TTFont("B", F + ".ttf")); pdfmetrics.registerFont(TTFont("BB", F + "-Bold.ttf")); pdfmetrics.registerFont(TTFont("BI", F + "-Oblique.ttf"))
    pdfmetrics.registerFontFamily("B", normal="B", bold="BB", italic="BI", boldItalic="BB")
except Exception:
    raise SystemExit("needs the DejaVu Sans fonts (fonts-dejavu)")
INK = colors.HexColor("#1b2430"); MUTE = colors.HexColor("#5b6878"); ACC = colors.HexColor("#1f5f99")
P = ParagraphStyle("p", fontName="B", fontSize=9.6, leading=14, textColor=INK, alignment=TA_LEFT, spaceAfter=6)
H1 = ParagraphStyle("h1", parent=P, fontName="BB", fontSize=20, leading=25, spaceAfter=4)
H2 = ParagraphStyle("h2", parent=P, fontName="BB", fontSize=13, leading=17, spaceBefore=10, spaceAfter=5, textColor=ACC)
CAP = ParagraphStyle("cap", parent=P, fontSize=8.3, leading=11.5, textColor=MUTE, spaceAfter=10)
SM = ParagraphStyle("sm", parent=P, fontSize=8.2, leading=11.2, spaceAfter=0)
SMB = ParagraphStyle("smb", parent=SM, fontName="BB")
REF = ParagraphStyle("ref", parent=P, fontSize=8.1, leading=11, leftIndent=16, firstLineIndent=-16, spaceAfter=2)
BUL = ParagraphStyle("bul", parent=P, leftIndent=12, firstLineIndent=-9, spaceAfter=3)
W = A4[0] - 36 * mm

def fig(name, caption, width=W):
    im = PI.open(HERE / name).convert("RGB"); buf = io.BytesIO(); im.save(buf, "JPEG", quality=82); buf.seek(0)
    return KeepTogether([Image(buf, width=width, height=width * im.size[1] / im.size[0]), Spacer(1, 3), Paragraph(caption, CAP)])
def bullets(items): return [Paragraph("•  " + t, BUL) for t in items]
def table(rows, widths, head=True):
    t = Table([[Paragraph(c, SMB if (head and i == 0) else SM) for c in r] for i, r in enumerate(rows)], colWidths=widths, repeatRows=1 if head else 0)
    t.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "TOP"), ("LINEBELOW", (0, 0), (-1, -2), .4, colors.HexColor("#cfd6de")),
        ("LINEBELOW", (0, 0), (-1, 0), .9, INK), ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#eef2f6")),
        ("TOPPADDING", (0, 0), (-1, -1), 4), ("BOTTOMPADDING", (0, 0), (-1, -1), 4), ("LEFTPADDING", (0, 0), (-1, -1), 4), ("RIGHTPADDING", (0, 0), (-1, -1), 4)]))
    return t

S = []
S += [Paragraph("Cloud experiments: results and recommendation", H1),
      Paragraph("GlobeVisualizer · SIGGRAPH 2027 VR project · 19 December 2026 · code and live pages in <font color='#1f5f99'>experiments/</font> of the repository", CAP)]
S += [Paragraph("Summary", H2),
      Paragraph("The globe draws clouds as a shaded surface on top of satellite cloud-top heights, optionally with a few see-through layers under it. "
                "This study asked what the graphics literature offers beyond that, and tried six methods on three real cloud samples cut from the globe. "
                "Each method is a small program that takes a cloud PNG and writes a self-contained WebGL2 page.", P),
      Paragraph("<b>Recommendation: experiment 05, the baked volume.</b> Cloud density and its lighting are computed on the GPU into a small 3D texture whenever the sun or the "
                "cloud field changes; drawing a frame then takes a short ray march of one or two texture reads per step. It keeps almost all of the look of the full ray marchers "
                "(03, 04) at a fraction of their per-pixel work, and the same baked texture can also feed the globe's existing shell layers (02) as a fixed-cost fallback for the Quest 2. "
                "The physically based light of experiment 04 is the one to bake.", P),
      Paragraph("Not yet known: frame rates on a headset. The stills here were rendered with a software renderer, which says little about a mobile GPU. "
                "Every page shows its frame rate, so the gallery pages can be opened in the Quest browser to measure.", P)]
S += [Paragraph("1  Inputs", H2),
      Paragraph("A cloud PNG is a grey + alpha image: alpha is cloud opacity and grey is cloud-top height (0 to 255 for 0 to 20 km). Text fields in the file carry the scale and the "
                "sun's direction. The three samples come from the globe build of 24 July 2024, 09:00 UTC, at the globe's 4096-pixel resolution (about 10 km per pixel), "
                "256 × 256 pixels each, about 2,500 km across. They are in <font color='#1f5f99'>experiments/samples/</font>.", P),
      fig("inputs.png", "Figure 1. The samples. Columns: Typhoon Gaemi east of Taiwan (22.5°N 124°E; tops to 17.5 km, low sun), convection over West Africa (10°N 4°E; "
          "broken cloud, tops to 15.7 km), a front and low in the southern Indian Ocean (43°S 50°E; tops to 12.7 km). Rows: opacity, cloud-top height (brighter is higher), surface.", W * .47)]
S += [Paragraph("2  What the literature offers", H2),
      Paragraph("<b>Building 3D clouds from satellite pictures.</b> Dobashi and colleagues fitted fields of metaballs (soft spheres) to satellite images of typhoons so that the rendered "
                "result matched the picture [5], and later animated and lit such particle clouds on graphics hardware [6]; Harris and Lastra made the particle approach fast enough "
                "for flight simulators with precomputed lighting and impostors [7]. Our data is richer than theirs: we have a measured top height as well as opacity. "
                "What is still missing is the cloud base. The satellite cloud climatology ISCCP classifies cloud type from exactly our two quantities, top height and optical "
                "thickness [18]; the experiments use that idea to estimate thickness (opaque and high is deep convection with a low base; faint and high is a thin cirrus sheet).", P),
      Paragraph("<b>Procedural volumes.</b> Guerrilla's Nubis system for Horizon Zero Dawn [11, 13] models clouds as a 2D weather map (coverage, type) extruded through vertical profiles and "
                "eroded by tiling Perlin-Worley noise, then ray-marched. Our opacity and height maps are a measured weather map, so the method transfers directly. "
                "Its 2023 successor, Nubis Cubed [16], moves to voxel clouds stored in 3D textures to make close and fly-through views affordable.", P),
      Paragraph("<b>Lighting.</b> Clouds are bright inside because light scatters many times [2, 4, 9]. Real-time systems approximate this: Nubis combines Beer's law with an artistic "
                "'powder' darkening of thin edges [11, 13]; Wrenninge and colleagues sum a few 'octaves' of scattering, each reaching deeper with less energy and less directionality [10]; "
                "Hillaire adopted that in Frostbite together with an energy-conserving integration step [12]. Jendersie and d'Eon give a cheap fit to the Mie phase function of water "
                "droplets [17]. Kallweit and colleagues predict multiple scattering with a neural network [14], which is beyond a mobile headset today.", P),
      Paragraph("<b>Cheaper representations.</b> Textured surfaces standing in for volumes go back to Gardner [1]. Stacked translucent shells come from fur rendering [3, 8] and are what the "
                "globe's 'Cloud depth' option already does in a simple form.", P)]
S += [Paragraph("3  One cloud model, six ways to draw it", H2),
      Paragraph("All experiments except the baseline share one density function, so differences in the pictures come from the drawing method, not the shape:", P)]
S += bullets(["<b>Coverage and top</b> are the measured opacity and top height, lightly smoothed.",
              "<b>Base</b> is estimated from opacity and height as described above (never measured).",
              "<b>Vertical profile</b>: a rounded bottom, and billows confined to the top 2 km or so, so the measured top relief survives.",
              "<b>Noise</b>: a tiling 3D Perlin-Worley texture, generated on the GPU at page load, bends the outline (domain warp) and erodes cloud where coverage is low; finer Worley noise frays the edges.",
              "<b>Height ×</b> exaggerates the vertical scale as on the globe (× 20 in all figures)."])
S += [Spacer(1, 4), table([
    ["", "Experiment", "How it draws", "After"],
    ["01", "Height field (baseline)", "The cloud top as one displaced, shaded surface with noise-feathered edges. What the globe does today.", "[1]"],
    ["02", "Stacked shells", "32 (up to 96) horizontal see-through layers that sample a baked 3D texture of density and light.", "[3, 8, 6]"],
    ["03", "Ray march, Nubis style", "Each pixel marches through the procedural volume; each sample marches again toward the sun. Nubis lighting.", "[11, 13]"],
    ["04", "Ray march, multiple scattering", "Same march; scattering octaves, Mie-fit phase function, energy-conserving steps, sky light.", "[12, 10, 17]"],
    ["05", "Baked volume", "Density and light (direct sun, scattered light, open sky) baked into a 192 × 192 × 48 texture; short march with one or two reads per step.", "[16, 6, 7]"],
    ["06", "Particle billboards", "Tens of thousands of soft camera-facing sprites placed in the baked volume, sorted back to front.", "[5, 6, 7]"],
], [9 * mm, 38 * mm, W - 9 * mm - 38 * mm - 20 * mm, 20 * mm])]
S += [PageBreak(), Paragraph("4  Results", H2),
      fig("sahel_closeup.png", "Figure 2. West Africa, low view. Top row: 01 height field, 02 shells, 03 Nubis ray march. Bottom row: 04 multiple scattering, 05 baked volume, 06 billboards. "
          "The baseline (01) is a draped sheet with see-through sides. The volume methods give clouds with sides and depth. Shells (02) show their layers as terraces at this angle. "
          "The ray marchers (03, 04) have the finest edges; the baked volume (05) is slightly softer with deeper shadows; billboards (06) are blurry up close."),
      fig("typhoon_overview.png", "Figure 3. Typhoon Gaemi, overview, same order. With solid overcast the methods converge: seen from above, the difference is mostly surface texture and "
          "how the edge of the cloud shield breaks up. This is the globe's most common view, which is why the baseline has served well so far."),
      fig("front_closeup.png", "Figure 4. Southern Ocean front, low view with a low sun (27°). Thin and broken cloud is where the baseline fails most visibly (grey stretched sheets), "
          "and where volume methods help most."),
      fig("sahel_overview.png", "Figure 5. West Africa, overview."),
      fig("typhoon_closeup.png", "Figure 6. Typhoon Gaemi, low view across the cloud shield."),
      fig("front_overview.png", "Figure 7. Southern Ocean front, overview.")]
S += [Paragraph("5  Comparison", H2),
      table([
    ["", "From above", "From the side / close", "Work per cloudy pixel (texture reads)", "When the sun or clouds change", "Software-render time*"],
    ["01 height field", "Good", "Hollow sheet", "about 30, one layer", "Nothing to redo", "1.0 s"],
    ["02 shells", "Good", "Good, but layers show at grazing angles", "2 per layer × 32 layers, blended 32 deep", "Re-bake volume", "0.9–1.1 s"],
    ["03 Nubis march", "Very good", "Very good; some grain", "about 22 per sample; 200–450 typical, more at worst", "Nothing to redo", "2.4–3.0 s"],
    ["04 multi-scatter march", "Very good, most natural light", "Very good; some grain", "as 03", "Nothing to redo", "2.4–2.9 s"],
    ["05 baked volume", "Very good", "Good; softer edges, deepest shadows", "1–2 per sample; 50–100 typical", "Re-bake volume (about 55 M reads, spread over frames)", "0.7 s"],
    ["06 billboards", "Fair, grainy", "Blurry, puffy", "1 per sprite, many sprites deep; CPU sort", "Re-bake and re-scatter", "0.6–4.3 s"],
], [27 * mm, 24 * mm, 30 * mm, 36 * mm, 32 * mm, W - 149 * mm]),
      Paragraph("* One 720 × 450 frame in Chrome's software renderer (SwiftShader, two CPU cores), low view. It is a CPU, not a GPU: read it only as a rough ordering. "
                "Texture-read counts are from the shader code. Real frame rates must be measured on the headset.", CAP)]
S += [Paragraph("6  Recommendation and next steps", H2)]
S += bullets([
    "<b>Adopt the baked volume (05) as the cloud renderer for close and side views</b>, with the multiple-scattering light of 04 baked in (it already is in the experiment's bake). "
    "The bake runs on the GPU in the page, so animated globes can re-light every satellite frame without adding to the page size.",
    "<b>Stage 1, low risk:</b> keep the globe's shell meshes but feed them from the baked 3D texture (experiment 02). Cost is fixed and known, and it replaces the current estimated-base shading with real density and light.",
    "<b>Stage 2:</b> ray-march the baked texture inside the cloud shell (05) on desktop and Vision Pro, and on Quest when the frame rate holds; the automatic quality control already in the viewer can switch between the two.",
    "<b>Keep the height field (01) as the far view.</b> From above the methods look alike, and it is by far the cheapest.",
    "<b>Before integrating:</b> measure the gallery pages in the Quest 2 browser; move the model from a flat patch to the sphere (a longitude × latitude × height texture; the whole globe at "
    "1024 × 512 × 32 is 64 MB, so either a coarser grid with runtime detail noise or only the hemisphere facing the viewer); choose cloud-type-dependent detail (streaky cirrus, cellular low cloud).",
    "<b>Not recommended:</b> billboards (06), because fill rate and sorting are exactly what the Quest 2 lacks; the full ray marchers (03, 04) on the headset, because of cost. They remain useful as the reference look."])
S += [Paragraph("7  Limits of this study", H2)]
S += bullets(["The experiments draw a flat patch, not the sphere, and are not yet WebXR pages.",
              "Cloud bases are estimated; only opacity and top height are measured.",
              "The samples are about 10 km per pixel. Everything finer than that is procedural noise, not data.",
              "Performance was not measured on a GPU. The ordering of costs is from shader work counts and a software renderer.",
              "The look was tuned briefly by eye on three samples; each page has sliders (density, billows, detail, sun) for further tuning."])
S += [Paragraph("References", H2)]
for r in [
    "[1] G. Gardner. Visual simulation of clouds. SIGGRAPH 1985.",
    "[2] J. Kajiya, B. Von Herzen. Ray tracing volume densities. SIGGRAPH 1984.",
    "[3] J. Kajiya, T. Kay. Rendering fur with three dimensional textures. SIGGRAPH 1989.",
    "[4] T. Nishita, Y. Dobashi, E. Nakamae. Display of clouds taking into account multiple anisotropic scattering and sky light. SIGGRAPH 1996.",
    "[5] Y. Dobashi, T. Nishita, H. Yamashita, T. Okita. Modeling of clouds from satellite images using metaballs. Pacific Graphics 1998. Journal version: Using metaballs to modeling and animate clouds from satellite images. The Visual Computer 15, 1999. doi:10.1007/s003710050193",
    "[6] Y. Dobashi, K. Kaneda, H. Yamashita, T. Okita, T. Nishita. A simple, efficient method for realistic animation of clouds. SIGGRAPH 2000.",
    "[7] M. Harris, A. Lastra. Real-time cloud rendering. Computer Graphics Forum 20(3) (Eurographics 2001). doi:10.1111/1467-8659.00500",
    "[8] J. Lengyel, E. Praun, A. Finkelstein, H. Hoppe. Real-time fur over arbitrary surfaces. I3D 2001.",
    "[9] A. Bouthors, F. Neyret, N. Max, E. Bruneton, C. Crassin. Interactive multiple anisotropic scattering in clouds. I3D 2008.",
    "[10] M. Wrenninge, C. Kulla, V. Lundqvist. Oz: the great and volumetric. SIGGRAPH 2013 Talks. doi:10.1145/2504459.2504518",
    "[11] A. Schneider, N. Vos. The real-time volumetric cloudscapes of Horizon Zero Dawn. SIGGRAPH 2015, Advances in Real-Time Rendering course. advances.realtimerendering.com/s2015",
    "[12] S. Hillaire. Physically based sky, atmosphere and cloud rendering in Frostbite. SIGGRAPH 2016, Physically Based Shading in Theory and Practice course.",
    "[13] A. Schneider. Nubis: authoring real-time volumetric cloudscapes with the Decima engine. SIGGRAPH 2017, Advances in Real-Time Rendering course. advances.realtimerendering.com/s2017",
    "[14] S. Kallweit, T. Müller, B. McWilliams, M. Gross, J. Novák. Deep scattering: rendering atmospheric clouds with radiance-predicting neural networks. ACM Transactions on Graphics 36(6) (SIGGRAPH Asia 2017). arXiv:1709.05418",
    "[15] A. Schneider. Nubis, evolved: real-time volumetric clouds for skies, environments and VFX. SIGGRAPH 2022, Advances in Real-Time Rendering course.",
    "[16] A. Schneider. Nubis cubed: methods (and madness) to model and render immersive real-time voxel-based clouds. SIGGRAPH 2023, Advances in Real-Time Rendering course. advances.realtimerendering.com/s2023",
    "[17] J. Jendersie, E. d'Eon. An approximate Mie scattering function for fog and cloud rendering. SIGGRAPH 2023 Talks. doi:10.1145/3587421.3595409",
    "[18] W. Rossow, R. Schiffer. Advances in understanding clouds from ISCCP. Bulletin of the American Meteorological Society 80(11), 1999.",
]: S.append(Paragraph(r, REF))

def foot(c, d):
    c.saveState(); c.setFont("B", 7.5); c.setFillColor(MUTE)
    c.drawString(18 * mm, 10 * mm, "Cloud experiments: results and recommendation"); c.drawRightString(A4[0] - 18 * mm, 10 * mm, str(d.page)); c.restoreState()
out = HERE.parent / "cloud_experiment_results.pdf"
SimpleDocTemplate(str(out), pagesize=A4, leftMargin=18 * mm, rightMargin=18 * mm, topMargin=16 * mm, bottomMargin=17 * mm,
                  title="Cloud experiments: results and recommendation", author="GlobeVisualizer").build(S, onFirstPage=foot, onLaterPages=foot)
print("wrote", out, f"{out.stat().st_size / 1e6:.1f} MB")
