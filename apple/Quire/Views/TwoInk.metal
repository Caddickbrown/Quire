//
//  TwoInk.metal
//  Quire
//
//  An ink-only picture in two inks. The file holds the paper as transparency
//  and draws in pure black, and optionally pure red as a second plate; on the
//  page the black takes the theme's ink and the red its accent, so the picture
//  follows every theme, light or dark. Only how red a pixel is matters (its
//  red over its green and blue): black, grey or white strokes stay ink, as an
//  ink-only image always has, and the alpha is kept as it is.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[ stitchable ]] half4 quireTwoInk(float2 position, half4 color, half4 ink, half4 spot) {
    if (color.a <= 0.0h) { return half4(0.0h); }
    half3 c = color.rgb / color.a;
    half red = clamp(c.r - max(c.g, c.b), 0.0h, 1.0h);
    half3 out = mix(ink.rgb, spot.rgb, red);
    return half4(out * color.a, color.a);
}
