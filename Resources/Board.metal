#include <metal_stdlib>
using namespace metal;

struct Material { packed_float3 color; float metal, rough, print, clear, shine; };
/// What is the same for everything on the screen.
struct View {
    float4 right, up, toward;   // The camera. w: half the width and height that it shows
    float4 center;              // w: how bright the picture is
    float4 light;               // The studio seen from the board: an even part, and one for each direction
    float4 turn;                // Sine and cosine of the way around the board. z: 1 if the camera looks from below. w: how strong the shadow is
    float4 edge;                // Where the picture runs out at the top and at the bottom, in pixels: from x to y, and from z to w
};
/// One thing in the picture.
struct Piece {
    float4 low, size;           // Its box. low.w: opacity
    float4 flat;                // The side with the print: x0, y0, x1, y1
    float4 level;               // x: its height, y: the margin of the shadow
    float4 offset;              // Where it moved to
    float4 fold;                // How it turned: y and z of the axis, cosine, sine
    float4 port;                // It fades out away from here, from port.w
    float4 end;                 // to end.x. y: the height of the table
};
/// The pins of the header, two rows of 20.
struct Pins {
    float4 first;               // The end of pin 1. w: how far a pin sticks out, 0 if there are no such pins
    float4 column, out, facing; // To the next pin of a row, to the other row, and where they point
    float4 tint;
    float4 lit[10];             // How much each one lights up
};
struct Corner { ushort4 at [[attribute(0)]]; float2 normal [[attribute(1)]]; float4 light [[attribute(2)]], under [[attribute(3)]]; };

// How much light arrives is known at the corners. What a surface reflects is calculated for each pixel.
// Cables are drawn twice, so both times have to end up at exactly the same depth.
struct Pixel { float4 position [[position, invariant]]; half3 normal; half4 light; half4 color [[flat]]; half3 look [[flat]]; half fade; float2 print; half2 kind; half4 tint [[flat]]; };

static float4 onScreen(float3 p, constant View &view) {
    float3 q = p - view.center.xyz;
    return float4(dot(q, view.right.xyz) / view.right.w, dot(q, view.up.xyz) / view.up.w, 0.5 - dot(q, view.toward.xyz) / 1200, 1);
}

/// A photo studio: even light from the front, a bright strip at each side, darkness behind near the horizon, a softbox overhead.
/// Straight above there are no sides, so the light is the same all around. The 1e-5 is there because atan2(0, 0) is not a number on some GPUs.
static float studio(float3 d, float rough) {
    float around = abs(atan2(d.x, 1e-5 - d.y)), w = 0.3 + rough * 0.7, away = (around - 1.5) / w;
    float side = 1.1 + 0.8 * (0.3 / w) * exp(-away * away) * (1 - smoothstep(0.75, 0.97, d.z)), dark = mix(1.0, 0.2, smoothstep(1.75 - rough * 0.9, 2.45 + rough * 0.6, around));
    return side * mix(dark, 1.0, max(smoothstep(0.06 - rough * 0.5, 0.46 + rough * 0.4, d.z) * 0.96, smoothstep(0.75, 0.97, d.z))) + 0.38 * smoothstep(0.4 - rough * 0.6, 0.85 + rough * 0.15, d.z);
}

vertex Pixel boardCorner(Corner c [[stage_in]], constant View &view [[buffer(1)]], constant Piece &piece [[buffer(2)]], constant Material *materials [[buffer(3)]], constant Pins &pins [[buffer(4)]]) {
    // From below, the light without the table counts.
    float4 baked = mix(c.light, c.under, view.turn.z);
    float3 own = piece.low.xyz + float3(c.at.xyz) / 65535 * piece.size.xyz, p = own, light = baked.yzw * 2 - 1;
    float3 n = float3(c.normal, 1 - abs(c.normal.x) - abs(c.normal.y));
    if (n.z < 0) n.xy = (1 - abs(n.yx)) * select(float2(-1), float2(1), n.xy >= 0);
    n = normalize(n);
    bool top = n.z > 0.6;
    float2x2 fold = float2x2(piece.fold.z, -piece.fold.w, piece.fold.w, piece.fold.z);
    p.yz = piece.fold.xy + fold * (p.yz - piece.fold.xy);
    p += piece.offset.xyz;
    n.yz = fold * n.yz;
    light.yz = fold * light.yz;

    Material m = materials[c.at.w];
    Pixel out;
    out.position = onScreen(p, view);
    out.normal = half3(n);
    out.light = half4(half(baked.x), half3(light));
    out.color = half4(half3(m.color), half(m.metal));
    out.look = half3(m.rough, m.shine, m.print);
    out.fade = half((1 - smoothstep(piece.port.w, piece.end.x, distance(p, piece.port.xyz))) * piece.low.w);
    out.print = (own.xy - piece.flat.xy) / (piece.flat.zw - piece.flat.xy);
    out.kind = half2(m.print > 0 && top ? 1 : 0, top && abs(own.z - piece.level.x) < 0.04 ? 1 : 0);
    out.tint = half4(half3(pins.tint.rgb), 0);
    if (pins.first.w > 0 && m.metal > 0.3) {
        float3 q = own - pins.first.xyz;
        float2 at = float2(dot(q, pins.column.xyz), dot(q, pins.out.xyz)), near = round(at);
        float deep = dot(q, pins.facing.xyz);
        if (all(abs(at - near) < 0.2) && near.x >= 0 && near.x < 20 && near.y >= 0 && near.y < 2 && deep > -pins.first.w - 1.5 && deep < 0.5) {
            int pin = int(near.x) * 2 + int(near.y);
            out.tint.a = half(pins.lit[pin / 4][pin % 4]);
        }
    }
    return out;
}

