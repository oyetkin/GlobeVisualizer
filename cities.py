"""
cities.py - city name -> (latitude, longitude, IANA time zone), shared by build_globe.py and
package_globe_v2.sh.

lookup("Seattle"), lookup("izmir"), lookup("İzmir"), lookup("new-york"), lookup("Foça") all work.
Names not in the built-in table are looked up on OpenStreetMap Nominatim (needs internet); their time
zone then comes from the optional `timezonefinder` package (python3 -m pip install timezonefinder).
"""
import json, re, ssl, unicodedata, urllib.parse, urllib.request

# name: (lat, lon, tz).  Aliases share an entry via ALIASES below.
CITIES = {
    # --- United States
    "dallas": (32.7767, -96.7970, "America/Chicago"), "fort worth": (32.7555, -97.3308, "America/Chicago"),
    "houston": (29.7604, -95.3698, "America/Chicago"), "austin": (30.2672, -97.7431, "America/Chicago"),
    "san antonio": (29.4241, -98.4936, "America/Chicago"), "el paso": (31.7619, -106.4850, "America/Denver"),
    "oklahoma city": (35.4676, -97.5164, "America/Chicago"), "new orleans": (29.9511, -90.0715, "America/Chicago"),
    "chicago": (41.8781, -87.6298, "America/Chicago"), "minneapolis": (44.9778, -93.2650, "America/Chicago"),
    "st louis": (38.6270, -90.1994, "America/Chicago"), "kansas city": (39.0997, -94.5786, "America/Chicago"),
    "nashville": (36.1627, -86.7816, "America/Chicago"), "huntsville": (34.7304, -86.5861, "America/Chicago"),
    "new york": (40.7128, -74.0060, "America/New_York"), "boston": (42.3601, -71.0589, "America/New_York"),
    "philadelphia": (39.9526, -75.1652, "America/New_York"), "washington": (38.9072, -77.0369, "America/New_York"),
    "baltimore": (39.2904, -76.6122, "America/New_York"), "atlanta": (33.7490, -84.3880, "America/New_York"),
    "miami": (25.7617, -80.1918, "America/New_York"), "orlando": (28.5384, -81.3789, "America/New_York"),
    "tampa": (27.9506, -82.4572, "America/New_York"), "cape canaveral": (28.3922, -80.6077, "America/New_York"),
    "charlotte": (35.2271, -80.8431, "America/New_York"), "detroit": (42.3314, -83.0458, "America/Detroit"),
    "pittsburgh": (40.4406, -79.9959, "America/New_York"), "cleveland": (41.4993, -81.6944, "America/New_York"),
    "greenbelt": (39.0046, -76.8755, "America/New_York"), "hampton": (37.0299, -76.3452, "America/New_York"),
    "denver": (39.7392, -104.9903, "America/Denver"), "boulder": (40.0150, -105.2705, "America/Denver"),
    "salt lake city": (40.7608, -111.8910, "America/Denver"), "albuquerque": (35.0844, -106.6504, "America/Denver"),
    "phoenix": (33.4484, -112.0740, "America/Phoenix"), "tucson": (32.2226, -110.9747, "America/Phoenix"),
    "las vegas": (36.1699, -115.1398, "America/Los_Angeles"), "los angeles": (34.0522, -118.2437, "America/Los_Angeles"),
    "pasadena": (34.1478, -118.1445, "America/Los_Angeles"), "san diego": (32.7157, -117.1611, "America/Los_Angeles"),
    "san francisco": (37.7749, -122.4194, "America/Los_Angeles"), "san jose": (37.3382, -121.8863, "America/Los_Angeles"),
    "mountain view": (37.3861, -122.0839, "America/Los_Angeles"), "sacramento": (38.5816, -121.4944, "America/Los_Angeles"),
    "portland": (45.5152, -122.6784, "America/Los_Angeles"), "seattle": (47.6062, -122.3321, "America/Los_Angeles"),
    "redmond": (47.6740, -122.1215, "America/Los_Angeles"), "anchorage": (61.2181, -149.9003, "America/Anchorage"),
    "fairbanks": (64.8378, -147.7164, "America/Anchorage"), "honolulu": (21.3069, -157.8583, "Pacific/Honolulu"),
    # --- Canada, Latin America
    "toronto": (43.6532, -79.3832, "America/Toronto"), "montreal": (45.5019, -73.5674, "America/Toronto"),
    "ottawa": (45.4215, -75.6972, "America/Toronto"), "vancouver": (49.2827, -123.1207, "America/Vancouver"),
    "calgary": (51.0447, -114.0719, "America/Edmonton"), "mexico city": (19.4326, -99.1332, "America/Mexico_City"),
    "monterrey": (25.6866, -100.3161, "America/Monterrey"), "cancun": (21.1619, -86.8515, "America/Cancun"),
    "havana": (23.1136, -82.3666, "America/Havana"), "panama city": (8.9824, -79.5199, "America/Panama"),
    "bogota": (4.7110, -74.0721, "America/Bogota"), "lima": (-12.0464, -77.0428, "America/Lima"),
    "quito": (-0.1807, -78.4678, "America/Guayaquil"), "caracas": (10.4806, -66.9036, "America/Caracas"),
    "santiago": (-33.4489, -70.6693, "America/Santiago"), "buenos aires": (-34.6037, -58.3816, "America/Argentina/Buenos_Aires"),
    "sao paulo": (-23.5505, -46.6333, "America/Sao_Paulo"), "rio de janeiro": (-22.9068, -43.1729, "America/Sao_Paulo"),
    "brasilia": (-15.7939, -47.8828, "America/Sao_Paulo"), "montevideo": (-34.9011, -56.1645, "America/Montevideo"),
    # --- Turkey
    "istanbul": (41.0082, 28.9784, "Europe/Istanbul"), "ankara": (39.9334, 32.8597, "Europe/Istanbul"),
    "izmir": (38.4237, 27.1428, "Europe/Istanbul"), "foca": (38.6703, 26.7570, "Europe/Istanbul"),
    "gaziantep": (37.0662, 37.3833, "Europe/Istanbul"), "antalya": (36.8969, 30.7133, "Europe/Istanbul"),
    "bursa": (40.1885, 29.0610, "Europe/Istanbul"), "adana": (37.0000, 35.3213, "Europe/Istanbul"),
    "konya": (37.8746, 32.4932, "Europe/Istanbul"), "trabzon": (41.0027, 39.7168, "Europe/Istanbul"),
    "eskisehir": (39.7767, 30.5206, "Europe/Istanbul"), "kayseri": (38.7312, 35.4787, "Europe/Istanbul"),
    "diyarbakir": (37.9144, 40.2306, "Europe/Istanbul"), "erzurum": (39.9043, 41.2679, "Europe/Istanbul"),
    "bodrum": (37.0344, 27.4305, "Europe/Istanbul"), "canakkale": (40.1553, 26.4142, "Europe/Istanbul"),
    # --- Europe
    "london": (51.5074, -0.1278, "Europe/London"), "dublin": (53.3498, -6.2603, "Europe/Dublin"),
    "edinburgh": (55.9533, -3.1883, "Europe/London"), "paris": (48.8566, 2.3522, "Europe/Paris"),
    "brussels": (50.8503, 4.3517, "Europe/Brussels"), "amsterdam": (52.3676, 4.9041, "Europe/Amsterdam"),
    "berlin": (52.5200, 13.4050, "Europe/Berlin"), "munich": (48.1351, 11.5820, "Europe/Berlin"),
    "frankfurt": (50.1109, 8.6821, "Europe/Berlin"), "darmstadt": (49.8728, 8.6512, "Europe/Berlin"),
    "zurich": (47.3769, 8.5417, "Europe/Zurich"), "geneva": (46.2044, 6.1432, "Europe/Zurich"),
    "vienna": (48.2082, 16.3738, "Europe/Vienna"), "prague": (50.0755, 14.4378, "Europe/Prague"),
    "warsaw": (52.2297, 21.0122, "Europe/Warsaw"), "budapest": (47.4979, 19.0402, "Europe/Budapest"),
    "rome": (41.9028, 12.4964, "Europe/Rome"), "milan": (45.4642, 9.1900, "Europe/Rome"),
    "madrid": (40.4168, -3.7038, "Europe/Madrid"), "barcelona": (41.3874, 2.1686, "Europe/Madrid"),
    "lisbon": (38.7223, -9.1393, "Europe/Lisbon"), "athens": (37.9838, 23.7275, "Europe/Athens"),
    "thessaloniki": (40.6401, 22.9444, "Europe/Athens"), "sofia": (42.6977, 23.3219, "Europe/Sofia"),
    "bucharest": (44.4268, 26.1025, "Europe/Bucharest"), "belgrade": (44.7866, 20.4489, "Europe/Belgrade"),
    "kyiv": (50.4501, 30.5234, "Europe/Kyiv"), "moscow": (55.7558, 37.6173, "Europe/Moscow"),
    "saint petersburg": (59.9311, 30.3609, "Europe/Moscow"), "stockholm": (59.3293, 18.0686, "Europe/Stockholm"),
    "oslo": (59.9139, 10.7522, "Europe/Oslo"), "copenhagen": (55.6761, 12.5683, "Europe/Copenhagen"),
    "helsinki": (60.1699, 24.9384, "Europe/Helsinki"), "reykjavik": (64.1466, -21.9426, "Atlantic/Reykjavik"),
    "nicosia": (35.1856, 33.3823, "Asia/Nicosia"), "tbilisi": (41.7151, 44.8271, "Asia/Tbilisi"),
    "baku": (40.4093, 49.8671, "Asia/Baku"), "yerevan": (40.1792, 44.4991, "Asia/Yerevan"),
    # --- Middle East, Africa
    "cairo": (30.0444, 31.2357, "Africa/Cairo"), "tel aviv": (32.0853, 34.7818, "Asia/Jerusalem"),
    "jerusalem": (31.7683, 35.2137, "Asia/Jerusalem"), "amman": (31.9454, 35.9284, "Asia/Amman"),
    "beirut": (33.8938, 35.5018, "Asia/Beirut"), "damascus": (33.5138, 36.2765, "Asia/Damascus"),
    "baghdad": (33.3152, 44.3661, "Asia/Baghdad"), "tehran": (35.6892, 51.3890, "Asia/Tehran"),
    "riyadh": (24.7136, 46.6753, "Asia/Riyadh"), "jeddah": (21.4858, 39.1925, "Asia/Riyadh"),
    "mecca": (21.3891, 39.8579, "Asia/Riyadh"), "doha": (25.2854, 51.5310, "Asia/Qatar"),
    "dubai": (25.2048, 55.2708, "Asia/Dubai"), "abu dhabi": (24.4539, 54.3773, "Asia/Dubai"),
    "muscat": (23.5880, 58.3829, "Asia/Muscat"), "kuwait": (29.3759, 47.9774, "Asia/Kuwait"),
    "casablanca": (33.5731, -7.5898, "Africa/Casablanca"), "algiers": (36.7538, 3.0588, "Africa/Algiers"),
    "tunis": (36.8065, 10.1815, "Africa/Tunis"), "lagos": (6.5244, 3.3792, "Africa/Lagos"),
    "accra": (5.6037, -0.1870, "Africa/Accra"), "dakar": (14.7167, -17.4677, "Africa/Dakar"),
    "addis ababa": (8.9806, 38.7578, "Africa/Addis_Ababa"), "nairobi": (-1.2921, 36.8219, "Africa/Nairobi"),
    "kinshasa": (-4.4419, 15.2663, "Africa/Kinshasa"), "johannesburg": (-26.2041, 28.0473, "Africa/Johannesburg"),
    "cape town": (-33.9249, 18.4241, "Africa/Johannesburg"),
    # --- Asia, Oceania
    "karachi": (24.8607, 67.0011, "Asia/Karachi"), "lahore": (31.5204, 74.3587, "Asia/Karachi"),
    "delhi": (28.7041, 77.1025, "Asia/Kolkata"), "mumbai": (19.0760, 72.8777, "Asia/Kolkata"),
    "bangalore": (12.9716, 77.5946, "Asia/Kolkata"), "chennai": (13.0827, 80.2707, "Asia/Kolkata"),
    "kolkata": (22.5726, 88.3639, "Asia/Kolkata"), "dhaka": (23.8103, 90.4125, "Asia/Dhaka"),
    "kathmandu": (27.7172, 85.3240, "Asia/Kathmandu"), "yangon": (16.8409, 96.1735, "Asia/Yangon"), "colombo": (6.9271, 79.8612, "Asia/Colombo"),
    "tashkent": (41.2995, 69.2401, "Asia/Tashkent"), "almaty": (43.2220, 76.8512, "Asia/Almaty"),
    "bangkok": (13.7563, 100.5018, "Asia/Bangkok"), "hanoi": (21.0278, 105.8342, "Asia/Bangkok"),
    "ho chi minh city": (10.8231, 106.6297, "Asia/Ho_Chi_Minh"), "kuala lumpur": (3.1390, 101.6869, "Asia/Kuala_Lumpur"),
    "singapore": (1.3521, 103.8198, "Asia/Singapore"), "jakarta": (-6.2088, 106.8456, "Asia/Jakarta"),
    "manila": (14.5995, 120.9842, "Asia/Manila"), "hong kong": (22.3193, 114.1694, "Asia/Hong_Kong"),
    "taipei": (25.0330, 121.5654, "Asia/Taipei"), "shanghai": (31.2304, 121.4737, "Asia/Shanghai"),
    "beijing": (39.9042, 116.4074, "Asia/Shanghai"), "guangzhou": (23.1291, 113.2644, "Asia/Shanghai"),
    "shenzhen": (22.5431, 114.0579, "Asia/Shanghai"), "chengdu": (30.5728, 104.0668, "Asia/Shanghai"),
    "seoul": (37.5665, 126.9780, "Asia/Seoul"), "tokyo": (35.6762, 139.6503, "Asia/Tokyo"),
    "osaka": (34.6937, 135.5023, "Asia/Tokyo"), "sapporo": (43.0618, 141.3545, "Asia/Tokyo"),
    "ulaanbaatar": (47.8864, 106.9057, "Asia/Ulaanbaatar"), "vladivostok": (43.1198, 131.8869, "Asia/Vladivostok"),
    "sydney": (-33.8688, 151.2093, "Australia/Sydney"), "melbourne": (-37.8136, 144.9631, "Australia/Melbourne"),
    "brisbane": (-27.4698, 153.0251, "Australia/Brisbane"), "perth": (-31.9505, 115.8605, "Australia/Perth"),
    "adelaide": (-34.9285, 138.6007, "Australia/Adelaide"), "darwin": (-12.4634, 130.8456, "Australia/Darwin"),
    "auckland": (-36.8485, 174.7633, "Pacific/Auckland"), "wellington": (-41.2865, 174.7762, "Pacific/Auckland"),
    "fiji": (-18.1248, 178.4501, "Pacific/Fiji"), "guam": (13.4443, 144.7937, "Pacific/Guam"),
}

