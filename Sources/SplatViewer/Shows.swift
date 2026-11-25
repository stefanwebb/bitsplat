import Foundation

/// A show: a built-in scene with the options that bring out one group of the
/// renderer's features, and a camera to see them from. `--show NAME` stands
/// for its arguments, so options given after it adjust it; in the window,
/// Tab steps through them all.
struct Show {
    let name: String
    let about: String
    /// As on the command line.
    let arguments: [String]

    init(_ name: String, _ about: String, _ arguments: String) {
        self.name = name
        self.about = about
        self.arguments = arguments.split(separator: " ").map(String.init)
    }

    static func named(_ name: String) -> Show? { all.first { $0.name == name } }

    static let all: [Show] = [
        // Dithering and the palette
        Show("blue-noise", "Blue-noise dithering fixed to the object: the pattern turns with the fox",
             "--demo fox --pixel-art --palette pico8 --dither 1 --dither-pattern blue --dither-space object --surface-history"),
        Show("engraving", "Four tones, matched by brightness, in engraved lines that follow each surface's form",
             "--demo tree --lit --pixel-size 2 --palette gameboy --palette-match brightness --dither 1 --dither-pattern engraving --outlines"),
        Show("halftone", "A halftone screen in the 16 colours of the EGA",
             "--demo crystals --lit --pixel-size 2 --palette ega --dither 1 --dither-pattern halftone --zoom 0.8"),
        Show("diffusion", "Floyd-Steinberg error diffusion to the EGA's 16 colours, over a sky with clouds",
             "--demo castle --lit --shadows --sky --clouds 0.4 --pixel-size 2 --palette ega --error-diffusion --pitch 0.2"),
        Show("cycling", "Palette cycling: eight entries of the PICO-8 palette show each other's colours in turn",
             "--demo crystals --pixel-art --palette pico8 --cycle 8,8,6 --time 0.4 --zoom 0.8"),

        // Clean edges and steady pixels
        Show("clean-edges", "Supersampled edges voted on by palette colour, holes filled, stray pixels cleaned, part lines",
             "--demo fox --pixel-art --palette sweetie16 --supersample --fill-holes --clean-pixels --part-lines --surface-history --step-fps 8 --time 0.5"),
        Show("part-lines", "Outlines and part lines on stonework, with ambient occlusion in the corners",
             "--demo castle --lit --pixel-size 3 --outlines --part-lines --ao 0.8 --ao-radius 4 --zoom 0.6"),

        // Splats
        Show("detail-tiles", "Detail tiles: bricks, scales and hatching laid on each splat, by its colour",
             "--demo castle --lit --hard-edges --detail-tiles 0.3 --zoom 0.3 --pitch 0.25"),
        Show("stars", "Splat shapes and procedural motion: a galaxy of star-shaped splats, each orbiting at its own pace",
             "--demo galaxy --hard-edges --splat-shape star --motion orbit --bloom 0.7 --bloom-threshold 0.5 --bloom-radius 5 --time 2 --pitch 0.6 --zoom 0.6"),
        Show("confetti", "Hexagons and a twinkle, in sixteen colours with blue-noise dithering",
             "--demo galaxy --pixel-size 3 --hard-edges --splat-shape hexagon --motion twinkle --motion-speed 0.5 --palette sweetie16 --dither 1 --dither-pattern blue --time 1 --pitch 0.9 --zoom 0.5"),
        Show("opal", "View-dependent colour from spherical harmonics, evaluated along each ray: turn the camera",
             "--demo opal --ray-space --zoom 0.75 --pitch 0.25"),
        Show("wind", "Procedural motion: the tree's splats bend in gusts of wind, under drifting cloud shadows",
             "--demo tree --lit --shadows --sky --clouds 0.45 --motion wind --motion-amount 0.12 --time 1.5 --pitch 0.2"),

        // Light
        Show("night", "Lamps at night: a warm point lamp, a spot through a window cookie, halos in the mist, bloom",
             "--demo castle --zoom 0.7 --lit --sun 0 --ambient 0.1 --lamp 0.45,0.25,0.55,1,0.6,0.2,1.3 --lamp -0.5,0.35,-0.25,0.4,0.6,1,1.1 --spot 0.2,1.6,0.9,0,0,0.4,24,window --fog 0.5 --fog-falloff 3 --fog-color 0.03,0.04,0.08 --bloom 0.9 --bloom-threshold 0.45 --bloom-radius 8"),
        Show("metal", "Physically based highlights: clear-coated metal crystals mirroring the sky, with a rim colour",
             "--demo crystals --lit --sky --clouds 0.35 --specular 1.5 --metallic 0.85 --roughness 0.22 --clearcoat 0.6 --rim 0.4,0.6,0.7,1 --bloom 0.5 --zoom 0.8"),
        Show("shadows", "Sun shadows, contact shadows, ambient occlusion, bounce light and light through the leaves",
             "--demo meadow --lit --shadows --contact-shadows 0.6 --ao 0.6 --bounce 1.2 --subsurface 0.8 --sky --clouds 0.3 --zoom 0.6 --pitch 0.3"),
        Show("ramps", "Lamps on colour ramps: an area lamp steps shades up their ramps, never tinting them",
             "--demo castle --pixel-art --ramps --sun 0.3 --ambient 0.2 --area 0,0.8,1.2,1,0.4 --specular 0.8 --roughness 0.4"),
        Show("day", "A day in forty seconds: the sun's track, long shadows, an orange dusk, night",
             "--demo castle --lit --shadows --sky --clouds 0.35 --horizon-bands 3 --day-length 40 --ambient 0.22 --time 3 --pitch 0.12"),

        // Environment
        Show("lake", "Water: refraction, absorption with depth, caustics, reflections, foam at the shore",
             "--demo castle --lit --shadows --sky --clouds 0.3 --horizon-bands 3 --water 0.08 --pitch 0.22 --time 1"),
        Show("mist", "Pixel-art fog in flat bands, a banded sky and horizon bands, the sky smooth behind the art grid",
             "--demo castle --pixel-art --sky --sky-bands 6 --horizon-bands 3 --smooth-sky --fog 0.45 --fog-falloff 2 --fog-bands 4 --pitch 0.1"),
        Show("chapel", "Stained glass: panes tint what is seen through them and stain the sunlight they pass, in a haze of sunbeams, by a brazier's lamp",
             "--demo chapel --lit --shadows --ambient 0.3 --sun-position 172,34 --sky --glass-below 0.6 --sunbeams 0.5 --lamp 0.35,-0.3,0.35,1,0.55,0.2,0.9 --bloom 0.4 --bloom-threshold 0.7 --yaw 0.35 --pitch 0.2 --zoom 0.8"),

        // Scenes for a game, which carry their own lamps, water and settings
        Show("tavern", "A tavern by firelight: the hearth, candles and lantern are the scene's own lamps, the window and bottles glass",
             "--demo tavern --time 1 --zoom 0.8"),
        Show("temple", "A flooded temple: steps, a tiled court and a fallen column seen through the scene's own water",
             "--demo temple --time 1 --pitch 0.4"),
        Show("adventurer", "An adventurer walking at night: the lantern's light is carried by the hand that holds it",
             "--demo adventurer --time 0.4 --yaw 1.1 --pitch 0.2"),
        Show("adventurer-pixels", "The same walk as pixel art, on colour ramps that the lantern steps up, at twelve frames a second",
             "--demo adventurer --pixel-art --ramps --pixels-across 110 --palette model --palette-size 24 --part-lines --step-fps 12 --fog 0 --bloom 0 --sun 0.7 --time 0.4 --yaw 1.1 --pitch 0.2"),
        Show("tavern-pixels", "The tavern as pixel art, in 32 colours fitted to its firelight",
             "--demo tavern --pixel-art --palette model --palette-size 32 --time 1 --zoom 0.8"),

        // The finished picture
        Show("film", "A film look: the dusk grade, halation, letterbox bars and a little chromatic aberration",
             "--demo trireme --lit --grade dusk --contrast 1.1 --halation 0.5 --bloom 0.3 --bloom-threshold 0.6 --letterbox 2.35 --chromatic 0.6 --time 2"),
        Show("glitch", "Block glitches, pixel sorting and chromatic aberration on the finished pixels",
             "--demo crystals --pixel-art --glitch 0.7 --pixel-sort 0.45 --chromatic 1.5 --time 0.75 --zoom 0.75"),
        Show("ascii", "The picture as text, each cell the glyph that best fits its shape",
             "--demo crystals --lit --ascii 8 --zoom 0.75"),
        Show("colour-vision", "The crystals repaired for deuteranopia, and shown as a deuteranope sees them",
             "--demo crystals --lit --repair-vision deutan --simulate-vision deutan --zoom 0.8"),
    ]
}
