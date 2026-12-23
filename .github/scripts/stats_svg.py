"""Draws docs/img/stats.svg: Lupa's live status strip (release, build, stars, license, languages).
Run by .github/workflows/cicd.yml; reads the values from the GitHub API with the workflow's token."""
import json, os, sys, urllib.request

WORD_FOX = 'M13.5 0.96 34.29 26.95C34.47 27.17 34.68 27.36 34.92 27.51L44.45 33.58C45.28 34.11 46.36 34.11 47.19 33.58L56.72 27.51C56.96 27.36 57.17 27.17 57.35 26.95L78.14 0.96C79.51 -0.75 82.26 -0.06 82.66 2.1L91.6 51.29C91.78 52.26 91.38 53.25 90.58 53.82L62.55 74.12C62.32 74.29 62.12 74.5 61.95 74.73L47.92 94.9C46.9 96.37 44.74 96.37 43.72 94.9L29.69 74.73C29.52 74.5 29.32 74.29 29.09 74.12L1.06 53.82C0.26 53.25 -0.13 52.26 0.04 51.29L8.98 2.1C9.38 -0.06 12.13 -0.75 13.5 0.96ZM70.64 48.08 54.68 55.68C53.8 56.1 53.95 57.4 54.91 57.6L65.54 59.88C65.99 59.98 66.44 59.77 66.66 59.37L71.98 49.49C72.45 48.62 71.53 47.66 70.64 48.08ZM21 48.08C20.11 47.66 19.19 48.62 19.66 49.49L24.98 59.37C25.2 59.77 25.65 59.98 26.1 59.88L36.73 57.6C37.69 57.4 37.84 56.1 36.96 55.68Z'
WORD_TEXT = 'M220.08 52.9V24.16H232.93L232.96 39.82L234.81 40Q235.85 34.3 238.28 30.44Q240.72 26.58 244.57 24.63Q248.43 22.69 253.52 22.69Q261.08 22.69 266.43 26.39Q271.78 30.09 274.59 36.83Q277.4 43.56 277.4 52.74Q277.4 61.11 274.87 67.76Q272.33 74.4 267.26 78.26Q262.19 82.11 254.48 82.11Q249.07 82.11 245.38 80.09Q241.69 78.08 239.23 74.36Q236.78 70.64 235.17 65.41H233.19Q233.84 68.33 234.33 71.38Q234.82 74.42 235.17 77.28Q235.52 80.14 235.52 82.77V98.61H220.08V52.9ZM291.6 80.26Q287.94 78.42 285.88 74.83Q283.82 71.25 283.82 66.05Q283.82 61.43 285.58 58.29Q287.35 55.16 290.82 53.21Q294.28 51.27 299.29 49.98Q304.3 48.69 310.88 47.74Q314.19 47.2 316.39 46.7Q318.58 46.2 319.68 45.09Q320.79 43.98 320.79 41.81Q320.79 38.8 318.65 36.64Q316.5 34.48 311.77 34.48Q308.73 34.48 306.12 35.55Q303.51 36.63 301.62 38.8Q299.73 40.97 298.91 44.26L285.22 40.12Q286.45 35.77 288.84 32.5Q291.24 29.23 294.67 27.01Q298.1 24.8 302.58 23.74Q307.06 22.69 312.17 22.69Q320.39 22.69 325.63 25.33Q330.86 27.97 333.41 33.51Q335.97 39.05 335.97 47.74V57.34Q335.97 61.09 336.13 65.01Q336.29 68.94 336.57 72.87Q336.84 76.81 337.26 80.64H323.55Q323.13 77.93 322.75 74.45Q322.36 70.96 322.17 67.34H320.3Q318.78 71.41 315.97 74.82Q313.15 78.24 309.13 80.17Q305.11 82.11 299.95 82.11Q295.25 82.11 291.6 80.26ZM159.27 75.38Q154.26 68.65 154.26 54.94V24.16H169.79V53.06Q169.79 61.27 172.27 65.33Q174.74 69.39 179.9 69.39Q182.91 69.39 185.14 67.89Q187.37 66.39 188.97 63.67Q190.56 60.95 191.4 57.34Q192.25 53.72 192.37 49.41V24.16H207.8V80.64H195.31L195.28 63.04H193.23Q191.69 69.69 189.24 73.95Q186.78 78.2 183.11 80.16Q179.43 82.11 174.18 82.11Q164.29 82.11 159.27 75.38ZM127.56 3.75H142.73V80.64H127.56V3.75ZM255.67 67.61Q258.37 65.48 259.85 61.64Q261.33 57.81 261.33 52.76Q261.33 47.4 259.8 43.56Q258.26 39.73 255.43 37.61Q252.6 35.48 248.78 35.48Q245.31 35.48 242.8 37.01Q240.29 38.55 238.67 41.02Q237.05 43.49 236.28 46.3Q235.51 49.1 235.51 51.65V53.76Q235.51 55.82 236.07 58.02Q236.63 60.21 237.77 62.29Q238.91 64.37 240.53 66.07Q242.15 67.77 244.32 68.76Q246.49 69.74 249.11 69.74Q252.96 69.74 255.67 67.61ZM310.69 70.23Q312.79 69.51 314.77 68.16Q316.75 66.81 318.42 64.75Q320.09 62.7 321.07 60.16L320.93 53.04Q319.96 53.48 318.88 53.81Q316.31 54.6 313.56 55.05Q310.81 55.5 308.13 56.02Q305.45 56.54 303.32 57.38Q301.2 58.22 299.96 59.7Q298.73 61.18 298.73 63.76Q298.73 67.09 300.91 69.02Q303.1 70.95 306.56 70.95Q308.58 70.95 310.69 70.23Z'