# abbreviations and alternate names / spellings (no historical names for Turkish cities)
ALIASES = {
    "nyc": "new york", "new york city": "new york", "la": "los angeles", "sf": "san francisco",
    "washington dc": "washington", "dc": "washington", "st. louis": "st louis", "saint louis": "st louis",
    "dfw": "dallas", "antep": "gaziantep", "kiev": "kyiv", "bengaluru": "bangalore",
    "peking": "beijing", "bombay": "mumbai", "calcutta": "kolkata", "madras": "chennai",
    "saigon": "ho chi minh city", "rangoon": "yangon",
    "st petersburg": "saint petersburg", "sankt peterburg": "saint petersburg", "mexico": "mexico city",
    "sao paolo": "sao paulo", "kuwait city": "kuwait", "rio": "rio de janeiro", "hcmc": "ho chi minh city",
}


# proper spellings shown when the name is typed in plain lowercase / ASCII
DISPLAY = {"izmir": "İzmir", "foca": "Foça", "istanbul": "İstanbul", "eskisehir": "Eskişehir", "canakkale": "Çanakkale",
           "diyarbakir": "Diyarbakır", "sao paulo": "São Paulo", "brasilia": "Brasília", "bogota": "Bogotá",
           "montreal": "Montréal", "zurich": "Zürich", "reykjavik": "Reykjavík", "st louis": "St. Louis",
           "washington": "Washington, D.C.", "kyiv": "Kyiv", "cancun": "Cancún", "ho chi minh city": "Ho Chi Minh City"}


