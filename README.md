# hypr-ik-arm

Three cursor effects for Hyprland. Each one is a single QML file.

[![An arm follows the cursor, a dot swings past it, and a soft body squashes against the bottom of the screen.](demo.webp)](demo.mp4)

[Watch the 3-second demo at 60 fps](demo.mp4) · Arm, dot, soft body

## Usage

Needs Hyprland and [Quickshell](https://quickshell.org).

```bash
git clone https://github.com/NadavHanan/hypr-ik-arm.git
cd hypr-ik-arm
qs -p fabrik.qml
```

Replace `fabrik.qml` with `dot.qml` or `softbody.qml` to try the others.
Clicks pass through. Stop with `Ctrl+C`.

## How it works

Each effect asks Hyprland for the cursor position once per frame.
Change the settings at the top of each file.

### Arm (`fabrik.qml`)

[FABRIK](https://www.andreasaristidou.com/FABRIK.html) moves the tip to the cursor
and works back along the arm. Then it puts the shoulder back in place and works
towards the tip, keeping the joints on screen. It repeats until the tip is close
enough or it reaches the iteration limit.


- `segments` — number of bones.
- `slack` — arm length. 1 just reaches the top corners, more is curlier.
- `maxBend` — largest angle between two bones, in degrees. 180 or more is no limit.
- `relax` — pull towards a smooth arc, 0 to 1. Use 0 with no angle limit,
  around 0.1 with one.
- `margin` — how far from the screen edge the joints stay, in pixels.
- `maxIterations`, `tolerance` — how hard it tries, and how close is close enough.

### Dot (`dot.qml`)

The dot follows the cursor like a mass on a spring. Pole-zero matching
adjusts the spring coefficients to the time between frames.

- `frequency` — how fast the dot responds, in Hz.
- `damping` — lower values make it wobble more.
- `response` — how it reacts to cursor movement. Try a negative value for a wind-up.
- `size` — dot diameter in pixels.

### Soft body (`softbody.qml`)

The cursor pulls harder on the near side of a ring of points, stretching it.
Each point springs back towards its place on a circle. At the screen edges
the points stop, so the body squashes against the wall.

- `points`, `radius` — number of points and resting radius in pixels.
- `pull` — how hard the cursor pulls.
- `stiffness` — how quickly the body springs back into shape.
- `drag` — how much speed it loses each frame.