REPO = os.environ.get("REPO", "uselupa/lupa")
TOKEN = os.environ.get("GITHUB_TOKEN", "")
FOX = ("M6.24 1.79 12.52 9.64C12.57 9.71 12.63 9.77 12.71 9.81L15.58 11.64C15.84 11.8 16.16 11.8 16.42 11.64L19.29 9.81C19.37 9.77 19.43 9.71 19.48 9.64L25.76 1.79C26.18 1.27 27.01 1.48 27.13 2.14L29.83 16.99C29.88 17.29 29.76 17.58 29.52 17.76L21.05 23.89C20.98 23.94 20.92 24 20.87 24.08L16.63 30.17C16.33 30.61 15.67 30.61 15.37 30.17L11.13 24.08C11.08 24 11.02 23.94 10.95 23.89L2.48 17.76C2.24 17.58 2.12 17.29 2.17 16.99L4.87 2.14C4.99 1.48 5.82 1.27 6.24 1.79ZM23.5 16.02 18.68 18.32C18.41 18.45 18.46 18.84 18.74 18.9L21.96 19.59C22.09 19.62 22.23 19.56 22.3 19.43L23.9 16.45C24.04 16.19 23.77 15.9 23.5 16.02ZM8.5 16.02C8.23 15.9 7.96 16.19 8.1 16.45L9.7 19.43C9.77 19.56 9.91 19.62 10.04 19.59L13.26 18.9C13.54 18.84 13.59 18.45 13.32 18.32Z")
FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif"


def api(path):
    req = urllib.request.Request("https://api.github.com/" + path, headers={"Accept": "application/vnd.github+json"})
    if TOKEN:
        req.add_header("Authorization", "Bearer " + TOKEN)
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.load(r)


def values():
    if len(sys.argv) > 2:  # local preview: release stars build
        return sys.argv[2], int(sys.argv[3]), sys.argv[4]
    try:
        release = api(f"repos/{REPO}/releases/latest")["tag_name"]
    except Exception:
        release = "—"
    stars = api(f"repos/{REPO}")["stargazers_count"]
    # A run cancelled by a newer push says nothing about the build: take the last one that finished.
    runs = api(f"repos/{REPO}/actions/workflows/cicd.yml/runs?branch=main&event=push&status=completed&per_page=20")["workflow_runs"]
    build = next((r["conclusion"] for r in runs if r["conclusion"] in ("success", "failure", "timed_out")), "unknown")
    return release, stars, build


def width(text, size, bold=False):
    return len(text) * size * (0.585 if bold else 0.55)


