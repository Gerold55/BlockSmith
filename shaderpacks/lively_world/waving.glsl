// Stronger wind that comes in gusts, and a rolling swell on the water.
vec3 wave(vec3 pos, int kind, float top, float height) {
    vec3 move = engineWave(pos, kind, top, height);
    if (kind == 1) {
        if (fract(pos.y + 0.001) < 0.02) return move;                    // the bottom of a water block stays put
        float swell = sin(pos.x * 0.55 + time * 1.4) + sin(pos.z * 0.42 - time * 1.1);
        return move + vec3(0.0, (swell - 2.0) * 0.022 * option_swell, 0.0);   // only ever downwards
    }
    float gust = 0.6 + 0.4 * sin(time * 0.7 + (pos.x + pos.z) * 0.12);
    return move * option_wind * (gust + rain);
}
