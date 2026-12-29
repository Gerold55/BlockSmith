// Deeper colour, ripples that catch the sky, and a glint under the sun.
vec4 water(vec4 color, vec3 pos, vec3 normal, vec3 toEye, vec3 sky) {
    if (normal.y < 0.5) return color;                                     // sides, and the surface seen from below
    vec2 p = pos.xz;
    float a = cos(p.x * 2.1 + time * 1.6) + cos((p.x + p.y) * 3.7 - time * 2.2) * 0.5;
    float b = sin(p.y * 2.4 + time * 1.3) + sin((p.x - p.y) * 4.1 + time * 2.6) * 0.5;
    vec3 n = normalize(vec3(a * 0.07, 1.0, b * 0.07));
    float glance = 1.0 - max(dot(n, toEye), 0.0);
    float mirror = 0.06 + 0.94 * pow(glance, 3.0);
    vec3 deep = color.rgb * vec3(0.55, 0.85, 1.0);
    float ripple = clamp((a + b) * 0.25 + 0.5, 0.0, 1.0);
    vec3 rgb = mix(deep * (0.85 + 0.3 * ripple), sky, mirror);
    float sun = max(dot(reflect(-toEye, n), sunDir), 0.0);
    rgb += vec3(1.0, 0.92, 0.7) * (pow(sun, 250.0) * 1.6) * smoothstep(0.0, 0.15, sunHeight) * (1.0 - rain);
    float alpha = mix(mix(0.85, 0.35, option_clear), 0.95, mirror);
    return vec4(rgb, alpha);
}
