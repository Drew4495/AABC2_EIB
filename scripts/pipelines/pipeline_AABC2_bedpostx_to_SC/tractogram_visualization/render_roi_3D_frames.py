#!/usr/bin/env python3

# ============================================================
# RENDER ROTATING 3D FRAMES FOR ONE ROI TRACTOGRAM
# ============================================================
# PURPOSE:
# Render a full 360-degree rotation of an ROI tractogram
# over a B0 background using one FSLeyes off-screen session.
#
# INPUTS:
#   - 4D diffusion image and B0 volume index
#   - ROI-specific .trk file
#   - Camera and display parameters
#
# OUTPUTS:
#   - frame_0000.png, frame_0001.png, ...
#
# NOTES:
#   - Run with FSL's fslpython interpreter.
#   - Load each overlay only once per ROI.
#   - Does not create GIFs or MP4s.
#   - The calling shell script handles MP4 encoding.
# ============================================================

import argparse
from pathlib import Path

import numpy as np

import fsleyes
import fsleyes.render as render
import fsleyes.colourmaps as colourmaps
import fsleyes.gl as fslgl
import fsleyes.gl.textures.imagetexture as imagetexture

from fsl.utils import idle
from fsl.transform import affine

import matplotlib.image as mplimg




# ============================================================
# 1. PARSE COMMAND-LINE ARGUMENTS
# ============================================================

def main():

    parser = argparse.ArgumentParser(
        description="Render rotating 3D tractogram frames."
    )

    parser.add_argument("--dwi-image", required=True)
    parser.add_argument("--b0-index", type=int, required=True)
    parser.add_argument("--tractogram", required=True)
    parser.add_argument("--frame-dir", required=True)

    parser.add_argument("--frame-count", type=int, default=72)
    parser.add_argument("--image-size", type=int, default=900)
    parser.add_argument("--zoom", type=float, default=105)
    parser.add_argument("--pitch", type=float, default=15)
    parser.add_argument("--b0-alpha", type=float, default=75)

    args = parser.parse_args()




    # ========================================================
    # 2. PREPARE FRAME OUTPUTS AND ROTATION ANGLES
    # ========================================================

    frame_dir = Path(args.frame_dir)
    frame_dir.mkdir(parents=True, exist_ok=True)

    # The last frame stops short of 360 degrees so the video
    # completes one full rotation without duplicating the start.
    yaw_angles = np.linspace(
        0, 360, args.frame_count, endpoint=False
    )

    print(f"Tractogram: {args.tractogram}", flush=True)
    print(f"B0 image: {args.dwi_image}", flush=True)
    print(f"B0 volume: {args.b0_index}", flush=True)
    print(f"Frames: {args.frame_count}", flush=True)
    print(f"Image size: {args.image_size}", flush=True)
    print(f"Zoom: {args.zoom}%", flush=True)
    print(f"Pitch: {args.pitch} degrees", flush=True)
    print(f"B0 opacity: {args.b0_alpha}%", flush=True)
    print(f"Output directory: {frame_dir}", flush=True)




    # ========================================================
    # 3. INITIALIZE FSLEYES OFF-SCREEN SCENE
    # ========================================================

    fsleyes.initialise()
    colourmaps.init()

    scene_args = [
        "--scene", "3d",
        "--size", str(args.image_size), str(args.image_size),
        "--zoom", str(args.zoom),

        args.dwi_image,
        "-v", str(args.b0_index),
        "-a", str(args.b0_alpha),

        args.tractogram,
        "-ri", args.dwi_image,
    ]

    namespace = render.parseArgs(scene_args)

    fslgl.getGLContext(
        offscreen=True,
        createApp=True,
        requestVersion=namespace.glversion,
    )

    with idle.idleLoop.synchronous(), \
         imagetexture.ImageTexture.enableThreading(False):

        fslgl.bootstrap(namespace.glversion)

        overlays, display_ctx, scene_opts = (
            render.makeDisplayContext(namespace)
        )

        scene_opts.showCursor = False
        scene_opts.showLegend = False

        canvas = render.create3DCanvas(
            namespace,
            args.image_size,
            args.image_size,
            overlays,
            display_ctx,
            scene_opts,
        )

        canvas.opts.pos = display_ctx.location




        # ====================================================
        # 4. RENDER ALL ROTATING FRAMES
        # ====================================================

        try:

            pitch = np.deg2rad(args.pitch)

            for i, yaw in enumerate(yaw_angles):

                # Set the absolute camera orientation for each frame
                # so errors do not accumulate over many rotations.
                rotation = affine.axisAnglesToRotMat(
                    pitch,
                    0,
                    np.deg2rad(yaw),
                )

                canvas.opts.rotation = rotation
                canvas.draw()

                frame = canvas.getBitmap()[:, :, :3]

                frame_path = frame_dir / f"frame_{i:04d}.png"
                mplimg.imsave(str(frame_path), frame)

                print(
                    f"Rendered frame {i + 1}/{args.frame_count}",
                    flush=True,
                )

        finally:

            canvas.destroy()
            fslgl.shutdown()




    # ========================================================
    # 5. REPORT COMPLETION
    # ========================================================

    print("")
    print(f"Completed {args.frame_count} frames.")
    print(f"Output directory: {frame_dir}")




if __name__ == "__main__":
    main()