def norm(s):
    """'İzmir' -> 'izmir', 'new-york' -> 'new york', 'Foça, Turkey' -> 'foca'."""
    s = s.replace("ı", "i").replace("İ", "I")
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode().casefold()
    s = s.split(",")[0].replace("-", " ").replace("_", " ").replace(".", "")
    return re.sub(r"\s+", " ", re.sub(r"[^a-z ]", " ", s)).strip()


def _tz_for(lat, lon):
    try:
        from timezonefinder import TimezoneFinder
        return TimezoneFinder().timezone_at(lat=lat, lng=lon)
    except Exception:
        return None


def lookup(name, online=True):
    """Return dict(label, lat, lon, tz) or raise LookupError. tz may be None for online-only hits."""
    raw = norm(name)
    key = ALIASES.get(raw, raw)
    label = name.split(",")[0].strip().replace("-", " ").replace("_", " ")
    if key != raw or label.islower() or label.isascii() and label.lower() == key:
        label = DISPLAY.get(key, key.title())     # alias or plain typing -> canonical spelling
    if key in CITIES:
        lat, lon, tz = CITIES[key]
        return {"label": label, "lat": lat, "lon": lon, "tz": tz, "source": "built-in"}
    if not online:
        raise LookupError(f"'{name}' is not in the built-in city list")
    url = "https://nominatim.openstreetmap.org/search?" + urllib.parse.urlencode({"q": name.replace("-", " "), "format": "json", "limit": 1})
    try:
        try:
            import certifi; ctx = ssl.create_default_context(cafile=certifi.where())
        except ImportError:
            ctx = ssl.create_default_context()
        req = urllib.request.Request(url, headers={"User-Agent": "globe-kit cities.py"})
        with urllib.request.urlopen(req, timeout=20, context=ctx) as r:
            hit = json.load(r)
    except Exception as e:
        raise LookupError(f"'{name}' is not in the built-in city list and the OpenStreetMap lookup failed ({e})")
    if not hit:
        raise LookupError(f"'{name}' not found")
    lat, lon = float(hit[0]["lat"]), float(hit[0]["lon"])
    return {"label": label, "lat": lat, "lon": lon, "tz": _tz_for(lat, lon), "source": hit[0].get("display_name", "OpenStreetMap")}


if __name__ == "__main__":
    import sys
    for n in sys.argv[1:] or ["Seattle", "izmir", "İzmir", "new-york", "Foça", "nyc"]:
        try:
            print(f"{n!r:16} -> {lookup(n, online=False)}")
        except LookupError as e:
            print(f"{n!r:16} -> {e}")
