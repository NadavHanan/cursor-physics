# hypr-ik-arm

An arm that follows the mouse cursor on Hyprland, using inverse kinematics
([FABRIK](https://www.andreasaristidou.com/FABRIK.html)).

## Usage

Needs Hyprland and [Quickshell](https://quickshell.org).

```bash
git clone https://github.com/NadavHanan/hypr-ik-arm.git
cd hypr-ik-arm
qs -p fabrik.qml
```

Stop it with `Ctrl+C`. Clicks pass through the arm.

## How it works

1. Asks Hyprland for the cursor position about 60 times a second.
2. Backward pass: puts the tip on the cursor and drags the other joints after it.
3. Forward pass: puts the shoulder back and drags the joints the other way,
   keeping them inside the screen.
4. Repeats 2 and 3 until the tip is on the cursor.

## Settings

At the top of `fabrik.qml`:

- `segments` — number of bones.
- `slack` — arm length. 1 just reaches the top corners, more is curlier.
- `maxBend` — largest angle between two bones, in degrees. 180 or more is no limit.
- `relax` — pull towards a smooth arc, 0 to 1. Use 0 with no angle limit,
  around 0.1 with one.
- `margin` — how far from the screen edge the joints stay, in pixels.
- `maxIterations`, `tolerance` — how hard it tries, and how close is close enough.