/// The picture runs out softly at the upper and lower edge of its area.
/// It starts and ends slowly, so that nobody sees where. An even ramp looks like a line at both ends.
static half inside(float y, constant View &view) {
    float2 t = saturate(float2((y - view.edge.x) / max(view.edge.y - view.edge.x, 0.01), (view.edge.w - y) / max(view.edge.w - view.edge.z, 0.01)));
    t = t * t * (3 - 2 * t);
    return half(t.x * t.y);
}

/// Bright light runs out softly. The end is close to the curve of sRGB.
static half3 onDisplay(half3 light) {
    half3 h = light - 0.72h;
    light = select(light, 0.72h + 0.28h * (1 - 1 / (1 + h * (3.571h + h * 6.378h))), h > 0);
    half3 a = sqrt(max(light, 0.0h)), b = sqrt(a);
    return max(0.0h, 0.585122381h * a + 0.783140355h * b - 0.368262736h * sqrt(b));
}

fragment half4 boardPixel(Pixel in [[stage_in]], constant View &view [[buffer(0)]], texture2d<half> print [[texture(0)]], texture2d<half> flatLight [[texture(1)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    half3 v = half3(view.toward.xyz), n = normalize(in.normal), color = in.color.rgb;
    half facing = dot(n, v), metal = in.color.a, rough = in.look.x;
    // Thin parts can be seen from both sides. Round edges only turn away a little.
    if (facing < -0.3h) { n = -n; facing = -facing; }
    facing = max(facing, 0.03h);
    // How much a surface reflects from this angle, after Karis: "Physically Based Shading on Mobile".
    half4 r = rough * half4(-1, -0.0275h, -0.572h, 0.022h) + half4(1, 0.0425h, 1.04h, -0.04h);
    half2 f = half2(-1.04h, 1.04h) * (min(r.x * r.x, exp2(-9.28h * facing)) * r.x + r.y) + r.zw;
    half3 shine = mix(half3(in.look.y), color, metal) * f.x + f.y;
    float3 d = reflect(-float3(v), float3(n));
    half open = smoothstep(0.08h, 0.55h, in.light.x * 0.4h + dot(in.light.yzw, half3(d)) * 0.9h);
    float3 seen = float3(d.x * view.turn.y + d.y * view.turn.x, d.y * view.turn.y - d.x * view.turn.x, d.z * (1 - 2 * view.turn.z));

    half bright = max(0.0h, dot(in.light, half4(view.light)));
    half3 lit = color * (1 - metal) * (1 - shine), mirror = shine * mix(color * 0.35h * bright, half3(half(studio(seen, rough))), open);
    if (in.kind.x > 0.5h) {
        half4 ink = print.sample(smooth, float2(in.print.x, 1 - in.print.y));
        lit = lit * (1 - ink.a) + ink.rgb;
    }
    if (in.kind.y > 0.5h) {
        half4 l = flatLight.sample(smooth, in.print);
        bright = max(0.0h, dot(half4(l.x, l.yzw * 2 - 1), half4(view.light)));
    }
    half3 result = onDisplay((lit * bright + mirror) * half(view.center.w));
    // A pin that lights up keeps its shape, but not its color.
    result = mix(result, in.tint.rgb * (0.7h + 0.3h * saturate(bright)) + 0.12h * saturate(mirror), in.tint.a);
    return half4(result, 1) * in.fade * inside(in.position.y, view);
}

struct Shade { float4 position [[position]]; float2 at; half strength; };

vertex Shade tableCorner(uint id [[vertex_id]], constant View &view [[buffer(1)]], constant Piece &piece [[buffer(2)]]) {
    float2 at = float2(id & 1, id >> 1);
    float3 p = float3(mix(piece.low.xy - piece.level.y, piece.low.xy + piece.size.xy + piece.level.y, at) + piece.offset.xy, piece.end.y);
    return {onScreen(p, view), at, half(piece.low.w * view.turn.w)};
}

fragment half4 tablePixel(Shade in [[stage_in]], constant View &view [[buffer(0)]], texture2d<half> shadow [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    half dark = shadow.sample(smooth, in.at).x;
    return half4(0, 0, 0, min(0.82h, dark * dark * 0.5h) * in.strength * inside(in.position.y, view));
}

struct Light { float4 place; };   // w: how strong
struct Glow { float4 position [[position]]; float2 at; half strength; };

/// The status light also shines on the board around it.
vertex Glow glowCorner(uint id [[vertex_id]], constant View &view [[buffer(1)]], constant Light &light [[buffer(2)]]) {
    float2 at = float2(id & 1, id >> 1) * 2 - 1;
    return {onScreen(light.place.xyz + 5 * (at.x * view.right.xyz + at.y * view.up.xyz), view), at * 5, half(light.place.w)};
}

fragment half4 glowPixel(Glow in [[stage_in]], constant View &view [[buffer(0)]]) {
    float3 far = length(in.at) / float3(5, 0.95, 0.55);
    half3 shine = half3(select(0.3 * (1 - (far - 0.4) / 0.6), 1 - 0.7 * far / 0.4, far < 0.4) * float3(far < 1)) * half3(0.55, 1, 0.9);
    return half4(half3(0.2, 0.78, 0.35) * (shine.x + shine.y) + shine.z, 0) * in.strength * inside(in.position.y, view);
}

struct Foot { float4 place, color, edge; };   // place.w: the radius
struct Disc { float4 position [[position]]; float2 at; half4 color [[flat]]; half3 edge [[flat]]; };

/// A circle in the color of the wire lies on the plastic around a pin.
vertex Disc footCorner(uint id [[vertex_id]], uint number [[instance_id]], constant View &view [[buffer(1)]], constant Foot *feet [[buffer(2)]], constant Pins &pins [[buffer(4)]]) {
    Foot foot = feet[number];
    float2 at = float2(id & 1, id >> 1) * 2 - 1;
    return {onScreen(foot.place.xyz + foot.place.w * (at.x * normalize(pins.column.xyz) + at.y * normalize(pins.out.xyz)), view), at, half4(foot.color), half3(foot.edge.rgb)};
}

fragment half4 footPixel(Disc in [[stage_in]], constant View &view [[buffer(0)]]) {
    float far = length(in.at), soft = max(fwidth(far), 1e-4);
    half cover = half(saturate((1 - far) / soft)), outer = half(saturate((far - 0.84) / soft + 0.5));
    return half4(mix(in.color.rgb, in.edge, outer), 1) * cover * in.color.a * inside(in.position.y, view);
}

struct Dark { float4 position [[position]]; };
struct Spot { float4 line, look; };   // look.x: how far the ring is away, y: how strong

vertex Dark darkCorner(uint id [[vertex_id]]) { return {float4(float2(id & 1, id >> 1) * 2 - 1, 0.5, 1)}; }

/// The board gets darker, apart from a soft light around the pins that the search found.
fragment half4 darkPixel(Dark in [[stage_in]], constant float2 &amount [[buffer(1)]], const device Spot *spots [[buffer(2)]]) {
    float light = 0;
    for (uint i = 0; i < uint(amount.y); i++) {
        float4 line = spots[i].line, look = spots[i].look;
        float2 way = line.zw - line.xy, p = in.position.xy - line.xy;
        light = max(light, look.y * (1 - smoothstep(1.0, 2.0, length(p - way * saturate(dot(p, way) / max(dot(way, way), 1e-4))) / look.x)));
    }
    return half4(0, 0, 0, half(amount.x * (1 - light)));
}

struct Mark { float4 box, part, color, kind; };   // See Marks.Shape
struct Ink { float4 position [[position]]; float2 at; float4 part [[flat]]; half4 color [[flat]]; float4 box [[flat]]; float2 kind [[flat]]; };

vertex Ink markCorner(uint id [[vertex_id]], uint number [[instance_id]], const device Mark *marks [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
    Mark m = marks[number];
    float2 at = mix(m.box.xy, m.box.zw, float2(id & 1, id >> 1));
    return {float4(at.x / size.x * 2 - 1, 1 - at.y / size.y * 2, 0.5, 1), at, m.part, half4(m.color), m.box, m.kind.xy};
}

fragment half4 markPixel(Ink in [[stage_in]], const device float2 *points [[buffer(0)]], texture2d<half> words [[texture(0)]]) {
    constexpr sampler smooth(coord::pixel, filter::linear, address::clamp_to_edge);
    float cover;
    if (in.kind.x < 0.5) {
        // One shape for the whole line, so that its parts never add up where they meet.
        float far = INFINITY;
        uint first = uint(in.part.x), count = uint(in.part.y);
        for (uint i = first; i + 1 < first + count; i++) {
            float2 a = points[i], b = points[i + 1], line = b - a, p = in.at - a;
            far = min(far, length(p - line * saturate(dot(p, line) / max(dot(line, line), 1e-4))));
        }
        cover = saturate(in.kind.y - far + 0.5);
    } else if (in.kind.x < 1.5) {
        cover = words.sample(smooth, in.part.xy + in.at - in.box.xy).x;
    } else {
        float2 q = abs(in.at - (in.box.xy + in.box.zw) / 2) - (in.box.zw - in.box.xy) / 2 + in.kind.y;
        cover = saturate(in.kind.y - length(max(q, 0.0)) - min(max(q.x, q.y), 0.0) + 0.0);
    }
    half alpha = in.color.a * half(cover);
    return half4(in.color.rgb * alpha, alpha);
}
