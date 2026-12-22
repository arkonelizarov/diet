# How Diet compresses a PNG

This is the detailed version, for people who want to know exactly what happens to their image. Everything below runs on
your Mac. Diet uses no network for it and no third-party library: only Swift, Apple's ImageIO and Apple's Compression
framework. The code is in [`Sources/DietCore`](../Sources/DietCore).

## The idea in one paragraph

A normal PNG stores every pixel as four numbers: red, green, blue and transparency. A screenshot or a logo can have tens
of thousands of slightly different colors, most of which the eye cannot tell apart. Diet picks at most 256 colors that
describe the picture best, stores them once as a palette, and stores each pixel as one number: which of the 256 colors
it is. One byte per pixel instead of four, and long runs of the same number, which compress far better. This is called
color quantization. TinyPNG and pngquant work the same way.

## Step by step

### 1. Checks before anything is decoded

The file must be a regular file of at most 50 MB that starts with the PNG signature. Diet reads the width and height
from the first chunk and refuses an image of more than 16 megapixels before decoding it. Every chunk must be whole, and
an animated PNG is refused. See `Picture.swift`.

### 2. Pixels

ImageIO decodes the image into 8-bit RGBA. A color profile in the file is kept and written into the copy; without one
the image is taken as sRGB.

From here on Diet works with premultiplied colors: red, green and blue are multiplied by the transparency. That way all
fully transparent pixels are one and the same color, and the soft edge of a logo is judged by how it looks on screen,
not by colors that nobody sees.

### 3. Few colors: nothing is lost

If the image has 256 colors or fewer, as icons, logos and many diagrams do, Diet keeps every one of them exactly. The
copy is then lossless: only the way the pixels are stored changes.

### 4. Many colors: choosing 256

1. **Histogram.** Diet sorts every pixel into one of 2^19 boxes: 32 levels each of red, green and blue and 16 of
   transparency, and keeps the average color and the number of pixels of each box. This makes the next steps as fast
   for a 16-megapixel image as for a small one.
2. **Median cut.** All boxes start as one group. Diet repeatedly takes the group with the largest error, finds the
   channel along which its colors spread most, and splits it where half of its pixels lie on each side. It stops at
   256 groups. Each group's weighted average becomes one palette color.
3. **K-means.** Three rounds of refinement: every color goes to its nearest palette color, and each palette color
   moves to the middle of the colors that chose it.
4. **Transparency.** If any pixel is fully transparent, one palette color is fully transparent, so nothing invisible
   becomes visible.

See `Quantizer.swift`.

### 5. Drawing the picture with the palette

Each pixel gets the nearest palette color. To find it quickly, the palette is sorted by green and the search stops as
soon as the difference in green alone is larger than the best match so far.

Then Floyd–Steinberg dithering: the small difference between a pixel and its palette color is passed on to the pixels
to the right and below. That keeps gradients smooth instead of turning them into bands. Diet passes on 80 % of the
difference rather than all of it, which keeps flat areas calm, and a fully transparent pixel passes nothing on.

### 6. Is it still the same picture?

Diet measures how far the palette is from the original, without dithering, as PSNR (peak signal-to-noise ratio, in
decibels; higher is closer). Below 32 dB the left-out colors become visible. The threshold was chosen on 22 test images:
screenshots, icons, logos and a photo all came out above 36 dB, and images with soft gradients over many colors fell
below 32.

If the palette copy would be below 32 dB, Diet does not use it. It writes the image again losslessly instead, with the
same pixels and without the text and dates the file carried.

### 7. Writing the file

macOS cannot write a palette PNG with transparency, so Diet writes the PNG itself, following the
[PNG specification](https://www.w3.org/TR/png-3/). It uses the chunks `IHDR`, `iCCP` or `sRGB`, `PLTE`, `tRNS`, `IDAT`
and `IEND`.

- **Bit depth** is as small as the palette allows: 1, 2, 4 or 8 bits per pixel for up to 2, 4, 16 or 256 colors.
- **Transparency.** Colors with transparency are put first in the palette, so the `tRNS` chunk that lists their
  transparency stays short.
- **Rows** use filter type 0. With a palette that packs best: neighboring palette numbers say nothing about each other.
- **Compression.** The pixel data is compressed with deflate by Apple's Compression framework. Diet adds the zlib
  header and the Adler-32 checksum itself.

See `PNGWriter.swift`.

### 8. Is it worth keeping?

The copy is saved only if it is at least 5 % smaller than the original. Otherwise Diet writes nothing and says the
image is already small. The original is never changed: the copy goes into `~/Diet`.

## Limits

- One image may take at most 60 seconds. A 2048 by 2048 photo takes about one second on a Mac with M3; most screenshots
  and icons take less than a third of a second.
- A 4000 by 4000 image needs at most 136 MB of memory.
- The result is lossy when the image has more than 256 colors. Diet keeps it only while the difference stays below what
  the eye notices, as measured above.

## Where to look in the code

| File | What it does |
|---|---|
| `Picture.swift` | Checks the file and decodes it into pixels |
| `Quantizer.swift` | Chooses the 256 colors and gives every pixel one of them |
| `PNGWriter.swift` | Writes the palette PNG |
| `Compressor.swift` | Decides between the palette copy, a lossless copy and none |