def hero(release, stars, build):
    """The animated banner at the top of the README, with the live values inside it."""
    ok = build == "success"
    mono = "ui-monospace,SFMono-Regular,Menlo,Consolas,monospace"
    code = [
        ("subtotal = price * qty;", "80.0", "#FFC857"),
        ("discount = 0;", "0.0", "#FFC857"),
        ("if (vip(order)) {", "true", "#FFC857"),
        ("  discount += sub * .1 * qty;", "16.0", "#FF6B4A"),
        ("}", "", ""),
        ("total = subtotal - discount;", "64.0", "#FFC857"),
    ]
    rows = []
    for i, (line, value, colour) in enumerate(code):
        y = 112 + i * 34
        rows.append(f'<text x="600" y="{y}" xml:space="preserve" font-family="{mono}" font-size="13" fill="#9d8fa0"><tspan fill="#5e4d62">{9+i:>2}  </tspan>{line.replace("<", "&lt;")}</text>')
        if value:
            w = len(value) * 7.6 + 18
            rows.append(f'<g class="v" style="animation-delay:{0.6 + i * 0.75:.2f}s"><rect x="{912 - w:.0f}" y="{y - 14}" width="{w:.0f}" height="20" rx="6" fill="{colour}" fill-opacity=".16"/>'
                        f'<text x="{921 - w:.0f}" y="{y}" font-family="{mono}" font-size="12" font-weight="700" fill="{colour}">{value}</text></g>')
    pills, x = [], 56
    items = [
        (f'<path d="{FOX}" fill="#FF6B4A" transform="translate(-2 -1) scale(.5)"/>', release, "#F8EEE9", True),
        (f'<circle cx="7" cy="7" r="4.5" fill="{"#3FB950" if ok else "#F85149"}"/><circle class="pulse" cx="7" cy="7" r="4.5" fill="none" stroke="{"#3FB950" if ok else "#F85149"}"/>',
         "build passing" if ok else "build failing", "#F8EEE9", True),
        ('<path d="M7 .5l1.9 3.9 4.3.6-3.1 3 .7 4.3L7 10.3l-3.8 2 .7-4.3-3.1-3 4.3-.6z" fill="#FFC857"/>', f"{stars:,} star" + ("" if stars == 1 else "s"), "#F8EEE9", True),
        ("", "Apache 2.0", "#cdbfc9", False),
    ]
    for icon, text, colour, bold in items:
        tw = len(text) * (7.5 if bold else 7.1)
        w = tw + (44 if icon else 28)
        pills.append(f'<rect x="{x}" y="296" width="{w:.0f}" height="32" rx="16" fill="#2a1a31" stroke="#3d2c44"/>')
        tx = x + 14
        if icon:
            pills.append(f'<g transform="translate({x + 14} 305)">{icon}</g>')
            tx = x + 34
        pills.append(f'<text x="{tx:.0f}" y="317" font-family="{FONT}" font-size="13" font-weight="{700 if bold else 500}" fill="{colour}">{text}</text>')
        x += w + 8
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="960" height="360" viewBox="0 0 960 360" role="img" aria-label="Lupa: watch any line of a running program. No redeploy, no restart. {release}, build {build}, {stars} stars, Apache 2.0">
<defs>
<radialGradient id="g" cx="0" cy="0" r="1" gradientUnits="userSpaceOnUse" gradientTransform="translate(150 120) scale(330 260)"><stop stop-color="#FF6B4A" stop-opacity=".32"/><stop offset="1" stop-color="#FF6B4A" stop-opacity="0"/></radialGradient>
<pattern id="d" width="22" height="22" patternUnits="userSpaceOnUse"><circle cx="2" cy="2" r="1" fill="#F8EEE9" fill-opacity=".06"/></pattern>
<clipPath id="c"><rect width="960" height="360" rx="24"/></clipPath>
</defs>
<style>
.v{{opacity:0;animation:v 6s ease infinite}}
@keyframes v{{0%{{opacity:0;transform:translateX(8px)}}8%,82%{{opacity:1;transform:none}}92%,100%{{opacity:0}}}}
.lens{{animation:lens 6s cubic-bezier(.6,0,.3,1) infinite}}
@keyframes lens{{0%{{transform:translate(0,0)}}12%{{transform:translate(0,0)}}25%{{transform:translate(0,34px)}}37%{{transform:translate(0,68px)}}50%{{transform:translate(0,102px)}}62%{{transform:translate(0,170px)}}85%{{transform:translate(0,170px)}}100%{{transform:translate(0,0)}}}}
.pulse{{transform-origin:7px 7px;animation:p 1.8s ease-out infinite}}
@keyframes p{{from{{opacity:.9;transform:scale(1)}}to{{opacity:0;transform:scale(2.6)}}}}
@media (prefers-reduced-motion:reduce){{.v{{animation:none;opacity:1}}.lens,.pulse{{animation:none}}}}
</style>
<g clip-path="url(#c)">
<rect width="960" height="360" fill="#1C0F23"/><rect width="960" height="360" fill="url(#d)"/><rect width="960" height="360" fill="url(#g)"/>
</g>
<rect x=".5" y=".5" width="959" height="359" rx="24" fill="none" stroke="#3d2c44"/>
<g transform="translate(56 54) scale(.62)"><path d="{WORD_FOX}" fill="#FF6B4A"/><path d="{WORD_TEXT}" fill="#F8EEE9"/></g>
<text x="56" y="164" font-family="{FONT}" font-size="31" font-weight="800" fill="#F8EEE9" letter-spacing="-.6">Watch any line of a</text>
<text x="56" y="202" font-family="{FONT}" font-size="31" font-weight="800" fill="#F8EEE9" letter-spacing="-.6">running program.</text>
<text x="56" y="246" font-family="{FONT}" font-size="18" font-weight="600" fill="#FF6B4A">No redeploy. No restart.</text>
<text x="56" y="272" font-family="{FONT}" font-size="14" font-weight="500" fill="#9d8fa0">Java · Python · more languages soon</text>
{"".join(pills)}
<rect x="572" y="56" width="356" height="272" rx="16" fill="#241530" stroke="#3d2c44"/>
<circle cx="594" cy="76" r="4" fill="#FF6B4A"/><circle cx="608" cy="76" r="4" fill="#FFC857"/><circle cx="622" cy="76" r="4" fill="#4a3a4e"/>
<text x="912" y="80" text-anchor="end" font-family="{mono}" font-size="11" fill="#7d6c80">OrderService.java · live</text>
{"".join(rows)}
<g class="lens"><rect x="580" y="96" width="340" height="24" rx="7" fill="#FF6B4A" fill-opacity=".09" stroke="#FF6B4A" stroke-opacity=".55"/><circle cx="586" cy="108" r="3" fill="#FF6B4A"/></g>
</svg>
"""


def main():
    release, stars, build = values()
    ok = build == "success"
    segs = [  # (icon svg, text, colour)
        (f'<path d="{FOX}" fill="#FF6B4A" transform="scale(.56)"/>', release, "#F8EEE9"),
        (f'<circle cx="9" cy="9" r="5" fill="{"#3FB950" if ok else "#F85149"}"/>', "build passing" if ok else "build failing", "#F8EEE9"),
        ('<path d="M9 1.5l2.3 4.8 5.2.7-3.8 3.6.9 5.2L9 13.3l-4.6 2.5.9-5.2L1.5 7l5.2-.7z" fill="#FFC857"/>', f"{stars:,} star" + ("" if stars == 1 else "s"), "#F8EEE9"),
        ('<path d="M9 2v14M3 5h12M5 5l-3 6a3 3 0 0 0 6 0zM13 5l-3 6a3 3 0 0 0 6 0z" fill="none" stroke="#cdbfc9" stroke-width="1.5" stroke-linejoin="round"/>', "Apache 2.0", "#cdbfc9"),
        ('<path d="M3 5l4 4-4 4M9 14h6" fill="none" stroke="#cdbfc9" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>', "Java · Python · more soon", "#cdbfc9"),
    ]
    pad, gap, h = 22, 10, 44
    parts, x = [], pad
    for i, (icon, text, colour) in enumerate(segs):
        if i:
            parts.append(f'<line x1="{x:.0f}" y1="13" x2="{x:.0f}" y2="31" stroke="#3d2c44"/>')
            x += 18
        parts.append(f'<g transform="translate({x:.0f} 13)">{icon}</g>')
        x += 18 + gap
        bold = i < 3
        parts.append(f'<text x="{x:.0f}" y="27" font-family="{FONT}" font-size="14" font-weight="{700 if bold else 500}" fill="{colour}">{text}</text>')
        x += width(text, 14, bold) + 18
    w = int(x + pad - 18)
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" role="img" '
           f'aria-label="Lupa {release}, build {build}, {stars} stars, Apache 2.0, Java and Python">'
           f'<rect x=".5" y=".5" width="{w-1}" height="{h-1}" rx="22" fill="#1C0F23" stroke="#3d2c44"/>'
           + "".join(parts) + "</svg>\n")
    open(sys.argv[1], "w").write(svg)
    open(os.path.join(os.path.dirname(os.path.abspath(sys.argv[1])), "hero.svg"), "w").write(hero(release, stars, build))


if __name__ == "__main__":
    main()
