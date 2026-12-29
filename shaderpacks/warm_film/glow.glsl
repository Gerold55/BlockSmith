// Pass 1: light spills from the bright parts of the picture.
vec3 effect(vec2 uv) {
    vec2 px = 1.0 / screenSize;
    float reach = screenSize.y / 180.0;                       // the same look at any resolution
    vec3 glow = vec3(0.0);
    float total = 0.0;
    for (int i = 0; i < 24; ++i) {
        float a = float(i) * 2.39996;                         // a spiral of samples
        float r = sqrt((float(i) + 0.5) / 24.0) * reach * 3.0;
        vec3 c = scene(uv + vec2(cos(a), sin(a)) * r * px);
        float bright = max(max(c.r, c.g), c.b);
        float w = 1.0 - r / (reach * 3.4);
        glow += c * smoothstep(0.72, 1.0, bright) * w;
        total += w;
    }
    return scene(uv) + glow / total * option_glow;
}
