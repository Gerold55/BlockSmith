// An edge is where the distance jumps: further away than the straight line through the two neighbours would be.
float far(vec2 uv) { return min(distanceAt(uv), 200.0); }

vec3 effect(vec2 uv) {
    vec2 px = option_width * (screenSize.y / 720.0) / screenSize;
    float here = far(uv);
    float bend = abs(far(uv - vec2(px.x, 0.0)) + far(uv + vec2(px.x, 0.0)) - 2.0 * here)
               + abs(far(uv - vec2(0.0, px.y)) + far(uv + vec2(0.0, px.y)) - 2.0 * here);
    float edge = smoothstep(0.04, 0.12, bend / max(here, 0.5));
    edge *= 1.0 - smoothstep(60.0, 140.0, here);              // no lines in the far distance
    vec3 c = scene(uv);
    if (option_bands > 0.5) {
        // smooth the speckle out of textures (only like colours are mixed, so shapes stay sharp) ...
        vec2 step2 = 1.5 * (screenSize.y / 720.0) / screenSize;
        vec3 sum = c;
        float total = 1.0;
        for (int x = -2; x <= 2; ++x) for (int y = -2; y <= 2; ++y) {
            vec3 n = scene(uv + vec2(x, y) * step2);
            float w = 1.0 - smoothstep(0.05, 0.22, distance(n, c));
            sum += n * w;
            total += w;
        }
        c = sum / total;
        // ... then settle the brightness into soft bands
        float l = max(max(c.r, c.g), c.b);
        float f = sqrt(l) * 9.0;
        float stepped = (floor(f) + smoothstep(0.3, 0.7, fract(f))) / 9.0;
        c *= mix(1.0, stepped * stepped / max(l, 0.001), 0.6);
        c = mix(vec3(dot(c, vec3(0.299, 0.587, 0.114))), c, 1.25);
    }
    return mix(c, vec3(0.05, 0.04, 0.08), edge * option_line);
}
