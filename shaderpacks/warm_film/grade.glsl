// Pass 2: the colour.
vec3 effect(vec2 uv) {
    vec3 c = scene(uv);                                       // (what pass 1 drew)
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = mix(vec3(l), c, option_colour);
    vec3 warm = mix(vec3(0.95, 0.97, 1.05), vec3(1.08, 1.01, 0.90), smoothstep(0.15, 0.7, l));
    c *= mix(vec3(1.0), warm, option_warmth * (1.0 - underwater));
    c = (c - 0.5) * 1.05 + 0.5;
    vec2 q = uv - 0.5;
    c *= 1.0 - option_vignette * smoothstep(0.15, 0.6, dot(q, q));
    float noise = fract(sin(dot(uv * screenSize + fract(time) * 61.7, vec2(12.9898, 78.233))) * 43758.5453);
    c += (noise - 0.5) * 0.06 * option_grain;
    return c;
}
