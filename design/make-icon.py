"""Draws the PinchDesk icon: a pointer with a flowing tail. Writes AppIcon.svg."""
from math import hypot
from pathlib import Path

def bezier(p, t):
    a, b, c, d = p
    u = 1 - t
    return tuple(u**3*a[i] + 3*u*u*t*b[i] + 3*u*t*t*c[i] + t**3*d[i] for i in (0, 1))

def ribbon(curves, start, end, power=1.0, steps=60):
    """A band along the curves whose width runs smoothly from start to end."""
    pts = [bezier(c, i / steps) for c in curves for i in range(steps + 1)]
    pts = [p for i, p in enumerate(pts) if i == 0 or hypot(p[0]-pts[i-1][0], p[1]-pts[i-1][1]) > 1e-6]
    left, right = [], []
    for i, (x, y) in enumerate(pts):
        ax, ay = pts[max(i - 1, 0)]
        bx, by = pts[min(i + 1, len(pts) - 1)]
        n = hypot(bx - ax, by - ay)
        w = (end + (start - end) * (1 - i / (len(pts) - 1)) ** power) / 2
        nx, ny = -(by - ay) / n * w, (bx - ax) / n * w
        left.append((x + nx, y + ny)); right.append((x - nx, y - ny))
    outline = left + right[::-1]
    return "M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in outline) + "Z"

path = [((440, 410), (560, 610), (806, 540), (806, 694)), ((806, 694), (806, 860), (500, 900), (222, 776))]
tail = ribbon(path, 150, 4, 1.0)
core = ribbon(path, 54, 1, 1.0)

Path(__file__).with_name("AppIcon.svg").write_text(f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
<defs>
  <linearGradient id="sky" x1="0.15" y1="0" x2="0.75" y2="1">
    <stop offset="0" stop-color="#1b2a6b"/><stop offset="0.5" stop-color="#111a45"/><stop offset="1" stop-color="#070a1f"/>
  </linearGradient>
  <radialGradient id="glow" cx="0.36" cy="0.32" r="0.62">
    <stop offset="0" stop-color="#4f7bff" stop-opacity="0.75"/><stop offset="1" stop-color="#4f7bff" stop-opacity="0"/>
  </radialGradient>
  <linearGradient id="tail" gradientUnits="userSpaceOnUse" x1="470" y1="440" x2="330" y2="860">
    <stop offset="0" stop-color="#7df3ff"/><stop offset="0.4" stop-color="#22c3ff"/><stop offset="0.75" stop-color="#5b6cff"/><stop offset="1" stop-color="#a04bff"/>
  </linearGradient>
  <linearGradient id="core" gradientUnits="userSpaceOnUse" x1="470" y1="440" x2="800" y2="800">
    <stop offset="0" stop-color="#fff" stop-opacity="0.9"/><stop offset="1" stop-color="#fff" stop-opacity="0"/>
  </linearGradient>
  <linearGradient id="arrow" gradientUnits="userSpaceOnUse" x1="0" y1="-260" x2="0" y2="220">
    <stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#cfe6ff"/>
  </linearGradient>
  <filter id="soft" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="38"/></filter>
  <filter id="sheen" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="9"/></filter>
  <filter id="drop" x="-40%" y="-40%" width="180%" height="180%"><feDropShadow dx="0" dy="22" stdDeviation="22" flood-color="#04081f" flood-opacity="0.55"/></filter>
</defs>
<rect width="1024" height="1024" fill="url(#sky)"/>
<rect width="1024" height="1024" fill="url(#glow)"/>
<path d="{tail}" fill="url(#tail)" opacity="0.55" filter="url(#soft)"/>
<path d="{tail}" fill="url(#tail)"/>
<path d="{core}" fill="url(#core)" filter="url(#sheen)"/>
<g transform="translate(412 376) rotate(-35)" filter="url(#drop)">
  <path d="M0 -235 L185 190 L0 108 L-185 190 Z" fill="url(#arrow)" stroke="url(#arrow)" stroke-width="58" stroke-linejoin="round"/>
</g>
</svg>
""")
