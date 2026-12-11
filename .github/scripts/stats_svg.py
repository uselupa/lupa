"""Draws docs/img/stats.svg: Lupa's live status strip (release, build, stars, license, languages).
Run by .github/workflows/stats.yml; reads the values from the GitHub API with the workflow's token."""
import json, os, sys, urllib.request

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
    runs = api(f"repos/{REPO}/actions/workflows/cicd.yml/runs?branch=main&status=completed&per_page=1")["workflow_runs"]
    build = runs[0]["conclusion"] if runs else "unknown"
    return release, stars, build


def width(text, size, bold=False):
    return len(text) * size * (0.585 if bold else 0.55)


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


if __name__ == "__main__":
    main()
